class_name Mob
extends CharacterBody3D
## A road-section mob, assembled by EnemyData.mob_spec from the same
## parts as the bosses (frame x core x pattern) — never hand-built.
## Mobs are the boss's rehearsal: a caster fires a small version of
## the boss's area skill, a charger rehearses the counter-stop, a
## chaser rehearses melee timing. Stealing stays boss-only for now;
## the spec already carries skill_id for a future expansion.

signal died(mob: Mob)
signal cast_fired(center: Vector3, radius: float, tag: String, damage: float)
signal melee_struck(mob: Mob, at: Vector3)
signal charge_stopped(mob: Mob)

enum State { IDLE, CHASE, MELEE_WINDUP, CAST, CHARGE_WINDUP, CHARGE, STAGGER, DEAD, LEAP }

const ARENA_LIMIT := 14.6

var spec: Dictionary = {}
var max_hp := 36.0
var hp := 36.0
var target: Node3D
## v18: road mobs clamp to the ruin corridor, not the arena disc.
var travel_mode := false
var _knockback := Vector3.ZERO  ## decaying hit impulse (v18 weight)
var _hit_stun_t := 0.0  ## brief chase pause while the blow lands

var _state: int = State.IDLE
var _t := 0.0
var _attack_cd := 0.0
var _cast_center := Vector3.ZERO
var _charge_dir := Vector3.ZERO
var _flash := 0.0
var _walk_phase := 0.0
var _dead_t := 0.0
var _beam_t := 0.0

var _rig: Node3D
var _arm_r: Node3D
var _arm_l: Node3D
# v17 skeletal presentation (standard skeleton + shared clips).
var _skel: Skeleton3D
var _anim: EnemyAnim
var _skeletal := false
var _body_mats: Array = []
var _tele_disc: MeshInstance3D
var _tele_mat: StandardMaterial3D
## v11: the mob cast gets the same timing ring as the boss's --
## it contracts onto the cast radius exactly at the firing instant.
var _tele_ring: MeshInstance3D
var _tele_ring_mat: StandardMaterial3D
var _cast_t0 := 0.0
var _beam: MeshInstance3D
var _lane: MeshInstance3D
var _lane_mat: StandardMaterial3D
## v12 visibility + telegraphs: attribute ground marker, the
## core material (charges up during the melee windup), and the
## strike flash that marks the firing instant.
var _marker: MeshInstance3D
var _core_mat: StandardMaterial3D
var _core_energy := 3.4
var _windup_duration := 0.5
var _strike_flash := 0.0
## v15 attack variations: the current attack's kind, the imp's
## leap bookkeeping, and the attribute residue patch a flame /
## lightning core leaves at its strike point.
var _attack_kind := ""
var _leap_cd := 0.0
var _leap_phase := ""
var _leap_from := Vector3.ZERO
var _leap_to := Vector3.ZERO
var _leap_dur := 0.4
var _residue: MeshInstance3D
var _residue_mat: StandardMaterial3D
var _residue_t := 0.0
var _residue_tick := 0.0

func _ready() -> void:
	if spec.is_empty():
		spec = EnemyData.mob_spec("imp", "flame", "chase")
	max_hp = float(spec["max_hp"])
	hp = max_hp
	scale = Vector3.ONE * float(spec["scale"]) * float(spec.get("model_scale", 1.0))
	add_to_group("hostile")
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.5
	cap.height = 1.9
	shape.shape = cap
	shape.position.y = 0.95
	add_child(shape)
	_build_body()
	_build_fx()
	_build_marker()

func activate(t: Node3D) -> void:
	target = t
	if _state == State.IDLE:
		_state = State.CHASE

func motion_state() -> String:
	match _state:
		State.IDLE: return "idle"
		State.CHASE: return "chase"
		State.MELEE_WINDUP: return "melee_windup"
		State.CAST: return "cast"
		State.CHARGE_WINDUP: return "charge_windup"
		State.CHARGE: return "charge"
		State.STAGGER: return "stagger"
		State.DEAD: return "dead"
		State.LEAP: return "leap_" + _leap_phase
	return "?"

# ------------------------------------------------------------------ combat

var _slow_t := 0.0
var _slow_factor := 1.0

## Anti-gravity field and similar: a timed speed multiplier.
func apply_slow(factor: float, dur: float) -> void:
	_slow_factor = factor
	_slow_t = maxf(_slow_t, dur)

func take_damage(amount: float, from_pos := Vector3.INF) -> void:
	if _state == State.DEAD:
		return
	if _state == State.CHARGE:
		# Counter-stop: a hit during the charge staggers it, exactly
		# like the boss's charge. This is the rehearsal's whole point.
		_state = State.STAGGER
		_t = 1.2
		charge_stopped.emit(self)
	elif from_pos != Vector3.INF and _state in [State.IDLE, State.CHASE, State.STAGGER]:
		# v18 hit weight: the blow shoves the mob along its line,
		# scaled by bulk -- imps skid, knights barely give. Never
		# during a windup/cast: the locked aim and its judgement
		# must not move (v12 contract).
		var away := global_position - from_pos
		away.y = 0.0
		if away.length() > 0.05:
			var bulk := maxf(0.3, float(spec.get("bulk", 0.5)))
			_knockback = away.normalized() * clampf(amount * 0.16 / bulk, 1.2, 5.2)
			_hit_stun_t = clampf(0.22 - bulk * 0.12, 0.08, 0.2)
	hp -= amount
	_flash = 1.0
	if hp <= 0.0:
		_die()
	elif _anim != null and _state in [State.IDLE, State.CHASE]:
		_anim.play_timed("hit", 0.35, 0.05)

