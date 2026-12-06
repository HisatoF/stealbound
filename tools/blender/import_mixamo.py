# STEALBOUND Mixamo intake converter (iteration 17, future-use only).
#
#   blender --background --python tools/blender/import_mixamo.py -- \
#       --input assets/mixamo_incoming/slash.fbx --slot slash
#
# Takes ONE locally downloaded Mixamo clip (FBX / glTF / GLB), renames
# its mixamorig:* skeleton onto the STEALBOUND standard skeleton,
# strips root motion (Hips pinned horizontally, vertical kept), and
# writes a GLB named after the clip slot into the gitignored local
# folder assets/mixamo_incoming/converted/<slot>.glb.
#
# LICENCE / REPO RULES (see docs/mixamo-import.md):
# - Mixamo assets may be embedded in a game, but the raw files must
#   not be redistributed. In this project BOTH the raw downloads and
#   the converted GLBs are local-only: never commit them, never put
#   them in the public GitHub repo or the Web (Pages) mirror.
# - This script therefore refuses to write converted output anywhere
#   inside the repo except assets/mixamo_incoming/ (gitignored),
#   unless --allow-any-output is passed explicitly. /tmp is allowed
#   for throwaway checks.
# - Nothing in the game loads these files yet; this is only the
#   intake port for a future iteration.
#
# How it works: every action is sampled frame by frame in armature
# space, the skeleton is renamed/pruned, and the sampled pose
# matrices are baked back onto the standard skeleton. Baking (rather
# than renaming fcurves) is what lets mixamorig:Spine1 be folded
# into Chest: the standard skeleton has Spine + Chest where Mixamo
# has Spine + Spine1 + Spine2, so Spine1 is removed and its motion
# survives inside Chest's baked world-space pose. Finger bones and
# *_End leaf bones are pruned the same way (children keep their
# sampled world pose). A Root bone is added above Hips if the
# source has none.
#
# Verify a converted file without converting again:
#   blender --background --python tools/blender/import_mixamo.py -- \
#       --inspect assets/mixamo_incoming/converted/slash.glb

import argparse
import math
import os
import re
import sys

# Clip slots the game expects to fill from Mixamo eventually.
# One slot = one source clip file; extra takes in the same file are
# exported as <slot>_2, <slot>_3, ...
SLOTS = [
    "idle", "hover", "walk", "run",
    "slash", "sweep", "thrust", "slam", "bash", "shove",
    "cast", "throw",
    "charge_windup", "charge", "leap",
    "hit", "stagger", "down", "getup", "roar", "death",
]

# STEALBOUND standard skeleton (22 bones).
STANDARD_BONES = [
    "Root", "Hips", "Spine", "Chest", "Neck", "Head",
    "LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand",
    "RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand",
    "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes",
    "RightUpperLeg", "RightLowerLeg", "RightFoot", "RightToes",
]

# Mixamo bone name (after stripping the "mixamorig:" prefix) ->
# standard bone name. Spine1 is intentionally absent: it is merged
# into Chest by the bake (or becomes Chest itself when a source
# rig has no Spine2). Root is added by this script when missing.
BONE_MAP = {
    "Hips": "Hips",
    "Spine": "Spine",
    "Spine2": "Chest",
    "Neck": "Neck",
    "Head": "Head",
    "LeftShoulder": "LeftShoulder",
    "LeftArm": "LeftUpperArm",
    "LeftForeArm": "LeftLowerArm",
    "LeftHand": "LeftHand",
    "RightShoulder": "RightShoulder",
    "RightArm": "RightUpperArm",
    "RightForeArm": "RightLowerArm",
    "RightHand": "RightHand",
    "LeftUpLeg": "LeftUpperLeg",
    "LeftLeg": "LeftLowerLeg",
    "LeftFoot": "LeftFoot",
    "LeftToeBase": "LeftToes",
    "LeftToe": "LeftToes",
    "RightUpLeg": "RightUpperLeg",
    "RightLeg": "RightLowerLeg",
    "RightFoot": "RightFoot",
    "RightToeBase": "RightToes",
    "RightToe": "RightToes",
}

# Bones dropped by default: finger chains and leaf/end bones carry
# no gameplay motion. --keep-fingers keeps the finger chains
# (renamed, prefix stripped); *_End leaves are always dropped.
FINGER_RE = re.compile(
    r"^(Left|Right)Hand(Thumb|Index|Middle|Ring|Pinky)\d*$")

