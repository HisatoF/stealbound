# STEALBOUND procedural PBR texture baker.
#
#   blender --background --python tools/blender/bake_textures.py
#
# Builds procedural node materials (weathered stone, worn metal,
# paving slabs, cloth, leather) on a 2x2 m plane and bakes three
# maps per set via Cycles EMIT bakes (albedo / roughness / height),
# sampling the noise in mirror-folded UV space so every map tiles
# seamlessly under plain repeat wrapping. Height maps are turned
# into tangent-space normal maps by height_to_normal.py (numpy).
#
# Outputs (assets/textures/):
#   <set>_albedo.jpg  <set>_rough.jpg  <set>_height.png
# for sets: stone (2048), stone1k (1024), metal (2048),
# metal1k (1024), paving (2048), cloth (1024), leather (1024).
#
# The Godot side (scripts/tex_lib.gd) loads these and builds the
# StandardMaterial3D set; material colours in game code do the
# tinting, so the bakes stay near-neutral in hue.

import bpy
import os
import sys

OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "textures")
OUT_DIR = os.path.normpath(OUT_DIR)

# Per-set albedo gains applied at bake time (see bake_set): the
# builders author dark; the gain restores physical reflectance.
ALBEDO_GAINS = {"stone": 2.1, "metal": 1.65, "paving": 1.9, "cloth": 2.5, "leather": 2.4}

# ---------------------------------------------------------------- node helpers

def N(tree, t):
    return tree.nodes.new(t)

def L(tree, a, b):
    tree.links.new(a, b)

def _set_in(node, idx, v):
    if hasattr(v, "node"):  # a socket
        return v
    node.inputs[idx].default_value = v
    return None

def math2(tree, op, a, b):
    n = N(tree, "ShaderNodeMath")
    n.operation = op
    sa = _set_in(n, 0, a)
    if sa is not None:
        L(tree, sa, n.inputs[0])
    sb = _set_in(n, 1, b)
    if sb is not None:
        L(tree, sb, n.inputs[1])
    return n.outputs[0]

def math1(tree, op, a):
    n = N(tree, "ShaderNodeMath")
    n.operation = op
    sa = _set_in(n, 0, a)
    if sa is not None:
        L(tree, sa, n.inputs[0])
    return n.outputs[0]

def clamp01(tree, v):
    return math2(tree, "MINIMUM", math2(tree, "MAXIMUM", v, 0.0), 1.0)

def lerp(tree, fac, a, b):
    return math2(tree, "ADD", a, math2(tree, "MULTIPLY", math2(tree, "SUBTRACT", b, a), fac))

def rgb(tree, c):
    n = N(tree, "ShaderNodeRGB")
    n.outputs[0].default_value = (c[0], c[1], c[2], 1.0)
    return n.outputs[0]

def mixc(tree, fac, a, b, blend="MIX"):
    n = N(tree, "ShaderNodeMixRGB")
    n.blend_type = blend
    if hasattr(fac, "node"):
        L(tree, fac, n.inputs[0])
    else:
        n.inputs[0].default_value = fac
    for idx, v in ((1, a), (2, b)):
        if hasattr(v, "node"):
            L(tree, v, n.inputs[idx])
        else:
            n.inputs[idx].default_value = (v[0], v[1], v[2], 1.0)
    return n.outputs[0]

def gray(tree, v):
    """Float socket -> grayscale colour socket."""
    n = N(tree, "ShaderNodeCombineXYZ")
    for i in range(3):
        if hasattr(v, "node"):
            L(tree, v, n.inputs[i])
    return n.outputs[0]

def noise(tree, vec, scale, detail=5.0, rough=0.7):
    n = N(tree, "ShaderNodeTexNoise")
    n.noise_dimensions = "3D"
    if vec is not None:
        L(tree, vec, n.inputs["Vector"])
    n.inputs["Scale"].default_value = scale
    n.inputs["Detail"].default_value = detail
    n.inputs["Roughness"].default_value = rough
    return n.outputs["Fac"], n.outputs["Color"]

def voro(tree, vec, scale, feature="F1"):
    n = N(tree, "ShaderNodeTexVoronoi")
    n.voronoi_dimensions = "3D"
    try:
        n.feature = feature
    except Exception:
        pass
    if vec is not None:
        L(tree, vec, n.inputs["Vector"])
    n.inputs["Scale"].default_value = scale
    n.inputs["Randomness"].default_value = 1.0
    # DISTANCE_TO_EDGE has no Color output in Blender 4.2.
    col = n.outputs["Color"] if "Color" in n.outputs else None
    return n.outputs["Distance"], col

