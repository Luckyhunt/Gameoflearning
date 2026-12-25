# Adaptive Procedural Level Generation Framework for 2D Platform Games

A production-grade, high-performance 2D platformer engine featuring adaptive procedural level generation, reachability validation, real-time difficulty scaling, **themed biome progression (`GREEN` / `ICE` / `LAVA` / `MIXED`)**, a **medieval fantasy GUI** with unified **Zoom / Minimize / Maximize** tactical maps in both modes, and a **Normal Mode Skeleton & Mage enemy roster**. Built with Modern C++20, Win32/GDI+, and Godot 4.7 GDExtension.

---

## Live Gameplay Showcase (Godot 4.7)

| Normal Mode — Medieval HUD & Map Controls | Dungeon Mode — Maximized Tactical Map (`Tab`) |
|---|---|
| ![Normal Mode HUD](docs/images/v3_normal_mode_hud.png) | ![Dungeon Mode Tactical Map](docs/images/v3_dungeon_mode_map_max.png) |

| New Skeleton & Weapon Roster (`*` Only Mage Approaches) | Dungeon Mode — Restored Reference Layout |
|---|---|
| ![Enemy Lineup](docs/images/v3_enemy_lineup.png) | ![Dungeon Mode HUD](docs/images/v3_dungeon_mode_hud.png) |

---

## Architecture & Performance Matrix

```mermaid
flowchart LR
    CPP["C++20 Core Engine (LevelEngine, DungeonAbstraction, ContainerGenerator)"] --> BR["EngineBridge (GDExtension DLL)"]
    BR --> NM["Normal Mode (Main.tscn + NormalModeSpawner + Medieval HUD)"]
    BR --> DM["Dungeon Mode (DungeonMode.tscn + Restored Reference Rooms)"]
    NM --> MAP["Unified Minimap (Zoom +/- | Minimize _ / M | Maximize [] / Tab)"]
    DM --> MAP
```

| System | Status | Measured Performance |
|---|---|---|
| **DungeonAbstraction + Reference `populate_container()`** | Active (Dungeon Mode) | **`0.266 ms`** avg (30 seeds), **`0.51 ms`** Floor 1 (`154×105`, 9 rooms) |
| **ContainerGenerator (Improved Physics Verifier)** | Comparison Suite | **`120/120`** 1st platform reachable, **`116/120`** all targets reachable |
| **Normal Mode Skeletons (`Fighter`/`Guard`/`Rogue`)** | Active (Normal Mode) | Platform-bound patrol, horizontal-only attacks, stomp-kill + bounce |
| **Skeleton Mage (`Skeleton_8` + floating `Book`)** | Active (Normal Mode) | **ONLY skeleton that approaches player** (horizontal bolt, `territory_rect`) |
| **Biome Progression (`ArtDirector.gd`)** | Active | Guaranteed `GREEN`, `ICE`, and `LAVA` every 15 levels; mixed after L50 |
| **Unified Map Controls (`Minimap.gd` + `UIThemeHelper.gd`)** | Both Modes | Cached `ImageTexture` (`1×` bake), `20 Hz` blips, Zoom / Min / Max |

---

## Technical Highlights & Delivery Targets

1. **Pure C++ Standalone Platformer (`StandaloneApp.exe`)**:
   - 100% native C++20 executable using Win32 GDI, GDI+, and WinMM audio.
   - Fully integrated with Brackeys 2D platformer assets (animated sprites, tilemaps, WAV sound effects, MP3 background music).
   - Zero external DLL dependencies for runtime deployment.

2. **Godot 4.7 Engine Integration (`godot_project/`)**:
   - GDExtension shared library (`AdaptiveProceduralLevelGeneration_gdextension.dll`).
   - Clean C++ ↔ Godot communication model (`EngineBridge`).
   - Medieval fantasy UI styling (`GUI/Free_Medieval_Fantasy_UI_Pack` via `UIThemeHelper.gd`).

3. **100% Deterministic & Reachable Level Generation**:
   - 6 procedural generation algorithms + optimized `DungeonAbstraction` (`swayam` port) + `ContainerGenerator` (`sami` port).
   - Guaranteed playability and jump reachability verified via `APLG::Validation::LevelValidator` & CTest.

