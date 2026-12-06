# STEALBOUND enemy model builder.
#
# Builds every enemy model headlessly and exports one .glb per enemy
# into assets-adjacent models/ folder:
#   blender --background --python tools/blender/build_enemies.py
#
# Contract with the Godot side (scripts/boss.gd, scripts/mob.gd):
# - Each .glb root holds part nodes named Body / Head / ArmR / ArmL /
#   Base. A part node's origin is the rig pivot the game animates, and
#   its geometry is authored relative to that pivot. The game reparents
#   each part under the matching pivot node and zeroes its transform.
# - Authoring space is Blender Z-up, character facing +Y. glTF export
#   converts that to Godot Y-up facing -Z, which is how the rigs are
#   built in code.
# - Boss rig pivots (rig space, metres): Body (0, 0, 1.00),
#   Head (0, 0, 3.25), ArmR (+1.33, 0, 2.75), ArmL (-1.33, 0, 2.75),
#   Base (0, 0, 0). Mob pivots: Body (0,0,0), ArmR (-0.74, 0, 1.55),
#   ArmL (+0.74, 0, 1.55). (Blender coords: x, depth, height.)
# - Mesh materials are named Stone / StoneDark / Metal / Core / Eye /
#   Glow / Hot. The game maps those names onto its own spec-tinted
#   materials (body colour, trim, emissive core, red-hot metal...),
#   so Blender colours here are only placeholders for previewing.
# - The chest core must be a single mesh object named "CoreMesh" so
#   the game can find it (steal-light origin + pulse scaling).
# - Boss cores are shuttered by two armour plates named "CoreCoverL"
#   / "CoreCoverR" (origins on their outer hinge edges). The game
#   swings them open when the steal conditions are met.
#
# Poly budget (web verification build on phones): bosses ~10-30k
# tris, mobs ~1-3k tris. Counts are printed per model.
#
# v6 (boss visual overhaul): Ignis is a smelter-ruin colossus --
# furnace door with glowing slits, red-hot (Hot) armour plates,
# chimney stacks, a massive upper body. Volt is a slim storm knight
# whose silhouette is built around his lightning spear (ArmR), with
# electric-arc glow inlays and a kite shield on the left arm.

import bpy
import math
import os
import random
import sys
from mathutils import Vector

OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "models")
OUT_DIR = os.path.normpath(OUT_DIR)

PLACEHOLDER = {
    "Stone": (0.33, 0.31, 0.39, 1.0),
    "StoneDark": (0.21, 0.20, 0.26, 1.0),
    "Metal": (0.24, 0.25, 0.32, 1.0),
    "Core": (1.0, 0.35, 0.03, 1.0),
    "Eye": (1.0, 0.25, 0.02, 1.0),
    "Glow": (1.0, 0.45, 0.08, 1.0),
    "Hot": (0.35, 0.08, 0.02, 1.0),
    "Cloth": (0.09, 0.10, 0.16, 1.0),
    "Leather": (0.18, 0.12, 0.07, 1.0),
}


def reset_scene(seed):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    random.seed(seed)
    for name, rgba in PLACEHOLDER.items():
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        bsdf = mat.node_tree.nodes["Principled BSDF"]
        bsdf.inputs["Base Color"].default_value = rgba
        bsdf.inputs["Roughness"].default_value = 0.85


def mat(name):
    return bpy.data.materials[name]


def _finish(obj, material, bevel=0.0, flat=False):
    if material is not None:
        obj.data.materials.append(material)
    if bevel > 0.0:
        mod = obj.modifiers.new("bev", "BEVEL")
        mod.width = bevel
        mod.segments = 2
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=mod.name)
    if flat:
        for p in obj.data.polygons:
            p.use_smooth = False
    return obj


def box(name, loc, size, material, rot=(0.0, 0.0, 0.0), bevel=0.02):
    bpy.ops.mesh.primitive_cube_add(location=loc)
    obj = bpy.context.active_object
    obj.name = name
    obj.dimensions = size
    obj.rotation_euler = rot
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return _finish(obj, material, bevel=bevel)


def cone(name, loc, r1, r2, depth, material, verts=10, rot=(0.0, 0.0, 0.0), scale=None):
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r1, radius2=r2,
                                    depth=depth, location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    if scale is not None:
        obj.scale = scale
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return _finish(obj, material, flat=True)


def cyl(name, loc, r1, r2, depth, material, verts=12, rot=(0.0, 0.0, 0.0)):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r1, depth=depth,
                                        location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    if abs(r2 - r1) > 1e-6:  # taper by scaling the top ring
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        top = max(v.co.z for v in obj.data.vertices)
        for v in obj.data.vertices:
            if v.co.z > top - 1e-4:
                v.co.x *= r2 / r1
                v.co.y *= r2 / r1
    return _finish(obj, material, flat=True)


def torus(name, loc, major, minor, material, rot=(0.0, 0.0, 0.0), seg=36, seg2=10):
    bpy.ops.mesh.primitive_torus_add(major_radius=major, minor_radius=minor,
                                     major_segments=seg, minor_segments=seg2,
                                     location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    return _finish(obj, material)


def rock(name, loc, scale, material, detail=2, jitter=0.16, squash=1.0):
    """A jittered icosphere: the basic 'chunk of rock' of this world."""
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=detail, radius=1.0, location=loc)
    obj = bpy.context.active_object
    obj.name = name
    for v in obj.data.vertices:
        n = v.co.normalized()
        f = 1.0 + random.uniform(-jitter, jitter)
        v.co = n * f
    obj.scale = (scale[0], scale[1], scale[2] * squash)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return _finish(obj, material, flat=True)


def sphere(name, loc, r, material, detail=2):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=detail, radius=r, location=loc)
    obj = bpy.context.active_object
    obj.name = name
    return _finish(obj, material)


def set_origin(obj, point):
    """Move a mesh object's origin to `point` (world), geometry stays."""
    bpy.context.scene.cursor.location = point
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    obj.select_set(False)


def make_part(name, loc, children):
    empty = bpy.data.objects.new(name, None)
    empty.location = loc
    bpy.context.collection.objects.link(empty)
    bpy.context.view_layer.update()
    inv = empty.matrix_world.inverted()
    for obj in children:
        obj.parent = empty
        obj.matrix_parent_inverse = inv
    return empty


def rivets(prefix, y, z, xs, r, material):
    return [sphere("%s%d" % (prefix, i), (x, y, z), r, material, detail=1)
            for i, x in enumerate(xs)]


def core_covers(prefix, cy, cz, half_w, thick, height, hinge_x, material):
    """Two shutter plates hiding a chest core, origins on the hinges.
    Each plate carries a raised rib as its child, so the game's hinge
    animation takes the rib along."""
    out = []
    for side, tag in ((1.0, "R"), (-1.0, "L")):
        cx = side * (half_w * 0.5 + 0.01)
        plate = box("CoreCover%s" % tag, (cx, cy, cz),
                    (half_w - 0.02, thick, height), material, bevel=0.015)
        set_origin(plate, (side * hinge_x, cy, cz))
        rib = box("%sRib%s" % (prefix, tag), (cx, cy + thick * 0.5 + 0.02, cz),
                  (half_w * 0.45, 0.045, height * 0.7), material, bevel=0.01)
        bpy.context.view_layer.update()
        rib.parent = plate
        rib.matrix_parent_inverse = plate.matrix_world.inverted()
        out.append(plate)
    return out


def tri_count():
    dg = bpy.context.evaluated_depsgraph_get()
    total = 0
    for obj in bpy.context.scene.objects:
        if obj.type != "MESH":
            continue
        ev = obj.evaluated_get(dg)
        mesh = ev.to_mesh()
        mesh.calc_loop_triangles()
        total += len(mesh.loop_triangles)
        ev.to_mesh_clear()
    return total


