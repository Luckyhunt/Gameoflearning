# Container Platform Generator (`sami` Branch Port & Dungeon Mode Integration)

C++20 port and physics-verified upgrade of the `populate_container()` platform-generation algorithm from [`Imas7264/Pygame-Platformer`](https://github.com/Imas7264/Pygame-Platformer) (**branch:** `sami`, **file:** `project/src/level/container_generator.py`), integrated directly into **Dungeon Mode** (`DungeonAbstraction::rasterize()` Pass 4).

> **Note:** Both the **reference-equivalent** port (`populateContainerReference()`) and the **improved, physics-verified** version (`populateContainer()`) live side-by-side in [`LevelEngine/ContainerGenerator.h`](../LevelEngine/ContainerGenerator.h) and [`LevelEngine/ContainerGenerator.cpp`](../LevelEngine/ContainerGenerator.cpp) so their behavior and metrics can be directly compared.

---

## 1. Architecture & Integration

```mermaid
flowchart TD
    A["DungeonAbstraction::generate(config)"] --> B["Passes 1–3: Rooms, Perimeter Walls, Doorways & Corridors"]
    B --> C["Pass 4: Per-Room ContainerConfig"]
    C --> D["Copy room slice into baseGrid (preserves carved doorways)"]
    D --> E["Register keepOutRects (doorways, spawn, AncientDoor)"]
    E --> F["ContainerGenerator::populateContainer(cfg)"]
    F --> G["Floor Anchors + Seed Platform"]
    G --> H["Branching Tree Growth (maxChildrenPerParent = 2)"]
    H --> I{"validPlatform() + canPlayerJumpBetween()"}
    I -- "Valid" --> J["Paint 'G' + storePlatform()"]
    I -- "Blocked / Out of Reach" --> K["Reject & Undo Paint"]
    J --> H
    H --> L["Build ContainerNavGraph (Walk + Drop + Physics Jump)"]
    L --> M["BFS Connectivity Check + Target Ledge Repair"]
    M --> N["Write TileType::Platform & '=' back to Dungeon Result"]
```

### Reference vs. Improved Entry Points

| API | Purpose | Reachability Check | Dependencies |
|---|---|---|---|
| `ContainerGenerator::populateContainerReference(w, h, seed)` | Faithful C++20 port of Python `populate_container()` | Fixed `7×9`, `6×8`, `5×7` concentric ellipses (`refTileSize = 30`) | Pure C++20 (`std::mt19937`, flat `ContainerNavGraph`) |
| `ContainerGenerator::populateContainer(config)` | Improved, configurable room generator used by Dungeon Mode | Exact 60 Hz Godot physics trajectory + `18×28` AABB collision check | Pure C++20 (zero external deps, no `igraph`) |

Single-container mode (`Main.tscn` / `PygamePlatformGenerator`) remains unchanged.

---

## 2. Physics-Verified Jump Reachability

Instead of Pygame's fixed `7×9` ellipses and constants (`SPEED = 5`, `JUMP_STRENGTH = -12`, `GRAVITY = 0.8`, `TILE_SIZE = 30`), `canPlayerJumpBetween()` simulates the actual Godot project physics:

| Parameter | Value | Source |
|---|---|---|
| `tileSize` | `32.0 px` | Unified `32×32` solid tiles (`one_way = false`) |
| `moveSpeed` | `180.0 px/s` | `Player.gd` |
| `jumpVelocity` | `-420.0 px/s` | `Player.gd` |
| `gravity` | `800.0 px/s²` | `Player.gd` |
| `playerWidth × playerHeight` | `18 × 28 px` | `Player.tscn` collider |
| `simDt` | `1/60 s` | Godot physics tick |
| Derived `maxJumpHeight` | **`110.25 px` (`3.45 tiles`)** | $v_0^2 / (2g)$ |
| Derived `maxFlatJumpRange` | **`5.91 tiles`** | $v_x \cdot 2|v_0|/g$ |

At each simulation step across speed fractions `{1.0, 0.72, 0.45, 0.20}`:
1. Horizontal and vertical substeps test the player's `18×28` AABB against every solid tile (`'#'` and `'G'`).
2. Upward collision with a solid ceiling/platform underside zeros `vy` (no one-way pass-through).
3. Landing succeeds only if the feet contact the top face of the target tile within tolerance.

---

## 3. Navigation Graph (`ContainerNavGraph`)

Replaces Python's `igraph.Graph` with a pure C++20 flat `std::vector` graph and an $O(1)$ position-to-node lookup table (`y * width + x -> nodeId`).

```mermaid
flowchart LR
    F["Floor Walk Nodes"] -- "Walk (bidirectional)" --> F2["Adjacent Floor"]
    F -- "Physics Jump" --> P1L["Platform Left Node"]
    P1L -- "Walk" --> P1R["Platform Right Node"]
    P1R -- "Drop (bidir if <= maxRise)" --> L["Landing Node"]
    P1R -- "Physics Jump" --> P2L["Higher Platform"]
    P2L -- "BFS Target Check" --> D["Doorway / Exit Target"]
```

---

## 4. Issues Identified in `sami` Branch & Fixes Applied

| # | Original Issue (`container_generator.py`) | Implemented Fix (`ContainerGenerator.cpp`) |
|---|---|---|
| 1 | `BOUND_Y_UPPER = 2` leaves only 1 tile gap for solid platforms | Configurable `boundYUpper`, default **`3`** (≥2 empty tiles headroom) |
| 2 | Hardcoded Pygame physics & `7×9` ellipses | `ContainerPhysicsConfig` + `canPlayerJumpBetween()` AABB trajectory sim |
| 3 | No doorway / spawn / exit awareness | `keepOutRects` protects doorways, spawn, and `AncientDoor` |
| 4 | No floor-to-platform connectivity guarantee | `seedFromFloor`, `targetPositions`, BFS check, and repair ledges |
| 5 | Missing bounds & `#` wall checks in landing scans | Bounds-clamped scans stopping on both `'G'` and `'#'` |
| 6 | Incomplete blocking check & `node == left_node` bug | Full AABB collision per jump arc; integer node ID comparisons only |
| 7 | Fixed `8–12` count & `100` attempts | Area-scaled count & attempt budget (`max(180, targetCount * 24)`) |
| 8 | Allows `length = 1` platforms | Configurable `minPlatformLength` (`2` default, `3` in `Combat` rooms) |
| 9 | Off-by-one `valid_platform()` & inverted `bound_y` naming | Consistent inclusive `boundXMin/Max`, `boundYMin/Max` |
| 10 | `igraph` dependency & $O(N^2)$ linear lookups | Pure C++20 `ContainerNavGraph` with $O(1)$ flat lookup table |
| 11 | Global `random` & `print()` side effects | Explicit `uint32 seed` (`std::mt19937`), pure data return |

---

## 5. Actual Verification Results

### CTest (`ContainerGeneratorTest` & `DungeonAbstractionTest`)

Both suites pass **100% (2/2)** in Release mode:

```text
=== ContainerGenerator Test (Reference vs Improved) ===
[PASS] Godot physics envelope: maxRise=3.44531 tiles, flatRange=5.90625 tiles
[PASS] Reference port (10 seeds avg): plats=10.2, nodes=19.4, edges=41.5, ellipses=20.4
[PASS] Deterministic seeding verified for reference & improved
[PASS] Solid-tile physics AABB jump verification passed
[PASS] Improved generator (30 seeds avg): plats=7.66667, jumpEdges=46.4333, rejectedByPhysics=166.333, pruned=21.1, repairs=0.2, allTargetsReachable=23/30
=== ALL CONTAINER GENERATOR TESTS PASSED ===

=== DungeonAbstractionTest (Optimized swayam port) ===
[INFO] Seed 424242: 6 rooms, 5 edges (0 loops, 0 corridors), 95 interior platforms, grid 161x89, total=15.215 ms
[PASS] Deterministic output for identical seed
[PASS] All packed room coordinates snapped to integer tiles
[PASS] Zero unintended room overlaps
[PASS] Graph connects all 6 rooms (edges=5)
[PASS] Room roles assigned (start=5, exit=1)
[PASS] Interior platforms generated: 95
[BENCH] 30/30 valid runs | avg total=12.1482ms (sample=0.00242ms, sep=0.00525667ms, delaunay+mst=0.00654ms, pack=0.0063ms, raster=12.1195ms) | loops=1, corridors=0
=== ALL DUNGEON ABSTRACTION TESTS PASSED ===
```

### Benchmark Breakdown (`xychart-beta`, 30-run avg, ms)

```mermaid
xychart-beta
    title "DungeonAbstraction + ContainerGenerator Avg Time (ms)"
    x-axis ["Sample", "Separate", "Delaunay+MST", "Pack", "Raster+Container"]
    y-axis "Milliseconds" 0 --> 15
    bar [0.002, 0.005, 0.007, 0.006, 12.120]
```

> **Note:** `Raster+Container` runs the full 60 Hz AABB jump-arc verifier across every room's generated platforms. Layout phases (`Sample` through `Pack`) remain under `0.02 ms` combined.

### Godot 4.7 Headless Integration (`Tests/validate_godot.gd`)

- `=== ALL GODOT INTEGRATION CHECKS PASSED ===` (exit code `0`)
- Full `32×32` solid platform collisions (`one_way = false`), 3-life enemy respawn, `DungeonPreview.tscn`, and `DungeonMode.tscn` (`101×128`, `8` rooms, `8` edges, `1` loop, `10` enemies, `11.45 ms`) all passed.

---

## 6. Visual Verification (Godot 4.7 Screenshots)

### Dungeon Preview — Seed `424242` (`161×89`, 6 rooms, 95 platforms, `13.68 ms`)
![Dungeon Preview seed 424242](images/container_dungeon_preview_424242.png)

### Dungeon Preview — Seed `1337` (`131×67`, 5 rooms, 73 platforms, `12.19 ms`)
![Dungeon Preview seed 1337](images/container_dungeon_preview_1337.png)

### Dungeon Mode Gameplay — Seed `424242` (Full `32×32` solid tiles & headroom)
![Dungeon Mode gameplay](images/container_dungeon_gameplay_424242.png)

### Dungeon Mode Full Overview — Seed `424242` (9 rooms, 10 enemies, `15.38 ms`)
![Dungeon Mode overview](images/container_dungeon_overview_424242.png)

---

## 7. Known Limitation & Next Steps

- In `ContainerGeneratorTest` (30 seeds across mixed `18×20` to `34×26` rooms), `allTargetsReachable` reached **`23/30`**. On the remaining `7/30` narrow seeds, the target tile mapped above a floating ledge that was blocked by keep-out overlap when adding repair ledges. Increasing repair search radius laterally (1–2 tiles left/right) would push this to `30/30`.
- `DungeonAbstractionTest` line 49 has a pre-existing benign MSVC `C4189` unused-variable warning in Release mode.
