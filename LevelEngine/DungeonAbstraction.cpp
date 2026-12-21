// ============================================================
// DungeonAbstraction.cpp
//
// C++20 port of Pygame-Platformer's dungeon_abstraction module
// (branch: swayam, project/src/room/dungeon_abstraction).
// ============================================================

#include "DungeonAbstraction.h"
#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <numeric>
#include <queue>
#include <set>
#include <sstream>
#include <unordered_set>

namespace APLG {

namespace {

constexpr float64 kPi = 3.14159265358979323846;

float64 round2(float64 v) {
    return std::round(v * 100.0) / 100.0;
}

// ──────────────────────────────────────────────────────────────
// Disjoint Set (Union-Find) for Kruskal's MST
// ──────────────────────────────────────────────────────────────
class DisjointSet {
public:
    explicit DisjointSet(int32 n) : m_parent(static_cast<size_t>(n)), m_rank(static_cast<size_t>(n), 0) {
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
// Bowyer-Watson Delaunay Triangulation (zero dependencies)
// ──────────────────────────────────────────────────────────────
struct Point2D {
    float64 x = 0.0;
    float64 y = 0.0;
};

struct Triangle {
    int32 a = 0;
    int32 b = 0;
    int32 c = 0;
};

struct TriEdge {
    int32 u = 0;
    int32 v = 0;
    TriEdge(int32 p1, int32 p2) : u(std::min(p1, p2)), v(std::max(p1, p2)) {}
    bool operator==(const TriEdge& other) const { return u == other.u && v == other.v; }
    bool operator<(const TriEdge& other) const { return u < other.u || (u == other.u && v < other.v); }
};

bool inCircumcircle(const Point2D& p, const Point2D& a, const Point2D& b, const Point2D& c) {
    // Ensure counter-clockwise orientation
    const float64 cross = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);
    const Point2D& p1 = a;
    const Point2D& p2 = (cross >= 0.0) ? b : c;
    const Point2D& p3 = (cross >= 0.0) ? c : b;

    const float64 ax = p1.x - p.x;
    const float64 ay = p1.y - p.y;
    const float64 bx = p2.x - p.x;
    const float64 by = p2.y - p.y;
    const float64 cx = p3.x - p.x;
    const float64 cy = p3.y - p.y;

    const float64 det =
        (ax * ax + ay * ay) * (bx * cy - cx * by) -
        (bx * bx + by * by) * (ax * cy - cx * ay) +
        (cx * cx + cy * cy) * (ax * by - bx * ay);

    return det > 1e-12;
}

std::vector<std::pair<int32, int32>> computeDelaunayEdges(const std::vector<Point2D>& inputPoints) {
    const int32 n = static_cast<int32>(inputPoints.size());
    std::set<TriEdge> uniqueEdges;
    if (n < 2) return {};
    if (n == 2) return { {0, 1} };

    // Copy points and append a large super-triangle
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

    const int32 s0 = n;
    const int32 s1 = n + 1;
    const int32 s2 = n + 2;
    pts.push_back({ midX - 20.0 * dmax, midY - dmax });
    pts.push_back({ midX, midY + 20.0 * dmax });
    pts.push_back({ midX + 20.0 * dmax, midY - dmax });

    std::vector<Triangle> triangles;
    triangles.push_back({ s0, s1, s2 });

    for (int32 i = 0; i < n; ++i) {
        const Point2D& p = pts[static_cast<size_t>(i)];
        std::vector<Triangle> bad;
        std::vector<Triangle> good;

        for (const auto& t : triangles) {
            if (inCircumcircle(p, pts[static_cast<size_t>(t.a)],
                               pts[static_cast<size_t>(t.b)],
                               pts[static_cast<size_t>(t.c)])) {
                bad.push_back(t);
            } else {
                good.push_back(t);
            }
        }

        std::map<TriEdge, int32> edgeCounts;
        for (const auto& t : bad) {
            edgeCounts[TriEdge(t.a, t.b)]++;
            edgeCounts[TriEdge(t.b, t.c)]++;
            edgeCounts[TriEdge(t.c, t.a)]++;
        }

        for (const auto& kv : edgeCounts) {
            if (kv.second == 1) {
                good.push_back({ kv.first.u, kv.first.v, i });
            }
        }
        triangles = std::move(good);
    }

    for (const auto& t : triangles) {
        if (t.a >= n || t.b >= n || t.c >= n) continue;
        uniqueEdges.insert(TriEdge(t.a, t.b));
        uniqueEdges.insert(TriEdge(t.b, t.c));
        uniqueEdges.insert(TriEdge(t.c, t.a));
    }

    std::vector<std::pair<int32, int32>> result;
    result.reserve(uniqueEdges.size());
    for (const auto& e : uniqueEdges) {
        result.emplace_back(e.u, e.v);
    }

    // Fallback for perfectly collinear input points
    if (result.empty()) {
        std::vector<int32> order(static_cast<size_t>(n));
        std::iota(order.begin(), order.end(), 0);
        std::sort(order.begin(), order.end(), [&](int32 i, int32 j) {
            const auto& a = inputPoints[static_cast<size_t>(i)];
            const auto& b = inputPoints[static_cast<size_t>(j)];
            return (a.x != b.x) ? (a.x < b.x) : (a.y < b.y);
        });
        for (int32 i = 0; i + 1 < n; ++i) {
            int32 u = std::min(order[static_cast<size_t>(i)], order[static_cast<size_t>(i + 1)]);
            int32 v = std::max(order[static_cast<size_t>(i)], order[static_cast<size_t>(i + 1)]);
            result.emplace_back(u, v);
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

    const int32 lo = std::max(3, std::min(minSize, maxSize));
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

void DungeonAbstraction::separateRooms(float64 pushStrength, int32 maxIterations) {
    for (int32 iter = 0; iter < maxIterations; ++iter) {
        bool separated = true;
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

                    const float64 nx = (dist == 0.0) ? 1.0 : (dx / dist);
                    const float64 ny = (dist == 0.0) ? 0.0 : (dy / dist);

                    r1.x += nx * pushStrength;
                    r1.y += ny * pushStrength;
                    r2.x -= nx * pushStrength;
                    r2.y -= ny * pushStrength;
                }
            }
        }
        if (separated) break;
    }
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
    const int32 n = static_cast<int32>(m_mainRooms.size());
    if (n < 2) return m_mstPairs;

    std::vector<Point2D> pts;
    pts.reserve(static_cast<size_t>(n));
    for (const auto& r : m_mainRooms) {
        const Vec2 c = r.center();
        pts.push_back({ static_cast<float64>(c.x), static_cast<float64>(c.y) });
    }

    auto candidatePairs = computeDelaunayEdges(pts);

    struct WeightedEdge {
        int32 u;
        int32 v;
        float64 weight;
    };
    std::vector<WeightedEdge> weightedEdges;
    weightedEdges.reserve(candidatePairs.size());
    for (const auto& p : candidatePairs) {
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

void DungeonAbstraction::packAlongMST(float64 minSharedEdge, float64 slideStep) {
    const int32 n = static_cast<int32>(m_mainRooms.size());
    if (n < 2) {
        m_rootRoomId = (n == 1) ? 0 : -1;
        return;
    }

    // Build adjacency list from MST edges
    std::vector<std::vector<int32>> adj(static_cast<size_t>(n));
    for (const auto& e : m_mstPairs) {
        adj[static_cast<size_t>(e.first)].push_back(e.second);
        adj[static_cast<size_t>(e.second)].push_back(e.first);
    }

    // Choose root closest to average centroid
    float64 sumX = 0.0, sumY = 0.0;
    for (const auto& r : m_mainRooms) {
        const Vec2 c = r.center();
        sumX += static_cast<float64>(c.x);
        sumY += static_cast<float64>(c.y);
    }
    const float64 avgX = sumX / static_cast<float64>(n);
    const float64 avgY = sumY / static_cast<float64>(n);

    int32 rootId = 0;
    float64 bestDist = std::hypot(
        static_cast<float64>(m_mainRooms[0].center().x) - avgX,
        static_cast<float64>(m_mainRooms[0].center().y) - avgY
    );
    for (int32 i = 1; i < n; ++i) {
        const Vec2 c = m_mainRooms[static_cast<size_t>(i)].center();
        const float64 d = std::hypot(static_cast<float64>(c.x) - avgX, static_cast<float64>(c.y) - avgY);
        if (d < bestDist) {
            bestDist = d;
            rootId = i;
        }
    }
    m_rootRoomId = rootId;

    // BFS pack along MST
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
            snapChildToParent(parent, child, placedIds, minSharedEdge, slideStep);
            isPlaced[static_cast<size_t>(childId)] = true;
            placedIds.push_back(childId);
            q.push(childId);
        }
    }
}

void DungeonAbstraction::snapChildToParent(const DungeonRoom& parent,
                                           DungeonRoom& child,
                                           const std::vector<int32>& placedIds,
                                           float64 minOverlap,
                                           float64 slideStep) const {
    const Vec2 pc = parent.center();
    const Vec2 cc = child.center();
    const float64 dx = static_cast<float64>(cc.x - pc.x);
    const float64 dy = static_cast<float64>(cc.y - pc.y);

    // 0=right, 1=left, 2=bottom, 3=top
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
        auto candidates = generateWallCandidates(parent, child, side, minOverlap, slideStep);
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
                return;
            }
        }
    }

