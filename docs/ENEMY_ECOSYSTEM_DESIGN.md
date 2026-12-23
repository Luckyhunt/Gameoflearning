# Enemy Ecosystem & Adaptive Intelligence Design

> **Status:** DESIGN & PLANNING ONLY — **No new enemy, combat, AI, animation, or adaptive difficulty code has been implemented yet.**  
> **Foundation:** Builds directly on the existing Godot/C++ codebase (`Enemy.gd`, `EntitySpawner.gd`, `PlayerAnalytics.gd`, `PlayerModel`, and `DifficultyManager`) and the restored reference `populate_container()` dungeon pipeline (`DungeonAbstraction.cpp` Pass 4).

---

## 1. Existing Baseline Found in the Project

| Existing System | File | Current Capability |
|---|---|---|
| Slime enemy | `Scripts/Enemy.gd` | `CharacterBody2D` (`collision_layer = 2`, `collision_mask = 1`), `20×18` body collider, `SideDamageArea` (`22×12`), stomp-kill from player slide collisions, `GREEN_SLIME` (`36 px/s`) & `PURPLE_SLIME` (`50 px/s`), `4×3` sprite sheet (`slime_green.png` / `slime_purple.png`), platform-bounded patrol (`platform_min_x..platform_max_x`) + `_can_move_ahead()`. |
| Enemy spawning | `Scripts/EntitySpawner.gd` | Snapshots `_initial_enemy_specs` for 100% respawn on restart/Game Over; quotas (`BEGINNER=2`, `MODERATE=3`, `ADVANCED=4`, `EXPERT=5`). |
| Dungeon Mode | `Scripts/DungeonMode.gd` | Spawns up to 10 slimes across generated dungeon platforms (`length >= 4`) with full restart respawn. |
| Player metrics | `Scripts/PlayerAnalytics.gd` | Tracks `timer`, `coins`, `deaths` (fall/hazard/enemy), `jump_attempts`, `jump_landed`, `used_checkpoint`. **Not yet tracked:** damage taken/dealt, kill times, attack frequency, hit accuracy, dodge rate, per-archetype stats. |
| C++ Player Model | `AI/IPlayerModel.h` | `PlayerAction`, `BehaviorStats`, `IPlayerModel` / `PlayerModel`, `SessionAnalytics`, `AdaptiveGenerator`. |

---

## 2. Enemy Categories & Variants

### 2.1 Category A — Slimes (Territorial Platform Roamers)
Uses existing `Enemy.gd` physics, `20×18` collider, and stomp/side-damage foundation.

| Variant | Identity | Behavior | Territory | Suggested Speed / HP |
|---|---|---|---|---|
| **Green Slime** *(existing)* | Baseline | Steady patrol, brief idle squash, simple bump contact | Assigned platform | `36 px/s` / `1 HP` (stompable) |
| **Blue Slime** | Skirmisher | Faster patrol + short rhythmic hop bursts | Assigned platform | `58 px/s` / `1 HP` |
| **Red Slime** | Aggressive | Short detection range, telegraph compression → lunge toward player on same platform | Assigned platform | `46 px/s` / `2 HP` |
| **Purple Slime** *(existing, upgraded)* | Trickster | Erratic bounce cadence or short-hop dash along ledge | Assigned platform | `50 px/s` / `2 HP` |
| **Golden Slime** | Rare / Elite | High mobility, reactive hop dodge, rare spawn roll | Assigned platform | `68 px/s` / `3 HP` |

### 2.2 Category B — Standard Skeleton (Humanoid Medieval Undead)
Modular weapon/equipment configuration driven by data (`EnemyArchetypeData`).

| Loadout | Combat Identity | Range & Spacing | Special Mechanic |
|---|---|---|---|
| **Sword Skeleton** | Short-range melee | Close (`28–42 px`) | Forward slash, 2-hit combo at high aggression, clear recovery pause |
| **Shield Skeleton** | Defensive tank | Close (`24–38 px`) | Raises shield to block frontal hits; short-range shield bash; punishable recovery |
| **Spear Skeleton** | Mid-range poker | Mid (`48–72 px`) | Maintains spacing, telegraphed forward thrust, retreats slightly after whiff |

**Territory Rule:** Detects player inside its local detection box; pursues **only within its assigned platform/container bounds**. Stops at ledge edges or container doorway boundaries and returns to patrol when the player leaves.

### 2.3 Category C — Four-Armed Skeleton Warrior (Container-Wide Elite)
Distinct elite archetype with **4 independent weapon/utility arm sockets** (configurable loadouts: Dual Swords, Sword + Shield, Sword + Spear, or Dual Weapons + 2 Auxiliary/Block Arms).

- **Territory Rule:** Full **container-wide awareness** (uses the owning `room_id` / `Container` bounds and `ContainerNavGraph` edges from `populateContainerReference()`). Can jump/drop across platforms *inside its own container*, **never crosses doorways into unrelated containers**.
- **Combat Identity:** Distance-aware attack selection:
  - *Dual Sword Combo*: alternating left/right swings
  - *Cross Slash*: simultaneous diagonal X-slash
  - *Spear Thrust*: extended-range forward lunge
  - *Defensive Block*: raises shield/auxiliary arms on incoming frontal attacks
  - *Chain Combo & Recovery Window*: chains 2–3 attacks at high player performance, followed by a guaranteed punishable recovery window.

