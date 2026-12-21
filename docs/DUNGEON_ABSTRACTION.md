# Dungeon Abstraction — C++20 Port, Optimizations & Godot Integration

This document explains the **C++20 port and platformer optimization** of the procedural dungeon room-generation system from `Imas7264/Pygame-Platformer` (branch: `swayam`, directory: `project/src/room/dungeon_abstraction`) and its integration into the Godot 4.7 project via GDExtension (**Option A: dedicated playable Dungeon Mode + preview scene**).

---

## 1. Architecture & Generation Pipeline

All procedural generation lives in pure C++20 (`LevelEngine/DungeonAbstraction.h`, `.cpp`) with **zero external Python dependencies** (`scipy` and `networkx` replaced with a fast flat-vector Bowyer-Watson Delaunay triangulator and Disjoint-Set Kruskal's MST). `EngineBridge` acts as a thin GDExtension marshaling adapter.

```mermaid
flowchart LR
    A["1. Uniform Disk Sampling\n(generateRooms)"] --> B["2. Damped Separation\n(separateRooms)"]
    B --> C["3. Main Room Filter\n(filterMainRooms)"]
    C --> D["4. Flat-Vector Delaunay\n+ Kruskal MST (buildMST)"]
    D --> E["5. Integer-Snapped BFS\nWall Packing (packAlongMST)"]
    E --> F["6. Shared Edges, Loops\n& Roles (finalizeGraph)"]
    F --> G["7. 3-Pass Rasterizer +\nCorridors & Platforms"]
```

### Runtime Integration Sequence (Godot ↔ C++ GDExtension)

```mermaid
sequenceDiagram
    participant MM as MainMenu.gd
    participant DM as DungeonMode.gd
    participant EB as EngineBridge (C++)
    participant DA as DungeonAbstraction (C++20)
    participant LR as LevelRenderer.gd / TileMapLayer

    MM->>DM: Scene change (DUNGEON MODE)
    DM->>EB: generate_dungeon_layout(params)
    EB->>DA: DungeonAbstraction::generate(cfg)
    DA-->>EB: DungeonResult (rooms, edges, platforms, tiles, timings)
    EB-->>DM: Godot Dictionary
    DM->>LR: set_biome_config() & render(data)
    DM->>DM: Spawn Knight (Start), AncientDoor (Exit), Enemies (Combat)
    DM->>DM: Configure Follow Camera + Overview Camera (F) + Minimap
```

---

## 2. Optimizations Over Reference `swayam` Implementation

| Area | Reference Python (`swayam`) | Optimized C++20 Port | Benefit |
| :--- | :--- | :--- | :--- |
| **Delaunay Triangulation** | `scipy.spatial.Delaunay` | Flat-vector Bowyer-Watson with precomputed circumcircles (`std::sort`, zero `std::map`) | Zero external deps, minimal heap allocation |
| **Overlap Separation** | Undamped fixed step | Adaptive damping after iteration 200 | Fewer oscillations and tighter clusters |
| **Room Packing & Seams** | Floating-point coordinates snapped later during rasterization | Root and wall candidates snapped to **integer tile edges** during BFS packing + multi-parent fallback | Eliminates 1-tile float-rounding doorway seams |
| **Connectivity Guarantee** | Unpacked fallback if all 4 sides collide (disconnected rooms) | Multi-parent attachment fallback + walled **L-shaped corridor carving** | 100% connected dungeon graph across every seed |
| **Graph Replayability** | Pure MST tree only | Optional **cycle/loop edges** (`loop_edge_ratio`) along shared walls | Alternate routes and shortcuts |
| **Room Semantics** | All rooms identical | Graph-diameter **Start → Exit**, dead-end **Treasure**, interior **Combat** | Clear progression goals for gameplay |
| **2D Platformer Traversal** | Empty rectangular boxes | Staggered climbable **interior platforms** spaced 3 rows vertically | Playable directly by the Knight controller |

---

## 3. Measured C++20 Performance Profile

Measured with `DungeonAbstractionTest.exe` across **30 seeds** (`numRooms=20`, `minMain=25×25`, `generateInteriorPlatforms=true`, Release MSVC x64):

- **Valid Runs**: `30 / 30` (100%)
- **Zero Overlaps**: `30 / 30`
- **Average Total Time**: **`0.070 ms`** per dungeon (`< 0.5%` of a 16.6 ms 60 FPS frame budget)
- **Corridors Needed (Fallback)**: `0` (integer-snapped BFS packing achieved flush walls on all 30 seeds)

```mermaid
xychart-beta
    title "Average C++20 Dungeon Generation Time per Stage (microseconds, 30 seeds)"
    x-axis ["Sample", "Separate", "Delaunay+MST", "BFS Pack", "Raster+Plats", "Total"]
    y-axis "Time (us)" 0 --> 80
    bar [1.7, 4.2, 3.7, 4.9, 50.5, 70.1]
```

---

## 4. In-Game Screenshots (Godot 4.7)

### Main Menu with `DUNGEON MODE`
![Main Menu showing Dungeon Mode button](./images/main_menu.png)

### Whole Dungeon Preview (`DungeonPreview.tscn`, seed `424242`)
Green = Start room, Blue = Combat rooms, Red = Exit room, Yellow = Shared walls, Blue lines = MST edges.
![Dungeon Preview showing full connected layout](./images/dungeon_preview.png)

### Playable Dungeon Mode — Gameplay Close-Up (`DungeonMode.tscn`)
Full solid `32×32` biome tiles, interior climbable platforms, HUD, and live Minimap showing all connected rooms.
![Dungeon Mode gameplay close-up](./images/dungeon_mode_gameplay.png)

### Playable Dungeon Mode — Full-Dungeon Overview Camera (`F`)
![Dungeon Mode overview camera showing entire playable dungeon](./images/dungeon_mode_overview.png)

---

## 5. Files & API Reference

| File | Role |
| :--- | :--- |
| `LevelEngine/DungeonAbstraction.h` / `.cpp` | Pure C++20 room generator, Delaunay/MST, packer, corridor fallback, interior platform builder, and stage profiler |
| `Engine/EngineBridge.h` / `.cpp` | Exposes `generate_dungeon_layout(params: Dictionary) -> Dictionary` to GDScript |
| `Tests/LevelEngine/DungeonAbstractionTest.cpp` | Automated CTest verifying determinism, integer snapping, non-overlap, connectivity, room roles, interior platforms, and 30-seed benchmarks |
| `godot_project/adaptiveproceduralplatformer/Scripts/DungeonGeneratorView.gd` | Renders the dungeon with auto-fit camera and debug overlay (`G` regenerate, `F` refit, Mouse Wheel zoom) |
| `godot_project/adaptiveproceduralplatformer/Scenes/DungeonPreview.tscn` | Standalone dungeon inspection scene |
| `godot_project/adaptiveproceduralplatformer/Scripts/DungeonMode.gd` | Playable **Option A** dungeon mode (Knight in Start room, `AncientDoor` in Exit room, Combat room enemies with full restart respawn, biome cycling, Overview camera `F`, Minimap) |
| `godot_project/adaptiveproceduralplatformer/Scenes/DungeonMode.tscn` | Playable dungeon scene launched from `MainMenu.gd` (`DUNGEON MODE`) |

### `EngineBridge.generate_dungeon_layout(params)` Keys
- **Inputs (optional Dictionary)**: `num_rooms`, `min_size`, `max_size`, `min_main_width`, `min_main_height`, `radius`, `push_strength`, `min_shared_edge`, `slide_step`, `loop_edge_ratio`, `integer_snap_packing`, `generate_interior_platforms`, `padding`, `door_width`, `corridor_width`, `seed`.
- **Outputs**: `valid`, `reason`, `seed`, `root_room_id`, `start_room_id`, `exit_room_id`, `min_x`, `min_y`, `width`, `height`, `spawn_x`, `spawn_y`, `exit_x`, `exit_y`, `rooms`, `edges`, `platforms`, `doorways`, `tiles`, `char_matrix`, `timings`, `stats`.

---

## 6. Controls

- **`DungeonMode.tscn` (Playable)**: `A`/`D` Move, `Space` Jump, `F` Toggle Full-Dungeon Overview Camera, `G` Generate New Dungeon Floor, `R` Restart Floor (respawns all enemies), `ESC` Return to Main Menu.
- **`DungeonPreview.tscn` (Inspector)**: `G` Regenerate, `F` Refit Whole Dungeon, Mouse Wheel Zoom In/Out.

---

## 7. Verification Commands

```powershell
# Build GDExtension DLL + C++ unit test
cmake --build build --config Release --target AdaptiveProceduralLevelGeneration_gdextension DungeonAbstractionTest

# Run C++ unit test with stage timings
ctest --test-dir build -C Release -R DungeonAbstractionTest -V --output-on-failure

# Run Godot 4.7 headless integration suite (includes DungeonPreview & DungeonMode)
D:\testing\godot\Godot_v4.7.1-stable_win64_console.exe --headless --path "d:\testing\Adaptive Procedural Level Generation\godot_project\adaptiveproceduralplatformer" --script "d:\testing\Adaptive Procedural Level Generation\Tests\validate_godot.gd"
```
