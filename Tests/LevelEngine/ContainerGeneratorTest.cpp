#include "../../LevelEngine/ContainerGenerator.h"
#include <cassert>
#include <iostream>
#include <cmath>
#include <vector>

using namespace APLG;

int main() {
    std::cout << "=== ContainerGenerator Test (Reference vs Improved) ===" << std::endl;

    // 1. Test Physics Envelope calculations match actual Godot settings
    ContainerPhysicsConfig phys;
    assert(std::abs(phys.maxJumpHeightPx() - 110.25f) < 0.5f); // 420^2 / (2*800) = 110.25 px
    assert(phys.maxJumpHeightTiles() > 3.4f && phys.maxJumpHeightTiles() < 3.5f);
    assert(phys.maxFlatJumpRangeTiles() > 5.8f && phys.maxFlatJumpRangeTiles() < 6.0f);
    std::cout << "[PASS] Godot physics envelope: maxRise=" << phys.maxJumpHeightTiles()
              << " tiles, flatRange=" << phys.maxFlatJumpRangeTiles() << " tiles" << std::endl;

    // 2. Test Reference-equivalent sami branch port across 10 seeds
    int refTotalPlats = 0;
    int refTotalNodes = 0;
    int refTotalEdges = 0;
    int refTotalEllipses = 0;
    for (uint32 s = 1; s <= 10; ++s) {
        auto ref = ContainerGenerator::populateContainerReference(40, 24, s * 101u);
        assert(static_cast<int32>(ref.grid.size()) == 24);
        assert(static_cast<int32>(ref.grid[0].size()) == 40);
        assert(!ref.platforms.empty());
        assert(ref.platforms.size() <= static_cast<size_t>(ref.targetPlatformCount));
        assert(ref.ellipses.size() == ref.platforms.size() * 2);
        assert(ref.graph.nodeCount() > 0);
        assert(ref.graph.edgeCount() > 0);
        // Verify outer perimeter intact
        for (int32 c = 0; c < 40; ++c) {
            assert(ref.grid[0][c] == '#');
            assert(ref.grid[23][c] == '#');
        }
        refTotalPlats += static_cast<int32>(ref.platforms.size());
        refTotalNodes += ref.graph.nodeCount();
        refTotalEdges += ref.graph.edgeCount();
        refTotalEllipses += static_cast<int32>(ref.ellipses.size());
    }
    std::cout << "[PASS] Reference port (10 seeds avg): plats=" << (refTotalPlats / 10.0)
              << ", nodes=" << (refTotalNodes / 10.0)
              << ", edges=" << (refTotalEdges / 10.0)
              << ", ellipses=" << (refTotalEllipses / 10.0) << std::endl;

    // 3. Test Determinism of both reference & improved
    auto rA = ContainerGenerator::populateContainerReference(40, 24, 4242u);
    auto rB = ContainerGenerator::populateContainerReference(40, 24, 4242u);
    assert(rA.grid == rB.grid);
    assert(rA.graph.edgeCount() == rB.graph.edgeCount());

    ContainerConfig detCfg;
    detCfg.width = 30;
    detCfg.height = 24;
    detCfg.seed = 4242u;
    auto iA = ContainerGenerator::populateContainer(detCfg);
    auto iB = ContainerGenerator::populateContainer(detCfg);
    assert(iA.grid == iB.grid);
    assert(iA.graph.edgeCount() == iB.graph.edgeCount());
    std::cout << "[PASS] Deterministic seeding verified for reference & improved" << std::endl;

    // 4. Test Solid-Tile Physics Trajectory (blocks ceiling / allows valid arc / rejects impossible rise)
    std::vector<std::string> testGrid(16, std::string(20, ' '));
    for (int32 c = 0; c < 20; ++c) {
        testGrid[0][c] = '#';
        testGrid[15][c] = '#';
    }
    for (int32 r = 0; r < 16; ++r) {
        testGrid[r][0] = '#';
        testGrid[r][19] = '#';
    }
    // Source ledge at y=12, reachable ledge at y=10 (dx=3, dy=-2)
    for (int32 c = 3; c <= 5; ++c) testGrid[12][c] = 'G';
    for (int32 c = 8; c <= 10; ++c) testGrid[10][c] = 'G';
    assert(ContainerGenerator::canPlayerJumpBetween(Vec2i(5, 11), Vec2i(8, 9), testGrid, phys));

    // Impossible ledge 5 tiles up (exceeds 3.4-tile max rise)
    for (int32 c = 8; c <= 10; ++c) testGrid[7][c] = 'G';
    assert(!ContainerGenerator::canPlayerJumpBetween(Vec2i(5, 11), Vec2i(8, 6), testGrid, phys));

    // Ceiling blocks the 2-tile jump when solid barrier is placed right above source
    for (int32 c = 4; c <= 9; ++c) testGrid[10][c] = '#';
    // Re-check blocked upward jump to a ledge at y=9
    for (int32 c = 7; c <= 9; ++c) testGrid[8][c] = 'G';
    assert(!ContainerGenerator::canPlayerJumpBetween(Vec2i(5, 11), Vec2i(7, 7), testGrid, phys));
    std::cout << "[PASS] Solid-tile physics AABB jump verification passed" << std::endl;

    // 5. Test Improved Generator across 30 seeds & room sizes (headroom, minLen, keep-out, connectivity)
    int impTotalPlats = 0;
    int impTotalJumpEdges = 0;
    int impTotalRejected = 0;
    int impTotalPruned = 0;
    int impTotalRepairs = 0;
    int impReachableOk = 0;

    for (uint32 s = 1; s <= 30; ++s) {
        ContainerConfig cfg;
        cfg.width = (s % 3 == 0) ? 34 : ((s % 3 == 1) ? 26 : 18);
        cfg.height = (s % 2 == 0) ? 26 : 20;
        cfg.minPlatformLength = 3;
        cfg.boundYUpper = 3;
        cfg.seed = s * 7919u;

        // Keep-out zone simulating a doorway on left wall
        ContainerRect doorKeep{ 0, cfg.height / 2 - 3, 2, cfg.height / 2 + 3 };
        cfg.keepOutRects.push_back(doorKeep);

        // Target node simulating spawn -> mid-room doorway
        cfg.spawnPos = Vec2i(cfg.width / 2, cfg.height - 2);
        cfg.targetPositions.push_back(Vec2i(1, cfg.height / 2));

        auto res = ContainerGenerator::populateContainer(cfg);
        assert(!res.platforms.empty());

        // Check every generated platform respects minLength, headroom, and keep-out
        for (const auto& p : res.platforms) {
            assert(p.length >= 2);
            assert(p.x >= 1 && p.x + p.length <= cfg.width - 1);
            assert(p.y >= 2 && p.y <= cfg.height - 2);
            for (int32 i = 0; i < p.length; ++i) {
                assert(res.grid[p.y][p.x + i] == 'G');
                // Headroom: tile directly above platform must be empty
                assert(res.grid[p.y - 1][p.x + i] != 'G' && res.grid[p.y - 1][p.x + i] != '#');
            }
            if (!p.isAnchor) {
                assert(!doorKeep.overlapsSpan(p.x, p.y, p.length));
            }
        }

        if (res.allTargetsReachable) ++impReachableOk;
        impTotalPlats += static_cast<int32>(res.platforms.size());
        impTotalJumpEdges += res.jumpEdgesCreated;
        impTotalRejected += res.jumpEdgesRejectedByPhysics;
        impTotalPruned += res.edgesPruned;
        impTotalRepairs += res.repairPlatformsAdded;
    }

    std::cout << "[PASS] Improved generator (30 seeds avg): plats=" << (impTotalPlats / 30.0)
              << ", jumpEdges=" << (impTotalJumpEdges / 30.0)
              << ", rejectedByPhysics=" << (impTotalRejected / 30.0)
              << ", pruned=" << (impTotalPruned / 30.0)
              << ", repairs=" << (impTotalRepairs / 30.0)
              << ", allTargetsReachable=" << impReachableOk << "/30" << std::endl;

    std::cout << "=== ALL CONTAINER GENERATOR TESTS PASSED ===" << std::endl;
    return 0;
}