def ramp(tree, inp, stops):
    """stops: [(pos, value_float_or_rgb), ...] -> colour socket."""
    n = N(tree, "ShaderNodeValToRGB")
    if hasattr(inp, "node"):
        L(tree, inp, n.inputs["Fac"])
    cr = n.color_ramp
    first = stops[0]
    cr.elements[0].position = first[0]
    cr.elements[0].color = _as_rgba(first[1])
    if len(stops) > 1:
        last = stops[-1]
        cr.elements[1].position = last[0]
        cr.elements[1].color = _as_rgba(last[1])
        for pos, val in stops[1:-1]:
            e = cr.elements.new(pos)
            e.color = _as_rgba(val)
    return n.outputs["Color"]

def _as_rgba(v):
    if isinstance(v, (int, float)):
        return (v, v, v, 1.0)
    return (v[0], v[1], v[2], 1.0)

def lum(tree, col):
    n = N(tree, "ShaderNodeRGBToBW")
    L(tree, col, n.inputs["Color"])
    return n.outputs["Val"]

def vscale(tree, vec, s):
    n = N(tree, "ShaderNodeVectorMath")
    n.operation = "SCALE"
    L(tree, vec, n.inputs[0])
    n.inputs["Scale"].default_value = s
    return n.outputs["Vector"]

def folded_uv(tree):
    """UV folded into a triangle wave (0->1->0 per axis): sampling
    procedural noise here makes the baked image mirror-tile."""
    tc = N(tree, "ShaderNodeTexCoord")
    sep = N(tree, "ShaderNodeSeparateXYZ")
    L(tree, tc.outputs["UV"], sep.inputs["Vector"])
    outs = []
    for i in range(2):
        f = math1(tree, "ABSOLUTE", math2(tree, "SUBTRACT",
                    math2(tree, "MULTIPLY", sep.outputs[i], 2.0), 1.0))
        outs.append(math2(tree, "SUBTRACT", 1.0, f))
    comb = N(tree, "ShaderNodeCombineXYZ")
    L(tree, outs[0], comb.inputs["X"])
    L(tree, outs[1], comb.inputs["Y"])
    comb.inputs["Z"].default_value = 0.37  # fixed slice of the 3D noise
    return comb.outputs["Vector"], sep

# ---------------------------------------------------------------- material graphs
# Each builder returns (albedo_col, rough_float, height_float) sockets.

def build_stone(tree, F):
    large, _ = noise(tree, F, 3.0, 5.0, 0.75)
    grain, _ = noise(tree, F, 26.0, 4.0, 0.6)
    fine, _ = noise(tree, F, 90.0, 2.0, 0.5)
    edge, cell_col = voro(tree, F, 5.0, "DISTANCE_TO_EDGE")
    if cell_col is None:
        _, cell_col = voro(tree, F, 5.0, "F1")
    crack = ramp(tree, edge, [(0.0, 0.0), (0.045, 0.0), (0.11, 1.0)])
    crack = lum(tree, crack)  # 0 inside a crack, 1 on solid rock
    cell_lum = lum(tree, cell_col)
    # Vertical weathering streaks: noise stretched along Y.
    streak_uv = vscale(tree, F, 1.0)
    streak, _ = noise(tree, streak_uv, 7.0, 3.0, 0.8)
    # Height: solid mass minus cracks, plus grain.
    height = math2(tree, "SUBTRACT",
                   math2(tree, "ADD", 0.52,
                         math2(tree, "ADD",
                               math2(tree, "MULTIPLY", large, 0.22),
                               math2(tree, "MULTIPLY", grain, 0.10))),
                   math2(tree, "MULTIPLY", math2(tree, "SUBTRACT", 1.0, crack), 0.34))
    height = math2(tree, "ADD", height, math2(tree, "MULTIPLY", fine, 0.03))
    # Base rock colour from the large mottling + per-cell face tint.
    base = ramp(tree, large, [(0.0, (0.135, 0.145, 0.175)), (0.45, (0.235, 0.245, 0.285)),
                              (0.75, (0.315, 0.325, 0.365)), (1.0, (0.38, 0.385, 0.42))])
    tint = lerp(tree, cell_lum, 0.92, 1.10)
    alb = mixc(tree, tint, (0, 0, 0), base, "MULTIPLY") if False else None
    # multiply colour by scalar tint: use MixRGB MULTIPLY with gray(tint)
    alb = mixc(tree, 1.0, base, gray(tree, tint), "MULTIPLY")
    # Streak darkening.
    alb = mixc(tree, 1.0, alb, gray(tree, lerp(tree, streak, 0.86, 1.02)), "MULTIPLY")
    # Grain shading.
    alb = mixc(tree, 1.0, alb, gray(tree, lerp(tree, grain, 0.88, 1.08)), "MULTIPLY")
    # Moss in the low, cracked places: a second broad noise gates it.
    moss_gate, _ = noise(tree, F, 2.2, 3.0, 0.7)
    moss = clamp01(tree, math2(tree, "MULTIPLY",
                               math2(tree, "SUBTRACT", moss_gate, 0.38),
                               math2(tree, "SUBTRACT", 1.0, height)))
    moss = math2(tree, "MULTIPLY", moss, 1.6)
    alb = mixc(tree, moss, alb, (0.085, 0.13, 0.055))
    # AO folded into albedo: cracks and pits go dark.
    alb = mixc(tree, 1.0, alb, gray(tree, lerp(tree, height, 0.55, 1.05)), "MULTIPLY")
    # Roughness: rough rock, moss rougher, worn cell faces a touch smoother.
    rough = clamp01(tree, math2(tree, "ADD", 0.84,
                                math2(tree, "ADD",
                                      math2(tree, "MULTIPLY", grain, 0.12),
                                      math2(tree, "MULTIPLY", moss, 0.12))))
    return {"albedo": alb, "rough": rough, "height": clamp01(tree, height)}