PREFIX_RE = re.compile(r"^(?:mixamorig\d*[:_]?|Armature\|)")

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, "..", ".."))
INCOMING = os.path.join(REPO, "assets", "mixamo_incoming")


def strip_prefix(name):
    """'mixamorig:LeftArm' / 'mixamorigLeftArm' -> 'LeftArm'."""
    return PREFIX_RE.sub("", name)


def output_allowed(path):
    """Converted Mixamo data may only land in the gitignored
    incoming folder or /tmp (see licence note at the top)."""
    p = os.path.realpath(path)
    for base in (os.path.realpath(INCOMING), "/tmp"):
        if p == base or p.startswith(base + os.sep):
            return True
    return False


try:
    import bpy
    from mathutils import Matrix, Vector
except ImportError:  # plain python3: constants above stay importable
    bpy = None


def log(msg):
    print("[mixamo-import] " + msg, flush=True)


def fail(msg):
    print("[mixamo-import] ERROR: " + msg, flush=True)
    sys.exit(1)


# ------------------------------------------------------------------ import

def import_file(path):
    ext = os.path.splitext(path)[1].lower()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if ext == ".fbx":
        # the FBX importer sets the scene fps from the file
        bpy.ops.import_scene.fbx(filepath=path)
    elif ext in (".glb", ".gltf"):
        # glTF times are seconds; the importer converts them to
        # frames at the current scene fps (24 by default), so set
        # 30 first or a 30 fps Mixamo clip gets sampled at 24
        bpy.context.scene.render.fps = 30
        bpy.ops.import_scene.gltf(filepath=path)
    else:
        fail("unsupported input extension %r (want .fbx/.glb/.gltf)" % ext)


def pick_armature():
    """The armature with the most Mixamo/standard bones wins."""
    best, best_score = None, -1
    for ob in bpy.data.objects:
        if ob.type != "ARMATURE":
            continue
        score = sum(
            1 for b in ob.data.bones
            if strip_prefix(b.name) in BONE_MAP
            or strip_prefix(b.name) in STANDARD_BONES)
        if score > best_score:
            best, best_score = ob, score
    if best is None or best_score == 0:
        fail("no armature with mixamorig:* bones found in input")
    return best


def kept_meshes(arm):
    out = []
    for ob in bpy.data.objects:
        if ob.type != "MESH":
            continue
        for mod in ob.modifiers:
            if mod.type == "ARMATURE" and mod.object is arm:
                out.append(ob)
                break
    return out


def delete_other_objects(arm, meshes):
    keep = {arm.name} | {m.name for m in meshes}
    for ob in list(bpy.data.objects):
        if ob.name not in keep:
            bpy.data.objects.remove(ob, do_unlink=True)


# ------------------------------------------------------------------ classify

def classify(arm, keep_fingers, prune_extra):
    """Split source bones into kept (orig -> new name), merged and
    pruned lists. Unknown non-standard bones are kept as extras
    (prefix stripped) unless prune_extra, so skinned props survive."""
    stripped = {b.name: strip_prefix(b.name) for b in arm.data.bones}
    present = set(stripped.values())
    bone_map = dict(BONE_MAP)
    if "Spine2" not in present and "Spine1" in present:
        bone_map["Spine1"] = "Chest"  # no Spine2: Spine1 is the chest

    kept, merged, pruned, extras = {}, [], [], []
    for orig, name in stripped.items():
        if name in bone_map:
            kept[orig] = bone_map[name]
        elif name in STANDARD_BONES:
            kept[orig] = name
        elif name == "Spine1":
            merged.append(orig)  # folded into Chest by the bake
        elif name.lower().endswith("_end"):
            # HeadTop_End / Toe_End, plus FBX-imported leaf bones
            # which arrive as *_end (lowercase, measured on fixture)
            pruned.append(orig)
        elif FINGER_RE.match(name) and not keep_fingers:
            pruned.append(orig)
        elif prune_extra:
            pruned.append(orig)
        else:
            kept[orig] = name
            extras.append(orig)

    seen = {}
    for orig, new in kept.items():
        if new in seen:
            fail("bones %r and %r both map to %r; refusing to guess"
                 % (seen[new], orig, new))
        seen[new] = orig
    if "Hips" not in seen:
        fail("no Hips bone found (bones: %s)"
             % ", ".join(sorted(stripped.values())))
    return kept, merged, pruned, extras


# ------------------------------------------------------------------ sampling

