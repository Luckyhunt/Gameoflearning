#pragma once
// ============================================================
// ContainerGenerator.h
// ============================================================
// C++20 port of the Pygame-Platformer container room platform
// generator (https://github.com/Imas7264/Pygame-Platformer,
// branch: sami, file: project/src/level/container_generator.py).
//
// Provides two intentionally separated entry points:
//   1. populateContainerReference()
//      Reference-equivalent C++20 port of the original Python
//      populate_container() algorithm (original branching,
//      constraints, 7x9/6x8/5x7 ellipses, and navigation graph).
//   2. populateContainer()
//      Improved, configurable version with:
//        - Full 32x32 solid-tile headroom (boundYUpper >= 3)
//        - Exact Godot physics jump-arc + AABB collision check
//        - Doorway / spawn / exit keep-out masks
//        - Area-scaled platform counts & attempt budgets
//        - Bounds-checked landing scans (Platform AND Solid)
//        - Pure C++20 O(1) grid-indexed ContainerNavGraph
//        - BFS connectivity verification from spawn/floor to targets
//        - Deterministic std::mt19937 seeding (zero stdout prints)
// ============================================================

#include "../Include/Common.h"
#include <vector>
#include <string>
#include <unordered_map>

namespace APLG {

// Actual Godot gameplay physics & player collider constants
// Verified against Scenes/Player.tscn & Scripts/PlayerMovement.gd
struct ContainerPhysicsConfig {
    float32 tileSize     = 32.0f;
    float32 moveSpeed    = 180.0f;   // px/s (PlayerMovement.gd move_speed)
    float32 jumpVelocity = -420.0f;  // px/s (PlayerMovement.gd jump_velocity)
    float32 gravity      = 800.0f;   // px/s^2 (PlayerMovement.gd gravity)
    float32 maxFallSpeed = 680.0f;   // px/s (PlayerMovement.gd max_fall_speed)
    float32 playerWidth  = 18.0f;    // px (Player.tscn CollisionShape2D)
    float32 playerHeight = 28.0f;    // px (Player.tscn CollisionShape2D)
    float32 simDt        = 1.0f / 60.0f; // 60 Hz physics tick
    float32 maxSimTime   = 1.8f;     // Max jump arc simulation window (s)

    float32 maxJumpHeightPx() const {
        if (gravity <= 0.0f) return 0.0f;
        return (jumpVelocity * jumpVelocity) / (2.0f * gravity);
    }

    float32 maxJumpHeightTiles() const {
        return tileSize > 0.0f ? maxJumpHeightPx() / tileSize : 0.0f;
    }

    float32 maxFlatJumpRangeTiles() const {
        if (gravity <= 0.0f || tileSize <= 0.0f) return 0.0f;
        float32 airTime = (2.0f * (-jumpVelocity)) / gravity;
        return (moveSpeed * airTime) / tileSize;
    }
};

struct ContainerRect {
    int32 x0 = 0; // Inclusive local tile X
    int32 y0 = 0; // Inclusive local tile Y
    int32 x1 = 0; // Inclusive local tile X
    int32 y1 = 0; // Inclusive local tile Y

    bool contains(int32 x, int32 y) const {
        return x >= x0 && x <= x1 && y >= y0 && y <= y1;
    }

    bool overlapsSpan(int32 x, int32 y, int32 length) const {
        if (y < y0 || y > y1) return false;
        int32 sx1 = x + length - 1;
        return !(sx1 < x0 || x > x1);
    }
};

struct ContainerPlatform {
    int32 x = 0;
    int32 y = 0;
    int32 length = 0;
    int32 connected = 0;
    int32 boundXMin = 0;
    int32 boundXMax = 0;
    int32 boundYMin = 0; // Upper bound in tile Y (smaller Y)
    int32 boundYMax = 0; // Lower bound in tile Y (larger Y)
    int32 leftNode  = -1;
    int32 rightNode = -1;
    bool  isAnchor  = false;
};

struct ContainerEllipse {
    Vec2i sourceTile;
    Vec2  centerPx;
    float32 widths[3]  = {0.0f, 0.0f, 0.0f};
    float32 heights[3] = {0.0f, 0.0f, 0.0f};
    std::vector<Vec2i> candidateTiles;
    std::vector<Vec2i> blockingTiles;
    std::vector<Vec2i> intermediateTiles;
};

struct ContainerNavNode {
    int32 id = -1;
    Vec2i pos; // Standable empty tile directly above solid/platform
    bool isLeft    = false;
    bool isRight   = false;
    bool isLanding = false;
    bool isFloor   = false;
    bool isTarget  = false;
};

enum class ContainerEdgeType {
    Walk = 0,
    Drop = 1,
    Jump = 2
};

struct ContainerNavEdge {
    int32 from = -1;
    int32 to   = -1;
    ContainerEdgeType type = ContainerEdgeType::Walk;
    bool bidirectional = false;
};

// Pure C++20 replacement for Python igraph LevelGraph with O(1) position lookup
class ContainerNavGraph {
public:
    void reset(int32 width, int32 height);

