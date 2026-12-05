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