def apply_cube_uv(cube_size):
    """World-consistent UV density for the baked PBR sets
    (assets/textures): every mesh gets a cube projection so one
    texture tile spans `cube_size` metres of authoring space,
    whatever primitive the part was built from."""
    for obj in list(bpy.context.scene.objects):
        if obj.type != "MESH":
            continue
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.cube_project(cube_size=cube_size, correct_aspect=False,
                                clip_to_bounds=False, scale_to_bounds=False)
        bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.select_all(action="DESELECT")


def export_glb(filename, uv_size=2.0):
    apply_cube_uv(uv_size)
    path = os.path.join(OUT_DIR, filename)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB",
                              export_apply=True, export_yup=True)
    print("EXPORTED %s  tris=%d" % (path, tri_count()))


# ------------------------------------------------------------------ ignis
# Smelter-ruin colossus: rock fused with furnace iron. A furnace door
# with glowing slits in the belly, red-hot armour plates, chimney
# stacks on the back, and a shuttered core in a furnace-mouth housing.
# Mass is piled into the chest / shoulders / arms; the head is small.

def build_ignis(elite=False):
    reset_scene(1204 if not elite else 1219)
    stone, dark, metal = mat("Stone"), mat("StoneDark"), mat("Metal")
    core_m, eye_m, glow_m = mat("Core"), mat("Eye"), mat("Glow")
    hot_m = mat("Hot")

    # --- Base: slag mound + furnace ring + floating shards.
    base_parts = []
    base_parts.append(rock("SlagMound", (0, 0, 0.34), (1.55, 1.35, 0.55), dark, detail=3, jitter=0.2))
    base_parts.append(cone("BaseCone", (0, 0, 0.62), 0.30, 0.98, 1.25, dark, verts=10))
    base_parts.append(cyl("FurnaceRing", (0, 0, 1.12), 0.66, 0.66, 0.26, metal, verts=20))
    for i in range(6):  # molten slag cracks around the mound's rim
        a = i * (math.tau / 6.0) + 0.3
        base_parts.append(box("SlagCrack%d" % i, (math.cos(a) * 0.72, math.sin(a) * 0.72, 0.88),
                              (0.28, 0.07, 0.10), glow_m, rot=(0, 0, a), bevel=0.01))
    for i, (x, y, z, s) in enumerate([(1.15, 0.3, 0.75, 0.22), (-1.05, -0.45, 0.5, 0.17),
                                      (0.55, -0.95, 0.95, 0.14), (-0.7, 0.85, 0.35, 0.12)]):
        base_parts.append(rock("Shard%d" % i, (x, y, z), (s, s, s * 1.5), dark, detail=2, jitter=0.25))
    base_parts.append(cyl("PipeA", (0.85, -0.55, 0.85), 0.09, 0.09, 0.7, metal, verts=10,
                          rot=(math.radians(24), 0, 0)))
    base_parts.append(cyl("PipeB", (-0.8, -0.6, 0.72), 0.07, 0.07, 0.55, metal, verts=10,
                          rot=(math.radians(-18), 0, math.radians(10))))
    make_part("Base", (0, 0, 0), base_parts)

    # --- Body (pivot z=1.00). Local z here = world z - 1.00.
    body = []
    body.append(rock("Hips", (0, 0, 1.32), (0.80, 0.56, 0.44), dark, detail=3, jitter=0.14))
    body.append(box("WaistBand", (0, 0, 1.06), (1.6, 1.08, 0.3), metal, bevel=0.04))
    body += rivets("WaistRivet", 0.55, 1.06, [-0.63 + i * 0.21 for i in range(7)], 0.045, metal)
    body.append(rock("TorsoLow", (0, 0, 1.66), (1.10, 0.74, 0.58), stone, detail=4, jitter=0.13))
    # Furnace door in the belly: dark plate, three glowing slits, a
    # heat-bleached frame along the top edge.
    body.append(box("FurnaceDoor", (0, 0.62, 1.58), (1.0, 0.14, 0.92), dark, bevel=0.05))
    for i, dz in enumerate((-0.26, 0.0, 0.26)):
        body.append(box("FurnaceSlit%d" % i, (0, 0.70, 1.58 + dz), (0.64, 0.045, 0.10),
                        glow_m, bevel=0.008))
    body.append(box("DoorFrame", (0, 0.66, 2.07), (1.06, 0.07, 0.10), hot_m, bevel=0.01))
    # The chest: one huge rock, armour plates overlapping its face.
    body.append(rock("Chest", (0, 0.02, 2.32), (1.44, 0.84, 0.64), stone, detail=5, jitter=0.12))
    body.append(box("ChestPlateA", (-0.28, 0.80, 2.62), (1.25, 0.16, 0.52), metal,
                    rot=(math.radians(-12), 0, 0.04), bevel=0.045))
    body.append(box("ChestPlateB", (0.32, 0.76, 2.46), (1.0, 0.14, 0.42), dark,
                    rot=(math.radians(-10), 0, -0.05), bevel=0.04))
    # Red-hot plates: the flame core heats the armour from inside.
    body.append(box("HotPlateA", (0.78, 0.74, 2.32), (0.46, 0.07, 0.40), hot_m,
                    rot=(0, 0, 0.18), bevel=0.015))
    body.append(box("HotPlateB", (-0.82, 0.68, 2.14), (0.42, 0.07, 0.36), hot_m,
                    rot=(0, 0, -0.15), bevel=0.015))
    # Core housing: a furnace mouth of riveted iron, bezel ring, the
    # core recessed inside, and two shutters covering it.
    body.append(cyl("CoreHousing", (0, 0.72, 2.24), 0.52, 0.52, 0.62, metal, verts=24,
                    rot=(math.radians(90), 0, 0)))
    for i in range(6):
        a = i * (math.tau / 6.0) + 0.26
        body.append(sphere("HousingBolt%d" % i, (math.cos(a) * 0.47, 1.0, 2.24 + math.sin(a) * 0.47),
                           0.045, dark, detail=1))
    body.append(torus("CoreRing", (0, 1.05, 2.24), 0.50, 0.055, metal,
                      rot=(math.radians(90), 0, 0)))
    core_obj = sphere("CoreMesh", (0, 0.74, 2.24), 0.34, core_m, detail=2)
    set_origin(core_obj, (0, 0.74, 2.24))
    body.append(core_obj)
    body += core_covers("IgnisCover", 1.13, 2.24, 0.42, 0.09, 0.66, 0.43, dark)
    # Thick fire cracks branching across chest and belly.
    crack_spots = [(0.5, 0.86, 2.45, 0.5), (-0.55, 0.84, 2.30, -0.4), (0.25, 0.88, 2.05, 0.9),
                   (-0.30, 0.85, 2.60, 0.2), (0.95, 0.72, 2.35, 1.2), (-1.0, 0.68, 2.20, -1.0),
                   (0.12, 0.80, 1.80, 1.5), (-0.45, 0.74, 1.50, 0.6), (0.62, 0.80, 1.95, -0.8),
                   (-0.15, 0.88, 2.42, 1.1)]
    if elite:
        crack_spots += [(0.7, 0.68, 2.05, -0.7), (-0.5, 0.86, 2.55, 1.1), (0.0, 0.78, 1.62, 0.3),
                        (0.95, 0.5, 2.6, 0.8), (-0.8, 0.62, 1.95, -1.3)]
    for i, (x, y, z, r) in enumerate(crack_spots):
        body.append(box("Crack%d" % i, (x, y, z), (0.10, 0.05, random.uniform(0.38, 0.68)),
                        glow_m, rot=(0, r, random.uniform(-0.3, 0.3)), bevel=0.01))
    # Asymmetric shoulders: left a huge rock slab, right layered iron
    # with a red-hot edge.
    body.append(rock("ShoulderRockL", (1.36, 0, 2.82), (0.62, 0.56, 0.42), stone, detail=4, jitter=0.17))
    body.append(box("ShoulderPlateR", (-1.34, 0, 2.88), (1.02, 0.92, 0.30), metal,
                    rot=(0, 0, -0.16), bevel=0.05))
    body.append(box("ShoulderPlateR2", (-1.40, 0, 3.08), (0.84, 0.74, 0.22), dark,
                    rot=(0, 0, -0.10), bevel=0.04))
    body.append(box("ShoulderHot", (-1.36, 0.44, 3.0), (0.72, 0.07, 0.12), hot_m, bevel=0.01))
    # Chimney stacks on the back, still breathing fire.
    for tag, x, y, z, r, h in (("A", 0.58, -0.60, 3.10, 0.14, 0.75), ("B", -0.38, -0.64, 2.98, 0.11, 0.55)):
        body.append(cyl("Stack" + tag, (x, y, z), r, r * 1.08, h, metal, verts=12))
        body.append(cyl("StackRim" + tag, (x, y, z + h * 0.5 + 0.05), r * 1.2, r * 1.2, 0.12, dark, verts=12))
        body.append(cyl("StackGlow" + tag, (x, y, z + h * 0.5 + 0.06), r * 0.82, r * 0.82, 0.05, glow_m, verts=12))
    # Back spikes.
    for i, (x, z, h) in enumerate([(-0.15, 2.75, 0.6), (0.3, 2.58, 0.45)]):
        body.append(cone("BackSpike%d" % i, (x, -0.66, z), 0.15, 0.0, h, dark, verts=7,
                         rot=(math.radians(-24), 0, 0)))
    body.append(cyl("Neck", (0, 0, 2.98), 0.38, 0.46, 0.38, dark, verts=12))
    # Iron chains draped across the chest: links sagging between
    # the shoulders, a heavy ring hanging at the centre. Furnace
    # hardware, and a second material rhythm against the rock.
    for row, (y0, sag, n) in enumerate(((2.86, 0.30, 11), (2.52, 0.24, 9))):
        for i in range(n):
            t = i / float(n - 1)
            x = -1.05 + 2.10 * t
            z = y0 - sag * math.sin(math.pi * t)
            body.append(torus("Chain%d_%d" % (row, i), (x, 0.80 - row * 0.06, z),
                              0.075, 0.020, metal, seg=10, seg2=5,
                              rot=(0, math.radians(90) if i % 2 == 0 else 0, t * 0.6)))
    body.append(torus("ChestRing", (0, 0.86, 2.30), 0.17, 0.035, metal, seg=18, seg2=6))
    # A skirt of hanging slag plates around the waist.
    for i in range(6):
        a = (i / 6.0) * math.tau + 0.26
        if abs(math.sin(a)) < 0.25:
            continue  # leave the front open for the furnace door
        body.append(box("SlagSkirt%d" % i, (math.cos(a) * 0.78, math.sin(a) * 0.52, 1.02),
                        (0.44, 0.30, 0.52), dark, rot=(math.sin(a) * 0.35, 0, -math.cos(a) * 0.2),
                        bevel=0.03))
    # Exhaust pipes running from the back stacks down to the arms.
    for side in (1.0, -1.0):
        body.append(cyl("ArmPipe", (0.95 * side, -0.52, 2.55), 0.07, 0.07, 0.85, metal, verts=10,
                        rot=(0, 0, 0.65 * side)))
        body.append(sphere("ArmPipeJoint", (1.22 * side, -0.52, 2.28), 0.10, dark, detail=2))
    if elite:
        # Second, smaller core set into the left shoulder + extra armour.
        body.append(torus("SubRing", (1.38, 0.40, 3.0), 0.19, 0.04, metal,
                          rot=(math.radians(65), 0, math.radians(-18))))
        body.append(sphere("SubCore", (1.42, 0.47, 3.02), 0.16, core_m, detail=2))
        body.append(box("ArmourL", (0.78, 0.45, 1.6), (0.6, 0.5, 1.0), metal, rot=(0, 0, 0.15), bevel=0.04))
        body.append(box("ArmourR", (-0.8, 0.42, 1.75), (0.55, 0.5, 0.8), metal, rot=(0, 0, -0.12), bevel=0.04))
        body.append(box("ChestTrim", (0, 0.62, 2.80), (1.5, 0.18, 0.22), metal, bevel=0.03))
        body.append(box("HotPlateC", (0.1, 0.80, 2.62), (0.5, 0.07, 0.34), hot_m,
                        rot=(0, 0, 0.1), bevel=0.015))
    make_part("Body", (0, 0, 1.0), body)

    # --- Head (pivot z=3.25). Deliberately small against the chest.
    head = []
    head.append(rock("Helm", (0, 0, 3.46), (0.46, 0.42, 0.40), stone, detail=3, jitter=0.1))
    head.append(box("Brow", (0, 0.38, 3.60), (0.80, 0.20, 0.16), dark, bevel=0.03))
    head.append(box("EyeSlit", (0, 0.44, 3.50), (0.54, 0.04, 0.06), eye_m, bevel=0.005))
    head.append(box("Jaw", (0, 0.26, 3.20), (0.56, 0.28, 0.20), dark, bevel=0.03))
    head.append(cone("HornR", (0.36, -0.02, 3.74), 0.10, 0.0, 0.52, dark, verts=7,
                     rot=(0, math.radians(-26), 0)))
    head.append(cone("HornL", (-0.34, -0.02, 3.66), 0.10, 0.045, 0.26, dark, verts=7,
                     rot=(0, math.radians(24), 0)))  # the left horn is broken off
    if elite:  # a crown of horns for the elite build
        head.append(cone("HornC", (0, -0.12, 3.84), 0.09, 0.0, 0.5, dark, verts=7,
                         rot=(math.radians(14), 0, 0)))
        head.append(cone("HornL2", (-0.34, -0.02, 3.78), 0.08, 0.0, 0.4, dark, verts=7,
                         rot=(0, math.radians(30), 0)))
    make_part("Head", (0, 0, 3.25), head)

    # --- Arms (pivots z=2.75, x=+-1.33). Thick, furnace-banded.
    def arm(side, big):
        parts = []
        s = 1.1 if big else 1.0
        x = 1.33 * side
        parts.append(box("Guard", (x, 0, 2.72), (0.88 * s, 0.82 * s, 0.48), metal, bevel=0.055))
        parts += rivets("GuardRivet", 0.42 * s, 2.72,
                        [x + (i - 1) * 0.24 * s for i in range(3)], 0.04, dark)
        parts.append(cyl("Upper", (x, 0, 2.18), 0.40 * s, 0.33 * s, 0.95, stone, verts=14))
        parts.append(rock("Elbow", (x, 0, 1.66), (0.37 * s, 0.37 * s, 0.37 * s), dark, detail=3, jitter=0.18))
        parts.append(cyl("Fore", (x, 0, 1.16), 0.35 * s, 0.46 * s, 0.9, stone, verts=14))
        parts.append(cyl("ForeBand", (x, 0, 1.40), 0.475 * s, 0.475 * s, 0.18, metal, verts=14))
        parts.append(box("ForeCrack", (x, 0.44 * s, 1.18), (0.10, 0.05, 0.55), glow_m,
                         rot=(0.25, 0.3, 0), bevel=0.01))
        parts.append(rock("Fist", (x, 0, 0.68), (0.50 * s, 0.46 * s, 0.42 * s), dark, detail=3, jitter=0.12))
        for i in range(3):  # knuckle ridges on the fist
            parts.append(box("Knuckle%d" % i, (x + (i - 1) * 0.22 * s, 0.20, 0.46),
                             (0.16, 0.3, 0.22), stone, bevel=0.02))
        for i in range(3):  # segmented fingers curled under the fist
            fx = x + (i - 1) * 0.24 * s
            parts.append(box("FingerA%d" % i, (fx, 0.30, 0.52), (0.17, 0.20, 0.30), dark,
                             rot=(math.radians(38), 0, 0), bevel=0.02))
            parts.append(box("FingerB%d" % i, (fx, 0.40, 0.40), (0.15, 0.18, 0.24), stone,
                             rot=(math.radians(95), 0, 0), bevel=0.02))
        if big:
            parts.append(box("ForeHot", (x, -0.44 * s, 1.30), (0.3, 0.05, 0.4), hot_m,
                             rot=(0, 0, 0.2), bevel=0.01))
        return parts

    make_part("ArmR", (1.33, 0, 2.75), arm(1.0, False))
    make_part("ArmL", (-1.33, 0, 2.75), arm(-1.0, True))
    export_glb("ignis_elite.glb" if elite else "ignis.glb")


