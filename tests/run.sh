#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${GODOT_BIN:?Set GODOT_BIN to the Godot 4 executable}"
test_data="$(mktemp -d)"
trap 'rm -rf -- "$test_data"' EXIT
export XDG_DATA_HOME="$test_data/data"
export XDG_CACHE_HOME="$test_data/cache"
export XDG_CONFIG_HOME="$test_data/config"

run_godot() {
    local expected="$1"
    shift
    local status=0
    timeout 45s "$GODOT_BIN" --headless --path . "$@" >"$test_data/godot.log" 2>&1 || status=$?
    cat "$test_data/godot.log"
    if (( status != 0 )) || rg -q '(^|[[:space:]])(SCRIPT ERROR|ERROR|FAIL):' "$test_data/godot.log" ||
        ! rg -q "$expected" "$test_data/godot.log"; then
        return 1
    fi
}

core() {
    run_godot '^PASS:' --script res://tests/core.gd
}

network() {
    run_godot '^DHGP2 server ready' --quit-after 8 -- --server --port "${DHGP2_SMOKE_PORT:-27936}"
    run_godot '^PASS:' --script res://tests/network.gd
}

case "${1:-all}" in
    core) core ;;
    network) network ;;
    all) core; network ;;
    *) printf 'Usage: %s [core|network|all]\n' "$0" >&2; exit 2 ;;
esac
