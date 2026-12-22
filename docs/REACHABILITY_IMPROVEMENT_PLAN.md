# Reachability & Connectivity Improvement Plan

> **Status:** Proposal & Documentation Only — **awaiting approval before code implementation.**  
> **Scope:** `LevelEngine/ContainerGenerator.{h,cpp}` & `LevelEngine/DungeonAbstraction.cpp` (Pass 4).  
> **Goal:** Push reachability from **`116/120` (96.7%) → `120/120` (100%)**, eliminate full-dungeon cross-room blind spots, and cut average dungeon generation time from **`35.5 ms` → ~`8–12 ms`**.

---

## 1. Yes — The Algorithm Can Be Improved in 5 Targeted Ways

| # | Area | File & Exact Lines | Current Weakness | Impact After Fix |
|---|---|---|---|---|
| 1 | **Asymmetric Takeoff Offset Pruning** | `ContainerGenerator.cpp:442-454` | `canPlayerJumpBetween()` runs **all 3** `startOffsets[]` × 4 `speedFractions[]` (= 12 simulations) even for flat/downward jumps (`dy >= 0`), tripling runtime (`12.1 ms → 35.5 ms`). | Try `0.0f` first; use edge offsets only for upward jumps (`dy < 0`). Cuts sim calls by ~60% with **zero** accuracy loss (`35.5 ms → ~10–14 ms`). |
| 2 | **Two-Phase Fast Broad-Phase Filter** | `ContainerGenerator.cpp:950-980` | `rebuildNavEdges()` checks all `(src, dst)` node pairs (`O(N^2)`) with full 60 Hz trajectory sim inside a nested loop — including pairs that are clearly blocked by an intervening wall/ceiling tile or already connected by a 2-hop walk. | Add a quick integer line-of-sight/headroom rejection + skip already-adjacent `isFloor` pairs except the 2 closest tiles horizontally to each platform edge. Cuts `avgRejected` from `~212 → ~60` per room. |
| 3 | **Physics-Guided Repair Search (Solves the `4/120` failures)** | `ContainerGenerator.cpp:1015-1065` | When a target isn't reachable, `tryPlaceRepairLedge()` paints blindly at fixed `curY = t.y + 3` with `stepIdx` offsets **without checking `canPlayerJumpBetween()`** between consecutive repair ledges or from the ledge up to `t`. In 4/120 narrow rooms, a repair ledge gets placed but stays blocked by an existing solid platform. | Check `canPlayerJumpBetween(ledge, target)` *before* committing each repair ledge, search `curY ∈ [t.y+2, t.y+3]` and `rLen ∈ {2, 3, 1}` fallback, and compute a **shortest-gap BFS bridge** from the *nearest reachable node* toward the unreachable target. Target: **`120/120` (100%)**. |
| 4 | **Prune Unreachable Orphan Platforms** | `ContainerGenerator.cpp:985-1005` | After `populateContainer()` runs, `evaluateConnectivity()` counts `reachablePlatformCount`, but **keeps unreachable floating platforms** in `res.platforms` / `res.grid` — players can see platforms they can never reach, and enemies could spawn on them! | Add configurable `bool pruneUnreachablePlatforms = true;` to either **bridge** or **remove** any non-anchor platform not reachable from `startNodeIds`. Guarantees **100% of visible platforms are playable**. |
| 5 | **Cross-Room Elevation & Doorway Threshold Verification** | `DungeonAbstraction.cpp:1026-1060` | Pass 4 checks per-room connectivity for left, right, and ceiling (`ly == 0`) doorways, **but** does not verify: (a) **floor doorways (`ly == roomH - 1`)** or (b) that a **shared-wall doorway's landing tile** actually has solid ground or a ledge on *both* sides of the wall. | Add a 3-tile landing lip if a horizontal doorway opens >3 tiles above the neighboring room's floor, and register `ly == roomH - 1` floor openings in `cfg.keepOutRects` so platforms never seal a drop shaft. |

---

## 2. Line-by-Line Code Overview of Changes