    int32 createNode(Vec2i pos, bool isLeft = false, bool isRight = false,
                     bool isLanding = false, bool isFloor = false, bool isTarget = false);
    bool nodeExists(Vec2i pos) const;
    int32 getNodeIdByPos(Vec2i pos) const;
    ContainerNavNode* getNode(int32 id);
    const ContainerNavNode* getNode(int32 id) const;

    bool edgeExists(int32 from, int32 to) const;
    void createEdge(int32 from, int32 to, ContainerEdgeType type, bool bidirectional = true);
    void deleteEdge(int32 from, int32 to);
    std::vector<int32> getNeighbors(int32 nodeId) const;

    const std::vector<ContainerNavNode>& nodes() const { return m_nodes; }
    const std::vector<ContainerNavEdge>& edges() const { return m_edges; }
    int32 nodeCount() const { return static_cast<int32>(m_nodes.size()); }
    int32 edgeCount() const { return static_cast<int32>(m_edges.size()); }

    // BFS reachability from one or more start node IDs
    std::vector<bool> bfsReachable(const std::vector<int32>& startNodes) const;

private:
    int64 keyFor(Vec2i pos) const {
        return static_cast<int64>(pos.y) * static_cast<int64>(m_width) + static_cast<int64>(pos.x);
    }

    int32 m_width  = 0;
    int32 m_height = 0;
    std::vector<ContainerNavNode> m_nodes;
    std::vector<ContainerNavEdge> m_edges;
    std::vector<int32> m_posToId; // Flat O(1) lookup table (-1 = empty)
    std::vector<std::vector<int32>> m_adj;
};

struct ContainerConfig {
    // Grid dimensions including 1-tile outer perimeter walls
    int32 width  = 40;
    int32 height = 24;

    // Platform generation controls (0 = auto-scale from room area)
    int32 minPlatformCount = 0;
    int32 maxPlatformCount = 0;
    int32 minPlatformLength = 2;
    int32 maxPlatformLength = 5;
    int32 maxAttempts = 0;
    int32 maxChildrenPerParent = 2;

    // Spacing / headroom constraints (tiles)
    int32 boundX      = 1;
    int32 boundYUpper = 3; // >= 2 empty tiles above solid platforms for 28px player
    int32 boundYLower = 1;

    // Branch offsets relative to parent platform edge
    int32 minDx = 2;
    int32 maxDx = 4;
    int32 minDy = -2;
    int32 maxDy = 2;

    // Room-aware masks & navigation anchors (local coordinates)
    std::vector<ContainerRect> keepOutRects;
    std::vector<Vec2i> targetPositions; // Standable tiles (e.g. doorway openings, exit)
    Vec2i spawnPos = Vec2i(-1, -1);     // Optional spawn tile (-1 = auto)
    bool seedFromFloor = true;
    bool repairUnreachableTargets = true;

    // Optional pre-built grid ('#' = solid wall, ' ' = empty)
    std::vector<std::string> baseGrid;

    ContainerPhysicsConfig physics;
    uint32 seed = 1337u;
};

struct ContainerResult {
    std::vector<std::string> grid; // '#', ' ', 'G', 'P'
    std::vector<ContainerPlatform> platforms;
    std::vector<ContainerEllipse> ellipses; // Populated only in reference mode
    ContainerNavGraph graph;
    Vec2i playerPos;
    int32 attemptsUsed = 0;
    int32 targetPlatformCount = 0;
    int32 jumpEdgesCreated = 0;
    int32 jumpEdgesRejectedByPhysics = 0;
    int32 edgesPruned = 0;
    int32 reachableNodeCount = 0;
    int32 reachablePlatformCount = 0;
    int32 totalTargets = 0;
    int32 reachableTargets = 0;
    int32 repairPlatformsAdded = 0;
    bool  firstPlatformReachable = false;
    bool  allTargetsReachable = true;
    bool  feasible = true;
    std::string feasibilityReason;
    uint32 seedUsed = 0;
};

class ContainerGenerator {
public:
    // --------------------------------------------------------
    // 1. Reference-equivalent C++20 port of sami's
    //    project/src/level/container_generator.py
    // --------------------------------------------------------
    static ContainerResult populateContainerReference(int32 width = 40,
                                                      int32 height = 24,
                                                      uint32 seed = 1337u);

    // --------------------------------------------------------
    // 2. Improved, configurable, physics-verified version
    // --------------------------------------------------------
    static ContainerResult populateContainer(const ContainerConfig& config);

    // Overlap check (reference rules vs clean inclusive bounds)
    static bool validPlatformReference(int32 x, int32 y, int32 length,
                                       const std::vector<ContainerPlatform>& platforms,
                                       int32 boundX = 1, int32 boundYUpper = 2, int32 boundYLower = 1);

    static bool validPlatform(int32 x, int32 y, int32 length,
                              const std::vector<ContainerPlatform>& platforms,
                              const ContainerConfig& config,
                              const std::vector<std::string>& grid);

    // Exact Godot physics trajectory + 18x28 AABB collision verification
    static bool canPlayerJumpBetween(Vec2i fromStandTile,
                                     Vec2i toStandTile,
                                     const std::vector<std::string>& grid,
                                     const ContainerPhysicsConfig& physics);
};

} // namespace APLG