### Comparison Table

| Attribute | Slimes (A) | Standard Skeleton (B) | Four-Armed Skeleton (C) |
|---|---|---|---|
| Role | Basic territorial | Tactical melee/guard | Elite mini-boss |
| Awareness Scope | Platform only | Platform / nearby ledge | **Entire container (`room_id`)** |
| Crosses Platforms? | No | No | Yes (same container only) |
| Crosses Containers? | **Never** | **Never** | **Never** |
| Equipment | None (color variant) | Sword / Shield / Spear | 4-arm modular combo |
| Telegraph Window | 0.25–0.40 s | 0.35–0.55 s | 0.30–0.65 s |
| Recovery Window | 0.45–0.75 s | 0.55–0.90 s | 0.65–1.10 s |

---

## 3. Territorial & Container-Awareness Diagram

```mermaid
flowchart TD
    P["Player Position (container_id, platform_id)"] --> C{"Same container_id as Enemy?"}
    C -- "No (Different Container / Doorway Crossed)" --> R["De-aggro -> Return to Patrol / Guard"]
    C -- "Yes" --> T{"Enemy Category"}
    T -- "Slime (A)" --> S1{"Same platform_id & within agro dist?"}
    S1 -- "Yes" --> S2["Territorial Lunge / Hop on Platform"]
    S1 -- "No" --> R
    T -- "Standard Skeleton (B)" --> K1{"Same platform_id & LOS clear?"}
    K1 -- "Yes" --> K2["Chase / Block / Weapon Attack on Platform"]
    K1 -- "No" --> R
    T -- "Four-Armed Elite (C)" --> E1["Follow ContainerNavGraph within SAME container_id"]
    E1 --> E2["Distance-Weighted Combo / Block / Thrust"]
```

---

## 4. Enemy AI Architecture (Hybrid FSM + Utility Scoring)

**Evaluation:**
- *Pure FSM*: Great for Slimes and clear animations; gets rigid when choosing among 5+ attacks on the Four-Armed Skeleton.
- *Behavior Tree*: Over-engineered for a 2D platformer with 3 core archetypes; adds debugging overhead.
- *Utility AI alone*: Weak at strict attack telegraph → active → recovery timing.
- **Recommended: Hybrid Data-Driven FSM + Utility Attack Selector**
  - Outer **FSM** handles clean lifecycle & animation states (`IDLE`, `PATROL`, `DETECT`, `CHASE`, `TELEGRAPH`, `ATTACK`, `BLOCK`, `RECOVER`, `HURT`, `DEAD`).
  - Inner **Utility Selector** (used only by Skeletons & Four-Armed Elite) picks the next attack based on distance, player state, cooldowns, and the active `EnemyDifficultyProfile`.
  - Pure data `EnemyConfig` resource (Godot `Resource` or C++ struct) controls: `max_health`, `move_speed`, `detection_range`, `attack_range`, `attack_cooldown`, `aggression`, `patrol_bounds`, `container_id`, `attack_set`, and `adaptation_weights`.

### Mermaid Class Diagram

```mermaid
classDiagram
    class EnemyConfig {
        +int maxHealth
        +float moveSpeed
        +float detectionRange
        +float attackRange
        +float attackCooldown
        +float aggression
        +int containerId
        +string loadout
    }
    class EnemyDifficultyProfile {
        +float reactionDelayScale
        +float telegraphScale
        +float recoveryScale
        +float aggressionBias
        +int maxComboLength
    }
    class EnemyBase {
        #EnemyConfig config
        #EnemyState state
        #EnemyDifficultyProfile profile
        +applyDifficultyProfile(profile)
        +isPlayerInTerritory()
    }
    class SlimeEnemy {
        +SlimeVariant variant
        +hopLunge()
    }
    class SkeletonEnemy {
        +WeaponType weapon
        +selectWeaponAttack()
        +tryBlock()
    }
    class FourArmedSkeletonEnemy {
        +ArmLoadout arms[4]
        +navGraphPathfind()
        +executeCombo()
    }
    EnemyBase --> EnemyConfig
    EnemyBase --> EnemyDifficultyProfile
    EnemyBase <|-- SlimeEnemy
    EnemyBase <|-- SkeletonEnemy
    SkeletonEnemy <|-- FourArmedSkeletonEnemy
```

### Mermaid Enemy AI State Diagram

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> PATROL: idle_timer expired
    PATROL --> IDLE: pause point
    IDLE --> DETECT: player in territory & range
    PATROL --> DETECT: player in territory & range
    DETECT --> CHASE: reaction_delay elapsed
    CHASE --> TELEGRAPH: in attack_range & cooldown ready
    CHASE --> BLOCK: incoming attack (Shield/Aux)
    BLOCK --> RECOVER: block ended / stagger
    TELEGRAPH --> ATTACK: telegraph timer elapsed
    ATTACK --> RECOVER: active frames ended
    RECOVER --> CHASE: player still in territory
    CHASE --> PATROL: player left territory/container
    IDLE --> HURT: took damage
    PATROL --> HURT: took damage
    CHASE --> HURT: took damage
    RECOVER --> HURT: took damage
    HURT --> CHASE: stun ended (alive)
    HURT --> DEAD: hp <= 0
    DEAD --> [*]
