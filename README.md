# Demon Hunter FPS

DHGP2 starts with a Godot 4.8 technical test scene for CPM-style movement, basic combat, and server-authoritative multiplayer. Build networking into the first playable scene.

| Document | What it covers |
| --- | --- |
| [Technical slice](docs/game-design.md) | Test map, movement, combat fixtures, and menus |
| [Gameplay tuning](docs/gameplay-tuning.md) | Where to edit health, damage, speed, respawns, and supplies |
| [Prototype roster](docs/prototype-roster.md) | Unity enemy and weapon archetypes for later development |
| [Multiplayer](docs/multiplayer.md) | Server authority, Quake III–style networking, and verification |
| [Source and licensing decisions](docs/source-decisions.md) | Upstream references, reuse options, and the proposed MIT license |
| [Agent instructions](AGENTS.md) | How to work in this repository with Codex |

## Play

Run these commands from the project root with `GODOT_BIN` set to the Godot 4.8 executable.

```sh
"$GODOT_BIN" --editor --path .
"$GODOT_BIN" --path .
```

The standalone game opens at 1280 × 720 and preserves its 16:9 aspect ratio when resized. For a standalone window when pressing Play in the editor, open the **Game** workspace and set the embedding mode to **Disabled**. [Godot game embedding](https://docs.godotengine.org/en/4.8/tutorials/editor/game_embedding.html)

Choose **Test Arena**, **Fort Carmick**, **Alder Landing**, **Undead Parish**, or **Elven Fortress** in **Singleplayer** or **Host**. **Singleplayer** also offers the **Apocalypse**, **Swamp Marshland**, and **Horror Carnival** walkthroughs. The game remembers your last map choice across restarts. Host defaults to Test Arena when the saved choice is a walkthrough. Singleplayer runs the authoritative arenas locally. Host starts a multiplayer session on the selected arena. **Join** takes a server address and UDP port and loads the server's map. Join remembers the last address locally. The default is UDP 27020. For a dedicated server, run:

```sh
"$GODOT_BIN" --headless --path . -- --server --port 27020
```

In the arena, use WASD and the mouse to move and look. Hold Shift to sprint, Space to keep jumping, and Ctrl to crouch. Scroll down for a single jump. Use 1 for the revolver, 2 for the shotgun, 3 for melee, and 4 for the five-round crossbow. Left click fires or swings. Tap R to reload from inventory and hold R to unload the equipped gun. A successful unload plays the ammo pickup cue. Sprinting lowers the gun, blocks firing, and cancels reloads. Holding Shift while still allows reloading, and melee can swing during a sprint. The HUD shows health, loaded rounds out of total usable ammo, and the crosshair. The shotgun holds eight shells and fires one volley per click. Tap R once to load one shell at a time. Fire during loading to interrupt it if a shell is ready. Switching weapons keeps the shells already loaded. When the tube fills or the reserve runs out, the shotgun finishes with a pump. Hold right mouse to zoom. Settings saves the default and held horizontal FOV locally, with defaults of 90° and 22.5°. The HUD shows horizontal speed in Quake units per second at the bottom center and FPS at the top right. The game menu and inventory show controls, objective summaries, and nearby pickups. Default walking is 150 u/s, crouch-walking is about 63 u/s, and sprinting is 320 u/s. Strafe jumps and bunnyhopping currently cap input-driven speed at 5,000 u/s with either walk or sprint input. The launch pad adds a separate impulse.

Open the inventory with Tab. Every item uses the same grid, and the held weapon has a gold outline. The crowbar uses 4 × 1 cells, the revolver 3 × 1, the shotgun 4 × 2, and the crossbow 4 × 3. Use number keys or double-click a weapon to equip it in place. Click an item and then its destination, or drag it to move it.

Right-click an item to drop it. Dropped items tumble, collide with the map and settle where they land. Aim at a weapon, ammo box, or medkit and press F to pick it up. Guns keep their loaded rounds and equip automatically if your hands are empty. Ammo stacks by type and medkits stack up to five per cell. Press V to spend one medkit and restore up to 25 HP. At full health, V leaves the medkit in your inventory. With Half-Life enabled and installed, a successful heal plays its medkit sound. The Test Arena has supplies ahead of spawn and near the combat lane.

Escape opens or closes the game menu during play and after death, goes back or cancels in submenus, and exits from the main menu. The game menu and its submenus pause Singleplayer. Multiplayer continues while the menus are open. Settings also saves separate jump and landing camera strengths. Set either to 0% to disable its effect. Key Bindings saves two slots per action and accepts mouse buttons and scroll. During binding capture, Escape cancels and Backspace clears the selected slot.

The white pad ahead of spawn launches you down the center lane. The combat area is on the right and the movement fixtures are on the left and across the far side of the arena. The low tunnel marked **Crouch** checks clearance when you stand back up. The placeholder palette uses grey for the level, blue for players, orange and red for enemies, purple for weapons, and lime for projectiles.

The arenas include ambient wind, footsteps, and positional combat audio. Shots and melee leave short-lived marks on world surfaces. Settings saves separate master, effects, and ambience volume percentages. Set a volume to 0% to mute it. See the [audio credits and mix notes](art/audio/README.md) for source licenses and volume tuning.

The crossbow fires one 8 cm grey ball per press. Edit the [crossbow in Blender](art/crossbow/crossbow.blend) and export it to `game/models/crossbow.glb` as glTF Binary with **+Y Up**. Under **Animation**, use **Scene** mode and turn off **Split by Object** so Godot receives the single **Fire** clip.

### Fort Carmick

Fort Carmick is a port of the Unity prototype's fort with grid markings and glass barriers along the map edges. For a dedicated Carmick server, run `"$GODOT_BIN" --headless --path . -- --server --carmick`.

Players start at randomly chosen positions along the four edges of the map.

Three capture points are active at a time. Hold a point for three seconds to capture it. Partial progress stays when you step out. After ten captures, the rooftop extraction opens. Hold extraction for five seconds to win. Enemy reinforcements continue until the mission ends. Dying ends a solo run. In multiplayer, progress is shared and the last player's death ends the mission. Game Over appears after a three-second delay. You can open the game menu during the death view and from Game Over.

Edit [Carmick in Blender](art/carmick/carmick.blend) and export it as glTF Binary to `game/maps/carmick.glb`. Export the whole scene with **+Y Up** and keep the `-col` suffix on solid meshes so Godot creates their static collision during import. The Godot scene supplies lighting, and the arena supplies spawn points. [Godot collision import suffixes](https://docs.godotengine.org/en/4.8/tutorials/assets_pipeline/importing_3d_scenes/node_type_customization.html#create-collisions-col-convcol-colonly-convcolonly)

The opening wave and each 60-second reinforcement wave activate two of the three enemy spawners. The spawner closest to any living player sits out that wave. Each active spawner fills vacant slots for two melee skeletons and one archer. The server routes mobs toward the nearest living player across a baked navmesh at up to 150 u/s.

The crowd director grants one path query per tick. Followers brake to leave a 0.6 m gap in a stopped queue. When two groups approach an empty passage from opposite ends, the closer group enters first. The other group moves aside until the exit clears. If mobs jam, the director gives one mob right of way. A stalled leader gives up its turn.

Melee mobs seek separate attack positions around the player. They wind up for 0.9 seconds when the hitbox gap is at most 1 m and the swing can reach the target. Archers draw for 1.7 seconds within 20 m and release only if the arrow’s path stays clear. They sidestep around other mobs, try to keep 5 m from the target, and move through contested exits before stopping to shoot. Switching targets restarts either attack’s windup.

For debugging, run `DHGP2_DEBUG_MOBS=1 "$GODOT_BIN" --path .` to see translucent mob hitboxes through walls in a debug build. The overlay is local to the game instance.

After changing the collision geometry, open `game/maps/carmick.tscn` in Godot, select the root **Carmick** navigation region, and use **Bake NavigationMesh**. Save the updated `game/maps/carmick_navigation.tres` with the map. The scene holds navigation links across the rooftop bridge and west spawn curb.

### Undead Parish

Choose **Singleplayer → Undead Parish → Start Game** or select **Undead Parish** in **Host**. This arena uses the original PC **Dark Souls Prepare to Die Edition**, Steam build `1480646`. Every player and the dedicated server need a local copy. DHGP2 detects Steam libraries and reads the packed files directly. You can also select the game or its `DATA` directory in **Settings → Dark Souls PTDE folder → Browse** and click **Apply**. With that field blank, `DHGP2_DARK_SOULS` overrides Steam detection.

```sh
DHGP2_DARK_SOULS="/path/to/Dark Souls Prepare to Die Edition" "$GODOT_BIN" --path . -- --parish
"$GODOT_BIN" --headless --path . -- --server --parish --port 27020
```

Approach the church from the boar courtyard through the open gate, follow the covered side passage to the east yard, or climb from André’s workshop and cross the bridge. The church galleries are accessible from inside. The timber switchback in the east yard leads to the rooftop extraction.

The mission follows Fort Carmick’s rules. Three of sixteen named sites are active at a time. Hold each for three seconds, capture ten, then hold the roof for five seconds. Two of the three spawners supply four melee enemies and two archers in the opening wave. Vacant slots at active spawners refill every minute through extraction. Each of the eight player starts has cartridges, shells, crossbow ammunition and a medkit.

The server bakes navigation in memory from the same local collision used for client prediction. It keeps the triangles connected to the church nave by shared edges, so enemies target reachable floors instead of nearby isolated ledges. The bake allows extra clearance around the gatehouse pillar while keeping the narrow workshop stairs open.

The original game’s characters, events and moving machinery are outside this arena. Keep the original files external and use only installations you have permission to use. See [local Parish sources](docs/source-decisions.md#local-undead-parish).

### Elven Fortress

Choose **Singleplayer → Elven Fortress → Start Game** or select **Elven Fortress** in **Host**. Each player and dedicated server needs the supported **Lineage II High Five** PC files, **L2PE 2.3.3** from L2ClientTools and a JDK 17 or newer with `java` on the path. From the project checkout, set the two absolute paths and run the client or dedicated server.

```sh
export DHGP2_LINEAGE2="/path/to/High Five"
export DHGP2_L2PE="/path/to/L2ClientTools/l2tool+pe/L2pe-2.3.3.jar"
"$GODOT_BIN" --path . -- --fortress
"$GODOT_BIN" --headless --path . -- --server --fortress --port 27020
```

**Settings → Lineage II High Five folder → Browse** lets you select the folder containing `MAPS`, `StaticMeshes` and `Textures`. Click **Apply** to override `DHGP2_LINEAGE2`. For a persistent local setup, the Git-ignored file `local_assets/lineage.local` can supply `client` and `reader` under `[lineage]` when the corresponding environment variables are unset.

Godot reads the dungeon into memory when you enter it. The server builds collision and navigation. Each player reads the same collision plus the local scenery, textures and lights. The dungeon uses 0.0325 Godot metres per Unreal unit, using the skeleton props as a reference for the 1.7 metre players and enemies. The surface exit is sealed for play. Use only installations you have permission to use. See [supported files and reader](docs/source-decisions.md#local-elven-fortress).

Each of the eight starts has ammunition and a medkit. The fortress has four regions from west to east: West Towers, Cloister, Vault and Gatehouse. Each region has ten capture sites, with up to three active at a time. Hold each site for three seconds. Ten captures in a region open its extraction. Translucent labels and floor markers show active capture points and open extractions during play. Hold any open extraction for five seconds to win the team's mission.

Each region has three enemy spawners with six melee and three ranged slots apiece. Its opening wave runs when a living player first enters. Reinforcements are due every minute, and a due wave waits for a living player to enter if the region is empty. At wave time, measure each spawner's distance to the nearest living player in that region. The closest spawner sits out and the other two fill vacant slots, for 18 enemies in the opening wave. Enemies pursue players within their home region. Eliminated players stay out until the next mission. A team wipe ends the run.

Fortress waves draw on the original regional population, including Dre Vanul, Sukar Wererats, Horrors, Baraq Orcs and Dungeon Skeletons. They use DHGP2's melee and ranged AI. To see their original models, equipment and idle, movement, attack and death animations, prepare the optional client art once using [UE Viewer](https://www.gildor.org/en/projects/umodel).

```sh
python3 tools/prepare_fortress_mobs.py "$DHGP2_LINEAGE2" --umodel /path/to/umodel
```

On Linux, add `--wine` if using UE Viewer's Windows executable. The command writes the art under the ignored `local_assets/lineage_mobs/` directory. Godot loads it when the fortress mobs appear. Clients without prepared art use the existing enemy models.

### Alder Landing

A late-19th-century swamp settlement with a ferry landing and trading post, a sawmill with an upper platform, and a chapel beside the cemetery. The three reusable building compounds sit directly on the original swamp terrain. Each has a walkable interior. The map clears original scenery and its collision where it intersects a compound footprint.

#### Set up on another machine

1. Check out this revision and install Godot 4.8 and Python 3.9 or later. Use the same game revision and asset packs on every client and dedicated server.
2. Extract the following licensed Synty downloads. Pass the folders listed here to the installers. [Synty licensing](https://syntystore.com/pages/licences-overview)

   | Download | Extracted folder to use |
   | --- | --- |
   | POLYGON Nature Biomes Swamp Marshland, Unreal 5.3 v1.8.3 | Project root containing `Content/Biomes/PNB_Swamp/Maps/Demo.umap` |
   | POLYGON Nature Biomes Swamp Marshland, Source v4 | Root containing `FBX/` and `Textures/` |
   | POLYGON Western, Source | Root containing `FBX/` and `Textures/` |
   | POLYGON Western Frontier, Source | Root containing `FBX/` and `Textures/` |

3. From the DHGP2 repository root, point `GODOT_BIN` to the Godot executable and run both installers. They read the extracted files and use Godot for conversion. Both scripts also accept `--godot` with the executable path. On Windows, set `GODOT_BIN` in your shell and use `py -3` if you use the Python launcher.

   ```sh
   export GODOT_BIN="/path/to/godot"
   python3 tools/install_swamp_marshland.py "/path/to/Swamp Marshland Unreal" "/path/to/Swamp Marshland Source"
   python3 tools/install_alder_landing.py "/path/to/Western Source" "/path/to/Western Frontier Source"
   ```

   Each installer prints an **Installed** message when it finishes. Godot may show FBX warnings while importing the source meshes. The installers create `Assets/Synty/PolygonSwampMarshland/Demo.scn` and `Assets/Synty/PolygonAlderLanding/Compounds.scn` alongside their textures. Keep both generated folders local and Git-ignored. If the scene and textures are already present, skip that installer. To rebuild, move its generated folder out of the checkout and rerun the command.

4. Open the project and press **F5**, or run `"$GODOT_BIN" --path .`. Choose **Singleplayer → Alder Landing → Start Game**, or select **Alder Landing** in **Host**. If the map picker says **assets required**, check that both generated scene files are in this checkout. Test Arena and Fort Carmick can run without these packs.

For a dedicated server, run the following command. In the client, choose **Join** and enter the server address and UDP port. Use `127.0.0.1` for the address when the client and server are on the same machine.

```sh
"$GODOT_BIN" --headless --path . -- --server --alder --port 27020
```

To verify an installation, run `"$GODOT_BIN" --headless --path . --script res://tests/alder_landing.gd`. With both packs installed, the test checks the compound interiors and multiplayer over loopback.

### Local Half-Life weapons

**Settings → Use Half-Life weapons, ammo and HUD when installed** is on by default. Apply changes from the main menu or during play. Use **Settings → Half-Life folder → Browse** to select the game directory or its `valve/` subdirectory, then click **Apply**. Clear the folder field to detect local Steam installs automatically. With the field blank, `DHGP2_HALF_LIFE` can specify an install before launching.

```sh
DHGP2_HALF_LIFE="/path/to/Half-Life" "$GODOT_BIN" --path .
```

The client reads the .357, shotgun, crowbar and crossbow models, animations, sound effects, dropped weapons, ammo boxes, medkit and crossbow bolt into memory. The inventory uses the local weapon selection and ammo pickup sprites when available. The HUD uses the local health cross, digits and ammo icons to display health, loaded rounds and reserves. Missing files fall back to the bundled art or sounds. The setting leaves the server's timing, inventory, projectile types and damage unchanged. The Half-Life crossbow displays a bolt in flight. The bundled crossbow displays a ball. Both use the same collision sweep. Right-click still zooms. The dedicated server needs no Half-Life files.

Use only installations you have permission to use for this purpose. Keep the game data external to the checkout and exports. See [local asset sources](docs/source-decisions.md#local-half-life-weapons).

### Optional Dark Souls enemies

When the game detects a supported Dark Souls Prepare to Die Edition installation, the local Hollow archer and armored Hollow Soldier with a longsword supply the default enemy look. The game plays their original idle, walk, run and attack animations from the local archives. The sword swing and bow release line up with the server’s attack ticks. Hollows become ragdolls on death. Use the same **Dark Souls PTDE folder** setting or `DHGP2_DARK_SOULS` override as for Undead Parish. The game checks the installation when you enter an arena.

Each player sees the art available on their machine. Missing enemy data falls back to the Synty models or the built-in placeholders. A dedicated server only needs Dark Souls files to host Undead Parish.

### Optional Synty combat art

With a licensed copy of the selected asset files in `references/synty-combat/`, run `tools/prepare_synty.sh` using Godot 4.8. You can pass a different source directory as its first argument. The script prepares the Western revolver and shotgun, sword, skeletal enemies and bow projectile under `local_assets/synty/`. See the [asset inputs](tools/prepare_synty.gd) for the expected filenames and folder layout.

The game loads those scenes when present, with local Half-Life weapons and Dark Souls enemies taking priority. Missing scenes use the built-in placeholders. Use `DHGP2_PLACEHOLDERS=1 tests/run.sh launch` to test a checkout without the art. The raw files and prepared scenes are kept outside Git. [Synty licensing](https://syntystore.com/pages/licences-overview)

## Synty Apocalypse walkthrough

### Set up on another machine

1. Check out this branch and install Godot 4.8 and Python 3.
2. Extract a licensed copy of the **POLYGON Apocalypse Godot** pack. Use the extracted project folder that contains `Assets/Synty/PolygonApocalypse/`.
3. From the DHGP2 repository root, run the installer with that folder as its source.

   ```sh
   python3 tools/install_synty_demo.py apocalypse "/path/to/Apocalypse Godot project"
   ```

   On Windows, use `py -3` in place of `python3` if you use the Python launcher. The installer copies the pack into the Git-ignored `Assets/Synty/PolygonApocalypse/` folder.

4. Open this project in Godot and wait for it to import the assets. Choose **Singleplayer → Apocalypse → Start Game**.

The walkthrough loads the original Synty city demo and applies the editable `apocalypse_night.tscn` lighting scene. Use WASD and mouse look, Shift to sprint, Ctrl to crouch, Space to jump, R to reset, and Escape to return to the main menu.

The industrial hall at the start uses Synty's furnished layout from `Demo_Building_Interior_Dressing.tscn`. Find the striped bunker door by the radio tower and quarantine camp. Press **E** when prompted to enter Synty's `Demo_Bunker.tscn`. Return to the landing inside and press **E** to go back to the city door.

## Synty Swamp Marshland walkthrough

Choose **Singleplayer → Swamp Marshland → Start Game**. The nighttime walkthrough starts on the shore near the raised shack. Use WASD and mouse look, Shift to sprint, Ctrl to crouch, Space to jump, R to reset, and Escape to return to the main menu.

To install on another machine, use the licensed **POLYGON Nature Biomes – Swamp Marshland** Unreal 5.3 v1.8.3 and Source v4 packs. Pass the extracted Unreal project root and the source folder containing `FBX/` and `Textures/`. Set `GODOT_BIN` to Godot 4.8 and run:

```sh
python3 tools/install_swamp_marshland.py "/path/to/Swamp Marshland Unreal" "/path/to/Swamp Marshland Source"
```

The importer uses `Content/Biomes/PNB_Swamp/Maps/Demo.umap` for the terrain heights, dominant ground layers, and static mesh placements. It blends the source ground layers through texture masks that span the terrain tiles. Godot supplies the lighting, water shader, and collision for walking. The generated scene and licensed textures stay in the Git-ignored `Assets/Synty/PolygonSwampMarshland/` directory. [Synty licensing](https://syntystore.com/pages/licences-overview)

## Synty Horror Carnival walkthrough

Choose **Singleplayer → Horror Carnival → Start Game**. The walkthrough starts on the road facing the carnival entrance. Use WASD and mouse look, Shift to sprint, Ctrl to crouch, Space to jump, R to reset, and Escape to return to the main menu.

To install on another machine, use the licensed **Horror Carnival** Unreal 5.3 v1.2.0 project, **Horror Carnival** Source v4 pack, and Synty **Generic** source folder. Set `GODOT_BIN` to Godot 4.8 and run:

```sh
python3 tools/install_horror_carnival.py "/path/to/Carnival Unreal" "/path/to/Carnival Source" "/path/to/Generic"
```

The importer reads placements from `Content/PolygonHorrorCarnival/Maps/Demo.umap`. The Godot walkthrough uses static rides, recreated lighting, and walking collision. Ground surfaces use textured dirt and grass, and loose props are fitted to nearby floors or counters. The individual balloon props in the Unreal demo require meshes that are absent from the FBX download. The generated scene and licensed textures stay in the Git-ignored `Assets/Synty/PolygonHorrorCarnival/` directory. [Synty licensing](https://syntystore.com/pages/licences-overview)

## Verify

```sh
"$GODOT_BIN" --version
"$GODOT_BIN" --headless --path . --editor --import
"$GODOT_BIN" --headless --path . --scene res://game/test_map.tscn --quit-after 2
tests/run.sh
```

The runner uses Bash, `timeout`, `rg`, and isolated Godot user data. It runs Godot in debug mode and fails on engine or script diagnostics.

- `tests/run.sh launch` starts the project through its ordinary entry point, then loads the configured main scene, enters Singleplayer, moves, crouches, jumps with the wheel, holds and releases zoom, and checks Escape navigation and exit. With Half-Life installed it checks local weapon animation, shotgun audio and switching back to the default art. With Synty combat art installed it checks weapon selection, skeleton animation and the ranged mob's arrow.
- `tests/run.sh core` checks movement, crouch clearance, combat, menus, and local settings without sockets.
- `tests/run.sh location` checks the Apocalypse interiors and navigation, the Horror Carnival entrance and scenery placements, and the Swamp Marshland walkthrough. It checks the missing-pack messages in an asset-free checkout.
- `tests/run.sh network` starts the dedicated entry point and tests two ENet clients over loopback. The detailed suite instantiates the configured main scene for all three endpoints in isolated worlds in one process, with each endpoint running the actual arena scene. The relay delays one client's datagrams by 3–5 physics ticks in each direction and drops every ninth datagram. The scenarios check prediction, convergence, the launch impulse, combat replication, and session lifecycle. Set `DHGP2_SMOKE_PORT` if UDP port 27936 is in use.
- `tests/run.sh parish` checks the local archive reader, player routes, enemy navigation, supplies, capture, extraction and retry. With no installation it checks the missing-assets message. `tests/run.sh network` also runs two clients on the Parish when installed.
- `tests/run.sh fortress` checks the local High Five reader, connected floors, starts, supplies, waves, capture, extraction, retry and scenery. Without the game or reader it checks the missing-assets message. `tests/run.sh network` includes two fortress clients when installed.
- `tests/run.sh alder` walks through the three Alder Landing compounds and checks a dedicated server with two clients. It checks the installation message when the licensed packs are absent.
- `tests/run.sh render` runs the launch and play checks with rendering under Xvfb. It checks the default window size, rendered menu and arena, and letterboxing after resize. The full suite includes this check when `xvfb-run` and `xauth` are installed. The runner allows Xvfb's specific graphics-driver warning about V-Sync.

## Performance history

### Crowd pathing lab

The synthetic crowd lab sends alternating melee mobs and archers through a single-file passage. The target in each room takes damage and survives at one health. The passage walls hide the targets until mobs near the marked doorways, where an archer can stop to shoot and obstruct the mobs behind it. The lab uses Carmick movement, pathfinding, and combat. Director-off mode bypasses queue spacing and right-of-way decisions and lets mobs request paths independently.

```sh
tests/run.sh crowd
tests/run.sh crowd --one-way
tests/run.sh crowd --mobs 32 --ticks 900 --runs 3
tests/run.sh crowd --render --runs 1
```

The default comparison runs 16 mobs for 720 ticks, three times per mode in alternating order. It reports crossings, target hits by weapon, stalled mob-ticks near the passage, path queries and their cost, arena tick timings, process CPU and heap usage, and frame and viewport timings in rendered runs. CPU and wall time include process startup and shutdown. The render comparison uses a fixed camera on the current display and accepts a renderer override such as `--renderer mobile`. GPU time is reported when the renderer provides it. Run on the desktop for a hardware comparison since Xvfb may use software rendering. The one-way case controls for head-on traffic. Timings are informational.

To watch the same workload and fly around it, launch the scene directly.

```sh
"$GODOT_BIN" --path . --scene res://tests/crowd_lab.tscn
```

Blue and yellow identify the two starting groups. Each group spawns one melee mob (**M**) per archer (**A**). The A turns lime while the archer draws. The top right shows the starting counts for each group. The top left shows **DIRECTOR ON** or **DIRECTOR OFF**.

Use WASD and mouse look to fly, Q/E to descend or climb, and Shift to speed up. T switches the director and resets the mobs from the same positions. F switches between opposing and one-way traffic. R resets the run, Space pauses the mobs, Tab releases or captures the mouse, and Esc exits. Pass `-- --mobs 32` to change the crowd size or `-- --direct` to start with the director off.

### Arena profiles

The full suite records a performance profile after functional checks. Timings have no pass or fail thresholds. A collection problem prints a diagnostic and leaves the full suite's result unchanged. Profiling uses Git and Python 3 with its standard library.

```sh
tests/run.sh perf                    # Collect a profile, including Xvfb when available
tests/run.sh perf --headless         # Collect only simulation and replay measurements
tests/run.sh perf-history            # List runs and their median tick and frame times
tests/run.sh perf-report             # Show the latest run and its automatic baseline
tests/run.sh perf-report HEAD~1 HEAD # Compare two previously measured clean commits
```

Run the suite on each revision you want to compare. Profiles stay in the ignored `.performance/` directory across checkouts. Each timestamped JSON file records the commit, a fingerprint of working files, the test environment, sample counts, minimum, mean, median, p95, p99 and maximum. Uncommitted runs carry a `+dirty` label. Use a UTC run ID from `perf-history` in place of either Git revision to select an exact run. Reports use saved measurements and never change the checkout.

The automatic baseline is the nearest measured clean commit on the first-parent history, including HEAD when profiling local edits. With no such commit, the report uses the previous compatible run. A positive time delta means more time spent. Repeat measurements before attributing a change to code, especially when the report shows the same files.

Each installation gets a random comparison group. A local key in the user's state directory (`XDG_STATE_HOME` when set) stays outside the checkout. Snapshots record an opaque group tag and omit processor and graphics card names, machine identifiers and user names. Keep the key local. On machines with shared user state, set a different `DHGP2_PERF_VARIANT` per machine. A new value also starts a separate baseline after a hardware or power-mode change. The value itself stays out of reports.

Reports compare only matching groups, workloads and Godot builds. Render deltas also require the same rendering method and resolution. The history lists every group, including older runs marked `legacy` that cannot serve as baselines. A revision selects a clean measurement in the target group. Two explicit run IDs let you inspect an archived comparison.

| Metric | Work measured after warm-up |
| --- | --- |
| `cpm_tick_us` | Microseconds per movement tick over repeated 72-tick paths |
| `revolver_fire_us` | Microseconds per trigger press in batches of 32, including sight and barrel queries and projectile creation |
| `arena_tick_us` | Eight scripted players, two active bots, input processing and combat in the real test arena |
| `snapshot_view_us` | Local snapshot assembly and presentation updates, excluding network transport |
| `reconcile_12_us` | Restore a server snapshot, update remote collision bodies and replay 12 commands |
| `frame_ms`, `draw_calls`, `static_mib` | Wall time between rendered frames, draw calls and Godot static memory during scripted Singleplayer under Xvfb |

The render profile advances one 60 Hz simulation step per frame with V-Sync disabled. It measures the Xvfb graphics driver, which may use software rendering. Compare like environments before drawing conclusions about desktop GPU performance.

MIT remains the proposed license for the game's original code. See the [source decisions](docs/source-decisions.md) for references and distribution notices.
