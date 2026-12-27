#!/usr/bin/env python3
"""Prepare the local Synty building and prop scenes for Alder Landing."""

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

from install_swamp_marshland import copy_model


GODOT_PATH = "res://Assets/Synty/PolygonAlderLanding"
WESTERN_ATLAS = "PolygonWestern_Texture_01_A.png"
FRONTIER_ATLAS = "PolygonWesternFrontier_Texture_01_A.png"
WESTERN = (
    ("Chapel", "SM_Bld_Church_01"),
    ("Pew", "SM_Prop_Church_Pew_01"),
    ("Pulpit", "SM_Prop_Church_Podium_01"),
    ("Headstone", "SM_Prop_Grave_06"),
)
FRONTIER = (
    ("TradingPost", "SM_Bld_Cabin_01"),
    ("MillHall", "SM_Bld_Barn_01"),
    ("Crate", "SM_Prop_Crate_01"),
    ("LogStack", "SM_Prop_LogPile_01"),
    ("Lantern", "SM_Prop_Lantern_01"),
    ("Wagon", "SM_Veh_Wagon_Travel_01"),
)


def prepare(staging, packs):
    models = staging / "Models"
    models.mkdir()
    textures = staging / "textures"
    textures.mkdir()
    entries = []
    for source, atlas, assets in packs:
        files = {path.stem: path for path in (source / "FBX").rglob("*.fbx")}
        for title, model in assets:
            if model not in files:
                raise ValueError(f"Could not find {model}.fbx in the Synty source pack.")
            copy_model(files[model], models, GODOT_PATH)
            entries.append({"title": title, "file": files[model].name, "atlas": atlas})
        shutil.copyfile(source / "Textures" / atlas, textures / atlas)
    (staging / "layout.json").write_text(json.dumps(entries), encoding="utf-8")


def install(project, godot, western, frontier):
    target = project / GODOT_PATH.removeprefix("res://")
    if target.exists():
        raise ValueError(f"{target.relative_to(project)} already exists. Move it aside to reinstall.")
    target.parent.mkdir(parents=True, exist_ok=True)
    scratch_root = project / "local_assets"
    scratch_root.mkdir(exist_ok=True)
    with TemporaryDirectory(prefix="alder-landing-", dir=scratch_root) as scratch:
        staging = Path(scratch)
        (staging / ".gdignore").touch()
        folder = staging / target.name
        folder.mkdir()
        prepare(folder, ((western, WESTERN_ATLAS, WESTERN), (frontier, FRONTIER_ATLAS, FRONTIER)))
        folder.rename(target)
        try:
            common = [godot, "--headless", "--path", str(project), "--log-file", str(staging / "godot.log")]
            subprocess.run([*common, "--editor", "--import"], check=True)
            subprocess.run([*common, "--script", "res://tools/build_alder_landing_art.gd"], check=True)
        except (OSError, subprocess.CalledProcessError):
            shutil.rmtree(target)
            raise
        (target / "layout.json").unlink()
        shutil.rmtree(target / "Models")
    print(f"Installed {target.relative_to(project) / 'Compounds.scn'}.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("western", type=Path, help="Root of the licensed POLYGON Western source pack")
    parser.add_argument("frontier", type=Path, help="Root of the licensed POLYGON Western Frontier source pack")
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN"), help="Godot 4.8 executable")
    args = parser.parse_args()
    if not args.godot:
        parser.error("Set GODOT_BIN or pass --godot.")
    try:
        install(Path(__file__).resolve().parents[1], args.godot, args.western, args.frontier)
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))


if __name__ == "__main__":
    main()
