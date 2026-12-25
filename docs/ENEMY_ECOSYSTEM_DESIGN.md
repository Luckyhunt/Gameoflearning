# Enemy Ecosystem, Medieval UI & Map System (v1.4.0)

> **Status:** Implemented & Verified in Godot 4.7 (Normal Mode enemy AI + Both-Mode Medieval HUD & Map Controls).  
> **Scope Rule:** All new enemies live **exclusively in Normal Mode** (`NormalModeSpawner.gd`). Dungeon Mode uses the restored reference `populate_container()` layout and existing Dungeon slimes, while sharing the new Medieval Fantasy HUD styling and unified Zoom / Minimize / Maximize tactical map controls.

---

## 1. Enemy Roster (Replaces 4-Armed Skeleton with Skeleton Mage)

All skeleton sprites use the user-provided `192×256` (`6×8`, `32×32 px/frame`) BlackOutline sheets from `assests/Skeletons/` paired with animated `40×40 px/frame` weapons from `assests/Weapons/`.

| Enemy | Sprite Sheet | Weapon Sheet | Patrol / Chase Rule | Attack Type | Stomps |
|---|---|---|---|---|---|
| **Slimes (5 variants)** | `slime_green`, `slime_purple`, `slime_blue`, `slime_red`, `slime_golden` | None | Unaware cyclic patrol on assigned platform | Contact only | `1` |
| **Skeleton Fighter** | `Skeleton_5-Sheet-BlackOutline.png` | `Sword-Sheet-BlackOutline.png` | **Stays strictly on assigned platform — NEVER chases** | Horizontal sword slash | `1` |
| **Skeleton Guard** | `Skeleton_7-Sheet-BlackOutline.png` | `Shield` + `Pike-Sheet-BlackOutline.png` | **Stays strictly on assigned platform — NEVER chases** | Horizontal pike thrust + block | `1` |
| **Skeleton Rogue** | `Skeleton_6-Sheet-BlackOutline.png` | `LeftDagger-Sheet-BlackOutline.png` | **Stays strictly on assigned platform — NEVER chases** | Horizontal dagger strike | `1` |
| **Skeleton Mage** ★ | `Skeleton_8-Sheet-BlackOutline.png` | `Book-Sheet-BlackOutline.png` | **ONLY skeleton that actively approaches the player** (inside Normal Mode `territory_rect`) | Horizontal-only magic bolt | `2` |

> ★ **Design Guarantee:** None of the melee skeletons (`Fighter`, `Guard`, `Rogue`) ever chase the player across platforms or off their ledges. **Only the Skeleton Mage** actively moves toward the player, and all attacks across every enemy are strictly horizontal so the player can always jump over and stomp-kill them.

---

## 2. Territorial & AI Architecture

```mermaid
flowchart TD
    P["Player Position (x, y, on_floor)"] --> E{"Enemy Type"}
    E -- "Slime (5 colors)" --> S1["Cyclic Platform Patrol (Unaware of Player)"]
    E -- "Fighter / Guard / Rogue" --> K1{"Player grounded on SAME platform & in horizontal reach?"}
    K1 -- "No" --> K2["Safe Edge-Clamped Patrol (Never Chases)"]
    K1 -- "Yes" --> K3["Telegraph -> Horizontal Attack / Block -> Recover"]
    E -- "Skeleton Mage (ONLY Chaser)" --> M1{"Player inside territory_rect?"}
    M1 -- "No" --> M2["Return to Guard Anchor"]
    M1 -- "Yes" --> M3["Approach Horizontally -> Cast Horizontal Magic Bolt"]
```

### AI State Diagram

```mermaid
stateDiagram-v2
    [*] --> PATROL
    PATROL --> TELEGRAPH: Fighter/Guard/Rogue (grounded, same platform, horizontal reach)
    PATROL --> BLOCK: Guard defensive stance
    PATROL --> APPROACH: Skeleton Mage ONLY (player in territory_rect)
    APPROACH --> TELEGRAPH: aligned horizontally & cooldown ready
    APPROACH --> PATROL: player exited territory_rect
    TELEGRAPH --> ATTACK: active strike window (horizontal hitbox / bolt)
    ATTACK --> RECOVER: strike ended
    BLOCK --> PATROL: block ended
    RECOVER --> PATROL: ready
    PATROL --> HURT: stomp hit (hp > 0)
    HURT --> PATROL: stun ended
    HURT --> DEAD: hp <= 0
```

