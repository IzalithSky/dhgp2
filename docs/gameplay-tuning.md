# Manually tuning gameplay

Edit the constants in the scripts below, save, and restart the run. Start in **Singleplayer → Test Arena** for combat, pickups, and movement. Use **Fort Carmick** to test reinforcement waves, capture, and extraction. Both maps work with the bundled assets. For multiplayer, restart the dedicated server or Host session and run clients from the same edited revision. The server owns health and applies damage. Clients also use the shared movement constants for prediction.

Gameplay runs at 60 ticks per second. Multiply seconds by 60 for a `*_TICKS` setting. For example, a three-second respawn takes 180 ticks. Distances in gameplay scripts are meters and projectile speeds are meters per second. The HUD converts speed to Quake units with `QUAKE_UNIT = 0.03` meters per unit.

## Health and damage

Edit [game/arena.gd](../game/arena.gd). `MAX_HEALTH` gives players 100 HP at spawn and sets the ceiling for medkit healing. `MOB_HEALTH` sets spawn and respawn HP by actor kind. `Kind.MELEE_AI` is the melee skeleton at 100 HP and `Kind.RANGED_AI` is the archer at 50 HP. `MEDKIT_HEAL` restores up to 25 HP per use.

`DAMAGE` is indexed by `Attack` in the order `NONE`, `REVOLVER`, `SHOTGUN`, `MELEE`, `CROSSBOW`, `BOW`. `MOB_DAMAGE` overrides damage when the target is a mob. The revolver and the player's melee weapon share `REVOLVER_DAMAGE` against players and `REVOLVER_MOB_DAMAGE` against mobs. Skeleton swings use `MOB_MELEE_DAMAGE` against either target.

| Attack | Damage to players | Damage to mobs |
| --- | ---: | ---: |
| Revolver bullet | 28 | 50 |
| Player melee swing | 28 | 50 |
| Shotgun pellet | 6 | 25 |
| Crossbow hit | 32 | 100 |
| Archer arrow | 36 | 36 |
| Skeleton swing | 22 | 22 |

To keep archers at one revolver hit, set `MOB_HEALTH[Kind.RANGED_AI]` at or below `REVOLVER_MOB_DAMAGE`. With the current damage, 75 HP would take two revolver hits, two player melee hits, or three shotgun pellets. Count landed pellets for the shotgun. One trigger press fires `PELLET_COUNT` pellets.

## Weapons and supplies

| Edit | Effect |
| --- | --- |
| `ATTACK_TICKS`, `MELEE_CONTACT_TICKS` in [game/arena.gd](../game/arena.gd) | Delay before the next attack. Guns use 45 ticks (0.75 s). Melee uses 15 ticks on contact and 30 on a miss. |
| `AMMO_CAPACITY`, `RELOAD_TICKS`, `SHOTGUN_RELOAD_TICKS` in [game/arena.gd](../game/arena.gd) | Loaded capacity and reload timing. Revolver, shotgun, and crossbow capacities are 6, 8, and 5. The shotgun has separate start, insertion, and pump stages. |
| `MELEE_TRACE_LENGTH`, `PELLET_COUNT`, `PELLET_ANGLE`, `PROJECTILE_GRAVITY`, `PROJECTILE_DRAG`, and the projectile speed constants in [game/arena.gd](../game/arena.gd) | Melee trace reach (2.05 m from the eye), shotgun pellet count and spread, and projectile trajectory. The revolver, shotgun, crossbow, and bow start at 225, 265, 28, and 43 m/s respectively. Check the archer's aim and clearance when tuning arrow flight. |
| `STARTER_AMMO`, `STACK_LIMIT` in [game/inventory.gd](../game/inventory.gd) | Reserve ammo at spawn and how much ammo or medicine fits in a stack. The arrays are indexed by item type. The reserve starts at 12 cartridges, 6 shells, and 4 crossbow balls. |
| `PICKUP_REACH`, `_place_supplies()` in [game/arena.gd](../game/arena.gd), and `AMMO_SITES` in [game/test_map.gd](../game/test_map.gd) | Pickup reach (3 m), supply quantities, and Test Arena supply positions. Other arenas place supplies near player starts. Each site offers one stack of each ammo type and one medkit, where the ground permits placement. |

## Movement and enemy attacks

