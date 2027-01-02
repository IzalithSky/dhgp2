# Server-authoritative multiplayer

Build the test scene on the server and client paths from the first playable increment. Support a headless dedicated server. The server owns movement results, AI, projectiles, health, and damage. Clients send input and attack requests.

Use Godot's `MultiplayerAPI` and `ENetMultiplayerPeer`, with ioquake3 as the architectural reference for commands, snapshots, and prediction. [Godot high-level multiplayer](https://docs.godotengine.org/en/stable/tutorials/networking/high_level_multiplayer.html) · [Dedicated server exports](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_dedicated_servers.html)

| Area | Initial behavior |
| --- | --- |
| Commands | Validate and process sequenced input on a fixed server tick. Bind it to the sender's player. Deduplicate attack presses and handle missing input. |
| Snapshots | Send server tick, last processed input sequence, and authoritative actor state. Use stable entity IDs and interpolate remote actors. |
| Prediction | Use the same motor, tick input and tuning on both ends. Restore authoritative motor state and replay pending input on correction. Apply each external impulse once. Keep presentation outside simulation. |
| Combat | Simulate firearm and bow projectiles and resolve melee on the server. Replicate projectiles, their impacts, and a bounded set of short-lived world hitmarks. Include a short history of uniquely numbered combat sound events in snapshots so clients can play each cue once across packet loss. Apply each hit's configured damage across player and AI actors. |

Use separate traffic channels for input, snapshots, and reliable session or entity lifecycle messages. Start with compact full snapshots.

## Acceptance checks

- Run one headless server and two clients in the same test scene. Verify joining, leaving, and rejoining. Exercise Host, Join, Singleplayer, and persisted key bindings from the menus.
- Exercise Q3 and CPM movement, collisions, landing, and repeated hops. Verify the speed cap and launch pad impulse under delay and packet loss. Both clients converge on server state.
- Exercise both semi-auto attacks, melee, and both AI behaviors. Verify press-only firing, consistent health and projectile outcomes on both clients, and full configured damage for player-to-player, player-to-AI, AI-to-player, and valid AI-to-AI hits. Repeated input must produce each attack at most once.

## First implementation

The server simulates at 60 Hz and publishes full snapshots at 20 Hz. Each snapshot includes the recipient's acknowledged input sequence. The server sends membership changes reliably to connected players. Clients communicate only with the server, with Godot's peer relay disabled. Input and snapshots travel on separate ordered-unreliable channels. Number keys send a one-time weapon selection independently of fire. The client displays it until the server acknowledges the command, then follows the equipped weapon in the latest snapshot.

Snapshots include objective progress and mission results for Fort Carmick, Undead Parish and Elven Fortress. Each endpoint needs the corresponding local installation for [Undead Parish](../README.md#undead-parish) or [Elven Fortress](../README.md#elven-fortress). The server builds its navigation mesh from the same collision the client loads for prediction. Game data stays on each machine. The server compresses snapshots and splits larger ones across packets. Clients apply a snapshot only after receiving all its parts, so a dropped packet leaves the previous complete state in place until a later snapshot arrives.

Clients resend up to ten recent unacknowledged commands. The server waits up to two ticks for a gap, coasting with neutral input while preserving crouch. If the backlog exceeds ten ticks, the server keeps the newest three commands and any earlier moves back to the first jump, weapon selection, attack, reload, unload, interact, heal, or inventory action within the resend window. Older presses expire. Recovery still runs at most one movement step per player per tick.

The local client restores the authoritative position, velocity, ground contact, crouch, pad occupancy, and remaining external speed before replaying pending moves through the same CPM-style motor and shared bunnyhop cap as the server. Remote actors and active projectiles interpolate between recent snapshots. Use the same build on clients and servers.

The local art uses actor velocity and the latest attack tick from snapshots to drive animation. The server enforces fire intervals, checks weapon ownership, blocks guns during active sprint movement, and tracks each weapon’s load in the grid and on the ground. Commands identify stacks by stable IDs so a delayed move, equip, or drop cannot affect a replacement stack. The server validates pickup range and line of sight. A heal press consumes a medkit only if the player is alive and injured, and emits a heal cue on success. Snapshots carry health, the inventory grid and equipped weapon ID, ground pickups, and the reload deadline. For a shotgun reload the server sends the current stage and its deadline. Each insertion advances that deadline and transfers a single shell at completion, so repeated snapshots do not restart the animation. The server sends enemy windup deadlines so clients can show the sword windup and bow draw before contact or cancel them if interrupted. The server simulates dropped items and sends their positions and rotations for client interpolation. The server also sends each enemy's stagger deadline. Clients show the recoil and idle recovery against the interpolated tick, and a death snapshot takes priority. Weapon and mob meshes are cosmetic. Hit detection, projectile movement, and damage follow the authoritative simulation.

Movement collides with the arena and living actors. The predicting client uses the latest authoritative hulls for other actors during replay. Attack checks use current server positions. Falling below the arena eliminates an actor. Eliminated actors become non-solid and respawn at their starting position after two seconds when it is clear. Snapshots include the death tick, floor height, and direction toward the killer for the collapse and death camera. Each client simulates mob ragdolls against its local map. The life number change removes the ragdoll and shows the actor directly at its new position. A life number change also snaps the position if the client missed the death snapshot.
