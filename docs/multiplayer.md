# Server-authoritative multiplayer

Build the test scene on the server and client paths from the first playable increment. Support a headless dedicated server. The server owns movement results, AI, projectiles, health, and damage. Clients send input and attack requests.

Use Godot's `MultiplayerAPI` and `ENetMultiplayerPeer`, with ioquake3 as the architectural reference for commands, snapshots, and prediction. [Godot high-level multiplayer](https://docs.godotengine.org/en/stable/tutorials/networking/high_level_multiplayer.html) · [Dedicated server exports](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_dedicated_servers.html)

| Area | Initial behavior |
| --- | --- |
| Commands | Validate and process sequenced input on a fixed server tick. Bind it to the sender's player. Deduplicate attack presses and handle missing input. |
| Snapshots | Send server tick, last processed input sequence, and authoritative actor state. Use stable entity IDs and interpolate remote actors. |
| Prediction | Use the same motor, tick input and tuning on both ends. Restore authoritative motor state and replay pending input on correction. Apply each external impulse once. Keep presentation outside simulation. |
| Combat | Resolve hitscan, melee, projectiles, and AI attacks on the server. Replicate the outcomes. Apply full damage on each valid hit across player and AI actors. |

Use separate traffic channels for input, snapshots, and reliable session or entity lifecycle messages. Start with compact full snapshots.

## Acceptance checks

- Run one headless server and two clients in the same test scene. Verify joining, leaving, and rejoining. Exercise Host, Join, Singleplayer, and persisted key bindings from the menus.
- Exercise Q3 and CPM movement, collisions, landing, and repeated hops. Verify the speed cap and above-cap launch under delay and packet loss. Both clients converge on server state.
- Exercise both semi-auto attacks, melee, and both AI behaviors. Verify press-only firing, consistent health and projectile outcomes on both clients, and full configured damage for player-to-player, player-to-AI, AI-to-player, and valid AI-to-AI hits. Repeated input must produce each attack at most once.

## First implementation

The server simulates at 60 Hz and publishes full snapshots at 20 Hz. Each snapshot includes the recipient's acknowledged input sequence. Reliable messages carry membership, and input and snapshots travel on separate ordered-unreliable channels. Each command reports the selected weapon independently of any fire press.

Clients resend up to ten recent unacknowledged commands. The server waits up to two ticks for a gap, coasting with neutral input while preserving crouch and the jump latch. If the backlog exceeds ten ticks, the server keeps the newest three commands and any earlier moves back to the first jump or attack press within the resend window. Older presses expire. Recovery still runs at most one movement step per player per tick.

The local client restores the authoritative position, velocity, ground contact, crouch, jump latch, and pad occupancy before replaying pending moves through the same motor as the server. Remote actors and active projectiles interpolate between recent snapshots.

Movement collides with the arena and living actors. The predicting client uses the latest authoritative hulls for other actors during replay. Attack checks use current server positions. Falling below the arena eliminates an actor. Eliminated actors respawn at their starting position after two seconds when it is clear. Snapshots carry a life number so clients snap to the new position even if they missed the death snapshot.
