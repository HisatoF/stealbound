class_name StealMain
extends Node3D
## STEALBOUND prototype: the steal loop, now driven by the enemy
## factory (EnemyData). A run is two battles back to back; each boss
## is assembled from parts (frame x core x pattern x rank) and its
## steal condition is a list of layers that must ALL be filled before
## the kill, or the skill is lost for this run (arcade rule).
##
## Presentation follows the approved art direction: a dark navy night
## ruin lit by a single strong attribute color per boss, a close
## combat camera, hitstop / shake / sparks, synthesized SFX, and the
## steal moment played as light streaming from the core to the player.

enum Phase { INTRO, ROAD, BATTLE, WON, MISSED, DEAD }

## Dodge counts as a "just dodge" if i-frames are active at the firing
## instant, or the dodge started within this window before it.
const JUST_WINDOW_MSEC := 320
const AREA_MARGIN := 0.4
const CAMERA_OFFSET := Vector3(0, 9.6, 7.0)

var phase: int = Phase.INTRO
var counter_count := 0  ## total progress across all layers
var steal_ready := false

var route := "normal"
var battle_index := 0
var road_enabled := true  ## tests may disable to jump straight to the boss
var _road_waves: Array = []
var _wave_index := 0
var _mobs: Array = []
var _counter_taught := false
var battles: Array = []
var spec: Dictionary = {}
var layers: Array = []  ## [{source, needed, text, count}]

var player: Player
var boss: Boss
var hud: HUD
var sfx: SfxBank
var _camera: Camera3D
var _dummy: PracticeDummy

var _trauma := 0.0
var _ts_until := 0  ## msec until Engine.time_scale restores
var _debug_charge := false  ## ?charge=1: force boss charges for screenshots
var _debug_charge_t := 0.0
var _skill_light: OmniLight3D
var _burst_sparks: GPUParticles3D
var _burst_dust: GPUParticles3D
var _burst_cyan: GPUParticles3D
var _sparks_mat: StandardMaterial3D
var _embers_mat: StandardMaterial3D
var _ring_mat: StandardMaterial3D
var _accent := Color(1.0, 0.45, 0.1)  ## current boss's attribute color
var _orbs: Array = []  ## steal light-stream orbs {node, t, from, ctrl}

func _ready() -> void:
	_build_environment()
	_build_arena()
	_build_fx()
	sfx = SfxBank.new()
	add_child(sfx)
	player = Player.new()
	player.position = Vector3(0, 0.1, 8)
	add_child(player)
	hud = HUD.new()
	add_child(hud)
	hud.player_ref = player

	_camera = Camera3D.new()
	_camera.fov = 52.0
	add_child(_camera)
	_camera.global_position = player.global_position + CAMERA_OFFSET
	_camera.look_at(player.global_position + Vector3(0, 1, 0), Vector3.UP)

	player.hp_changed.connect(func(c: float, m: float) -> void: hud.set_player_hp(c, m))
	player.died.connect(_on_player_died)
	player.swung.connect(func(stage: int) -> void: sfx.play(["swing", "swing2", "swing3"][stage - 1], -5.0))
	player.hit_connected.connect(_on_player_hit_connected)
	player.hurt.connect(func() -> void:
		_add_shake(0.32)
		sfx.play("hurt", -3.0))
	player.skill_used.connect(func() -> void: sfx.play("zap" if player.current_skill == "lightning_dash" else "dodge", -2.0, 1.35))
	hud.start_pressed.connect(start_battle)
	hud.route_chosen.connect(choose_route)
	hud.next_pressed.connect(next_battle)
	hud.restart_pressed.connect(func() -> void: get_tree().reload_current_scene())
	hud.set_player_hp(player.hp, player.max_hp)

	battles = EnemyData.ROUTES["normal"].duplicate()
	_setup_battle(0)
	hud.show_route()
	_apply_debug_params()

func _exit_tree() -> void:
	Engine.time_scale = 1.0

## Verification shortcut for web builds: ?route=elite / ?battle=2
## jumps straight to a battle's disclosure (battle=2 also grants the
## first battle's skill, as if it had been stolen).
func _apply_debug_params() -> void:
	if not OS.has_feature("web"):
		return
	if not Engine.has_singleton("JavaScriptBridge"):
		return
	var qs = JavaScriptBridge.eval("window.location.search")
	if typeof(qs) != TYPE_STRING:
		return
	if qs.contains("route=elite"):
		choose_route("elite")
	if qs.contains("battle=2"):
		debug_goto_battle(1)
	if qs.contains("road=0"):
		road_enabled = false
	if qs.contains("start=1"):
		start_battle()
	if qs.contains("charge=1"):
		_debug_charge = true
	if qs.contains("expose=1") and phase == Phase.BATTLE:
		# Screenshot shortcut: fill every layer so the core exposes.
		for l in layers:
			l["count"] = int(l["needed"])
			counter_count += int(l["needed"])
		_refresh_condition_hud(false)
		_check_steal_ready()