def sample_actions(arm, kept):
    """Record every action as per-frame armature-space pose
    matrices of the kept bones, plus the Hips world position
    (for the horizontal pin)."""
    if not arm.animation_data or not bpy.data.actions:
        fail("input contains no animation action to convert")
    hips_orig = next(o for o, n in kept.items() if n == "Hips")
    actions = []
    for action in list(bpy.data.actions):
        arm.animation_data.action = action
        f0 = int(math.ceil(action.frame_range[0]))
        f1 = int(math.floor(action.frame_range[1]))
        frames = []
        for f in range(f0, f1 + 1):
            bpy.context.scene.frame_set(f)
            bpy.context.view_layer.update()
            mats = {o: arm.pose.bones[o].matrix.copy() for o in kept}
            hips_world = arm.matrix_world @ arm.pose.bones[hips_orig].head
            frames.append((f, mats, hips_world.copy()))
        actions.append({"source_name": action.name, "frames": frames})
        log("sampled action %r: frames %d..%d" % (action.name, f0, f1))
    arm.animation_data.action = None
    return actions


# ------------------------------------------------------------------ skeleton

def rebuild_skeleton(arm, kept, pruned, merged):
    """Rename kept bones to standard names, delete pruned/merged
    bones (kept children reparent to the nearest kept ancestor),
    and add a Root bone above Hips when the source has none."""
    drop = set(pruned) | set(merged)
    # nearest kept ancestor for every kept bone (original names)
    new_parent = {}
    for orig in kept:
        p = arm.data.bones[orig].parent
        while p is not None and p.name in drop:
            p = p.parent
        new_parent[orig] = p.name if p is not None else None

    bpy.context.view_layer.objects.active = arm
    arm.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.data.edit_bones
    for orig in kept:
        bone = eb[orig]
        bone.use_connect = False
        bone.parent = eb[new_parent[orig]] if new_parent[orig] else None
    for orig in drop:
        eb.remove(eb[orig])
    for orig, new in kept.items():
        if orig != new:
            eb[orig].name = new

    added_root = False
    if "Root" not in eb:
        # Root sits at the armature origin, pointing along world up
        # expressed in armature space (FBX imports are Y-up inside).
        up = (arm.matrix_world.to_3x3().inverted()
              @ Vector((0.0, 0.0, 1.0))).normalized()
        hips = eb["Hips"]
        length = max(0.1, hips.head.length * 0.1)
        root = eb.new("Root")
        root.head = Vector((0.0, 0.0, 0.0))
        root.tail = up * length
        hips.use_connect = False
        hips.parent = root
        added_root = True
    bpy.ops.object.mode_set(mode="OBJECT")
    return added_root


def rename_vertex_groups(meshes, kept, pruned, merged):
    drop = set(pruned) | set(merged)
    for mesh in meshes:
        for vg in list(mesh.vertex_groups):
            if vg.name in kept:
                vg.name = kept[vg.name]
            elif vg.name in drop:
                mesh.vertex_groups.remove(vg)


# ------------------------------------------------------------------ baking

def bone_depth_order(arm):
    order = []

    def walk(bone, depth):
        order.append((depth, bone.name))
        for c in bone.children:
            walk(c, depth + 1)

    for b in arm.data.bones:
        if b.parent is None:
            walk(b, 0)
    return [name for _, name in sorted(order)]


