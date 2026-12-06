# STEALBOUND Mixamo-naming fixture generator (iteration 17).
#
#   blender --background --python tools/blender/make_mixamo_fixture.py
#   blender --background --python tools/blender/make_mixamo_fixture.py -- \
#       --format glb
#
# Builds a tiny HAND-MADE stick armature that merely borrows Mixamo
# bone NAMES (mixamorig:Hips, mixamorig:Spine1, finger bones,
# *_End leaves, ...) plus a walk-like clip whose Hips travel
# horizontally, so tools/blender/import_mixamo.py can be exercised
# end to end without any real Mixamo data. No Adobe/Mixamo asset is
# involved; the geometry and motion are authored here from scratch.
#
# The output is still a binary and belongs in the gitignored
# assets/mixamo_incoming/ folder (default) or /tmp -- never commit
# it; regenerate it whenever needed.
#
# Fixture clip design (frames 1..31 @30fps, character faces -Y):
# - Hips travel 1.5 m forward (-Y) with a sideways sway and a
#   vertical bob, i.e. exactly the root motion the converter must
#   strip horizontally while keeping the bob.
# - Spine1 twists while Spine/Spine2 stay still, so a converted
#   Chest that still swings proves the Spine1 merge worked.
# - Arms/legs swing, one thumb chain and *_End leaves exist to be
#   pruned, and a simple skinned box carries vertex groups named
#   mixamorig:Hips / mixamorig:LeftArm to prove group renaming.

import argparse
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, "..", ".."))
INCOMING = os.path.join(REPO, "assets", "mixamo_incoming")

try:
    import bpy
    from mathutils import Matrix, Quaternion, Vector
except ImportError:
    bpy = None


def log(msg):
    print("[mixamo-fixture] " + msg, flush=True)


# name, parent, head, tail -- a minimal Mixamo-named skeleton.
# Left side is +X (character faces -Y, up is +Z).
def bone_table():
    rows = [
        ("mixamorig:Hips", None, (0, 0, 1.00), (0, 0, 1.15)),
        ("mixamorig:Spine", "mixamorig:Hips", (0, 0, 1.15), (0, 0, 1.30)),
        ("mixamorig:Spine1", "mixamorig:Spine", (0, 0, 1.30), (0, 0, 1.45)),
        ("mixamorig:Spine2", "mixamorig:Spine1", (0, 0, 1.45), (0, 0, 1.58)),
        ("mixamorig:Neck", "mixamorig:Spine2", (0, 0, 1.58), (0, 0, 1.68)),
        ("mixamorig:Head", "mixamorig:Neck", (0, 0, 1.68), (0, 0, 1.90)),
        ("mixamorig:HeadTop_End", "mixamorig:Head",
         (0, 0, 1.90), (0, 0, 2.00)),
    ]
    for side, sx in (("Left", 1.0), ("Right", -1.0)):
        rows += [
            ("mixamorig:%sShoulder" % side, "mixamorig:Spine2",
             (sx * 0.06, 0, 1.54), (sx * 0.22, 0, 1.54)),
            ("mixamorig:%sArm" % side, "mixamorig:%sShoulder" % side,
             (sx * 0.22, 0, 1.54), (sx * 0.50, 0, 1.54)),
            ("mixamorig:%sForeArm" % side, "mixamorig:%sArm" % side,
             (sx * 0.50, 0, 1.54), (sx * 0.76, 0, 1.54)),
            ("mixamorig:%sHand" % side, "mixamorig:%sForeArm" % side,
             (sx * 0.76, 0, 1.54), (sx * 0.88, 0, 1.54)),
            ("mixamorig:%sHandThumb1" % side, "mixamorig:%sHand" % side,
             (sx * 0.80, -0.03, 1.54), (sx * 0.86, -0.07, 1.54)),
            ("mixamorig:%sHandThumb2" % side,
             "mixamorig:%sHandThumb1" % side,
             (sx * 0.86, -0.07, 1.54), (sx * 0.91, -0.10, 1.54)),
            ("mixamorig:%sUpLeg" % side, "mixamorig:Hips",
             (sx * 0.10, 0, 0.98), (sx * 0.10, 0, 0.52)),
            ("mixamorig:%sLeg" % side, "mixamorig:%sUpLeg" % side,
             (sx * 0.10, 0, 0.52), (sx * 0.10, 0, 0.09)),
            ("mixamorig:%sFoot" % side, "mixamorig:%sLeg" % side,
             (sx * 0.10, 0, 0.09), (sx * 0.10, -0.13, 0.03)),
            ("mixamorig:%sToeBase" % side, "mixamorig:%sFoot" % side,
             (sx * 0.10, -0.13, 0.03), (sx * 0.10, -0.23, 0.03)),
            ("mixamorig:%sToe_End" % side, "mixamorig:%sToeBase" % side,
             (sx * 0.10, -0.23, 0.03), (sx * 0.10, -0.30, 0.03)),
        ]
    return rows


