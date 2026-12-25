# Changelog

All notable changes to the Adaptive Procedural Level Generation project will be documented in this file.

## [1.4.0] - 2026-12-25

### New Skeleton/Weapon Roster, Skeleton Mage, Medieval Fantasy GUI & Both-Mode Map Controls
- **Official Skeleton & Weapon Assets (Normal Mode)**: Replaced custom-generated skeletons and the 4-armed concept with user-provided `Skeleton_5/6/7/8-Sheet-BlackOutline.png` (`32×32`) and animated weapons (`Sword`, `Shield`, `Pike`, `LeftDagger`, `Book`, `40×40`).
- **Skeleton AI Rules (`PlatformSkeleton.gd`, `SkeletonMage.gd`)**: `Fighter`, `Guard`, and `Rogue` stay strictly on their assigned platform (never chase, horizontal-only attacks, stomp-kill + bounce). **Only the `SkeletonMage`** actively approaches the player within its `territory_rect` and fires horizontal-only magic bolts.
- **Medieval Fantasy GUI (`UIThemeHelper.gd`)**: Integrated `GUI/Free_Medieval_Fantasy_UI_Pack` styling & icons across Normal Mode HUD, Dungeon Mode HUD, and tactical map overlays.
- **Unified Map Controls (Both Modes)**: Added **Zoom (`-`/`+`, `1.0×–3.0×`), Minimize (`_`/`M`), and Maximize (`[]`/`Tab`)** tactical map overlays to both `HUD.gd` and `DungeonMode.gd`.
- **Biome Cycle Fix (`ArtDirector.gd`)**: Guaranteed `GREEN`, `ICE`, and `LAVA` all appear every 15-level cycle across all performance tiers.
- **Docs & Screenshots**: Updated `README.md`, `docs/ENEMY_ECOSYSTEM_DESIGN.md`, and `WORKFLOW.md` with Mermaid diagrams, performance matrix, charts, and 5 fresh Godot 4.7 screenshots.

## [1.3.0] - 2026-12-22

