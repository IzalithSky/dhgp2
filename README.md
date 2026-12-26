# Demon Hunter FPS

DHGP2 starts with a Godot 4 technical test scene for Quake III– and CPM-style movement, basic combat, and server-authoritative multiplayer. Build networking into the first playable scene.

| Document | What it covers |
| --- | --- |
| [Technical slice](docs/game-design.md) | Test map, movement, combat fixtures, and menus |
| [Prototype roster](docs/prototype-roster.md) | Unity enemy and weapon archetypes for later development |
| [Multiplayer](docs/multiplayer.md) | Server authority, Quake III–style networking, and verification |
| [Source and licensing decisions](docs/source-decisions.md) | Upstream references, reuse options, and the proposed MIT license |
| [Agent instructions](AGENTS.md) | How to work in this repository with Codex |

## Play

Run these commands from the project root with `GODOT_BIN` set to the Godot 4 executable.

```sh
"$GODOT_BIN" --editor --path .
"$GODOT_BIN" --path .
```

**Singleplayer** runs the authoritative arena locally. **Host** starts a session and enters it. **Join** takes a server address and UDP port. The default is UDP 27020. For a dedicated server, run:

```sh
"$GODOT_BIN" --headless --path . -- --server --port 27020
```

In the arena, use WASD and the mouse, Space to jump, and Tab to switch between VQ3 and CPM. Use 1, 2, and 3 to select hitscan, projectile, or melee, and click to attack. Escape opens the game menu while the arena keeps running. Key Bindings works from both menus and saves to Godot's per-user data directory. The amber pad ahead of spawn launches you down the center lane. The combat area is on the right, and the movement fixtures are on the left and across the far side of the arena.

## Verify

```sh
"$GODOT_BIN" --version
"$GODOT_BIN" --headless --path . --editor --import
"$GODOT_BIN" --headless --path . --scene res://game/test_map.tscn --quit-after 2
tests/run.sh
```

The runner uses Bash, `timeout`, `rg`, and an isolated Godot user directory. Run `tests/run.sh core` for movement, combat, menus, and key bindings without sockets. Run `tests/run.sh network` for the dedicated entry point and two ENet clients over loopback. One client goes through a UDP relay with 3–5 physics ticks of one-way delay and every ninth datagram dropped in each direction. The scenarios check prediction and convergence, the launch impulse, combat replication, and session lifecycle. Set `DHGP2_SMOKE_PORT` if the dedicated startup check's UDP port 27936 is in use.

MIT remains the proposed license for the game's original code. See the [source decisions](docs/source-decisions.md) for references and distribution notices.
