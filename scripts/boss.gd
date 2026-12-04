class_name Boss
extends CharacterBody3D
## Mid-boss "Ignis, the Flame Colossus" (prototype, primitive meshes).
## Skill attack: telegraphed fire pillar on the player's position.
## The steal condition is judged in main.gd from the skill_fired signal.

signal hp_changed(current: float, maximum: float)
signal died
signal skill_telegraphed(center: Vector3)
signal skill_fired(center: Vector3, radius: float)

const MAX_HP := 300.0
const SPEED := 2.3
const MELEE_RANGE := 3.1
const MELEE_DAMAGE := 10.0
const MELEE_WINDUP := 0.35
const MELEE_COOLDOWN := 1.1
const SKILL_DAMAGE := 25.0
const SKILL_RADIUS := 2.4
const SKILL_TELEGRAPH_TIME := 1.15
const SKILL_INTERVAL := 3.6  ## time between skill attacks while active
const SKILL_RANGE := 16.0
const ARENA_RADIUS := 14.6

enum State { INACTIVE, CHASE, MELEE_WINDUP, TELEGRAPH }

var hp := MAX_HP
var active := false
var target: Node3D

var _state: int = State.INACTIVE
var _skill_timer := 2.0  ## first skill comes a bit early so the loop is seen fast
var _melee_cooldown := 0.0
var _windup_timer := 0.0
var _telegraph_timer := 0.0
var _telegraph_center := Vector3.ZERO
var _flash := 0.0

var _core_mat: StandardMaterial3D
var _core: MeshInstance3D
var _body_mat: StandardMaterial3D
var _arm_r: MeshInstance3D
var _telegraph_ring: MeshInstance3D
var _telegraph_inner: MeshInstance3D
var _pillar: MeshInstance3D
var _pillar_timer := 0.0
var _core_exposed := false
var _core_pulse := 0.0

func _ready() -> void:
	add_to_group("hostile")
	_build_body()
	_build_skill_visuals()
	hp = MAX_HP

func _build_body() -> void:
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.95
	cap.height = 3.2
	col.shape = cap
	col.position.y = 1.6
	add_child(col)

	_body_mat = StandardMaterial3D.new()
	_body_mat.albedo_color = Color(0.32, 0.3, 0.34)
	_body_mat.roughness = 0.85
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.9, 2.4, 1.2)
	body.mesh = bm
	body.material_override = _body_mat
	body.position.y = 1.9
	add_child(body)

	var head := MeshInstance3D.new()
	var hm := BoxMesh.new()
	hm.size = Vector3(0.9, 0.7, 0.9)
	head.mesh = hm
	head.material_override = _body_mat
	head.position.y = 3.5
	add_child(head)

	# Glowing eye slit.
	var eye := MeshInstance3D.new()
	var em := BoxMesh.new()
	em.size = Vector3(0.6, 0.08, 0.05)
	eye.mesh = em
	var eye_mat := StandardMaterial3D.new()
	eye_mat.albedo_color = Color(1, 0.3, 0.05)
	eye_mat.emission_enabled = true
	eye_mat.emission = Color(1, 0.25, 0.02)
	eye_mat.emission_energy_multiplier = 3.0
	eye.material_override = eye_mat
	eye.position = Vector3(0, 3.55, -0.46)
	add_child(eye)

	# Arms (boxes on pivots would need extra nodes; simple offset boxes).
	_arm_r = MeshInstance3D.new()
	var am := BoxMesh.new()
	am.size = Vector3(0.55, 1.9, 0.55)
	_arm_r.mesh = am
	_arm_r.material_override = _body_mat
	_arm_r.position = Vector3(1.3, 2.0, 0)
	add_child(_arm_r)
	var arm_l := MeshInstance3D.new()
	arm_l.mesh = am
	arm_l.material_override = _body_mat
	arm_l.position = Vector3(-1.3, 2.0, 0)
	add_child(arm_l)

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
	_core.position = Vector3(0, 2.2, -0.62)
	add_child(_core)

	# Hover base (floating colossus: a rock cone instead of legs).
	var base := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.85
	cm.bottom_radius = 0.25
	cm.height = 1.1
	base.mesh = cm
	base.material_override = _body_mat
	base.position.y = 0.55
	add_child(base)

func _build_skill_visuals() -> void:
	# Telegraph: translucent red disc + shrinking inner disc (timing cue).
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(1, 0.15, 0.05, 0.35)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_ring = MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = SKILL_RADIUS
	rm.bottom_radius = SKILL_RADIUS
	rm.height = 0.06
	_telegraph_ring.mesh = rm
	_telegraph_ring.material_override = ring_mat
	_telegraph_ring.visible = false

	var inner_mat := StandardMaterial3D.new()
	inner_mat.albedo_color = Color(1, 0.5, 0.1, 0.55)
	inner_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	inner_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_inner = MeshInstance3D.new()
	var im := CylinderMesh.new()
	im.top_radius = SKILL_RADIUS
	im.bottom_radius = SKILL_RADIUS
	im.height = 0.08
	_telegraph_inner.mesh = im
	_telegraph_inner.material_override = inner_mat
	_telegraph_inner.visible = false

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

