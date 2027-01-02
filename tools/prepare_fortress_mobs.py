#!/usr/bin/env python3
import argparse
import json
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile


ACTORS = {
    "dark_horror": 1,
    "dre_vanul": 2,
    "wererat": 2,
    "orc_fighter": 2,
    "skeleton": 2,
    "skeleton_archer": 3,
}
EQUIPMENT = {
    "wererat": ("dirk_m00_wp", "dirk_t00_wp"),
    "orc_fighter": ("long_sword_m00_wp", "long_sword_t00_wp"),
    "skeleton": ("dagger_m00_wp", "Skeleton_sword_t00_wp"),
    "skeleton_archer": ("long_bow_m00_wp", "long_bow_t00_wp"),
}
CLIPS = {"wait": "idle", "walk": "walk", "run": "run", "atk01": "attack", "death": "death"}
LOCAL_ART = Path(__file__).resolve().parents[1] / "local_assets" / "lineage_mobs"
CHUNK_HEADER = struct.Struct("<20sIII")
ANIMATION_INFO = struct.Struct("<64s64s4i3f3i")
KEY = struct.Struct("<8f")


def name(raw):
    return raw.split(b"\0", 1)[0].decode("ascii")


def read_actorx(path):
    chunks = {}
    with path.open("rb") as stream:
        while header := stream.read(CHUNK_HEADER.size):
            label, _, stride, count = CHUNK_HEADER.unpack(header)
            data = stream.read(stride * count)
            if len(data) != stride * count:
                raise ValueError(f"Truncated ActorX chunk in {path.name}")
            chunks[name(label)] = stride, count, data
    return chunks


def add_animations(gltf, binary, animation_file):
    chunks = read_actorx(animation_file)
    bone_stride, bone_count, bone_data = chunks["BONENAMES"]
    _, _, info = chunks["ANIMINFO"]
    stride, key_count, keys = chunks["ANIMKEYS"]
    if stride != KEY.size or bone_stride < 64 or len(info) % ANIMATION_INFO.size:
        raise ValueError("Unexpected ActorX record size")
    joint_nodes = gltf["skins"][0]["joints"]
    by_name = {gltf["nodes"][index]["name"].casefold(): index for index in joint_nodes}

    def accessor(values, width):
        offset = len(binary)
        binary.extend(struct.pack(f"<{len(values)}f", *values))
        view = len(gltf["bufferViews"])
        gltf["bufferViews"].append(
            {"buffer": 0, "byteOffset": offset, "byteLength": len(values) * 4}
        )
        entry = {"bufferView": view, "componentType": 5126, "count": len(values) // width,
                 "type": {1: "SCALAR", 3: "VEC3", 4: "VEC4"}[width]}
        if width == 1:
            entry.update(min=[values[0]], max=[values[-1]])
        gltf["accessors"].append(entry)
        return len(gltf["accessors"]) - 1

    animations = []
    for row in ANIMATION_INFO.iter_unpack(info):
        clip = CLIPS.get(name(row[0]).casefold())
        if not clip:
            continue
        rate, first_frame, frames = row[8], row[10], row[11]
        if row[2] != bone_count or rate <= 0 or frames < 2:
            raise ValueError(f"Invalid frame table for {clip}")
        if first_frame < 0 or (first_frame + frames) * bone_count > key_count:
            raise ValueError(f"Invalid frame range for {clip}")
        time = accessor([frame / rate for frame in range(frames)], 1)
        animation = {"name": clip, "samplers": [], "channels": []}
        for bone in range(bone_count):
            joint = name(bone_data[bone * bone_stride:bone * bone_stride + 64]).casefold()
            if joint not in by_name:
                continue
            node_index = by_name[joint]
            root = node_index == joint_nodes[0]
            rest = gltf["nodes"][node_index].get("translation", [0.0, 0.0, 0.0])
            positions, rotations = [], []
            for frame in range(first_frame, first_frame + frames):
                px, py, pz, qx, qy, qz, qw, _ = KEY.unpack_from(
                    keys, (frame * bone_count + bone) * stride
                )
                positions.extend((rest[0] if root else px * 0.01,
                                  pz * 0.01, rest[2] if root else -py * 0.01))
                rotation = (-qx, -qz, qy, -qw) if root else (qx, qz, -qy, -qw)
                if rotations and sum(a * b for a, b in zip(rotations[-4:], rotation)) < 0:
                    rotation = tuple(-value for value in rotation)
                rotations.extend(rotation)
            for path, values, width in (("translation", positions, 3), ("rotation", rotations, 4)):
                animation["channels"].append({
                    "sampler": len(animation["samplers"]),
                    "target": {"node": node_index, "path": path},
                })
                animation["samplers"].append({"input": time, "output": accessor(values, width)})
        if not animation["channels"]:
            raise ValueError(f"No animation joints matched for {clip}")
        animations.append(animation)
    if {animation["name"] for animation in animations} != set(CLIPS.values()):
        raise ValueError(f"Missing gameplay clips in {animation_file.name}")
    gltf["animations"] = animations


