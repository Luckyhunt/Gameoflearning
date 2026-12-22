// ============================================================
// DungeonAbstraction.cpp
//
// Optimized C++20 port & platformer extension of
// Pygame-Platformer's dungeon_abstraction module
// (branch: swayam, project/src/room/dungeon_abstraction).
// ============================================================

#include "DungeonAbstraction.h"
#include "ContainerGenerator.h"
#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <numeric>
#include <queue>
#include <sstream>
#include <unordered_map>

namespace APLG {

namespace {

constexpr float64 kPi = 3.14159265358979323846;

float64 round2(float64 v) {
    return std::round(v * 100.0) / 100.0;
}

float64 elapsedMs(const std::chrono::steady_clock::time_point& start,
                  const std::chrono::steady_clock::time_point& end) {
    return std::chrono::duration<float64, std::milli>(end - start).count();
}

// ──────────────────────────────────────────────────────────────
// Disjoint Set (Union-Find) for Kruskal's MST
// ──────────────────────────────────────────────────────────────
class DisjointSet {
public:
    explicit DisjointSet(int32 n)
        : m_parent(static_cast<size_t>(n)), m_rank(static_cast<size_t>(n), 0) {
        std::iota(m_parent.begin(), m_parent.end(), 0);
    }

    int32 find(int32 x) {
        if (m_parent[static_cast<size_t>(x)] != x) {
            m_parent[static_cast<size_t>(x)] = find(m_parent[static_cast<size_t>(x)]);
        }
        return m_parent[static_cast<size_t>(x)];
    }