# ------------------------------------------------------------------ volt
# Storm knight on the same colossus rig: a slim steel cuirass, sharp
# layered pauldrons, a kite shield on the left arm -- and the right
# arm carries his signature lightning spear, the centre of his
# silhouette. His charge is a spear thrust (posed in boss.gd).

def build_volt():
    reset_scene(777)
    stone, dark, metal = mat("Stone"), mat("StoneDark"), mat("Metal")
    core_m, eye_m, glow_m = mat("Core"), mat("Eye"), mat("Glow")
    hot_m = mat("Hot")
    cloth_m, leather_m = mat("Cloth"), mat("Leather")

    base = []
    base.append(cyl("HoverDisc", (0, 0, 0.78), 0.95, 0.95, 0.18, metal, verts=24))
    base.append(torus("HoverGlow", (0, 0, 0.66), 0.68, 0.045, glow_m))
    base.append(cone("BaseSpike", (0, 0, 0.38), 0.3, 0.0, 0.5, dark, verts=8,
                     rot=(math.radians(180), 0, 0)))
    for i in range(4):  # skirt of angled plates
        a = i * (math.tau / 4.0) + math.tau / 8.0
        base.append(box("Skirt%d" % i, (math.cos(a) * 0.72, math.sin(a) * 0.72, 0.92),
                        (0.55, 0.08, 0.55), dark,
                        rot=(math.radians(24) * math.sin(a), 0, 0) if abs(math.cos(a)) < 0.5
                        else (0, 0, math.radians(-24) * math.cos(a)), bevel=0.02))
    for i in range(4):  # glow slits around the disc's rim
        a = i * (math.tau / 4.0)
        base.append(box("DiscSlit%d" % i, (math.cos(a) * 0.86, math.sin(a) * 0.86, 0.78),
                        (0.30, 0.05, 0.07), glow_m, rot=(0, 0, a), bevel=0.008))
    make_part("Base", (0, 0, 0), base)

    body = []
    cuirass = cyl("Cuirass", (0, 0, 1.92), 0.46, 0.58, 1.8, metal, verts=16)
    cuirass.scale = (1.08, 0.80, 1.0)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    body.append(cuirass)
    # Peaked breastplate: two angled plates meeting at a ridge.
    for side in (1.0, -1.0):
        body.append(box("BreastPlate", (0.27 * side, 0.44, 2.08), (0.60, 0.14, 0.95), dark,
                        rot=(0, 0, -0.32 * side), bevel=0.03))
    body.append(box("WaistBand", (0, 0, 1.12), (1.24, 0.92, 0.26), dark, bevel=0.03))
    # Faulds: hanging skirt plates at the waist.
    body.append(box("FauldF", (0, 0.40, 1.14), (0.95, 0.14, 0.40), dark,
                    rot=(math.radians(20), 0, 0), bevel=0.03))
    for side in (1.0, -1.0):
        body.append(box("FauldS", (0.52 * side, 0.22, 1.16), (0.5, 0.12, 0.36), dark,
                        rot=(math.radians(12), 0, -0.3 * side), bevel=0.03))
    body.append(cyl("Gorget", (0, 0, 3.0), 0.40, 0.30, 0.35, dark, verts=12))
    # Core socket + bezel + shutters (smaller than Ignis's furnace).
    body.append(cyl("CoreSocket", (0, 0.55, 2.18), 0.35, 0.35, 0.24, metal, verts=8,
                    rot=(math.radians(90), 0, 0)))
    body.append(torus("CoreRing", (0, 0.88, 2.18), 0.35, 0.05, metal,
                      rot=(math.radians(90), 0, 0)))
    core_obj = sphere("CoreMesh", (0, 0.64, 2.18), 0.26, core_m, detail=2)
    set_origin(core_obj, (0, 0.64, 2.18))
    body.append(core_obj)
    body += core_covers("VoltCover", 0.97, 2.18, 0.35, 0.08, 0.52, 0.36, dark)
    # Pauldrons: layered angular plates reaching out to the pivots.
    for side in (1.0, -1.0):
        body.append(box("PauldronA", (1.08 * side, 0, 2.82), (1.0, 0.85, 0.42), metal,
                        rot=(0, 0, -0.20 * side), bevel=0.04))
        body.append(box("PauldronB", (1.24 * side, 0, 2.62), (0.85, 0.72, 0.30), dark,
                        rot=(0, 0, -0.34 * side), bevel=0.03))
        body.append(cone("PauldronSpike", (1.32 * side, 0, 3.14), 0.07, 0.0, 0.5, metal,
                         verts=6, rot=(0, -0.25 * side, 0)))
        body.append(box("PauldronSlit", (1.08 * side, 0.44, 2.82), (0.7, 0.05, 0.08), glow_m,
                        bevel=0.008))
    # Arc inlays glowing down the cuirass + a back fin.
    body.append(box("ArcStripL", (0.34, 0.40, 1.70), (0.06, 0.05, 0.55), glow_m, bevel=0.008))
    body.append(box("ArcStripR", (-0.34, 0.40, 1.70), (0.06, 0.05, 0.55), glow_m, bevel=0.008))
    # Cloth tabard down the front, leather cross-straps over the
    # cuirass, and a chainmail skirt under the faulds: cloth and
    # leather layered under the plate, like real harness.
    body.append(box("Tabard", (0, 0.50, 1.52), (0.52, 0.07, 0.95), cloth_m,
                    rot=(math.radians(4), 0, 0), bevel=0.012))
    body.append(box("TabardTip", (0, 0.47, 1.02), (0.40, 0.06, 0.22), cloth_m,
                    rot=(math.radians(14), 0, 0), bevel=0.01))
    body.append(box("StrapA", (0, 0.47, 2.16), (1.02, 0.045, 0.13), leather_m,
                    rot=(0, 0, 0.62), bevel=0.008))
    body.append(box("StrapB", (0, 0.47, 2.16), (1.02, 0.045, 0.13), leather_m,
                    rot=(0, 0, -0.62), bevel=0.008))
    body.append(sphere("StrapBuckle", (0, 0.52, 2.16), 0.055, metal, detail=1))
    for i, z in enumerate((1.02, 0.90, 0.79)):
        body.append(torus("MailSkirt%d" % i, (0, 0, z), 0.56 - i * 0.02, 0.028, metal,
                          seg=22, seg2=5))
    body.append(box("CapeCloth", (0, -0.60, 1.95), (0.66, 0.06, 1.05), cloth_m,
                    rot=(math.radians(-14), 0, 0), bevel=0.012))
    body.append(box("BackFin", (0, -0.46, 2.45), (0.06, 0.5, 0.85), dark,
                    rot=(math.radians(-12), 0, 0), bevel=0.015))
    # A rigid cape of three overlapping plates down the back.
    for i, (z, tilt) in enumerate(((2.62, -8), (2.05, -16), (1.50, -24))):
        body.append(box("CapePlate%d" % i, (0, -0.52 - i * 0.07, z), (0.78 - i * 0.08, 0.10, 0.62),
                        dark, rot=(math.radians(tilt), 0, 0), bevel=0.025))
    make_part("Body", (0, 0, 1.0), body)

    head = []
    head.append(box("Helm", (0, 0, 3.5), (0.62, 0.56, 0.58), metal, bevel=0.04))
    head.append(box("FacePlate", (0, 0.27, 3.36), (0.5, 0.10, 0.46), dark,
                    rot=(math.radians(18), 0, 0), bevel=0.02))
    head.append(box("EyeSlit", (0, 0.30, 3.56), (0.46, 0.04, 0.06), eye_m, bevel=0.005))
    head.append(box("EyeStem", (0, 0.305, 3.44), (0.06, 0.04, 0.20), eye_m, bevel=0.005))
    for side in (1.0, -1.0):  # cheek guards
        head.append(box("Cheek", (0.30 * side, 0.18, 3.32), (0.08, 0.30, 0.34), dark,
                        rot=(0, 0, -0.15 * side), bevel=0.02))
    head.append(box("Crest", (0, -0.04, 3.98), (0.06, 0.5, 0.42), dark,
                    rot=(math.radians(-12), 0, 0), bevel=0.015))
    head.append(box("CrestGlow", (0, -0.28, 4.02), (0.065, 0.05, 0.36), glow_m,
                    rot=(math.radians(-12), 0, 0), bevel=0.008))
    for i, (z, tilt, w) in enumerate(((3.94, -18, 0.30), (3.80, -30, 0.24), (3.64, -42, 0.18))):
        head.append(box("Plume%d" % i, (0, -0.16 - i * 0.07, z), (w, 0.045, 0.20), cloth_m,
                        rot=(math.radians(tilt), 0, 0), bevel=0.01))
    for side in (1.0, -1.0):  # lightning rods with glowing tips
        head.append(cyl("Rod", (0.28 * side, -0.04, 4.0), 0.03, 0.03, 0.6, metal, verts=6,
                        rot=(0, -0.28 * side, 0)))
        head.append(sphere("RodTip", (0.36 * side, -0.04, 4.26), 0.065, glow_m, detail=1))
    make_part("Head", (0, 0, 3.25), head)

    def arm_r():
        parts = []
        x = 1.33
        parts.append(box("Guard", (x, 0, 2.74), (0.58, 0.56, 0.34), dark, bevel=0.04))
        parts.append(cyl("Upper", (x, 0, 2.25), 0.20, 0.17, 0.85, metal, verts=10))
        parts.append(sphere("Elbow", (x, 0, 1.8), 0.20, dark, detail=2))
        parts.append(box("Fore", (x, 0, 1.3), (0.42, 0.42, 0.85), metal, bevel=0.04))
        parts.append(box("ForeGlowA", (x, 0.20, 1.42), (0.07, 0.05, 0.6), glow_m, bevel=0.008))
        parts.append(box("ForeGlowB", (x, -0.20, 1.42), (0.07, 0.05, 0.6), glow_m, bevel=0.008))
        parts.append(box("Hand", (x, 0, 0.84), (0.38, 0.36, 0.28), dark, bevel=0.03))
        # --- The lightning spear, gripped at the fist (z=0.84) and
        # aligned with the arm: butt spike above, blade below. When
        # the arm swings forward (charge), the blade leads.
        parts.append(cyl("SpearShaft", (x, 0.02, 1.28), 0.045, 0.045, 1.85, metal, verts=10))
        parts.append(cyl("SpearGrip", (x, 0.02, 0.80), 0.068, 0.068, 0.30, leather_m, verts=10))
        for i, dz in enumerate((-0.09, 0.0, 0.09)):  # leather wrap rings on the grip
            parts.append(torus("GripWrap%d" % i, (x, 0.02, 0.80 + dz), 0.070, 0.012, leather_m,
                               seg=12, seg2=5))
        parts.append(cone("SpearTassel", (x, 0.10, 0.94), 0.05, 0.0, 0.24, cloth_m, verts=7,
                          rot=(math.radians(180), 0, 0)))
        parts.append(torus("SpearRing", (x, 0.02, 1.04), 0.062, 0.018, glow_m))
        blade = cone("SpearBlade", (x, 0.02, 0.19), 0.11, 0.0, 0.34, metal, verts=8,
                     rot=(math.radians(180), 0, 0), scale=(1.0, 0.38, 1.0))
        parts.append(blade)
        parts.append(box("SpearInlay", (x, 0.048, 0.20), (0.03, 0.012, 0.26), glow_m, bevel=0.004))
        parts.append(cone("SpearButt", (x, 0.02, 2.31), 0.05, 0.0, 0.22, metal, verts=8))
        return parts

    def arm_l():
        parts = []
        x = -1.33
        parts.append(box("Guard", (x, 0, 2.74), (0.58, 0.56, 0.34), dark, bevel=0.04))
        parts.append(cyl("Upper", (x, 0, 2.25), 0.20, 0.17, 0.85, metal, verts=10))
        parts.append(sphere("Elbow", (x, 0, 1.8), 0.20, dark, detail=2))
        parts.append(box("Fore", (x, 0, 1.3), (0.42, 0.42, 0.85), metal, bevel=0.04))
        parts.append(box("ForeGlowA", (x, 0.20, 1.42), (0.07, 0.05, 0.6), glow_m, bevel=0.008))
        parts.append(box("ForeGlowB", (x, -0.20, 1.42), (0.07, 0.05, 0.6), glow_m, bevel=0.008))
        parts.append(box("Hand", (x, 0, 0.82), (0.4, 0.38, 0.3), dark, bevel=0.03))
        for i in range(3):  # claw fingers
            parts.append(cone("Claw%d" % i, (x + (i - 1) * 0.13, 0.05, 0.58), 0.05, 0.0, 0.28,
                              metal, verts=6, rot=(math.radians(180), 0, 0)))
        # Kite shield strapped to the forearm: the knight's other half.
        parts.append(box("Shield", (x - 0.31, 0, 1.28), (0.09, 0.66, 0.92), metal,
                         rot=(0, 0, 0.08), bevel=0.03))
        parts.append(box("ShieldInner", (x - 0.37, 0, 1.28), (0.05, 0.52, 0.74), dark,
                         rot=(0, 0, 0.08), bevel=0.02))
        parts.append(sphere("ShieldGem", (x - 0.38, 0.02, 1.30), 0.07, glow_m, detail=1))
        return parts

    make_part("ArmR", (1.33, 0, 2.75), arm_r())
    make_part("ArmL", (-1.33, 0, 2.75), arm_l())
    export_glb("volt.glb")