func choose_route(r: String) -> void:
	if phase != Phase.INTRO or battle_index != 0:
		return
	route = r
	battles = EnemyData.ROUTES[r].duplicate()
	_setup_battle(0)

## Test/verification helper: jump to a battle, granting earlier skills.
func debug_goto_battle(idx: int) -> void:
	for i in idx:
		var prev := EnemyData.enemy_spec(battles[i])
		player.unlock_skill(prev["skill_id"])
	battle_index = idx
	_setup_battle(idx)

func _process(delta: float) -> void:
	if _ts_until > 0 and Time.get_ticks_msec() >= _ts_until:
		_ts_until = 0
		Engine.time_scale = 1.0
	if _debug_charge and phase == Phase.BATTLE and boss and boss.active:
		_debug_charge_t += delta
		if _debug_charge_t > 2.2 and boss.motion_state() in ["walk", "idle"]:
			_debug_charge_t = 0.0
			boss._begin_charge()
	if _skill_light:
		_skill_light.light_energy = maxf(0.0, _skill_light.light_energy - delta * 9.0)
	_update_orbs(delta)
	if _camera and player:
		var focus := player.global_position
		if boss and boss.hp > 0.0 and phase == Phase.BATTLE:
			focus = player.global_position * 0.6 + boss.global_position * 0.4
		focus.y = 0.0
		var desired := focus + CAMERA_OFFSET
		_camera.global_position = _camera.global_position.lerp(desired, 1.0 - pow(0.001, delta))
		_trauma = maxf(0.0, _trauma - delta * 1.7)
		if _trauma > 0.0:
			var sh := _trauma * _trauma
			_camera.global_position += Vector3(randf_range(-1, 1), randf_range(-0.7, 0.7), randf_range(-0.4, 0.4)) * sh * 0.55
		_camera.look_at(focus + Vector3(0, 1.1, 0), Vector3.UP)

# ---------------------------------------------------------------- juice

func _add_shake(amount: float) -> void:
	_trauma = minf(1.0, _trauma + amount)

## Brief time warp (hitstop / slow motion), restored on real time.
func _time_warp(scale: float, dur_ms: int) -> void:
	var until := Time.get_ticks_msec() + dur_ms
	if until >= _ts_until:
		_ts_until = until
		Engine.time_scale = scale

func _build_fx() -> void:
	_burst_sparks = _make_burst(Color(1.0, 0.62, 0.18), 26, 7.0, 0.09, -12.0)
	_sparks_mat = _burst_sparks.draw_pass_1.surface_get_material(0) as StandardMaterial3D
	_burst_dust = _make_burst(Color(0.45, 0.42, 0.5), 20, 4.0, 0.14, -3.0)
	_burst_cyan = _make_burst(Color(0.3, 0.9, 1.0), 22, 5.5, 0.08, -6.0)
	_skill_light = OmniLight3D.new()
	_skill_light.light_color = Color(1.0, 0.45, 0.1)
	_skill_light.light_energy = 0.0
	_skill_light.omni_range = 11.0
	add_child(_skill_light)