def build_metal(tree, F):
    mottle, _ = noise(tree, F, 4.0, 5.0, 0.7)
    grain, _ = noise(tree, F, 42.0, 3.0, 0.6)
    edge, cell_col = voro(tree, F, 5.0, "DISTANCE_TO_EDGE")
    if cell_col is None:
        _, cell_col = voro(tree, F, 5.0, "F1")
    cell_lum = lum(tree, cell_col)
    dist1, _ = voro(tree, F, 5.0, "F1")
    # Dents: soft bowls at cell centres.
    dent = clamp01(tree, math2(tree, "SUBTRACT", 1.0, math2(tree, "MULTIPLY", dist1, 2.6)))
    dent = math2(tree, "MULTIPLY", dent, dent)
    # Edge wear: a THIN polished rim at the plate borders only --
    # a wide band (1-9*edge) tiled as stained glass, not metal.
    wear = clamp01(tree, math2(tree, "SUBTRACT", 1.0, math2(tree, "MULTIPLY", edge, 38.0)))
    # Scratches: very anisotropic noise, thresholded.
    scr_uv_node = N(tree, "ShaderNodeSeparateXYZ")
    L(tree, F, scr_uv_node.inputs["Vector"])
    comb = N(tree, "ShaderNodeCombineXYZ")
    L(tree, math2(tree, "MULTIPLY", scr_uv_node.outputs["X"], 14.0), comb.inputs["X"])
    L(tree, math2(tree, "MULTIPLY", scr_uv_node.outputs["Y"], 0.8), comb.inputs["Y"])
    comb.inputs["Z"].default_value = 0.11
    scr, _ = noise(tree, comb.outputs["Vector"], 6.0, 2.0, 0.9)
    scratch = clamp01(tree, math2(tree, "MULTIPLY", math2(tree, "SUBTRACT", scr, 0.72), 6.0))
    # Rust: broad blotches, stronger in the dents.
    rust_gate, _ = noise(tree, F, 3.2, 4.0, 0.75)
    rust = clamp01(tree, math2(tree, "MULTIPLY",
                               math2(tree, "SUBTRACT", rust_gate, 0.52),
                               math2(tree, "ADD", 1.4, math2(tree, "MULTIPLY", dent, 1.2))))
    rust = math2(tree, "MULTIPLY", rust, 2.2)
    # Albedo.
    base = ramp(tree, mottle, [(0.0, (0.155, 0.17, 0.205)), (0.5, (0.235, 0.255, 0.30)),
                               (1.0, (0.315, 0.335, 0.385))])
    alb = mixc(tree, 1.0, base, gray(tree, lerp(tree, cell_lum, 0.90, 1.08)), "MULTIPLY")
    alb = mixc(tree, 1.0, alb, gray(tree, lerp(tree, grain, 0.90, 1.06)), "MULTIPLY")
    alb = mixc(tree, wear, alb, (0.52, 0.56, 0.62))          # polished edges
    alb = mixc(tree, scratch, alb, (0.58, 0.61, 0.66))       # bright scratches
    rust_col = ramp(tree, grain, [(0.0, (0.20, 0.085, 0.03)), (0.6, (0.36, 0.16, 0.055)),
                                  (1.0, (0.48, 0.24, 0.09))])
    alb = mixc(tree, rust, alb, rust_col)
    alb = mixc(tree, 1.0, alb, gray(tree, lerp(tree, dent, 1.0, 0.78)), "MULTIPLY")  # dent AO
    # Height.
    height = math2(tree, "ADD", 0.52,
                   math2(tree, "ADD",
                         math2(tree, "MULTIPLY", grain, 0.05),
                         math2(tree, "ADD",
                               math2(tree, "MULTIPLY", rust, 0.05),
                               math2(tree, "ADD",
                                     math2(tree, "MULTIPLY", dent, -0.22),
                                     math2(tree, "MULTIPLY", scratch, -0.06)))))
    # Roughness: steel mid, edges/scratches polished, rust dead rough.
    rough = lerp(tree, wear, lerp(tree, scratch, 0.46, 0.30), 0.28)
    rough = math2(tree, "ADD", rough, math2(tree, "MULTIPLY", grain, 0.10))
    rough = lerp(tree, rust, rough, 0.97)
    # Metalness: bright steel is metal, rust is not.
    metal_f = clamp01(tree, math2(tree, "SUBTRACT", 1.0, math2(tree, "MULTIPLY", rust, 1.7)))
    return {"albedo": alb, "rough": clamp01(tree, rough), "height": clamp01(tree, height),
            "metal": metal_f}

