# Adaptive Procedural Level Generation (APLG) — Project Workflow & Architecture

This document is the authoritative technical reference for the **Adaptive Procedural Level Generation (APLG)** project across both its **C++20 Core Engine / GDExtension** and **Godot 4.7+ 2D Platformer Frontend**.

---

## 1. Overall Game Architecture

APLG uses a **hybrid C++20 + Godot 4 architecture** alongside a standalone Win32/GDI+ executable:

```text
+-------------------------------------------------------------------+
|                     Godot 4.7+ Frontend                           |
|  Scenes/MainMenu.tscn -> Scenes/Main.tscn                         |
|  Scripts/: Main, GameManager, LevelController, LevelRenderer,     |
|            EntitySpawner, PlayerRefactored, Enemy, HUD, Minimap,  |
|            AudioManager, VisualManager, SettingsManager           |
+---------------------------------+---------------------------------+
                                  | GDExtension ClassDB (EngineBridge)
                                  v
+-------------------------------------------------------------------+
|      C++20 Core Engine (AdaptiveProceduralLevelGeneration)        |
|  Engine/        LevelEngine/      Validation/     Difficulty/     |
|  Generation/    AI/               Physics/        Player/         |
|  Gameplay/      Rendering/        Audio/          Utilities/      |
+---------------------------------+---------------------------------+
                                  | Static Link
                                  v
+-------------------------------------------------------------------+
|          Pure Win32 Standalone Target (StandaloneApp.exe)         |
|  standalone/main.cpp, standalone/UIManager.h                      |
+-------------------------------------------------------------------+
```

### Key Integration Boundaries
- **Godot ↔ C++ (`Engine/EngineBridge.h`, `Engine/EngineBridge.cpp`, `Src/GDExtension.cpp`)**:
  - `Src/GDExtension.cpp` exports `aplg_library_init` (referenced by `godot_project/adaptiveproceduralplatformer/aplg.gdextension`) and registers `EngineBridge` at `MODULE_INITIALIZATION_LEVEL_SCENE`.
  - `EngineBridge` inherits `godot::Node` and lives in `Scenes/Main.tscn` (and `Scenes/DungeonPreview.tscn`).
  - GDScript (`Analytics.gd`, `LevelController.gd`, `HUD.gd`, `PerformanceDashboard.gd`, `DungeonGeneratorView.gd`) calls `EngineBridge` methods (`report_performance_metrics`, `report_extended_metrics`, `get_difficulty_level`, `get_skill_score`, `get_performance_dashboard_stats`, `generate_adaptive_level`, `generate_guaranteed_level`, `generate_dungeon_layout`).
  - `EngineBridge` owns `APLG::IEngine`, `APLG::DifficultyManager`, and `APLG::PlayerModel`, and delegates dungeon room generation to `APLG::DungeonAbstraction`.
- **Level Generation in Godot**:
  - `LevelController.gd` generates levels via `PygamePlatformGenerator.generate_level()` (deterministic jump-reachability validated container generator) combined with difficulty/performance data from `EngineBridge` and `GameManager`.

---

## 2. Main Project Directory Structure

