#!/usr/bin/env python3
"""Import the Synty Swamp Marshland UE 5.3 v1.8.3 demo using the Source v4 FBX pack."""

import argparse
from array import array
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
import zlib


MAP_PATH = Path("Content/Biomes/PNB_Swamp/Maps/Demo.umap")
GODOT_PATH = "res://Assets/Synty/PolygonSwampMarshland"
TERRAIN_TEXTURES = {
    "mud": "Mud_Texture_01.png",
    "grass": "Grass_Swamp_Texture_01.png",
    "moss": "Moss_Swamp_Texture_01.png",
    "rock": "Rock_Swamp_Texture_01.png",
    "mud_debris": "Mud_Debris_Texture_01.png",
    "mud_rocks": "Mud_Rocks_Texture_01.png",
    "bones": "Bones_Texture_01.png",
    "dense_bones": "Bones_Dense_Texture_01.png",
    "mud_normal": "Mud_Normals_01.png",
    "grass_normal": "Ground_Normals_Swamp_01.png",
    "debris_normal": "Mud_Debris_Normals_01.png",
}
SAMPLES_PER_TILE = 256
SAMPLE_STEP = 5
PAINT_STEP = 2
PAINT_TEXTURES = ("terrain_paint_0.png", "terrain_paint_1.png")
# Base and Grass_Swamp use the same source material. Keep their combined weight implicit.
PAINT_LAYERS = ("Moss_Swamp", "Rock_Swamp", "Mud_Debris", "Mud_Rock", "Bones", "Bones_Dense", "Mud")

# Unreal ships these as separate meshes. The source pack includes them in the
# corresponding tree FBX, under their own LOD groups.
SHARED_MODELS = {
    "SM_Bld_Outhouse_01_Door_01": "SM_Bld_Outhouse_01",
    "SM_Bld_SwampShack_01_Door_01": "SM_Bld_Shack_Swamp_01",
    "SM_Prop_Sewerpipe_End_01_Slime": "SM_Prop_Sewerpipe_End_01",
    "SM_Env_Tree_Swamp_01_ALT_MOSS": "SM_Env_Tree_Swamp_01_ALT",
    "SM_Env_Tree_Swamp_02_Moss": "SM_Env_Tree_Swamp_02",
    "SM_Env_Tree_Swamp_03_MOSS": "SM_Env_Tree_Swamp_03",
    **{f"SM_Env_Swamp_Tree_Root_{n:02}": f"Swamp_Tree_Root_{n:02}" for n in range(1, 6)},
}