func _die() -> void:
	_state = State.DEAD
	if _anim != null:
		_anim.play_timed("death", 0.6, 0.05)
	_dead_t = 0.0
	remove_from_group("hostile")
	_hide_fx()
	if _marker:
		_marker.visible = false
	died.emit(self)
	for child in get_children():
		if child is CollisionShape3D:
			(child as CollisionShape3D).disabled = true

func _physics_process(delta: float) -> void:
	if _state == State.DEAD:
		_dead_t += delta
		# v18: the corpse plays its fall, rests a beat, then sinks
		# into the paving -- death reads as an event, not a pop-out.
		if _dead_t > 0.65:
			global_position.y -= delta * 0.55
		if _dead_t > 1.05:
			queue_free()
		return
	if _state == State.IDLE or target == null:
		return
	_attack_cd = maxf(0.0, _attack_cd - delta)
	_leap_cd = maxf(0.0, _leap_cd - delta)
	_hit_stun_t = maxf(0.0, _hit_stun_t - delta)
	_update_residue(delta)
	if is_on_floor():
		velocity.y = -0.5
	else:
		velocity.y -= 22.0 * delta
	var to: Vector3 = target.global_position - global_position
	to.y = 0.0
	var dist := to.length()
	var dir := to / maxf(dist, 0.001)

	match _state:
		State.CHASE:
			_face_target()
			var move := Vector3.ZERO
			match String(spec["pattern_id"]):
				"cast":
					# Point-blank answer (v15): a caster shoves an
					# adjacent hero away instead of politely casting
					# into his face.
					if bool(spec.get("has_shove", false)) and _attack_cd <= 0.0 \
							and dist <= float(spec.get("shove_range", 2.1)):
						_begin_melee("shove")
						move = Vector3.ZERO
					else:
						var keep := float(spec["keep_distance"])
						if dist > keep + 1.0:
							move = dir
						elif dist < keep - 1.5:
							move = -dir
						if _attack_cd <= 0.0 and dist <= 12.0:
							_begin_cast()
				"charge":
					if dist > float(spec["melee_range"]):
						move = dir
					if _attack_cd <= 0.0:
						if dist <= 8.0 and dist > float(spec["melee_range"]):
							_begin_charge_windup()
						elif dist <= float(spec["melee_range"]):
							_begin_melee()
				_:  # chase
					if dist > float(spec["melee_range"]) * 0.8:
						move = dir
					if _attack_cd <= 0.0:
						# The imp's signature (v15): at mid range it
						# does not walk up -- it LEAPS, and the slash
						# lands where the hero stood at the windup.
						if bool(spec.get("has_leap", false)) and _leap_cd <= 0.0 \
								and dist >= float(spec.get("leap_range_min", 2.6)) \
								and dist <= float(spec.get("leap_range_max", 4.4)):
							_begin_leap()
						elif dist <= float(spec["melee_range"]):
							_begin_melee()
			_slow_t = maxf(0.0, _slow_t - delta)
			var spd := float(spec["speed"]) * (_slow_factor if _slow_t > 0.0 else 1.0)
			if _hit_stun_t > 0.0:
				spd = 0.0  # the blow owns this beat (v18 weight)
			velocity.x = move.x * spd
			velocity.z = move.z * spd
		State.MELEE_WINDUP:
			velocity.x = 0.0
			velocity.z = 0.0
			_t -= delta
			if _t <= 0.0:
				_strike()
		State.CAST:
			velocity.x = 0.0
			velocity.z = 0.0
			_t -= delta
			# Timing ring (physics-driven, like the boss's): it
			# contracts onto the cast radius as the timer runs out.
			var cfrac := clampf(_t / maxf(0.01, _cast_t0), 0.0, 1.0)
			var crr := float(spec["cast_radius"]) * lerpf(1.0, 1.9, cfrac)
			_tele_ring.scale = Vector3(crr, 0.15, crr)
			_tele_ring_mat.albedo_color.a = lerpf(0.9, 0.35, cfrac)
			if _t <= 0.0:
				_fire_cast()
		State.CHARGE_WINDUP:
			velocity.x = 0.0
			velocity.z = 0.0
			_t -= delta
			if _t <= 0.0:
				_state = State.CHARGE
				_t = 1.15
				_lane.visible = false
		State.CHARGE:
			velocity.x = _charge_dir.x * float(spec["charge_speed"])
			velocity.z = _charge_dir.z * float(spec["charge_speed"])
			_t -= delta
			move_and_slide()
			_clamp_arena()
			if is_on_wall() or _t <= 0.0:
				_state = State.STAGGER if is_on_wall() else State.CHASE
				_t = 0.8 if is_on_wall() else 0.0
				_attack_cd = float(spec["charge_cooldown"])
				return
			if target and global_position.distance_to(target.global_position) < 1.3:
				target.take_damage(float(spec["charge_damage"]), global_position)
				_state = State.CHASE
				_attack_cd = float(spec["charge_cooldown"])
			return
		State.STAGGER:
			velocity.x = 0.0
			velocity.z = 0.0
			_t -= delta
			if _t <= 0.0:
				_state = State.CHASE
		State.LEAP:
			velocity.x = 0.0
			velocity.z = 0.0
			_t -= delta
			if _leap_phase == "windup":
				if _t <= 0.0:
					_leap_phase = "air"
					_leap_dur = clampf(_leap_from.distance_to(_leap_to) / 11.0, 0.25, 0.45)
					_t = _leap_dur
			else:
				var lt := 1.0 - clampf(_t / maxf(0.01, _leap_dur), 0.0, 1.0)
				var lpos := _leap_from.lerp(_leap_to, lt)
				lpos.y = lerpf(_leap_from.y, _leap_to.y, lt) + sin(lt * PI) * 1.1
				global_position = lpos
				if _t <= 0.0:
					_land_leap()
				return  # position is driven directly this frame
	# v18 knockback rides on top of the state's own velocity and
	# decays fast; it never steers an attack (windups set no
	# knockback in the first place).
	if _knockback.length() > 0.05:
		velocity.x += _knockback.x
		velocity.z += _knockback.z
		_knockback = _knockback.move_toward(Vector3.ZERO, delta * 26.0)
	move_and_slide()
	_clamp_arena()

