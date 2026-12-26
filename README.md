# Demon Hunter FPS

DHGP2 starts with a Godot 4.8 technical test scene for Quake III– and CPM-style movement, basic combat, and server-authoritative multiplayer. Build networking into the first playable scene.

| Document | What it covers |
| --- | --- |
| [Technical slice](docs/game-design.md) | Test map, movement, combat fixtures, and menus |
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

**Singleplayer** runs the authoritative arena locally. **Host** starts a session and enters it. **Join** takes a server address and UDP port. Join remembers the last address locally. The default is UDP 27020. For a dedicated server, run:

```sh
"$GODOT_BIN" --headless --path . -- --server --port 27020
```

In the arena, use WASD and the mouse to move and look. Space and wheel down jump, hold Ctrl to crouch, Tab switches movement profiles, 1–3 select an attack, and left click fires. Hold right mouse to zoom. Settings saves the default and held horizontal FOV locally, with defaults of 90° and 22.5°. The bottom-left HUD shows current FPS alongside movement speed.

Escape opens or closes the game menu during play, goes back or cancels in submenus, and exits from the main menu. Key Bindings saves two slots per action and accepts mouse buttons and scroll. During binding capture, Escape cancels and Backspace clears the selected slot.

The white pad ahead of spawn launches you down the center lane. The combat area is on the right and the movement fixtures are on the left and across the far side of the arena. The low tunnel marked **Crouch** checks clearance when you stand back up. Grey marks the level, blue marks players, orange and red mark enemies, purple marks weapons, and lime marks projectiles.

## Verify

```sh
"$GODOT_BIN" --version
"$GODOT_BIN" --headless --path . --editor --import
"$GODOT_BIN" --headless --path . --scene res://game/test_map.tscn --quit-after 2
tests/run.sh
```

The runner uses Bash, `timeout`, `rg`, and isolated Godot user data. It runs Godot in debug mode and fails on engine or script diagnostics.

- `tests/run.sh launch` starts the project through its ordinary entry point, then loads the configured main scene, enters Singleplayer, moves, crouches, jumps with the wheel, holds and releases zoom, and checks Escape navigation and exit.
- `tests/run.sh core` checks movement, crouch clearance, combat, menus, and local settings without sockets.
- `tests/run.sh network` starts the dedicated entry point and tests two ENet clients over loopback. The detailed suite instantiates the configured main scene for all three endpoints in isolated worlds in one process, with each endpoint running the actual arena scene. The relay delays one client's datagrams by 3–5 physics ticks in each direction and drops every ninth datagram. The scenarios check prediction, convergence, the launch impulse, combat replication, and session lifecycle. Set `DHGP2_SMOKE_PORT` if UDP port 27936 is in use.
- `tests/run.sh render` runs the launch and play checks with rendering under Xvfb. It checks the default window size, rendered menu and arena, and letterboxing after resize. The full suite includes this check when `xvfb-run` and `xauth` are installed. The runner allows Xvfb's specific graphics-driver warning about V-Sync.

## Performance history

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
| `vq3_tick_us`, `cpm_tick_us` | Microseconds per movement tick over repeated 72-tick paths |
| `hitscan_us` | Microseconds per shot in batches of 32, including sight and barrel collision queries |
| `arena_tick_us` | Eight scripted players, two active bots, input processing and combat in the real test arena |
| `snapshot_view_us` | Local snapshot assembly and presentation updates, excluding network transport |
| `reconcile_12_us` | Restore a server snapshot, update remote collision bodies and replay 12 commands |
| `frame_ms`, `draw_calls`, `static_mib` | Wall time between rendered frames, draw calls and Godot static memory during scripted Singleplayer under Xvfb |

The render profile advances one 60 Hz simulation step per frame with V-Sync disabled. It measures the Xvfb graphics driver, which may use software rendering. Compare like environments before drawing conclusions about desktop GPU performance.

MIT remains the proposed license for the game's original code. See the [source decisions](docs/source-decisions.md) for references and distribution notices.