class Demo:
    """Read the tables and tagged properties used by this uncooked UE 5.3 map."""

    def __init__(self, path, expected_package="/Game/Biomes/PNB_Swamp/Maps/Demo"):
        self.data = path.read_bytes()
        signature, legacy, _, ue4, ue5 = struct.unpack_from("<Iiiii", self.data)
        if (signature, legacy, ue4, ue5) != (0x9E2A83C1, -8, 522, 1009):
            raise ValueError("Expected an uncooked Unreal 5.3 map.")

        summary = 28 + self.integer(24) * 20
        header_size = self.integer(summary)
        package, offset = self.string(summary + 4)
        if package != expected_package:
            raise ValueError(f"Unexpected Unreal map package {package}.")
        name_count, name_offset = struct.unpack_from("<ii", self.data, offset + 4)
        _, offset = self.string(offset + 20)  # Localization ID.
        export_count, export_offset, import_count, import_offset = struct.unpack_from(
            "<iiii", self.data, offset + 8
        )
        self.names = []
        for _ in range(name_count):
            name, name_offset = self.string(name_offset)
            self.names.append(name)
            name_offset += 4  # Serialized name hashes.
        self.imports = [self.name(import_offset + 40 * index + 20) for index in range(import_count)]
        self.exports = []
        for index in range(export_count):
            start = export_offset + 96 * index
            size, position = struct.unpack_from("<qq", self.data, start + 28)
            self.exports.append((self.integer(start), self.name(start + 16), position, size))
        self.bulk_start = max(position + size for _, _, position, size in self.exports)
        if not 0 < header_size < self.bulk_start < len(self.data):
            raise ValueError("The Unreal demo package is incomplete.")
        self._properties = {}

    def integer(self, offset):
        return struct.unpack_from("<i", self.data, offset)[0]

    def string(self, offset):
        length = self.integer(offset)
        if length < 0:
            end = offset + 4 - length * 2
            return self.data[offset + 4:end - 2].decode("utf-16-le"), end
        end = offset + 4 + length
        return (self.data[offset + 4:end - 1].decode("utf-8") if length else ""), end

    def name(self, offset):
        index, number = struct.unpack_from("<ii", self.data, offset)
        name = self.names[index]
        return f"{name}_{number - 1}" if number else name

    def object_name(self, index):
        if index > 0:
            return self.exports[index - 1][1]
        return self.imports[-index - 1] if index < 0 else ""

    def objects(self, class_name):
        for index, (class_index, _, _, _) in enumerate(self.exports, 1):
            if self.object_name(class_index) == class_name:
                yield index

    def properties(self, index):
        if index in self._properties:
            return self._properties[index]
        _, object_name, offset, size = self.exports[index - 1]
        limit = offset + size
        properties = {}
        while offset + 8 <= limit:
            name = self.name(offset)
            if name == "None":
                self._properties[index] = properties
                return properties
            kind = self.name(offset + 8)
            length = self.integer(offset + 16)
            offset += 24
            if kind == "StructProperty":
                offset += 24
            elif kind in {"ArrayProperty", "ByteProperty", "EnumProperty", "SetProperty"}:
                offset += 8
            elif kind == "MapProperty":
                offset += 16
            elif kind == "BoolProperty":
                offset += 1
            has_guid = self.data[offset]
            if has_guid not in (0, 1):
                break
            offset += 1 + 16 * has_guid
            properties[name] = offset
            offset += length
        raise ValueError(f"Could not read Unreal properties for {object_name}.")

    def transform(self, index):
        properties = self.properties(index)
        vectors = []
        for key, default in (("RelativeLocation", (0.0, 0.0, 0.0)),
                             ("RelativeRotation", (0.0, 0.0, 0.0)),
                             ("RelativeScale3D", (1.0, 1.0, 1.0))):
            offset = properties.get(key)
            vectors.append(struct.unpack_from("<3d", self.data, offset) if offset else default)
        return vectors

    def terrain(self, target, textures):
        landscape, = self.objects("Landscape")
        root = self.integer(self.properties(landscape)["RootComponent"])
        tiles = list(self.objects("LandscapeHeightfieldCollisionComponent"))
        vertices = SAMPLES_PER_TILE * SAMPLES_PER_TILE
        bulk_end = self.bulk_start + len(tiles) * vertices * 3
        if not tiles or self.data[bulk_end:bulk_end + 4] != self.data[:4]:
            raise ValueError("Could not locate the demo's original terrain height and layer data.")

        # Keep the walkable geometry on the existing sample grid. The material
        # mask uses the denser source samples independently of the mesh.
        tile_props = [self.properties(tile) for tile in tiles]
        grid = [
            [self.integer(props[key]) if key in props else 0 for key in ("SectionBaseX", "SectionBaseY")]
            for props in tile_props
        ]
        origin = [min(axis) for axis in zip(*grid)]
        width, height = [max(axis) - min(axis) + SAMPLES_PER_TILE for axis in zip(*grid)]
        paint = bytearray(width * height)
        with target.open("wb") as output:
            for index, (properties, center) in enumerate(zip(tile_props, grid)):
                if self.integer(properties["CollisionSizeQuads"]) != SAMPLES_PER_TILE - 1:
                    raise ValueError("Unexpected landscape tile size.")
                layers_at = properties["ComponentLayerInfos"]
                layer_map = bytearray(256)
                for layer in range(self.integer(layers_at)):
                    name = self.object_name(self.integer(layers_at + 4 + layer * 4))
                    name = name.removesuffix("_LayerInfo")
                    if name in PAINT_LAYERS:
                        layer_map[layer] = PAINT_LAYERS.index(name) + 1
                base = self.bulk_start + index * vertices * 3
                source = self.data[base + vertices * 2:base + vertices * 3].translate(layer_map)
                start = (center[1] - origin[1]) * width + center[0] - origin[0]
                for y in range(SAMPLES_PER_TILE):
                    row = y * SAMPLES_PER_TILE
                    dst = start + y * width
                    paint[dst:dst + SAMPLES_PER_TILE] = source[row:row + SAMPLES_PER_TILE]
                for y in range(0, SAMPLES_PER_TILE, SAMPLE_STEP):
                    for x in range(0, SAMPLES_PER_TILE, SAMPLE_STEP):
                        vertex = y * SAMPLES_PER_TILE + x
                        output.write(self.data[base + vertex * 2:base + vertex * 2 + 2])
        paint_size = write_paint_textures(paint, width, height, textures)
        return {
            "grid": grid, "transform": self.transform(root),
            "tile_size": SAMPLES_PER_TILE - 1, "step": SAMPLE_STEP,
            "paint_origin": origin, "paint_size": paint_size, "paint_step": PAINT_STEP,
        }

    def models(self):
        models = defaultdict(list)
        for index in self.objects("StaticMeshComponent"):
            properties = self.properties(index)
            if "StaticMesh" not in properties:
                continue
            model = self.object_name(self.integer(properties["StaticMesh"]))
            chain = []
            parent = index
            while parent > 0:
                chain.append(self.transform(parent))
                attach = self.properties(parent).get("AttachParent")
                parent = self.integer(attach) if attach else 0
            models[model].append(chain[::-1])
        return models


