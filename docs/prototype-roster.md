# Unity web prototype roster

This roster is a reference for future gameplay work. It records enemy and weapon behavior from the original Unity prototype's `fps_web_release` branch at revision `3e40e3b6c1422a63c9c0d870b0a2b0af7c4071e5`. The technical slice uses generic attacks and AI. [Original FPS web release branch](https://github.com/IzalithSky/mvp_unity_game/tree/fps_web_release)

## Enemies

| Prototype prefab | Archetype to reproduce |
| --- | --- |
| `rat` | Fast, fragile melee rusher |
| `skeletorg` | Standard melee pursuer |
| `skeletorgRanged` | Ranged skeleton that throws knives |
| `armordude` | Durable ranged enemy with an arrow launcher |
| `bombeater` | Durable close-range attacker. The inspected prefab uses melee and has damage-affinity settings. |
| `gazedude` | Gaze attacker that deals damage after acquiring line of sight |
| `stompdude` | Stomp enemy that creates a damage zone at its position |
| `zonedude` | Ranged zone caster that places a damaging area |

Carmick's standard scene references the melee, ranged, armored, and zone enemies. The Easy and Nightmare scenes also reference the gaze and stomp variants. Scene overrides may affect individual encounters.

## Player equipment

| Prototype prefab | Archetype to reproduce |
| --- | --- |
| `knife` | Close-range melee strike |
| `pistol` | Hitscan sidearm |
| `shotgun` | Spread of short-range hitscan pellets |
| `railgun` | Hitscan beam that can hit multiple targets along its path |
| `arrowgun` | Arrow launcher with damage over time |
| `throwingKnife` | Thrown projectile with a poison effect |
| `bombgun` | Explosive projectile launcher with splash damage |
| `bombgunSmoke` | Smoke projectile utility |
| `slowgun` | Projectile that leaves a slowing area |
| `zonegun` | Projectile that leaves a damaging area |
| `Detector` | Detection utility. Verify player-facing behavior and availability before implementing it. |

The shared player prefab references these tools. Availability, damage and status values, and final names remain open.
