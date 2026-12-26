"""Store local Godot benchmark summaries and compare like-for-like runs."""

import hashlib
import json
import math
import os
import secrets
import statistics
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

HISTORY = Path(".performance")
RENDER_METRICS = {"frame_ms", "draw_calls", "static_mib"}


def local_group():
    """Keep a random installation key outside the repository and exported profiles."""
    state = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local" / "state")
    key_file = state / "dhgp2" / "benchmark-key"
    if not key_file.exists():
        key_file.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        try:
            with key_file.open("xb") as output:
                output.write(secrets.token_bytes(32))
        except FileExistsError:
            pass
    key = key_file.read_bytes()
    if len(key) != 32:
        raise ValueError("invalid local benchmark key")
    variant = os.environ.get("DHGP2_PERF_VARIANT", "").encode()
    return hashlib.blake2s(variant, key=key, digest_size=12).hexdigest()


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip("\n")


def revision():
    # Include new, unstaged game files. Never label a working tree as a clean commit.
    files = {}
    names = git("ls-files", "-z", "--cached", "--others", "--exclude-standard")
    for name in sorted(names.split("\0")):
        path = Path(name)
        if name and path.is_file() and not path.is_symlink():
            files[name] = hashlib.sha256(path.read_bytes()).hexdigest()
    return {
        "group": local_group(),
        "commit": git("rev-parse", "HEAD"),
        "dirty": bool(git("status", "--porcelain", "--untracked-files=normal")),
        "tree": hashlib.sha256(json.dumps(files, sort_keys=True).encode()).hexdigest(),
        "files": files,
        "workload": files["tests/performance.gd"],
    }


def stats(values):
    ordered = sorted(values)
    count = len(ordered)
    if not count or not all(math.isfinite(x) and x >= 0 for x in ordered):
        raise ValueError("missing or invalid samples")
    return {
        "count": count,
        "min": ordered[0],
        "mean": statistics.mean(ordered),
        "median": statistics.median(ordered),
        "p95": ordered[math.ceil(0.95 * count) - 1],
        "p99": ordered[math.ceil(0.99 * count) - 1],
        "max": ordered[-1],
    }


def record(directory):
    run = json.loads((directory / "revision.json").read_text())
    if run != revision():
        raise ValueError("project changed while profiling, discarding mixed measurements")
    data = json.loads((directory / "headless.json").read_text())
    samples = data["samples"]
    run["engine"] = data["engine"]
    rendered = directory / "rendered.json"
    if rendered.exists():
        graphics = json.loads(rendered.read_text())
        samples.update(graphics["samples"])
        method, resolution = graphics["renderer"]
        run["renderer"] = [method, resolution]
    run["metrics"] = {name: stats(values) for name, values in samples.items()}
    run["id"] = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S.%fZ")
    HISTORY.mkdir(exist_ok=True)
    output = HISTORY / (run["id"] + ".json")
    temp = output.with_suffix(".tmp")
    temp.write_text(json.dumps(run, indent=2, sort_keys=True, allow_nan=False) + "\n")
    temp.replace(output)
    return run


def load_history():
    runs = []
    for path in sorted(HISTORY.glob("*.json"), reverse=True):
        try:
            run = json.loads(path.read_text())
            # Older profiles may contain device names and have no reliable
            # installation identity. Preserve their measurements for history.
            run.pop("cpu", None)
            run.pop("platform", None)
            if len(run.get("renderer", [])) == 3:
                method, _, resolution = run["renderer"]
                run["renderer"] = [method, resolution]
            runs.append(run)
        except (OSError, ValueError) as error:
            print(f"Skipping unreadable profile {path.name} ({error})", file=sys.stderr)
    return runs


def label(run):
    suffix = "+dirty." + run["tree"][:8] if run["dirty"] else ""
    return run["commit"][:10] + suffix


def compatible(left, right):
    return bool(left.get("group")) and left["group"] == right.get("group") and all(
        left[key] == right[key] for key in ("workload", "engine"))