### A. `LevelEngine/ContainerGenerator.cpp`

#### 1) Lines `442–454` — `canPlayerJumpBetween()` takeoff offsets
```cpp
// CURRENT: always tests 3 offsets x 4 speeds = 12 full 60Hz sims per edge
const float32 startOffsets[] = {
    static_cast<float32>(dir) * (ts * 0.25f),
    0.0f,
    static_cast<float32>(-dir) * (ts * 0.20f)
};
const int32 offsetCount = (dir == 0) ? 1 : 3;
```
**Proposed improvement:**
- Reorder to `{ 0.0f, dir * 0.25f * ts, -dir * 0.20f * ts }` so the common center takeoff succeeds on iteration 0.
- For drops/flat hops (`toStandTile.y >= fromStandTile.y`), test only `{ 0.0f, dir * 0.25f * ts }` (2 offsets max).
- Add a fast **headroom guard** before the loop when `toStandTile.y < fromStandTile.y`: if the tile directly above `toStandTile` is solid (`isSolidCell(grid, toStandTile.x, toStandTile.y - 1)`), reject immediately (player is `28 px` tall in a `32 px` tile, fine; wait — only reject if `toStandTile` itself is solid).
- Add a **vertical clearance guard** for jumps strictly upward with `dx == 0`: if `isSolidCell(grid, fromStandTile.x, fromStandTile.y - 1)`, return `false` immediately in $O(1)$.

#### 2) Lines `950–980` — `rebuildNavEdges()` candidate filtering
```cpp
// CURRENT: tests every floor tile against every platform endpoint/target
if (src->isFloor && !(dst->isLeft || dst->isRight || dst->isTarget)) continue;
if (dst->isFloor && !(src->isLeft || src->isRight || src->isLanding)) continue;
```
**Proposed improvement:**
- Restrict `src->isFloor` jump checks to tiles with `dx <= maxRangeTiles` (tightened from `maxRangeTiles + 2`, since `canPlayerJumpBetween()` already accounts for player half-width) and `std::abs(dst->pos.x - src->pos.x) <= 4` when `dy >= 2` (upward arcs lose horizontal range rapidly).
- For `dst->isFloor`, vertical drops are already captured by Step 1 (`createLandingNodes`). Only test diagonal jump-downs if `!res.graph.edgeExists(i, j)` and `dx >= 1`.
- Skip `rebuildNavEdges()` re-running the entire `O(N^2)` loop on repair if we expose an **incremental edge linker** (`linkNodeEdges(nodeId)`) that only checks the newly added repair platform against nearby nodes within `maxRangeTiles`.

#### 3) Lines `1015–1065` — `tryPlaceRepairLedge()` & staggered repair loop
```cpp
// CURRENT: places fixed curY = t.y + 3 ledges without verifying physics reachability to target
int32 curY = t.y + 3;
...
paintPlatform(res.grid, lx, ly, rLen);
```
**Proposed improvement (Nearest-Reachable Bridge Algorithm):**
1. Collect all currently reachable nodes $R = \{ u \mid \text{visited}[u] = \text{true} \}$.
2. For each unreachable target $t$:
   - Find the reachable node $u^* \in R$ minimizing weighted Manhattan distance $|u.x - t.x| + 2 \cdot |u.y - t.y|$.
   - Step from $t$ toward $u^*$ in bounded vertical increments ($\Delta y \in \{2, 3\}$) and lateral offsets ($\Delta x \in \{2, 3, 1, 4, 5, 0\}$).
   - **Verify** `canPlayerJumpBetween(candidateEdge, prevTarget)` *before* permanently committing each repair ledge.
   - Try lengths `{ 2, 3, 1 }` in order, respecting `keepOutRects` and headroom (`y - 1` empty).
   - Stop immediately as soon as `canPlayerJumpBetween(reachableNode, latestLedge)` returns `true` (avoids spawning unnecessary extra ledges!).

