#!/usr/bin/env python3
"""Copy complete Godot demo packs into the project's ignored vendor directories."""

import argparse
import shutil
from pathlib import Path
from tempfile import TemporaryDirectory

PACKS = {"apocalypse": "PolygonApocalypse"}
TEXT_RESOURCES = {".tscn", ".tres", ".import", ".gdshader"}


def normalize_references(folder: Path) -> None:
    for path in folder.rglob("*"):
        if not path.is_file() or path.suffix not in TEXT_RESOURCES:
            continue
        content = path.read_bytes()
        corrected = content.replace(b"res://assets/", b"res://Assets/")
        if corrected != content:
            path.write_bytes(corrected)


def install(project: Path, pack: str, source_root: Path) -> Path:
    folder = PACKS[pack]
    source = source_root.resolve() / "Assets" / "Synty" / folder
    if not (source / "Scenes").is_dir():
        raise SystemExit(f"Expected Assets/Synty/{folder}/Scenes in the Synty Godot pack.")

    target = project / "Assets" / "Synty" / folder
    if target.exists():
        raise SystemExit(f"{target.relative_to(project)} already exists. Keep that copy or move it aside before reinstalling.")

    target.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix=f".{folder}-", dir=target.parent) as scratch:
        staged = Path(scratch) / folder
        shutil.copytree(source, staged, ignore=shutil.ignore_patterns(".DS_Store", ".godot", ".git"))
        normalize_references(staged)
        staged.rename(target)
    return target


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pack", choices=PACKS)
    parser.add_argument("source", type=Path, help="Root folder of the corresponding Synty Godot project")
    args = parser.parse_args()
    project = Path(__file__).resolve().parents[1]
    install(project, args.pack, args.source)
    print(f"Installed the complete Synty {args.pack} Godot project assets.")


if __name__ == "__main__":
    main()