def build_paving(tree, F, UV):
    # Slab grid from the folded coords: grout lines land on
    # f in {0, 0.5, 1} so the set still tiles seamlessly.
    sep = N(tree, "ShaderNodeSeparateXYZ")
    L(tree, F, sep.inputs["Vector"])
    parts = []
    fracs = []
    for i in range(2):
        t2 = math2(tree, "MULTIPLY", sep.outputs[i], 2.0)
        fl = math1(tree, "FLOOR", t2)
        fr = math1(tree, "FRACT", t2)
        parts.append(fl)
        fracs.append(fr)
    comb_c = N(tree, "ShaderNodeCombineXYZ")
    L(tree, math2(tree, "ADD", parts[0], 0.5), comb_c.inputs["X"])
    L(tree, math2(tree, "ADD", parts[1], 0.5), comb_c.inputs["Y"])
    comb_c.inputs["Z"].default_value = 0.53
    slab_seed, _ = noise(tree, comb_c.outputs["Vector"], 0.5, 1.0, 0.5)
    # Distance to the nearest slab border (0 at grout).
    bd = math2(tree, "MINIMUM",
               math2(tree, "MINIMUM", fracs[0], math2(tree, "SUBTRACT", 1.0, fracs[0])),
               math2(tree, "MINIMUM", fracs[1], math2(tree, "SUBTRACT", 1.0, fracs[1])))
    grout = clamp01(tree, math2(tree, "SUBTRACT", 1.0, math2(tree, "MULTIPLY", bd, 30.0)))
    large, _ = noise(tree, F, 6.0, 5.0, 0.75)
    grain, _ = noise(tree, F, 34.0, 4.0, 0.6)
    edge, _ = voro(tree, F, 9.0, "DISTANCE_TO_EDGE")
    crack = clamp01(tree, math2(tree, "SUBTRACT", 1.0, math2(tree, "MULTIPLY", edge, 22.0)))
    base = ramp(tree, large, [(0.0, (0.15, 0.16, 0.19)), (0.5, (0.25, 0.26, 0.305)),
                              (1.0, (0.345, 0.355, 0.40))])
    alb = mixc(tree, 1.0, base, gray(tree, lerp(tree, slab_seed, 0.86, 1.10)), "MULTIPLY")
    alb = mixc(tree, 1.0, alb, gray(tree, lerp(tree, grain, 0.88, 1.07)), "MULTIPLY")
    alb = mixc(tree, crack, alb, (0.09, 0.095, 0.115))
    # Moss creeps along the grout.
    moss_gate, _ = noise(tree, F, 3.0, 3.0, 0.7)
    moss = clamp01(tree, math2(tree, "MULTIPLY", grout,
                               math2(tree, "MULTIPLY", math2(tree, "SUBTRACT", moss_gate, 0.25), 1.6)))
    alb = mixc(tree, moss, alb, (0.075, 0.115, 0.05))
    alb = mixc(tree, grout, alb, (0.13, 0.135, 0.16))
    height = math2(tree, "ADD", 0.56,
                   math2(tree, "ADD", math2(tree, "MULTIPLY", grain, 0.07),
                         math2(tree, "ADD", math2(tree, "MULTIPLY", grout, -0.18),
                               math2(tree, "MULTIPLY", crack, -0.10))))
    rough = clamp01(tree, math2(tree, "ADD", 0.86,
                                math2(tree, "ADD", math2(tree, "MULTIPLY", grain, 0.10),
                                      math2(tree, "MULTIPLY", grout, 0.12))))
    return {"albedo": alb, "rough": rough, "height": clamp01(tree, height)}