def write_paint_textures(paint, source_width, source_height, textures):
    width = (source_width + PAINT_STEP - 1) // PAINT_STEP
    height = (source_height + PAINT_STEP - 1) // PAINT_STEP
    # Count each layer in a 2 by 2 source patch. Pack the counters into separate
    # bytes so each texel can store independent weights for all seven layers.
    layer_flags = (0, *(1 << (8 * layer) for layer in range(len(PAINT_LAYERS))))
    weights = bytes((0, 64, 128, 191, 255)) + bytes(251)
    compressors = [zlib.compressobj() for _ in PAINT_TEXTURES]
    streams = [bytearray() for _ in PAINT_TEXTURES]
    for y in range(0, source_height, PAINT_STEP):
        top = y * source_width
        bottom = min(y + 1, source_height - 1) * source_width
        counts = array("Q")
        for x in range(0, source_width, PAINT_STEP):
            right = min(x + 1, source_width - 1)
            counts.append(layer_flags[paint[top + x]] + layer_flags[paint[top + right]]
                          + layer_flags[paint[bottom + x]] + layer_flags[paint[bottom + right]])
        if sys.byteorder != "little":
            counts.byteswap()
        samples = counts.tobytes().translate(weights)
        for plane, compressor in enumerate(compressors):
            row = bytearray(1 + width * 4)  # PNG filter byte followed by RGBA.
            for channel in range(4):
                row[1 + channel::4] = samples[plane * 4 + channel::8]
            streams[plane].extend(compressor.compress(row))

    def chunk(name, data):
        crc = zlib.crc32(data, zlib.crc32(name))
        return struct.pack(">I", len(data)) + name + data + struct.pack(">I", crc)

    header = chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
    for name, compressor, stream in zip(PAINT_TEXTURES, compressors, streams):
        stream.extend(compressor.flush())
        (textures / name).write_bytes(b"\x89PNG\r\n\x1a\n" + header + chunk(b"IDAT", stream) + chunk(b"IEND", b""))
    return [width, height]


def material_slots(source):
    meshes = {}
    for line in source.read_text(encoding="utf-8-sig").splitlines():
        value = line.strip()
        if value.startswith("Mesh Name: "):
            mesh = value.split(": ", 1)[1].casefold()
            meshes.setdefault(mesh, [])
        elif value.startswith("Slot: "):
            slot = {}
            meshes[mesh].append(slot)
        elif match := re.match(r"(Albedo|_Leaf_Texture|_Trunk_Texture): (.+?\.(?:png|tga))\b", value):
            slot[match[1]] = match[2]
    return meshes


def copy_model(mesh, target, godot_path=GODOT_PATH):
    data = bytearray(mesh.read_bytes())
    # Hide the original exporter image nodes from Godot's FBX reader. Use
    # equal-length names to preserve the binary offsets and leave geometry and
    # material slots intact. Godot uses the pack's shipped material list instead.
    if data.startswith(b"Kaydara FBX Binary  \0"):
        version = struct.unpack_from("<I", data, 23)[0]
        node = struct.Struct("<QQQB" if version >= 7500 else "<IIIB")

        def records(start):
            while True:
                end, _, _, length = node.unpack_from(data, start)
                if end == 0:
                    return
                name = start + node.size
                yield name, bytes(data[name:name + length])
                start = end

        for offset, name in records(27):
            if name == b"Objects":
                for child, kind in records(offset + len(name)):
                    if kind == b"Texture":
                        data[child:child + len(kind)] = b"UnusedT"
                    elif kind == b"Video":
                        data[child:child + len(kind)] = b"SkipV"
                break
    elif not data.startswith(b"; FBX "):
        raise ValueError(f"Expected a source FBX for {mesh.name}.")
    (target / mesh.name).write_bytes(data)
    # Use the shipped material list and source textures. The FBXs refer to
    # older authoring textures that are unrelated to the shipped atlas names.
    resource = f"{godot_path}/Models/{mesh.name}"
    (target / f"{mesh.name}.import").write_text(
        f'[remap]\nimporter="scene"\ntype="PackedScene"\n\n[deps]\nsource_file="{resource}"\n'
        '[params]\nfbx/importer=0\nfbx/embedded_image_handling=0\nanimation/import=false\nmeshes/light_baking=0\n',
        encoding="utf-8",
    )