def baseline(current, runs):
    older = [r for r in runs if r["id"] < current["id"] and compatible(current, r)]
    if not older:
        return None
    # Use the nearest measured clean ancestor, even after rerunning the target.
    clean = {}
    for run in older:
        if not run["dirty"]:
            clean.setdefault(run["commit"], run)
    if clean:
        lineage = git("rev-list", "--first-parent", current["commit"]).splitlines()
        if not current["dirty"]:
            lineage = lineage[1:]
        for commit in lineage:
            if commit in clean:
                return clean[commit]
    # Until there is a measured ancestor, show run-to-run variation.
    return older[0]


def select(name, runs, group):
    for run in runs:
        if name == run["id"]:
            return run
    commit = git("rev-parse", "--verify", "--end-of-options", name + "^{commit}")
    for run in runs:
        if run.get("group") == group and not run["dirty"] and run["commit"] == commit:
            return run
    raise ValueError(f"No clean profile for {name} in this group. Use a run ID to select an exact run.")


def delta(value, previous):
    if not previous:
        return "—"
    return f"{(value / previous - 1) * 100:+.1f}%"


def report(current, previous):
    print(f"Performance  {label(current)}  {current['id']}  Godot {current['engine']}")
    print("Group       ", current.get("group", "legacy")[:8])
    if "renderer" in current:
        print("Render      ", *current["renderer"])
    if previous and not compatible(current, previous):
        print("Different or unknown machine group, workload or Godot build. Deltas omitted.")
        previous = None
    elif previous:
        print(f"Baseline     {label(previous)}  {previous['id']}")
        before, after = previous["files"], current["files"]
        changed = [k for k in before.keys() | after.keys() if before.get(k) != after.get(k)]
        changed.sort(key=lambda name: (not name.startswith(("game/", "ui/", "project.godot")), name))
        more = f" (+{len(changed) - 8} more)" if len(changed) > 8 else ""
        if changed:
            print("Changed      " + ", ".join(changed[:8]) + more)
        else:
            print("Same files. Deltas show run-to-run variation.")
        if current.get("renderer") != previous.get("renderer"):
            print("Renderer or resolution differs. Render deltas omitted.")
    else:
        print("No earlier compatible measurement.")
    print(f"{'Metric':<20} {'N':>5} {'Median':>10} {'Change':>9} {'p95':>10} {'Change':>9}")
    for name, summary in sorted(current["metrics"].items()):
        old = previous["metrics"].get(name, {}) if previous else {}
        if previous and name in RENDER_METRICS and current.get("renderer") != previous.get("renderer"):
            old = {}
        med, tail = summary["median"], summary["p95"]
        print(f"{name:<20} {summary['count']:5} {med:10.2f} {delta(med, old.get('median')):>9}"
              f" {tail:10.2f} {delta(tail, old.get('p95')):>9}")


def main(command, *args):
    if command == "begin":
        Path(args[0], "revision.json").write_text(json.dumps(revision()))
        return
    if command == "record":
        current = record(Path(args[0]))
        report(current, baseline(current, load_history()))
        return
    runs = load_history()
    if not runs:
        print("No saved profiles. Run tests/run.sh perf to collect one.")
    elif command == "perf-history":
        print(f"{'Run (UTC)':<24} {'Group':<8} {'Revision':<26} {'Tick µs':>9} {'Frame ms':>10}  Godot")
        for run in runs:
            metrics = run["metrics"]
            tick = metrics["arena_tick_us"]["median"]
            frame = f"{metrics['frame_ms']['median']:.2f}" if "frame_ms" in metrics else "—"
            group = run.get("group", "legacy")[:8]
            print(f"{run['id']:<24} {group:<8} {label(run):<26} {tick:9.2f} {frame:>10}  {run['engine']}")
    elif command == "perf-report" and len(args) <= 2:
        group = local_group()
        local = [r for r in runs if r.get("group") == group]
        if len(args) < 2 and not local:
            print("No profiles for this machine group. Run tests/run.sh perf to collect one.")
            return
        current = select(args[1], runs, group) if len(args) == 2 else local[0]
        previous = select(args[0], runs, current.get("group")) if args else baseline(current, runs)
        report(current, previous)
    else:
        raise ValueError("Usage: tests/run.sh perf-report [BASE [TARGET]]")


if __name__ == "__main__":
    try:
        main(*sys.argv[1:])
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        sys.exit(f"Performance data unavailable ({error})")