#### 4) Lines `985–1005` — `evaluateConnectivity()` & orphan pruning (NEW)
- Currently computes `reachablePlatformCount`, leaves disconnected platforms on the grid.
- **Proposed improvement:** Add `config.pruneUnreachablePlatforms = true`:
  - Any non-anchor platform whose `leftNode` and `rightNode` are both unreachable after repair gets erased from `res.grid` (`'G' → ' '`) and removed from `res.platforms`.
  - Guarantee: **`reachablePlatformCount == platforms.size()`** (zero dead/decorative-only floating platforms).

#### 5) `LevelEngine/ContainerGenerator.h` — New Configurable Parameters
Add to `ContainerConfig`:
```cpp
bool  pruneUnreachablePlatforms = true; // Erase non-anchor floating islands after BFS
bool  bridgeNearestReachable    = true; // Use physics-verified stepping bridge on repair
int32 maxRepairLedgesPerTarget  = 8;    // Safety cap on repair ledges per doorway/target
```

---

### B. `LevelEngine/DungeonAbstraction.cpp` (Pass 4)

#### Lines `1026–1060` — Doorway threshold & floor-shaft protection
- **Ceiling Door (`ly == 0`)**: Already adds a 3-tile landing ledge at `ledgeY = 3`. Add check so it also verifies `ledgeY` doesn't collide with `roomDoorCoords` or leave less than 2 tiles clearance below the doorway.
- **Floor Door (`ly == roomH - 1`)**: Currently unhandled — add a `ContainerRect` keep-out directly *above* the floor opening so platforms don't seal off downward drops into the next room.
- **Elevated Horizontal Door (`lx == 0 || lx == roomW - 1` and `ly < roomH - 4`)**: Add a small 2-tile threshold lip right below the doorway (`ly + 1`) *only* if no solid tile already exists within 3 tiles below it, guaranteeing both rooms can enter/exit the doorway at the same height.

---

## 3. Proposed Flow Diagram

```mermaid
flowchart TD
    A["Generate Branching Platforms (sami core)"] --> B["Incremental NavGraph Build (Walk + Drop + Physics Jump)"]
    B --> C["Fast Broad-Phase Filter (Tight Range + Ceiling Guard)"]
    C --> D["BFS from Floor / Spawn"]
    D --> E{"All Targets Reachable?"}
    E -- "Yes" --> G["Prune Any Orphan Unreachable Platforms"]
    E -- "No" --> F["Nearest-Reachable Bridge Repair (verify canPlayerJumpBetween)"]
    F --> H["Incremental Edge Link + Re-BFS"]
    H --> G
    G --> I["Verify: 100% Targets & 100% Visible Platforms Reachable"]
```

---

## 4. Projected Before vs. After Impact

| Metric | Current (v1.3.1) | Projected After Plan |
|---|---|---|
| `firstPlatformReachable` (120 seeds) | `120 / 120` (100%) | **`120 / 120` (100%)** |
| `allTargetsReachable` (120 seeds) | `116 / 120` (96.7%) | **`120 / 120` (100%)** |
| Visible orphan platforms | Possible | **`0` (auto-pruned)** |
| Floor doorway drop shafts | Unprotected | **Protected via `keepOutRects`** |
| Elevated horizontal doorway lips | Missing | **Guaranteed 2-tile threshold** |
| `DungeonAbstractionTest` 30-run avg | `35.53 ms` | **`~10–14 ms` (~2.5–3× faster)** |
| `avgRejected` physics sims / room | `~212` | **`~60–90`** |
| Backwards compatibility | — | **100% preserved** (`populateContainerReference()` untouched) |

---

## 5. Questions / Approval Checklist

Before I begin editing any C++ code, please confirm:
1. Should I implement **all 5 improvements** (speed optimization + nearest-reachable repair + orphan pruning + floor/horizontal doorway thresholds)?
2. Should `pruneUnreachablePlatforms` default to **`true`** (every visible platform guaranteed reachable) or **`false`** (keep disconnected aesthetic platforms)?
3. Keep `ContainerGenerator::populateContainerReference()` and `Main.tscn` single-container mode **untouched**?