def build_cloth(tree, F):
    broad, _ = noise(tree, F, 2.4, 4.0, 0.8)
    patch, _ = noise(tree, F, 7.0, 4.0, 0.7)
    # Weave: two crossed band waves at high frequency.
    w1 = N(tree, "ShaderNodeTexWave")
    w1.wave_type = "BANDS"
    w1.bands_direction = "X"
    L(tree, F, w1.inputs["Vector"])
    w1.inputs["Scale"].default_value = 90.0
    w1.inputs["Distortion"].default_value = 2.0
    w2 = N(tree, "ShaderNodeTexWave")
    w2.wave_type = "BANDS"
    w2.bands_direction = "Y"
    L(tree, F, w2.inputs["Vector"])
    w2.inputs["Scale"].default_value = 90.0
    w2.inputs["Distortion"].default_value = 2.0
    weave = math2(tree, "MULTIPLY", lum(tree, w1.outputs["Color"]), lum(tree, w2.outputs["Color"]))
    base = ramp(tree, broad, [(0.0, (0.055, 0.065, 0.105)), (0.55, (0.085, 0.10, 0.155)),
                              (1.0, (0.125, 0.14, 0.20))])
    alb = mixc(tree, 1.0, base, gray(tree, lerp(tree, patch, 0.85, 1.10)), "MULTIPLY")
    alb = mixc(tree, 1.0, alb, gray(tree, lerp(tree, weave, 0.92, 1.05)), "MULTIPLY")
    # Frayed lighter patches.
    fray = clamp01(tree, math2(tree, "MULTIPLY", math2(tree, "SUBTRACT", patch, 0.66), 3.0))
    alb = mixc(tree, math2(tree, "MULTIPLY", fray, 0.5), alb, (0.16, 0.17, 0.22))
    height = math2(tree, "ADD", 0.5,
                   math2(tree, "ADD", math2(tree, "MULTIPLY", weave, 0.10),
                         math2(tree, "MULTIPLY", broad, 0.06)))
    rough = clamp01(tree, math2(tree, "ADD", 0.93, math2(tree, "MULTIPLY", patch, 0.05)))
    return {"albedo": alb, "rough": rough, "height": clamp01(tree, height)}

def build_leather(tree, F):
    mottle, _ = noise(tree, F, 5.0, 5.0, 0.7)
    grain, _ = noise(tree, F, 64.0, 3.0, 0.6)
    edge, _ = voro(tree, F, 8.0, "DISTANCE_TO_EDGE")
    crack = clamp01(tree, math2(tree, "SUBTRACT", 1.0, math2(tree, "MULTIPLY", edge, 16.0)))
    sheen_gate, _ = noise(tree, F, 3.0, 3.0, 0.8)
    sheen = clamp01(tree, math2(tree, "MULTIPLY", math2(tree, "SUBTRACT", sheen_gate, 0.45), 2.4))
    base = ramp(tree, mottle, [(0.0, (0.115, 0.075, 0.045)), (0.55, (0.175, 0.12, 0.07)),
                               (1.0, (0.235, 0.165, 0.10))])
    alb = mixc(tree, 1.0, base, gray(tree, lerp(tree, grain, 0.88, 1.08)), "MULTIPLY")
    alb = mixc(tree, crack, alb, (0.07, 0.045, 0.028))
    alb = mixc(tree, math2(tree, "MULTIPLY", sheen, 0.45), alb, (0.27, 0.20, 0.13))
    height = math2(tree, "ADD", 0.5,
                   math2(tree, "ADD", math2(tree, "MULTIPLY", grain, 0.05),
                         math2(tree, "MULTIPLY", crack, -0.10)))
    rough = lerp(tree, sheen, 0.82, 0.55)
    rough = math2(tree, "ADD", rough, math2(tree, "MULTIPLY", grain, 0.06))
    return {"albedo": alb, "rough": clamp01(tree, rough), "height": clamp01(tree, height)}

