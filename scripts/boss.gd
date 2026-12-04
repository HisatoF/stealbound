class_name Boss
extends CharacterBody3D
## Mid-boss "Ignis, the Flame Colossus" (prototype, primitive meshes on
## a posed rig: body pivot, head pivot, two arm pivots, hover base).
## Skill attack: telegraphed fire pillars in a chain on the player's
## position. At 50% HP he enrages: faster, longer pillar chains, a
## 3-hit melee combo. The steal condition is judged in main.gd from
## the skill_fired signal.

signal hp_changed(current: float, maximum: float)
signal died
signal skill_telegraphed(center: Vector3)
signal skill_fired(center: Vector3, radius: float)
signal ground_slam(at: Vector3)
signal stepped
signal phase_changed

const MAX_HP := 300.0
const SPEED := 2.3
const SPEED_ENRAGED := 3.0
const MELEE_RANGE := 3.1
const MELEE_DAMAGE := 10.0
const MELEE_WINDUP := 0.5
const MELEE_WINDUP_CHAIN := 0.34
const MELEE_COOLDOWN := 1.1
const SKILL_DAMAGE := 25.0
const SKILL_RADIUS := 2.4
const SKILL_TELEGRAPH_TIME := 1.15
const SKILL_TELEGRAPH_TIME_ENRAGED := 0.95
const SKILL_TELEGRAPH_CHAIN := 0.8
const SKILL_INTERVAL := 3.6
const SKILL_INTERVAL_ENRAGED := 2.6
const SKILL_RANGE := 16.0
const ARENA_RADIUS := 14.6

enum State { INACTIVE, CHASE, MELEE_WINDUP, MELEE_STRIKE, TELEGRAPH }

var hp := MAX_HP
var active := false
var target: Node3D
var enraged := false

var _state: int = State.INACTIVE
var _skill_timer := 2.0  ## first skill comes a bit early so the loop is seen fast
var _melee_cooldown := 0.0
var _windup_timer := 0.0
var _windup_duration := MELEE_WINDUP
var _strike_timer := 0.0
var _melee_chain_left := 0
var _melee_use_left_arm := false
var _telegraph_timer := 0.0
var _telegraph_duration := SKILL_TELEGRAPH_TIME
var _telegraph_center := Vector3.ZERO
var _seq_left := 0        ## pillars remaining in the current sequence
var _seq_continue := false
var _flash := 0.0
var _flinch := 0.0

# Rig nodes.
var _rig: Node3D
var _body_p: Node3D
var _head_p: Node3D
var _arm_r: Node3D
var _arm_l: Node3D
var _base: MeshInstance3D
var _core: MeshInstance3D
var _core_mat: StandardMaterial3D
var _core_light: OmniLight3D
var _core_halo: MeshInstance3D
var _body_mat: StandardMaterial3D

var _telegraph_ring: MeshInstance3D
var _telegraph_inner: MeshInstance3D
var _telegraph_edge: MeshInstance3D
var _pillar: MeshInstance3D
var _pillar_timer := 0.0
var _core_exposed := false
var _core_pulse := 0.0
var _time := 0.0
var _walk_phase := 0.0
var _was_step_down := false
var _moving := false

# Smoothed pose values.
var _p_body := Vector3.ZERO
var _p_head := Vector3.ZERO
var _p_arm_r := Vector3.ZERO
var _p_arm_l := Vector3.ZERO
var _p_rig_y := 0.0

func _ready() -> void:
	add_to_group("hostile")
	_build_body()
	_build_skill_visuals()
	hp = MAX_HP

