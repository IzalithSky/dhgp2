# Working on DHGP2

- Start with [README.md](README.md), [technical slice](docs/game-design.md), and [multiplayer](docs/multiplayer.md). Build in Godot 4.8 and prefer GDScript for gameplay.
- Run the first playable map through the authoritative server and client paths. Use the same tick-based CPM-style motor on the server and predicting client, with a temporary 5,000 u/s bunnyhop cap for walk and sprint input. Use the goose-moves map and Q3/CPM test cases as references.
- Keep the first slice focused on movement, abstract combat, simple test AI, and menus. The Unity `fps_web_release` [roster](docs/prototype-roster.md) is documentation for later work. Keep development independent of the Unity editor and code. Game modes, thematic content, and prototype archetypes are out of scope for the technical base.
- Work toward the proposed MIT release. Use behavioral specs and tests for original code. Use the [source decisions](docs/source-decisions.md) when evaluating reuse of goose-moves scenes, scripts, or tests. Record the revision, paths, license, and notices for any included third-party material.
- Assume the repository, Git history, examples, and shared logs will be public. Use repo-relative paths, public reference URLs, and environment-variable names. Keep credentials, machine-specific paths, personal data, and local connection details out of tracked files.

## Development

- Start in the repository root. Check `git status --short` and preserve unrelated edits. The default game entry is `ui/main.tscn`. Run `"$GODOT_BIN" --path .` to exercise it. Use `--headless --path . -- --server` for the dedicated entry.
- Keep authoritative gameplay in `game/arena.gd`, shared input and movement in `game/command.gd` and `game/motor.gd`, session transport and reconciliation in `game/session.gd`, and interpolation in `game/session_view.gd`. Preserve the fixed tick and keep rendering out of simulation.
- The optional Quake III source under `references/Quake-III-Arena/` is for behavioral review. Keep `references/.gdignore` in place when present. Never stage the reference tree, editor state, generated builds, connection settings or performance snapshots. Track Godot script UID sidecars with their scripts.
- Optional Synty art is prepared with `tools/prepare_synty.sh`. Keep both the raw models and generated `local_assets/synty/` scenes out of Git. Keep combat animation in presentation and verify that an asset-free checkout can still play.

## Verification

Use the `GODOT_BIN` executable supplied by the environment. In a Bash setup that defines it in its startup configuration, use a shell that loads that configuration. From the repository root:

```sh
"$GODOT_BIN" --version
"$GODOT_BIN" --headless --path . --editor --import
"$GODOT_BIN" --headless --path . --scene res://game/test_map.tscn --quit-after 2
```

While editing, run only the checks that cover the change. Skip automated runs for edits that change no tested behavior. Run the full suite with `tests/run.sh` before pushing. The runner isolates Godot user data and treats script and engine diagnostics as failures except for the documented Xvfb V-Sync warning. Capture concise diagnostics and add regression coverage when the existing tests miss a fixed behavior.

- `tests/run.sh launch` boots the configured game and drives Singleplayer and menu input. Use `tests/run.sh render` for HUD, camera, window and other visual changes under Xvfb.
- `tests/run.sh core` covers motor physics, combat, respawn, settings and bindings.
- `tests/run.sh network` needs local UDP sockets. It boots the dedicated entry, then runs the actual scenes with two ENet clients in separate worlds in one process. Keep delay, loss, server stalls and convergence checks for networking changes.
- Run `python3 tests/test_performance.py` for profiler storage and comparison changes. The full suite also collects informational profiles. Use `tests/run.sh perf` when investigating performance. Pass `--headless` for simulation-only measurements.

## Measuring changes

Use `tests/run.sh perf-history` and `tests/run.sh perf-report` to inspect medians and p95. Record a clean run after a commit to make it available for later comparisons. Use `tests/run.sh perf-report HEAD~1 HEAD` when both revisions have clean profiles. A dirty run describes working files and cannot represent a clean commit.

Never gate correctness on performance thresholds. Compare repeated runs within the same installation group, Godot build and workload. Keep `DHGP2_PERF_VARIANT` consistent for a given setup and change it for shared state or hardware changes. Treat Xvfb frame time as a measurement of that render environment. Do not publish the local group key, raw hardware details or personal paths.

Before committing, check `git diff --cached --check` and review staged paths for private files. Keep reproducible commands in the README when entry points change.
