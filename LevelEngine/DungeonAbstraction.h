#pragma once
// ============================================================
// DungeonAbstraction.h
//
// Optimized C++20 port & platformer extension of the dungeon
// room-generation system from Pygame-Platformer (branch: swayam,
// directory: project/src/room/dungeon_abstraction).
//
// Pipeline:
//   1. generateRooms()    — Uniform disk sampling of rooms
//   2. separateRooms()    — Damped iterative overlap separation
//   3. filterMainRooms()  — Keep rooms meeting minimum dimensions
//   4. buildMST()         — Fast flat-vector Bowyer-Watson Delaunay
//                           + Kruskal's MST + optional cycle loops
//   5. packAlongMST()     — Integer-snapped BFS flush edge packing
//                           (zero rounding seams)
//   6. finalizeGraph()    — Compute shared edges, corridor flags,
//                           and room roles (Start/Exit/Combat/Treasure)
//   7. rasterize()        — 3-pass integer grid + shared-wall doors
//                           + L-shaped corridor fallback + playable
//                           interior platformer ledges & enemy spawns
//
// Zero external dependencies (no scipy / networkx required).
// ============================================================

#include "../Include/Common.h"
#include <vector>
#include <string>
#include <random>

namespace APLG {

enum class DungeonRoomRole {
    Start = 0,
    Exit = 1,
    Combat = 2,
    Treasure = 3
};

inline const char* dungeonRoomRoleName(DungeonRoomRole role) {
    switch (role) {
        case DungeonRoomRole::Start:    return "Start";
        case DungeonRoomRole::Exit:     return "Exit";
        case DungeonRoomRole::Combat:   return "Combat";
        case DungeonRoomRole::Treasure: return "Treasure";
    }
    return "Combat";
}

struct DungeonRoom {
    int32 id = 0;
    float64 x = 0.0;
    float64 y = 0.0;
    int32 width = 0;
    int32 height = 0;
    DungeonRoomRole role = DungeonRoomRole::Combat;

    Vec2 center() const {
        return Vec2(
            static_cast<float32>(x + static_cast<float64>(width) * 0.5),
            static_cast<float32>(y + static_cast<float64>(height) * 0.5)
        );
    }

    bool overlaps(const DungeonRoom& other, float64 padding = 0.0) const {
        return (x - padding < other.x + static_cast<float64>(other.width) + padding) &&
               (x + static_cast<float64>(width) + padding > other.x - padding) &&
               (y - padding < other.y + static_cast<float64>(other.height) + padding) &&
               (y + static_cast<float64>(height) + padding > other.y - padding);
    }
};

struct DungeonEdge {
    int32 u = -1;
    int32 v = -1;
    float64 weight = 0.0;
    bool hasSharedEdge = false;
    bool isLoop = false;
    bool needsCorridor = false;
    Vec2 sharedStart;
    Vec2 sharedEnd;
};

struct DungeonPlatformSpan {
    int32 x = 0;       // Grid tile X (inclusive)
    int32 y = 0;       // Grid tile Y
    int32 length = 0;  // Length in tiles
    int32 roomId = -1;
};

struct DungeonConfig {
    Vec2 center = Vec2(0.0f, 0.0f);
    float64 radius = 200.0;
    int32 numRooms = 20;
    int32 minSize = 15;
    int32 maxSize = 35;
    int32 minMainWidth = 25;
    int32 minMainHeight = 25;
    float64 pushStrength = 2.0;
    int32 maxSeparationIterations = 1000;
    float64 minSharedEdge = 16.0;
    float64 slideStep = 2.0;
    float64 loopEdgeRatio = 0.15;    // Fraction of extra valid Delaunay edges to keep as loops
    bool integerSnapPacking = true;  // Snap root and wall candidates to integer grid tiles
    bool generateInteriorPlatforms = true;
    int32 padding = 2;
    int32 doorWidth = 6;
    int32 corridorWidth = 4;
    uint32 seed = 0;
};

struct DungeonStageTimings {
    float64 sampleMs = 0.0;
    float64 separateMs = 0.0;
    float64 filterMs = 0.0;
    float64 delaunayMstMs = 0.0;
    float64 packMs = 0.0;
    float64 finalizeMs = 0.0;
    float64 rasterizeMs = 0.0;
    float64 totalMs = 0.0;
};

struct DungeonRasterMeta {
    int32 minX = 0;
    int32 minY = 0;
    int32 width = 0;
    int32 height = 0;
};

struct DungeonResult {
    std::vector<DungeonRoom> rooms;
    std::vector<DungeonEdge> edges;
    std::vector<DungeonPlatformSpan> interiorPlatforms;
    std::vector<Vec2i> doorwayCenters;
    std::vector<std::string> charMatrix;
    DungeonRasterMeta meta;
    DungeonStageTimings timings;
    LevelData levelData;
    int32 rootRoomId = -1;
    int32 startRoomId = -1;
    int32 exitRoomId = -1;
    int32 loopEdgeCount = 0;
    int32 corridorCount = 0;
    int32 separationIterationsUsed = 0;
    uint32 seedUsed = 0;
    bool valid = false;
    std::string reason;
};

class DungeonAbstraction {
public:
    explicit DungeonAbstraction(Vec2 center = Vec2(0.0f, 0.0f), float64 radius = 200.0);