def bake_actions(arm, kept, actions, slot, strip_root, pin_origin):
    """Write the sampled poses back as new actions on the standard
    skeleton. With strip_root, Hips is pinned to its first-frame
    world XY (or the origin with pin_origin) and a pre-existing
    Root bone is pinned to its rest position; vertical motion is
    always kept. Returns per-action pin statistics."""
    for old in list(bpy.data.actions):
        bpy.data.actions.remove(old)
    order = bone_depth_order(arm)
    inv_world3 = arm.matrix_world.to_3x3().inverted()
    root_rest = (arm.data.bones["Root"].matrix_local.translation.copy()
                 if "Root" in arm.data.bones else None)
    stats = []

    for i, data in enumerate(actions):
        name = slot if i == 0 else "%s_%d" % (slot, i + 1)
        action = bpy.data.actions.new(name)
        arm.animation_data_create()
        arm.animation_data.action = action
        for pb in arm.pose.bones:
            pb.rotation_mode = "QUATERNION"

        frames = data["frames"]
        ref = Vector((0.0, 0.0)) if pin_origin else frames[0][2].xy.copy()
        max_dev, z_min, z_max = 0.0, 1e9, -1e9
        for frame, mats, hips_world in frames:
            bpy.context.scene.frame_set(frame)
            z_min = min(z_min, hips_world.z)
            z_max = max(z_max, hips_world.z)
            delta_world = Vector(
                (ref.x - hips_world.x, ref.y - hips_world.y, 0.0))
            max_dev = max(max_dev, delta_world.xy.length)
            delta_arm = inv_world3 @ delta_world
            for new_name in order:
                orig = next((o for o, n in kept.items()
                             if n == new_name), None)
                pb = arm.pose.bones[new_name]
                if orig is None:
                    continue  # added Root: stays at rest, no keys
                target = mats[orig].copy()
                if strip_root and new_name == "Hips":
                    target.translation += delta_arm
                elif strip_root and new_name == "Root" and root_rest:
                    target.translation = root_rest.copy()
                pb.matrix = target
                bpy.context.view_layer.update()
                pb.keyframe_insert("location", frame=frame)
                pb.keyframe_insert("rotation_quaternion", frame=frame)
        stats.append({"name": name, "frames": len(frames),
                      "pin_travel": max_dev,
                      "hips_z": (z_min, z_max)})
        log("baked action %r (%d frames, hips horizontal travel "
            "%.3f m %s, hips world Z %.3f..%.3f)"
            % (name, len(frames), max_dev,
               "removed" if strip_root else "kept", z_min, z_max))
    return stats


# ------------------------------------------------------------------ inspect

def inspect(path):
    import_file(path)
    arm = pick_armature()
    names = sorted(b.name for b in arm.data.bones)
    print("[mixamo-inspect] file: %s" % path)
    print("[mixamo-inspect] armature: %s (scale %s)"
          % (arm.name, tuple(round(s, 4) for s in arm.scale)))
    print("[mixamo-inspect] bones (%d): %s" % (len(names), ", ".join(names)))
    print("[mixamo-inspect] mixamorig leftovers: %s"
          % ([n for n in names if "mixamorig" in n] or "none"))
    missing = [b for b in STANDARD_BONES if b not in names]
    print("[mixamo-inspect] standard bones missing: %s"
          % (missing or "none"))
    for mesh in kept_meshes(arm):
        print("[mixamo-inspect] mesh %s vertex groups: %s"
              % (mesh.name,
                 ", ".join(sorted(g.name for g in mesh.vertex_groups))))
    hips = next((b.name for b in arm.data.bones
                 if strip_prefix(b.name) == "Hips"), None)
    for action in bpy.data.actions:
        arm.animation_data_create()
        arm.animation_data.action = action
        f0 = int(math.ceil(action.frame_range[0]))
        f1 = int(math.floor(action.frame_range[1]))
        xs, ys, zs, chest_quats = [], [], [], []
        for f in range(f0, f1 + 1):
            bpy.context.scene.frame_set(f)
            bpy.context.view_layer.update()
            if hips:
                w = arm.matrix_world @ arm.pose.bones[hips].head
                xs.append(w.x)
                ys.append(w.y)
                zs.append(w.z)
            if "Chest" in arm.pose.bones:
                chest_quats.append(
                    arm.pose.bones["Chest"].matrix.to_quaternion())
        fps = bpy.context.scene.render.fps
        print("[mixamo-inspect] action %r frames %d..%d @%dfps "
              "(%.3f s)" % (action.name, f0, f1, fps,
                            (action.frame_range[1]
                             - action.frame_range[0]) / fps))
        if xs:
            print("[mixamo-inspect]   hips world X %.4f..%.4f "
                  "Y %.4f..%.4f Z %.4f..%.4f"
                  % (min(xs), max(xs), min(ys), max(ys),
                     min(zs), max(zs)))
        if len(chest_quats) > 1:
            swing = max(chest_quats[0].rotation_difference(q).angle
                        for q in chest_quats)
            print("[mixamo-inspect]   chest world rotation swing "
                  "from first frame: %.4f rad" % swing)


# ------------------------------------------------------------------ main

