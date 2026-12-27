#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${GODOT_BIN:?Set GODOT_BIN to the Godot 4.8 executable}"
source_dir="${1:-references/synty-combat}"
output_dir="$PWD/local_assets/synty"
scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT
for folder in animations mobs textures weapons; do
    cp -R "$source_dir/$folder" "$scratch/"
done
cp tools/prepare_synty.gd "$scratch/"
cat >"$scratch/project.godot" <<'PROJECT'
config_version=5

[application]
config/name="DHGP2 local asset preparation"
config/features=PackedStringArray("4.8", "GL Compatibility")

[rendering]
renderer/rendering_method="gl_compatibility"
PROJECT
export XDG_DATA_HOME="$scratch/user-data" XDG_CONFIG_HOME="$scratch/user-config" XDG_CACHE_HOME="$scratch/user-cache"
export DHGP2_ASSET_OUTPUT="$scratch/generated"
mkdir "$DHGP2_ASSET_OUTPUT"
if ! timeout 90s "$GODOT_BIN" --headless --path "$scratch" --editor --import >"$scratch/import.log" 2>&1; then
    printf 'Godot could not import the Synty source files.\n' >&2
    exit 1
fi
# Imported meshes receive local PNG materials in the conversion step.
timeout 45s "$GODOT_BIN" --headless --path "$scratch" --script res://prepare_synty.gd | tee "$scratch/conversion.log"
rg -qx 'Prepared Synty combat scenes' "$scratch/conversion.log"
mkdir -p "$output_dir"
for scene in western_revolver western_shotgun sword arrow melee ranged; do
    mv "$DHGP2_ASSET_OUTPUT/$scene.scn" "$output_dir/$scene.scn"
done