func _mat(color: Color, rough := 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	return m

func _box(parent: Node, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi

func _build_body() -> void:
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.95
	cap.height = 3.2
	col.shape = cap
	col.position.y = 1.6
	add_child(col)

	_rig = Node3D.new()
	add_child(_rig)

	_body_mat = _mat(Color(0.33, 0.31, 0.39))
	var trim_mat := _mat(Color(0.21, 0.20, 0.26), 0.7)
	trim_mat.metallic = 0.35

	_body_p = Node3D.new()
	_body_p.position.y = 1.0
	_rig.add_child(_body_p)
	_box(_body_p, Vector3(1.9, 2.4, 1.2), Vector3(0, 0.9, 0), _body_mat)
	_box(_body_p, Vector3(2.1, 0.35, 1.35), Vector3(0, 1.95, 0), trim_mat)  # shoulder slab
	_box(_body_p, Vector3(2.0, 0.3, 1.3), Vector3(0, -0.15, 0), trim_mat)   # waist slab

	# Head on its pivot, with the glowing eye slit.
	_head_p = Node3D.new()
	_head_p.position.y = 2.25
	_body_p.add_child(_head_p)
	_box(_head_p, Vector3(0.9, 0.7, 0.9), Vector3(0, 0.25, 0), _body_mat)
	var eye_mat := StandardMaterial3D.new()
	eye_mat.albedo_color = Color(1, 0.3, 0.05)
	eye_mat.emission_enabled = true
	eye_mat.emission = Color(1, 0.25, 0.02)
	eye_mat.emission_energy_multiplier = 3.0
	_box(_head_p, Vector3(0.6, 0.08, 0.05), Vector3(0, 0.3, -0.46), eye_mat)
	_box(_head_p, Vector3(0.16, 0.5, 0.16), Vector3(0.3, 0.75, 0), trim_mat)  # horn

	# Arms on shoulder pivots (they hang from the pivot).
	for side in [-1.0, 1.0]:
		var pivot := Node3D.new()
		pivot.position = Vector3(1.3 * side, 1.75, 0)
		_body_p.add_child(pivot)
		_box(pivot, Vector3(0.55, 1.9, 0.55), Vector3(0, -0.9, 0), _body_mat)
		_box(pivot, Vector3(0.68, 0.5, 0.68), Vector3(0, -1.95, 0), trim_mat)  # fist
		_box(pivot, Vector3(0.7, 0.4, 0.7), Vector3(0, -0.1, 0), trim_mat)     # shoulder guard
		if side < 0.0:
			_arm_l = pivot
		else:
			_arm_r = pivot

	# Core in the chest: the steal target. Glows hard when exposed.
	_core = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.34
	sm.height = 0.68
	_core.mesh = sm
	_core_mat = StandardMaterial3D.new()
	_core_mat.albedo_color = Color(1.0, 0.45, 0.08)
	_core_mat.emission_enabled = true
	_core_mat.emission = Color(1.0, 0.35, 0.03)
	_core_mat.emission_energy_multiplier = 0.8
	_core.material_override = _core_mat
	_core.position = Vector3(0, 1.2, -0.62)
	_body_p.add_child(_core)

	# Additive halo so the core reads as glowing even without bloom.
	_core_halo = MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(2.4, 2.4)
	_core_halo.mesh = qm
	var halo_mat := StandardMaterial3D.new()
	halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	halo_mat.albedo_texture = _radial_texture()
	halo_mat.albedo_color = Color(1.0, 0.45, 0.08, 0.4)
	halo_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_core_halo.material_override = halo_mat
	_core_halo.position = Vector3(0, 1.2, -0.7)
	_body_p.add_child(_core_halo)

	_core_light = OmniLight3D.new()
	_core_light.light_color = Color(1.0, 0.45, 0.1)
	_core_light.light_energy = 1.7
	_core_light.omni_range = 7.0
	_core_light.position = Vector3(0, 1.2, -1.0)
	_body_p.add_child(_core_light)

	# Hover base (floating colossus: a rock cone instead of legs).
	_base = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.85
	cm.bottom_radius = 0.25
	cm.height = 1.1
	_base.mesh = cm
	_base.material_override = trim_mat
	_base.position.y = 0.55
	_rig.add_child(_base)

func _radial_texture() -> Texture2D:
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(size, size) * 0.5
	for y in size:
		for x in size:
			var d := Vector2(x, y).distance_to(center) / (size * 0.5)
			var a := clampf(1.0 - d, 0.0, 1.0)
			a = a * a
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)

func core_world_position() -> Vector3:
	return _core.global_position

func _build_skill_visuals() -> void:
	# Telegraph: translucent disc + shrinking inner disc (timing cue).
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(1, 0.15, 0.05, 0.5)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_ring = MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = SKILL_RADIUS
	rm.bottom_radius = SKILL_RADIUS
	rm.height = 0.06
	_telegraph_ring.mesh = rm
	_telegraph_ring.material_override = ring_mat
	_telegraph_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_telegraph_ring.visible = false

	var inner_mat := StandardMaterial3D.new()
	inner_mat.albedo_color = Color(1, 0.5, 0.1, 0.68)
	inner_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	inner_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_inner = MeshInstance3D.new()
	var im := CylinderMesh.new()
	im.top_radius = SKILL_RADIUS
	im.bottom_radius = SKILL_RADIUS
	im.height = 0.08
	_telegraph_inner.mesh = im
	_telegraph_inner.material_override = inner_mat
	_telegraph_inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_telegraph_inner.visible = false

	# Bright outline at the exact blast radius: the boundary must read
	# instantly, even on a small phone screen in daylight.
	var edge_mat := StandardMaterial3D.new()
	edge_mat.albedo_color = Color(1, 0.32, 0.06, 0.95)
	edge_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	edge_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_edge = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = SKILL_RADIUS - 0.1
	tm.outer_radius = SKILL_RADIUS + 0.1
	tm.rings = 64
	tm.ring_segments = 6
	_telegraph_edge.mesh = tm
	_telegraph_edge.scale.y = 0.15
	_telegraph_edge.material_override = edge_mat
	_telegraph_edge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_telegraph_edge.visible = false

	# Fire pillar shown at the moment of firing.
	var pillar_mat := StandardMaterial3D.new()
	pillar_mat.albedo_color = Color(1, 0.5, 0.08, 0.8)
	pillar_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pillar_mat.emission_enabled = true
	pillar_mat.emission = Color(1, 0.4, 0.04)
	pillar_mat.emission_energy_multiplier = 3.0
	_pillar = MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = SKILL_RADIUS
	pm.bottom_radius = SKILL_RADIUS
	pm.height = 7.0
	_pillar.mesh = pm
	_pillar.material_override = pillar_mat
	_pillar.visible = false

func _attach_skill_visuals() -> void:
	# Telegraph/pillar live in the arena (parent), positioned in world space.
	if _telegraph_ring.get_parent() == null:
		get_parent().add_child(_telegraph_ring)
		get_parent().add_child(_telegraph_inner)
		get_parent().add_child(_telegraph_edge)
		get_parent().add_child(_pillar)

# ---------------------------------------------------------------- lifecycle

func activate(t: Node3D) -> void:
	target = t
	active = true
	_state = State.CHASE
	_attach_skill_visuals()

func set_core_exposed(exposed: bool) -> void:
	_core_exposed = exposed
	_core_mat.emission_energy_multiplier = 4.0 if exposed else 0.8

func motion_state() -> String:
	if hp <= 0.0:
		return "dead"
	match _state:
		State.TELEGRAPH:
			return "cast"
		State.MELEE_WINDUP:
			return "melee_windup"
		State.MELEE_STRIKE:
			return "melee_strike"
		State.CHASE:
			return "walk" if _moving else "idle"
	return "idle"

# ---------------------------------------------------------------- process

func _physics_process(delta: float) -> void:
	_flash = maxf(0.0, _flash - delta)
	if _flash <= 0.0 and _body_mat.albedo_color != Color(0.33, 0.31, 0.39):
		_body_mat.albedo_color = Color(0.33, 0.31, 0.39)
	_flinch = maxf(0.0, _flinch - delta)
	_melee_cooldown = maxf(0.0, _melee_cooldown - delta)
	if _pillar_timer > 0.0:
		_pillar_timer -= delta
		if _pillar_timer <= 0.0:
			_pillar.visible = false
	if _core_exposed:
		_core_pulse += delta * 6.0
		var s := 1.0 + 0.18 * sin(_core_pulse)
		_core.scale = Vector3(s, s, s)
	_moving = false

	if not active or hp <= 0.0 or target == null:
		velocity = Vector3.ZERO
		return

	var to_target: Vector3 = target.global_position - global_position
	to_target.y = 0.0
	var dist := to_target.length()
	if dist > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(to_target.x, to_target.z) + PI, 1.0 - pow(0.001, delta))
	var speed := SPEED_ENRAGED if enraged else SPEED

	match _state:
		State.CHASE:
			var planar := Vector3.ZERO
			if dist > MELEE_RANGE * 0.9:
				planar = to_target.normalized() * speed
				_moving = true
			velocity = Vector3(planar.x, -9.8 if not is_on_floor() else 0.0, planar.z)
			move_and_slide()
			_clamp_to_arena()
			if dist <= MELEE_RANGE and _melee_cooldown <= 0.0:
				_melee_chain_left = (3 if enraged else 2)
				_melee_use_left_arm = false
				_begin_melee_windup(MELEE_WINDUP)
			_skill_timer -= delta
			if _skill_timer <= 0.0 and dist <= SKILL_RANGE:
				if _seq_continue:
					_seq_continue = false
					_begin_telegraph(SKILL_TELEGRAPH_CHAIN)
				else:
					_begin_skill_sequence()
		State.MELEE_WINDUP:
			velocity = Vector3.ZERO
			_windup_timer -= delta
			if _windup_timer <= 0.0:
				_do_melee_strike(dist)
		State.MELEE_STRIKE:
			velocity = Vector3.ZERO
			_strike_timer -= delta
			if _strike_timer <= 0.0:
				if _melee_chain_left > 0 and dist <= MELEE_RANGE + 1.4:
					_melee_use_left_arm = not _melee_use_left_arm
					_begin_melee_windup(MELEE_WINDUP_CHAIN)
				else:
					_melee_cooldown = MELEE_COOLDOWN
					_state = State.CHASE
		State.TELEGRAPH:
			velocity = Vector3.ZERO
			_telegraph_timer -= delta
			var frac := clampf(_telegraph_timer / _telegraph_duration, 0.0, 1.0)
			_telegraph_inner.scale = Vector3(frac, 1.0, frac)
			if _telegraph_timer <= 0.0:
				_fire_skill()