# ------------------------------------------------------------------ gravia
# The gravity witch (float frame): a robed figure hovering over a
# ring of levitating rubble, more rubble orbiting her shoulders, a
# wide-brimmed hat, and a shuttered core in her chest. Everything
# about her silhouette says "things float around this one".

def build_gravia():
    reset_scene(2027)
    stone, dark, metal = mat("Stone"), mat("StoneDark"), mat("Metal")
    core_m, eye_m, glow_m = mat("Core"), mat("Eye"), mat("Glow")
    cloth_m, leather_m = mat("Cloth"), mat("Leather")

    # --- Base: levitating rubble ring + a gravity well glow disc.
    base = []
    base.append(torus("WellRing", (0, 0, 0.55), 0.72, 0.05, glow_m))
    base.append(torus("WellRing2", (0, 0, 0.42), 0.50, 0.03, glow_m, seg=28, seg2=6))
    base.append(cyl("WellDisc", (0, 0, 0.5), 0.55, 0.55, 0.06, dark, verts=24))
    for i in range(10):
        a = i * (math.tau / 10.0) + 0.2
        r = 1.05 + (0.18 if i % 2 == 0 else -0.08)
        z = 0.35 + (i % 3) * 0.22
        s = 0.16 + (i % 3) * 0.05
        base.append(rock("FloatRock%d" % i, (math.cos(a) * r, math.sin(a) * r, z),
                         (s, s, s * 1.3), dark, detail=3 if i % 3 == 0 else 2, jitter=0.25))
    base.append(cone("RobeTip", (0, 0, 0.78), 0.34, 0.05, 0.5, dark, verts=14,
                     rot=(math.radians(180), 0, 0)))
    make_part("Base", (0, 0, 0), base)

    # --- Body (pivot z=1.00): layered robe, corseted torso, core.
    body = []
    # Three layered skirt cones: cloth over dark over cloth, each
    # hem a touch wider -- the robe reads as garments, not a cone.
    body.append(cone("RobeSkirtA", (0, 0, 1.30), 0.88, 0.40, 0.85, cloth_m, verts=20))
    body.append(cone("RobeSkirtB", (0, 0, 1.52), 0.80, 0.36, 0.95, dark, verts=18))
    body.append(cone("Robe", (0, 0, 1.62), 0.74, 0.33, 1.10, cloth_m, verts=18))
    body.append(torus("RobeHem", (0, 0, 1.02), 0.72, 0.045, glow_m))
    body.append(torus("RobeHem2", (0, 0, 1.22), 0.83, 0.03, metal, seg=28, seg2=6))
    body.append(cyl("Torso", (0, 0, 2.1), 0.30, 0.42, 0.75, stone, verts=16))
    # Corset plates over the cloth torso: layered armour on fabric.
    for i, (z, w) in enumerate(((1.86, 0.60), (2.02, 0.56), (2.18, 0.50))):
        body.append(box("Corset%d" % i, (0, 0.30, z), (w, 0.14, 0.15), metal,
                        rot=(math.radians(-6), 0, 0), bevel=0.02))
    body.append(box("Sash", (0, 0.30, 1.78), (0.62, 0.2, 0.16), leather_m,
                    rot=(0, 0, 0.35), bevel=0.02))
    # A belt with a hanging chain of gravity shards.
    body.append(torus("BeltRing", (0, 0, 1.70), 0.44, 0.035, metal, seg=24, seg2=6))
    for i, (x, z, s) in enumerate(((0.30, 1.52, 0.075), (0.16, 1.40, 0.06), (0.0, 1.34, 0.085),
                                   (-0.17, 1.42, 0.06), (-0.30, 1.54, 0.07))):
        body.append(rock("BeltShard%d" % i, (x, 0.42, z), (s, s, s * 1.6), glow_m, detail=2, jitter=0.18))
    # Core socket + ring + shutters, same contract as the colossi.
    body.append(cyl("CoreSocket", (0, 0.42, 2.18), 0.34, 0.34, 0.22, metal, verts=8,
                    rot=(math.radians(90), 0, 0)))
    body.append(torus("CoreRing", (0, 0.68, 2.18), 0.335, 0.045, metal,
                      rot=(math.radians(90), 0, 0)))
    core_obj = sphere("CoreMesh", (0, 0.5, 2.18), 0.25, core_m, detail=2)
    set_origin(core_obj, (0, 0.5, 2.18))
    body.append(core_obj)
    body += core_covers("GraviaCover", 0.82, 2.18, 0.33, 0.08, 0.54, 0.34, dark)
    # Shawl over the shoulders: two layers + a hanging amulet chain.
    body.append(cone("Shawl", (0, 0, 2.52), 0.52, 0.18, 0.42, dark, verts=16))
    body.append(cone("ShawlCloth", (0, 0, 2.44), 0.58, 0.24, 0.36, cloth_m, verts=16))
    for i, (x, z, s) in enumerate(((0.3, 1.95, 0.09), (0.12, 1.82, 0.07), (-0.18, 1.9, 0.08),
                                   (0.42, 2.06, 0.06), (-0.36, 2.02, 0.065))):
        body.append(rock("Amulet%d" % i, (x, 0.48, z), (s, s, s * 1.4), glow_m, detail=2, jitter=0.2))
    # Rubble orbiting at shoulder height: her weapons, at rest.
    # More of them, denser rock, a few tipped with gravity crystal.
    for i, (x, y, z, s) in enumerate(((1.25, 0.3, 2.5, 0.20), (-1.3, -0.2, 2.3, 0.17),
                                     (0.9, -0.7, 2.75, 0.14), (-0.85, 0.65, 2.65, 0.15),
                                     (1.5, -0.5, 2.1, 0.12), (-1.55, 0.45, 2.45, 0.13),
                                     (0.4, 0.95, 2.35, 0.11), (-0.45, -0.95, 2.55, 0.12))):
        body.append(rock("OrbitRock%d" % i, (x, y, z), (s, s, s * 1.25), stone,
                         detail=3, jitter=0.22))
        if i % 3 == 0:
            body.append(rock("OrbitTip%d" % i, (x, y, z + s * 1.1), (s * 0.4, s * 0.4, s * 0.7),
                             glow_m, detail=2, jitter=0.15))
    # A second, wider orbit ring further out: the debris field she
    # carries with her. This is what makes her silhouette read at
    # gameplay distance.
    for i, (x, y, z, s) in enumerate(((1.95, 0.75, 2.2, 0.16), (-1.9, 0.9, 2.6, 0.14),
                                     (1.75, -1.05, 2.85, 0.13), (-1.8, -0.85, 2.0, 0.15),
                                     (0.75, 1.85, 2.45, 0.12), (-0.7, -1.9, 2.7, 0.13))):
        body.append(rock("FarRock%d" % i, (x, y, z), (s, s, s * 1.3), stone, detail=4, jitter=0.24))
    # A slow ring of rune shards circling her waist -- her signature
    # silhouette piece, visible from every gameplay angle.
    for i in range(10):
        a = i * (math.tau / 10.0) + 0.31
        body.append(rock("RuneShard%d" % i, (math.cos(a) * 0.78, math.sin(a) * 0.78, 1.58),
                         (0.075, 0.075, 0.16), glow_m if i % 3 == 0 else stone,
                         detail=2, jitter=0.12))
    body.append(cyl("Neck", (0, 0, 2.62), 0.16, 0.2, 0.25, dark, verts=12))
    make_part("Body", (0, 0, 1.0), body)

    # --- Head (pivot z=3.25): pale face, dark hair, wide-brim hat.
    head = []
    head.append(sphere("Face", (0, 0, 3.42), 0.26, stone, detail=3))
    head.append(box("EyeL", (-0.1, 0.22, 3.46), (0.09, 0.03, 0.05), eye_m, bevel=0.004))
    head.append(box("EyeR", (0.1, 0.22, 3.46), (0.09, 0.03, 0.05), eye_m, bevel=0.004))
    head.append(rock("HairBack", (0, -0.1, 3.4), (0.3, 0.24, 0.42), dark, detail=3, jitter=0.08))
    head.append(rock("HairBun", (0, -0.22, 3.62), (0.16, 0.16, 0.16), dark, detail=2, jitter=0.1))
    for side in (1.0, -1.0):  # hair falls past both shoulders, in strands
        head.append(box("HairLock", (0.26 * side, -0.02, 3.12), (0.12, 0.2, 0.55), dark,
                        rot=(0, 0, -0.1 * side), bevel=0.02))
        head.append(box("HairLockB", (0.20 * side, 0.10, 3.06), (0.09, 0.14, 0.44), dark,
                        rot=(0, 0, -0.16 * side), bevel=0.015))
        head.append(box("HairLockC", (0.30 * side, -0.14, 3.20), (0.08, 0.12, 0.34), dark,
                        rot=(0, 0, -0.05 * side), bevel=0.015))
    head.append(cyl("HatBrim", (0, 0, 3.62), 0.62, 0.62, 0.07, cloth_m, verts=28))
    head.append(cone("HatCone", (0, -0.06, 3.95), 0.34, 0.02, 0.62, cloth_m, verts=16,
                     rot=(math.radians(-10), 0, 0)))
    head.append(torus("HatBand", (0, 0, 3.68), 0.30, 0.035, glow_m))
    head.append(rock("HatShard", (0.3, 0.1, 3.85), (0.07, 0.07, 0.12), glow_m, detail=2, jitter=0.2))
    for i, (x, z, s) in enumerate(((-0.52, 3.50, 0.05), (0.55, 3.46, 0.06), (-0.30, 3.44, 0.04))):
        # Charms dangling from the brim on thread-thin cords.
        head.append(cyl("CharmCord%d" % i, (x, 0.18, z + 0.08), 0.008, 0.008, 0.16, dark, verts=5))
        head.append(rock("Charm%d" % i, (x, 0.18, z), (s, s, s * 1.5), glow_m, detail=1, jitter=0.15))
    make_part("Head", (0, 0, 3.25), head)

    # --- Arms (pivots z=2.75, x=+-1.33): layered sleeves, open hands.
    def arm(side, with_staff):
        parts = []
        x = 1.33 * side
        parts.append(cone("Sleeve", (x, 0, 2.2), 0.16, 0.32, 1.05, cloth_m, verts=14))
        parts.append(cone("SleeveUnder", (x, 0, 2.32), 0.13, 0.24, 0.85, dark, verts=12))
        for i, z in enumerate((2.02, 1.86)):  # fold rings on the sleeve
            parts.append(torus("SleeveFold%d" % i, (x, 0, z), 0.30 - i * 0.035, 0.022,
                               cloth_m, seg=16, seg2=5))
        parts.append(sphere("Hand", (x, 0.05, 1.62), 0.13, stone, detail=2))
        for i in range(4):  # thin fingers
            parts.append(cyl("Finger%d" % i, (x + (i - 1.5) * 0.055, 0.08, 1.44), 0.018, 0.010, 0.2,
                             stone, verts=6))
        parts.append(rock("CuffRock", (x, -0.1, 2.45), (0.1, 0.1, 0.14), glow_m, detail=2, jitter=0.2))
        if with_staff:
            # Her staff: a gnarled shaft gripped at the fist, crowned
            # with a gravity crystal in a metal claw setting.
            parts.append(cyl("StaffShaft", (x, 0.05, 1.55), 0.035, 0.045, 2.5, leather_m, verts=8))
            parts.append(torus("StaffRingA", (x, 0.05, 2.28), 0.055, 0.016, metal, seg=12, seg2=5))
            parts.append(torus("StaffRingB", (x, 0.05, 0.82), 0.06, 0.016, metal, seg=12, seg2=5))
            for k in range(3):
                a = k * (math.tau / 3.0)
                parts.append(cone("StaffClaw%d" % k, (x + math.cos(a) * 0.09, 0.05 + math.sin(a) * 0.09, 2.86),
                                  0.028, 0.0, 0.30, metal, verts=6,
                                  rot=(math.sin(a) * 0.5, -math.cos(a) * 0.5, 0)))
            parts.append(rock("StaffCrystal", (x, 0.05, 2.95), (0.13, 0.13, 0.22), glow_m,
                              detail=3, jitter=0.12))
            parts.append(cone("StaffTip", (x, 0.05, 0.22), 0.05, 0.0, 0.18, metal, verts=6,
                              rot=(math.radians(180), 0, 0)))
        return parts

    make_part("ArmR", (1.33, 0, 2.75), arm(1.0, True))
    make_part("ArmL", (-1.33, 0, 2.75), arm(-1.0, False))
    export_glb("gravia.glb", uv_size=1.6)