func _clamp_arena() -> void:
	if travel_mode:
		global_position = MeshKit.clamp_mob_to_road(global_position)
	else:
		global_position = MeshKit.clamp_to_radius(global_position, Vector3.ZERO, ARENA_LIMIT)

func _face_target() -> void:
	if not target:
		return
	var look := Vector3(target.global_position.x, global_position.y, target.global_position.z)
	if look.distance_to(global_position) > 0.05:
		look_at(look, Vector3.UP)

## Every normal attack starts here, and every one obeys the v12
## contract: a windup of at least 0.45 s, the aim locked at the
## windup's start, no tracking after release. The KIND is the
## frame's signature (v15): imp = slash (and the leap), knight =
## shield bash into a thrust, colossus = a frontal ground slam.
func _begin_melee(kind := "") -> void:
	_attack_kind = kind if kind != "" else String(spec.get("melee_kind", "slash"))
	_state = State.MELEE_WINDUP
	match _attack_kind:
		"bash":
			_windup_duration = float(spec.get("bash_windup", 0.45))
		"thrust":
			_windup_duration = float(spec.get("thrust_windup", 0.45))
		"slam":
			_windup_duration = float(spec.get("slam_windup", 0.6))
		"shove":
			_windup_duration = float(spec.get("shove_windup", 0.45))
		_:
			_windup_duration = float(spec["melee_windup"])
	_t = _windup_duration
	_face_target()  # aim once at the windup's start, then lock (v12)
	if _anim != null:
		var clip := _attack_kind if _attack_kind in ["bash", "thrust", "slam", "shove"] else "slash"
		_anim.play_impact(clip, _windup_duration)

func _strike() -> void:
	_state = State.CHASE
	_attack_cd = float(spec["melee_cooldown"])
	_strike_flash = 1.0  # the core flashes: "it comes NOW"
	melee_struck.emit(self, global_position)
	var kind := _attack_kind
	if target:
		var d := global_position.distance_to(target.global_position)
		var dmg := float(spec["melee_damage"])
		match kind:
			"bash":
				# Light, wide, and only the opener: the thrust is
				# the real question, chained immediately if the
				# hero is still in its reach.
				if d <= float(spec["melee_range"]) + 0.45 and _target_in_front(0.1):
					target.take_damage(dmg * 0.7, global_position)
				_spawn_residue(global_position + -global_transform.basis.z * 1.2)
				if d <= 4.2:
					_begin_melee("thrust")
				return
			"thrust":
				# Long and narrow: sidestep beats backstep.
				if d <= float(spec.get("thrust_range", 3.4)) + 0.3 and _target_in_front(0.55):
					target.take_damage(dmg * 1.15, global_position)
			"slam":
				# A frontal ground shock: too wide to sidestep,
				# but it travels along the floor -- a jump (or
				# standing fully behind him) is the answer.
				var grounded := true
				if target is CharacterBody3D:
					grounded = (target as CharacterBody3D).is_on_floor()
				if d <= float(spec.get("slam_radius", 2.7)) and grounded and _target_in_front(-0.2):
					target.take_damage(dmg, global_position)
			"shove":
				if d <= float(spec.get("shove_range", 2.1)) + 0.45 and _target_in_front(0.1):
					target.take_damage(dmg * 0.6, global_position)
					var away: Vector3 = target.global_position - global_position
					away.y = 0.0
					if away.length() > 0.05:
						(target as Node3D).global_position += away.normalized() * 1.6
			_:
				if d <= float(spec["melee_range"]) + 0.45 and _target_in_front():
					target.take_damage(dmg, global_position)
	_spawn_residue(global_position + -global_transform.basis.z * 1.2)

## The imp's leap slash: the landing point locks at the windup's
## start (the hero's position then), the slash is judged in the
## frontal arc AT the landing -- move during the windup and it
## whiffs, exactly like every other v12 attack.
func _begin_leap() -> void:
	_attack_kind = "leap"
	_state = State.LEAP
	_leap_phase = "windup"
	_windup_duration = float(spec.get("leap_windup", 0.5))
	_t = _windup_duration
	_face_target()
	_leap_from = global_position
	_leap_to = target.global_position
	_leap_to.y = global_position.y
	_leap_to = MeshKit.clamp_mob_to_road(_leap_to) if travel_mode \
		else MeshKit.clamp_to_radius(_leap_to, Vector3.ZERO, ARENA_LIMIT)
	if _anim != null:
		_anim.play_impact("leap", _windup_duration + 0.35)

