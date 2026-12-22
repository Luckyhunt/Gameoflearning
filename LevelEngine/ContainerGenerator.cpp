// ============================================================
// ContainerGenerator.cpp
// ============================================================
// Pure C++20 implementation of both:
//   1. Reference-equivalent port of sami branch populate_container()
//   2. Improved physics-verified, doorway-aware populateContainer()
// ============================================================

#include "ContainerGenerator.h"
#include <algorithm>
#include <cmath>
#include <queue>
#include <random>

namespace APLG {

// ────────────────────────────────────────────────────────────
// ContainerNavGraph
// ────────────────────────────────────────────────────────────

void ContainerNavGraph::reset(int32 width, int32 height) {
    m_width  = std::max(0, width);
    m_height = std::max(0, height);
    m_nodes.clear();
    m_edges.clear();
    m_adj.clear();
    m_posToId.assign(static_cast<size_t>(m_width) * static_cast<size_t>(m_height), -1);
}

int32 ContainerNavGraph::createNode(Vec2i pos, bool isLeft, bool isRight,
                                    bool isLanding, bool isFloor, bool isTarget) {
    if (pos.x < 0 || pos.x >= m_width || pos.y < 0 || pos.y >= m_height) {
        return -1;
    }
    const int64 idx = keyFor(pos);
    const int32 existing = m_posToId[static_cast<size_t>(idx)];
    if (existing != -1) {
        auto& n = m_nodes[static_cast<size_t>(existing)];
        n.isLeft    = n.isLeft || isLeft;
        n.isRight   = n.isRight || isRight;
        n.isLanding = n.isLanding || isLanding;
        n.isFloor   = n.isFloor || isFloor;
        n.isTarget  = n.isTarget || isTarget;
        return existing;
    }

    const int32 id = static_cast<int32>(m_nodes.size());
    ContainerNavNode n;
    n.id        = id;
    n.pos       = pos;
    n.isLeft    = isLeft;
    n.isRight   = isRight;
    n.isLanding = isLanding;
    n.isFloor   = isFloor;
    n.isTarget  = isTarget;
    m_nodes.push_back(n);
    m_adj.emplace_back();
    m_posToId[static_cast<size_t>(idx)] = id;
    return id;
}

bool ContainerNavGraph::nodeExists(Vec2i pos) const {
    return getNodeIdByPos(pos) != -1;
}

int32 ContainerNavGraph::getNodeIdByPos(Vec2i pos) const {
    if (pos.x < 0 || pos.x >= m_width || pos.y < 0 || pos.y >= m_height) {
        return -1;
    }
    return m_posToId[static_cast<size_t>(keyFor(pos))];
}

ContainerNavNode* ContainerNavGraph::getNode(int32 id) {
    if (id < 0 || id >= static_cast<int32>(m_nodes.size())) return nullptr;
    return &m_nodes[static_cast<size_t>(id)];
}

const ContainerNavNode* ContainerNavGraph::getNode(int32 id) const {
    if (id < 0 || id >= static_cast<int32>(m_nodes.size())) return nullptr;
    return &m_nodes[static_cast<size_t>(id)];
}

bool ContainerNavGraph::edgeExists(int32 from, int32 to) const {
    if (from < 0 || from >= static_cast<int32>(m_adj.size())) return false;
    for (int32 nb : m_adj[static_cast<size_t>(from)]) {
        if (nb == to) return true;
    }
    return false;
}

void ContainerNavGraph::createEdge(int32 from, int32 to, ContainerEdgeType type, bool bidirectional) {
    if (from < 0 || to < 0 || from == to) return;
    if (from >= static_cast<int32>(m_nodes.size()) || to >= static_cast<int32>(m_nodes.size())) return;

    if (!edgeExists(from, to)) {
        m_adj[static_cast<size_t>(from)].push_back(to);
        m_edges.push_back({ from, to, type, bidirectional });
    }
    if (bidirectional && !edgeExists(to, from)) {
        m_adj[static_cast<size_t>(to)].push_back(from);
        m_edges.push_back({ to, from, type, true });
    }
}

void ContainerNavGraph::deleteEdge(int32 from, int32 to) {
    if (from < 0 || from >= static_cast<int32>(m_adj.size())) return;
    auto& list = m_adj[static_cast<size_t>(from)];
    list.erase(std::remove(list.begin(), list.end(), to), list.end());
    m_edges.erase(
        std::remove_if(m_edges.begin(), m_edges.end(),
                       [from, to](const ContainerNavEdge& e) {
                           return e.from == from && e.to == to;
                       }),
        m_edges.end());
}

std::vector<int32> ContainerNavGraph::getNeighbors(int32 nodeId) const {
    if (nodeId < 0 || nodeId >= static_cast<int32>(m_adj.size())) return {};
    return m_adj[static_cast<size_t>(nodeId)];
}

std::vector<bool> ContainerNavGraph::bfsReachable(const std::vector<int32>& startNodes) const {
    std::vector<bool> visited(m_nodes.size(), false);
    std::queue<int32> q;
    for (int32 s : startNodes) {
        if (s >= 0 && s < static_cast<int32>(m_nodes.size()) && !visited[static_cast<size_t>(s)]) {
            visited[static_cast<size_t>(s)] = true;
            q.push(s);
        }
    }
    while (!q.empty()) {
        int32 cur = q.front();
        q.pop();
        for (int32 nb : m_adj[static_cast<size_t>(cur)]) {
            if (!visited[static_cast<size_t>(nb)]) {
                visited[static_cast<size_t>(nb)] = true;
                q.push(nb);
            }
        }
    }
    return visited;
}

// ────────────────────────────────────────────────────────────
// Internal Helpers
// ────────────────────────────────────────────────────────────

namespace {

inline bool isSolidCell(const std::vector<std::string>& grid, int32 x, int32 y) {
    if (y < 0 || y >= static_cast<int32>(grid.size())) return true;
    const auto& row = grid[static_cast<size_t>(y)];
    if (x < 0 || x >= static_cast<int32>(row.size())) return true;
    const char ch = row[static_cast<size_t>(x)];
    return ch == '#' || ch == 'G';
}

inline void paintPlatform(std::vector<std::string>& grid, int32 x, int32 y, int32 length) {
    if (y < 0 || y >= static_cast<int32>(grid.size())) return;
    auto& row = grid[static_cast<size_t>(y)];
    for (int32 i = 0; i < length; ++i) {
        const int32 cx = x + i;
        if (cx >= 0 && cx < static_cast<int32>(row.size())) {
            row[static_cast<size_t>(cx)] = 'G';
        }
    }
}

inline ContainerPlatform storePlatform(int32 x, int32 y, int32 length,
                                       int32 boundX, int32 boundYUpper, int32 boundYLower,
                                       ContainerNavGraph& graph, bool isAnchor = false) {
    const int32 n1 = graph.createNode(Vec2i(x, y - 1), true, length == 1, false, isAnchor, false);
    int32 n2 = n1;
    if (length > 1) {
        n2 = graph.createNode(Vec2i(x + length - 1, y - 1), false, true, false, isAnchor, false);
    }

    ContainerPlatform p;
    p.x         = x;
    p.y         = y;
    p.length    = length;
    p.connected = 0;
    p.boundXMin = x - boundX;
    p.boundXMax = x + length - 1 + boundX;
    p.boundYMin = y - boundYUpper;
    p.boundYMax = y + boundYLower;
    p.leftNode  = n1;
    p.rightNode = n2;
    p.isAnchor  = isAnchor;
    return p;
}

inline bool aabbHitsSolid(const std::vector<std::string>& grid,
                          float32 cx, float32 cy,
                          float32 halfW, float32 halfH,
                          float32 tileSize) {
    // Shrink by a tiny epsilon so exact edge contact doesn't false-positive
    const float32 eps = 0.05f;
    const float32 left   = cx - halfW + eps;
    const float32 right  = cx + halfW - eps;
    const float32 top    = cy - halfH + eps;
    const float32 bottom = cy + halfH - eps;

    const int32 c0 = static_cast<int32>(std::floor(left / tileSize));
    const int32 c1 = static_cast<int32>(std::floor(right / tileSize));
    const int32 r0 = static_cast<int32>(std::floor(top / tileSize));
    const int32 r1 = static_cast<int32>(std::floor(bottom / tileSize));

    for (int32 r = r0; r <= r1; ++r) {
        for (int32 c = c0; c <= c1; ++c) {
            if (isSolidCell(grid, c, r)) {
                return true;
            }
        }
    }
    return false;
}

inline void addCandidateTilesRef(ContainerEllipse& ellipse,
                                 const std::vector<std::string>& grid,
                                 float32 refTileSize) {
    const int32 sourceY = ellipse.sourceTile.y;
    const float32 centerX = ellipse.centerPx.x;
    const float32 centerY = ellipse.centerPx.y;
    const float32 a = ellipse.widths[0] * 0.5f;
    const float32 b = ellipse.heights[0] * 0.5f;

    const int32 rows = static_cast<int32>(grid.size());
    const int32 cols = rows > 0 ? static_cast<int32>(grid[0].size()) : 0;

    int32 minX = std::max(0, static_cast<int32>(std::floor((centerX - a) / refTileSize)));
    int32 maxX = std::min(cols - 1, static_cast<int32>(std::floor((centerX + a) / refTileSize)));
    int32 minY = std::max(0, static_cast<int32>(std::floor((centerY - b) / refTileSize)));
    int32 maxY = std::min(rows - 1, static_cast<int32>(std::floor((centerY + b) / refTileSize)));

    for (int32 ty = minY; ty <= maxY; ++ty) {
        for (int32 tx = minX; tx <= maxX; ++tx) {
            if (grid[static_cast<size_t>(ty)][static_cast<size_t>(tx)] != 'G') continue;
            if (ty > sourceY) continue;
            const float32 px = tx * refTileSize + refTileSize * 0.5f;
            const float32 py = ty * refTileSize + refTileSize * 0.5f;
            const float32 val = ((px - centerX) * (px - centerX)) / (a * a) +
                                ((py - centerY) * (py - centerY)) / (b * b);
            if (val < 1.0f) {
                ellipse.candidateTiles.push_back(Vec2i(tx, ty));
            }
        }
    }
}

inline void classifyCandidateTilesRef(ContainerEllipse& ellipse, float32 refTileSize) {
    const int32 sourceX = ellipse.sourceTile.x;
    const int32 sourceY = ellipse.sourceTile.y;
    const float32 centerX = ellipse.centerPx.x;
    const float32 centerY = ellipse.centerPx.y;
    const float32 a = ellipse.widths[1] * 0.5f;
    const float32 b = ellipse.heights[1] * 0.5f;

    for (const auto& t : ellipse.candidateTiles) {
        const float32 px = t.x * refTileSize + refTileSize * 0.5f;
        const float32 py = t.y * refTileSize + refTileSize * 0.5f;
        const float32 val = ((px - centerX) * (px - centerX)) / (a * a) +
                            ((py - centerY) * (py - centerY)) / (b * b);
        if (val >= 1.0f && t.y != sourceY) {
            ellipse.blockingTiles.push_back(t);
        } else if (t.x != sourceX) {
            ellipse.intermediateTiles.push_back(t);
        }
    }
}

inline int32 prunePassingEdges(ContainerNavGraph& graph,
                               const std::vector<ContainerPlatform>& platforms) {
    int32 pruned = 0;
    for (const auto& p : platforms) {
        if (p.length == 1) continue;
        const auto* leftNode  = graph.getNode(p.leftNode);
        const auto* rightNode = graph.getNode(p.rightNode);
        if (!leftNode || !rightNode) continue;

        const auto leftNeighbors = graph.getNeighbors(leftNode->id);
        for (int32 nbId : leftNeighbors) {
            const auto* nb = graph.getNode(nbId);
            if (!nb) continue;
            if (leftNode->pos.x - nb->pos.x < 0) {
                if (nb->id == rightNode->id || leftNode->pos.x - nb->pos.x == -1) continue;
                if (graph.edgeExists(leftNode->id, nb->id)) {
                    graph.deleteEdge(leftNode->id, nb->id);
                    ++pruned;
                }
                if (graph.edgeExists(nb->id, leftNode->id)) {
                    graph.deleteEdge(nb->id, leftNode->id);
                    ++pruned;
                }
            }
        }

        const auto rightNeighbors = graph.getNeighbors(rightNode->id);
        for (int32 nbId : rightNeighbors) {
            const auto* nb = graph.getNode(nbId);
            if (!nb) continue;
            if (nb->pos.x - rightNode->pos.x < 0) {
                if (nb->id == leftNode->id || nb->pos.x - rightNode->pos.x == -1) continue;
                if (graph.edgeExists(rightNode->id, nb->id)) {
                    graph.deleteEdge(rightNode->id, nb->id);
                    ++pruned;
                }
                if (graph.edgeExists(nb->id, rightNode->id)) {
                    graph.deleteEdge(nb->id, rightNode->id);
                    ++pruned;
                }
            }
        }
    }
    return pruned;
}

inline void createPlatformEdges(const std::vector<ContainerPlatform>& platforms,
                                ContainerNavGraph& graph) {
    for (const auto& p : platforms) {
        int32 nodeIdx = p.leftNode;
        const int32 y = p.y - 1;
        for (int32 x = p.x + 1; x < p.x + p.length; ++x) {
            const int32 temp = graph.getNodeIdByPos(Vec2i(x, y));
            if (temp != -1) {
                graph.createEdge(nodeIdx, temp, ContainerEdgeType::Walk, true);
                nodeIdx = temp;
            }
        }
    }
}

} // anonymous namespace

// ────────────────────────────────────────────────────────────
// Overlap Checks
// ────────────────────────────────────────────────────────────

bool ContainerGenerator::validPlatformReference(int32 x, int32 y, int32 length,
                                                  const std::vector<ContainerPlatform>& platforms,
                                                  int32 boundX, int32 boundYUpper, int32 boundYLower) {
    for (const auto& p : platforms) {
        // Matches Python container_generator.py valid_platform() semantics
        const int32 pBoundX0 = p.x - boundX;
        const int32 pBoundX1 = p.x + p.length;
        const int32 pBoundYLower = p.y + boundYLower;
        const int32 pBoundYUpper = p.y - boundYUpper;

        const bool cond1 = (x + length - 1 >= pBoundX0 && x <= pBoundX1) &&
                           (y <= pBoundYLower && y >= pBoundYUpper);
        const bool cond2 = (p.x + p.length - 1 >= x - boundX && p.x <= x + length) &&
                           (p.y <= y + boundYLower && p.y >= y - boundYUpper);
        if (cond1 || cond2) {
            return false;
        }
    }
    return true;
}

bool ContainerGenerator::validPlatform(int32 x, int32 y, int32 length,
                                       const std::vector<ContainerPlatform>& platforms,
                                       const ContainerConfig& config,
                                       const std::vector<std::string>& grid) {
    if (length < 1) return false;
    if (x < 1 || x + length > config.width - 1) return false;
    if (y < 2 || y > config.height - 2) return false;

    // Respect keep-out rectangles (doorways, spawn, exit)
    for (const auto& r : config.keepOutRects) {
        if (r.overlapsSpan(x, y, length)) return false;
    }

    // Never overwrite existing solid walls/platforms or leave player space blocked directly above
    for (int32 i = 0; i < length; ++i) {
        const int32 cx = x + i;
        if (isSolidCell(grid, cx, y)) return false;
        if (isSolidCell(grid, cx, y - 1)) return false;
    }

    // Clean inclusive AABB padding check against existing platforms
    const int32 xMin = x - config.boundX;
    const int32 xMax = x + length - 1 + config.boundX;
    const int32 yMin = y - config.boundYUpper;
    const int32 yMax = y + config.boundYLower;

    for (const auto& p : platforms) {
        const int32 px0 = p.x;
        const int32 px1 = p.x + p.length - 1;
        const bool overlapX = !(px1 < xMin || px0 > xMax);
        const bool overlapY = !(p.y < yMin || p.y > yMax);

        const bool overlapRevX = !(x + length - 1 < p.boundXMin || x > p.boundXMax);
        const bool overlapRevY = !(y < p.boundYMin || y > p.boundYMax);

        if ((overlapX && overlapY) || (overlapRevX && overlapRevY)) {
            return false;
        }
    }

    return true;
}

// ────────────────────────────────────────────────────────────
// Physics-Verified Jump Reachability (Actual Godot Physics)
// ────────────────────────────────────────────────────────────

bool ContainerGenerator::canPlayerJumpBetween(Vec2i fromStandTile,
                                              Vec2i toStandTile,
                                              const std::vector<std::string>& grid,
                                              const ContainerPhysicsConfig& physics) {
    if (fromStandTile == toStandTile) return true;

    const float32 ts    = physics.tileSize;
    const float32 halfW = physics.playerWidth * 0.5f;
    const float32 halfH = physics.playerHeight * 0.5f;
    const float32 dt    = std::max(1.0f / 240.0f, physics.simDt);

    // Quick analytical rejection: too high or too far horizontally
    const float32 dyPx = static_cast<float32>(toStandTile.y - fromStandTile.y) * ts;
    const float32 maxRisePx = physics.maxJumpHeightPx();
    if (-dyPx > maxRisePx + 2.0f) {
        return false;
    }

    // Target stand tile must be empty and rest on solid ground
    if (isSolidCell(grid, toStandTile.x, toStandTile.y) ||
        !isSolidCell(grid, toStandTile.x, toStandTile.y + 1)) {
        return false;
    }

    const int32 dir = (toStandTile.x > fromStandTile.x) ? 1 :
                      (toStandTile.x < fromStandTile.x) ? -1 : 0;

    // Exact takeoff position: center-bottom resting on top edge of source platform
    const float32 startY = static_cast<float32>(fromStandTile.y + 1) * ts - halfH;
    const float32 targetFloorY = static_cast<float32>(toStandTile.y + 1) * ts;
    const float32 targetMinX = static_cast<float32>(toStandTile.x) * ts;
    const float32 targetMaxX = static_cast<float32>(toStandTile.x + 1) * ts;

    // Start closer to the leading edge of the source tile for realistic player jumps
    const float32 startX = static_cast<float32>(fromStandTile.x) * ts + ts * 0.5f +
                           static_cast<float32>(dir) * (ts * 0.25f);

    // Reject if starting posture itself is blocked
    if (aabbHitsSolid(grid, startX, startY, halfW, halfH, ts)) {
        return false;
    }

    // Test a small fan of horizontal speed fractions (handles vertical/short hops cleanly)
    const float32 speedFractions[] = { 1.0f, 0.72f, 0.45f, 0.20f };
    const int32 maxSteps = static_cast<int32>(std::ceil(physics.maxSimTime / dt));

    for (float32 frac : speedFractions) {
        float32 vx = static_cast<float32>(dir) * physics.moveSpeed * frac;
        if (dir == 0) {
            // Straight-up jump / slight horizontal nudge not needed unless moving off edge
            vx = 0.0f;
        }
        float32 x = startX;
        float32 y = startY;
        float32 vy = physics.jumpVelocity;

        for (int32 step = 0; step < maxSteps; ++step) {
            vy += physics.gravity * dt;

            // Horizontal substep
            const float32 nextX = x + vx * dt;
            if (aabbHitsSolid(grid, nextX, y, halfW, halfH, ts)) {
                // Blocked horizontally by a wall or platform side
                break;
            }
            x = nextX;

            // Vertical substep
            const float32 nextY = y + vy * dt;
            if (vy < 0.0f) {
                if (aabbHitsSolid(grid, x, nextY, halfW, halfH, ts)) {
                    // Hit solid ceiling/platform underside (one_way = false)
                    vy = 0.0f;
                    continue;
                }
                y = nextY;
            } else {
                if (aabbHitsSolid(grid, x, nextY, halfW, halfH, ts)) {
                    // Landed on top of something — check if it matches target tile
                    const float32 feetY = nextY + halfH;
                    if (std::abs(feetY - targetFloorY) <= ts * 0.65f &&
                        x + halfW >= targetMinX + 2.0f &&
                        x - halfW <= targetMaxX - 2.0f) {
                        return true;
                    }
                    break;
                }
                y = nextY;
            }

            // Bail if fallen well below target floor
            if (y - halfH > targetFloorY + ts) {
                break;
            }
        }
    }

    return false;
}

// ────────────────────────────────────────────────────────────
// 1. Reference-Equivalent Port (sami branch)
// ────────────────────────────────────────────────────────────

ContainerResult ContainerGenerator::populateContainerReference(int32 width,
                                                               int32 height,
                                                               uint32 seed) {
    ContainerResult res;
    res.seedUsed = seed;
    std::mt19937 rng(seed != 0 ? seed : 1337u);

    const int32 w = std::max(10, width);
    const int32 h = std::max(10, height);
    const float32 refTileSize = 30.0f; // Matches Pygame settings.TILE_SIZE

    res.grid.assign(static_cast<size_t>(h), std::string(static_cast<size_t>(w), ' '));
    for (int32 r = 0; r < h; ++r) {
        if (r == 0 || r == h - 1) {
            res.grid[static_cast<size_t>(r)].assign(static_cast<size_t>(w), '#');
        } else {
            res.grid[static_cast<size_t>(r)][0] = '#';
            res.grid[static_cast<size_t>(r)][static_cast<size_t>(w - 1)] = '#';
        }
    }

    res.graph.reset(w, h);

    const int32 playerX = w / 3;
    const int32 playerY = h / 2;
    res.playerPos = Vec2i(playerX, playerY);
    res.grid[static_cast<size_t>(playerY)][static_cast<size_t>(playerX)] = 'P';

    const int32 floorRow = std::min(h - 2, playerY + 2);
    const int32 floorLen = std::min(4, w - 2 - playerX);
    paintPlatform(res.grid, playerX, floorRow, floorLen);

    ContainerPlatform startPlat = storePlatform(playerX, floorRow, floorLen, 1, 2, 1, res.graph, true);
    res.platforms.push_back(startPlat);
    std::vector<size_t> active = { 0 };

    std::uniform_int_distribution<int32> countDist(8, 12);
    const int32 targetCount = countDist(rng);
    res.targetPlatformCount = targetCount;

    const int32 dxChoices[6] = { -4, -3, -2, 2, 3, 4 };
    std::uniform_int_distribution<int32> dxIdxDist(0, 5);
    std::uniform_int_distribution<int32> dyDist(-2, 2);
    std::uniform_int_distribution<int32> lenDist(1, 4);

    int32 attempts = 0;
    while (static_cast<int32>(res.platforms.size()) <= targetCount - 1 && attempts <= 100 && !active.empty()) {
        ++attempts;

        const int32 dx = dxChoices[dxIdxDist(rng)];
        const int32 dy = dyDist(rng);
        const int32 pLen = lenDist(rng);

        std::uniform_int_distribution<size_t> activePick(0, active.size() - 1);
        const size_t activeSlot = activePick(rng);
        const size_t parentIdx = active[activeSlot];
        const auto& parent = res.platforms[parentIdx];

        const int32 newX = (dx < 0) ? (parent.x + dx - pLen) : (parent.x + dx + parent.length);
        const int32 newY = parent.y + dy;

        if (newX < 2 || newX + pLen > w - 2) continue;
        if (newY < 2 || newY > h - 2) continue;

        if (validPlatformReference(newX, newY, pLen, res.platforms, 1, 2, 1)) {
            paintPlatform(res.grid, newX, newY, pLen);
            ContainerPlatform plat = storePlatform(newX, newY, pLen, 1, 2, 1, res.graph, false);
            const size_t newIdx = res.platforms.size();
            res.platforms.push_back(plat);
            active.push_back(newIdx);
            res.platforms[parentIdx].connected += 1;
            if (res.platforms[parentIdx].connected == 2) {
                active.erase(active.begin() + static_cast<ptrdiff_t>(activeSlot));
            }
        }
    }
    res.attemptsUsed = attempts;

    // Reference landing nodes & edges (bounds-safe against C++ UB)
    for (const auto& p : res.platforms) {
        const int32 endpoints[2] = { p.leftNode, p.rightNode };
        const int32 sideDir[2]   = { -1, 1 };
        for (int s = 0; s < 2; ++s) {
            const auto* node = res.graph.getNode(endpoints[s]);
            if (!node) continue;
            const int32 lx = node->pos.x + sideDir[s];
            if (lx < 0 || lx >= w) continue;
            for (int32 ly = node->pos.y + 1; ly < h; ++ly) {
                if (res.grid[static_cast<size_t>(ly)][static_cast<size_t>(lx)] == 'G') {
                    const int32 landId = res.graph.createNode(Vec2i(lx, ly - 1), false, false, true);
                    const bool bidir = std::abs(ly - node->pos.y) <= 4;
                    res.graph.createEdge(node->id, landId, ContainerEdgeType::Drop, bidir);
                    break;
                }
            }
        }
    }

    // Reference concentric ellipses (7x9, 6x8, 5x7 tiles)
    auto makeEllipse = [&](int32 sx, int32 sy, int32 cxTile) {
        ContainerEllipse e;
        e.sourceTile = Vec2i(sx, sy);
        e.centerPx = Vec2(
            cxTile * refTileSize + refTileSize * 0.5f,
            sy * refTileSize + refTileSize * 0.5f
        );
        e.widths[0]  = refTileSize * 7.0f;
        e.widths[1]  = refTileSize * 6.0f;
        e.widths[2]  = refTileSize * 5.0f;
        e.heights[0] = refTileSize * 9.0f;
        e.heights[1] = refTileSize * 8.0f;
        e.heights[2] = refTileSize * 7.0f;
        addCandidateTilesRef(e, res.grid, refTileSize);
        classifyCandidateTilesRef(e, refTileSize);
        res.ellipses.push_back(std::move(e));
    };

    for (const auto& p : res.platforms) {
        makeEllipse(p.x, p.y, p.x - 3);
    }
    for (const auto& p : res.platforms) {
        const int32 rx = p.x + p.length - 1;
        makeEllipse(rx, p.y, rx + 3);
    }

    // Reference jump edges
    for (const auto& e : res.ellipses) {
        const int32 srcId = res.graph.getNodeIdByPos(Vec2i(e.sourceTile.x, e.sourceTile.y - 1));
        if (srcId == -1) continue;
        for (const auto& t : e.intermediateTiles) {
            const int32 dstId = res.graph.getNodeIdByPos(Vec2i(t.x, t.y - 1));
            if (dstId == -1 || res.graph.edgeExists(srcId, dstId)) continue;
            const auto* dst = res.graph.getNode(dstId);
            if (!dst) continue;
            if (dst->isLanding && !(dst->isLeft || dst->isRight)) continue;
            if (std::abs(t.x - e.sourceTile.x) == 6 && t.y == e.sourceTile.y) {
                if (e.blockingTiles.empty()) {
                    res.graph.createEdge(srcId, dstId, ContainerEdgeType::Jump, false);
                    ++res.jumpEdgesCreated;
                }
            } else {
                res.graph.createEdge(srcId, dstId, ContainerEdgeType::Jump, false);
                ++res.jumpEdgesCreated;
            }
        }
    }

    res.edgesPruned = prunePassingEdges(res.graph, res.platforms);
    createPlatformEdges(res.platforms, res.graph);

    const auto reachable = res.graph.bfsReachable({ res.platforms[0].leftNode });
    res.reachableNodeCount = static_cast<int32>(std::count(reachable.begin(), reachable.end(), true));
    return res;
}

// ────────────────────────────────────────────────────────────
// 2. Improved Physics-Verified, Doorway-Aware Generator
// ────────────────────────────────────────────────────────────

ContainerResult ContainerGenerator::populateContainer(const ContainerConfig& config) {
    ContainerResult res;
    res.seedUsed = config.seed != 0 ? config.seed : 1337u;
    std::mt19937 rng(res.seedUsed);

    const int32 w = std::max(8, config.width);
    const int32 h = std::max(8, config.height);

    // Initialize grid from caller's baseGrid or create a closed '#' room
    if (static_cast<int32>(config.baseGrid.size()) == h && !config.baseGrid.empty() &&
        static_cast<int32>(config.baseGrid[0].size()) == w) {
        res.grid = config.baseGrid;
    } else {
        res.grid.assign(static_cast<size_t>(h), std::string(static_cast<size_t>(w), ' '));
        for (int32 r = 0; r < h; ++r) {
            if (r == 0 || r == h - 1) {
                res.grid[static_cast<size_t>(r)].assign(static_cast<size_t>(w), '#');
            } else {
                res.grid[static_cast<size_t>(r)][0] = '#';
                res.grid[static_cast<size_t>(r)][static_cast<size_t>(w - 1)] = '#';
            }
        }
    }

    res.graph.reset(w, h);

    const int32 innerW = std::max(1, w - 2);
    const int32 innerH = std::max(1, h - 2);
    const int32 area = innerW * innerH;

    // Area-scaled platform count when not explicitly overridden
    const int32 autoMin = std::clamp(area / 65, 3, 18);
    const int32 autoMax = std::clamp(area / 38, autoMin + 2, 26);
    const int32 minCount = config.minPlatformCount > 0 ? config.minPlatformCount : autoMin;
    const int32 maxCount = config.maxPlatformCount > 0 ? std::max(minCount, config.maxPlatformCount) : autoMax;

    std::uniform_int_distribution<int32> countDist(minCount, maxCount);
    const int32 targetCount = countDist(rng);
    res.targetPlatformCount = targetCount;

    const int32 maxAttempts = config.maxAttempts > 0
        ? config.maxAttempts
        : std::max(180, targetCount * 24);

    const int32 minLen = std::max(2, std::min(config.minPlatformLength, innerW - 2));
    const int32 maxLen = std::max(minLen, std::min(config.maxPlatformLength, innerW - 2));

    // Step 1: Build anchor platforms so rooms connect from the actual floor / spawn
    std::vector<size_t> active;
    std::vector<int32> startNodeIds;

    auto addFloorAnchors = [&]() {
        const int32 floorRow = h - 1;
        int32 runStart = -1;
        for (int32 x = 1; x <= w - 2; ++x) {
            const bool standable = isSolidCell(res.grid, x, floorRow) &&
                                   !isSolidCell(res.grid, x, floorRow - 1);
            if (standable && runStart == -1) {
                runStart = x;
            } else if (!standable && runStart != -1) {
                const int32 runLen = x - runStart;
                const int32 leftId = res.graph.createNode(Vec2i(runStart, floorRow - 1), true, runLen == 1, false, true);
                int32 prev = leftId;
                for (int32 fx = runStart + 1; fx < x; ++fx) {
                    const int32 cur = res.graph.createNode(Vec2i(fx, floorRow - 1), false, fx == x - 1, false, true);
                    res.graph.createEdge(prev, cur, ContainerEdgeType::Walk, true);
                    prev = cur;
                }
                if (startNodeIds.empty()) startNodeIds.push_back(leftId);
                runStart = -1;
            }
        }
        if (runStart != -1) {
            const int32 x = w - 1;
            const int32 runLen = x - runStart;
            const int32 leftId = res.graph.createNode(Vec2i(runStart, floorRow - 1), true, runLen == 1, false, true);
            int32 prev = leftId;
            for (int32 fx = runStart + 1; fx < x; ++fx) {
                const int32 cur = res.graph.createNode(Vec2i(fx, floorRow - 1), false, fx == x - 1, false, true);
                res.graph.createEdge(prev, cur, ContainerEdgeType::Walk, true);
                prev = cur;
            }
            if (startNodeIds.empty()) startNodeIds.push_back(leftId);
        }
    };

    if (config.seedFromFloor) {
        addFloorAnchors();
    }

    // Seed first climbable platform reachable from the floor (or spawn)
    if (config.spawnPos.x > 0 && config.spawnPos.y > 0) {
        res.playerPos = config.spawnPos;
        const int32 spawnFloorY = std::min(h - 2, config.spawnPos.y + 1);
        if (!isSolidCell(res.grid, config.spawnPos.x, spawnFloorY)) {
            startNodeIds.push_back(res.graph.createNode(config.spawnPos, false, false, false, true));
        } else {
            startNodeIds.push_back(res.graph.createNode(config.spawnPos, false, false, false, true));
        }
    } else {
        res.playerPos = Vec2i(w / 2, h - 2);
    }

    // Pick seed platform(s) within single-jump height (2..3 tiles) above the bottom floor
    const int32 seedY = std::max(2, h - 4);
    const int32 seedLen = std::clamp(std::max(3, minLen), minLen, maxLen);
    std::vector<int32> seedCandidatesX = { w / 2 - seedLen / 2, 2, w - 2 - seedLen, w / 3 };
    for (int32 sx : seedCandidatesX) {
        sx = std::clamp(sx, 1, w - 1 - seedLen);
        if (validPlatform(sx, seedY, seedLen, res.platforms, config, res.grid)) {
            paintPlatform(res.grid, sx, seedY, seedLen);
            ContainerPlatform sp = storePlatform(sx, seedY, seedLen, config.boundX,
                                                 config.boundYUpper, config.boundYLower,
                                                 res.graph, true);
            active.push_back(res.platforms.size());
            res.platforms.push_back(sp);
            if (startNodeIds.empty()) startNodeIds.push_back(sp.leftNode);
            break;
        }
    }

    // Fallback: if seedY was blocked by a doorway keep-out, try one row higher/lower
    if (res.platforms.empty()) {
        for (int32 dy : { -1, 1, -2 }) {
            const int32 ty = seedY + dy;
            for (int32 tx = 2; tx <= w - 2 - seedLen; ++tx) {
                if (validPlatform(tx, ty, seedLen, res.platforms, config, res.grid)) {
                    paintPlatform(res.grid, tx, ty, seedLen);
                    ContainerPlatform sp = storePlatform(tx, ty, seedLen, config.boundX,
                                                         config.boundYUpper, config.boundYLower,
                                                         res.graph, true);
                    active.push_back(res.platforms.size());
                    res.platforms.push_back(sp);
                    if (startNodeIds.empty()) startNodeIds.push_back(sp.leftNode);
                    break;
                }
            }
            if (!res.platforms.empty()) break;
        }
    }

    // Step 2: Branching growth (preserving sami's tree-expansion model with fixes)
    const int32 minDx = std::max(1, config.minDx);
    const int32 maxDx = std::max(minDx, config.maxDx);
    std::uniform_int_distribution<int32> dxMagDist(minDx, maxDx);
    std::uniform_int_distribution<int32> signDist(0, 1);
    std::uniform_int_distribution<int32> dyDist(config.minDy, config.maxDy);
    std::uniform_int_distribution<int32> lenDist(minLen, maxLen);

    int32 attempts = 0;
    while (static_cast<int32>(res.platforms.size()) < targetCount &&
           attempts < maxAttempts && !active.empty()) {
        ++attempts;

        const int32 dx = (signDist(rng) == 0 ? -1 : 1) * dxMagDist(rng);
        // Bias slightly upward when branching near the bottom so rooms develop vertical play
        int32 dy = dyDist(rng);
        const int32 pLen = lenDist(rng);

        std::uniform_int_distribution<size_t> activePick(0, active.size() - 1);
        const size_t activeSlot = activePick(rng);
        const size_t parentIdx = active[activeSlot];
        const auto& parent = res.platforms[parentIdx];

        if (parent.y > h - 5 && dy > 0) {
            dy = -dy;
        }

        // Enforce maximum single-jump rise (derived from actual Godot physics!)
        const int32 maxRiseTiles = std::max(1, static_cast<int32>(std::floor(config.physics.maxJumpHeightTiles())));
        if (-dy > maxRiseTiles) {
            dy = -maxRiseTiles;
        }

        const int32 newX = (dx < 0) ? (parent.x + dx - pLen) : (parent.x + dx + parent.length);
        const int32 newY = parent.y + dy;

        if (!validPlatform(newX, newY, pLen, res.platforms, config, res.grid)) {
            continue;
        }

        // Verify the child is physically reachable from the parent (or vice versa)
        paintPlatform(res.grid, newX, newY, pLen);
        const Vec2i parentEdge = (dx < 0) ? Vec2i(parent.x, parent.y - 1)
                                          : Vec2i(parent.x + parent.length - 1, parent.y - 1);
        const Vec2i childEdge  = (dx < 0) ? Vec2i(newX + pLen - 1, newY - 1)
                                          : Vec2i(newX, newY - 1);

        const bool reachableUp   = canPlayerJumpBetween(parentEdge, childEdge, res.grid, config.physics);
        const bool reachableDown = canPlayerJumpBetween(childEdge, parentEdge, res.grid, config.physics);

        if (!reachableUp && !reachableDown) {
            // Undo paint — jump blocked by solid ceiling or too far for actual physics
            for (int32 i = 0; i < pLen; ++i) {
                res.grid[static_cast<size_t>(newY)][static_cast<size_t>(newX + i)] = ' ';
            }
            ++res.jumpEdgesRejectedByPhysics;
            continue;
        }

        ContainerPlatform plat = storePlatform(newX, newY, pLen, config.boundX,
                                             config.boundYUpper, config.boundYLower,
                                             res.graph, false);
        const size_t newIdx = res.platforms.size();
        res.platforms.push_back(plat);
        active.push_back(newIdx);
        res.platforms[parentIdx].connected += 1;

        if (res.platforms[parentIdx].connected >= config.maxChildrenPerParent) {
            active.erase(active.begin() + static_cast<ptrdiff_t>(activeSlot));
        }
    }
    res.attemptsUsed = attempts;

    // Helper: map any mid-air target (e.g. an elevated doorway opening) down to the
    // nearest solid-backed standable tile directly underneath it.
    auto resolveTargetPos = [&](Vec2i raw) -> Vec2i {
        const int32 tx = std::clamp(raw.x, 1, w - 2);
        const int32 ty = std::clamp(raw.y, 1, h - 2);
        if (isSolidCell(res.grid, tx, ty + 1) && !isSolidCell(res.grid, tx, ty)) {
            return Vec2i(tx, ty);
        }
        for (int32 ry = ty; ry <= h - 2; ++ry) {
            if (!isSolidCell(res.grid, tx, ry) && isSolidCell(res.grid, tx, ry + 1)) {
                return Vec2i(tx, ry);
            }
        }
        return Vec2i(tx, ty);
    };

    // Helper: build full physics-verified navigation graph from current grid & platforms
    auto rebuildNavEdges = [&]() {
        const int32 maxRiseTiles = std::max(1, static_cast<int32>(std::floor(config.physics.maxJumpHeightTiles())));
        const int32 maxRangeTiles = std::max(2, static_cast<int32>(std::ceil(config.physics.maxFlatJumpRangeTiles())));

        // Mark target nodes (doorways / exit) on standable tiles
        for (const auto& rawT : config.targetPositions) {
            const Vec2i t = resolveTargetPos(rawT);
            if (t.x >= 0 && t.x < w && t.y >= 0 && t.y < h && !isSolidCell(res.grid, t.x, t.y)) {
                res.graph.createNode(t, false, false, false, false, true);
            }
        }

        // 1. Bounds-checked vertical landing drops (stops on BOTH 'G' and '#')
        for (const auto& p : res.platforms) {
            const int32 endpoints[2] = { p.leftNode, p.rightNode };
            const int32 sideDir[2]   = { -1, 1 };
            for (int s = 0; s < 2; ++s) {
                const auto* node = res.graph.getNode(endpoints[s]);
                if (!node) continue;
                const int32 lx = node->pos.x + sideDir[s];
                if (lx <= 0 || lx >= w - 1) continue;
                if (isSolidCell(res.grid, lx, node->pos.y)) continue;
                for (int32 ly = node->pos.y + 1; ly < h; ++ly) {
                    if (isSolidCell(res.grid, lx, ly)) {
                        const int32 landId = res.graph.createNode(Vec2i(lx, ly - 1), false, false, true);
                        const bool bidir = std::abs(ly - 1 - node->pos.y) <= maxRiseTiles &&
                                           canPlayerJumpBetween(Vec2i(lx, ly - 1), node->pos, res.grid, config.physics);
                        res.graph.createEdge(node->id, landId, ContainerEdgeType::Drop, true);
                        if (!bidir) {
                            res.graph.deleteEdge(landId, node->id);
                        }
                        break;
                    }
                }
            }
        }

        // 2. Platform walk edges
        createPlatformEdges(res.platforms, res.graph);

        // 3. Exact Godot physics-verified jump edges between nearby standable nodes
        // Skip interior floor-to-floor pairs (already linked by Walk edges) and redundant
        // non-endpoint floor jumps so room generation stays fast (<2 ms/room).
        const int32 nodeCount = res.graph.nodeCount();
        for (int32 i = 0; i < nodeCount; ++i) {
            const auto* src = res.graph.getNode(i);
            if (!src) continue;
            for (int32 j = 0; j < nodeCount; ++j) {
                if (i == j) continue;
                const auto* dst = res.graph.getNode(j);
                if (!dst) continue;
                if (src->isFloor && dst->isFloor) continue;

                const int32 dx = std::abs(dst->pos.x - src->pos.x);
                const int32 dy = src->pos.y - dst->pos.y; // > 0 means jumping upward
                if (dx > maxRangeTiles + 2) continue;
                if (dy > maxRiseTiles || dy < -6) continue;
                if (res.graph.edgeExists(i, j)) continue;

                // Only run full trajectory sim for platform endpoints, landings, targets,
                // or floor tiles close horizontally to a platform endpoint.
                if (src->isFloor && !(dst->isLeft || dst->isRight || dst->isTarget)) continue;
                if (dst->isFloor && !(src->isLeft || src->isRight || src->isLanding)) continue;

                if (canPlayerJumpBetween(src->pos, dst->pos, res.grid, config.physics)) {
                    res.graph.createEdge(i, j, ContainerEdgeType::Jump, false);
                    ++res.jumpEdgesCreated;
                } else {
                    ++res.jumpEdgesRejectedByPhysics;
                }
            }
        }

        // 4. Prune same-platform passing edges
        res.edgesPruned += prunePassingEdges(res.graph, res.platforms);
    };

    rebuildNavEdges();

    // Step 3: Connectivity check & optional stepping-ledge repair for unreachable targets
    auto evaluateConnectivity = [&]() {
        const auto reachable = res.graph.bfsReachable(startNodeIds);
        res.reachableNodeCount = static_cast<int32>(std::count(reachable.begin(), reachable.end(), true));
        res.totalTargets = static_cast<int32>(config.targetPositions.size());
        res.reachableTargets = 0;
        for (const auto& rawT : config.targetPositions) {
            const Vec2i t = resolveTargetPos(rawT);
            const int32 tid = res.graph.getNodeIdByPos(t);
            if (tid != -1 && reachable[static_cast<size_t>(tid)]) {
                ++res.reachableTargets;
            }
        }
        res.allTargetsReachable = (res.reachableTargets == res.totalTargets);
        return reachable;
    };

    auto reachable = evaluateConnectivity();

    if (config.repairUnreachableTargets && !res.allTargetsReachable) {
        const int32 maxRiseTiles = std::max(2, static_cast<int32>(std::floor(config.physics.maxJumpHeightTiles())));
        for (const auto& rawT : config.targetPositions) {
            const Vec2i t = resolveTargetPos(rawT);
            const int32 tid = res.graph.getNodeIdByPos(t);
            if (tid != -1 && reachable[static_cast<size_t>(tid)]) continue;

            // Place stepping ledges every maxRiseTiles-1 below the target toward the floor
            int32 curY = t.y + 1;
            while (curY < h - 2) {
                const int32 lx = std::clamp(t.x - 1, 1, w - 4);
                const int32 ly = std::clamp(curY, 2, h - 2);
                const int32 rLen = std::min(3, w - 1 - lx);
                bool canPaint = true;
                for (int32 i = 0; i < rLen; ++i) {
                    if (isSolidCell(res.grid, lx + i, ly) || isSolidCell(res.grid, lx + i, ly - 1)) {
                        canPaint = false;
                        break;
                    }
                }
                if (canPaint) {
                    paintPlatform(res.grid, lx, ly, rLen);
                    ContainerPlatform rp = storePlatform(lx, ly, rLen, config.boundX,
                                                         config.boundYUpper, config.boundYLower,
                                                         res.graph, true);
                    res.platforms.push_back(rp);
                    ++res.repairPlatformsAdded;
                }
                curY += std::max(2, maxRiseTiles - 1);
            }
        }

        if (res.repairPlatformsAdded > 0) {
            rebuildNavEdges();
            reachable = evaluateConnectivity();
        }
    }

    return res;
}

} // namespace APLG