| Edit | Effect |
| --- | --- |
| `WALK_SPEED`, `CROUCH_SPEED`, `SPRINT_SPEED` in [game/motor.gd](../game/motor.gd) | Base player speeds of 150, about 63, and 320 u/s. `WALK_CAP` and `SPRINT_CAP` derive from the base speeds at 115%, currently 172.5 and 368 u/s. The launch pad can send players above these input caps. |
| `GROUND_ACCEL`, `GROUND_FRICTION`, `JUMP_SPEED`, `GRAVITY`, `LAUNCH` in [game/motor.gd](../game/motor.gd) | Acceleration, braking, jumping, downward acceleration, and the Test Arena launch impulse. Check ground movement and repeated strafe jumps after changing these. |
| `CHASE_SPEED` in [game/mob.gd](../game/mob.gd) | Mobs chase at 4.5 m/s (150 u/s). Navigation braking and crowd spacing use this speed. Native walk and run clips play at rates based on measured movement. |
| `FIXTURE_AGGRO_RANGE`, `RANGED_ATTACK_RANGE`, `BOW_STANDOFF`, `BOW_WINDUP_TICKS`, `RANGED_COOLDOWN_TICKS` in [game/arena.gd](../game/arena.gd) | Test Arena and Alder Landing aggro (17 m), archer attack range (20 m), preferred spacing (5 m), draw (102 ticks), and recovery after release (58 ticks). |
| `ATTACK_GAP`, `WINDUP_TICKS`, `COOLDOWN_TICKS` in [game/mob.gd](../game/mob.gd) | Skeleton attack gap between hitboxes (1 m), windup (54 ticks), and recovery after a swing (94 ticks). The swing also requires a clear melee trace. |
| `STAGGER_TICKS`, `STAGGER_DECAY_TICKS` in [game/mob.gd](../game/mob.gd) | Stagger lasts 60 ticks. The separate damage meter triggers at one third of maximum health and drains that amount in 60 ticks. Further hits during stagger leave its deadline in place. |

## Respawns and objectives

| Edit | Effect |
| --- | --- |
| `RESPAWN_TICKS` in [game/arena.gd](../game/arena.gd) | Test Arena and Alder Landing players and mobs become eligible to respawn after 120 ticks (2 s). An occupied spawn delays their return. |
| `PLAYER_SPAWNS`, `MELEE_SPAWN`, `RANGED_SPAWN` in [game/test_map.gd](../game/test_map.gd) | Test Arena start and respawn positions. `_spawn_bots()` in `game/arena.gd` supplies separate Alder Landing mob positions. |
| `WAVE_TICKS` in [game/maps/carmick_mission.gd](../game/maps/carmick_mission.gd) | Waves fill vacant slots every 3,600 ticks (60 s) after the opening wave, through extraction. Each wave skips the spawner closest to a living player. Elven Fortress runs this check independently in each occupied region. A player who dies stays eliminated for that mission. |
| `MELEE_PER_SPAWN`, `RANGED_PER_SPAWN` in [game/maps/carmick_mission.gd](../game/maps/carmick_mission.gd) and [game/maps/fortress/population.gd](../game/maps/fortress/population.gd) | Each spawner has two melee and one ranged slot in Fort Carmick and Undead Parish, or six melee and three ranged slots in Elven Fortress. |
| `ACTIVE_POINTS`, `capture_limit`, `CAPTURE_TICKS`, `EXTRACTION_TICKS` in [game/maps/carmick_mission.gd](../game/maps/carmick_mission.gd) | Missions use up to three active points at a time, 3 s per capture and 5 s for extraction. Fort Carmick and Undead Parish require ten captures. Elven Fortress tracks ten captures per region and allows multiple extractions to stay open. |
| `CapturePoints`, `Extraction`, `EnemySpawns` in [Fort Carmick's mission scene](../game/maps/carmick_mission.tscn), [Undead Parish](../game/maps/undead_parish.tscn) and [Elven Fortress](../game/maps/elven_fortress.tscn) | Move the `Marker3D` nodes in Godot to change objective and spawner positions. Keep spawners on reachable floors with room for the enemy hulls. Keep fortress markers within their assigned region using the seams in [game/maps/fortress_mission.gd](../game/maps/fortress_mission.gd). |

## Check a tuning change

Run `"$GODOT_BIN" --path .` from the repository root and start a fresh Test Arena run. Land one revolver shot on a full-health archer and confirm it falls. Check that a full-health melee mob takes two revolver hits or two player melee hits. Watch a fallen mob return and check its hit count again. For wave or objective changes, start Fort Carmick and check a reinforcement cycle and the transition to extraction.

Run `tests/run.sh core` for combat, movement, and respawn coverage. Run `tests/run.sh network` to check the dedicated server and replication to two clients over local UDP. If you intentionally change a default, update any exact hit counts or timing expectations in the relevant tests and docs.