```

---

## 5. Performance-Adaptive Enemy Intelligence

### Proposed Metrics (Extending `PlayerAnalytics.gd` & `AI/PlayerModel`)
- *Already tracked:* deaths (fall/hazard/enemy), timer, coins, jump accuracy, checkpoint usage.
- *To add (future Phase 6):* damage taken, damage dealt, kill time per enemy, attack frequency, hit accuracy, dodge rate, survival time, per-archetype win/loss ratio.

### Adaptive Pipeline Flowchart

```mermaid
flowchart LR
    A["Player Combat & Movement Events"] --> B["PlayerPerformanceTracker"]
    B --> C["PerformanceEvaluator (Sliding Window + Cooldown)"]
    C --> D["DifficultyProfile (Fair Bounds Clamped)"]
    D --> E["EnemyBehaviorController"]
    E --> F["Enemy AI (FSM + Utility Selector)"]
    F -- "Fairness Rules: Keep Telegraphs, No Omniscience, No HP/DMG Spikes" --> A
```

### Fair Adjustment Rules
- **High player skill:** shorter reaction delays, tighter aggression bias, longer combo chains (still telegraphed).
- **Struggling player:** longer recovery windows, longer telegraphs, slightly reduced aggression, lower combo length.
- **Balanced:** baseline defaults.
- **Hard guardrails:** no sudden mid-fight flips (apply on container entry or cooldown interval >= `15–30 s`), no arbitrary HP/damage inflation, never remove attack telegraphs.

---

## 6. Animation System Design

Reuse Godot's `Sprite2D` + `AnimationPlayer` (or `AnimationTree` for 4-arm layering) with explicit hitbox activation tracks synced to FSM states:

| Archetype | Required Animations | Telegraph → Active → Recovery Timing | Special Notes |
|---|---|---|---|
| **Slimes** | `idle`, `hop_move`, `land_squash`, `lunge_attack`, `hurt`, `death` | `0.30s` squash → `0.15s` lunge → `0.55s` settle | Reuse `4×3` sheets + color tint/variants |
| **Standard Skeleton** | `idle`, `walk`, `detect`, `chase`, `slash` / `shield_block` / `shield_bash` / `spear_thrust`, `hurt`, `death` | `0.40s` windup → `0.14s` hitbox → `0.65s` recovery | Equipment layer swapped per loadout |
| **Four-Armed Skeleton** | `idle_4arm`, `run_4arm`, `stance_alert`, `dual_combo`, `cross_slash`, `spear_thrust`, `block`, `hurt`, `death` | `0.35–0.55s` windup → `0.12–0.18s` per hit → `0.75–1.0s` recovery | Layered torso/arm tracks (`AnimationTree` Blend2/Add2) with shared phase offsets to prevent arm clipping |

---

## 7. Dependencies, Risks, Performance & Testing

- **Dependencies:** Pure C++20 data structs + existing Godot 4.7 nodes (`CharacterBody2D`, `Area2D`, `AnimationPlayer`/`AnimationTree`). Zero third-party libraries.
- **Key Risks:** Container-wide nav staleness if runtime platforms move; 4-arm sprite sheet complexity (mitigate with modular bone/limb layering or separate arm sub-nodes).
- **Performance:** Only tick full Utility/Nav queries for enemies in the **active container**; sleep distant container AI outside active range.
- **Testing Strategy:** Unit test `EnemyDifficultyProfile` clamping and container-boundary enforcement; headless Godot test verifying enemies never chase across `room_id`; visual animation timing review for telegraph/hitbox/recovery windows.

---

## 8. 8-Phase Future Implementation Roadmap

1. **Phase 1:** Stabilize & validate restored reference `populate_container()` across all dungeon containers *(completed in this task)*.
2. **Phase 2:** Refactor existing `Enemy.gd` into `EnemyBase` + slime variants (Green, Blue, Red, Purple, Golden).
3. **Phase 3:** Implement Standard Skeleton (Sword, Shield, Spear) with platform-bounded FSM + Utility selector.
4. **Phase 4:** Implement Four-Armed Skeleton Warrior with container-wide `ContainerNavGraph` awareness.
5. **Phase 5:** Author enemy animation sheets, `AnimationPlayer`/`AnimationTree` controllers, and synced hitboxes.
6. **Phase 6:** Extend `PlayerAnalytics.gd` / `AI/PlayerModel` with combat performance tracking.
7. **Phase 7:** Implement `PerformanceEvaluator`, `DifficultyProfile`, and `EnemyBehaviorController` with fairness guardrails.
8. **Phase 8:** Full Dungeon Mode integration, balancing, performance profiling, and regression/UAT validation.
