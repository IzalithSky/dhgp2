#!/usr/bin/env python3
"""Import the Horror Carnival UE 5.3 demo using Synty's Carnival and Generic source FBXs."""

import argparse
from collections import defaultdict
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory

from install_swamp_marshland import Demo, copy_model

PACKAGE = "/Game/PolygonHorrorCarnival/Maps/Demo"
MAP_PATH = Path("Content/PolygonHorrorCarnival/Maps/Demo.umap")
GODOT_PATH = "res://Assets/Synty/PolygonHorrorCarnival"
RIDES = {
    "BP_Prop_Ferris_Wheel_01_C": "SM_Prop_Ferris_Wheel_01",
    "BP_Prop_Laughing_Clown_01_C": "SM_Prop_Laughing_Clown_01",
    "BP_Prop_Merry_Go_Round_01_C": "SM_Prop_Merry_Go_Round_01",
    "BP_Prop_Swinging_Chairs_C": "SM_Prop_Swinging_Chairs_01",
    "BP_Prop_Teacup_Ride01_C": "SM_Prop_Teacup_Ride_01",
}
ATLAS = "PolygonHorrorCarnival_Texture_01_A.png"
ATLAS_EMISSION = "PolygonHorrorCarnival_Emissive_01_A.png"
GROUND_TEXTURES = (
    "Generic_Dirt.png", "Generic_Grass.png", "Generic_Normals_01.png", "Generic_Grass_Normals.png",
)
TEXTURE_ALIASES = {
    "PolygonHorrorCarnival_01_A.png": ATLAS,
    "PolygonHorrorCarnival_01_A_Emissive.png": ATLAS_EMISSION,
    "Simple_Sky_01.png": "Generic_SimpleSky_01.png",
}


def mesh_names(path):
    """Read FBX Model names to locate parts that Unreal imports as separate meshes."""
    data = path.read_bytes()
    if not data.startswith(b"Kaydara FBX Binary  \0"):
        return
    version, = struct.unpack_from("<I", data, 23)
    header = struct.Struct("<QQQB" if version >= 7500 else "<IIIB")

    def nodes(offset, limit):
        while offset + header.size <= limit:
            end, _, property_size, name_size = header.unpack_from(data, offset)
            if not end:
                return
            name = offset + header.size
            value = name + name_size
            yield data[name:value], value, value + property_size, end
            offset = end

    for kind, _, start, end in nodes(27, len(data)):
        if kind != b"Objects":
            continue
        for kind, value, _, _ in nodes(start, end):
            if kind != b"Model" or data[value:value + 1] != b"L":
                continue
            value += 9  # Object ID.
            size, = struct.unpack_from("<I", data, value + 1)
            name = data[value + 5:value + 5 + size].split(b"\0")[0]
            kind_at = value + 5 + size
            if data[kind_at + 5:kind_at + 9] == b"Mesh":
                yield name.decode("utf-8")
        return


def materials(path):
    meshes = {}
    for line in path.read_text(encoding="utf-8-sig").splitlines():
        value = line.strip()
        if value.startswith("Mesh Name: "):
            slots = meshes.setdefault(value[11:].casefold(), [])
        elif value.startswith("Slot: "):
            slot = {}
            slots.append(slot)
        elif match := re.match(r"(Albedo|Emission): (.+?\.(?:png|tga))\b", value):
            texture = match[2]
            slot[match[1]] = TEXTURE_ALIASES.get(texture, texture)
    return meshes


def override_texture(name):
    if match := re.fullmatch(r"M_Wall_(\d+)(?:_[AB])?", name):
        wall = {"M_Wall_04_B": "06", "M_Wall_06": "Roof_01"}.get(name, match[1])
        return f"HauntedHouse_Wall_{wall}.png"
    if match := re.fullmatch(r"M_(?:Base_Building_)?(Carpet_\d+|Signs_\d+|Board_\d+)", name):
        return f"{match[1]}.png"
    if match := re.fullmatch(r"M_Decal_(Footprints_\d+|Stain_\d+|Handprint_\d+)(?:_[AB])?", name):
        if match[1] == "Stain_10":
            return "Decal_Stain_010.png"
        return f"Decal_{match[1]}.png"
    return {
        "M_Base_Building_Brick_01": "Brick_Brown_01.png",
        "M_SpiderWeb_01": "Spiderweb_01.png",
        "M_Decal_HauntedHouse_01_A": "Decal_Diffuse_01.tga",
    }.get(name, "")


def component_transform(demo, index):
    chain = []
    while index > 0:
        chain.append(demo.transform(index))
        parent = demo.properties(index).get("AttachParent")
        index = demo.integer(parent) if parent else 0
    return chain[::-1]


def scene_layout(demo):
    static_models = defaultdict(list)
    for index in demo.objects("StaticMeshComponent"):
        properties = demo.properties(index)
        model_at = properties.get("StaticMesh")
        if not model_at:
            continue
        model = demo.object_name(demo.integer(model_at))
        override_at = properties.get("OverrideMaterials")
        overrides = ()
        if override_at:
            overrides = tuple(override_texture(demo.object_name(demo.integer(override_at + 4 + slot * 4)))
                              for slot in range(demo.integer(override_at)))
        static_models[model, overrides].append(component_transform(demo, index))

    rides = []
    for kind, model in RIDES.items():
        for index in demo.objects(kind):
            root = demo.integer(demo.properties(index)["RootComponent"])
            rides.append({"model": model, "transform": component_transform(demo, root)})

    lights = []
    for index in demo.objects("PointLightComponent"):
        properties = demo.properties(index)
        intensity = properties.get("Intensity")
        radius = properties.get("AttenuationRadius")
        color = properties.get("LightColor")
        if color:
            b, g, r, _ = demo.data[color:color + 4]
        else:
            r = g = b = 255
        lights.append({
            "transform": component_transform(demo, index),
            "intensity": struct.unpack_from("<f", demo.data, intensity)[0] if intensity else 1.0,
            "radius": struct.unpack_from("<f", demo.data, radius)[0] if radius else 500.0,
            "color": [r, g, b],
        })
    return static_models, rides, lights