```text
Adaptive Procedural Level Generation/
├── AI/                        # PlayerModel, playstyle classifier, behavior analytics
├── Audio/                     # C++ standalone audio abstraction
├── Decoration/                # GameplayDecorator (entities/items on geometry)
├── Difficulty/                # DifficultyManager, SkillScoreCalculator
├── Engine/                    # Engine lifecycle & GDExtension EngineBridge
├── Gameplay/                  # Base entity abstractions
├── Generation/                # 6 procedural generators (CA, Perlin, RandomWalk, etc.)
├── Include/Common.h           # Shared types, TileType/EnemyType/DifficultyLevel enums
├── LevelEngine/               # PlatformerLevelEngine, PygamePlatformGenerator, Pipeline
├── Physics/                   # Continuous AABB collision & AntigravityController
├── Player/                    # Player kinematics & state models
├── Rendering/                 # Standalone Win32 GDI+ renderer
├── Src/                       # GDExtension entry point (GDExtension.cpp)
├── Tests/                     # 13 CTest automated C++ test suites
├── UI/                        # Standalone UI module
├── Utilities/                 # AssetManager, SaveSystem, Json, Csv, Logger
├── Validation/                # LevelValidator, PathFinder, JumpAnalyzer, PlayerCapabilities
├── standalone/                # Win32 standalone application (StandaloneApp.exe)
├── brackeys_platformer_assets/# Original Brackeys sprites, tilesets, sounds, fonts
├── docs/                      # Detailed subsystem & integration documentation
├── saves/                     # Standalone JSON settings/saves
├── godot_project/adaptiveproceduralplatformer/
│   ├── project.godot          # Godot 4.7 configuration (1280x720, canvas_items, nearest filter)
│   ├── aplg.gdextension       # GDExtension library manifest
│   ├── Assets/                # Imported sprites, fonts, sounds, music
│   ├── Scenes/                # MainMenu, Main, Player, HUD, PauseMenu, GameOver, LevelComplete, VisualManager
│   └── Scripts/               # Modular GDScript controllers & component scripts
├── CMakeLists.txt             # CMake build for static lib, GDExtension DLL, tests, StandaloneApp
├── build.bat / build.sh       # Automated build scripts
└── WORKFLOW.md                # This file
```

---

## 3. Scene & Node Organization (Godot)

- **`Scenes/MainMenu.tscn` (`MainMenu.gd`)**: Application entry point (`run/main_scene`). Provides Continue, New Game / Play, **Dungeon Mode** (`Scenes/DungeonMode.tscn`), Difficulty selection, Settings, Controls, Credits, and Exit.
- **`Scenes/Main.tscn` (`Main.gd`)**: Active single-container gameplay scene containing:
  - `EngineBridge` (GDExtension C++ bridge)
  - `TileMapLayer` (level terrain & platform geometry)
  - Dynamically attached children: `BackgroundParallax`, `LevelController` (`LevelRenderer`, `EntitySpawner`), `GameManager`, `Analytics`, `HUD` (`Scenes/HUD.tscn`), `PauseOverlay` / `PauseMenu`, and screen transition `CanvasLayer`.
- **`Scenes/DungeonMode.tscn` (`DungeonMode.gd`)**: Playable multi-room dungeon mode powered by `APLG::DungeonAbstraction` (`EngineBridge.generate_dungeon_layout()`), featuring integer-snapped connected rooms, optional cycle loops, L-shaped corridor fallback, climbable interior platforms, Start/Exit `AncientDoor`, combat room slimes with full respawn on restart, Minimap, and full-dungeon Overview camera (`F`).
- **`Scenes/DungeonPreview.tscn` (`DungeonGeneratorView.gd`)**: Standalone visual inspector for `DungeonAbstraction` layouts with auto-fit camera (`F`), regeneration (`G`), zoom, room-role shading, and MST/shared-edge overlays.
- **`Scenes/Player.tscn` (`PlayerRefactored.gd`)**: Component-based `CharacterBody2D` containing:
  - `Sprite2D` (`knight.png`, 8×8 grid of 32×32 frames, scaled `1.5×` at `position = (0, -3.5)`)
  - `CollisionShape2D` (`18 × 28` px matching sprite bounds)
  - `Camera2D` (`CameraController.gd`, `2.0×` integer zoom, look-ahead, sensitivity & shake)
  - `PlayerMovement`, `PlayerHealth`, `PlayerInteraction` (`Area2D`, `20 × 28` px), `PlayerAnalytics`, `TileService`
- **Autoloads (`project.godot`)**:
  - `AudioManager` (`Scripts/AudioManager.gd`) — dedicated `Master`, `Music`, `SFX`, `UI` audio buses + pooled SFX
  - `SettingsManager` (`Scripts/SettingsManager.gd`) — persists settings to `user://settings.json` and campaign progress to `user://progress.json`
