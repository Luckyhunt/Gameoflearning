#include "DungeonAbstraction.h"
#include <cassert>
#include <cmath>
#include <iostream>
#include <queue>
#include <vector>

using namespace APLG;

int main() {
    std::cout << "=== DungeonAbstractionTest (Optimized swayam port) ===" << std::endl;

    DungeonConfig cfg;
    cfg.numRooms = 20;
    cfg.minSize = 15;
    cfg.maxSize = 35;
    cfg.minMainWidth = 25;
    cfg.minMainHeight = 25;
    cfg.radius = 200.0;
    cfg.minSharedEdge = 16.0;
    cfg.slideStep = 2.0;
    cfg.loopEdgeRatio = 0.2;
    cfg.integerSnapPacking = true;
    cfg.generateInteriorPlatforms = true;
    cfg.padding = 2;
    cfg.doorWidth = 6;
    cfg.seed = 424242u;

    DungeonResult r1 = DungeonAbstraction::generate(cfg);
    assert(r1.valid);
    assert(!r1.rooms.empty());
    std::cout << "[INFO] Seed 424242: " << r1.rooms.size() << " rooms, "
              << r1.edges.size() << " edges (" << r1.loopEdgeCount << " loops, "
              << r1.corridorCount << " corridors), "
              << r1.interiorPlatforms.size() << " interior platforms, grid "
              << r1.meta.width << "x" << r1.meta.height
              << ", total=" << r1.timings.totalMs << " ms" << std::endl;

    // 1. Determinism check
    DungeonResult r2 = DungeonAbstraction::generate(cfg);
    assert(r2.valid);
    assert(r2.rooms.size() == r1.rooms.size());
    assert(r2.edges.size() == r1.edges.size());
    assert(DungeonAbstraction::matrixToString(r1.charMatrix) ==
           DungeonAbstraction::matrixToString(r2.charMatrix));
    std::cout << "[PASS] Deterministic output for identical seed" << std::endl;

    // 2. Integer-snapped coordinates check (zero float rounding seams)
    for (const auto& rm : r1.rooms) {
        assert(std::abs(rm.x - std::round(rm.x)) < 1e-6);
        assert(std::abs(rm.y - std::round(rm.y)) < 1e-6);
    }
    std::cout << "[PASS] All packed room coordinates snapped to integer tiles" << std::endl;

    // 3. Non-overlap check among packed main rooms
    for (size_t i = 0; i < r1.rooms.size(); ++i) {
        for (size_t j = i + 1; j < r1.rooms.size(); ++j) {
            assert(!r1.rooms[i].overlaps(r1.rooms[j], -1e-3));
        }
    }
    std::cout << "[PASS] Zero unintended room overlaps" << std::endl;

    // 4. Full graph connectivity check (MST + optional loops)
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
    assert(r1.edges.size() >= n - 1);
    std::cout << "[PASS] Graph connects all " << n << " rooms (edges=" << r1.edges.size() << ")" << std::endl;

    // 5. Room roles assigned (Start & Exit distinct when n >= 2)
    assert(r1.startRoomId >= 0 && r1.exitRoomId >= 0);
    if (n >= 2) {
        assert(r1.startRoomId != r1.exitRoomId);
    }
    std::cout << "[PASS] Room roles assigned (start=" << r1.startRoomId
              << ", exit=" << r1.exitRoomId << ")" << std::endl;

    // 6. Interior platformer ledges populated
    assert(!r1.interiorPlatforms.empty());
    std::cout << "[PASS] Interior platforms generated: " << r1.interiorPlatforms.size() << std::endl;

    // 7. Multi-seed stress & timing summary (30 seeds)
    double sumTotal = 0.0, sumSample = 0.0, sumSep = 0.0, sumDel = 0.0, sumPack = 0.0, sumRast = 0.0;
    int32 validRuns = 0;
    int32 totalLoops = 0;
    int32 totalCorridors = 0;
    for (uint32 s = 1001u; s < 1031u; ++s) {
        DungeonConfig sc = cfg;
        sc.seed = s * 7919u;
        DungeonResult sr = DungeonAbstraction::generate(sc);
        if (sr.valid) {
            ++validRuns;
            sumTotal += sr.timings.totalMs;
            sumSample += sr.timings.sampleMs;
            sumSep += sr.timings.separateMs;
            sumDel += sr.timings.delaunayMstMs;
            sumPack += sr.timings.packMs;
            sumRast += sr.timings.rasterizeMs;
            totalLoops += sr.loopEdgeCount;
            totalCorridors += sr.corridorCount;
            for (size_t i = 0; i < sr.rooms.size(); ++i) {
                for (size_t j = i + 1; j < sr.rooms.size(); ++j) {
                    assert(!sr.rooms[i].overlaps(sr.rooms[j], -1e-3));
                }
            }
        }
    }
    assert(validRuns > 0);
    std::cout << "[BENCH] " << validRuns << "/30 valid runs | avg total=" << (sumTotal / validRuns)
              << "ms (sample=" << (sumSample / validRuns)
              << "ms, sep=" << (sumSep / validRuns)
              << "ms, delaunay+mst=" << (sumDel / validRuns)
              << "ms, pack=" << (sumPack / validRuns)
              << "ms, raster=" << (sumRast / validRuns)
              << "ms) | loops=" << totalLoops << ", corridors=" << totalCorridors << std::endl;

    std::cout << "=== ALL DUNGEON ABSTRACTION TESTS PASSED ===" << std::endl;
    return 0;
}