def prepare(unreal, source, generic, target):
    model_dir = target / "Models"
    model_dir.mkdir()
    (target / "textures").mkdir()
    static_models, rides, lights = scene_layout(Demo(unreal / MAP_PATH, PACKAGE))
    files, parts = {}, {}
    for folder in (source / "FBX", generic / "FBX" / "Base"):
        for path in sorted(folder.rglob("*.fbx")):
            files.setdefault(path.stem.casefold(), path)
            for name in mesh_names(path):
                parts.setdefault(name.casefold(), path)
    slots = materials(generic / "MaterialList_PolygonGeneric.txt")
    slots.update(materials(source / "MaterialList_PolygonHorrorCarnival.txt"))
    model_entries = []
    missing = {}
    for (model, overrides), transforms in sorted(static_models.items()):
        key = model.casefold()
        path = files.get(key) or parts.get(key) or parts.get(key + "_lod0")
        if path is None:
            missing[model] = missing.get(model, 0) + len(transforms)
            continue
        model_entries.append({
            "model": model, "file": path.name, "overrides": overrides,
            "transforms": transforms,
        })
    for ride in rides:
        ride["file"] = files[ride["model"].casefold()].name
    models = {entry["file"] for entry in model_entries + rides}
    for path in sorted({path for path in files.values() if path.name in models}):
        copy_model(path, model_dir, GODOT_PATH)
    if missing:
        print("Source models unavailable: " + ", ".join(f"{name} ({count})" for name, count in missing.items()),
              flush=True)

    available = {
        path.name.casefold(): path
        for folder in (generic / "Textures", source / "Textures")
        for path in sorted(folder.rglob("*")) if path.suffix.casefold() in {".png", ".tga"}
    }
    textures = {name for surfaces in slots.values() for surface in surfaces for name in surface.values()}
    textures.update(texture for entry in model_entries for texture in entry["overrides"] if texture)
    textures.add(ATLAS)
    textures.update((*GROUND_TEXTURES, "Decal_Emission_01.png"))
    if missing_ground := [name for name in GROUND_TEXTURES if name.casefold() not in available]:
        raise ValueError("Missing Generic ground textures: " + ", ".join(missing_ground))
    copied = {}
    for texture in sorted(textures):
        if path := available.get(texture.casefold()):
            copied[texture] = path.name
            shutil.copy2(path, target / "textures" / path.name)
            if texture in GROUND_TEXTURES:
                # Shader sampling does not enable texture mipmaps in the editor importer.
                resource = f"{GODOT_PATH}/textures/{path.name}"
                (target / "textures" / f"{path.name}.import").write_text(
                    f'[remap]\nimporter="texture"\ntype="CompressedTexture2D"\n\n[deps]\n'
                    f'source_file="{resource}"\n\n[params]\nmipmaps/generate=true\n',
                    encoding="utf-8",
                )

    manifest = {
        "models": model_entries, "rides": rides, "lights": lights, "slots": slots,
        "textures": copied, "atlas": ATLAS,
    }
    (target / "layout.json").write_text(json.dumps(manifest, separators=(",", ":")), encoding="utf-8")


def install(project, godot, unreal, source, generic):
    target = project / GODOT_PATH.removeprefix("res://")
    if target.exists():
        raise ValueError(f"{target.relative_to(project)} already exists. Move it aside to reinstall.")
    scratch_root = project / "local_assets"
    scratch_root.mkdir(exist_ok=True)
    target.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix="horror-carnival-", dir=scratch_root) as scratch:
        staging = Path(scratch)
        (staging / ".gdignore").touch()
        folder = staging / target.name
        folder.mkdir()
        prepare(unreal, source, generic, folder)
        folder.rename(target)
        try:
            common = [godot, "--headless", "--path", str(project), "--log-file", str(staging / "godot.log")]
            subprocess.run([*common, "--editor", "--import"], check=True)
            subprocess.run([*common, "--script", "res://tools/build_horror_carnival.gd"], check=True)
        except (OSError, subprocess.CalledProcessError):
            shutil.rmtree(target)
            raise
        (target / "layout.json").unlink()
        shutil.rmtree(target / "Models")
    print(f"Installed {target.relative_to(project) / 'Demo.scn'}.", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("unreal", type=Path, help="Root of the licensed Carnival Unreal 5.3 project")
    parser.add_argument("source", type=Path, help="Root of the Carnival Source v4 pack")
    parser.add_argument("generic", type=Path, help="Root of Synty's Generic source folder")
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN"), help="Godot 4.8 executable")
    args = parser.parse_args()
    if not args.godot:
        parser.error("Set GODOT_BIN or pass --godot.")
    project = Path(__file__).resolve().parents[1]
    try:
        install(project, args.godot, args.unreal, args.source, args.generic)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))


if __name__ == "__main__":
    main()