- **UI Overlays**:
  - `Scripts/SettingsPanel.gd` — reusable 3-tab modal (`AUDIO`, `GRAPHICS`, `CONTROLS`) shared by `MainMenu.gd` and `GameManager.gd` pause menu

---

## 4. Coordinate System, World Scale & Camera Workflow

- **Logical Tile Size**: `32 × 32` pixels (`TILE_SIZE = 32` in `LevelController.gd`, `LevelRenderer.gd`, `EntitySpawner.gd`, `TileService.gd`, `PygamePlatformGenerator.gd`).
- **Level Container Grid**: `38 × 21` tiles (`1216 × 672` world pixels), enclosed by solid boundary walls on all 4 sides.
- **Viewport & Pixel-Art Integrity**:
  - Base viewport: `1280 × 720`, stretch mode `canvas_items`, aspect `expand` / `keep`.
  - Default texture filter: `Nearest` (`default_texture_filter = 0`), `snap_2d_transforms_to_pixel = true`, `snap_2d_vertices_to_pixel = true`.
- **Source Sprite Sheet Scales**:
  - `world_tileset.png` (`256 × 256`, 16×16 tiles) is upscaled 2× nearest-neighbor by `LevelRenderer._build_unified_atlas_texture()` into a single full `32 × 32` per-tile atlas covering `GREEN` (`(0,0)` grass top, `(0,1)`/`(1,1)` dirt body), `ICE` (`(7,0)` snow-capped ice top, `(6,1)`/`(8,1)` frost slate body), and `LAVA` (`(4,0)` molten top, `(4,1)`/`(5,1)` volcanic rock body), plus hazards, special tiles, and environmental props.
  - Both platform tiles (`PLATFORM = 2`, `14`) and solid walls/floors (`SOLID = 1`) use full `32 × 32` solid collision polygons (`(-16, -16)` to `(16, 16)`, `one_way = false`) with no half-height tiles or pass-through.
  - `knight.png` is `256 × 256` (8×8 frames of `32 × 32` px; opaque silhouette ~13×19 px) rendered at `1.5×` scale (~20×28.5 px) with an `18 × 28` collision box.
  - `slime_green.png` / `slime_purple.png` are `96 × 72` (4×3 frames of `24 × 24` px) rendered at `1.35×` scale with a `20 × 18` collision box.
- **Camera**: `CameraController.gd` tracks the player at `2.0×` integer zoom with level-bound clamping (`Rect2(0, 0, level_width * 32, level_height * 32)`), velocity look-ahead, configurable sensitivity, and damped screen shake.

---

## 5. Player, Physics & Collision Workflow

- **Movement (`PlayerMovement.gd`)**:
  - Physics constants synchronized with C++ `PlayerCapabilities`: `move_speed = 180.0`, `jump_velocity = -420.0`, `gravity = 800.0`.
  - Features coyote time, jump buffering, variable jump cut, ice low-friction deceleration, bounce pad launch, and fall-out-of-bounds detection based on level bounds.
- **Collision Layers**:
  - Layer 1: World tiles & Player (`collision_layer = 1`, `collision_mask = 1 | 2`).
  - Layer 2: Enemies (`collision_layer = 2`, `collision_mask = 1`).
- **Enemy Combat**:
  - Top contact (`normal.y < -0.5` while descending) triggers `enemy.stomp_kill(player)` with upward bounce.
  - Side/bottom contact deals damage to `PlayerHealth` with invincibility frames and rate-limiting cooldown.
- **Enemy Respawn & Life-Loss Lifecycle (`EntitySpawner.gd`, `LevelController.gd`)**:
  - `EntitySpawner` snapshots `_initial_enemy_specs` (`type`, `pos`, `min_x`, `max_x`, `tile_lookup`) when generating a level.
  - **Individual Death (`lives > 0`)**: `PlayerHealth.take_damage()` decrements lives and respawns the player at spawn; surviving and defeated enemies remain in their current state.
  - **Complete Level Restart (`lives <= 0` Game Over / `R` / Pause Restart)**: `LevelController.restart_level()` calls `EntitySpawner.respawn_original_enemies()`, detaching/freeing any remaining enemies and freshly reinstantiating 100% of the original enemy population with original positions, types, patrol bounds, and initial health/AI state.

