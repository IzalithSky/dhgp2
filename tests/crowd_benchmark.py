"""Compare fixed-step crowd lab runs in separate Godot processes."""

import argparse
import json
import os
from pathlib import Path
import re
import resource
import statistics
import subprocess
import sys
import tempfile
import time


ROOT = Path(__file__).resolve().parents[1]
PREFIX = "CROWD_RESULT "
DIAGNOSTIC = re.compile(r"(?:^|\s)(?:SCRIPT ERROR|ERROR|WARNING|FAIL):")
VSYNC_WARNING = "WARNING: Could not set V-Sync mode, as changing V-Sync mode is not supported by the graphics driver."

METRICS = (
    ("Mobs crossed", "crossed", 0),
    ("First crossing (sim s)", "first_cross_s", 2),
    ("Melee hits on targets", "melee_hits", 0),
    ("Arrow hits on targets", "arrow_hits", 0),
    ("Stalled mob-ticks near passage", "stalled_mob_ticks", 0),
    ("Navigation queries", "path_queries", 0),
    ("Peak queries in one tick", "max_paths_per_tick", 0),
    ("Navigation query time (total ms)", "path_total_ms", 2),
    ("Arena tick median (µs)", "tick_median_us", 1),
    ("Arena tick p95 (µs)", "tick_p95_us", 1),
    ("Arena tick max (µs)", "tick_max_us", 1),
    ("Process CPU time (s)", "process_cpu_s", 2),
    ("Process CPU load (% of one core)", "process_cpu_percent", 1),
    ("Wall time (s)", "wall_s", 2),
    ("Peak Godot heap (MiB)", "heap_mib", 1),
)
RENDER_METRICS = (
    ("Frame p95 (ms)", "frame_p95_ms", 2),
    ("Viewport CPU p95 (ms)", "render_cpu_p95_ms", 2),
    ("Viewport GPU p95 (ms)", "render_gpu_p95_ms", 2),
    ("Draw calls per frame", "draw_calls", 0),
)


def cpu_seconds():
    usage = resource.getrusage(resource.RUSAGE_CHILDREN)
    return usage.ru_utime + usage.ru_stime


def run_once(godot, options, director):
    # Each run gets its own data directory and a fresh process.
    with tempfile.TemporaryDirectory(prefix="dhgp2-crowd-") as scratch:
        env = dict(os.environ)
        for kind in ("DATA", "CONFIG", "CACHE"):
            env[f"XDG_{kind}_HOME"] = str(Path(scratch) / kind.lower())
        display = ["--headless"]
        if options.render:
            display = ["--disable-vsync", "--resolution", "1280x720", "--audio-driver", "Dummy"]
            if options.renderer:
                display.extend(["--rendering-method", options.renderer])
        command = [
            godot, *display, "--debug", "--path", ".", "--fixed-fps", "60",
            "--scene", "res://tests/crowd_lab.tscn", "--",
            "--benchmark", "--mobs", str(options.mobs), "--ticks", str(options.ticks),
        ]
        if not director:
            command.append("--direct")
        if options.one_way:
            command.append("--one-way")
        cpu_start = cpu_seconds()
        started = time.perf_counter()
        process = subprocess.run(
            command, cwd=ROOT, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace", timeout=120,
        )
        elapsed = time.perf_counter() - started
        cpu = cpu_seconds() - cpu_start
    lines = process.stdout.splitlines()
    diagnostics = [line for line in lines if DIAGNOSTIC.search(line) and line != VSYNC_WARNING]
    results = [line[len(PREFIX):] for line in lines if line.startswith(PREFIX)]
    if process.returncode or diagnostics or len(results) != 1:
        detail = "\n".join(diagnostics) or f"Godot exited with status {process.returncode} and returned {len(results)} results."
        raise RuntimeError(detail)
    result = json.loads(results[0])
    if result["director"] != director or result["mobs"] != options.mobs or result["ticks"] != options.ticks:
        raise RuntimeError("Godot returned results for the wrong crowd workload.")
    result.update(process_cpu_s=cpu, process_cpu_percent=100 * cpu / elapsed, wall_s=elapsed)
    return result


def print_comparison(runs, rendered):
    print(f"\n{'Metric (median across runs)':<34} {'Director on':>14} {'Director off':>14}")
    print("-" * 64)
    for label, key, digits in METRICS + (RENDER_METRICS if rendered else ()):
        columns = []
        for director in (True, False):
            values = [run[key] for run in runs[director] if run[key] is not None]
            columns.append(f"{statistics.median(values):,.{digits}f}" if values else "—")
        print(f"{label:<34} {columns[0]:>14} {columns[1]:>14}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    display = parser.add_mutually_exclusive_group()
    display.add_argument("--headless", action="store_true", help="Measure simulation only (default).")
    display.add_argument("--render", action="store_true", help="Render with the current display and renderer.")
    parser.add_argument("--renderer", choices=("gl_compatibility", "mobile", "forward_plus"),
                        help="Override the rendering method for --render.")
    parser.add_argument("--mobs", type=int, default=16, help="4–64 mobs, in multiples of four.")
    parser.add_argument("--ticks", type=int, default=720, help="Fixed simulation ticks per run (60 per second).")
    parser.add_argument("--runs", type=int, default=3, help="Runs per mode, alternating order.")
    parser.add_argument("--one-way", action="store_true", help="Start every mob on the same side of the passage.")
    options = parser.parse_args()
    if not 4 <= options.mobs <= 64 or options.mobs % 4 or options.ticks <= 0 or options.runs <= 0:
        parser.error("use 4–64 mobs in multiples of four and positive tick and run counts")
    if options.renderer and not options.render:
        parser.error("--renderer requires --render")
    godot = os.environ.get("GODOT_BIN")
    if not godot:
        parser.error("set GODOT_BIN to the Godot executable")
    runs = {True: [], False: []}
    flow = "one-way" if options.one_way else "opposing"
    print(f"Crowd lab | {flow} | {options.mobs} mobs | {options.ticks} ticks | "
          f"{'rendered' if options.render else 'headless'}", flush=True)
    for repeat in range(options.runs):
        order = (True, False) if repeat % 2 == 0 else (False, True)
        for director in order:
            mode = "on" if director else "off"
            print(f"Run {repeat + 1}/{options.runs}, director {mode}", flush=True)
            try:
                result = run_once(godot, options, director)
            except (OSError, RuntimeError, ValueError, subprocess.TimeoutExpired) as error:
                print(f"Crowd lab run failed with director {mode}: {error}", file=sys.stderr)
                return 1
            runs[director].append(result)
    print_comparison(runs, options.render)
    print("\nProcess CPU and wall time include startup and shutdown. "
          "Arena and navigation timings cover the measured ticks only.")
    if options.render:
        print("Viewport timings reflect the active renderer. Unsupported measurements display as —.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
