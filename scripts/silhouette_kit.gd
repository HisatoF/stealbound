class_name SilhouetteKit
extends RefCounted
## v21 signature silhouettes.
##
## The third-party evaluation's sharpest visual finding was that the
## hero and bosses could not be told apart as black silhouettes.
## This kit is the standardised answer: every combatant gets a small
## set of large, readable identifier shapes (hood peak + split cape,
## furnace chimneys, spear + shield crest, robe cone + orbit rings,
## shield boss, spear-tip fins, imp horns + tail) built from the
## same primitives and materials, hung on the existing rigs. It is
## presentation only -- collision, timing and conditions never read
## these nodes. Dark shapes carry the silhouette; only the attribute
## colour glows, per the fixed art direction.

static func _dark() -> StandardMaterial3D:
	var m := MeshKit.std_mat(Color(0.055, 0.065, 0.11), 0.92)
	MeshKit.add_rim(m, Color(0.55, 0.68, 1.0), 0.34)
	return m

static func _cloth() -> StandardMaterial3D:
	var m := MeshKit.std_mat(Color(0.045, 0.065, 0.16), 0.96)
	MeshKit.add_rim(m, Color(0.42, 0.60, 1.0), 0.30)
	return m

static func _metal() -> StandardMaterial3D:
	var m := MeshKit.std_mat(Color(0.16, 0.19, 0.28), 0.55)
	m.metallic = 0.55
	MeshKit.add_rim(m, Color(0.62, 0.74, 1.0), 0.40)
	return m