---

## 6. Tilemap, Themes & Progression Workflow

- **Level Generation**: `PygamePlatformGenerator.gd` builds a reachable critical path + multi-tier connected branch platforms, coins, hazards (off critical path), and environmental props.
- **Biome Theme Progression**:
  - Themes include **Green (Forest)**, **Ice (Frost)**, and **Lava (Volcanic)**.
  - **Every 5 levels cleared** (levels 1–5, 6–10, ..., 46–50), the biome theme updates based on the player's recent performance metrics (skill score, deaths, clear time, jump accuracy).
  - **After Level 50 completion (Level 51+)**, levels transition to **Mixed Biome Mode**, combining multiple tile themes within the same level (e.g., Green + Lava, Green + Ice, Ice + Lava, or Tri-Biome).

---

## 7. UI, Minimap & Audio Architecture

- **UI**: Cohesive dark-fantasy pixel-art UI using `PixelOperator8` / `PixelOperator8-Bold` and stone-frame textures (`btn_stone_*.png`). Includes Main Menu, HUD (Level, Difficulty, Biome Theme, Objective, Lives, Deaths, Timer, Notifications, Minimap), Pause Menu, Settings Menu, Game Over, and Level Cleared transitions. (No stamina or currency/resource systems.)
- **Minimap (`Minimap.gd`)**: Renders cached static terrain + dynamic player, enemy, hazard, and objective markers + camera viewport box; supports visibility toggle (`M`), zoom (`[`/`]`), and expanded map overlay (`Tab`).
- **Audio (`AudioManager.gd`)**: Uses dedicated Godot audio buses (`Master`, `Music`, `SFX`, `UI`) with pooled `AudioStreamPlayer` SFX channels, pause-aware BGM playback, and persisted volume/mute settings.

---

## 8. Build, Execution & Testing Procedures

### Build C++ GDExtension & Standalone Targets
```cmd
.\build.bat
```
Or via CMake directly:
```cmd
cmake -S . -B build -G "Visual Studio 17 2022" -A x64
cmake --build build --config Release
```
CMake automatically copies `AdaptiveProceduralLevelGeneration_gdextension.dll` into `godot_project/adaptiveproceduralplatformer/`.

### Run Automated C++ Tests (13 Suites)
```cmd
ctest --test-dir build -C Release --output-on-failure
```

### Run & Validate Godot Project
- Launch `godot_project/adaptiveproceduralplatformer/project.godot` in **Godot 4.7+**.
- Automated Godot integration test suite (`Tests/validate_godot.gd`):
```powershell
D:\testing\godot\Godot_v4.7.1-stable_win64_console.exe --headless --path "d:\testing\Adaptive Procedural Level Generation\godot_project\adaptiveproceduralplatformer" --script "d:\testing\Adaptive Procedural Level Generation\Tests\validate_godot.gd"
```
- Headless scene smoke check:
```powershell
D:\testing\godot\Godot_v4.7.1-stable_win64_console.exe --headless --path "d:\testing\Adaptive Procedural Level Generation\godot_project\adaptiveproceduralplatformer" --quit-after 3
```

---

## 9. Development Conventions & Safe Implementation Procedures

1. **Preserve C++/Godot Parity**: Keep `PlayerEnums.gd` synced with `Include/Common.h`, and keep `EngineBridge` thin (business logic in `APLG::`, rendering/input/UI in Godot).
2. **No Per-Frame Allocations / Slow Pixel Loops**: Bake procedural textures and static minimap layers once per level or theme change; avoid large per-pixel GDScript loops on 1280×720 images.
3. **Verify Incrementally**: Run Godot headless scene/script smoke tests and `ctest` after major edits.
4. **No Decorative Controls**: Every UI button, slider, toggle, and keybind must connect directly to live engine state and persist in settings.