def prepare_actor(export, source, output, actor, skin_count):
    mesh = f"{actor}_m00"
    animation = f"{actor}_anim"
    export("LineageMonsters", mesh, "-gltf")
    export("LineageMonsters", animation, "-psk")
    package = source / "LineageMonsters"
    mesh_file = package / "SkeletalMesh" / f"{mesh}.gltf"
    gltf = json.loads(mesh_file.read_text())
    binary = bytearray((mesh_file.parent / gltf["buffers"][0]["uri"]).read_bytes())
    add_animations(gltf, binary, package / "MeshAnimation" / f"{animation}.psa")
    if len(gltf["materials"]) != skin_count:
        raise ValueError(f"Unexpected material slot count for {actor}")
    folder = output / actor
    folder.mkdir()
    gltf["images"] = []
    gltf["textures"] = []
    for index, material in enumerate(gltf["materials"]):
        skin = f"{actor}_t{index:02d}"
        if actor == "dark_horror":
            skin += "_ori"
        export("LineageMonstersTex", skin, "-png")
        texture = f"{skin}.png"
        shutil.copyfile(source / "LineageMonstersTex" / "Texture" / texture, folder / texture)
        gltf["images"].append({"uri": texture})
        gltf["textures"].append({"source": index})
        material["pbrMetallicRoughness"] = {
            "baseColorTexture": {"index": index}, "metallicFactor": 0.0, "roughnessFactor": 0.85,
        }
        material["alphaMode"] = "MASK"
        material["alphaCutoff"] = 0.4
    gltf["buffers"][0] = {"uri": "model.bin", "byteLength": len(binary)}
    (folder / "model.bin").write_bytes(binary)
    (folder / "model.gltf").write_text(json.dumps(gltf))
    if actor in EQUIPMENT:
        prepare_equipment(export, source, folder, *EQUIPMENT[actor])


def prepare_equipment(export, source, folder, mesh, skin):
    export("LineageWeapons", mesh, "-gltf")
    export("LineageWeaponsTex", skin, "-png")
    mesh_file = source / "LineageWeapons" / "SkeletalMesh" / f"{mesh}.gltf"
    gltf = json.loads(mesh_file.read_text())
    texture = f"{skin}.png"
    shutil.copyfile(source / "LineageWeaponsTex" / "Texture" / texture, folder / texture)
    gltf["images"] = [{"uri": texture}]
    gltf["textures"] = [{"source": 0}]
    for material in gltf["materials"]:
        material["pbrMetallicRoughness"] = {
            "baseColorTexture": {"index": 0}, "metallicFactor": 0.0, "roughnessFactor": 0.85,
        }
    shutil.copyfile(mesh_file.parent / gltf["buffers"][0]["uri"], folder / "equipment.bin")
    gltf["buffers"][0]["uri"] = "equipment.bin"
    (folder / "equipment.gltf").write_text(json.dumps(gltf))


def main():
    parser = argparse.ArgumentParser(description="Prepare local High Five fortress mob art with UE Viewer.")
    parser.add_argument("client", type=Path)
    parser.add_argument("--umodel", type=Path, required=True)
    parser.add_argument("--wine", action="store_true", help="Run a Windows UE Viewer build under Wine on Linux.")
    args = parser.parse_args()
    client = args.client.resolve()
    viewer = args.umodel.resolve()
    if not (client / "Animations/LineageMonsters.ukx").is_file() or not viewer.is_file():
        parser.error("Provide the High Five client directory and the UE Viewer executable.")

    with tempfile.TemporaryDirectory(prefix="dhgp2-fortress-mobs-") as directory:
        work = Path(directory)
        source = work / "export"
        output = work / "prepared"
        output.mkdir()

        def viewer_path(path):
            return "Z:" + str(path).replace("/", "\\") if args.wine else str(path)

        def export(package, resource, mode):
            command = ["wine", str(viewer)] if args.wine else [str(viewer)]
            command += ["-export", mode, f"-path={viewer_path(client)}", f"-out={viewer_path(source)}",
                        package, resource]
            log = work / f"{resource}.log"
            with log.open("w") as output_log:
                result = subprocess.run(command, cwd=work, stdout=output_log, stderr=subprocess.STDOUT,
                                        timeout=90)
            if result.returncode:
                raise RuntimeError(f"UE Viewer failed on {resource}\n{log.read_text(errors='replace')}")

        for actor, skin_count in ACTORS.items():
            prepare_actor(export, source, output, actor, skin_count)
            print(f"Prepared {actor}", flush=True)
        shutil.copytree(output, LOCAL_ART, dirs_exist_ok=True)


if __name__ == "__main__":
    main()