func _land_leap() -> void:
	_state = State.CHASE
	_attack_cd = float(spec["melee_cooldown"])
	_leap_cd = float(spec.get("leap_cooldown", 3.5))
	_strike_flash = 1.0
	melee_struck.emit(self, global_position)
	if target:
		var d := global_position.distance_to(target.global_position)
		if d <= float(spec["melee_range"]) + 0.45 and _target_in_front():
			target.take_damage(float(spec["melee_damage"]), global_position)
	_spawn_residue(global_position)

# ------------------------------------------------------- residue

## Attribute residue (v15): a flame or lightning core leaves a
## small burning / sparking patch where its strike landed. It is
## a floor hazard, not a trap: short-lived, small, and it never
## ticks through a dodge's i-frames.
func _spawn_residue(at: Vector3) -> void:
	if not bool(spec.get("residue", false)) or _residue == null:
		return
	_residue.global_position = Vector3(at.x, 0.07, at.z)
	_residue.visible = true
	_residue_t = 1.6
	_residue_tick = 0.0

func _update_residue(delta: float) -> void:
	if _residue_t <= 0.0:
		return
	_residue_t -= delta
	if _residue_t <= 0.0:
		_residue.visible = false
		return
	_residue_tick -= delta
	if _residue_tick <= 0.0:
		_residue_tick = 0.5
		if target and not (target.has_method("is_invincible") and target.is_invincible()):
			var d: Vector3 = target.global_position - _residue.global_position
			d.y = 0.0
			if d.length() <= 0.95:
				target.take_damage(4.0, _residue.global_position)

## Test hooks (v15).
func last_attack_kind() -> String:
	return _attack_kind

func residue_active() -> bool:
	return _residue_t > 0.0

## The strike lands in front only. Once the windup starts the mob
## never re-aims (no _face_target outside CHASE), so stepping to
## the side or behind during the windup is a guaranteed dodge --
## v12 device feedback: windup-less hits could not be avoided.
func _target_in_front(min_dot := 0.3) -> bool:
	if target == null:
		return false
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	var to := target.global_position - global_position
	to.y = 0.0
	if fwd.length() < 0.01 or to.length() < 0.01:
		return true
	return fwd.normalized().dot(to.normalized()) >= min_dot

## Test hooks (v12): the windup every normal attack must carry,
## and whether the visibility marker is up.
func melee_windup_time() -> float:
	return float(spec["melee_windup"])

func has_ground_marker() -> bool:
	return _marker != null and _marker.visible

func _begin_cast() -> void:
	if String(spec["area_tag"]) == "":
		return
	_state = State.CAST
	_t = float(spec["cast_telegraph"])
	_cast_t0 = _t
	_cast_center = target.global_position
	_cast_center.y = 0.06
	_tele_disc.global_position = _cast_center
	_tele_disc.scale = Vector3.ONE * float(spec["cast_radius"])
	_tele_disc.visible = true
	_tele_ring.global_position = _cast_center + Vector3(0, 0.03, 0)
	var rr0 := float(spec["cast_radius"]) * 1.9
	_tele_ring.scale = Vector3(rr0, 0.15, rr0)
	_tele_ring.visible = true
	if _anim != null:
		_anim.play_impact("cast", _t)

func _fire_cast() -> void:
	_state = State.CHASE
	_attack_cd = float(spec["cast_interval"])
	_tele_disc.visible = false
	_tele_ring.visible = false
	_beam.global_position = _cast_center + Vector3(0, 3.5, 0)
	_beam.scale = Vector3.ONE * float(spec["cast_radius"]) * 0.45
	_beam.visible = true
	_beam_t = 0.22
	cast_fired.emit(_cast_center, float(spec["cast_radius"]), String(spec["area_tag"]), float(spec["cast_damage"]))

func _begin_charge_windup() -> void:
	_state = State.CHARGE_WINDUP
	_t = float(spec.get("charge_windup", 0.6))
	_face_target()
	var to: Vector3 = target.global_position - global_position
	to.y = 0.0
	_charge_dir = to.normalized() if to.length() > 0.05 else -global_transform.basis.z
	var len := 9.0
	_lane.global_position = global_position + _charge_dir * (len * 0.5) + Vector3(0, 0.07, 0)
	_lane.transform = Transform3D(Basis.looking_at(_charge_dir, Vector3.UP), _lane.global_position)
	_lane.scale = Vector3(1.0, 1.0, len)
	_lane.visible = true
	if _anim != null:
		_anim.play_impact("charge_windup", _t)

# ------------------------------------------------------------------ visuals

