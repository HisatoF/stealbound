class_name MeshKit
extends RefCounted
## Shared construction helpers for the code-built rigs (Boss / Mob /
## Player / Rubble). Until the commonisation pass (v9) each of those
## scripts carried its own copy of the material factories, the box
## builder and the Blender-material remapping; they live here now,
## once, with the exact semantics the copies had.

## Plain PBR material: albedo + roughness, nothing else.
static func std_mat(color: Color, rough: float = 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	return m

## Emissive material whose emission colour IS the albedo colour
## (cores, eyes, glow strips, telegraphs).
static func glow_mat(color: Color, energy: float, rough: float = 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m

## Material with an emission colour independent of the albedo
## (the player's cyan accents); emission stays off at energy 0.
static func lit_mat(color: Color, rough: float, emission: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = energy
	return m

## A restrained rim light baked into a PBR material (v19): the
## moonlit edge that separates a dark silhouette from dark ruins
## without washing the whole scene brighter. Readability first.
static func add_rim(mat: StandardMaterial3D, tint: Color, amount := 0.32) -> StandardMaterial3D:
	# Godot's rim_tint is a 0..1 albedo-tint amount, not a colour;
	# the caller's tint luminance carries the intended strength.
	mat.rim_enabled = true
	mat.rim = amount
	mat.rim_tint = clampf(tint.get_luminance() + 0.25, 0.35, 0.9)
	return mat

## v20 telegraph shader: rim + radial cracks + glyph ticks, centre
## near-transparent. The flat alpha disc it replaces dominated the
## picture and hid the paving (third-party evaluation).
static func telegraph_mat(col: Color, strength: float) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.3, 0.05, 1.0);
uniform float strength = 0.6;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) { discard; }
	float ang = atan(p.y, p.x);
	float rim = smoothstep(0.86, 0.985, r) * (1.0 - smoothstep(0.985, 1.0, r));
	float glyph = step(0.72, sin(ang * 18.0 + TIME * 1.5)) * smoothstep(0.62, 0.78, r) * (1.0 - smoothstep(0.80, 0.88, r));
	float crack = pow(abs(sin(ang * 7.0 + sin(r * 9.0) * 1.4)), 24.0) * smoothstep(0.08, 0.5, r) * (1.0 - smoothstep(0.75, 1.0, r));
	float fill = 0.02 * (1.0 - r);
	float a = (fill + rim * 0.80 + glyph * 0.28 + crack * 0.34) * strength;
	ALBEDO = tint.rgb;
	ALPHA = a;
	EMISSION = tint.rgb * a * 1.1;
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("strength", strength)
	return m

## v20 lane shader: bright edges, chevron flow toward the target,
## transparent middle -- a direction, not a colour slab.
static func lane_mat(col: Color, strength: float) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.3, 0.05, 1.0);
uniform float strength = 0.8;
void fragment() {
	float edge = smoothstep(0.32, 0.5, abs(UV.x - 0.5));
	float chev = step(0.78, fract(UV.y * 6.0 - TIME * 1.2 + abs(UV.x - 0.5) * 1.6));
	float head = smoothstep(0.55, 1.0, UV.y);
	float a = (edge * 0.60 + chev * 0.14) * strength;
	ALBEDO = tint.rgb;
	ALPHA = a;
	EMISSION = tint.rgb * a * 1.5;
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("strength", strength)
	return m

## Distance LOD for static scenery (v19). Small detail (chips,
## cracks, grime) stops drawing past `detail_end`, mid-size props
## past `mid_end`; large architecture and anything tagged with the
## `lod_keep` meta (gate seals, guide stones, torch flames -- the
## way forward must never vanish) always draw. Returns counts so
## tests and reports can state the policy in numbers.
static func apply_visibility_lod(root: Node, detail_end := 30.0, mid_end := 54.0) -> Dictionary:
	var stats := {"detail": 0, "mid": 0, "kept": 0, "meshes": 0}
	_apply_lod_walk(root, detail_end, mid_end, stats, false)
	return stats

static func _apply_lod_walk(node: Node, detail_end: float, mid_end: float,
		stats: Dictionary, keep: bool) -> void:
	var keep_here := keep or bool(node.get_meta("lod_keep", false))
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		stats["meshes"] = int(stats["meshes"]) + 1
		if keep_here or mi.mesh == null:
			stats["kept"] = int(stats["kept"]) + 1
		else:
			var size := mi.mesh.get_aabb().size
			var extent := maxf(size.x, maxf(size.y, size.z)) \
				* maxf(absf(mi.scale.x), maxf(absf(mi.scale.y), absf(mi.scale.z)))
			if extent < 0.85:
				mi.visibility_range_end = detail_end
				mi.visibility_range_end_margin = 4.0
				mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
				stats["detail"] = int(stats["detail"]) + 1
			elif extent < 2.4:
				mi.visibility_range_end = mid_end
				mi.visibility_range_end_margin = 6.0
				mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
				stats["mid"] = int(stats["mid"]) + 1
			else:
				stats["kept"] = int(stats["kept"]) + 1
	for c in node.get_children():
		_apply_lod_walk(c, detail_end, mid_end, stats, keep_here)

## One box mesh instance hung on `parent`.
static func box(parent: Node, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi

## Remap a Blender model's materials onto game materials by name
## prefix: Core / Eye / Glow / Hot / Metal / Cloth / Leather /
## StoneDark / Stone, looked up in `mats` under "core" / "eye" /
## "glow" / "hot" / "metal" / "cloth" / "leather" / "dark" /
## "stone". Prefixes whose key is absent from `mats` are left
## untouched, so each caller passes exactly the set it supports.
## Returns the part named "CoreMesh" (the boss's steal core), or
## null when the model has none.
static func map_materials(node: Node, mats: Dictionary) -> Node3D:
	var found: Node3D = null
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				var sm := mi.mesh.surface_get_material(i)
				var key := sm.resource_name if sm != null else ""
				var repl: Material = null
				if key.begins_with("Core"):
					repl = mats.get("core")
				elif key.begins_with("Eye"):
					repl = mats.get("eye")
				elif key.begins_with("Glow"):
					repl = mats.get("glow")
				elif key.begins_with("Hot"):
					repl = mats.get("hot")
				elif key.begins_with("Metal"):
					repl = mats.get("metal")
				elif key.begins_with("Cloth"):
					repl = mats.get("cloth")
				elif key.begins_with("Leather"):
					repl = mats.get("leather")
				elif key.begins_with("StoneDark"):
					repl = mats.get("dark")
				elif key.begins_with("Stone"):
					repl = mats.get("stone")
				if repl != null:
					mi.set_surface_override_material(i, repl)
				if mi.name == "CoreMesh" and key.begins_with("Core"):
					found = mi
	for c in node.get_children():
		var hit := map_materials(c, mats)
		if hit != null:
			found = hit
	return found

## Clamp a world position to a flat disc around `center` (the
## arena). Returns `pos` unchanged when already inside; the Y
## coordinate is always preserved.
static func clamp_to_radius(pos: Vector3, center: Vector3, radius: float) -> Vector3:
	var p := pos - center
	p.y = 0.0
	if p.length() > radius:
		p = p.normalized() * radius
		return Vector3(center.x + p.x, pos.y, center.z + p.z)
	return pos

# ---------------------------------------------------------------- road (v18)
## The traversable ruin road south of the boss arena. The arena disc
## stays centred on the origin; the road is a corridor running from
## the boss gate (z ~ 17) to the stage entrance (z ~ 54). Only the
## boss fight is arena-shaped -- the road is a journey (Hisa's stage
## structure rule), so player and mobs clamp to the corridor while
## travelling and to the disc once the fight starts.
const ROAD_HALF_WIDTH := 6.4
const ROAD_GATE_Z := 17.4  ## the boss gate's plane
const ROAD_CLOSED_MIN_Z := 18.3  ## how far north a closed gate lets you stand
const ROAD_ENTRY_Z := 15.2  ## crossing this (gate open) starts the boss fight
const ROAD_MAX_Z := 54.0
const ROAD_START := Vector3(0, 0.1, 52.0)
const ROAD_TRIGGER_Z := [46.0, 36.0, 27.0]  ## encounter trigger lines
const ROAD_SPAWN_Z := [40.5, 30.5, 21.5]  ## where each encounter waits

## Clamp the player to the road corridor. A closed gate stops the
## player at its face; an open gate funnels them through the doorway
## (narrower than the corridor) into the arena disc.
static func clamp_player_to_road(pos: Vector3, gate_open: bool) -> Vector3:
	var p := pos
	var min_z := 14.6 if gate_open else ROAD_CLOSED_MIN_Z
	p.z = clampf(p.z, min_z, ROAD_MAX_Z)
	var half := ROAD_HALF_WIDTH
	if gate_open and p.z < 21.0:
		half = 2.6  # the doorway itself
	p.x = clampf(p.x, -half, half)
	return p

## Clamp a road mob to the corridor. Mobs never enter the arena and
## never leave through the entrance: rushing past them to the gate
## means they pursue and corner you there, never a soft-lock.
static func clamp_mob_to_road(pos: Vector3) -> Vector3:
	var p := pos
	p.x = clampf(p.x, -6.0, 6.0)
	p.z = clampf(p.z, ROAD_GATE_Z + 1.2, ROAD_MAX_Z - 0.6)
	return p