func _make_burst(color: Color, count: int, speed: float, size: float, gravity: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = count
	p.lifetime = 0.45
	p.one_shot = true
	p.explosiveness = 0.92
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 58.0
	pm.initial_velocity_min = speed * 0.45
	pm.initial_velocity_max = speed
	pm.gravity = Vector3(0, gravity, 0)
	pm.scale_min = 0.7
	pm.scale_max = 1.3
	pm.color = color
	p.process_material = pm
	var mesh := BoxMesh.new()
	mesh.size = Vector3(size, size, size)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 2.0
	mesh.material = m
	p.draw_pass_1 = mesh
	p.emitting = false
	add_child(p)
	return p

func _burst(p: GPUParticles3D, at: Vector3) -> void:
	p.global_position = at
	p.restart()

func _flash_skill_light(at: Vector3, energy: float) -> void:
	_skill_light.global_position = at
	_skill_light.light_energy = energy

func _on_player_hit_connected(at: Vector3, heavy: bool) -> void:
	_burst(_burst_sparks, at)
	if heavy:
		_time_warp(0.03, 75)
		_add_shake(0.2)
		sfx.play("hit3", -2.0)
	else:
		_time_warp(0.05, 45)
		_add_shake(0.07)
		sfx.play("hit", -4.0)

func _on_ground_slam(at: Vector3) -> void:
	_burst(_burst_dust, at + Vector3(0, 0.3, 0))
	_add_shake(0.2)
	sfx.play("slam", -4.0)

func _on_boss_stepped() -> void:
	if player and boss and phase == Phase.BATTLE:
		if player.global_position.distance_to(boss.global_position) < 11.0:
			_add_shake(0.045)
			sfx.play("step", -16.0)

func _on_boss_phase_changed() -> void:
	hud.banner(spec.get("enrage_banner", "敵が激化した！"), Color(1.0, 0.42, 0.25))
	_add_shake(0.3)
	sfx.play("enrage", -2.0)

# ---------------------------------------------------------------- world

func _build_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	# Grade (v6): back to a deep, desaturated navy -- the v3 pass had
	# lifted everything into a vivid blue-purple and lost the mood.
	# Readability is carried by the emissives (cores, telegraphs, rim
	# light, ground markers) and value contrast, not by ambient wash.
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.018, 0.025, 0.05)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.36, 0.42, 0.58)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.05
	env.adjustment_saturation = 0.85
	env.adjustment_contrast = 1.05
	env.fog_enabled = true
	env.fog_light_color = Color(0.045, 0.06, 0.105)
	env.fog_light_energy = 1.0
	env.fog_density = 0.0075
	env.fog_sky_affect = 0.35
	we.environment = env
	add_child(we)
	# Cold moonlight from above, warm rim from behind the boss.
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -35, 0)
	sun.light_color = Color(0.5, 0.6, 0.95)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	add_child(sun)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-18, 145, 0)
	rim.light_color = Color(1.0, 0.5, 0.2)
	rim.light_energy = 0.55
	rim.shadow_enabled = false
	add_child(rim)