func _build_body() -> void:
	_rig = Node3D.new()
	add_child(_rig)
	var body_mat := MeshKit.std_mat(spec["body_color"])
	body_mat.emission_enabled = true
	body_mat.emission = spec["core_color"]
	body_mat.emission_energy_multiplier = 0.0
	var trim_mat := MeshKit.std_mat(spec["trim_color"])
	trim_mat.emission_enabled = true
	trim_mat.emission = spec["core_color"]
	trim_mat.emission_energy_multiplier = 0.0
	_body_mats = [body_mat, trim_mat]
	# Preferred path: the Blender-built model for this part combo
	# (models/<model_id>.glb, tools/blender/build_enemies.py), hung
	# on the same arm pivots the motion code poses.
	if _attach_model(body_mat, trim_mat):
		return
	var core_mat := MeshKit.glow_mat(spec["core_color"], 3.4, 0.4)
	_core_mat = core_mat
	var eye_mat := MeshKit.glow_mat(spec["eye_color"], 3.0, 0.4)
	MeshKit.box(_rig, Vector3(0.34, 0.7, 0.4), Vector3(-0.24, 0.35, 0), trim_mat)
	MeshKit.box(_rig, Vector3(0.34, 0.7, 0.4), Vector3(0.24, 0.35, 0), trim_mat)
	MeshKit.box(_rig, Vector3(1.15, 0.95, 0.62), Vector3(0, 1.18, 0), body_mat)
	# Chest core: the mob's small attribute light.
	var gem := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.17
	sm.height = 0.34
	gem.mesh = sm
	gem.material_override = core_mat
	gem.position = Vector3(0, 1.28, -0.33)
	_rig.add_child(gem)
	MeshKit.box(_rig, Vector3(0.56, 0.52, 0.56), Vector3(0, 1.95, 0), body_mat)
	MeshKit.box(_rig, Vector3(0.1, 0.07, 0.05), Vector3(-0.14, 1.98, -0.29), eye_mat)
	MeshKit.box(_rig, Vector3(0.1, 0.07, 0.05), Vector3(0.14, 1.98, -0.29), eye_mat)
	match String(spec["core_id"]):
		"lightning":
			var rod_l := MeshKit.box(_rig, Vector3(0.07, 0.6, 0.07), Vector3(-0.2, 2.45, 0), core_mat)
			rod_l.rotation.z = 0.25
			var rod_r := MeshKit.box(_rig, Vector3(0.07, 0.6, 0.07), Vector3(0.2, 2.45, 0), core_mat)
			rod_r.rotation.z = -0.25
		"flame":
			var crest := MeshKit.box(_rig, Vector3(0.12, 0.42, 0.3), Vector3(0, 2.4, 0), core_mat)
			crest.rotation.x = -0.2
	_arm_r = Node3D.new()
	_arm_r.position = Vector3(-0.74, 1.55, 0)
	_rig.add_child(_arm_r)
	MeshKit.box(_arm_r, Vector3(0.3, 0.95, 0.3), Vector3(0, -0.42, 0), body_mat)
	_arm_l = Node3D.new()
	_arm_l.position = Vector3(0.74, 1.55, 0)
	_rig.add_child(_arm_l)
	MeshKit.box(_arm_l, Vector3(0.3, 0.95, 0.3), Vector3(0, -0.42, 0), body_mat)

# ------------------------------------------------------------- 3D model

## Loads models/<model_id>.glb: a Blender shell bound to the
## standard enemy skeleton (v17), posed by the shared clip
## library. Every frame has a shell now (imp / knight / colossus
## / float), so the primitive build below is only the
## model-missing fallback.
func _attach_model(body_mat: StandardMaterial3D, trim_mat: StandardMaterial3D) -> bool:
	var model_id := String(spec.get("model_id", ""))
	if model_id == "":
		return false
	var path := "res://models/%s.glb" % model_id
	if not ResourceLoader.exists(path):
		return false
	var packed := load(path) as PackedScene
	if packed == null:
		return false
	var root := packed.instantiate() as Node3D
	if root == null:
		return false
	var skel := root.find_child("Skeleton3D", true, false) as Skeleton3D
	if skel == null:
		root.free()
		return false
	_rig.add_child(root)
	# Baked PBR sets (v8, TexLib): body/trim keep their material
	# objects (the hit flash drives their emission), only their
	# maps are swapped; the extra sets get flash-ready clones.
	var stone_src := TexLib.pbr("stone1k", Color.WHITE, 0.0, 1.0, 0.85)
	for bm in [body_mat, trim_mat]:
		bm.albedo_texture = stone_src.albedo_texture
		bm.normal_enabled = true
		bm.normal_texture = stone_src.normal_texture
		bm.normal_scale = 0.85
		bm.roughness_texture = stone_src.roughness_texture
		bm.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		bm.roughness = 1.0
	var trim_col: Color = spec["trim_color"]
	var metal_mat := TexLib.pbr("metal1k", trim_col.lerp(Color(0.62, 0.66, 0.75), 0.55)).duplicate() as StandardMaterial3D
	var cloth_mat := TexLib.pbr("cloth", trim_col.lerp(Color(0.30, 0.36, 0.58), 0.45)).duplicate() as StandardMaterial3D
	var leather_mat := TexLib.pbr("leather", Color(0.92, 0.74, 0.55)).duplicate() as StandardMaterial3D
	var hot_mat := TexLib.pbr("metal1k", Color(0.62, 0.20, 0.08)).duplicate() as StandardMaterial3D
	hot_mat.emission_enabled = true
	hot_mat.emission = Color(1.0, 0.24, 0.02)
	hot_mat.emission_energy_multiplier = 1.4
	for extra in [metal_mat, cloth_mat, leather_mat, hot_mat]:
		extra.emission_enabled = true
		if extra != hot_mat:
			extra.emission = spec["core_color"]
			extra.emission_energy_multiplier = 0.0
		_body_mats.append(extra)
	var core_glow := MeshKit.glow_mat(spec["core_color"], 3.4, 0.4)
	_core_mat = core_glow
	var mats := {
		"stone": body_mat, "dark": trim_mat, "metal": metal_mat,
		"cloth": cloth_mat, "leather": leather_mat, "hot": hot_mat,
		"core": core_glow,
		"eye": MeshKit.glow_mat(spec["eye_color"], 3.0, 0.4),
		"glow": MeshKit.glow_mat(spec["core_color"], 2.6, 0.4),
	}
	# v19 silhouette rim (see boss.gd); mobs get a touch more so
	# small bodies still read at road distance.
	MeshKit.add_rim(body_mat, Color(0.52, 0.64, 0.94), 0.22)
	MeshKit.add_rim(trim_mat, Color(0.45, 0.58, 0.90), 0.18)
	MeshKit.add_rim(metal_mat, Color(spec["core_color"]).lerp(Color(0.6, 0.7, 1.0), 0.5), 0.25)
	MeshKit.add_rim(cloth_mat, Color(0.40, 0.52, 0.90), 0.16)
	var core_found := MeshKit.map_materials(root, mats)
	if String(spec.get("frame_id", "")) == "knight":
		_tune_knight_shield(root)
	_skel = skel
	_anim = EnemyAnim.attach(root)
	if _anim == null:
		_rig.remove_child(root)
		root.free()
		_skel = null
		return false
	_skeletal = true
	if core_found != null:
		EnemyAnim.extract_to_bone(_skel, core_found, "Chest")
	return true