# ------------------------------------------------------------------ imp
# Road mob (~2.2 m in local space, node-scaled 0.5 in game). One body,
# three core variants: horns and crest change with the core, matching
# EnemyData.mob_spec's imp x flame/lightning/none.

def build_imp(core_id):
    reset_scene({"flame": 41, "lightning": 42, "none": 43, "gravity": 44}[core_id])
    stone, dark, metal = mat("Stone"), mat("StoneDark"), mat("Metal")
    core_m, eye_m, glow_m = mat("Core"), mat("Eye"), mat("Glow")
    cloth_m, leather_m = mat("Cloth"), mat("Leather")

    body = []
    for side in (1.0, -1.0):
        body.append(box("Leg", (0.24 * side, 0, 0.32), (0.3, 0.32, 0.64), dark, bevel=0.03))
        body.append(box("Foot", (0.24 * side, 0.08, 0.05), (0.32, 0.5, 0.1), dark, bevel=0.02))
        body.append(torus("AnkleWrap", (0.24 * side, 0, 0.52), 0.17, 0.03, leather_m,
                          seg=12, seg2=5))
    body.append(rock("Torso", (0, 0, 1.18), (0.66, 0.38, 0.5), stone, detail=3, jitter=0.1))
    body.append(box("Belly", (0, 0.3, 1.1), (0.7, 0.18, 0.6), dark, bevel=0.03))
    body.append(cone("Loincloth", (0, 0, 0.78), 0.52, 0.30, 0.42, cloth_m, verts=12))
    body.append(box("BeltStrap", (0, 0.28, 0.94), (0.78, 0.16, 0.10), leather_m, bevel=0.015))
    body.append(rock("ShoulderPad", (0.52, 0, 1.52), (0.26, 0.24, 0.20), dark, detail=2, jitter=0.15))
    gem = sphere("CoreMesh", (0, 0.38, 1.32), 0.16, core_m, detail=2)
    set_origin(gem, (0, 0.38, 1.32))
    body.append(gem)
    body.append(rock("Head", (0, 0, 2.0), (0.46, 0.38, 0.38), stone, detail=3, jitter=0.08))
    body.append(box("Brow", (0, 0.34, 2.1), (0.7, 0.16, 0.14), dark, bevel=0.02))
    body.append(box("EyeL", (-0.15, 0.4, 2.02), (0.11, 0.04, 0.08), eye_m, bevel=0.005))
    body.append(box("EyeR", (0.15, 0.4, 2.02), (0.11, 0.04, 0.08), eye_m, bevel=0.005))
    body.append(box("Jaw", (0, 0.3, 1.78), (0.45, 0.22, 0.16), dark, bevel=0.02))
    for side in (1.0, -1.0):  # pointed ears
        body.append(cone("Ear", (0.48 * side, 0, 2.12), 0.09, 0.0, 0.34, stone, verts=7,
                         rot=(0, -1.15 * side, 0)))
    if core_id == "flame":  # a single flame crest, glowing at the tip
        body.append(cone("Crest", (0, -0.05, 2.5), 0.16, 0.02, 0.5, dark, verts=7,
                         rot=(math.radians(-16), 0, 0)))
        body.append(cone("CrestTip", (0, -0.13, 2.68), 0.07, 0.0, 0.22, glow_m, verts=7,
                         rot=(math.radians(-16), 0, 0)))
    elif core_id == "lightning":  # twin rods, like the storm knight's
        for side in (1.0, -1.0):
            body.append(cyl("Rod", (0.22 * side, 0, 2.5), 0.03, 0.03, 0.5, metal, verts=6,
                            rot=(0, -0.28 * side, 0)))
            body.append(sphere("RodTip", (0.29 * side, 0, 2.72), 0.06, glow_m, detail=1))
    elif core_id == "gravity":  # crystal shards hovering over the head
        for i, (x, y, z, s) in enumerate(((0.0, 0, 2.62, 0.14), (0.3, -0.1, 2.45, 0.09),
                                          (-0.28, 0.08, 2.5, 0.08))):
            body.append(rock("Shard%d" % i, (x, y, z), (s, s, s * 1.8), glow_m, detail=1, jitter=0.15))
    else:  # plain stubs
        for side in (1.0, -1.0):
            body.append(cone("Stub", (0.24 * side, 0, 2.42), 0.08, 0.0, 0.22, dark, verts=7,
                             rot=(0, -0.35 * side, 0)))
    make_part("Body", (0, 0, 0), body)

    def arm(x):
        parts = []
        parts.append(cyl("ArmSeg", (x, 0, 1.12), 0.16, 0.19, 0.85, stone, verts=8))
        parts.append(rock("Fist", (x, 0, 0.62), (0.22, 0.21, 0.22), dark, detail=1, jitter=0.15))
        return parts

    make_part("ArmR", (-0.74, 0, 1.55), arm(-0.74))
    make_part("ArmL", (0.74, 0, 1.55), arm(0.74))
    export_glb("imp_%s.glb" % core_id, uv_size=1.2)