def import_terrain_texture(target, name, paint=False):
    resource = f"{GODOT_PATH}/textures/{name}"
    params = 'process/fix_alpha_border=false\n' if paint else ""
    (target / "textures" / f"{name}.import").write_text(
        f'[remap]\nimporter="texture"\ntype="CompressedTexture2D"\n\n[deps]\n'
        f'source_file="{resource}"\n\n[params]\nmipmaps/generate=true\n{params}',
        encoding="utf-8",
    )


def prepare_inputs(demo, source, target):
    source_meshes = {path.stem.casefold(): path for path in (source / "FBX").glob("*.fbx")}
    source_textures = {path.name.casefold(): path for path in (source / "Textures").rglob("*")
                       if path.suffix.lower() in {".png", ".tga"}}
    slots = material_slots(source / "MaterialList_PNB_Swamp_Marshland.txt")

    (target / "Models").mkdir()
    (target / "textures").mkdir()
    models = {}
    missing = []
    for name, transforms in sorted(demo.models().items()):
        filename = SHARED_MODELS.get(name, name)
        mesh = source_meshes.get(filename.casefold())
        if mesh is None:
            missing.append(name)
            continue
        if not (target / "Models" / mesh.name).exists():
            copy_model(mesh, target / "Models")
        models[name] = {"file": mesh.name, "transforms": transforms}
    if missing:
        print("Meshes absent from the source pack: " + ", ".join(missing), flush=True)

    textures = {name for surfaces in slots.values() for surface in surfaces for name in surface.values()}
    required = set(TERRAIN_TEXTURES.values())
    missing_textures = sorted(name for name in required if name.casefold() not in source_textures)
    if missing_textures:
        raise ValueError("Missing Swamp Marshland terrain textures: " + ", ".join(missing_textures))
    textures.update(required | {"WaterNormals_01.png"})
    textures = {name: source_textures[name.casefold()] for name in textures
                if name.casefold() in source_textures}
    for name, path in textures.items():
        shutil.copy2(path, target / "textures" / name)
        if name in required:
            # The texture importer does not infer mipmaps from a custom shader.
            import_terrain_texture(target, name)

    terrain = demo.terrain(target / "terrain.bin", target / "textures")
    for name in PAINT_TEXTURES:
        import_terrain_texture(target, name, paint=True)
    manifest = {"terrain": terrain, "models": models, "slots": slots,
                "textures": sorted([*textures, *PAINT_TEXTURES]),
                "terrain_textures": TERRAIN_TEXTURES, "paint_textures": PAINT_TEXTURES}
    (target / "layout.json").write_text(json.dumps(manifest, separators=(",", ":")), encoding="utf-8")


def install(project, godot, unreal, source):
    target = project / GODOT_PATH.removeprefix("res://")
    if target.exists():
        raise ValueError(f"{target.relative_to(project)} already exists. Move it aside to reinstall.")
    target.parent.mkdir(parents=True, exist_ok=True)
    # Stage outside Godot's scan so it only imports the assets at their final paths.
    with TemporaryDirectory(prefix="swamp-marshland-", dir=project / "local_assets") as scratch:
        staging = Path(scratch)
        (staging / ".gdignore").touch()
        folder = staging / target.name
        folder.mkdir()
        prepare_inputs(Demo(unreal / MAP_PATH), source, folder)
        folder.rename(target)
        try:
            common = [godot, "--headless", "--path", str(project), "--log-file", str(staging / "godot.log")]
            subprocess.run([*common, "--editor", "--import"], check=True)
            subprocess.run([*common, "--script", "res://tools/build_swamp_marshland.gd"], check=True)
        except (OSError, subprocess.CalledProcessError):
            shutil.rmtree(target)
            raise
        for name in ("layout.json", "terrain.bin"):
            (target / name).unlink()
        # Demo.scn embeds the converted meshes and only needs the shipped textures.
        shutil.rmtree(target / "Models")
    print(f"Installed {target.relative_to(project) / 'Demo.scn'}.", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("unreal", type=Path, help="Root of the licensed Unreal 5.3 v1.8.3 pack")
    parser.add_argument("source", type=Path, help="Root of the licensed Source v4 pack")
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN"), help="Godot 4.8 executable")
    args = parser.parse_args()
    if not args.godot:
        parser.error("Set GODOT_BIN or pass --godot.")
    project = Path(__file__).resolve().parents[1]
    (project / "local_assets").mkdir(exist_ok=True)
    try:
        install(project, args.godot, args.unreal, args.source)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))


if __name__ == "__main__":
    main()