    bool unite(int32 a, int32 b) {
        int32 ra = find(a);
        int32 rb = find(b);
        if (ra == rb) return false;
        if (m_rank[static_cast<size_t>(ra)] < m_rank[static_cast<size_t>(rb)]) {
            std::swap(ra, rb);
        }
        m_parent[static_cast<size_t>(rb)] = ra;
        if (m_rank[static_cast<size_t>(ra)] == m_rank[static_cast<size_t>(rb)]) {
            m_rank[static_cast<size_t>(ra)]++;
        }
        return true;
    }

private:
    std::vector<int32> m_parent;
    std::vector<int32> m_rank;
};

// ──────────────────────────────────────────────────────────────
// Fast Flat-Vector Bowyer-Watson Delaunay Triangulation
// (Precomputed circumcircle + bounding-box rejection, zero maps)
// ──────────────────────────────────────────────────────────────
struct Point2D {
    float64 x = 0.0;
    float64 y = 0.0;
};

struct CachedTriangle {
    int32 a = 0;
    int32 b = 0;
    int32 c = 0;
    float64 cx = 0.0;
    float64 cy = 0.0;
    float64 rSq = 0.0;
    bool degenerate = false;
};

struct TriEdge {
    int32 u = 0;
    int32 v = 0;
    TriEdge(int32 p1, int32 p2) : u(std::min(p1, p2)), v(std::max(p1, p2)) {}
    bool operator==(const TriEdge& o) const { return u == o.u && v == o.v; }
    bool operator<(const TriEdge& o) const { return u < o.u || (u == o.u && v < o.v); }
};

CachedTriangle makeTriangle(int32 ia, int32 ib, int32 ic, const std::vector<Point2D>& pts) {
    CachedTriangle t;
    t.a = ia; t.b = ib; t.c = ic;
    const Point2D& A = pts[static_cast<size_t>(ia)];
    const Point2D& B = pts[static_cast<size_t>(ib)];
    const Point2D& C = pts[static_cast<size_t>(ic)];

    const float64 d = 2.0 * (A.x * (B.y - C.y) + B.x * (C.y - A.y) + C.x * (A.y - B.y));
    if (std::abs(d) < 1e-12) {
        t.degenerate = true;
        return t;
    }

    const float64 aSq = A.x * A.x + A.y * A.y;
    const float64 bSq = B.x * B.x + B.y * B.y;
    const float64 cSq = C.x * C.x + C.y * C.y;

    t.cx = (aSq * (B.y - C.y) + bSq * (C.y - A.y) + cSq * (A.y - B.y)) / d;
    t.cy = (aSq * (C.x - B.x) + bSq * (A.x - C.x) + cSq * (B.x - A.x)) / d;
    const float64 dx = A.x - t.cx;
    const float64 dy = A.y - t.cy;
    t.rSq = dx * dx + dy * dy;
    return t;
}

std::vector<std::pair<int32, int32>> computeDelaunayEdges(const std::vector<Point2D>& inputPoints) {
    const int32 n = static_cast<int32>(inputPoints.size());
    if (n < 2) return {};
    if (n == 2) return { {0, 1} };

    std::vector<Point2D> pts = inputPoints;
    float64 minX = pts[0].x, maxX = pts[0].x;
    float64 minY = pts[0].y, maxY = pts[0].y;
    for (const auto& p : pts) {
        minX = std::min(minX, p.x);
        maxX = std::max(maxX, p.x);
        minY = std::min(minY, p.y);
        maxY = std::max(maxY, p.y);
    }
    const float64 dx = std::max(1.0, maxX - minX);
    const float64 dy = std::max(1.0, maxY - minY);
    const float64 dmax = std::max(dx, dy);
    const float64 midX = (minX + maxX) * 0.5;
    const float64 midY = (minY + maxY) * 0.5;

    const int32 s0 = n, s1 = n + 1, s2 = n + 2;
    pts.push_back({ midX - 20.0 * dmax, midY - dmax });
    pts.push_back({ midX, midY + 20.0 * dmax });
    pts.push_back({ midX + 20.0 * dmax, midY - dmax });

    std::vector<CachedTriangle> triangles;
    triangles.reserve(static_cast<size_t>(n) * 3 + 4);
    triangles.push_back(makeTriangle(s0, s1, s2, pts));

    std::vector<TriEdge> polygonEdges;
    std::vector<CachedTriangle> goodTriangles;
    polygonEdges.reserve(64);
    goodTriangles.reserve(static_cast<size_t>(n) * 3 + 4);

    for (int32 i = 0; i < n; ++i) {
        const Point2D& p = pts[static_cast<size_t>(i)];
        polygonEdges.clear();
        goodTriangles.clear();

        for (const auto& t : triangles) {
            if (t.degenerate) continue;
            const float64 ex = p.x - t.cx;
            const float64 ey = p.y - t.cy;
            if (ex * ex + ey * ey <= t.rSq + 1e-9) {
                polygonEdges.emplace_back(t.a, t.b);
                polygonEdges.emplace_back(t.b, t.c);
                polygonEdges.emplace_back(t.c, t.a);
            } else {
                goodTriangles.push_back(t);
            }
        }

        // Sort + keep only boundary edges (count == 1) — zero heap map allocations!
        std::sort(polygonEdges.begin(), polygonEdges.end());
        size_t idx = 0;
        while (idx < polygonEdges.size()) {
            size_t next = idx + 1;
            while (next < polygonEdges.size() && polygonEdges[next] == polygonEdges[idx]) {
                ++next;
            }
            if (next - idx == 1) {
                CachedTriangle nt = makeTriangle(polygonEdges[idx].u, polygonEdges[idx].v, i, pts);
                if (!nt.degenerate) {
                    goodTriangles.push_back(nt);
                }
            }
            idx = next;
        }
        triangles.swap(goodTriangles);
    }

    std::vector<TriEdge> outEdges;
    outEdges.reserve(triangles.size() * 3);
    for (const auto& t : triangles) {
        if (t.a >= n || t.b >= n || t.c >= n) continue;
        outEdges.emplace_back(t.a, t.b);
        outEdges.emplace_back(t.b, t.c);
        outEdges.emplace_back(t.c, t.a);
    }
    std::sort(outEdges.begin(), outEdges.end());
    outEdges.erase(std::unique(outEdges.begin(), outEdges.end()), outEdges.end());

    std::vector<std::pair<int32, int32>> result;
    result.reserve(outEdges.size());
    for (const auto& e : outEdges) {
        result.emplace_back(e.u, e.v);
    }

    // Collinear fallback
    if (result.empty()) {
        std::vector<int32> order(static_cast<size_t>(n));
        std::iota(order.begin(), order.end(), 0);
        std::sort(order.begin(), order.end(), [&](int32 i, int32 j) {
            const auto& a = inputPoints[static_cast<size_t>(i)];
            const auto& b = inputPoints[static_cast<size_t>(j)];
            return (a.x != b.x) ? (a.x < b.x) : (a.y < b.y);
        });
        for (int32 i = 0; i + 1 < n; ++i) {
            result.emplace_back(std::min(order[static_cast<size_t>(i)], order[static_cast<size_t>(i + 1)]),
                                std::max(order[static_cast<size_t>(i)], order[static_cast<size_t>(i + 1)]));
        }
    }

    return result;
}

} // anonymous namespace

// ──────────────────────────────────────────────────────────────
// DungeonAbstraction Implementation
// ──────────────────────────────────────────────────────────────

DungeonAbstraction::DungeonAbstraction(Vec2 center, float64 radius)
    : m_center(center)
    , m_radius(radius)
    , m_rng(1337u)
{
}

void DungeonAbstraction::seed(uint32 s) {
    m_rng.seed(s);
}

void DungeonAbstraction::generateRooms(int32 numRooms, int32 minSize, int32 maxSize) {
    m_rooms.clear();
    if (numRooms <= 0) return;

    const int32 lo = std::max(5, std::min(minSize, maxSize));
    const int32 hi = std::max(lo, std::max(minSize, maxSize));

    std::uniform_int_distribution<int32> sizeDist(lo, hi);
    std::uniform_real_distribution<float64> unitDist(0.0, 1.0);
    std::uniform_real_distribution<float64> angleDist(0.0, 2.0 * kPi);

    m_rooms.reserve(static_cast<size_t>(numRooms));
    for (int32 i = 0; i < numRooms; ++i) {
        const int32 w = sizeDist(m_rng);
        const int32 h = sizeDist(m_rng);
        const float64 r = m_radius * std::sqrt(unitDist(m_rng));
        const float64 theta = angleDist(m_rng);

        DungeonRoom room;
        room.id = i;
        room.width = w;
        room.height = h;
        room.x = static_cast<float64>(m_center.x) + r * std::cos(theta) - static_cast<float64>(w) * 0.5;
        room.y = static_cast<float64>(m_center.y) + r * std::sin(theta) - static_cast<float64>(h) * 0.5;
        m_rooms.push_back(room);
    }
}

int32 DungeonAbstraction::separateRooms(float64 pushStrength, int32 maxIterations) {
    int32 iter = 0;
    for (; iter < maxIterations; ++iter) {
        bool separated = true;
        // Mild damping near later iterations reduces oscillation
        const float64 step = (iter > 200) ? (pushStrength * 0.75) : pushStrength;

        for (size_t i = 0; i < m_rooms.size(); ++i) {
            for (size_t j = i + 1; j < m_rooms.size(); ++j) {
                DungeonRoom& r1 = m_rooms[i];
                DungeonRoom& r2 = m_rooms[j];
                if (r1.overlaps(r2)) {
                    separated = false;
                    const Vec2 c1 = r1.center();
                    const Vec2 c2 = r2.center();
                    const float64 dx = static_cast<float64>(c1.x) - static_cast<float64>(c2.x);
                    const float64 dy = static_cast<float64>(c1.y) - static_cast<float64>(c2.y);
                    const float64 dist = std::hypot(dx, dy);

                    const float64 nx = (dist < 1e-6) ? 1.0 : (dx / dist);
                    const float64 ny = (dist < 1e-6) ? 0.0 : (dy / dist);

                    r1.x += nx * step;
                    r1.y += ny * step;
                    r2.x -= nx * step;
                    r2.y -= ny * step;
                }
            }
        }
        if (separated) {
            return iter + 1;
        }
    }
    return maxIterations;
}

void DungeonAbstraction::filterMainRooms(int32 minW, int32 minH) {
    m_mainRooms.clear();
    for (const auto& r : m_rooms) {
        if (r.width >= minW && r.height >= minH) {
            DungeonRoom copy = r;
            copy.id = static_cast<int32>(m_mainRooms.size());
            m_mainRooms.push_back(copy);
        }
    }
}

const std::vector<std::pair<int32, int32>>& DungeonAbstraction::buildMST() {
    m_mstPairs.clear();
    m_candidatePairs.clear();
    const int32 n = static_cast<int32>(m_mainRooms.size());
    if (n < 2) return m_mstPairs;

    std::vector<Point2D> pts;
    pts.reserve(static_cast<size_t>(n));
    for (const auto& r : m_mainRooms) {
        const Vec2 c = r.center();
        pts.push_back({ static_cast<float64>(c.x), static_cast<float64>(c.y) });
    }

    m_candidatePairs = computeDelaunayEdges(pts);

    struct WeightedEdge {
        int32 u;
        int32 v;
        float64 weight;
    };
    std::vector<WeightedEdge> weightedEdges;
    weightedEdges.reserve(m_candidatePairs.size());
    for (const auto& p : m_candidatePairs) {
        const Vec2 cu = m_mainRooms[static_cast<size_t>(p.first)].center();
        const Vec2 cv = m_mainRooms[static_cast<size_t>(p.second)].center();
        const float64 w = round2(std::hypot(static_cast<float64>(cv.x - cu.x),
                                            static_cast<float64>(cv.y - cu.y)));
        weightedEdges.push_back({ p.first, p.second, w });
    }

    std::sort(weightedEdges.begin(), weightedEdges.end(),
              [](const WeightedEdge& a, const WeightedEdge& b) {
                  if (a.weight != b.weight) return a.weight < b.weight;
                  if (a.u != b.u) return a.u < b.u;
                  return a.v < b.v;
              });

    DisjointSet dsu(n);
    for (const auto& e : weightedEdges) {
        if (dsu.unite(e.u, e.v)) {
            m_mstPairs.emplace_back(std::min(e.u, e.v), std::max(e.u, e.v));
            if (static_cast<int32>(m_mstPairs.size()) == n - 1) break;
        }
    }

    return m_mstPairs;
}

void DungeonAbstraction::packAlongMST(float64 minSharedEdge, float64 slideStep, bool integerSnap) {
    const int32 n = static_cast<int32>(m_mainRooms.size());
    if (n < 2) {
        m_rootRoomId = (n == 1) ? 0 : -1;
        if (n == 1 && integerSnap) {
            m_mainRooms[0].x = std::round(m_mainRooms[0].x);
            m_mainRooms[0].y = std::round(m_mainRooms[0].y);
        }
        return;
    }

    std::vector<std::vector<int32>> adj(static_cast<size_t>(n));
    for (const auto& e : m_mstPairs) {
        adj[static_cast<size_t>(e.first)].push_back(e.second);
        adj[static_cast<size_t>(e.second)].push_back(e.first);
    }

    // Pick root closest to centroid
    float64 sumX = 0.0, sumY = 0.0;
    for (const auto& r : m_mainRooms) {
        const Vec2 c = r.center();
        sumX += static_cast<float64>(c.x);
        sumY += static_cast<float64>(c.y);
    }
    const float64 avgX = sumX / static_cast<float64>(n);
    const float64 avgY = sumY / static_cast<float64>(n);

    int32 rootId = 0;
    float64 bestDist = std::hypot(static_cast<float64>(m_mainRooms[0].center().x) - avgX,
                                  static_cast<float64>(m_mainRooms[0].center().y) - avgY);
    for (int32 i = 1; i < n; ++i) {
        const Vec2 c = m_mainRooms[static_cast<size_t>(i)].center();
        const float64 d = std::hypot(static_cast<float64>(c.x) - avgX,
                                     static_cast<float64>(c.y) - avgY);
        if (d < bestDist) {
            bestDist = d;
            rootId = i;
        }
    }
    m_rootRoomId = rootId;

    // Snap root to integer coordinates before BFS so every flush neighbor aligns on exact integer tile edges
    if (integerSnap) {
        m_mainRooms[static_cast<size_t>(rootId)].x = std::round(m_mainRooms[static_cast<size_t>(rootId)].x);
        m_mainRooms[static_cast<size_t>(rootId)].y = std::round(m_mainRooms[static_cast<size_t>(rootId)].y);
    }

    std::vector<bool> isPlaced(static_cast<size_t>(n), false);
    std::vector<int32> placedIds;
    std::queue<int32> q;

    isPlaced[static_cast<size_t>(rootId)] = true;
    placedIds.push_back(rootId);
    q.push(rootId);

    while (!q.empty()) {
        const int32 parentId = q.front();
        q.pop();
        const DungeonRoom& parent = m_mainRooms[static_cast<size_t>(parentId)];

        for (int32 childId : adj[static_cast<size_t>(parentId)]) {
            if (isPlaced[static_cast<size_t>(childId)]) continue;
            DungeonRoom& child = m_mainRooms[static_cast<size_t>(childId)];

            bool snapped = snapChildToParent(parent, child, placedIds, minSharedEdge, slideStep, integerSnap);
            if (!snapped) {
                // Multi-parent fallback: try attaching flush to any already-placed room
                for (int32 altId : placedIds) {
                    if (snapChildToParent(m_mainRooms[static_cast<size_t>(altId)],
                                          child, placedIds, minSharedEdge, slideStep, integerSnap)) {
                        snapped = true;
                        break;
                    }
                }
            }
            if (!snapped && integerSnap) {
                child.x = std::round(child.x);
                child.y = std::round(child.y);
            }

            isPlaced[static_cast<size_t>(childId)] = true;
            placedIds.push_back(childId);
            q.push(childId);
        }
    }
}

bool DungeonAbstraction::snapChildToParent(const DungeonRoom& parent,
                                           DungeonRoom& child,
                                           const std::vector<int32>& placedIds,
                                           float64 minOverlap,
                                           float64 slideStep,
                                           bool integerSnap) const {
    const Vec2 pc = parent.center();
    const Vec2 cc = child.center();
    const float64 dx = static_cast<float64>(cc.x - pc.x);
    const float64 dy = static_cast<float64>(cc.y - pc.y);

    std::array<int32, 4> sides;
    if (std::abs(dx) >= std::abs(dy)) {
        sides[0] = (dx >= 0.0) ? 0 : 1;
        sides[1] = (dy >= 0.0) ? 2 : 3;
        sides[2] = (dy >= 0.0) ? 3 : 2;
        sides[3] = (dx >= 0.0) ? 1 : 0;
    } else {
        sides[0] = (dy >= 0.0) ? 2 : 3;
        sides[1] = (dx >= 0.0) ? 0 : 1;
        sides[2] = (dx >= 0.0) ? 1 : 0;
        sides[3] = (dy >= 0.0) ? 3 : 2;
    }

    const float64 origX = child.x;
    const float64 origY = child.y;

    for (int32 side : sides) {
        auto candidates = generateWallCandidates(parent, child, side, minOverlap, slideStep, integerSnap);
        for (const auto& cand : candidates) {
            child.x = cand.x;
            child.y = cand.y;
            bool overlapsAny = false;
            for (int32 pid : placedIds) {
                if (child.overlaps(m_mainRooms[static_cast<size_t>(pid)], -1e-4)) {
                    overlapsAny = true;
                    break;
                }
            }
            if (!overlapsAny) {
                return true;
            }
        }
    }

    child.x = origX;
    child.y = origY;
    return false;
}

std::vector<DungeonAbstraction::CandidatePos> DungeonAbstraction::generateWallCandidates(
    const DungeonRoom& parent,
    const DungeonRoom& child,
    int32 side,
    float64 minOverlap,
    float64 slideStep,
    bool integerSnap) const {
    std::vector<CandidatePos> candidates;
    const float64 origCx = static_cast<float64>(child.center().x);
    const float64 origCy = static_cast<float64>(child.center().y);
    const float64 step = integerSnap ? std::max(1.0, std::round(slideStep)) : std::max(0.5, slideStep);
    const float64 ov = integerSnap ? std::max(4.0, std::round(minOverlap)) : minOverlap;

    if (side == 0 || side == 1) { // right or left
        const float64 fixedX = (side == 1)
            ? (parent.x - static_cast<float64>(child.width))
            : (parent.x + static_cast<float64>(parent.width));
        float64 minY = parent.y - static_cast<float64>(child.height) + ov;
        float64 maxY = parent.y + static_cast<float64>(parent.height) - ov;
        if (integerSnap) {
            minY = std::ceil(minY);
            maxY = std::floor(maxY);
        }
        if (minY > maxY) {
            float64 midY = parent.y + static_cast<float64>(parent.height - child.height) * 0.5;
            if (integerSnap) midY = std::round(midY);
            return { { integerSnap ? std::round(fixedX) : fixedX, midY } };
        }
        for (float64 y = minY; y <= maxY + 1e-6; y += step) {
            candidates.push_back({ integerSnap ? std::round(fixedX) : fixedX, integerSnap ? std::round(y) : y });
        }
        std::sort(candidates.begin(), candidates.end(), [&](const CandidatePos& a, const CandidatePos& b) {
            const float64 da = std::abs((a.y + static_cast<float64>(child.height) * 0.5) - origCy);
            const float64 db = std::abs((b.y + static_cast<float64>(child.height) * 0.5) - origCy);
            return da < db;
        });
    } else { // bottom (2) or top (3)
        const float64 fixedY = (side == 3)
            ? (parent.y - static_cast<float64>(child.height))
            : (parent.y + static_cast<float64>(parent.height));
        float64 minX = parent.x - static_cast<float64>(child.width) + ov;
        float64 maxX = parent.x + static_cast<float64>(parent.width) - ov;
        if (integerSnap) {
            minX = std::ceil(minX);
            maxX = std::floor(maxX);
        }
        if (minX > maxX) {
            float64 midX = parent.x + static_cast<float64>(parent.width - child.width) * 0.5;
            if (integerSnap) midX = std::round(midX);
            return { { midX, integerSnap ? std::round(fixedY) : fixedY } };
        }
        for (float64 x = minX; x <= maxX + 1e-6; x += step) {
            candidates.push_back({ integerSnap ? std::round(x) : x, integerSnap ? std::round(fixedY) : fixedY });
        }
        std::sort(candidates.begin(), candidates.end(), [&](const CandidatePos& a, const CandidatePos& b) {
            const float64 da = std::abs((a.x + static_cast<float64>(child.width) * 0.5) - origCx);
            const float64 db = std::abs((b.x + static_cast<float64>(child.width) * 0.5) - origCx);
            return da < db;
        });
    }

    return candidates;
}

bool DungeonAbstraction::computeSharedEdge(const DungeonRoom& r1,
                                           const DungeonRoom& r2,
                                           Vec2& outStart,
                                           Vec2& outEnd,
                                           float64 eps) {
    const float64 r1Right = r1.x + static_cast<float64>(r1.width);
    const float64 r2Right = r2.x + static_cast<float64>(r2.width);
    if (std::abs(r1Right - r2.x) <= eps || std::abs(r2Right - r1.x) <= eps) {
        const float64 wallX = (std::abs(r1Right - r2.x) <= eps) ? r2.x : r1.x;
        const float64 yStart = std::max(r1.y, r2.y);
        const float64 yEnd = std::min(r1.y + static_cast<float64>(r1.height),
                                      r2.y + static_cast<float64>(r2.height));
        if (yEnd - yStart >= 4.0) {
            outStart = Vec2(static_cast<float32>(round2(wallX)), static_cast<float32>(round2(yStart)));
            outEnd = Vec2(static_cast<float32>(round2(wallX)), static_cast<float32>(round2(yEnd)));
            return true;
        }
    }

    const float64 r1Bottom = r1.y + static_cast<float64>(r1.height);
    const float64 r2Bottom = r2.y + static_cast<float64>(r2.height);
    if (std::abs(r1Bottom - r2.y) <= eps || std::abs(r2Bottom - r1.y) <= eps) {
        const float64 wallY = (std::abs(r1Bottom - r2.y) <= eps) ? r2.y : r1.y;
        const float64 xStart = std::max(r1.x, r2.x);
        const float64 xEnd = std::min(r1Right, r2Right);
        if (xEnd - xStart >= 4.0) {
            outStart = Vec2(static_cast<float32>(round2(xStart)), static_cast<float32>(round2(wallY)));
            outEnd = Vec2(static_cast<float32>(round2(xEnd)), static_cast<float32>(round2(wallY)));
            return true;
        }
    }

    return false;
}

void DungeonAbstraction::assignRoomRoles() {
    const int32 n = static_cast<int32>(m_mainRooms.size());
    if (n == 0) {
        m_startRoomId = -1;
        m_exitRoomId = -1;
        return;
    }
    for (auto& rm : m_mainRooms) {
        rm.role = DungeonRoomRole::Combat;
    }
    if (n == 1) {
        m_startRoomId = 0;
        m_exitRoomId = 0;
        m_mainRooms[0].role = DungeonRoomRole::Start;
        return;
    }

    // Build adjacency list from all finalized edges
    std::vector<std::vector<int32>> adj(static_cast<size_t>(n));
    for (const auto& e : m_edges) {
        adj[static_cast<size_t>(e.u)].push_back(e.v);
        adj[static_cast<size_t>(e.v)].push_back(e.u);
    }

    auto bfsFarthest = [&](int32 src, std::vector<int32>& outDist) -> int32 {
        outDist.assign(static_cast<size_t>(n), -1);
        std::queue<int32> q;
        outDist[static_cast<size_t>(src)] = 0;
        q.push(src);
        int32 farNode = src;
        while (!q.empty()) {
            const int32 u = q.front();
            q.pop();
            if (outDist[static_cast<size_t>(u)] > outDist[static_cast<size_t>(farNode)]) {
                farNode = u;
            }
            for (int32 v : adj[static_cast<size_t>(u)]) {
                if (outDist[static_cast<size_t>(v)] == -1) {
                    outDist[static_cast<size_t>(v)] = outDist[static_cast<size_t>(u)] + 1;
                    q.push(v);
                }
            }
        }
        return farNode;
    };

    // Tree diameter endpoints make ideal Start -> Exit progression
    std::vector<int32> dist;
    const int32 root = (m_rootRoomId >= 0 && m_rootRoomId < n) ? m_rootRoomId : 0;
    m_startRoomId = bfsFarthest(root, dist);
    m_exitRoomId = bfsFarthest(m_startRoomId, dist);

    m_mainRooms[static_cast<size_t>(m_startRoomId)].role = DungeonRoomRole::Start;
    m_mainRooms[static_cast<size_t>(m_exitRoomId)].role = DungeonRoomRole::Exit;

    // Assign any dead-end non-start/exit room as Treasure
    for (int32 i = 0; i < n; ++i) {
        if (i == m_startRoomId || i == m_exitRoomId) continue;
        if (adj[static_cast<size_t>(i)].size() == 1) {
            m_mainRooms[static_cast<size_t>(i)].role = DungeonRoomRole::Treasure;
        }
    }
}

const std::vector<DungeonEdge>& DungeonAbstraction::finalizeGraph(float64 loopEdgeRatio) {
    m_edges.clear();
    m_edges.reserve(m_mstPairs.size() + 4);

    // Track included pairs
    std::vector<std::pair<int32, int32>> used = m_mstPairs;
    std::sort(used.begin(), used.end());

    // 1. Add all MST edges (flagging any non-touching edge for corridor fallback)
    for (const auto& pair : m_mstPairs) {
        const DungeonRoom& r1 = m_mainRooms[static_cast<size_t>(pair.first)];
        const DungeonRoom& r2 = m_mainRooms[static_cast<size_t>(pair.second)];
        const Vec2 c1 = r1.center();
        const Vec2 c2 = r2.center();

        DungeonEdge edge;
        edge.u = pair.first;
        edge.v = pair.second;
        edge.weight = round2(std::hypot(static_cast<float64>(c2.x - c1.x),
                                        static_cast<float64>(c2.y - c1.y)));
        edge.hasSharedEdge = computeSharedEdge(r1, r2, edge.sharedStart, edge.sharedEnd);
        edge.isLoop = false;
        edge.needsCorridor = !edge.hasSharedEdge;
        m_edges.push_back(edge);
    }

    // 2. Add optional cycle/loop edges from unused pairs that naturally share a wall
    if (loopEdgeRatio > 0.0 && m_mainRooms.size() >= 3) {
        std::vector<DungeonEdge> extraShared;
        const size_t n = m_mainRooms.size();
        for (size_t i = 0; i < n; ++i) {
            for (size_t j = i + 1; j < n; ++j) {
                const auto p = std::make_pair(static_cast<int32>(i), static_cast<int32>(j));
                if (std::binary_search(used.begin(), used.end(), p)) continue;

                Vec2 s1, s2;
                if (computeSharedEdge(m_mainRooms[i], m_mainRooms[j], s1, s2)) {
                    const Vec2 c1 = m_mainRooms[i].center();
                    const Vec2 c2 = m_mainRooms[j].center();
                    DungeonEdge e;
                    e.u = p.first;
                    e.v = p.second;
                    e.weight = round2(std::hypot(static_cast<float64>(c2.x - c1.x),
                                                 static_cast<float64>(c2.y - c1.y)));
                    e.hasSharedEdge = true;
                    e.isLoop = true;
                    e.needsCorridor = false;
                    e.sharedStart = s1;
                    e.sharedEnd = s2;
                    extraShared.push_back(e);
                }
            }
        }
        if (!extraShared.empty()) {
            const size_t maxLoops = std::max<size_t>(
                1, static_cast<size_t>(std::ceil(static_cast<float64>(m_mstPairs.size()) * loopEdgeRatio))
            );
            std::shuffle(extraShared.begin(), extraShared.end(), m_rng);
            const size_t take = std::min(maxLoops, extraShared.size());
            for (size_t k = 0; k < take; ++k) {
                m_edges.push_back(extraShared[k]);
            }
        }
    }

    assignRoomRoles();
    return m_edges;
}

void DungeonAbstraction::rasterize(const std::vector<DungeonRoom>& rooms,
                                   const std::vector<DungeonEdge>& edges,
                                   int32 padding,
                                   int32 doorWidth,
                                   int32 corridorWidth,
                                   bool generateInteriorPlatforms,
                                   uint32 seedVal,
                                   std::vector<std::string>& outCharMatrix,
                                   DungeonRasterMeta& outMeta,
                                   LevelData& outLevelData,
                                   std::vector<DungeonPlatformSpan>& outPlatforms,
                                   std::vector<Vec2i>& outDoorways,
                                   int32& outCorridorCount,
                                   char wallChar,
                                   char floorChar,
                                   char emptyChar,
                                   char doorChar) {
    outCharMatrix.clear();
    outMeta = DungeonRasterMeta{};
    outLevelData = LevelData{};
    outPlatforms.clear();
    outDoorways.clear();
    outCorridorCount = 0;

    if (rooms.empty()) {
        outLevelData.width = 0;
        outLevelData.height = 0;
        return;
    }

    struct SnappedBox {
        int32 x0, y0, x1, y1;
        int32 id;
        DungeonRoomRole role;
    };

    std::vector<SnappedBox> snapped(rooms.size());
    std::unordered_map<int32, size_t> idToIdx;
    int32 minX = 0, minY = 0, maxX = 0, maxY = 0;

    for (size_t i = 0; i < rooms.size(); ++i) {
        const auto& rm = rooms[i];
        int32 x0 = static_cast<int32>(std::llround(rm.x));
        int32 y0 = static_cast<int32>(std::llround(rm.y));
        int32 x1 = static_cast<int32>(std::llround(rm.x + static_cast<float64>(rm.width)));
        int32 y1 = static_cast<int32>(std::llround(rm.y + static_cast<float64>(rm.height)));
        if (x1 <= x0 + 1) x1 = x0 + 2;
        if (y1 <= y0 + 1) y1 = y0 + 2;

        snapped[i] = { x0, y0, x1, y1, rm.id, rm.role };
        idToIdx[rm.id] = i;

        if (i == 0) {
            minX = x0; maxX = x1; minY = y0; maxY = y1;
        } else {
            minX = std::min(minX, x0); maxX = std::max(maxX, x1);
            minY = std::min(minY, y0); maxY = std::max(maxY, y1);
        }
    }

    const int32 pad = std::max(2, padding);
    minX -= pad; minY -= pad; maxX += pad; maxY += pad;

    const int32 cols = std::max(1, maxX - minX + 1);
    const int32 rows = std::max(1, maxY - minY + 1);

    outMeta.minX = minX;
    outMeta.minY = minY;
    outMeta.width = cols;
    outMeta.height = rows;

    outCharMatrix.assign(static_cast<size_t>(rows), std::string(static_cast<size_t>(cols), emptyChar));
    outLevelData.width = cols;
    outLevelData.height = rows;
    outLevelData.tiles.assign(static_cast<size_t>(rows),
                              std::vector<TileType>(static_cast<size_t>(cols), TileType::Empty));

    auto inBounds = [&](int32 r, int32 c) {
        return r >= 0 && r < rows && c >= 0 && c < cols;
    };

    auto setSolid = [&](int32 r, int32 c) {
        if (!inBounds(r, c)) return;
        outCharMatrix[static_cast<size_t>(r)][static_cast<size_t>(c)] = wallChar;
        outLevelData.tiles[static_cast<size_t>(r)][static_cast<size_t>(c)] = TileType::Solid;
    };

    auto setOpen = [&](int32 r, int32 c, char ch) {
        if (!inBounds(r, c)) return;
        outCharMatrix[static_cast<size_t>(r)][static_cast<size_t>(c)] = ch;
        outLevelData.tiles[static_cast<size_t>(r)][static_cast<size_t>(c)] = TileType::Empty;
    };

    // Track cells belonging to any room interior so corridors never overwrite room walls unnecessarily
    std::vector<std::vector<bool>> isInterior(static_cast<size_t>(rows), std::vector<bool>(static_cast<size_t>(cols), false));

    // PASS 1: Fill room interiors
    for (const auto& b : snapped) {
        const int32 cStart = b.x0 - minX, cEnd = b.x1 - minX;
        const int32 rStart = b.y0 - minY, rEnd = b.y1 - minY;
        for (int32 r = rStart + 1; r < rEnd; ++r) {
            for (int32 c = cStart + 1; c < cEnd; ++c) {
                if (inBounds(r, c)) {
                    setOpen(r, c, floorChar);
                    isInterior[static_cast<size_t>(r)][static_cast<size_t>(c)] = true;
                }
            }
        }
    }

    // PASS 2: Draw single-line perimeter walls for every room
    for (const auto& b : snapped) {
        const int32 cStart = b.x0 - minX, cEnd = b.x1 - minX;
        const int32 rStart = b.y0 - minY, rEnd = b.y1 - minY;
        for (int32 c = cStart; c <= cEnd; ++c) {
            setSolid(rStart, c);
            setSolid(rEnd, c);
        }
        for (int32 r = rStart; r <= rEnd; ++r) {
            setSolid(r, cStart);
            setSolid(r, cEnd);
        }
    }

    // PASS 3: Carve shared-wall doors OR L-shaped fallback corridors
    const int32 halfDoor = std::max(1, doorWidth / 2);
    const int32 halfCorr = std::max(1, corridorWidth / 2);

    // Track vertical door openings per room for interior landing ledges
    std::vector<std::vector<Vec2i>> roomDoorCoords(snapped.size());

    for (const auto& e : edges) {
        auto itU = idToIdx.find(e.u);
        auto itV = idToIdx.find(e.v);
        if (itU == idToIdx.end() || itV == idToIdx.end()) continue;

        const SnappedBox& u = snapped[itU->second];
        const SnappedBox& v = snapped[itV->second];
        bool carved = false;

        if (u.x1 == v.x0 || v.x1 == u.x0) {
            const int32 wallX = (u.x1 == v.x0) ? v.x0 : u.x0;
            const int32 yLo = std::max(u.y0, v.y0);
            const int32 yHi = std::min(u.y1, v.y1);
            if (yHi - yLo >= 3) {
                const int32 wallC = wallX - minX;
                const int32 midR = ((yLo + yHi) / 2) - minY;
                const int32 openStart = std::max((yLo + 1) - minY, midR - halfDoor);
                const int32 openEnd   = std::min((yHi - 1) - minY, midR + halfDoor);
                for (int32 r = openStart; r <= openEnd; ++r) {
                    setOpen(r, wallC, doorChar);
                    isInterior[static_cast<size_t>(r)][static_cast<size_t>(wallC)] = true;
                }
                const Vec2i dc(wallC, (openStart + openEnd) / 2);
                outDoorways.push_back(dc);
                roomDoorCoords[itU->second].push_back(dc);
                roomDoorCoords[itV->second].push_back(dc);
                carved = true;
            }
        } else if (u.y1 == v.y0 || v.y1 == u.y0) {
            const int32 wallY = (u.y1 == v.y0) ? v.y0 : u.y0;
            const int32 xLo = std::max(u.x0, v.x0);
            const int32 xHi = std::min(u.x1, v.x1);
            if (xHi - xLo >= 3) {
                const int32 wallR = wallY - minY;
                const int32 midC = ((xLo + xHi) / 2) - minX;
                const int32 openStart = std::max((xLo + 1) - minX, midC - halfDoor);
                const int32 openEnd   = std::min((xHi - 1) - minX, midC + halfDoor);
                for (int32 c = openStart; c <= openEnd; ++c) {
                    setOpen(wallR, c, doorChar);
                    isInterior[static_cast<size_t>(wallR)][static_cast<size_t>(c)] = true;
                }
                const Vec2i dc((openStart + openEnd) / 2, wallR);
                outDoorways.push_back(dc);
                roomDoorCoords[itU->second].push_back(dc);
                roomDoorCoords[itV->second].push_back(dc);
                carved = true;
            }
        }

        // Guaranteed connectivity fallback: carve walled L-shaped corridor between room centers
        if (!carved && !e.isLoop) {
            const int32 ucx = ((u.x0 + u.x1) / 2) - minX;
            const int32 ucy = ((u.y0 + u.y1) / 2) - minY;
            const int32 vcx = ((v.x0 + v.x1) / 2) - minX;
            const int32 vcy = ((v.y0 + v.y1) / 2) - minY;

            auto carveH = [&](int32 rCenter, int32 c0, int32 c1) {
                const int32 loC = std::min(c0, c1), hiC = std::max(c0, c1);
                for (int32 c = loC - halfCorr; c <= hiC + halfCorr; ++c) {
                    for (int32 dr = -halfCorr - 1; dr <= halfCorr + 1; ++dr) {
                        const int32 r = rCenter + dr;
                        if (!inBounds(r, c)) continue;
                        if (std::abs(dr) == halfCorr + 1) {
                            if (!isInterior[static_cast<size_t>(r)][static_cast<size_t>(c)]) {
                                setSolid(r, c);
                            }
                        } else {
                            setOpen(r, c, doorChar);
                            isInterior[static_cast<size_t>(r)][static_cast<size_t>(c)] = true;
                        }
                    }
                }
            };
            auto carveV = [&](int32 cCenter, int32 r0, int32 r1) {
                const int32 loR = std::min(r0, r1), hiR = std::max(r0, r1);
                for (int32 r = loR - halfCorr; r <= hiR + halfCorr; ++r) {
                    for (int32 dc = -halfCorr - 1; dc <= halfCorr + 1; ++dc) {
                        const int32 c = cCenter + dc;
                        if (!inBounds(r, c)) continue;
                        if (std::abs(dc) == halfCorr + 1) {
                            if (!isInterior[static_cast<size_t>(r)][static_cast<size_t>(c)]) {
                                setSolid(r, c);
                            }
                        } else {
                            setOpen(r, c, doorChar);
                            isInterior[static_cast<size_t>(r)][static_cast<size_t>(c)] = true;
                        }
                    }
                }
            };

            carveH(ucy, ucx, vcx);
            carveV(vcx, ucy, vcy);
            outDoorways.push_back(Vec2i(vcx, ucy));
            ++outCorridorCount;
        }
    }

    // PASS 4: Playable interior platforms via physics-verified ContainerGenerator
    // (C++20 port of Pygame-Platformer sami branch container_generator.py)
    if (generateInteriorPlatforms) {
        // Locate Start / Exit room centers early so we can protect spawn & AncientDoor clearance
        size_t startRoomIdx = 0;
        size_t exitRoomIdx = snapped.size() - 1;
        for (size_t i = 0; i < snapped.size(); ++i) {
            if (snapped[i].role == DungeonRoomRole::Start) startRoomIdx = i;
            if (snapped[i].role == DungeonRoomRole::Exit) exitRoomIdx = i;
        }

        for (size_t i = 0; i < snapped.size(); ++i) {
            const SnappedBox& b = snapped[i];
            const int32 roomOriginC = b.x0 - minX;
            const int32 roomOriginR = b.y0 - minY;
            const int32 roomW = (b.x1 - b.x0) + 1;
            const int32 roomH = (b.y1 - b.y0) + 1;
            const int32 innerW = roomW - 2;
            const int32 innerH = roomH - 2;
            if (innerW < 8 || innerH < 8) continue;

            ContainerConfig cfg;
            cfg.width = roomW;
            cfg.height = roomH;
            cfg.boundX = 1;
            cfg.boundYUpper = 3; // >= 2 empty tiles above full 32x32 solid platforms
            cfg.boundYLower = 1;
            cfg.minPlatformLength = (b.role == DungeonRoomRole::Combat) ? 3 : 2;
            cfg.maxPlatformLength = std::max(cfg.minPlatformLength + 1, std::min(6, innerW / 3));
            cfg.seedFromFloor = true;
            cfg.repairUnreachableTargets = true;
            cfg.seed = (seedVal ^ 0x9E3779B9u) + static_cast<uint32>(b.id * 7919 + static_cast<int32>(i) * 131);

            // Copy actual rasterized room tiles (preserves carved doorway openings!)
            cfg.baseGrid.assign(static_cast<size_t>(roomH), std::string(static_cast<size_t>(roomW), ' '));
            for (int32 lr = 0; lr < roomH; ++lr) {
                for (int32 lc = 0; lc < roomW; ++lc) {
                    const int32 gr = roomOriginR + lr;
                    const int32 gc = roomOriginC + lc;
                    if (inBounds(gr, gc) &&
                        outLevelData.tiles[static_cast<size_t>(gr)][static_cast<size_t>(gc)] != TileType::Empty) {
                        cfg.baseGrid[static_cast<size_t>(lr)][static_cast<size_t>(lc)] = '#';
                    }
                }
            }

            // Protect every doorway carved into this room with keep-out clearance
            const int32 doorPadX = std::max(2, halfDoor);
            const int32 doorPadY = std::max(3, halfDoor);
            for (const auto& dc : roomDoorCoords[i]) {
                const int32 lx = dc.x - roomOriginC;
                const int32 ly = dc.y - roomOriginR;
                ContainerRect keepOut;
                keepOut.x0 = std::max(0, lx - doorPadX);
                keepOut.x1 = std::min(roomW - 1, lx + doorPadX);
                keepOut.y0 = std::max(0, ly - doorPadY);
                keepOut.y1 = std::min(roomH - 1, ly + doorPadY);
                cfg.keepOutRects.push_back(keepOut);

                // Register standable interior tile adjacent to ANY doorway (left, right, ceiling, or floor)
                if (lx == 0 || lx == roomW - 1) {
                    const int32 tx = (lx == 0) ? 1 : (roomW - 2);
                    const int32 ty = std::clamp(ly, 1, roomH - 2);
                    cfg.targetPositions.push_back(Vec2i(tx, ty));
                } else if (ly == 0) {
                    // Ceiling exit doorway: guarantee a climbable upper ledge just below the opening
                    const int32 tx = std::clamp(lx, 2, roomW - 3);
                    const int32 ledgeY = std::min(roomH - 3, 3);
                    const int32 ledgeStart = std::clamp(tx - 1, 1, roomW - 4);
                    for (int32 c = ledgeStart; c < ledgeStart + 3; ++c) {
                        if (c >= 1 && c <= roomW - 2 && cfg.baseGrid[static_cast<size_t>(ledgeY)][static_cast<size_t>(c)] == ' ') {
                            cfg.baseGrid[static_cast<size_t>(ledgeY)][static_cast<size_t>(c)] = '#';
                            if (inBounds(roomOriginR + ledgeY, roomOriginC + c)) {
                                outLevelData.tiles[static_cast<size_t>(roomOriginR + ledgeY)][static_cast<size_t>(roomOriginC + c)] = TileType::Platform;
                                outCharMatrix[static_cast<size_t>(roomOriginR + ledgeY)][static_cast<size_t>(roomOriginC + c)] = '=';
                            }
                        }
                    }
                    outPlatforms.push_back({ roomOriginC + ledgeStart, roomOriginR + ledgeY, 3, b.id });
                    cfg.targetPositions.push_back(Vec2i(ledgeStart + 1, ledgeY - 1));
                }
            }

            // Protect Start spawn and Exit AncientDoor with compact center clearance
            // (wide enough for the Knight/Door, compact enough that platforms branch upward freely)
            if (i == startRoomIdx || i == exitRoomIdx) {
                const int32 localCenterX = roomW / 2;
                const int32 localFloorY  = roomH - 2;
                ContainerRect pad;
                pad.x0 = std::max(1, localCenterX - 1);
                pad.x1 = std::min(roomW - 2, localCenterX + 1);
                pad.y0 = std::max(1, localFloorY - 2);
                pad.y1 = roomH - 2;
                cfg.keepOutRects.push_back(pad);
                cfg.spawnPos = Vec2i(localCenterX, localFloorY);
            } else {
                cfg.spawnPos = Vec2i(roomW / 2, roomH - 2);
            }

            const ContainerResult cres = ContainerGenerator::populateContainer(cfg);

            for (const auto& p : cres.platforms) {
                const int32 gr = roomOriginR + p.y;
                const int32 gx = roomOriginC + p.x;
                for (int32 c = 0; c < p.length; ++c) {
                    const int32 gc = gx + c;
                    if (inBounds(gr, gc) &&
                        outLevelData.tiles[static_cast<size_t>(gr)][static_cast<size_t>(gc)] == TileType::Empty) {
                        outLevelData.tiles[static_cast<size_t>(gr)][static_cast<size_t>(gc)] = TileType::Platform;
                        outCharMatrix[static_cast<size_t>(gr)][static_cast<size_t>(gc)] = '=';
                    }
                }
                outPlatforms.push_back({ gx, gr, p.length, b.id });
            }
        }
    }

    // Spawn in Start room floor, Exit in Exit room floor
    size_t startIdx = 0;
    size_t exitIdx = snapped.size() - 1;
    for (size_t i = 0; i < snapped.size(); ++i) {
        if (snapped[i].role == DungeonRoomRole::Start) startIdx = i;
        if (snapped[i].role == DungeonRoomRole::Exit) exitIdx = i;
    }

    const SnappedBox& rs = snapped[startIdx];
    outLevelData.spawnPosition = Vec2i(
        ((rs.x0 + rs.x1) / 2) - minX,
        (rs.y1 - 2) - minY
    );
    const SnappedBox& re = snapped[exitIdx];
    outLevelData.exitPosition = Vec2i(
        ((re.x0 + re.x1) / 2) - minX,
        (re.y1 - 2) - minY
    );
}

std::string DungeonAbstraction::matrixToString(const std::vector<std::string>& matrix) {
    std::ostringstream oss;
    for (size_t i = 0; i < matrix.size(); ++i) {
        oss << matrix[i];
        if (i + 1 < matrix.size()) oss << '\n';
    }
    return oss.str();
}

DungeonResult DungeonAbstraction::generate(const DungeonConfig& config) {
    using Clock = std::chrono::steady_clock;
    const auto tTotalStart = Clock::now();

    DungeonResult result;
    uint32 actualSeed = config.seed;
    if (actualSeed == 0) {
        const auto now = std::chrono::high_resolution_clock::now();
        actualSeed = static_cast<uint32>(now.time_since_epoch().count() & 0x7FFFFFFFu);
        if (actualSeed == 0) actualSeed = 1u;
    }
    result.seedUsed = actualSeed;

    DungeonAbstraction dungeon(config.center, config.radius);
    dungeon.seed(actualSeed);

    auto t0 = Clock::now();
    dungeon.generateRooms(config.numRooms, config.minSize, config.maxSize);
    result.timings.sampleMs = elapsedMs(t0, Clock::now());

    t0 = Clock::now();
    result.separationIterationsUsed = dungeon.separateRooms(config.pushStrength, config.maxSeparationIterations);
    result.timings.separateMs = elapsedMs(t0, Clock::now());

    t0 = Clock::now();
    dungeon.filterMainRooms(config.minMainWidth, config.minMainHeight);
    result.timings.filterMs = elapsedMs(t0, Clock::now());

    if (dungeon.getMainRooms().empty()) {
        result.valid = false;
        result.reason = "No rooms passed main-room size filter";
        result.timings.totalMs = elapsedMs(tTotalStart, Clock::now());
        return result;
    }

    t0 = Clock::now();
    dungeon.buildMST();
    result.timings.delaunayMstMs = elapsedMs(t0, Clock::now());

    t0 = Clock::now();
    dungeon.packAlongMST(config.minSharedEdge, config.slideStep, config.integerSnapPacking);
    result.timings.packMs = elapsedMs(t0, Clock::now());

    t0 = Clock::now();
    dungeon.finalizeGraph(config.loopEdgeRatio);
    result.timings.finalizeMs = elapsedMs(t0, Clock::now());

    result.rooms = dungeon.getMainRooms();
    result.edges = dungeon.getEdges();
    result.rootRoomId = dungeon.getRootRoomId();
    result.startRoomId = dungeon.getStartRoomId();
    result.exitRoomId = dungeon.getExitRoomId();
    for (const auto& e : result.edges) {
        if (e.isLoop) ++result.loopEdgeCount;
    }

    t0 = Clock::now();
    rasterize(
        result.rooms,
        result.edges,
        config.padding,
        config.doorWidth,
        config.corridorWidth,
        config.generateInteriorPlatforms,
        actualSeed,
        result.charMatrix,
        result.meta,
        result.levelData,
        result.interiorPlatforms,
        result.doorwayCenters,
        result.corridorCount
    );
    result.timings.rasterizeMs = elapsedMs(t0, Clock::now());
    result.timings.totalMs = elapsedMs(tTotalStart, Clock::now());

    result.valid = true;
    result.reason = "OK";
    return result;
}

} // namespace APLG