func _begin_melee_windup(duration: float) -> void:
	_state = State.MELEE_WINDUP
	_windup_duration = duration
	_windup_timer = duration

func _do_melee_strike(dist: float) -> void:
	_state = State.MELEE_STRIKE
	_strike_timer = 0.3
	_melee_chain_left -= 1
	var hand_pos := global_position + -global_transform.basis.z * 2.6 + Vector3(0, 0.2, 0)
	emit_signal("ground_slam", hand_pos)
	if dist <= MELEE_RANGE + 0.5:
		if target.has_method("take_damage"):
			target.take_damage(MELEE_DAMAGE)

func _clamp_to_arena() -> void:
	var p := global_position
	p.y = 0.0
	if p.length() > ARENA_RADIUS:
		p = p.normalized() * ARENA_RADIUS
		global_position = Vector3(p.x, global_position.y, p.z)

# ---------------------------------------------------------------- skill

func _default_telegraph_time() -> float:
	return SKILL_TELEGRAPH_TIME_ENRAGED if enraged else SKILL_TELEGRAPH_TIME

func _begin_skill_sequence() -> void:
	_seq_left = 3 if enraged else 2
	_begin_telegraph(_default_telegraph_time())

func _begin_telegraph(duration := -1.0) -> void:
	_attach_skill_visuals()
	_state = State.TELEGRAPH
	_telegraph_duration = duration if duration > 0.0 else _default_telegraph_time()
	_telegraph_timer = _telegraph_duration
	_telegraph_center = target.global_position
	_telegraph_center.y = 0.0
	_telegraph_ring.global_position = _telegraph_center + Vector3(0, 0.05, 0)
	_telegraph_inner.global_position = _telegraph_center + Vector3(0, 0.06, 0)
	_telegraph_edge.global_position = _telegraph_center + Vector3(0, 0.07, 0)
	_telegraph_ring.visible = true
	_telegraph_inner.visible = true
	_telegraph_edge.visible = true
	_telegraph_inner.scale = Vector3.ONE
	emit_signal("skill_telegraphed", _telegraph_center)

