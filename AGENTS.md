# Working on DHGP2

- Start with [README.md](README.md), [technical slice](docs/game-design.md), and [multiplayer](docs/multiplayer.md). Build in Godot 4 and prefer GDScript for gameplay.
- Run the first playable map through the authoritative server and client paths. Use the same tick-based motor on server and predicting client. Use the goose-moves map and Q3/CPM test cases as references.
- Keep the first slice focused on movement, abstract combat, simple test AI, and menus. The Unity `fps_web_release` [roster](docs/prototype-roster.md) is documentation for later work. Keep development independent of the Unity editor and code. Game modes, thematic content, and prototype archetypes are out of scope for the technical base.
- Work toward the proposed MIT release. Use behavioral specs and tests for original code. Use the [source decisions](docs/source-decisions.md) when evaluating reuse of goose-moves scenes, scripts, or tests. Record the revision, paths, license, and notices for any included third-party material.
- Assume the repository, Git history, examples, and shared logs will be public. Use repo-relative paths, public reference URLs, and environment-variable names. Keep credentials, machine-specific paths, personal data, and local connection details out of tracked files.

## Verification

Use the `GODOT_BIN` executable supplied by the environment. In a Bash setup that defines it in its startup configuration, use a shell that loads that configuration. From the repository root, once the Godot project and the relevant scene exist:

```sh
"$GODOT_BIN" --version
"$GODOT_BIN" --headless --path . --editor --import
"$GODOT_BIN" --headless --path . --scene res://path/to/test_scene.tscn --quit-after 2
```

Run the relevant behavior checks with a headless server and two clients. Include delay and packet loss for prediction and reconciliation changes. Add repeatable launch and test commands to the README when the entry points exist.