## Knight shield readability (v19): the kite shield used to hide
## the whole posture from the play camera. It now carries a bright
## attribute rim and a faint core wash, so its plane -- and the
## wind-up behind it -- reads as a shape, not a slab.
func _tune_knight_shield(root: Node) -> void:
	var shield_mat := TexLib.pbr("metal1k", Color(0.50, 0.54, 0.64)).duplicate() as StandardMaterial3D
	MeshKit.add_rim(shield_mat, Color(spec["core_color"]), 0.45)
	shield_mat.emission_enabled = true
	shield_mat.emission = spec["core_color"]
	shield_mat.emission_energy_multiplier = 0.12
	_body_mats.append(shield_mat)
	_apply_shield_mat(root, shield_mat)

func _apply_shield_mat(node: Node, mat: Material) -> void:
	if node is MeshInstance3D and ("Shield" in node.name):
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				var sm := mi.mesh.surface_get_material(i)
				if sm == null or not sm.resource_name.begins_with("Glow"):
					mi.set_surface_override_material(i, mat)
	for c in node.get_children():
		_apply_shield_mat(c, mat)

## Test hooks (v17).
func is_skeletal() -> bool:
	return _skeletal

func anim_state() -> String:
	return _anim.current() if _anim != null else ""

func skeleton_bone_names() -> Array:
	var out: Array = []
	if _skel != null:
		for i in _skel.get_bone_count():
			out.append(_skel.get_bone_name(i))
	return out

func _build_fx() -> void:
	var fx_parent := get_parent()
	_tele_mat = MeshKit.glow_mat(spec["tele_color"], 1.8, 0.5)
	_tele_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_tele_mat.albedo_color = Color(spec["tele_color"], 0.5)
	_tele_disc = MeshInstance3D.new()
	var dm := CylinderMesh.new()
	dm.top_radius = 1.0
	dm.bottom_radius = 1.0
	dm.height = 0.05
	_tele_disc.mesh = dm
	_tele_disc.material_override = _tele_mat
	_tele_disc.visible = false
	fx_parent.add_child(_tele_disc)
	_tele_ring_mat = MeshKit.glow_mat(Color(0.9, 0.98, 1.0), 2.2, 0.4)
	_tele_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_tele_ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_tele_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.93
	tm.outer_radius = 1.07
	tm.rings = 48
	tm.ring_segments = 6
	_tele_ring.mesh = tm
	_tele_ring.scale.y = 0.15
	_tele_ring.material_override = _tele_ring_mat
	_tele_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tele_ring.visible = false
	fx_parent.add_child(_tele_ring)
	var beam_mat := MeshKit.glow_mat(spec["core_color"], 3.2, 0.4)
	_beam = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.5
	cm.bottom_radius = 0.5
	cm.height = 7.0
	_beam.mesh = cm
	_beam.material_override = beam_mat
	_beam.visible = false
	fx_parent.add_child(_beam)
	_lane_mat = MeshKit.glow_mat(spec["tele_color"], 1.6, 0.5)
	_lane_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_lane_mat.albedo_color = Color(spec["tele_color"], 0.4)
	_lane = MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(1.1, 0.04, 1.0)
	_lane.mesh = lm
	_lane.material_override = _lane_mat
	_lane.visible = false
	fx_parent.add_child(_lane)
	# Attribute residue patch (v15): a flat disc in the core's
	# colour -- embers for flame, a sparking pool for lightning.
	_residue_mat = MeshKit.glow_mat(spec["core_color"], 2.6, 0.5)
	_residue_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_residue_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_residue_mat.albedo_color = Color(spec["core_color"], 0.55)
	_residue = MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 0.95
	rm.bottom_radius = 0.95
	rm.height = 0.04
	_residue.mesh = rm
	_residue.material_override = _residue_mat
	_residue.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_residue.visible = false
	fx_parent.add_child(_residue)