BUILDERS = {
    "stone": build_stone,
    "metal": build_metal,
    "paving": build_paving,
    "cloth": build_cloth,
    "leather": build_leather,
}

# ---------------------------------------------------------------- baking

def make_material(name, builder):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    tree = mat.node_tree
    tree.nodes.clear()
    F, _sep = folded_uv(tree)
    tc = N(tree, "ShaderNodeTexCoord")
    if builder is build_paving:
        res = builder(tree, F, tc.outputs["UV"])
    else:
        res = builder(tree, F)
    emit = N(tree, "ShaderNodeEmission")
    out = N(tree, "ShaderNodeOutputMaterial")
    L(tree, emit.outputs["Emission"], out.inputs["Surface"])
    outs = {"albedo": res["albedo"]}
    for key in ("rough", "height", "metal"):
        if key in res:
            outs[key] = gray(tree, res[key])  # float socket -> grayscale colour
    return mat, tree, emit, outs

def bake_set(set_name, builder, size):
    mat, tree, emit, outs = make_material("bake_" + set_name, builder)
    # Plane carrying the material.
    bpy.ops.mesh.primitive_plane_add(size=2.0)
    plane = bpy.context.active_object
    plane.data.materials.append(mat)
    bpy.context.view_layer.objects.active = plane
    plane.select_set(True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 1
    scene.cycles.use_denoising = False
    scene.render.bake.use_pass_direct = False
    scene.render.bake.use_pass_indirect = False
    scene.render.bake.margin = 0
    tex_node = N(tree, "ShaderNodeTexImage")
    # Height maps are intermediates for height_to_normal.py and are
    # kept out of assets/ so Godot never imports them into the game.
    height_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "heights")
    os.makedirs(height_dir, exist_ok=True)
    passes = [("albedo", "JPEG", "jpg"), ("rough", "JPEG", "jpg"), ("height", "PNG", "png")]
    if "metal" in outs:
        passes.append(("metal", "PNG", "png"))
    # Albedo gain: the builders author in a dark, moody range, but
    # an albedo map is a reflectance, not a lighting grade -- the
    # scene's darkness must come from the lights. The albedo pass
    # is therefore baked with its emission scaled up so each set
    # lands at a physical reflectance (measured means: stone 0.19
    # -> 0.41, metal 0.27 -> 0.45, paving 0.24 -> 0.45, cloth
    # 0.10 -> 0.26, leather 0.11 -> 0.26). Without this the sets
    # multiplied by the parts' tints read near-black in game.
    gain = ALBEDO_GAINS.get(set_name.replace("1k", ""), 1.0)
    for key, fmt, ext in passes:
        emit.inputs["Strength"].default_value = gain if key == "albedo" else 1.0
        img = bpy.data.images.new("%s_%s" % (set_name, key), size, size, alpha=False)
        img.colorspace_settings.name = "Non-Color"
        tex_node.image = img
        for n in tree.nodes:
            n.select = False
        tex_node.select = True
        tree.nodes.active = tex_node
        # Rewire the emission to this pass's chain.
        for link in list(tree.links):
            if link.to_node == emit and link.to_socket == emit.inputs["Color"]:
                tree.links.remove(link)
        L(tree, outs[key], emit.inputs["Color"])
        bpy.ops.object.bake(type="EMIT")
        path = os.path.join(height_dir if key == "height" else OUT_DIR,
                            "%s_%s.%s" % (set_name, key, ext))
        img.filepath_raw = path
        img.file_format = fmt
        if fmt == "JPEG":
            img.save()
        else:
            img.save()
        print("BAKED", path, os.path.getsize(path))
        bpy.data.images.remove(img)
    bpy.data.objects.remove(plane, do_unlink=True)
    bpy.data.materials.remove(mat)

def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bake_set("stone", build_stone, 2048)
    bake_set("stone1k", build_stone, 1024)
    bake_set("metal", build_metal, 2048)
    bake_set("metal1k", build_metal, 1024)
    bake_set("paving", build_paving, 2048)
    bake_set("cloth", build_cloth, 1024)
    bake_set("leather", build_leather, 1024)
    print("BAKE ALL DONE ->", OUT_DIR)

if __name__ == "__main__":
    main()