    void seed(uint32 s);

    void generateRooms(int32 numRooms, int32 minSize, int32 maxSize);
    int32 separateRooms(float64 pushStrength = 2.0, int32 maxIterations = 1000);
    void filterMainRooms(int32 minW, int32 minH);
    const std::vector<std::pair<int32, int32>>& buildMST();
    void packAlongMST(float64 minSharedEdge = 16.0, float64 slideStep = 2.0, bool integerSnap = true);
    const std::vector<DungeonEdge>& finalizeGraph(float64 loopEdgeRatio = 0.15);

    // Full end-to-end pipeline
    static DungeonResult generate(const DungeonConfig& config);

    // 3-pass rasterizer + L-shaped corridor fallback + interior platformer ledges
    static void rasterize(const std::vector<DungeonRoom>& rooms,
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
                          char wallChar = '#',
                          char floorChar = '.',
                          char emptyChar = ' ',
                          char doorChar = '.');

    static std::string matrixToString(const std::vector<std::string>& matrix);

    const std::vector<DungeonRoom>& getAllRooms() const { return m_rooms; }
    const std::vector<DungeonRoom>& getMainRooms() const { return m_mainRooms; }
    const std::vector<std::pair<int32, int32>>& getMSTPairs() const { return m_mstPairs; }
    const std::vector<std::pair<int32, int32>>& getCandidatePairs() const { return m_candidatePairs; }
    const std::vector<DungeonEdge>& getEdges() const { return m_edges; }
    int32 getRootRoomId() const { return m_rootRoomId; }
    int32 getStartRoomId() const { return m_startRoomId; }
    int32 getExitRoomId() const { return m_exitRoomId; }

private:
    struct CandidatePos {
        float64 x;
        float64 y;
    };

    bool snapChildToParent(const DungeonRoom& parent,
                           DungeonRoom& child,
                           const std::vector<int32>& placedIds,
                           float64 minOverlap,
                           float64 slideStep,
                           bool integerSnap) const;

    std::vector<CandidatePos> generateWallCandidates(const DungeonRoom& parent,
                                                     const DungeonRoom& child,
                                                     int32 side, // 0=right, 1=left, 2=bottom, 3=top
                                                     float64 minOverlap,
                                                     float64 slideStep,
                                                     bool integerSnap) const;

    void assignRoomRoles();

    static bool computeSharedEdge(const DungeonRoom& r1,
                                  const DungeonRoom& r2,
                                  Vec2& outStart,
                                  Vec2& outEnd,
                                  float64 eps = 1e-2);

    Vec2 m_center;
    float64 m_radius;
    std::mt19937 m_rng;
    std::vector<DungeonRoom> m_rooms;
    std::vector<DungeonRoom> m_mainRooms;
    std::vector<std::pair<int32, int32>> m_candidatePairs;
    std::vector<std::pair<int32, int32>> m_mstPairs;
    std::vector<DungeonEdge> m_edges;
    int32 m_rootRoomId = -1;
    int32 m_startRoomId = -1;
    int32 m_exitRoomId = -1;
};

} // namespace APLG