# ------------------------------------------------------------------ knight
# Road brute (v17): the knight frame finally gets a real model
# instead of the primitive fallback. A dark-steel knight in the
# same language as Volt -- horned helm, kite shield, a long sword
# carried point-down, a tattered cape and the attribute core set
# into the cuirass. The skeletal converter (build_enemy_skeletal.py)
# binds it to the standard enemy skeleton; part names here only
# steer that binding (Weapon* -> Prop_WeaponR, Shield* ->
# Prop_ShieldL, Cape* -> Prop_Cape).
def build_knight():
    reset_scene(1717)
    stone, dark, metal = mat("Stone"), mat("StoneDark"), mat("Metal")
    core_m, eye_m, glow_m = mat("Core"), mat("Eye"), mat("Glow")
    cloth_m, leather_m = mat("Cloth"), mat("Leather")

    body = []
    for side in (1.0, -1.0):
        tag = "R" if side > 0 else "L"
        body.append(box("Cuisse" + tag, (0.19 * side, 0, 0.78), (0.27, 0.30, 0.52),
                        metal, bevel=0.035))
        body.append(sphere("Knee" + tag, (0.20 * side, 0.10, 0.52), 0.13, dark, detail=2))
        body.append(box("Greave" + tag, (0.21 * side, -0.01, 0.28), (0.25, 0.28, 0.46),
                        metal, bevel=0.03))
        body.append(box("Sabaton" + tag, (0.21 * side, 0.10, 0.05), (0.24, 0.44, 0.10),
                        dark, bevel=0.02))
        body.append(cone("SabatonTip" + tag, (0.21 * side, 0.36, 0.05), 0.09, 0.0, 0.18,
                         dark, verts=6, rot=(math.radians(90), 0, 0)))
    body.append(box("Faulds", (0, 0, 1.04), (0.62, 0.42, 0.24), dark, bevel=0.04))
    body.append(box("FauldLip", (0, 0.16, 0.94), (0.58, 0.10, 0.18), metal,
                    rot=(math.radians(14), 0, 0), bevel=0.02))
    body.append(torus("Belt", (0, 0, 1.17), 0.31, 0.035, leather_m, seg=20, seg2=6))
    body.append(box("Cuirass", (0, 0.02, 1.42), (0.68, 0.44, 0.52), metal, bevel=0.06))
    body.append(box("CuirassLow", (0, 0.05, 1.22), (0.58, 0.40, 0.20), dark, bevel=0.04))
    body.append(box("ChestRidge", (0, 0.26, 1.44), (0.10, 0.06, 0.46), dark, bevel=0.015))
    for side in (1.0, -1.0):
        body.append(box("Pauldron", (0.46 * side, 0, 1.66), (0.34, 0.40, 0.24),
                        metal, rot=(0, 0, -0.18 * side), bevel=0.045))
        body.append(box("PauldronLip", (0.50 * side, 0, 1.54), (0.36, 0.42, 0.09),
                        dark, rot=(0, 0, -0.18 * side), bevel=0.02))
        body.append(cone("PauldronSpike", (0.52 * side, -0.05, 1.86), 0.055, 0.0, 0.26,
                         dark, verts=6, rot=(0, -0.35 * side, 0)))
    gem = sphere("CoreMesh", (0, 0.27, 1.46), 0.13, core_m, detail=2)
    set_origin(gem, (0, 0.27, 1.46))
    body.append(gem)
    body.append(torus("CoreRing", (0, 0.27, 1.46), 0.15, 0.025, dark,
                      rot=(math.radians(90), 0, 0), seg=20, seg2=6))
    body.append(box("CapeMain", (0, -0.30, 1.22), (0.66, 0.05, 1.05), cloth_m,
                    rot=(math.radians(-5), 0, 0), bevel=0.015))
    body.append(box("CapeHem", (0, -0.36, 0.72), (0.72, 0.05, 0.22), cloth_m,
                    rot=(math.radians(-9), 0, 0.04), bevel=0.015))
    body.append(box("CapeClasp", (0, -0.24, 1.72), (0.52, 0.08, 0.12), dark, bevel=0.02))
    make_part("Body", (0, 0, 0), body)

    head = []
    head.append(cyl("Helm", (0, 0, 1.92), 0.20, 0.23, 0.42, metal, verts=12))
    head.append(box("Visor", (0, 0.18, 1.96), (0.30, 0.08, 0.16), dark, bevel=0.02))
    head.append(box("EyeSlit", (0, 0.23, 1.98), (0.24, 0.02, 0.035), eye_m, bevel=0.004))
    head.append(box("HelmRidge", (0, -0.02, 2.16), (0.07, 0.34, 0.10), dark, bevel=0.015))
    for side in (1.0, -1.0):
        head.append(cone("Horn", (0.24 * side, -0.04, 2.08), 0.055, 0.0, 0.42, dark,
                         verts=7, rot=(0, -0.85 * side, 0)))
        head.append(box("CheekGuard", (0.19 * side, 0.08, 1.80), (0.08, 0.24, 0.24),
                        metal, bevel=0.02))
    head.append(cyl("Gorget", (0, 0, 1.72), 0.24, 0.28, 0.12, dark, verts=12))
    make_part("Head", (0, 0, 1.84), head)

    def arm(side, weapon):
        parts = []
        x = 0.58 * side
        parts.append(cyl("UpperArm", (x, 0, 1.40), 0.13, 0.15, 0.44, metal, verts=10))
        parts.append(sphere("ElbowCop", (x + 0.03 * side, -0.04, 1.17), 0.11, dark, detail=2))
        parts.append(cyl("Forearm", (x + 0.04 * side, 0, 0.96), 0.115, 0.13, 0.42,
                         metal, verts=10))
        parts.append(box("Gauntlet", (x + 0.05 * side, 0.01, 0.72), (0.17, 0.19, 0.20),
                         dark, bevel=0.03))
        if weapon:
            hx = x + 0.05
            parts.append(cyl("WeaponGrip", (hx, 0.02, 0.72), 0.032, 0.032, 0.26,
                             leather_m, verts=8))
            parts.append(box("WeaponGuard", (hx, 0.02, 0.58), (0.30, 0.05, 0.045),
                             metal, bevel=0.01))
            parts.append(box("WeaponBlade", (hx, 0.02, 0.16), (0.055, 0.018, 0.82),
                             metal, bevel=0.006))
            parts.append(box("WeaponInlay", (hx, 0.035, 0.18), (0.018, 0.008, 0.62),
                             glow_m, bevel=0.003))
            parts.append(cone("WeaponTip", (hx, 0.02, -0.30), 0.045, 0.0, 0.14, metal,
                              verts=4, rot=(math.radians(180), 0, 0)))
            parts.append(sphere("WeaponPommel", (hx, 0.02, 0.88), 0.05, glow_m, detail=1))
        else:
            sx = x - 0.16
            parts.append(box("Shield", (sx, 0.02, 0.98), (0.07, 0.52, 0.86), metal,
                             rot=(0, 0, 0.06), bevel=0.03))
            parts.append(box("ShieldInner", (sx - 0.045, 0.02, 0.98), (0.04, 0.42, 0.72),
                             dark, rot=(0, 0, 0.06), bevel=0.02))
            parts.append(cone("ShieldSpike", (sx - 0.10, 0.02, 0.98), 0.07, 0.0, 0.18,
                              dark, verts=6, rot=(0, math.radians(-90), 0)))
            parts.append(sphere("ShieldGem", (sx - 0.06, 0.02, 1.22), 0.055, glow_m, detail=1))
            parts.append(box("ShieldTrim", (sx - 0.05, 0.02, 0.70), (0.03, 0.40, 0.06),
                             glow_m, bevel=0.008))
        return parts

    make_part("ArmR", (0.58, 0, 1.62), arm(1.0, True))
    make_part("ArmL", (-0.58, 0, 1.62), arm(-1.0, False))
    export_glb("knight.glb", uv_size=1.2)


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    build_ignis(elite=False)
    build_ignis(elite=True)
    build_volt()
    build_gravia()
    build_knight()
    for core_id in ("flame", "lightning", "none", "gravity"):
        build_imp(core_id)
    print("ALL DONE ->", OUT_DIR)


if __name__ == "__main__":
    main()
