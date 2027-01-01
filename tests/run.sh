#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "${1:-}" == perf-history || "${1:-}" == perf-report ]]; then
    exec python3 tests/performance.py "$@"
fi
: "${GODOT_BIN:?Set GODOT_BIN to the Godot 4.8 executable}"
test_data="$(mktemp -d)"
trap 'rm -rf -- "$test_data"' EXIT

run_godot() {
    local expected="$1"
    local display="$2"
    shift 2
    local run_data status=0
    local -a launcher=(timeout "${GODOT_RUN_TIMEOUT:-45s}")
    local -a options=(--headless)
    run_data="$(mktemp -d "$test_data/run.XXXXXX")"
    if [[ "$display" == x11 ]]; then
        launcher+=(xvfb-run -a -s '-screen 0 1440x900x24')
        options=(--display-driver x11 --audio-driver Dummy)
    fi

    XDG_DATA_HOME="$run_data/data" XDG_CACHE_HOME="$run_data/cache" XDG_CONFIG_HOME="$run_data/config" \
        "${launcher[@]}" "$GODOT_BIN" "${options[@]}" --debug --path . "$@" </dev/null >"$run_data/godot.log" 2>&1 || status=$?
    # Keep renderer hardware names out of shared suite logs.
    sed '/ - Using Device:/d' "$run_data/godot.log"

    local diagnostics
    diagnostics="$(rg '(^|[[:space:]])(SCRIPT ERROR|ERROR|WARNING|FAIL):' "$run_data/godot.log" || true)"
    if [[ "$display" == x11 ]]; then
        # Xvfb's GLX driver lacks a swap interval. Keep all project warnings fatal.
        diagnostics="$(printf '%s\n' "$diagnostics" | rg -vxF 'WARNING: Could not set V-Sync mode, as changing V-Sync mode is not supported by the graphics driver.' || true)"
    fi
    if (( status != 0 )) || [[ -n "$diagnostics" ]] || ! rg -q "$expected" "$run_data/godot.log"; then
        return 1
    fi
}

launch() {
    run_godot '^Godot Engine' headless --quit-after 20
    run_godot '^PASS: headless launch' headless --script res://tests/launch.gd
}

core() {
    run_godot '^PASS:' headless --script res://tests/core.gd
}

location() {
    run_godot '^PASS: Synty demo' headless --script res://tests/location.gd
}

network() {
    run_godot '^DHGP2 server ready' headless --quit-after 8 -- --server --port "${DHGP2_SMOKE_PORT:-27936}"
    run_godot '^PASS:' headless --script res://tests/network.gd
    run_godot '^PASS: Undead Parish' headless --script res://tests/network.gd -- --parish
    run_godot '^PASS: Elven Fortress' headless --script res://tests/network.gd -- --fortress
    alder
}

parish() {
    run_godot '^PASS: Undead Parish' headless --script res://tests/undead_parish.gd
}

fortress() {
    run_godot '^PASS: Elven Fortress' headless --script res://tests/elven_fortress.gd
}

alder() {
    run_godot '^PASS: Alder Landing' headless --script res://tests/alder_landing.gd
}

render_available() {
    command -v xvfb-run >/dev/null && command -v xauth >/dev/null
}

render() {
    if ! render_available; then
        printf 'The rendered smoke test requires xvfb-run and xauth.\n' >&2
        return 1
    fi
    # Allow for the full weapon reloads on a software renderer.
    GODOT_RUN_TIMEOUT=90s run_godot '^PASS: rendered launch' x11 --script res://tests/launch.gd
}

performance() {
    local -a workload=(--fixed-fps 60 --script res://tests/performance.gd)
    python3 tests/performance.py begin "$test_data" || return 1
    DHGP2_PROFILE_OUT="$test_data/headless.json" \
        run_godot '^PROFILE: headless' headless "${workload[@]}" || return 1
    if [[ "${1:-}" != --headless ]] && render_available; then
        if DHGP2_PROFILE_OUT="$test_data/frames.json" \
                run_godot '^PROFILE: rendered' x11 --disable-vsync "${workload[@]}"; then
            mv "$test_data/frames.json" "$test_data/rendered.json" || return 1
        else
            printf 'Rendered metrics unavailable. Keeping the headless measurements.\n' >&2
        fi
    fi
    python3 tests/performance.py record "$test_data"
}

case "${1:-all}" in
    launch) launch ;;
    core) core ;;
    location) location ;;
    network) network ;;
    alder) alder ;;
    parish) parish ;;
    fortress) fortress ;;
    render) render ;;
    crowd)
        shift
        python3 tests/crowd_benchmark.py "$@"
        ;;
    perf)
        if (( $# > 2 )) || [[ -n "${2:-}" && "$2" != --headless ]]; then
            printf 'Usage: %s perf [--headless]\n' "$0" >&2
            exit 2
        fi
        performance "${2:-}"
        ;;
    all)
        launch
        core
        location
        parish
        fortress
        network
        if render_available; then
            render
        else
            printf 'SKIP: rendered smoke test requires xvfb-run and xauth.\n'
        fi
        # Measurements are informational. A collection error is visible but
        # does not change the outcome of the functional suite.
        performance || printf 'Performance collection incomplete. See diagnostics above.\n' >&2
        ;;
    *) printf 'Usage: %s [launch|core|location|network|alder|parish|fortress|render|crowd|all|perf [--headless]|perf-history|perf-report [BASE [TARGET]]]\n' "$0" >&2; exit 2 ;;
esac