## v12 visibility: a ground ring in the mob's attribute colour —
## the enemy counterpart of the hero's cyan ring, in the colour
## that says WHICH enemy this is — plus a small attribute light,
## so a mob stays locatable in the dark arena before its body
## resolves (device feedback: imps sank into the dark).
func _build_marker() -> void:
	var mat := MeshKit.glow_mat(spec["core_color"], 2.4, 0.5)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(spec["core_color"], 0.6)
	_marker = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.02
	tm.outer_radius = 1.22
	tm.rings = 40
	tm.ring_segments = 6
	_marker.mesh = tm
	_marker.scale = Vector3(1.0, 0.15, 1.0)
	_marker.position = Vector3(0, 0.1, 0)
	_marker.material_override = mat
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_marker)
	var light := OmniLight3D.new()
	light.light_color = spec["light_color"]
	light.light_energy = 1.15
	light.omni_range = 3.4
	light.position = Vector3(0, 1.6, 0)
	add_child(light)

## Current world radius of the cast timing ring (-1 while hidden).
func cast_ring_radius() -> float:
	if _tele_ring == null or not _tele_ring.visible:
		return -1.0
	return _tele_ring.scale.x

func _hide_fx() -> void:
	if _tele_disc:
		_tele_disc.visible = false
	if _tele_ring:
		_tele_ring.visible = false
	if _beam:
		_beam.visible = false
	if _lane:
		_lane.visible = false
	if _residue:
		_residue.visible = false
	_residue_t = 0.0

func _exit_tree() -> void:
	for n in [_tele_disc, _tele_ring, _beam, _lane, _residue]:
		if is_instance_valid(n):
			n.queue_free()

## v17 presentation driver (see Boss._drive_animation): attack /
## cast clips are impact-synced by their begin hooks and locked;
## this owns locomotion and priority states.
func _drive_animation(delta: float) -> void:
	if _anim == null:
		return
	var desired := ""
	var speed := 1.0
	match _state:
		State.DEAD:
			desired = "death"
		State.STAGGER:
			desired = "stagger"
		State.CHARGE:
			desired = "charge"
			speed = 1.2
		State.CHASE:
			var moving := Vector2(velocity.x, velocity.z).length() > 0.4
			if String(spec.get("frame_id", "")) == "float":
				desired = "hover"
			elif moving:
				desired = "walk"
				speed = float(spec.get("anim_style", {}).get("tempo", 1.0))
			else:
				desired = "idle"
				speed = float(spec.get("anim_style", {}).get("tempo", 1.0))
		State.IDLE:
			desired = "hover" if String(spec.get("frame_id", "")) == "float" else "idle"
	_anim.update(delta, desired, speed)
	# Secondary motion the clips do not carry: hover bob for the
	# float frame, cape / orbit sway.
	if String(spec.get("frame_id", "")) == "float" and _state != State.DEAD:
		_rig.position.y = 0.16 + 0.06 * sin(Time.get_ticks_msec() * 0.004)
	elif _state == State.CHASE and Vector2(velocity.x, velocity.z).length() > 0.4:
		_walk_phase += delta * 10.0
		_rig.position.y = absf(sin(_walk_phase)) * 0.05
	else:
		_rig.position.y = lerpf(_rig.position.y, 0.0, delta * 8.0)
	if _skel != null:
		EnemyAnim.apply_amplitude(_skel,
			float(spec.get("anim_style", {}).get("amp", 1.0)),
		float(spec.get("anim_style", {}).get("torso_amp", 1.0)))
		var style: Dictionary = spec.get("anim_style", {})
		var chest_b := _skel.find_bone("Chest")
		if chest_b >= 0 and float(style.get("hunch", 0.0)) != 0.0:
			_skel.set_bone_pose_rotation(chest_b,
				_skel.get_bone_pose_rotation(chest_b)
				* Quaternion(Vector3.RIGHT, float(style["hunch"])))
		for pair2 in [["RightUpperArm", -1.0], ["LeftUpperArm", 1.0]]:
			var ab := _skel.find_bone(pair2[0])
			if ab >= 0 and float(style.get("spread", 0.0)) != 0.0:
				_skel.set_bone_pose_rotation(ab,
					_skel.get_bone_pose_rotation(ab)
					* Quaternion(Vector3.BACK, float(style["spread"]) * float(pair2[1])))
		var cape := _skel.find_bone("Prop_Cape")
		if cape >= 0:
			var crest := _skel.get_bone_rest(cape).basis.get_rotation_quaternion()
			_skel.set_bone_pose_rotation(cape, crest
				* Quaternion(Vector3.RIGHT, 0.08 * sin(Time.get_ticks_msec() * 0.005)))
		var orbit := _skel.find_bone("Prop_Orbit")
		if orbit >= 0:
			var orest := _skel.get_bone_rest(orbit).basis.get_rotation_quaternion()
			_skel.set_bone_pose_rotation(orbit, orest
				* Quaternion(Vector3.UP, Time.get_ticks_msec() * 0.00035))