### C++20 Container Platform Generator (`sami` Port) & Dungeon Mode Pass 4 Integration
- **Reference & Improved C++20 Module (`LevelEngine/ContainerGenerator.h/.cpp`)**: Ported `Imas7264/Pygame-Platformer` (`sami` branch, `project/src/level/container_generator.py`) with two separated APIs: `populateContainerReference()` (faithful Python equivalent with `7×9/6×8/5×7` ellipses) and `populateContainer()` (improved, configurable, physics-verified generator).
- **Godot Physics Verification & Navigation Graph**: Replaced arbitrary ellipses with 60 Hz Godot physics trajectory simulation (`move_speed = 180`, `jump_velocity = -420`, `gravity = 800`, `18×28` solid AABB, max rise `3.45` tiles) and replaced Python `igraph` with a zero-dependency flat `ContainerNavGraph` ($O(1)$ lookup) + BFS connectivity check & repair ledges.
- **Dungeon Mode Pass 4 Integration (`LevelEngine/DungeonAbstraction.cpp`)**: Replaced staggered horizontal ledges with `ContainerGenerator::populateContainer()`, preserving room boundaries, doorway openings (`keepOutRects`), spawn/exit clearance, and `Combat` room minimum platform lengths (`3`). Single-container `Main.tscn` remains untouched.
- **Tests & Documentation**: Added `ContainerGeneratorTest` (CTest #15, 2/2 passed with `DungeonAbstractionTest`), verified Godot 4.7 headless suite (`validate_godot.gd`), captured 4 real Godot 4.7 screenshots, and added `docs/CONTAINER_GENERATOR.md`.

## [1.2.0] - 2026-12-21

### C++20 Dungeon Abstraction (swayam Port), Optimizations & Playable Dungeon Mode
- **Optimized C++20 Engine (`LevelEngine/DungeonAbstraction.h/.cpp`)**: Ported `Imas7264/Pygame-Platformer` (`swayam` branch) with zero external dependencies using flat-vector Bowyer-Watson Delaunay triangulation, Disjoint-Set Kruskal's MST, damped separation, integer-snapped BFS flush wall packing (zero seam gaps), optional cycle/loop edges, walled L-shaped corridor fallback, graph-diameter room roles (`Start`/`Exit`/`Treasure`/`Combat`), staggered climbable interior platforms, and per-stage timing instrumentation (~`0.070 ms` avg across 30 seeds).
- **GDExtension & Option A Playable Integration**: Exposed `EngineBridge::generate_dungeon_layout(params)`, fixed auto-fit overview camera in `DungeonPreview.tscn` (`DungeonGeneratorView.gd`), added playable `DungeonMode.tscn` (`DungeonMode.gd`) with `DUNGEON MODE` button in `MainMenu.gd`, and hid `ParallaxBackground` in overview camera mode.
- **Documentation & Diagrams**: Added `docs/DUNGEON_ABSTRACTION.md` with Mermaid flowchart, sequence diagram, XY performance chart, and captured Godot 4.7 screenshots; updated `WORKFLOW.md` and `README.md`.
- **Verification**: Added `DungeonAbstractionTest` (`1/1` passed, 30/30 valid seeds) and extended `Tests/validate_godot.gd` for `DungeonPreview` and `DungeonMode` (all checks passed).

## [1.1.2] - 2026-12-06

### Full-Size 32×32 World Tileset Integration
- **Full-Height Platform & Wall Tiles**: Replaced half-height `platforms.png` tiles (`32×18`) with full `32×32` seamless 3-slice platform and wall blocks extracted directly from `world_tileset.png` (2× nearest-neighbor) across `GREEN`, `ICE`, and `LAVA` biomes.
- **Fixed ICE Wall Interior Mapping**: Switched `ICE` wall interior tiles from snow-capped `(7,1)` to pure frost slate `(6,1)` and `(8,1)` so snow appears only on exposed top surfaces `(7,0)`.
- **Uniform 32×32 Solid Colliders**: Updated all platform tile collision polygons and `MovingPlatform.gd` colliders to full `32×32` (`(-16,-16)` to `(16,16)`), verified in `Tests/validate_godot.gd`.

## [1.1.1] - 2026-12-06

### Critical Gameplay Bug Fixes
- **Full Solid Platform Collision**: Removed all `one_way` collision flags in `LevelRenderer.gd` (`TileType.PLATFORM = 2` and `14`) and `MovingPlatform.gd` (`one_way_collision = false`), ensuring solid blocking from underside, sides, and top while keeping `32×18` visual-matched collision geometry.
- **Complete Enemy Respawn on Level Restart**: Added `_initial_enemy_specs` snapshotting and `respawn_original_enemies()` in `EntitySpawner.gd`, wired into `LevelController.restart_level()` and `Main._restart_level()`, and removed duplicate `KEY_R` handling in `PlayerRefactored.gd`. Individual life loss (`lives > 0`) preserves defeated enemies, while Game Over / full restart restores 100% of original enemies.
- **Validation**: Extended `Tests/validate_godot.gd` with live physics collision tests (underside, top, side) and 3-life exhaustion -> full enemy respawn verification.

## [1.1.0] - 2026-12-06

### Godot 4.7 AAA Visual, UI, Audio & Gameplay Upgrade
- **Player, Enemy & Camera Scale Alignment**:
  - Rescaled Knight (`1.5×`) with exact `18×28` hitbox and Slime (`1.35×`) with `20×18` hitbox so feet rest flush on `32×32` platforms with zero floating or clipping.
  - Updated `CameraController.gd` to crisp `2.0×` integer pixel-art zoom, velocity look-ahead, configurable sensitivity, and damped screen shake.
- **Themed Tilemaps & 5-Level / Post-50 Biome Progression**:
  - Rebuilt `LevelRenderer.gd` with a unified 2× nearest-neighbor `32×32` atlas (`world_tileset.png` + `platforms.png`) supporting **GREEN**, **ICE**, and **LAVA** biomes, seamless 3-slice one-way platforms, ground/wall variations, and a non-colliding `DecorPropLayer` for environmental props.
  - Added performance-based biome switching every 5 levels cleared (`ArtDirector.configure_for_level`) and mixed-biome combinations (`GREEN + LAVA`, `GREEN + ICE`, `ICE + LAVA`, `GREEN + ICE + LAVA`) after Level 50 completion.
- **Physics & Game Feel**:
  - Improved `PlayerMovement.gd` with acceleration/deceleration curves, variable jump height, accurate foot-tile sampling (`+18px`), level-bound fall death, hazard damage, and knockback.
  - Upgraded `MovingPlatform.gd` to `AnimatableBody2D` (`sync_to_physics = true`) with proper one-way collision.
- **UI/UX, Settings & Audio**:
  - Added `SettingsManager.gd` autoload (`user://settings.json` + `user://progress.json`) and reusable 3-tab `SettingsPanel.gd` (`Audio`, `Graphics`, `Controls` keybind remapping).
  - Upgraded `AudioManager.gd` with dedicated `Master`, `Music`, `SFX`, and `UI` audio buses and overlap throttling.
  - Overhauled `MainMenu.gd`, `GameManager.gd` (responsive centered pause menu + biome-aware level clear banner), and `HUD.gd` (biome indicator, toast notifications, fixed Game Over stats, no stamina/currency clutter).
- **Minimap & Optimization**:
  - Upgraded `Minimap.gd` to bake static terrain into a cached `ImageTexture`, add zoom (`1.0×–2.5×`), toggle (`M`), and expanded tactical map (`Tab`).
  - Replaced 1280×720 per-pixel GDScript sky loops in `BackgroundParallax.gd` and `MainMenu.gd` with cached `320×180` nearest-neighbor pixel-art textures.
- **Documentation & Tests**:
  - Created root `WORKFLOW.md` and added `Tests/validate_godot.gd` headless integration test suite.

## [1.0.0] - 2026-08-18

### Initial Release
- **Core Engine & Architecture**: C++ core procedural generation engine (`Engine/`, `LevelEngine/`, `Generation/`, `Difficulty/`, `Validation/`, `Gameplay/`, `AI/`, `Physics/`, `Rendering/`, `Audio/`, `UI/`, `Utilities/`).
- **Godot 4 Integration**: GDScript bridge, node bindings, and Godot 4 demo project (`godot_project/`).
- **Standalone App**: Win32 / Direct2D standalone visualizer and test suite (`standalone/`).
- **Build Scripts & Configuration**: CMake build configuration (`CMakeLists.txt`), batch build script (`build.bat`), and bash script (`build.sh`).
- **Documentation**: Comprehensive architecture guide, system specifications (`README.md`), and Godot setup documentation (`GODOT_SETUP.md`).