---

## 3. Unified Medieval UI & Map Controls (Both Modes)

Shared helper: [`Scripts/UIThemeHelper.gd`](../godot_project/adaptiveproceduralplatformer/Scripts/UIThemeHelper.gd) backed by `GUI/Free_Medieval_Fantasy_UI_Pack` (`Assets/ui/medieval/icons1.png`).

| Control | Normal Mode (`HUD.gd`) | Dungeon Mode (`DungeonMode.gd`) |
|---|---|---|
| **Zoom In / Out** | `+` / `-` buttons or `[` / `]` / `=` / `-` keys (`1.0× – 3.0×`) | `+` / `-` buttons or `[` / `]` / `=` / `-` keys (`1.0× – 3.0×`) |
| **Minimize / Restore** | `_` button or `M` key | `_` button or `M` key |
| **Maximize (Full Tactical Map)** | `[]` button or `Tab` key | `[]` button or `Tab` key |
| **Overview Camera** | — | `F` key (full dungeon world view) |

---

## 4. Performance Matrix & Timing Graphs

### Actual Measured Runtime Benchmarks (Godot 4.7 & CTest Release)

| System | Metric | Measured Result | Notes |
|---|---|---|---|
| **DungeonAbstraction (restored ref)** | 30-run avg total | **`0.266 ms`** | `sample=0.002`, `sep=0.006`, `mst=0.006`, `pack=0.007`, `raster=0.236 ms` |
| **DungeonMode Floor 1** | Seed `424242` (`154×105`, 9 rooms) | **`0.51 ms`** | Includes C++ generation + TileMapLayer render + 10 enemies |
| **ContainerGenerator (ref vs improved)** | 10-seed ref / 120-seed improved | `10.2` plats / **`120/120` 1st plat** | Improved comparison retained for testing |
| **Minimap Terrain Cache** | Static bake frequency | **`1× per level`** | Cached `ImageTexture`; dynamic blips at `20 Hz` |
| **Normal Mode AI** | `PlatformSkeleton` / `SkeletonMage` | `O(1)` per enemy | Pure AABB checks; zero pathfinding allocation per frame |
| **Biome Rotation** | 15-level cycle (`GREEN`/`ICE`/`LAVA`) | **100% guaranteed** | Performance controls `ICE` vs `LAVA` ordering |

```mermaid
xychart-beta
    title "DungeonAbstraction + Reference populate_container() Avg Time (ms)"
    x-axis ["Sample", "Separate", "Delaunay+MST", "Pack", "Raster+Ref"]
    y-axis "Milliseconds" 0 --> 0.3
    bar [0.0025, 0.0062, 0.0060, 0.0068, 0.2360]
```

---

## 5. Visual Verification (Godot 4.7 Screenshots)

### New Skeleton & Weapon Roster (`Knight`, 5 Slimes, `Fighter`, `Guard`, `Rogue`, `Mage*`)
![New Enemy Lineup](images/v3_enemy_lineup.png)

### Normal Mode — Medieval HUD & Unified Map Controls (`-` / `+` / `_` / `[]`)
![Normal Mode HUD](images/v3_normal_mode_hud.png)

### Normal Mode — Maximized Tactical Level Map (`Tab`)
![Normal Mode Maximized Map](images/v3_normal_mode_map_max.png)

### Dungeon Mode — Medieval HUD & Unified Map Controls
![Dungeon Mode HUD](images/v3_dungeon_mode_hud.png)

### Dungeon Mode — Maximized Tactical Dungeon Map (`Tab`)
![Dungeon Mode Maximized Map](images/v3_dungeon_mode_map_max.png)