func _process(delta: float) -> void:
	_flash = maxf(0.0, _flash - delta * 6.0)
	# v12: a constant attribute sheen (0.3) keeps the body from
	# sinking into the dark; the hit flash rides on top of it.
	for m in _body_mats:
		(m as StandardMaterial3D).emission_energy_multiplier = 0.3 + _flash * 1.6
	_strike_flash = maxf(0.0, _strike_flash - delta * 5.0)
	if _core_mat:
		var ce := _core_energy + _strike_flash * 3.0
		if _state == State.MELEE_WINDUP:
			# The core visibly charges as the windup progresses:
			# brightness IS the timer.
			var prog := 1.0 - clampf(_t / maxf(0.01, _windup_duration), 0.0, 1.0)
			ce += prog * 3.2
		_core_mat.emission_energy_multiplier = ce
	if _beam_t > 0.0:
		_beam_t -= delta
		_beam.visible = _beam_t > 0.0
	if _residue_t > 0.0 and _residue:
		# Embers gutter / arcs sputter, and the patch fades out
		# over its short life so its end is never a surprise.
		_residue_mat.albedo_color.a = clampf(_residue_t / 1.6, 0.0, 1.0) * 0.55
		_residue_mat.emission_energy_multiplier = 2.2 + sin(Time.get_ticks_msec() * 0.03) * 0.7
	if _tele_disc.visible:
		_tele_mat.emission_energy_multiplier = 1.6 + sin(Time.get_ticks_msec() * 0.02) * 0.7
	if not _rig:
		return
	# v18 hit squash: the body compresses for a frame or two under
	# the blow (presentation only; the capsule never changes).
	_rig.scale = Vector3(1.0 + _flash * 0.07, 1.0 - _flash * 0.09, 1.0 + _flash * 0.07)
	if _skeletal:
		_drive_animation(delta)
		return
	match _state:
		State.CHASE:
			var moving := Vector2(velocity.x, velocity.z).length() > 0.4
			if moving:
				_walk_phase += delta * 10.0
				_rig.position.y = absf(sin(_walk_phase)) * 0.09
				_arm_r.rotation.x = sin(_walk_phase) * 0.55
				_arm_l.rotation.x = -sin(_walk_phase) * 0.55
			else:
				_rig.position.y = 0.0
				_arm_r.rotation.x = lerpf(_arm_r.rotation.x, 0.0, delta * 8.0)
				_arm_l.rotation.x = lerpf(_arm_l.rotation.x, 0.0, delta * 8.0)
		State.MELEE_WINDUP:
			# Anticipation (v12): the arm rises AND the whole body
			# leans back, so the windup reads at a glance. The v15
			# kinds bend that shape: the bash leads with the LEFT
			# (shield) arm, the thrust pulls the spear arm low and
			# back, the slam raises both arms, the shove leans in.
			match _attack_kind:
				"bash":
					_arm_l.rotation.x = lerpf(_arm_l.rotation.x, -1.7, delta * 14.0)
					_rig.rotation.x = lerpf(_rig.rotation.x, -0.18, delta * 10.0)
				"thrust":
					_arm_r.rotation.x = lerpf(_arm_r.rotation.x, 0.85, delta * 14.0)
					_rig.rotation.x = lerpf(_rig.rotation.x, 0.14, delta * 10.0)
				"slam":
					_arm_r.rotation.x = lerpf(_arm_r.rotation.x, -2.5, delta * 14.0)
					_arm_l.rotation.x = lerpf(_arm_l.rotation.x, -2.5, delta * 14.0)
					_rig.rotation.x = lerpf(_rig.rotation.x, -0.34, delta * 10.0)
				"shove":
					_arm_r.rotation.x = lerpf(_arm_r.rotation.x, -1.2, delta * 14.0)
					_arm_l.rotation.x = lerpf(_arm_l.rotation.x, -1.2, delta * 14.0)
					_rig.rotation.x = lerpf(_rig.rotation.x, 0.22, delta * 10.0)
				_:
					_arm_r.rotation.x = lerpf(_arm_r.rotation.x, -2.4, delta * 14.0)
					_rig.rotation.x = lerpf(_rig.rotation.x, -0.3, delta * 10.0)
		State.LEAP:
			if _leap_phase == "windup":
				# The crouch: small body, deep coil.
				_rig.rotation.x = lerpf(_rig.rotation.x, 0.34, delta * 12.0)
				_arm_r.rotation.x = lerpf(_arm_r.rotation.x, 0.8, delta * 12.0)
				_arm_l.rotation.x = lerpf(_arm_l.rotation.x, 0.8, delta * 12.0)
			else:
				_rig.rotation.x = lerpf(_rig.rotation.x, -0.25, delta * 12.0)
				_arm_r.rotation.x = lerpf(_arm_r.rotation.x, -1.9, delta * 12.0)
				_arm_l.rotation.x = lerpf(_arm_l.rotation.x, -1.9, delta * 12.0)
		State.CAST:
			_arm_r.rotation.x = lerpf(_arm_r.rotation.x, -2.8, delta * 10.0)
			_arm_l.rotation.x = lerpf(_arm_l.rotation.x, -2.8, delta * 10.0)
		State.CHARGE_WINDUP:
			_rig.rotation.x = lerpf(_rig.rotation.x, 0.32, delta * 10.0)
		State.CHARGE:
			_rig.rotation.x = 0.32
		State.STAGGER:
			_rig.rotation.x = 0.0
			_rig.rotation.z = sin(Time.get_ticks_msec() * 0.03) * 0.08
		State.DEAD:
			_rig.rotation.z = 0.0
			_rig.rotation.x = lerpf(_rig.rotation.x, -PI * 0.5, delta * 7.0)
			_rig.position.y = -_dead_t * 0.25
	if _state != State.CHARGE and _state != State.CHARGE_WINDUP and _state != State.DEAD and _state != State.MELEE_WINDUP and _state != State.LEAP:
		_rig.rotation.x = lerpf(_rig.rotation.x, 0.0, delta * 8.0)
