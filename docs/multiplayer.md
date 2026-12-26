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

The server simulates at 60 Hz and publishes full snapshots at 20 Hz. Each snapshot includes the recipient's acknowledged input sequence. Clients resend a bounded window of unacknowledged commands. After briefly waiting for a gap, the server advances to the next available sequence. It simulates neutral input whenever it has no command to consume. Reliable messages carry membership, and input and snapshots travel on separate ordered-unreliable channels. The local client restores the authoritative position, velocity, ground contact, jump latch, and pad occupancy before replaying pending moves. Remote actors and active projectiles interpolate between recent snapshots.

Movement collides with the static arena. Server combat queries can hit player and AI bodies. Attack checks use current server positions, and eliminated actors respawn at their starting position after two seconds.