---

## Documentation

Detailed documentation is available in [`WORKFLOW.md`](./WORKFLOW.md) and the [`docs/`](./docs) directory:

- [**Enemy Ecosystem, Medieval UI & Map System** (`docs/ENEMY_ECOSYSTEM_DESIGN.md`)](./docs/ENEMY_ECOSYSTEM_DESIGN.md): New Skeleton Fighter/Guard/Rogue/Mage roster, AI state & territorial diagrams, performance matrix, charts, and screenshots.
- [**Project Workflow & Architecture** (`WORKFLOW.md`)](./WORKFLOW.md): Authoritative overview of C++/Godot architecture, scale, physics, biome progression, UI/audio systems, and validation commands.
- [**Dungeon Abstraction Guide** (`docs/DUNGEON_ABSTRACTION.md`)](./docs/DUNGEON_ABSTRACTION.md): Optimized C++20 `swayam`-branch dungeon generator, Mermaid pipeline diagrams, stage timing chart, playable Dungeon Mode, and screenshots.
- [**Container Platform Generator Guide** (`docs/CONTAINER_GENERATOR.md`)](./docs/CONTAINER_GENERATOR.md): C++20 `sami`-branch `populate_container()` port (reference + physics-verified improved version), 11-issue fix matrix, navigation graph diagrams, benchmarks, and screenshots.
- [**Build Guide** (`docs/BUILD.md`)](./docs/BUILD.md): Instructions for building C++ targets via CMake, Visual Studio 2022, `build.bat`, and running CTest automated test suites.
- [**Standalone Application** (`docs/STANDALONE.md`)](./docs/STANDALONE.md): C++ standalone controls, Win32 rendering architecture, and real-time dashboard analytics.
- [**Asset Mapping Guide** (`docs/ASSET_MAPPING.md`)](./docs/ASSET_MAPPING.md): Categorization and mapping of all Brackeys platformer assets across Standalone C++ and Godot 4.
- [**Godot Integration** (`docs/GODOT_INTEGRATION.md`)](./docs/GODOT_INTEGRATION.md): Architecture of GDExtension bindings, GDScript layer, and Godot scene structures.

---

## Directory Structure

```
Adaptive Procedural Level Generation/
├── brackeys_platformer_assets/  # Original Brackeys sprites, tiles, audio, fonts
├── docs/                        # Complete project documentation & build guides
│   ├── ASSET_MAPPING.md
│   ├── BUILD.md
│   ├── GODOT_INTEGRATION.md
│   └── STANDALONE.md
├── Engine/                      # Core engine modules and lifecycle
├── LevelEngine/                 # Procedural level generation pipeline
├── Validation/                  # Reachability, jump analysis, and pathfinding
├── Physics/                     # Continuous AABB collision detection
├── Player/                      # Player capabilities & kinematics models
├── Difficulty/                  # Adaptive difficulty manager & skill scoring
├── AI/                          # Player analytics and playstyle classifier
├── Utilities/                   # AssetManager, SaveSystem, Json, Csv, Logger
├── standalone/                  # Standalone C++ application (main.cpp, UIManager.h)
├── Src/                         # Godot GDExtension entry point (GDExtension.cpp)
├── godot_project/               # Godot 4 platformer project (Scenes & GDScript)
├── Tests/                       # 10 CTest automated test suites
├── CMakeLists.txt               # Main CMake build configuration
└── build.bat                    # One-click Windows build script
```

---

## Quick Start

### Building and Running Standalone C++ Game
1. Run the build script:
   ```cmd
   .\build.bat
   ```
2. Launch the standalone application:
   ```cmd
   .\build\Release\StandaloneApp.exe
   ```

### Running CTest Suite (10/10 Tests)
```cmd
cmake --build build --config Release --target RUN_TESTS
```

### Godot 4 Integration
Open `godot_project/adaptiveproceduralplatformer/project.godot` in **Godot 4.4+** and press **F5**.

---

## License & Attribution

- **Engine Core & Source Code**: Distributed under MIT License.
- **Assets**: Brackeys Platformer Assets (`brackeys_platformer_assets/LICENSE & CREDITS.txt`), created by Brackeys (https://brackeys.com).
