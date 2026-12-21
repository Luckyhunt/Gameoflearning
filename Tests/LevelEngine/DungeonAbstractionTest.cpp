#include "DungeonAbstraction.h"
#include <cassert>
#include <iostream>
#include <queue>
#include <vector>

using namespace APLG;

int main() {
    std::cout << "=== DungeonAbstractionTest (swayam port) ===" << std::endl;

    DungeonConfig cfg;
    cfg.numRooms = 20;
    cfg.minSize = 15;
    cfg.maxSize = 35;
    cfg.minMainWidth = 25;
    cfg.minMainHeight = 25;
    cfg.radius = 200.0;
    cfg.minSharedEdge = 20.0;
    cfg.slideStep = 4.0;
    cfg.padding = 2;
    cfg.doorWidth = 8;
    cfg.seed = 424242u;

    DungeonResult r1 = DungeonAbstraction::generate(cfg);
    assert(r1.valid);
    assert(!r1.rooms.empty());
    std::cout << "[INFO] Generated " << r1.rooms.size() << " main rooms, "
              << r1.edges.size() << " MST edges, grid "
              << r1.meta.width << "x" << r1.meta.height << std::endl;

    // 1. Determinism check
    DungeonResult r2 = DungeonAbstraction::generate(cfg);
    assert(r2.valid);
    assert(r2.rooms.size() == r1.rooms.size());
    assert(r2.edges.size() == r1.edges.size());
    assert(r2.meta.width == r1.meta.width && r2.meta.height == r1.meta.height);
    assert(DungeonAbstraction::matrixToString(r1.charMatrix) ==
           DungeonAbstraction::matrixToString(r2.charMatrix));
    std::cout << "[PASS] Deterministic output for identical seed" << std::endl;

    // 2. Non-overlap check among packed main rooms
    for (size_t i = 0; i < r1.rooms.size(); ++i) {
        for (size_t j = i + 1; j < r1.rooms.size(); ++j) {
            assert(!r1.rooms[i].overlaps(r1.rooms[j], -1e-3));
        }
    }
    std::cout << "[PASS] Zero unintended room overlaps" << std::endl;

    // 3. MST Connectivity check (BFS from room 0 reaches all main rooms)
    const size_t n = r1.rooms.size();
    std::vector<std::vector<int32>> adj(n);
    for (const auto& e : r1.edges) {
        adj[static_cast<size_t>(e.u)].push_back(e.v);
        adj[static_cast<size_t>(e.v)].push_back(e.u);
    }
    std::vector<bool> visited(n, false);
    std::queue<int32> q;
    visited[0] = true;
    q.push(0);
    size_t visitCount = 1;
    while (!q.empty()) {
        int32 u = q.front();
        q.pop();
        for (int32 v : adj[static_cast<size_t>(u)]) {
            if (!visited[static_cast<size_t>(v)]) {
                visited[static_cast<size_t>(v)] = true;
                ++visitCount;
                q.push(v);
            }
        }
    }
    assert(visitCount == n);
    assert(r1.edges.size() == n - 1);
    std::cout << "[PASS] MST connects all " << n << " rooms cleanly" << std::endl;

    // 4. Shared edge check on multi-room layout
    size_t sharedCount = 0;
    for (const auto& e : r1.edges) {
        if (e.hasSharedEdge) ++sharedCount;
    }
    assert(sharedCount > 0 || n < 2);
    std::cout << "[PASS] Shared wall edges detected: " << sharedCount << "/" << r1.edges.size() << std::endl;

    // 5. Rasterized matrix sanity check
    assert(r1.meta.width > 0 && r1.meta.height > 0);
    assert(static_cast<int32>(r1.charMatrix.size()) == r1.meta.height);
    assert(static_cast<int32>(r1.charMatrix[0].size()) == r1.meta.width);
    size_t wallTiles = 0;
    size_t emptyTiles = 0;
    for (int32 y = 0; y < r1.levelData.height; ++y) {
        for (int32 x = 0; x < r1.levelData.width; ++x) {
            if (r1.levelData.tiles[static_cast<size_t>(y)][static_cast<size_t>(x)] == TileType::Solid) {
                ++wallTiles;
            } else {
                ++emptyTiles;
            }
        }
    }
    assert(wallTiles > 0 && emptyTiles > 0);
    std::cout << "[PASS] Rasterized matrix valid (walls=" << wallTiles
              << ", empty=" << emptyTiles << ")" << std::endl;

    std::cout << "=== ALL DUNGEON ABSTRACTION TESTS PASSED ===" << std::endl;
    return 0;
}
