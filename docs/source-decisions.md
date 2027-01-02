# Source and licensing decisions

## Technical base

- **Movement** uses goose-moves as the reference for the test map, movement behavior, and regression cases. Its `WARSOW_CLASSIC` profile supplies CPM-style movement via Warsow/qfusion. DHGP2 adds its own cap on speed gained from air strafing and bunnyhopping. [goose-moves](https://github.com/IzalithSky/goose-moves) · [Technical slice](game-design.md#test-scene-and-movement)
- **Netcode** follows ioquake3's Quake III model for sequenced commands, server snapshots, client prediction, and reconciliation. Implement the gameplay layer in Godot with ENet as the transport. [ioquake3](https://github.com/ioquake/ioq3) · [Multiplayer design](multiplayer.md)

## MIT release plan

MIT remains the proposed license for DHGP2's original code. Use the references above to write independent implementations. goose-moves is GPL-3.0-only and the referenced ioquake3 code is GPL-covered. Recreate the needed goose-moves scene fixtures and tests unless MIT-compatible reuse rights are established for the specific files. Include the required Godot and third-party notices in distributed builds. [goose-moves license](https://github.com/IzalithSky/goose-moves#license) · [ioquake3 prediction file license](https://github.com/ioquake/ioq3/blob/main/code/cgame/cg_predict.c) · [Godot license guidance](https://docs.godotengine.org/en/stable/about/complying_with_licenses.html)

## First playable arena

The behavioral reference is goose-moves revision `da0b9efb68cbd0c02f4d59aa8a07b491cc48cd62`. The relevant paths are `scenes/primitive_test_level.tscn`, `docs/q3-movement.md`, `docs/q3-movement-extensions.md`, and the movement math, controller behavior, engine assumptions, uphill jump, and Warsow double-jump tests under `tests/`. The arena geometry, GDScript, and tests are original. Unity remains a roster reference under the revision recorded in [Prototype roster](prototype-roster.md).

The recreated arena has block heights, steps, several ramps, kerbs, a launch lane, and a combat area. The CPM-style motor provides air steering, strafe acceleration, held jumps, and upward carry on ramps. This slice uses dry surfaces and a dedicated impulse pad.

Quake III Arena revision `dbe4ddb10315479fc00086f08e25d968b4b43c49` supplies behavioral references for held zoom, the first-person weapon, and the muzzle. `cg_view.c` and `cg_local.h` describe the 150 ms FOV transition and zoom sensitivity, while `cg_weapons.c` attaches visual effects to the weapon and `g_weapon.c` computes the gameplay origin from the view. DHGP2 uses original Godot code and one shared muzzle offset below the view line. [Quake III Arena source](https://github.com/id-Software/Quake-III-Arena/tree/dbe4ddb10315479fc00086f08e25d968b4b43c49/code)

The same revision provides movement and networking references. Under `code/`, see `game/bg_pmove.c` and `game/bg_slidemove.c` for jumps, slope movement and gravity, `game/g_missile.c` for projectile sweeps, and `server/sv_client.c`, `game/g_active.c` and `cgame/cg_predict.c` for command timing, deduplication and replay. The fixed-tick backlog policy is specific to DHGP2. Git ignores the local `references/` directory. Keep a `.gdignore` file there to exclude reference sources from Godot imports.

The camera motion also uses this revision as a behavioral reference. `code/cgame/cg_view.c` layers speed-based bob, landing compression, and damage kick onto the view. `code/cgame/cg_event.c` selects the kick for each fall severity, and `code/cgame/cg_playerstate.c` derives damage kick from the direction of the hit. DHGP2 uses original camera curves and its own landing and damage measurements. [Quake III Arena source](https://github.com/id-Software/Quake-III-Arena/tree/dbe4ddb10315479fc00086f08e25d968b4b43c49/code/cgame)

## Fort Carmick

The optional arena uses the project's original Fort Carmick geometry from Unity prototype revision `4be4671bf50dcaab77434d8035af12af929d477a`. Blender 5.3 assembled the six ProBuilder OBJ meshes from `Assets/Art/Models/Carmick/` using the placements in `Assets/Prefabs/Level/Fort Carmick.prefab` and `Assets/Prefabs/Level/Location.prefab`. The latter prefab's `Crutches` group contains `Cube0` through `Cube7`. Their dimensions, positions and rotations supply the eight meshes in Blender's **Bridges** collection. The Blender scene includes a recreated ground slab and new materials. [Unity prototype source revision](https://github.com/IzalithSky/mvp_unity_game/tree/4be4671bf50dcaab77434d8035af12af929d477a)

The Godot `SpawnerController` scene uses the sixteen capture positions, three enemy spawn positions and rooftop extraction from `Assets/Scenes/PlayableScenes/Carmick.unity` at the same revision. Its markers preserve the horizontal placements and are aligned to the migrated floor surfaces. The capture, extraction, and wave durations come from the scene and its referenced `Assets/Prefabs/Level/Triggers/` and `Assets/Prefabs/Characters/AI/Spawner.prefab`. The active Godot spawner replenishes four melee and four ranged slots every 60 seconds, using free positions around the west courtyard marker. Multiplayer shares objectives and uses a team wipe for defeat. The standard Carmick scene uses player death for defeat. [Unity Carmick scene](https://github.com/IzalithSky/mvp_unity_game/blob/4be4671bf50dcaab77434d8035af12af929d477a/Assets/Scenes/PlayableScenes/Carmick.unity)

The same Unity revision provided the behavioral reference for Carmick's earlier mob perception and movement in `Assets/Scripts/AI/MobAI.cs`, `Assets/Scripts/AI/PerceptionModule.cs`, and `Assets/Scripts/AI/PathfindingModule.cs`. The current melee and ranged mobs use original GDScript and a navigation mesh baked from the local Godot collision geometry. [Unity AI reference](https://github.com/IzalithSky/mvp_unity_game/tree/4be4671bf50dcaab77434d8035af12af929d477a/Assets/Scripts/AI)

## Local combat art

The optional art uses revolver 01 and shotgun 01 from POLYGON Western (Source), the sword from ANIMATION Sword Combat, the longbow and arrow from ANIMATION Bow Combat, and skeletons 01 and 03 from POLYGON Dungeon Realms (Source v6). The mob clips come from ANIMATION Neutral Locomotion, Sword Combat, and Bow Combat. Preparation assigns local texture atlases and retargets the animation clips. The art retains its Synty licensing. [Synty licensing](https://syntystore.com/pages/licences-overview)

## Local Half-Life weapons

The runtime reader targets the original [Half-Life](https://store.steampowered.com/app/70/HalfLife/) Steam build `15961492`, patch `1.1.2.2`. Valve's proprietary game data remains in the user's installation under its own terms. No game files, converted assets or SDK code are included. The proposed MIT licence applies to the original reader and presentation code. Local installation alone does not establish permission to reuse the assets.

- Under `valve/models/`, the client reads the `v_`, `p_` and `w_` Studio models for `357`, `shotgun`, `crowbar` and `crossbow`, plus `crossbow_bolt.mdl`, `w_357ammobox.mdl`, `w_shotbox.mdl`, `w_crossbow_clip.mdl`, `w_medkit.mdl` and associated `t.mdl` texture files.
- Under `valve/sprites/`, the client reads `640hud1.spr`, `640hud2.spr`, `640hud4.spr`, `640hud5.spr` and `640hud7.spr` for inventory icons, health and ammo counters.
- Under `valve/sound/`, it reads weapon effects from `weapons/` and reads the pickup and heal cues from `items/9mmclip1.wav` and `items/smallmedkit1.wav`. Projectile impacts can use local `bullet_hit1/2.wav`, `ric1–5.wav`, and the corresponding crossbow hits under `weapons/`. Only cue IDs and gameplay state cross the network.
- The [Studio format definitions](https://github.com/ValveSoftware/halflife/blob/master/engine/studio.h) and [weapon capacities](https://github.com/ValveSoftware/halflife/blob/master/dlls/weapons.h) are references for the original GDScript implementation.
- DHGP2 uses timing and capacity values from Valve’s [revolver](https://github.com/ValveSoftware/halflife/blob/master/dlls/python.cpp), [single shotgun shot and shell reload](https://github.com/ValveSoftware/halflife/blob/master/dlls/shotgun.cpp), [crossbow](https://github.com/ValveSoftware/halflife/blob/master/dlls/crossbow.cpp), and [crowbar](https://github.com/ValveSoftware/halflife/blob/master/dlls/crowbar.cpp) as behavioral references.

## Local Undead Parish

The read-only GDScript loader targets the supplied PC Dark Souls Prepare to Die Edition, Steam app `211420`, build `1480646`. FromSoftware and Bandai Namco’s proprietary game data remains under its original terms. The repository contains the original reader, mission layout and Godot adaptations. It includes no game archives, extracted meshes, textures, converted collision, baked navigation data or third-party reader code.

- Under `DATA/`, the reader indexes `dvdbnd0.bhd5` and reads ranges from `dvdbnd0.bdt`. The supported build’s index and selected packed records are checked before interpreting their fixed layouts.
- In `map/m10_01_00_00/`, the [scenery list](../game/maps/parish/scenery.gd) selects static `m…B1A10.flver.dcx` parts with identity placement in `map/MapStudio/m10_01_00_00.msb`. The local renderer uses diffuse textures and lightmaps in `map/m10/m10_0000` through `m10_0003` (`.tpfbhd` and `.tpfbdt`).
- For enemies, the client reads the FLVER meshes and diffuse TPF textures from `chr/c2500.chrbnd.dcx` (bow Hollow), `chr/c2509.chrbnd.dcx` (Hollow body texture), and `chr/c2550.chrbnd.dcx` (Hollow Soldier with a longsword). The original animation reader samples idle, walk, run and attack tracks from the local `chr/c2500.anibnd.dcx` and `chr/c2550.anibnd.dcx`. DHGP2 uses its own movement and ragdoll physics. The spline layout and sample poses were checked against [MVDX2](https://github.com/Meowmaritus/MVDX2/blob/master/MVDX2/Havok/SplineCompressedAnimation.cs) and [HavokLib](https://github.com/PredatorCZ/HavokLib/tree/master/toolset). It checks each packed record against the supported build before decoding. The original GDScript uses the [SoulsFormats FLVER definitions](https://github.com/JKAnderson/SoulsFormats/tree/master/SoulsFormats/Formats/FLVER) as a format reference.
- Both endpoints use `map/m10_01_00_00/h10_01_00_00.hkxbhd` and its `.hkxbdt` companion. The [arena](../game/maps/undead_parish.gd) adds smooth collision over selected steps, closes exits and provides a timber roof stair for the shared movement hull. Navigation is built locally on the authority. Multiplayer transmits DHGP2 state only.

## Local Elven Fortress

The [package list](../game/maps/fortress/packages.gd) pins the supported Lineage II High Five PC files and L2PE 2.3.3 by SHA-256. NCsoft's game data and the external reader remain under their respective terms. No Lineage II files, reader binaries, converted geometry or baked navigation are included.

The original [Java helper](../game/maps/fortress/FortressPackages.java) uses the local L2PE JAR's `acmi.l2.clientmod.io.UnrealPackage` API in read-only mode. It sends selected records to Godot through a pipe. The original [GDScript loader](../game/maps/fortress/geometry.gd) uses UE2 object, BSP, mesh and texture layouts. Format references include `UObj`, `UModel`, `UStaticMesh` and `UTexture` in [l2mapper's L2Lib](https://github.com/justgos/l2mapper/tree/master/src/L2Lib).

Both endpoints read `MAPS/20_20.unr` and `StaticMeshes/Oren_HED_S.usx` for the dungeon interior. The renderer also reads prop packages and textures, adapts the materials and lights for Godot and animates the fire and water. The [mission scene](../game/maps/elven_fortress.tscn) supplies DHGP2 objectives and enemy spawners. Only the authority bakes navigation.

The fortress enemy pools use NPC IDs and regional presence observed in the [L2J Server Datapack](https://bitbucket.org/l2jserver/l2j-server-datapack/) at revision `3ca488dd2bd0bfaca43e378886a3c2e37968153a` (GPL-3.0). The reference files are `src/main/resources/sql/spawnlist.sql` and `src/main/resources/data/stats/npcs/20*.xml`. DHGP2 defines its own spawn positions, wave sizes and combat roles. No Datapack code or spawn table is included.

The optional enemy preparation script uses an external [UE Viewer](https://www.gildor.org/en/projects/umodel) executable (MIT, verified with build 1590) to read the local `LineageMonsters.ukx`, `LineageMonstersTex.utx`, `LineageWeapons.ukx` and `LineageWeaponsTex.utx` packages. The High Five `Npcgrp.dat` and `weapongrp.dat` records identify the meshes and skins. The script transfers the exported ActorX bone tracks into glTF for Godot and keeps locomotion in place. Godot anchors equipment to the original rig and retimes the attack presentation to the server's windup and contact. The Dark Horror uses its base texture in Godot. The executable and generated art remain local.

## Local map art

DHGP2's `visuals` revision `e943ddbbaa840fb53669f1ae78f23a26cf3d994f` supplies the Alder Landing arena under `game/maps/`, the walkthroughs and lighting under `locations/synty_demos/`, and the import tools. The Synty packs and generated scenes stay in the ignored `Assets/Synty/` directory under their original licenses. The README records the required editions, source paths, and installation commands. [DHGP2 visuals revision](https://github.com/IzalithSky/dhgp2/commit/e943ddbbaa840fb53669f1ae78f23a26cf3d994f) · [Synty licensing](https://syntystore.com/pages/licences-overview)

## Arena audio

The bundled sound effects and wind loop are CC0 1.0. The [audio credits](../art/audio/README.md) record their authors, release versions, original paths, and edits for distribution.
