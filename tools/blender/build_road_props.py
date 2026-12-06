"""Convert selected SimpleDungeon FBX pieces into STEALBOUND GLB props.

Provenance: SimpleDungeon v.1.0 by Ascaron50, obtained from the official
Godot Asset Store (https://store.godotengine.org/asset/ascaron50/simpledungeon/),
where it is listed under the MIT License. The downloaded zip contains no
separate licence file; see assets/simple_dungeon/LICENSE.txt in this repo.

The source zip is deliberately not vendored. Point this script at an
extracted copy when regenerating:

  blender -b --python tools/blender/build_road_props.py -- /path/to/SimpleDungeon

Only the pieces that fit STEALBOUND's night-ruin direction are converted:
wall variants, the arched doorway, a square pillar and the torch. Floor
tiles, barrels and crates were rejected as too flat / mundane / bright.
Geometry is normalised (centred on X/Y, base at Z=0 in Blender space) and
materials are renamed to the MeshKit prefixes (Stone / StoneDark / Metal /
Leather / Glow) so the game can re-skin them with its baked PBR sets.
"""

import os
import sys

import bpy
from mathutils import Vector

PIECES = {
    "Wall01.fbx": "road_wall_a",
    "Wall02.fbx": "road_wall_b",
    "Wall03.fbx": "road_wall_c",
    "Doorway01.fbx": "road_doorway",
    "Pillar01.fbx": "road_pillar",
    "Torch.fbx": "road_torch",
}

MATERIAL_RENAMES = {
    "Gray": "StoneDark",
    "LightGray": "Stone",
    "RedGray": "Stone",
    "Brown": "Leather",
    "Metal": "Metal",
    "Flame": "Glow",
}


def source_dir() -> str:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if not argv:
        raise SystemExit("usage: build_road_props.py -- /path/to/extracted/SimpleDungeon")
    return argv[0]


def convert(src: str, out_path: str) -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=src)
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    if len(meshes) != 1:
        raise SystemExit(f"{src}: expected one mesh, got {len(meshes)}")
    obj = meshes[0]

    # Bake the FBX import transform into the mesh, then normalise the
    # origin: centred horizontally, standing on z=0.
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    verts = [obj.matrix_world @ v.co for v in obj.data.vertices]
    mn = Vector((min(v.x for v in verts), min(v.y for v in verts), min(v.z for v in verts)))
    mx = Vector((max(v.x for v in verts), max(v.y for v in verts), max(v.z for v in verts)))
    center = (mn + mx) * 0.5
    obj.location += Vector((-center.x, -center.y, -mn.z))
    bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)

    for mat in obj.data.materials:
        if mat is None:
            continue
        base = mat.name.split(".")[0]
        if base in MATERIAL_RENAMES:
            mat.name = MATERIAL_RENAMES[base]

    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        use_selection=True,
        export_apply=True,
    )
    dims = mx - mn
    print(f"wrote {out_path} dims=({dims.x:.2f}, {dims.y:.2f}, {dims.z:.2f})")


def main() -> None:
    src_dir = source_dir()
    repo = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
    for fbx, name in PIECES.items():
        convert(os.path.join(src_dir, fbx), os.path.join(repo, "models", name + ".glb"))


if __name__ == "__main__":
    main()