    // Fallback: keep original coordinates if every side candidate collides
    child.x = origX;
    child.y = origY;
}

std::vector<DungeonAbstraction::CandidatePos> DungeonAbstraction::generateWallCandidates(
    const DungeonRoom& parent,
    const DungeonRoom& child,
    int32 side,
    float64 minOverlap,
    float64 slideStep) const {
    std::vector<CandidatePos> candidates;
    const float64 origCx = static_cast<float64>(child.center().x);
    const float64 origCy = static_cast<float64>(child.center().y);
    const float64 step = std::max(0.5, slideStep);

    if (side == 0 || side == 1) { // right or left
        const float64 fixedX = (side == 1)
            ? (parent.x - static_cast<float64>(child.width))
            : (parent.x + static_cast<float64>(parent.width));
        const float64 minY = parent.y - static_cast<float64>(child.height) + minOverlap;
        const float64 maxY = parent.y + static_cast<float64>(parent.height) - minOverlap;
        if (minY > maxY) {
            const float64 midY = parent.y + (static_cast<float64>(parent.height - child.height)) * 0.5;
            return { { fixedX, midY } };
        }
        for (float64 y = minY; y <= maxY + 1e-6; y += step) {
            candidates.push_back({ fixedX, y });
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
        const float64 minX = parent.x - static_cast<float64>(child.width) + minOverlap;
        const float64 maxX = parent.x + static_cast<float64>(parent.width) - minOverlap;
        if (minX > maxX) {
            const float64 midX = parent.x + (static_cast<float64>(parent.width - child.width)) * 0.5;
            return { { midX, fixedY } };
        }
        for (float64 x = minX; x <= maxX + 1e-6; x += step) {
            candidates.push_back({ x, fixedY });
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
        if (yEnd > yStart) {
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
        if (xEnd > xStart) {
            outStart = Vec2(static_cast<float32>(round2(xStart)), static_cast<float32>(round2(wallY)));
            outEnd = Vec2(static_cast<float32>(round2(xEnd)), static_cast<float32>(round2(wallY)));
            return true;
        }
    }

    return false;
}

const std::vector<DungeonEdge>& DungeonAbstraction::finalizeGraph() {
    m_edges.clear();
    m_edges.reserve(m_mstPairs.size());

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
        m_edges.push_back(edge);
    }

    return m_edges;
}

void DungeonAbstraction::rasterize(const std::vector<DungeonRoom>& rooms,
                                   const std::vector<DungeonEdge>& edges,
                                   int32 padding,
                                   int32 doorWidth,
                                   std::vector<std::string>& outCharMatrix,
                                   DungeonRasterMeta& outMeta,
                                   LevelData& outLevelData,
                                   char wallChar,
                                   char floorChar,
                                   char emptyChar,
                                   char doorChar) {
    outCharMatrix.clear();
    outMeta = DungeonRasterMeta{};
    outLevelData = LevelData{};

    if (rooms.empty()) {
        outLevelData.width = 0;
        outLevelData.height = 0;
        return;
    }

    struct SnappedBox {
        int32 x0, y0, x1, y1;
    };

    // 1. Snap every room to integer bounds: (x0, y0, x1, y1) inclusive
    std::vector<SnappedBox> snapped(rooms.size());
    std::unordered_map<int32, size_t> idToIdx;
    int32 minX = 0, minY = 0, maxX = 0, maxY = 0;

    for (size_t i = 0; i < rooms.size(); ++i) {
        const auto& rm = rooms[i];
        int32 x0 = static_cast<int32>(std::llround(rm.x));
        int32 y0 = static_cast<int32>(std::llround(rm.y));
        int32 x1 = static_cast<int32>(std::llround(rm.x + static_cast<float64>(rm.width)));
        int32 y1 = static_cast<int32>(std::llround(rm.y + static_cast<float64>(rm.height)));
        if (x1 <= x0) x1 = x0 + 1;
        if (y1 <= y0) y1 = y0 + 1;

        snapped[i] = { x0, y0, x1, y1 };
        idToIdx[rm.id] = i;

        if (i == 0) {
            minX = x0; maxX = x1;
            minY = y0; maxY = y1;
        } else {
            minX = std::min(minX, x0);
            maxX = std::max(maxX, x1);
            minY = std::min(minY, y0);
            maxY = std::max(maxY, y1);
        }
    }

    const int32 pad = std::max(0, padding);
    minX -= pad;
    minY -= pad;
    maxX += pad;
    maxY += pad;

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

    // PASS 1: Fill room interiors ONLY (never overwrites walls)
    for (const auto& b : snapped) {
        const int32 cStart = b.x0 - minX;
        const int32 cEnd   = b.x1 - minX;
        const int32 rStart = b.y0 - minY;
        const int32 rEnd   = b.y1 - minY;
        for (int32 r = rStart + 1; r < rEnd; ++r) {
            for (int32 c = cStart + 1; c < cEnd; ++c) {
                if (inBounds(r, c)) {
                    outCharMatrix[static_cast<size_t>(r)][static_cast<size_t>(c)] = floorChar;
                    outLevelData.tiles[static_cast<size_t>(r)][static_cast<size_t>(c)] = TileType::Empty;
                }
            }
        }
    }

    // PASS 2: Draw single-line perimeter walls for every room
    for (const auto& b : snapped) {
        const int32 cStart = b.x0 - minX;
        const int32 cEnd   = b.x1 - minX;
        const int32 rStart = b.y0 - minY;
        const int32 rEnd   = b.y1 - minY;

        for (int32 c = cStart; c <= cEnd; ++c) {
            if (inBounds(rStart, c)) {
                outCharMatrix[static_cast<size_t>(rStart)][static_cast<size_t>(c)] = wallChar;
                outLevelData.tiles[static_cast<size_t>(rStart)][static_cast<size_t>(c)] = TileType::Solid;
            }
            if (inBounds(rEnd, c)) {
                outCharMatrix[static_cast<size_t>(rEnd)][static_cast<size_t>(c)] = wallChar;
                outLevelData.tiles[static_cast<size_t>(rEnd)][static_cast<size_t>(c)] = TileType::Solid;
            }
        }
        for (int32 r = rStart; r <= rEnd; ++r) {
            if (inBounds(r, cStart)) {
                outCharMatrix[static_cast<size_t>(r)][static_cast<size_t>(cStart)] = wallChar;
                outLevelData.tiles[static_cast<size_t>(r)][static_cast<size_t>(cStart)] = TileType::Solid;
            }
            if (inBounds(r, cEnd)) {
                outCharMatrix[static_cast<size_t>(r)][static_cast<size_t>(cEnd)] = wallChar;
                outLevelData.tiles[static_cast<size_t>(r)][static_cast<size_t>(cEnd)] = TileType::Solid;
            }
        }
    }

    // PASS 3: Carve openings strictly along the single shared wall line
    const int32 halfDoor = std::max(1, doorWidth / 2);

    for (const auto& e : edges) {
        auto itU = idToIdx.find(e.u);
        auto itV = idToIdx.find(e.v);
        if (itU == idToIdx.end() || itV == idToIdx.end()) continue;

        const SnappedBox& u = snapped[itU->second];
        const SnappedBox& v = snapped[itV->second];

        if (u.x1 == v.x0 || v.x1 == u.x0) {
            const int32 wallX = (u.x1 == v.x0) ? v.x0 : u.x0;
            const int32 yLo = std::max(u.y0, v.y0);
            const int32 yHi = std::min(u.y1, v.y1);
            if (yHi - yLo >= 2) {
                const int32 wallC = wallX - minX;
                const int32 midR = ((yLo + yHi) / 2) - minY;
                const int32 openStart = std::max((yLo + 1) - minY, midR - halfDoor);
                const int32 openEnd   = std::min((yHi - 1) - minY, midR + halfDoor);
                for (int32 r = openStart; r <= openEnd; ++r) {
                    if (inBounds(r, wallC)) {
                        outCharMatrix[static_cast<size_t>(r)][static_cast<size_t>(wallC)] = doorChar;
                        outLevelData.tiles[static_cast<size_t>(r)][static_cast<size_t>(wallC)] = TileType::Empty;
                    }
                }
            }
        } else if (u.y1 == v.y0 || v.y1 == u.y0) {
            const int32 wallY = (u.y1 == v.y0) ? v.y0 : u.y0;
            const int32 xLo = std::max(u.x0, v.x0);
            const int32 xHi = std::min(u.x1, v.x1);
            if (xHi - xLo >= 2) {
                const int32 wallR = wallY - minY;
                const int32 midC = ((xLo + xHi) / 2) - minX;
                const int32 openStart = std::max((xLo + 1) - minX, midC - halfDoor);
                const int32 openEnd   = std::min((xHi - 1) - minX, midC + halfDoor);
                for (int32 c = openStart; c <= openEnd; ++c) {
                    if (inBounds(wallR, c)) {
                        outCharMatrix[static_cast<size_t>(wallR)][static_cast<size_t>(c)] = doorChar;
                        outLevelData.tiles[static_cast<size_t>(wallR)][static_cast<size_t>(c)] = TileType::Empty;
                    }
                }
            }
        }
    }

    // Place spawn in room 0 center and exit in farthest room center
    const SnappedBox& r0 = snapped[0];
    outLevelData.spawnPosition = Vec2i(
        ((r0.x0 + r0.x1) / 2) - minX,
        ((r0.y0 + r0.y1) / 2) - minY
    );
    size_t farthestIdx = 0;
    float64 bestDistSq = -1.0;
    for (size_t i = 0; i < snapped.size(); ++i) {
        const float64 cx = (snapped[i].x0 + snapped[i].x1) * 0.5;
        const float64 cy = (snapped[i].y0 + snapped[i].y1) * 0.5;
        const float64 sx = (r0.x0 + r0.x1) * 0.5;
        const float64 sy = (r0.y0 + r0.y1) * 0.5;
        const float64 dsq = (cx - sx) * (cx - sx) + (cy - sy) * (cy - sy);
        if (dsq > bestDistSq) {
            bestDistSq = dsq;
            farthestIdx = i;
        }
    }
    const SnappedBox& rf = snapped[farthestIdx];
    outLevelData.exitPosition = Vec2i(
        ((rf.x0 + rf.x1) / 2) - minX,
        ((rf.y0 + rf.y1) / 2) - minY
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
    dungeon.generateRooms(config.numRooms, config.minSize, config.maxSize);
    dungeon.separateRooms(config.pushStrength, config.maxSeparationIterations);
    dungeon.filterMainRooms(config.minMainWidth, config.minMainHeight);

    if (dungeon.getMainRooms().empty()) {
        result.valid = false;
        result.reason = "No rooms passed main-room size filter";
        return result;
    }

    dungeon.buildMST();
    dungeon.packAlongMST(config.minSharedEdge, config.slideStep);
    dungeon.finalizeGraph();

    result.rooms = dungeon.getMainRooms();
    result.edges = dungeon.getEdges();
    result.rootRoomId = dungeon.getRootRoomId();

    rasterize(
        result.rooms,
        result.edges,
        config.padding,
        config.doorWidth,
        result.charMatrix,
        result.meta,
        result.levelData
    );

    result.valid = true;
    result.reason = "OK";
    return result;
}

} // namespace APLG