func _fire_skill() -> void:
	_telegraph_ring.visible = false
	_telegraph_inner.visible = false
	_telegraph_edge.visible = false
	_pillar.global_position = _telegraph_center + Vector3(0, 3.5, 0)
	_pillar.visible = true
	_pillar_timer = 0.35
	_state = State.CHASE
	emit_signal("skill_fired", _telegraph_center, SKILL_RADIUS)
	if _seq_left > 1:
		_seq_left -= 1
		_seq_continue = true
		_skill_timer = 0.5
	else:
		_seq_left = 0
		_skill_timer = SKILL_INTERVAL_ENRAGED if enraged else SKILL_INTERVAL

# ---------------------------------------------------------------- motion

func _process(delta: float) -> void:
	_time += delta
	# Neutral: slow heavy sway, core breathing.
	var t_body := Vector3(0.02 * sin(_time * 0.6), 0.0, 0.03 * sin(_time * 0.45))
	var t_head := Vector3.ZERO
	var t_arm_r := Vector3(0.06 * sin(_time * 0.6), 0, -0.05)
	var t_arm_l := Vector3(-0.06 * sin(_time * 0.6), 0, 0.05)
	var t_rig_y := 0.05 * sin(_time * 0.9)
	var blend := 8.0
	if not _core_exposed and hp > 0.0:
		_core_mat.emission_energy_multiplier = (1.5 if enraged else 0.8) + 0.25 * sin(_time * 2.2)
		_core_light.light_energy = (2.6 if enraged else 1.7) + 0.4 * sin(_time * 2.2)

	var state := motion_state()
	match state:
		"walk":
			_walk_phase += delta * (3.4 if enraged else 2.6)
			var s := sin(_walk_phase)
			t_rig_y = -absf(s) * 0.09
			t_body.z = s * 0.045
			t_body.x = 0.05
			t_arm_r.x = s * 0.16
			t_arm_l.x = -s * 0.16
			t_head.x = 0.04
			blend = 12.0
			var down := s < -0.85
			if down and not _was_step_down:
				emit_signal("stepped")
			_was_step_down = down
		"cast":
			# Both arms rise with the telegraph: the cast reads in motion.
			var prog := 1.0 - clampf(_telegraph_timer / _telegraph_duration, 0.0, 1.0)
			t_arm_r = Vector3(lerpf(0.0, 2.7, prog), 0, -0.35 * prog)
			t_arm_l = Vector3(lerpf(0.0, 2.45, prog), 0, 0.35 * prog)
			t_head.x = -0.3 * prog
			t_body.x = -0.06 * prog
			t_rig_y = 0.22 * prog
			_core_mat.emission_energy_multiplier = lerpf(1.0, 3.4, prog)
			_core_light.light_energy = lerpf(1.4, 4.5, prog)
			blend = 16.0
		"melee_windup":
			# Big anticipation: striking arm goes high, torso twists away.
			var prog := 1.0 - clampf(_windup_timer / _windup_duration, 0.0, 1.0)
			var wind_arm := Vector3(lerpf(0.0, 2.95, prog), 0, -0.25 * prog)
			var rest_arm := Vector3(lerpf(0.0, 0.5, prog), 0, 0.3 * prog)
			if _melee_use_left_arm:
				t_arm_l = wind_arm
				t_arm_r = rest_arm
			else:
				t_arm_r = wind_arm
				t_arm_l = rest_arm
			t_body.y = -0.38 * prog
			t_body.x = -0.1 * prog
			t_head.y = 0.2 * prog
			blend = 14.0
		"melee_strike":
			# The slam: arm crashes down, torso pitches into it.
			var slam := Vector3(0.55, 0, 0.1)
			var up := Vector3(2.6, 0, -0.3)
			if _melee_use_left_arm:
				t_arm_l = slam
				t_arm_r = up * 0.3
			else:
				t_arm_r = slam
				t_arm_l = up * 0.3
			t_body.x = 0.3
			t_body.y = 0.15
			t_rig_y = -0.12
			blend = 42.0
		"dead":
			t_arm_r = Vector3(0.85, 0, -0.4)
			t_arm_l = Vector3(0.85, 0, 0.4)
			t_head.x = 0.4
			blend = 5.0

	if _flinch > 0.0 and hp > 0.0:
		var f := clampf(_flinch / 0.12, 0.0, 1.0)
		t_body.x -= 0.07 * f  # a colossus barely flinches
		t_head.x += 0.08 * f

	var w := clampf(delta * blend, 0.0, 1.0)
	_p_body = Vector3(lerp_angle(_p_body.x, t_body.x, w), lerp_angle(_p_body.y, t_body.y, w), lerp_angle(_p_body.z, t_body.z, w))
	_p_head = Vector3(lerp_angle(_p_head.x, t_head.x, w), lerp_angle(_p_head.y, t_head.y, w), lerp_angle(_p_head.z, t_head.z, w))
	_p_arm_r = Vector3(lerp_angle(_p_arm_r.x, t_arm_r.x, w), lerp_angle(_p_arm_r.y, t_arm_r.y, w), lerp_angle(_p_arm_r.z, t_arm_r.z, w))
	_p_arm_l = Vector3(lerp_angle(_p_arm_l.x, t_arm_l.x, w), lerp_angle(_p_arm_l.y, t_arm_l.y, w), lerp_angle(_p_arm_l.z, t_arm_l.z, w))
	_p_rig_y = lerpf(_p_rig_y, t_rig_y, w)
	_body_p.rotation = _p_body
	_head_p.rotation = _p_head
	_arm_r.rotation = _p_arm_r
	_arm_l.rotation = _p_arm_l
	_rig.position.y = _p_rig_y
	var halo_a := 0.55 if _core_exposed else (0.4 if enraged else 0.26)
	var hm := _core_halo.material_override as StandardMaterial3D
	var hc := hm.albedo_color
	hc.a = halo_a + 0.08 * sin(_time * 2.2)
	hm.albedo_color = hc

# ---------------------------------------------------------------- damage

func take_damage(amount: float) -> void:
	if hp <= 0.0:
		return
	hp = maxf(0.0, hp - amount)
	emit_signal("hp_changed", hp, MAX_HP)
	_flash = 0.08
	_flinch = 0.12
	_body_mat.albedo_color = Color(0.7, 0.4, 0.32)
	if hp <= 0.0:
		active = false
		_telegraph_ring.visible = false
		_telegraph_inner.visible = false
		_pillar.visible = false
		_core_light.light_energy = 0.4
		emit_signal("died")
		# Collapse: fall over and sink.
		var tw := create_tween()
		tw.tween_property(self, "rotation:z", deg_to_rad(78.0), 0.7)
		tw.tween_property(self, "position:y", -0.6, 0.8)
	elif not enraged and hp <= MAX_HP * 0.5:
		enraged = true
		emit_signal("phase_changed")