def build_armature():
    arm_data = bpy.data.armatures.new("FixtureArmature")
    arm = bpy.data.objects.new("Armature", arm_data)
    bpy.context.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    arm.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    for name, parent, head, tail in bone_table():
        eb = arm_data.edit_bones.new(name)
        eb.head = Vector(head)
        eb.tail = Vector(tail)
        eb.use_connect = False
        if parent:
            eb.parent = arm_data.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def build_mesh(arm):
    """A plain box skinned half to Hips, half to LeftArm."""
    bpy.ops.mesh.primitive_cube_add(location=(0, 0, 0.95))
    mesh = bpy.context.active_object
    mesh.name = "FixtureBody"
    mesh.scale = (0.16, 0.11, 0.85)
    bpy.ops.object.transform_apply(scale=True)
    hips = mesh.vertex_groups.new(name="mixamorig:Hips")
    arm_vg = mesh.vertex_groups.new(name="mixamorig:LeftArm")
    for v in mesh.data.vertices:
        (hips if v.co.z < 0.95 else arm_vg).add([v.index], 1.0, "REPLACE")
    mod = mesh.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    mesh.parent = arm
    return mesh


def build_action(arm):
    scene = bpy.context.scene
    scene.render.fps = 30
    scene.frame_start, scene.frame_end = 1, 31
    action = bpy.data.actions.new("fixture_walk")
    arm.animation_data_create()
    arm.animation_data.action = action
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
    hips_rest = arm.data.bones["mixamorig:Hips"].matrix_local.copy()

    for frame in range(1, 32):
        t = (frame - 1) / 30.0            # 0..1 over the clip
        phase = t * math.tau              # one full stride cycle
        scene.frame_set(frame)
        # Hips: 1.5 m forward travel + sway + bob (root motion!).
        target = Vector((0.06 * math.sin(phase),
                         -1.5 * t,
                         1.00 + 0.05 * math.sin(2.0 * phase)))
        delta = target - hips_rest.translation
        pb = arm.pose.bones["mixamorig:Hips"]
        pb.matrix = Matrix.Translation(delta) @ hips_rest
        bpy.context.view_layer.update()
        pb.keyframe_insert("location", frame=frame)
        pb.keyframe_insert("rotation_quaternion", frame=frame)
        # Spine1 twist only: Spine/Spine2 stay put, so the merge
        # into Chest is measurable after conversion.
        twist = Quaternion(Vector((0, 1, 0)), 0.35 * math.sin(phase))
        pb = arm.pose.bones["mixamorig:Spine1"]
        pb.rotation_quaternion = twist
        pb.keyframe_insert("rotation_quaternion", frame=frame)
        # Limb swing about each bone's local X.
        for name, sign in (("mixamorig:LeftArm", 1), ("mixamorig:RightArm", -1),
                           ("mixamorig:LeftUpLeg", -1),
                           ("mixamorig:RightUpLeg", 1)):
            pb = arm.pose.bones[name]
            pb.rotation_quaternion = Quaternion(
                Vector((1, 0, 0)), sign * 0.5 * math.sin(phase))
            pb.keyframe_insert("rotation_quaternion", frame=frame)
    scene.frame_set(1)
    return action


def main(argv):
    parser = argparse.ArgumentParser(
        description="Generate the hand-made Mixamo-naming fixture "
                    "(no real Mixamo data; see docs/mixamo-import.md).")
    parser.add_argument("--format", choices=("fbx", "glb"), default="fbx")
    parser.add_argument("--output", help="default: assets/"
                        "mixamo_incoming/fixture_walk.<format>")
    parser.add_argument("--allow-any-output", action="store_true",
                        help="allow writing outside the gitignored "
                             "incoming folder / /tmp")
    args = parser.parse_args(argv)

    if bpy is None:
        print("Run me with Blender: blender --background --python "
              "tools/blender/make_mixamo_fixture.py")
        return 2
    out = os.path.abspath(args.output) if args.output else os.path.join(
        INCOMING, "fixture_walk." + args.format)
    p = os.path.realpath(out)
    allowed = any(p.startswith(os.path.realpath(b) + os.sep)
                  for b in (INCOMING, "/tmp"))
    if not allowed and not args.allow_any_output:
        print("[mixamo-fixture] ERROR: refusing to write fixture "
              "binary to %s (keep it gitignored: assets/"
              "mixamo_incoming/ or /tmp)" % out)
        return 1

    bpy.ops.wm.read_factory_settings(use_empty=True)
    arm = build_armature()
    build_mesh(arm)
    build_action(arm)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    if args.format == "fbx":
        # Y-up FBX with leaf bones, like a Mixamo download.
        bpy.ops.export_scene.fbx(
            filepath=out, object_types={"ARMATURE", "MESH"},
            # use_all_actions: without it the exporter writes no
            # take at all for a plain assigned action (measured).
            bake_anim=True, bake_anim_use_all_actions=True,
            add_leaf_bones=True, use_armature_deform_only=False,
            axis_forward="-Z", axis_up="Y")
    else:
        bpy.ops.export_scene.gltf(
            filepath=out, export_format="GLB", export_animations=True)
    log("wrote %s (%d bytes, hand-made fixture, NOT Mixamo data)"
        % (out, os.path.getsize(out)))
    return 0


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    sys.exit(main(argv))