static func _box(parent: Node, size: Vector3, pos: Vector3, mat: Material,
		rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshKit.box(parent, size, pos, mat)
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

static func _cone(parent: Node, top_r: float, bottom_r: float, height: float,
		pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bottom_r
	cm.height = height
	cm.radial_segments = 24
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

static func _ring(parent: Node, radius: float, tube: float, pos: Vector3,
		mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = maxf(0.01, radius - tube)
	tm.outer_radius = radius + tube
	tm.rings = 64
	tm.ring_segments = 12
	mi.mesh = tm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

static func _orb(parent: Node, radius: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 32
	sm.rings = 16
	mi.mesh = sm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

## Hero, read from behind (the play camera's view): a tall hood peak,
## two split cape tails, broad pauldrons and a cyan back sigil. The
## sigil is the only strong glow; everything else is dark cloth/metal
## separated by moonlit rim.
static func hero_back(parent: Node3D) -> Node3D:
	var root := Node3D.new()
	root.name = "SignatureSilhouette"
	parent.add_child(root)
	var dark := _dark()
	var cloth := _cloth()
	var metal := _metal()
	var cyan := MeshKit.glow_mat(Color(0.10, 0.85, 1.0), 3.2, 0.35)
	# Hood peak sweeping back over the shoulders.
	_cone(root, 0.02, 0.30, 0.78, Vector3(0, 1.86, 0.16), cloth,
		Vector3(0.72, 0, 0))
	_box(root, Vector3(0.62, 0.16, 0.42), Vector3(0, 1.62, 0.10), cloth,
		Vector3(0.25, 0, 0))
	# Pauldrons: the shoulder line must read at play distance.
	for side in [-1.0, 1.0]:
		_cone(root, 0.10, 0.30, 0.42, Vector3(0.46 * side, 1.52, 0.02), metal,
			Vector3(0, 0, 0.55 * side))
		_box(root, Vector3(0.16, 0.34, 0.30), Vector3(0.58 * side, 1.34, 0.02),
			dark, Vector3(0, 0, 0.18 * side))
	# Split cape: two tails with a bright seam between them.
	for side in [-1.0, 1.0]:
		var tail := _box(root, Vector3(0.27, 1.42, 0.05),
			Vector3(0.24 * side, 0.76, 0.36), cloth,
			Vector3(0.30, 0, 0.10 * side))
		tail.name = "CapeTail"
		_box(root, Vector3(0.045, 1.05, 0.03),
			Vector3(0.055 * side, 0.88, 0.40), cyan,
			Vector3(0.30, 0, 0.10 * side))
	# Back sigil: a cyan ring + vertical stroke between the shoulders.
	_ring(root, 0.19, 0.028, Vector3(0, 1.34, 0.30), cyan,
		Vector3(PI * 0.5, 0, 0))
	_box(root, Vector3(0.055, 0.52, 0.035), Vector3(0, 1.34, 0.31), cyan)
	# v22 density step toward the stylised mid-density band: layered
	# mantle plates, hood ribs and cape slats (not low-poly, not
	# realistic -- thick painted shapes with moonlit rims).
	for i in 5:
		var y := 1.58 - float(i) * 0.17
		_box(root, Vector3(0.66 - float(i) * 0.05, 0.07, 0.06), Vector3(0, y, 0.34 + float(i) * 0.035), metal, Vector3(0.28, 0, 0))
	for side in [-1.0, 1.0]:
		for i in 4:
			_box(root, Vector3(0.05, 0.62, 0.04), Vector3((0.14 + float(i) * 0.09) * side, 0.72, 0.43), dark, Vector3(0.30, 0, 0.10 * side))
			_cone(root, 0.03, 0.09, 0.34, Vector3(0.52 * side, 1.66 - float(i) * 0.05, 0.10), metal, Vector3(0, 0, 0.9 * side))
	for i in 3:
		_ring(root, 0.34 - float(i) * 0.07, 0.022, Vector3(0, 1.78 + float(i) * 0.09, 0.10), cloth, Vector3(PI * 0.5, 0, 0))
	_orb(root, 0.055, Vector3(0, 1.34, 0.33), cyan)
	return root

## Boss / mid-boss identifiers, keyed by base id so elites keep the
## family silhouette. Positions are rig-local (the rig carries the
## model scale); front is -Z.
static func boss_signature(parent: Node3D, base_id: String, accent: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "SignatureSilhouette"
	parent.add_child(root)
	var dark := _dark()
	var metal := _metal()
	var glow := MeshKit.glow_mat(accent, 2.1, 0.35)
	match base_id:
		"volt":
			# Lightning knight: twin back fins, a tall helm crest and
			# a shield boss that reads even when the spear arm moves.
			for side in [-1.0, 1.0]:
				_cone(root, 0.015, 0.16, 1.55, Vector3(0.62 * side, 2.95, 0.42),
					metal, Vector3(0.22, 0, -0.38 * side))
				_orb(root, 0.09, Vector3(0.92 * side, 3.66, 0.58), glow)
			_cone(root, 0.015, 0.20, 1.05, Vector3(0, 3.55, 0.10), dark,
				Vector3(-0.18, 0, 0))
			_ring(root, 0.42, 0.055, Vector3(-1.05, 1.95, -0.62), metal,
				Vector3(PI * 0.5, 0, 0))
			_orb(root, 0.16, Vector3(-1.05, 1.95, -0.70), glow)
			_box(root, Vector3(0.10, 1.15, 0.08), Vector3(-1.05, 1.95, -0.68), glow)
		"sovereign":
			# The usurper: robe cone + a crown ring of three stolen
			# attribute cores (fire / lightning / gravity) orbiting the
			# chest -- every colour he has taken, worn at once.
			_cone(root, 0.55, 1.45, 2.1, Vector3(0, 1.05, 0.05), _cloth())
			_cone(root, 0.02, 0.52, 1.5, Vector3(0.10, 3.62, 0.05), dark, Vector3(0.10, 0, -0.22))
			_ring(root, 1.55, 0.04, Vector3(0, 2.05, 0), metal, Vector3(PI * 0.46, 0, 0.3))
			_ring(root, 1.75, 0.03, Vector3(0, 1.55, 0), glow, Vector3(PI * 0.58, 0, -0.3))
			var cols := [Color(1.0, 0.45, 0.1), Color(0.45, 0.9, 1.0), Color(0.8, 0.45, 1.0)]
			for i in 3:
				var a := TAU * float(i) / 3.0
				_orb(root, 0.20, Vector3(cos(a) * 1.55, 2.05 + sin(a) * 0.45, sin(a) * 0.85), MeshKit.glow_mat(cols[i], 2.6, 0.35))
			for i in 6:
				var a2 := TAU * float(i) / 6.0
				_cone(root, 0.02, 0.10, 0.55, Vector3(cos(a2) * 0.42, 3.30, sin(a2) * 0.42), metal, Vector3(sin(a2) * 0.35, 0, -cos(a2) * 0.35))
		"gravia":
			# Floating witch: a wide robe cone, a tall bent hat and two
			# tilted orbit rings. No legs in the silhouette at all.
			_cone(root, 0.52, 1.28, 1.85, Vector3(0, 1.05, 0.05), _cloth())
			_cone(root, 0.02, 0.46, 1.25, Vector3(0.10, 3.42, 0.05), dark,
				Vector3(0.10, 0, -0.22))
			_ring(root, 0.58, 0.045, Vector3(0, 2.92, 0), dark,
				Vector3(PI * 0.5, 0, 0))
			_ring(root, 1.25, 0.035, Vector3(0, 1.72, 0), glow,
				Vector3(PI * 0.42, 0, 0.35))
			_ring(root, 1.45, 0.028, Vector3(0, 1.35, 0), metal,
				Vector3(PI * 0.58, 0, -0.30))
			for i in 3:
				var a := TAU * float(i) / 3.0
				_orb(root, 0.11, Vector3(cos(a) * 1.25, 1.72 + sin(a) * 0.34,
					sin(a) * 0.72), glow)
		"cinder_knight":
			# Caldera: a furnace shield with a glowing boss and a
			# chimney plume, distinct from both Ignis and Volt.
			_box(root, Vector3(0.82, 1.30, 0.14), Vector3(-0.78, 1.50, -0.48),
				metal, Vector3(0, 0.12, 0.06))
			_ring(root, 0.26, 0.045, Vector3(-0.78, 1.58, -0.58), metal,
				Vector3(PI * 0.5, 0, 0))
			_orb(root, 0.12, Vector3(-0.78, 1.58, -0.60), glow)
			_cone(root, 0.13, 0.22, 1.05, Vector3(0.48, 3.05, 0.38), dark,
				Vector3(0.16, 0, -0.12))
			_orb(root, 0.12, Vector3(0.42, 3.62, 0.46), glow)
			_cone(root, 0.02, 0.24, 0.85, Vector3(0, 3.18, 0.08), dark,
				Vector3(-0.28, 0, 0))
		"storm_imp":
			# Pirica: oversized spear-tip fins, long ears/horns and a
			# lightning tail -- small body, huge weapon silhouette.
			for side in [-1.0, 1.0]:
				_cone(root, 0.015, 0.10, 0.78, Vector3(0.34 * side, 2.42, 0.10),
					dark, Vector3(0, 0, -0.62 * side))
				_orb(root, 0.06, Vector3(0.58 * side, 2.74, 0.10), glow)
			_cone(root, 0.015, 0.20, 0.95, Vector3(0.88, 2.42, -0.25), metal,
				Vector3(0.5, 0, -0.9))
			_orb(root, 0.10, Vector3(1.16, 2.78, -0.50), glow)
			_box(root, Vector3(0.10, 1.25, 0.10), Vector3(0.25, 0.75, 0.72),
				glow, Vector3(0.85, 0, -0.35))
		_:  # ignis family
			# Furnace colossus: twin chimneys, a furnace-mouth ring on
			# the belly and shoulder stacks. The chest core stays the
			# brightest point; the mouth is its echo, not a rival.
			for side in [-1.0, 1.0]:
				_cone(root, 0.20, 0.34, 1.35, Vector3(0.78 * side, 3.35, 0.42),
					dark, Vector3(0.10, 0, -0.10 * side))
				_ring(root, 0.24, 0.045, Vector3(0.70 * side, 4.02, 0.48), glow,
					Vector3(PI * 0.5, 0, 0))
				_box(root, Vector3(0.72, 0.34, 0.78),
					Vector3(1.28 * side, 2.72, 0.05), metal,
					Vector3(0, 0, 0.16 * side))
			_ring(root, 0.62, 0.09, Vector3(0, 1.28, -0.78), metal,
				Vector3(PI * 0.5, 0, 0))
			_ring(root, 0.44, 0.05, Vector3(0, 1.28, -0.84), glow,
				Vector3(PI * 0.5, 0, 0))
			for i in 5:
				var x := -0.36 + 0.18 * float(i)
				_box(root, Vector3(0.07, 0.62, 0.05), Vector3(x, 1.28, -0.86),
					dark)
			# v22 density step: layered furnace plates, chimney ribs
			# and shoulder slats toward the mid-density band.
			for i in 4:
				_box(root, Vector3(1.55 - float(i) * 0.16, 0.16, 0.10), Vector3(0, 2.35 - float(i) * 0.34, -0.72), metal, Vector3(0.10, 0, 0))
			for side in [-1.0, 1.0]:
				for i in 4:
					_ring(root, 0.30, 0.035, Vector3(0.76 * side, 2.95 + float(i) * 0.30, 0.44), metal, Vector3(PI * 0.5, 0, 0))
					_box(root, Vector3(0.10, 0.55, 0.62), Vector3((1.05 + float(i) * 0.16) * side, 2.45, 0.05), dark, Vector3(0, 0, 0.14 * side))
	return root

## Road mobs: frame first, core second. Knight = plume + shield
## crest, imp = horns + tail, float = robe cone + ring, colossus =
## shoulder stacks. Accent glow stays small.
static func mob_signature(parent: Node3D, frame_id: String, accent: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "SignatureSilhouette"
	parent.add_child(root)
	var dark := _dark()
	var metal := _metal()
	var glow := MeshKit.glow_mat(accent, 1.9, 0.35)
	match frame_id:
		"knight":
			_cone(root, 0.02, 0.16, 0.72, Vector3(0, 2.48, 0.12), dark,
				Vector3(0.55, 0, 0))
			_box(root, Vector3(0.62, 0.92, 0.10), Vector3(-0.62, 1.28, -0.42),
				metal, Vector3(0, 0.10, 0.05))
			_orb(root, 0.11, Vector3(-0.62, 1.34, -0.50), glow)
			for side in [-1.0, 1.0]:
				_cone(root, 0.04, 0.20, 0.36, Vector3(0.42 * side, 1.78, 0),
					metal, Vector3(0, 0, 0.5 * side))
		"float":
			_cone(root, 0.34, 0.82, 1.25, Vector3(0, 0.82, 0.03), _cloth())
			_cone(root, 0.02, 0.30, 0.82, Vector3(0.06, 2.42, 0.03), dark,
				Vector3(0.08, 0, -0.20))
			_ring(root, 0.82, 0.028, Vector3(0, 1.28, 0), glow,
				Vector3(PI * 0.45, 0, 0.3))
		"colossus":
			for side in [-1.0, 1.0]:
				_box(root, Vector3(0.52, 0.30, 0.58),
					Vector3(0.82 * side, 2.05, 0.03), metal,
					Vector3(0, 0, 0.18 * side))
				_cone(root, 0.12, 0.22, 0.72,
					Vector3(0.48 * side, 2.62, 0.30), dark,
					Vector3(0.10, 0, -0.08 * side))
			_ring(root, 0.36, 0.05, Vector3(0, 1.02, -0.52), glow,
				Vector3(PI * 0.5, 0, 0))
		_:  # imp
			for side in [-1.0, 1.0]:
				_cone(root, 0.015, 0.11, 0.62, Vector3(0.30 * side, 2.28, 0.05),
					dark, Vector3(0, 0, -0.55 * side))
			_box(root, Vector3(0.08, 0.85, 0.08), Vector3(0.16, 0.62, 0.52),
				glow, Vector3(0.80, 0, -0.30))
			_cone(root, 0.02, 0.16, 0.55, Vector3(0.62, 1.72, -0.20), metal,
				Vector3(0.4, 0, -0.8))
	return root