func _stone_mat(color: Color, rough := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	return m

var _pave_albedo: Texture2D
var _pave_normal: Texture2D

## Procedural stone paving: large slabs with per-slab value shifts
## and dark grout lines, plus a normal map from the same pattern.
## Grayscale -- the material colour does the tinting.
func _ensure_paving() -> void:
	if _pave_albedo != null:
		return
	var noise := FastNoiseLite.new()
	noise.seed = 90210
	noise.frequency = 0.06
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	var img := Image.create(256, 256, false, Image.FORMAT_RGB8)
	for y in 256:
		for x in 256:
			var v := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var tile := (x / 128) * 7 + (y / 128) * 13
			var shade := 0.86 + float(tile % 5) * 0.045
			var grout := 0.42 if (x % 128) < 3 or (y % 128) < 3 else 1.0
			var g := clampf((0.52 + v * 0.55) * shade * grout, 0.0, 1.0)
			img.set_pixel(x, y, Color(g, g, g))
	_pave_albedo = ImageTexture.create_from_image(img)
	var nimg := img.duplicate() as Image
	nimg.bump_map_to_normal_map(1.5)
	_pave_normal = ImageTexture.create_from_image(nimg)

func _paved_mat(color: Color, rough: float, repeat: float) -> StandardMaterial3D:
	_ensure_paving()
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.albedo_texture = _pave_albedo
	m.normal_enabled = true
	m.normal_texture = _pave_normal
	m.normal_scale = 0.7
	m.roughness = rough
	m.uv1_scale = Vector3(repeat, repeat, repeat)
	return m

## One ruined classical column: plinth, round shaft, and (when it
## survived) a capital. The whole group leans as one piece.
func _column(at: Vector3, h: float, mat: Material, capital: bool, tilt: float, yaw: float) -> void:
	var g := Node3D.new()
	g.position = at
	g.rotation = Vector3(0, yaw, tilt)
	add_child(g)
	var plinth := MeshInstance3D.new()
	var pb := BoxMesh.new()
	pb.size = Vector3(2.3, 0.55, 2.3)
	plinth.mesh = pb
	plinth.material_override = mat
	plinth.position.y = 0.275
	g.add_child(plinth)
	var shaft := MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = 0.78
	sm.bottom_radius = 0.86
	sm.height = h
	sm.radial_segments = 16
	shaft.mesh = sm
	shaft.material_override = mat
	shaft.position.y = 0.55 + h * 0.5
	g.add_child(shaft)
	if capital:
		var cap := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = Vector3(2.0, 0.45, 2.0)
		cap.mesh = cm
		cap.material_override = mat
		cap.position.y = 0.55 + h + 0.225
		g.add_child(cap)

func _build_arena() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261204
	var floor_body := StaticBody3D.new()
	add_child(floor_body)
	var floor_mesh := MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(46, 1, 46)
	floor_mesh.mesh = fm
	floor_mesh.material_override = _paved_mat(Color(0.115, 0.12, 0.15), 0.97, 10.0)
	floor_mesh.position.y = -0.5
	floor_body.add_child(floor_mesh)
	var floor_col := CollisionShape3D.new()
	var fs := BoxShape3D.new()
	fs.size = Vector3(46, 1, 46)
	floor_col.shape = fs
	floor_col.position.y = -0.5
	floor_body.add_child(floor_col)

	# Arena disc: wet dark stone paving, a step brighter than the
	# outer floor so the fighting ground reads by value alone.
	var disc := MeshInstance3D.new()
	var dm := CylinderMesh.new()
	dm.top_radius = 16.0
	dm.bottom_radius = 16.0
	dm.height = 0.06
	disc.mesh = dm
	var disc_mat := _paved_mat(Color(0.20, 0.205, 0.24), 0.55, 8.0)
	disc_mat.metallic = 0.12
	disc.material_override = disc_mat
	disc.position.y = 0.03
	add_child(disc)

	# Glowing boundary ring: the sealed arena reads at a glance.
	# (A squashed torus: a filled cylinder here would carpet the arena.)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 15.3
	tm.outer_radius = 15.9
	tm.rings = 96
	tm.ring_segments = 8
	ring.mesh = tm
	ring.scale.y = 0.1
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.albedo_color = Color(1.0, 0.42, 0.06)
	_ring_mat.emission_enabled = true
	_ring_mat.emission = Color(1.0, 0.38, 0.04)
	_ring_mat.emission_energy_multiplier = 0.9
	ring.material_override = _ring_mat
	ring.position.y = 0.05
	add_child(ring)

	# Ruined classical architecture (v6): round columns with bases
	# and capitals at the corners, each ruined differently, a broken
	# arch standing behind the boss, and fallen column drums.
	var pillar_mat := _paved_mat(Color(0.21, 0.215, 0.27), 0.9, 1.5)
	var pillar_mat2 := _paved_mat(Color(0.15, 0.155, 0.20), 0.94, 1.5)
	var heights := [5.5, 3.1, 6.4, 2.2]
	var idx := 0
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var h: float = heights[idx]
			idx += 1
			_column(Vector3(sx * 12.5, 0, sz * 12.5), h,
				pillar_mat if idx % 2 == 0 else pillar_mat2, h > 4.0,
				0.04 * sx, rng.randf_range(-0.15, 0.15))
			# A rubble block beside each column foot.
			var cap_block := MeshInstance3D.new()
			var cb := BoxMesh.new()
			cb.size = Vector3(1.9, 0.5, 1.9)
			cap_block.mesh = cb
			cap_block.material_override = pillar_mat2
			cap_block.position = Vector3(sx * 12.5 + rng.randf_range(-0.7, 0.7), 0.25, sz * 12.5 + rng.randf_range(-0.7, 0.7))
			cap_block.rotation.y = rng.randf_range(0.0, TAU)
			add_child(cap_block)
	# The broken arch behind the boss: two tall columns, a lintel
	# that still spans most of the gap, and its fallen other half.
	_column(Vector3(-3.4, 0, -18.5), 6.6, pillar_mat, true, 0.015, 0.0)
	_column(Vector3(3.4, 0, -18.5), 6.6, pillar_mat2, true, -0.02, 0.0)
	var lintel := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(6.4, 1.05, 1.5)
	lintel.mesh = lm
	lintel.material_override = pillar_mat
	lintel.position = Vector3(-1.6, 8.05, -18.5)
	lintel.rotation.z = 0.02
	add_child(lintel)
	var lintel_b := MeshInstance3D.new()
	var lb := BoxMesh.new()
	lb.size = Vector3(3.6, 0.95, 1.45)
	lintel_b.mesh = lb
	lintel_b.material_override = pillar_mat2
	lintel_b.position = Vector3(3.3, 7.45, -18.5)
	lintel_b.rotation.z = -0.22
	add_child(lintel_b)
	# Fallen column drums lying on the outer floor.
	for drum_spec in [[10.5, -6.0, 0.4], [-11.0, 5.0, 1.9], [6.0, 14.5, 2.8]]:
		var drum := MeshInstance3D.new()
		var dcm := CylinderMesh.new()
		dcm.top_radius = 0.8
		dcm.bottom_radius = 0.8
		dcm.height = 1.7
		dcm.radial_segments = 16
		drum.mesh = dcm
		drum.material_override = pillar_mat if int(drum_spec[1]) % 2 == 0 else pillar_mat2
		drum.position = Vector3(drum_spec[0], 0.8, drum_spec[1])
		drum.rotation = Vector3(0, drum_spec[2], deg_to_rad(88.0))
		add_child(drum)
	# Two fallen pillars lying across the outer floor.
	for spec2 in [[8.5, 11.5, 0.7], [-10.5, -8.0, -0.4]]:
		var fp := MeshInstance3D.new()
		var fpm := BoxMesh.new()
		fpm.size = Vector3(1.4, 5.6, 1.4)
		fp.mesh = fpm
		fp.material_override = pillar_mat
		fp.position = Vector3(spec2[0], 0.72, spec2[1])
		fp.rotation = Vector3(0, spec2[2], deg_to_rad(84.0))
		add_child(fp)

	# Rubble and cracked slabs scattered toward the edges.
	for i in 30:
		var r := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var flat := i >= 22
		if flat:
			bm.size = Vector3(rng.randf_range(1.4, 2.4), 0.14, rng.randf_range(1.0, 1.8))
		else:
			var s := rng.randf_range(0.3, 1.3)
			bm.size = Vector3(s, s * rng.randf_range(0.5, 0.9), s)
		r.mesh = bm
		r.material_override = pillar_mat if i % 2 == 0 else pillar_mat2
		var ang := rng.randf_range(0.0, TAU)
		var rad := rng.randf_range(9.5, 15.2) if flat else rng.randf_range(13.0, 20.0)
		r.position = Vector3(cos(ang) * rad, bm.size.y * 0.5 + 0.02, sin(ang) * rad)
		r.rotation.y = rng.randf_range(0.0, TAU)
		if not flat:
			r.rotation.z = rng.randf_range(-0.25, 0.25)
		add_child(r)

	# Drifting embers over the whole arena (tinted per boss core).
	var embers := GPUParticles3D.new()
	embers.amount = 170
	embers.lifetime = 7.0
	embers.preprocess = 7.0
	var epm := ParticleProcessMaterial.new()
	epm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	epm.emission_box_extents = Vector3(18, 2.0, 18)
	epm.direction = Vector3(0, 1, 0)
	epm.spread = 22.0
	epm.initial_velocity_min = 0.3
	epm.initial_velocity_max = 0.75
	epm.gravity = Vector3(0.12, 0.32, 0.05)
	epm.scale_min = 0.6
	epm.scale_max = 1.5
	epm.color = Color(1.0, 0.5, 0.12)
	embers.process_material = epm
	var em := BoxMesh.new()
	em.size = Vector3(0.06, 0.06, 0.06)
	_embers_mat = StandardMaterial3D.new()
	_embers_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_embers_mat.albedo_color = Color(1.0, 0.5, 0.12)
	_embers_mat.emission_enabled = true
	_embers_mat.emission = Color(1.0, 0.45, 0.08)
	_embers_mat.emission_energy_multiplier = 2.4
	em.material = _embers_mat
	embers.draw_pass_1 = em
	embers.position = Vector3(0, 0.6, 0)
	add_child(embers)

# ---------------------------------------------------------------- battle setup

func _setup_battle(idx: int) -> void:
	battle_index = idx
	for mob in _mobs:
		if is_instance_valid(mob):
			mob.queue_free()
	_mobs.clear()
	_wave_index = 0
	_counter_taught = false
	if boss:
		boss.cleanup_visuals()
		remove_child(boss)
		boss.queue_free()
	spec = EnemyData.enemy_spec(battles[idx])
	layers = EnemyData.condition_layers(spec)
	counter_count = 0
	steal_ready = false
	phase = Phase.INTRO

	boss = Boss.new()
	boss.spec = spec
	boss.position = Vector3(0, 0.1, -6)
	add_child(boss)
	boss.look_at(Vector3(0, 0.1, 8), Vector3.UP)
	boss.hp_changed.connect(func(c: float, m: float) -> void: hud.set_boss_hp(c, m))
	boss.died.connect(_on_boss_died)
	boss.skill_fired.connect(_on_boss_skill_fired)
	boss.ground_slam.connect(_on_ground_slam)
	boss.stepped.connect(_on_boss_stepped)
	boss.phase_changed.connect(_on_boss_phase_changed)
	boss.melee_struck.connect(_on_boss_melee_struck)
	boss.charge_started.connect(_on_charge_started)
	boss.charge_stopped.connect(_on_charge_stopped)

	player.global_position = Vector3(0, 0.1, 8)
	player.reset_hp()
	player.input_enabled = false
	if _dummy:
		_dummy.visible = false
		_dummy.remove_from_group("hostile")

	# The arena takes on the boss's attribute color.
	_accent = spec["light_color"]
	_skill_light.light_color = _accent
	if _sparks_mat:
		_sparks_mat.albedo_color = _accent
		_sparks_mat.emission = _accent
	if _embers_mat:
		_embers_mat.albedo_color = _accent
		_embers_mat.emission = _accent
	if _ring_mat:
		_ring_mat.albedo_color = _accent
		_ring_mat.emission = _accent

	hud.set_boss_name(spec["name"], Color(1.0, 0.9, 0.75))
	hud.set_boss_fill(spec["bar_color"])
	hud.set_boss_hp(boss.hp, boss.max_hp)
	_refresh_condition_hud(false)
	hud.show_disclosure("第%d戦" % (idx + 1), _disclosure_text())

func _disclosure_text() -> String:
	var lines := PackedStringArray()
	lines.append("中ボス：%s" % spec["name"])
	lines.append("")
	lines.append("奪えるスキル：%s（ランク%s）" % [spec["skill_name"], EnemyData.rank_label(spec["skill_rank"])])
	lines.append("奪取条件【ランク%s】" % spec["rank_label"])
	for l in layers:
		lines.append("・%s ×%d回" % [l["text"], int(l["needed"])])
	lines.append("")
	lines.append("全ての条件を満たしてから倒せばスキルを奪える。")
	lines.append("満たさずに倒すと、その周回では二度と奪えない。")
	lines.append("")
	lines.append("まずは道中：雑魚を倒して進む。雑魚の技はこのボスの小型版——予習になる。")
	lines.append("ボス戦の開始時にHPは回復する。")
	if spec.get("note", "") != "":
		lines.append("")
		lines.append(spec["note"])
	lines.append("")
	lines.append("操作：WASD 移動 ／ J・クリック 攻撃（3段コンボ）／ Space・右クリック 回避")
	lines.append("スキル：Q = 奪った技1つ目 ／ E = 2つ目（タッチは最新）")
	return "\n".join(lines)

func _refresh_condition_hud(pop: bool) -> void:
	var header := "奪取条件【ランク%s】\n%s" % [spec["rank_label"], spec["skill_name"]]
	var lines := PackedStringArray()
	for l in layers:
		var mark := "✓" if int(l["count"]) >= int(l["needed"]) else "・"
		lines.append("%s %s %d / %d" % [mark, l["text"], int(l["count"]), int(l["needed"])])
	hud.set_conditions(header, lines, steal_ready)
	if pop:
		hud.pop_condition()

func start_battle() -> void:
	if phase != Phase.INTRO:
		return
	hud.hide_intro()
	player.input_enabled = true
	# Each stage is road first, boss second: the road mobs rehearse
	# the boss's tricks at small scale.
	if road_enabled and not EnemyData.road_waves(battles[battle_index]).is_empty():
		_start_road()
	else:
		_begin_boss_fight()

func _begin_boss_fight() -> void:
	phase = Phase.BATTLE
	player.reset_hp()
	hud.set_player_hp(player.hp, player.max_hp)
	_refresh_condition_hud(false)
	hud.banner("%s が現れた！" % spec["name"], Color(1.0, 0.6, 0.3))
	sfx.play("enrage", -3.0)
	boss.activate(player)

# ---------------------------------------------------------------- road section

func _start_road() -> void:
	phase = Phase.ROAD
	_road_waves = EnemyData.road_waves(battles[battle_index])
	_wave_index = 0
	hud.set_conditions("道中【ボスの予習】", EnemyData.road_hint(battles[battle_index]), false)
	_spawn_wave(0)

func _spawn_wave(i: int) -> void:
	_wave_index = i
	var wave: Array = _road_waves[i]
	var n := wave.size()
	for k in n:
		var parts: Dictionary = wave[k]
		var mob := Mob.new()
		mob.spec = EnemyData.mob_spec(parts["frame"], parts["core"], parts["pattern"])
		var ang := TAU * float(k) / maxf(1.0, float(n)) + 0.7
		mob.position = Vector3(cos(ang) * 8.5, 0.1, sin(ang) * 8.5 - 2.0)
		add_child(mob)
		mob.died.connect(_on_mob_died)
		mob.cast_fired.connect(_on_mob_cast_fired)
		mob.melee_struck.connect(_on_mob_melee_struck)
		mob.charge_stopped.connect(_on_mob_charge_stopped)
		mob.activate(player)
		_mobs.append(mob)
	hud.banner("道中 遭遇 %d / %d" % [i + 1, _road_waves.size()])

func _on_mob_died(mob: Mob) -> void:
	_mobs.erase(mob)
	sfx.play("die", -6.0, 1.4)
	if phase != Phase.ROAD or not _mobs.is_empty():
		return
	if _wave_index + 1 < _road_waves.size():
		_spawn_wave(_wave_index + 1)
	else:
		hud.banner("道中突破！")
		_begin_boss_fight()

func _on_mob_cast_fired(center: Vector3, radius: float, tag: String, damage: float) -> void:
	if phase != Phase.ROAD:
		return
	sfx.play("thunder" if tag == "strike" else "pillar", -6.0)
	var to: Vector3 = player.global_position - center
	to.y = 0.0
	if to.length() > radius + AREA_MARGIN:
		return
	if player.is_invincible() or player.msec_since_dodge_start() <= JUST_WINDOW_MSEC:
		sfx.play("just", -2.0)
		_time_warp(0.35, 180)
		hud.banner("JUST! その調子だ")
	else:
		player.take_damage(damage)

func _on_mob_melee_struck(mob: Mob, _at: Vector3) -> void:
	if phase != Phase.ROAD:
		return
	# Feedback only: the mob itself applies damage on a clean hit.
	if player.global_position.distance_to(mob.global_position) > float(mob.spec["melee_range"]) + 1.2:
		return
	if player.is_invincible() or player.msec_since_dodge_start() <= JUST_WINDOW_MSEC:
		sfx.play("just", -3.0)
		hud.banner("JUST! かわした")

func _on_mob_charge_stopped(_mob: Mob) -> void:
	if phase != Phase.ROAD:
		return
	sfx.play("counter", -2.0)
	_add_shake(0.2)
	if not _counter_taught:
		_counter_taught = true
		hud.banner("突進を止めた！ ボスにも通用する")

func next_battle() -> void:
	if battle_index + 1 >= battles.size():
		return
	hud.hide_result()
	_setup_battle(battle_index + 1)

# ---------------------------------------------------------------- condition events

## Fill every layer matching `source`; returns true if any advanced.
func _advance_layers(source: String) -> bool:
	var advanced := false
	for l in layers:
		if l["source"] == source and int(l["count"]) < int(l["needed"]):
			l["count"] = int(l["count"]) + 1
			counter_count += 1
			advanced = true
	if advanced:
		_refresh_condition_hud(true)
		_check_steal_ready()
	return advanced

func _check_steal_ready() -> void:
	if steal_ready:
		return
	for l in layers:
		if int(l["count"]) < int(l["needed"]):
			return
	steal_ready = true
	boss.set_core_exposed(true)
	_refresh_condition_hud(false)
	hud.banner("奪取可能！ コアが露出している！")
	_flash_skill_light(boss.core_world_position(), 5.0)
	sfx.play("just", -1.0, 0.8)

func _on_boss_skill_fired(center: Vector3, radius: float, tag: String) -> void:
	if phase != Phase.BATTLE:
		return
	_flash_skill_light(center + Vector3(0, 1.6, 0), 3.4)
	_add_shake(0.1)
	sfx.play("thunder" if tag == "strike" else "pillar", -3.0)
	var to: Vector3 = player.global_position - center
	to.y = 0.0
	var inside := to.length() <= radius + AREA_MARGIN
	if not inside:
		return
	if player.is_invincible() or player.msec_since_dodge_start() <= JUST_WINDOW_MSEC:
		# Just dodge through the area skill: progress the steal condition.
		sfx.play("just", -1.0)
		_time_warp(0.3, 260)  # a breath of slow motion sells the JUST
		_burst(_burst_cyan, player.global_position + Vector3(0, 1.0, 0))
		if _advance_layers(tag) and not steal_ready:
			for l in layers:
				if l["source"] == tag:
					hud.banner("JUST! %s %d / %d" % [l["text"], int(l["count"]), int(l["needed"])])
					break
	else:
		player.take_damage(boss.get_area_damage())

func _on_boss_melee_struck(at: Vector3) -> void:
	if phase != Phase.BATTLE:
		return
	# A melee swing dodged at the last moment also reads as a just dodge.
	var dist := player.global_position.distance_to(boss.global_position)
	if dist > boss.get_melee_range() + 1.4:
		return
	if player.is_invincible() or player.msec_since_dodge_start() <= JUST_WINDOW_MSEC:
		if _advance_layers("melee"):
			sfx.play("just", -1.0)
			_time_warp(0.3, 220)
			_burst(_burst_cyan, player.global_position + Vector3(0, 1.0, 0))
			if not steal_ready:
				hud.banner("JUST! 振り下ろしをかわした！")

func _on_charge_started() -> void:
	sfx.play("zap", -3.0)
	_add_shake(0.12)

func _on_charge_stopped() -> void:
	if phase != Phase.BATTLE:
		return
	sfx.play("counter", -1.0)
	_add_shake(0.35)
	_time_warp(0.25, 200)
	_burst(_burst_sparks, boss.global_position + Vector3(0, 1.4, 0))
	if _advance_layers("charge") and not steal_ready:
		hud.banner("突進を止めた！")

# ---------------------------------------------------------------- outcomes

func _progress_summary() -> String:
	var parts := PackedStringArray()
	for l in layers:
		parts.append("%s %d/%d" % [l["text"], int(l["count"]), int(l["needed"])])
	return "、".join(parts)

func _on_boss_died() -> void:
	sfx.play("die", -1.0)
	_add_shake(0.45)
	var last := battle_index + 1 >= battles.size()
	if steal_ready:
		phase = Phase.WON
		player.unlock_skill(spec["skill_id"])
		_start_steal_fx(boss.core_world_position())
		sfx.play("steal", -1.0)
		hud.banner("スキル奪取！", Color(0.5, 1.0, 0.6))
		_spawn_dummy()
		var text := "スキル奪取成功！\n\n%s（ランク%s）を奪った。\n" % [spec["skill_name"], EnemyData.rank_label(spec["skill_rank"])]
		if last:
			text += "\n全ての戦いを終えた！ 奪った技で試し斬りしてみよう。"
		else:
			text += "練習用ゴーレムで試すか、次の戦いへ進もう。"
		hud.show_result(text, true, not last)
	else:
		phase = Phase.MISSED
		boss.extinguish_core()  # the unclaimed core shatters dark
		player.input_enabled = false
		var text := "取り逃がし…\n\n条件未達（%s）のまま倒したため、\n%sは失われた。\nアーケード式：この周回では二度と奪えない。\n" % [_progress_summary(), spec["skill_name"]]
		if last:
			text += "\n全ての戦いを終えた。（リスタート＝新しい周回）"
		else:
			text += "次の戦いへ進むことはできる。"
		hud.show_result(text, false, not last)

func _on_player_died() -> void:
	if phase == Phase.WON:
		return
	phase = Phase.DEAD
	player.input_enabled = false
	hud.show_result("倒れてしまった…\n\n条件の進捗は %s だった。\n%sの動きを思い出して、もう一度挑もう。" % [_progress_summary(), spec["name"]], false)

func _spawn_dummy() -> void:
	if not _dummy:
		_dummy = PracticeDummy.new()
		_dummy.position = Vector3(5, 0, 2)
		add_child(_dummy)
	_dummy.visible = true
	_dummy.add_to_group("hostile")

# ---------------------------------------------------------------- steal FX

## The key visual: light streams from the boss's core into the player.
func _start_steal_fx(from: Vector3) -> void:
	_flash_skill_light(from, 6.0)
	for i in 16:
		var orb := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.09
		sm.height = 0.18
		orb.mesh = sm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = _accent
		m.emission_enabled = true
		m.emission = _accent
		m.emission_energy_multiplier = 3.5
		orb.material_override = m
		add_child(orb)
		var start := from + Vector3(randf_range(-0.5, 0.5), randf_range(-0.5, 0.5), randf_range(-0.5, 0.5))
		orb.global_position = start
		_orbs.append({
			"node": orb, "t": -0.05 * i, "from": start,
			"ctrl": from + Vector3(randf_range(-2.5, 2.5), randf_range(1.0, 3.0), randf_range(-2.5, 2.5)),
		})

func _update_orbs(delta: float) -> void:
	for i in range(_orbs.size() - 1, -1, -1):
		var e: Dictionary = _orbs[i]
		e["t"] = float(e["t"]) + delta / 0.55
		var t := float(e["t"])
		var n: MeshInstance3D = e["node"]
		if t >= 1.0:
			_burst(_burst_sparks, player.global_position + Vector3(0, 1.3, 0))
			n.queue_free()
			_orbs.remove_at(i)
			continue
		if t > 0.0:
			var a: Vector3 = e["from"]
			var b: Vector3 = e["ctrl"]
			var c := player.global_position + Vector3(0, 1.3, 0)
			n.global_position = a.lerp(b, t).lerp(b.lerp(c, t), t)
			var s := 1.0 - 0.4 * t
			n.scale = Vector3(s, s, s)
		_orbs[i] = e