def convert(args):
    if args.slot not in SLOTS:
        fail("unknown slot %r; slots are: %s"
             % (args.slot, ", ".join(SLOTS)))
    src = os.path.abspath(args.input)
    if not os.path.isfile(src):
        fail("input not found: %s" % src)
    out = os.path.abspath(args.output) if args.output else os.path.join(
        INCOMING, "converted", args.slot + ".glb")
    if os.path.realpath(out) == os.path.realpath(src):
        fail("output would overwrite the input file")
    if not output_allowed(out) and not args.allow_any_output:
        fail("refusing to write converted Mixamo data to %s\n"
             "Converted files are local-only (licence): keep them "
             "under assets/mixamo_incoming/ or /tmp, or pass "
             "--allow-any-output if you really mean it." % out)

    import_file(src)
    arm = pick_armature()
    meshes = [] if args.no_mesh else kept_meshes(arm)
    delete_other_objects(arm, meshes)
    log("input %s: armature %r, %d bones, %d skinned mesh(es) kept"
        % (src, arm.name, len(arm.data.bones), len(meshes)))

    kept, merged, pruned, extras = classify(
        arm, args.keep_fingers, args.prune_extra)
    log("mapped: %s" % ", ".join(
        "%s->%s" % (strip_prefix(o), n)
        for o, n in sorted(kept.items(), key=lambda kv: kv[1])
        if strip_prefix(o) != n))
    if merged:
        log("merged into Chest by bake: %s" % ", ".join(merged))
    if pruned:
        log("pruned: %s" % ", ".join(sorted(pruned)))
    if extras:
        log("non-standard extras kept (prefix stripped): %s"
            % ", ".join(sorted(extras)))
    missing = [b for b in STANDARD_BONES
               if b not in kept.values() and b != "Root"]
    if missing:
        log("WARNING standard bones missing from source: %s" % missing)

    actions = sample_actions(arm, kept)
    added_root = rebuild_skeleton(arm, kept, pruned, merged)
    log("Root bone %s" % ("added above Hips" if added_root
                          else "already present in source"))
    rename_vertex_groups(meshes, kept, pruned, merged)
    bake_actions(arm, kept, actions, args.slot,
                 strip_root=(args.root_motion == "strip"),
                 pin_origin=args.pin_origin)

    first = actions[0]["frames"]
    bpy.context.scene.frame_start = first[0][0]
    bpy.context.scene.frame_end = first[-1][0]
    os.makedirs(os.path.dirname(out), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=out,
        export_format="GLB",
        export_animations=True,
        # keep every baked key; do not let the exporter thin the
        # pin/bake out (files are local-only, size is secondary)
        export_optimize_animation_size=False,
        # one clip named exactly after the slot (no "_Armature"
        # suffix from per-object splitting), starting at t=0
        export_anim_scene_split_object=False,
        export_anim_slide_to_zero=True,
    )
    log("wrote %s (%d bytes) -- LOCAL ONLY, do not commit"
        % (out, os.path.getsize(out)))


def main(argv):
    parser = argparse.ArgumentParser(
        description="Convert one local Mixamo clip to the STEALBOUND "
                    "standard skeleton (see docs/mixamo-import.md).")
    parser.add_argument("--input", help="source .fbx/.glb/.gltf in "
                        "assets/mixamo_incoming/")
    parser.add_argument("--slot", help="clip slot name, one of: "
                        + ", ".join(SLOTS))
    parser.add_argument("--output", help="default: assets/"
                        "mixamo_incoming/converted/<slot>.glb")
    parser.add_argument("--root-motion", choices=("strip", "keep"),
                        default="strip",
                        help="strip (default): pin Hips horizontally, "
                             "keep vertical; keep: leave as authored")
    parser.add_argument("--pin-origin", action="store_true",
                        help="pin Hips XY to the world origin instead "
                             "of its first-frame position")
    parser.add_argument("--keep-fingers", action="store_true",
                        help="keep finger bones (default: prune)")
    parser.add_argument("--prune-extra", action="store_true",
                        help="also drop unknown non-standard bones "
                             "(default: keep, prefix stripped)")
    parser.add_argument("--no-mesh", action="store_true",
                        help="drop skinned meshes, export skeleton "
                             "+ animation only")
    parser.add_argument("--allow-any-output", action="store_true",
                        help="override the local-only output guard")
    parser.add_argument("--inspect", metavar="FILE",
                        help="report bones/actions/hips travel of a "
                             "file and exit (no conversion)")
    args = parser.parse_args(argv)

    if bpy is None:
        print("Run me with Blender: blender --background --python "
              "tools/blender/import_mixamo.py -- --help")
        return 2
    if args.inspect:
        inspect(os.path.abspath(args.inspect))
        return 0
    if not args.input or not args.slot:
        parser.error("--input and --slot are required "
                     "(or use --inspect)")
    convert(args)
    return 0


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    sys.exit(main(argv))
