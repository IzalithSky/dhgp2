# Arena audio sources and mix

The arena sounds are distributed under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). This permits editing, public redistribution, and use in a commercial build. Attribution is optional under CC0. The table records the provenance for the project and release credits.

| In-game files | Original | Author and release |
| --- | --- | --- |
| `arena_wind.ogg` | WIND_loop, sound 841982, high-quality preview | kevinklang, 2026-01-14. [Freesound](https://freesound.org/people/kevinklang/sounds/841982/) |
| `step_1.ogg` through `step_4.ogg` | `footstep_concrete_000.ogg` through `footstep_concrete_003.ogg` | Kenney, Impact Sounds 1.0, 2019. [Pack](https://kenney.nl/assets/impact-sounds) |
| `body_hit_1.ogg`, `body_hit_2.ogg` | `impactPunch_medium_000.ogg`, `impactPunch_medium_001.ogg` | Kenney, Impact Sounds 1.0, 2019. [Pack](https://kenney.nl/assets/impact-sounds) |
| `world_hit_1.ogg`, `world_hit_2.ogg` | `impactGeneric_light_000.ogg`, `impactGeneric_light_002.ogg` | Kenney, Impact Sounds 1.0, 2019. [Pack](https://kenney.nl/assets/impact-sounds) |
| `swing_1.ogg`, `swing_2.ogg`, `bow.ogg` | `swish_2.wav`, `swish_4.wav`, `Bow.wav` from `battle_sound_effects_0.zip` | artisticdude, submitted by Ogrebane, 2010-05-20. [OpenGameArt](https://opengameart.org/content/battle-sound-effects) |
| `revolver.ogg` | Weapons_Handun_Shot, sound 565130, high-quality preview | unfa, 2021-03-29. The source page lists the five CC0 recordings used to create it. [Freesound](https://freesound.org/people/unfa/sounds/565130/) |
| `shotgun.ogg` | Shotgun Shots.flac, sound 184418, first shot from the high-quality preview | qubodup, 2013-04-10. The source page identifies the U.S. government recording. [Freesound](https://freesound.org/people/qubodup/sounds/184418/) |

The Kenney files were retrieved from `audio/impact-sounds/`, and the OpenGameArt files from `audio/oga-battle/battle_sound_effects/`, at [open-game-sfx-index revision 34bbe8b525b5ceff3804915ea745532af11f6055](https://github.com/Mcamento8/open-game-sfx-index/tree/34bbe8b525b5ceff3804915ea745532af11f6055/audio).

## How the mix was set up

1. Prepare the source clips. Trim gunshots to one shot, taper the ends, crossfade the last and first half-second of the stereo wind loop, and use mono for positional effects. High-pass at 55–120 Hz depending on the sound to clear low rumble while keeping the shots' weight. All assets are 48 kHz Vorbis.
2. Match variants within a cue family. Set gain using the loudest 80 ms RMS window for short sounds and the whole-loop RMS for ambience, subject to a peak ceiling. The effects' pre-encode peak ceilings range from −4 to −12 dBFS. Measure RMS alongside peaks because short transients can share a peak while sounding quite different in level.
3. Set relative levels in [arena_audio.gd](../../game/arena_audio.gd). Guns lead, hits and swings sit below them, and footsteps are quieter still. Crouch steps are 9 dB below normal steps. Enemy steps use the same hard-surface Foley at a lower pitch, with a 6 dB gain increase and a 26 m positional range. The wind bed sits on its own bus at −13 dB.
4. Check the sounds together at the listener. Use quiet movement and close combat, then overlap bursts and listen for masking. Check enemy steps and attacks at a few distances and from both sides. Keep gains low enough for normal overlaps to pass freely. The Godot [bus layout](../../default_bus_layout.tres) sets a −1 dBFS master limiter ceiling for exceptional overlaps.

Both arenas share the wind loop and hard-surface footsteps. Footstep cadence follows grounded travel. Combat audio follows authoritative events with local weapon and damage cues centered and other combat cues placed in the world. One shotgun volley plays one discharge, at most one hard-surface impact, and one body impact per target. Hits from bullets, bolts, arrows, and enemy melee reuse the bundled impact Foley when the corresponding local Half-Life sound is unavailable. Picking up an item or unloading a loaded weapon plays Half-Life's pickup cue when available and a pitched version of the bundled light impact otherwise.

A Godot mixer capture measured the wind at −42 dBFS RMS and an enemy footstep at 10 m at about −52 dBFS RMS over its loudest 80 ms. An earlier Test Arena capture measured a revolver hit at −9.2 dBFS peak. An intentionally overlapped burst of shotgun, melee, and bow sounds reached the −1 dBFS limiter ceiling. A spatial impact placed three meters to either side favored the corresponding stereo channel by about 5.6 dB.