# ---------------------------------------------------------------- process

func _physics_process(delta: float) -> void:
	_flash = maxf(0.0, _flash - delta)
	if _flash <= 0.0 and _body_mat.albedo_color != Color(0.32, 0.3, 0.34):
		_body_mat.albedo_color = Color(0.32, 0.3, 0.34)
	_melee_cooldown = maxf(0.0, _melee_cooldown - delta)
	if _pillar_timer > 0.0:
		_pillar_timer -= delta
		if _pillar_timer <= 0.0:
			_pillar.visible = false
	if _core_exposed:
		_core_pulse += delta * 6.0
		var s := 1.0 + 0.18 * sin(_core_pulse)
		_core.scale = Vector3(s, s, s)

	if not active or hp <= 0.0 or target == null:
		velocity = Vector3.ZERO
		return

	var to_target: Vector3 = target.global_position - global_position
	to_target.y = 0.0
	var dist := to_target.length()
	if dist > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(to_target.x, to_target.z) + PI, 1.0 - pow(0.001, delta))

	match _state:
		State.CHASE:
			var planar := Vector3.ZERO
			if dist > MELEE_RANGE * 0.9:
				planar = to_target.normalized() * SPEED
			velocity = Vector3(planar.x, -9.8 if not is_on_floor() else 0.0, planar.z)
			move_and_slide()
			_clamp_to_arena()
			if dist <= MELEE_RANGE and _melee_cooldown <= 0.0:
				_state = State.MELEE_WINDUP
				_windup_timer = MELEE_WINDUP
				_arm_r.position.y = 2.9  # raise arm
			_skill_timer -= delta
			if _skill_timer <= 0.0 and dist <= SKILL_RANGE:
				_begin_telegraph()
		State.MELEE_WINDUP:
			velocity = Vector3.ZERO
			_windup_timer -= delta
			if _windup_timer <= 0.0:
				_arm_r.position.y = 2.0
				_melee_cooldown = MELEE_COOLDOWN
				_state = State.CHASE
				if dist <= MELEE_RANGE + 0.5:
					if target.has_method("take_damage"):
						target.take_damage(MELEE_DAMAGE)
		State.TELEGRAPH:
			velocity = Vector3.ZERO
			_telegraph_timer -= delta
			var frac := clampf(_telegraph_timer / SKILL_TELEGRAPH_TIME, 0.0, 1.0)
			_telegraph_inner.scale = Vector3(frac, 1.0, frac)
			if _telegraph_timer <= 0.0:
				_fire_skill()

func _clamp_to_arena() -> void:
	var p := global_position
	p.y = 0.0
	if p.length() > ARENA_RADIUS:
		p = p.normalized() * ARENA_RADIUS
		global_position = Vector3(p.x, global_position.y, p.z)

# ---------------------------------------------------------------- skill

func _begin_telegraph() -> void:
	_attach_skill_visuals()
	_state = State.TELEGRAPH
	_telegraph_timer = SKILL_TELEGRAPH_TIME
	_telegraph_center = target.global_position
	_telegraph_center.y = 0.0
	_telegraph_ring.global_position = _telegraph_center + Vector3(0, 0.05, 0)
	_telegraph_inner.global_position = _telegraph_center + Vector3(0, 0.06, 0)
	_telegraph_ring.visible = true
	_telegraph_inner.visible = true
	_telegraph_inner.scale = Vector3.ONE
	_arm_r.position.y = 2.9
	emit_signal("skill_telegraphed", _telegraph_center)

func _fire_skill() -> void:
	_telegraph_ring.visible = false
	_telegraph_inner.visible = false
	_arm_r.position.y = 2.0
	_pillar.global_position = _telegraph_center + Vector3(0, 3.5, 0)
	_pillar.visible = true
	_pillar_timer = 0.35
	_state = State.CHASE
	_skill_timer = SKILL_INTERVAL
	emit_signal("skill_fired", _telegraph_center, SKILL_RADIUS)

# ---------------------------------------------------------------- damage

func take_damage(amount: float) -> void:
	if hp <= 0.0:
		return
	hp = maxf(0.0, hp - amount)
	emit_signal("hp_changed", hp, MAX_HP)
	_flash = 0.08
	_body_mat.albedo_color = Color(0.85, 0.5, 0.4)
	if hp <= 0.0:
		active = false
		_telegraph_ring.visible = false
		_telegraph_inner.visible = false
		_pillar.visible = false
		emit_signal("died")
		# Fall over and sink slightly: simple death presentation.
		var tw := create_tween()
		tw.tween_property(self, "rotation:z", deg_to_rad(78.0), 0.7)
		tw.tween_property(self, "position:y", -0.6, 0.8)
