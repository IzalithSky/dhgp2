# Technical slice

## Test scene and movement

Use goose-moves’ `scenes/primitive_test_level.tscn` as the layout for the multiplayer map. Keep useful movement fixtures and add spawn points, a test launch impulse, and room to exercise combat. Use neutral geometry and placeholder actors. For the proposed MIT release, recreate the fixtures and behavioral tests unless compatible reuse rights are established. [goose-moves test scene](https://github.com/IzalithSky/goose-moves/blob/main/scenes/primitive_test_level.tscn) · [Source decisions](source-decisions.md#mit-release-plan)

- Use CPM-style movement throughout the arena, based on goose-moves’ `WARSOW_CLASSIC` profile.
- Use the goose-moves Q3 math, controller behavior, and engine assumptions suites as regression references. Carry forward the relevant CPM cases for features enabled in the test map. [goose-moves test suites](https://github.com/IzalithSky/goose-moves/tree/main/tests)
- Use Half-Life 2's walk value of 150 u/s, grounded crouch value of 190/3 u/s, and sprint value of 320 u/s, at the arena's scale of 0.03 m per game unit. Hold Shift to sprint on the ground. Crouch takes priority. CPM movement carries sprint momentum into jumps. [Valve's movement speed settings](https://github.com/ValveSoftware/source-sdk-2013/blob/master/src/game/server/hl2/hl2_player.cpp#L79) · [Valve's crouch speed scaling](https://github.com/ValveSoftware/source-sdk-2013/blob/master/src/game/shared/gamemovement.cpp#L4082)
- Cap horizontal speed gained from player input at 172.5 u/s (5.175 m/s) with walk input and 368 u/s (11.04 m/s) while sprint is held without crouching. Each limit is 15% above the corresponding base speed. The cap applies during air strafing, landing, and takeoff. Releasing sprint applies the walk cap to manual momentum. Launch pads and steep surfaces can add external momentum, which decays with braking, friction, and collisions. Apply the same cap and impulse order during server simulation and client replay.
- Held crouch lowers the camera and the collision hull while keeping the feet at the same height. Standing requires clearance above the player.
- Holding jump takes off on each landing. Players run along walkable slopes at surface speed and slide down steep faces under gravity. Ground friction uses the Warsow coefficient of 8. Vanilla Quake III uses 6 with a higher minimum control speed.
- The first-person camera bobs with grounded movement, leans slightly during strafes, rises briefly at takeoff, and dips in proportion to landing speed. A confirmed hit briefly tilts the view and flashes red around its edges. These effects are local presentation and preserve firing aim. FOV follows the normal and held zoom settings. [Quake III view effects](https://github.com/id-Software/Quake-III-Arena/blob/dbe4ddb10315479fc00086f08e25d968b4b43c49/code/cgame/cg_view.c#L352)

### Scale comparison

Godot uses one 3D unit per meter. DHGP2 uses 0.03 m per Quake-style unit for its HUD and movement settings. Valve's Source physics uses one inch (0.0254 m) per unit. The Quake III comparison below uses DHGP2's chosen conversion. [Godot scale](https://docs.godotengine.org/en/4.8/tutorials/3d/introduction_to_3d.html) · [Valve physics units](https://github.com/ValveSoftware/source-sdk-2013/blob/master/src/public/vphysics_interface.h#L19)

| Measurement | DHGP2 player and humanoid mobs | Quake III at the arena's scale | Half-Life 2 at the Source scale |
| --- | ---: | ---: | ---: |
| Hull width and depth | 0.70 m | 30 u / 0.90 m | 32 u / 0.81 m |
| Standing hull | 1.70 m | 56 u / 1.68 m | 72 u / 1.83 m |
| Crouched hull | 1.21 m | 40 u / 1.20 m | 36 u / 0.91 m |
| Standing eye above floor | 1.46 m | 50 u / 1.50 m | 64 u / 1.63 m |
| Crouched eye above floor | 1.04 m | 36 u / 1.08 m | 28 u / 0.71 m |

Quake III uses a 320 u/s run speed, equivalent to 9.6 m/s at our scale. Half-Life 2's walk, ordinary movement, and sprint are 150, 190, and 320 Source u/s (3.81, 4.83, and 8.13 m/s). DHGP2 applies the walk and sprint values on its own HUD scale, giving 4.50 and 9.60 m/s. [Quake III hull](https://github.com/id-Software/Quake-III-Arena/blob/master/code/game/bg_pmove.c#L1269) · [Quake III eye and hull offsets](https://github.com/id-Software/Quake-III-Arena/blob/master/code/game/bg_public.h#L49) · [Quake III run speed](https://github.com/id-Software/Quake-III-Arena/blob/master/code/game/g_main.c#L142) · [Valve hull and eye dimensions](https://github.com/ValveSoftware/source-sdk-2013/blob/master/src/game/shared/gamerules.cpp#L42)

The Synty mobs are normalized to a 1.70 m mesh height in their rest pose. The arena floor is 58 × 55 m, with 3 m perimeter walls. Crossing 55 m at steady speed takes about 12 seconds walking and 5.7 seconds sprinting. The prepared revolver is 0.35 m long and the shotgun is 0.68 m long in both views. First-person weapons render over the arena and actors.

## Combat fixtures

- The revolver fires one bullet at 225 m/s. The shotgun fires six pellets at 265 m/s with spread. Each press fires once. Bows launch arrows at 43 m/s, based on a replica longbow measurement. Bullets, pellets, and arrows travel under gravity with approximate quadratic drag and swept collision. The game uses its own values for damage, spread, and drag. [Revolver velocity reference](https://sierrabullets.com/content/load-data/handgun/451/45-colt-%28S.A.A.and-Replicas%29.pdf#page=1) · [Greener's period shotgun measurements](https://www.am-firearms.com/modernshotguns00greeuoft.pdf#page=87) · [Corrected experimental archery data, Table 1](https://doi.org/10.1017/S0003598X00075529)
- Aim through the crosshair and fire from the weapon muzzle below the eye line. The first-person weapon and projectile presentation share that muzzle offset. A close target or cover retracts the start to the grip so a shot can reach the target or hit the intervening cover. Melee uses a short trace. World impacts leave surface-aligned marks for up to 20 seconds.
- All arenas use the same server-controlled melee mob and archer. Test Arena and Alder Landing each spawn one of each. They engage within 17 m and steer directly on these maps. Fort Carmick, Undead Parish, Elven Fortress and the crowd lab provide navigation meshes for routing around obstacles.
- Melee mobs have 100 HP and archers have 50 HP. A revolver bullet or player melee swing deals 50 damage to mobs and 28 to players. An archer takes one bullet or swing and a melee mob takes two. Each shotgun pellet deals 25 damage to mobs and a crossbow hit deals 100. See the [gameplay tuning guide](gameplay-tuning.md) for the damage tables and respawn settings.
- Incoming damage adds to a separate mob stagger meter that drains by one third of maximum health per second, down to zero. At one third of maximum health, the mob stops and loses its current windup for one second. Further hits still deal damage and charge the meter. Death takes priority. Lineage II mobs play the first 0.3 seconds of their death clip for stagger. Other mobs recoil briefly. Both return to idle for the rest of the stagger. Dead Lineage II mobs play their full death clip and the other mobs use ragdolls.
- A player's view drops toward the floor, rolls, and turns toward the killer with the weapon and crosshair hidden. The first-person fall uses Quake III's dead view angles. [Quake III camera code](https://github.com/id-Software/Quake-III-Arena/blob/master/code/cgame/cg_view.c#L327)

The revolver holds six rounds, the shotgun holds eight shells, and the crossbow holds five rounds. Each gun can fire once every 0.75 seconds. Melee recovers in 0.25 seconds on contact or 0.5 seconds on a miss. A successful attack spends one round, including a full shotgun volley. Tap R to reload from compatible rounds in the inventory. Reloading takes 2 seconds for the revolver and 4.5 seconds for the crossbow. Local Half-Life models play their reload sequences. Other models lower until ready. Switching weapons or starting to sprint cancels a reload. Active sprint means grounded sprint movement with directional input. Holding Shift while stationary or crouched allows reloading. Guns lower while sprinting and cannot fire or reload until sprinting ends. Melee can still attack. A reload can load fewer rounds than the weapon holds. Hold R for half a second to return every loaded round to the inventory. The gun retains its load if the inventory cannot fit all of it. Players start each life with full weapons and a small reserve of each ammo type.

A reload tap during shotgun recoil waits for the shot cycle to finish. The shotgun lowers for 0.6 seconds. The first insertion starts 1 second after the reload begins and each shell takes 0.5 seconds to insert. Each completed insertion transfers one shell from the current reserve to the tube. Firing with a shell available interrupts loading and fires once. Switching weapons keeps all completed insertions. A full tube or an exhausted reserve starts an interruptible finishing pump.

Tab opens the 10 × 4 inventory. The crowbar, revolver, shotgun, and crossbow occupy 4 × 1, 3 × 1, 4 × 2, and 4 × 3 cells respectively. Equipped weapons stay in the grid and keep their position when selected by hotkey or double-click. Dropping the held weapon leaves the player unarmed. Right-click drops a weapon or stack. F collects the targeted item within reach. A weapon keeps its load, needs room in the grid, and equips automatically when the player is unarmed. Multiple copies keep separate loads. Ammo boxes stack by type, and rounds that do not fit stay on the ground. Supply sites also have medkits. They stack up to five per cell. Press V to use one when injured and restore up to 25 HP.

The later ammo design tracks each detachable magazine by ID, compatibility type, capacity, and rounds remaining. A partially used magazine retains its rounds when swapped. The [Unity roster](prototype-roster.md) records weapon and enemy archetypes for later work.

## Menus

| Entry | Behavior |
| --- | --- |
| Main menu | Singleplayer, Host, Join, Key Bindings, Settings, and Exit Game |
| Host and Join | Host starts an authoritative session on the selected map. Join connects by address, remembers the last address locally, and loads the server's map. |
| Singleplayer | Choose Test Arena, Fort Carmick, Alder Landing, Undead Parish or Elven Fortress and run the authoritative simulation locally. Singleplayer and Host share the map choice saved across restarts. |
| Game menu | Resume, Key Bindings, Settings, Leave Session, and Exit Game. The menu and its submenus pause Singleplayer. Multiplayer simulation continues. |
| Key Bindings | Save two inputs per action locally. Both slots accept keys, mouse buttons, and mouse scroll. Space and wheel down jump by default. |
| Settings | Save the default and held zoom horizontal FOV and separate jump and landing camera strengths locally. Both strengths default to 40% and can be set to 0% to turn off their effect. Right mouse zooms while held by default. Settings also saves master, effects, and ambience volumes and optional local Half-Life, Dark Souls and Lineage II folders. |
| Escape | Open or close the game menu, back out of a submenu, cancel a connection, or exit from the main menu. |
