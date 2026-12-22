#include "../../LevelEngine/ContainerGenerator.h"
#include <cassert>
#include <iostream>
#include <cmath>
#include <vector>

using namespace APLG;

int main() {
    std::cout << "=== ContainerGenerator Test (Reference vs Improved — 120 Seeds) ===" << std::endl;

    // 1. Verify exact Godot physics envelope (PlayerMovement.gd + Player.tscn)
    ContainerPhysicsConfig phys;
    assert(std::abs(phys.moveSpeed - 180.0f) < 0.01f);
    assert(std::abs(phys.jumpVelocity - (-420.0f)) < 0.01f);
    assert(std::abs(phys.gravity - 800.0f) < 0.01f);
    assert(std::abs(phys.maxFallSpeed - 680.0f) < 0.01f);
    assert(std::abs(phys.playerWidth - 18.0f) < 0.01f);
    assert(std::abs(phys.playerHeight - 28.0f) < 0.01f);
    assert(std::abs(phys.maxJumpHeightPx() - 110.25f) < 0.5f);
    assert(phys.maxJumpHeightTiles() > 3.4f && phys.maxJumpHeightTiles() < 3.5f);
    assert(phys.maxFlatJumpRangeTiles() > 5.8f && phys.maxFlatJumpRangeTiles() < 6.0f);
    std::cout << "[PASS] Godot physics envelope: maxRise=" << phys.maxJumpHeightTiles()
              << " tiles, flatRange=" << phys.maxFlatJumpRangeTiles() << " tiles" << std::endl;

    // 2. Reference-equivalent sami branch port across 10 seeds
    int refTotalPlats = 0, refTotalNodes = 0, refTotalEdges = 0, refTotalEllipses = 0;
    for (uint32 s = 1; s <= 10; ++s) {
        auto ref = ContainerGenerator::populateContainerReference(40, 24, s * 101u);
        assert(static_cast<int32>(ref.grid.size()) == 24);
        assert(static_cast<int32>(ref.grid[0].size()) == 40);
        assert(!ref.platforms.empty());
        assert(ref.platforms.size() <= static_cast<size_t>(ref.targetPlatformCount));
        assert(ref.ellipses.size() == ref.platforms.size() * 2);
        assert(ref.graph.nodeCount() > 0 && ref.graph.edgeCount() > 0);
        for (int32 c = 0; c < 40; ++c) {
            assert(ref.grid[0][c] == '#' && ref.grid[23][c] == '#');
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

    // 3. Determinism of both reference & improved
    auto rA = ContainerGenerator::populateContainerReference(40, 24, 4242u);
    auto rB = ContainerGenerator::populateContainerReference(40, 24, 4242u);
    assert(rA.grid == rB.grid && rA.graph.edgeCount() == rB.graph.edgeCount());

    ContainerConfig detCfg;
    detCfg.width = 30; detCfg.height = 24; detCfg.seed = 4242u;
    auto iA = ContainerGenerator::populateContainer(detCfg);
    auto iB = ContainerGenerator::populateContainer(detCfg);
    assert(iA.grid == iB.grid && iA.graph.edgeCount() == iB.graph.edgeCount());
    std::cout << "[PASS] Deterministic seeding verified for reference & improved" << std::endl;

    // 4. Solid-tile AABB physics verification: valid jump, impossible rise, ceiling block, wall block, drop
    std::vector<std::string> testGrid(16, std::string(20, ' '));
    for (int32 c = 0; c < 20; ++c) { testGrid[0][c] = '#'; testGrid[15][c] = '#'; }
    for (int32 r = 0; r < 16; ++r) { testGrid[r][0] = '#'; testGrid[r][19] = '#'; }

    // Valid jump up-right (dx=3, dy=-2)
    for (int32 c = 3; c <= 5; ++c) testGrid[12][c] = 'G';
    for (int32 c = 8; c <= 10; ++c) testGrid[10][c] = 'G';
    assert(ContainerGenerator::canPlayerJumpBetween(Vec2i(5, 11), Vec2i(8, 9), testGrid, phys));

    // Safe drop down-left (dx=-3, dy=+2)
    assert(ContainerGenerator::canPlayerJumpBetween(Vec2i(8, 9), Vec2i(5, 11), testGrid, phys));

    // Impossible rise (5 tiles up exceeds 3.45-tile max rise)
    for (int32 c = 8; c <= 10; ++c) testGrid[7][c] = 'G';
    assert(!ContainerGenerator::canPlayerJumpBetween(Vec2i(5, 11), Vec2i(8, 6), testGrid, phys));

    // Wall block between two otherwise reachable platforms
    auto wallGrid = testGrid;
    for (int32 r = 8; r <= 12; ++r) wallGrid[r][7] = '#';
    assert(!ContainerGenerator::canPlayerJumpBetween(Vec2i(5, 11), Vec2i(8, 9), wallGrid, phys));

    // Ceiling block directly above takeoff tile blocks upward jump
    auto ceilGrid = testGrid;
    for (int32 c = 4; c <= 9; ++c) ceilGrid[10][c] = '#';
    for (int32 c = 7; c <= 9; ++c) ceilGrid[8][c] = 'G';
    assert(!ContainerGenerator::canPlayerJumpBetween(Vec2i(5, 11), Vec2i(7, 7), ceilGrid, phys));
    std::cout << "[PASS] Solid-tile physics AABB verification (jump, drop, max rise, wall, ceiling)" << std::endl;

    // 5. Original 30-seed mixed-size benchmark (before/after comparison)
    int b30Reach = 0, b30First = 0, b30Repairs = 0;
    for (uint32 s = 1; s <= 30; ++s) {
        ContainerConfig cfg;
        cfg.width = (s % 3 == 0) ? 34 : ((s % 3 == 1) ? 26 : 18);
        cfg.height = (s % 2 == 0) ? 26 : 20;
        cfg.minPlatformLength = 3;
        cfg.boundYUpper = 3;
        cfg.seed = s * 7919u;
        ContainerRect doorKeep{ 0, cfg.height / 2 - 3, 2, cfg.height / 2 + 3 };
        cfg.keepOutRects.push_back(doorKeep);
        cfg.spawnPos = Vec2i(cfg.width / 2, cfg.height - 2);
        cfg.targetPositions.push_back(Vec2i(1, cfg.height / 2));

        auto res = ContainerGenerator::populateContainer(cfg);
        if (res.allTargetsReachable) ++b30Reach;
        if (res.firstPlatformReachable) ++b30First;
        b30Repairs += res.repairPlatformsAdded;
    }
    std::cout << "[PASS] 30-seed mixed benchmark: allTargetsReachable=" << b30Reach << "/30"
              << ", firstPlatformReachable=" << b30First << "/30"
              << ", avgRepairs=" << (b30Repairs / 30.0) << std::endl;

    // 6. Extended 120-seed stress test (narrow, medium, wide, roles, keep-outs)
    const int kSeeds = 120;
    int totalPlats = 0, totalJumpEdges = 0, totalRejected = 0, totalPruned = 0;
    int totalRepairs = 0, reachOk = 0, firstPlatOk = 0, feasibleCount = 0;

    for (uint32 s = 1; s <= static_cast<uint32>(kSeeds); ++s) {
        ContainerConfig cfg;
        const uint32 sizeBucket = s % 3;
        cfg.width  = (sizeBucket == 0) ? 18 : ((sizeBucket == 1) ? 26 : 34); // Narrow / Medium / Wide
        cfg.height = (s % 2 == 0) ? 20 : 26;
        cfg.boundYUpper = 3;
        cfg.seed = s * 1009u + 77u;

        // Simulate 4 room roles (Start / Combat / Treasure / Exit)
        const uint32 role = s % 4;
        cfg.minPlatformLength = (role == 1) ? 3 : 2;
        ContainerRect doorKeep{ 0, cfg.height / 2 - 3, 2, cfg.height / 2 + 3 };
        cfg.keepOutRects.push_back(doorKeep);

        if (role == 0 || role == 3) {
            // Start / Exit floor pad keep-out
            const int32 cx = cfg.width / 2;
            cfg.keepOutRects.push_back({ cx - 2, cfg.height - 4, cx + 2, cfg.height - 2 });
        }

        cfg.spawnPos = Vec2i(cfg.width / 2, cfg.height - 2);
        cfg.targetPositions.push_back(Vec2i(1, cfg.height / 2));

        auto res = ContainerGenerator::populateContainer(cfg);
        assert(!res.platforms.empty());

        for (const auto& p : res.platforms) {
            assert(p.length >= 2);
            assert(p.x >= 1 && p.x + p.length <= cfg.width - 1);
            assert(p.y >= 2 && p.y <= cfg.height - 2);
            for (int32 i = 0; i < p.length; ++i) {
                assert(res.grid[p.y][p.x + i] == 'G');
                assert(res.grid[p.y - 1][p.x + i] != 'G' && res.grid[p.y - 1][p.x + i] != '#');
            }
            if (!p.isAnchor) {
                for (const auto& kr : cfg.keepOutRects) {
                    assert(!kr.overlapsSpan(p.x, p.y, p.length));
                }
            }
        }

        if (res.feasible) ++feasibleCount;
        if (res.allTargetsReachable) ++reachOk;
        if (res.firstPlatformReachable) ++firstPlatOk;
        totalPlats += static_cast<int32>(res.platforms.size());
        totalJumpEdges += res.jumpEdgesCreated;
        totalRejected += res.jumpEdgesRejectedByPhysics;
        totalPruned += res.edgesPruned;
        totalRepairs += res.repairPlatformsAdded;
    }

    std::cout << "[PASS] 120-seed stress test: feasible=" << feasibleCount << "/" << kSeeds
              << ", allTargetsReachable=" << reachOk << "/" << kSeeds
              << ", firstPlatformReachable=" << firstPlatOk << "/" << kSeeds
              << ", avgPlats=" << (totalPlats / double(kSeeds))
              << ", avgJumpEdges=" << (totalJumpEdges / double(kSeeds))
              << ", avgRejected=" << (totalRejected / double(kSeeds))
              << ", avgPruned=" << (totalPruned / double(kSeeds))
              << ", avgRepairs=" << (totalRepairs / double(kSeeds)) << std::endl;

    assert(firstPlatOk == kSeeds);
    assert(reachOk == kSeeds);

    std::cout << "=== ALL CONTAINER GENERATOR TESTS PASSED ===" << std::endl;
    return 0;
}
