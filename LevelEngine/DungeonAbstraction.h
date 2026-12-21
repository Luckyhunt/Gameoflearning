#pragma once
// ============================================================
// DungeonAbstraction.h
//
// C++20 port of the procedural dungeon room-generation system
// from Pygame-Platformer (branch: swayam,
// directory: project/src/room/dungeon_abstraction).
//
// Pipeline:
//   1. generateRooms()    — Uniform disk sampling of rooms
//   2. separateRooms()    — Iterative overlap push separation
//   3. filterMainRooms()  — Keep rooms meeting minimum dimensions
//   4. buildMST()         — Bowyer-Watson Delaunay + Kruskal's MST
//   5. packAlongMST()     — BFS flush edge-packing from centroid root
//   6. finalizeGraph()    — Compute edge weights & shared wall segments
//   7. rasterize()        — 3-pass integer grid + shared-wall door carving
//
// Zero external dependencies (no scipy / networkx required).
// ============================================================

#include "../Include/Common.h"
#include <vector>
#include <string>
#include <random>
#include <optional>

namespace APLG {

struct DungeonRoom {
    int32 id = 0;
    float64 x = 0.0;
    float64 y = 0.0;
    int32 width = 0;
    int32 height = 0;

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
    Vec2 sharedStart;
    Vec2 sharedEnd;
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
    float64 minSharedEdge = 20.0;
    float64 slideStep = 4.0;
    int32 padding = 2;
    int32 doorWidth = 8;
    uint32 seed = 0;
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
    std::vector<std::string> charMatrix;
    DungeonRasterMeta meta;
    LevelData levelData;
    int32 rootRoomId = -1;
    uint32 seedUsed = 0;
    bool valid = false;
    std::string reason;
};

class DungeonAbstraction {
public:
    explicit DungeonAbstraction(Vec2 center = Vec2(0.0f, 0.0f), float64 radius = 200.0);

    void seed(uint32 s);

    void generateRooms(int32 numRooms, int32 minSize, int32 maxSize);
    void separateRooms(float64 pushStrength = 2.0, int32 maxIterations = 1000);
    void filterMainRooms(int32 minW, int32 minH);
    const std::vector<std::pair<int32, int32>>& buildMST();
    void packAlongMST(float64 minSharedEdge = 20.0, float64 slideStep = 4.0);
    const std::vector<DungeonEdge>& finalizeGraph();

    // Full end-to-end pipeline (mirrors dungeon_abstraction/main.py)
    static DungeonResult generate(const DungeonConfig& config);

    // 3-pass rasterizer (mirrors matrix_rasterizer.py::graph_to_char_matrix)
    static void rasterize(const std::vector<DungeonRoom>& rooms,
                          const std::vector<DungeonEdge>& edges,
                          int32 padding,
                          int32 doorWidth,
                          std::vector<std::string>& outCharMatrix,
                          DungeonRasterMeta& outMeta,
                          LevelData& outLevelData,
                          char wallChar = '#',
                          char floorChar = '.',
                          char emptyChar = ' ',
                          char doorChar = '.');

    static std::string matrixToString(const std::vector<std::string>& matrix);

    const std::vector<DungeonRoom>& getAllRooms() const { return m_rooms; }
    const std::vector<DungeonRoom>& getMainRooms() const { return m_mainRooms; }
    const std::vector<std::pair<int32, int32>>& getMSTPairs() const { return m_mstPairs; }
    const std::vector<DungeonEdge>& getEdges() const { return m_edges; }
    int32 getRootRoomId() const { return m_rootRoomId; }

private:
    struct CandidatePos {
        float64 x;
        float64 y;
    };

    void snapChildToParent(const DungeonRoom& parent,
                           DungeonRoom& child,
                           const std::vector<int32>& placedIds,
                           float64 minOverlap,
                           float64 slideStep) const;

    std::vector<CandidatePos> generateWallCandidates(const DungeonRoom& parent,
                                                     const DungeonRoom& child,
                                                     int32 side, // 0=right, 1=left, 2=bottom, 3=top
                                                     float64 minOverlap,
                                                     float64 slideStep) const;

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
    std::vector<std::pair<int32, int32>> m_mstPairs;
    std::vector<DungeonEdge> m_edges;
    int32 m_rootRoomId = -1;
};

} // namespace APLG
