class_name StealMain
extends Node3D
## STEALBOUND STEP1 prototype: the steal loop.
## One mid-boss (Ignis). Fulfill the disclosed condition (just-dodge the
## fire pillar inside its area x3) and finish him to steal Flame Dash.
## Kill him without the condition and the skill is lost for this run.

enum Phase { INTRO, BATTLE, WON, MISSED, DEAD }

const CONDITION_NEEDED := 3
## Dodge counts as a "just dodge" if i-frames are active at the firing
## instant, or the dodge started within this window before it.
const JUST_WINDOW_MSEC := 320
const AREA_MARGIN := 0.4

var phase: int = Phase.INTRO
var counter_count := 0
var steal_ready := false

var player: Player
var boss: Boss
var hud: HUD
var _camera: Camera3D
var _dummy: PracticeDummy

func _ready() -> void:
	_build_environment()
	_build_arena()
	player = Player.new()
	player.position = Vector3(0, 0.1, 8)
	add_child(player)
	boss = Boss.new()
	boss.position = Vector3(0, 0.1, -6)
	add_child(boss)
	boss.look_at(Vector3(0, 0.1, 8), Vector3.UP)
	hud = HUD.new()
	add_child(hud)
	hud.player_ref = player

	_camera = Camera3D.new()
	_camera.fov = 50.0
	add_child(_camera)
	_camera.global_position = player.global_position + Vector3(0, 16, 10.5)
	_camera.look_at(player.global_position + Vector3(0, 1, 0), Vector3.UP)

	player.hp_changed.connect(func(c: float, m: float) -> void: hud.set_player_hp(c, m))
	boss.hp_changed.connect(func(c: float, m: float) -> void: hud.set_boss_hp(c, m))
	player.died.connect(_on_player_died)
	boss.died.connect(_on_boss_died)
	boss.skill_fired.connect(_on_boss_skill_fired)
	hud.start_pressed.connect(start_battle)
	hud.restart_pressed.connect(func() -> void: get_tree().reload_current_scene())
	hud.set_player_hp(player.hp, player.max_hp)
	hud.set_boss_hp(boss.hp, Boss.MAX_HP)
	hud.set_condition(0, CONDITION_NEEDED, false)

func _process(delta: float) -> void:
	if _camera and player:
		var target := player.global_position
		var desired := target + Vector3(0, 16, 10.5)
		_camera.global_position = _camera.global_position.lerp(desired, 1.0 - pow(0.001, delta))
		_camera.look_at(target + Vector3(0, 1, 0), Vector3.UP)

# ---------------------------------------------------------------- world

func _build_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.06, 0.09)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.6, 0.7)
	env.ambient_light_energy = 0.55
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -35, 0)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	add_child(sun)

func _build_arena() -> void:
	var floor_body := StaticBody3D.new()
	add_child(floor_body)
	var floor_mesh := MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(40, 1, 40)
	floor_mesh.mesh = fm
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.16, 0.17, 0.2)
	floor_mat.roughness = 0.95
	floor_mesh.material_override = floor_mat
	floor_mesh.position.y = -0.5
	floor_body.add_child(floor_mesh)
	var floor_col := CollisionShape3D.new()
	var fs := BoxShape3D.new()
	fs.size = Vector3(40, 1, 40)
	floor_col.shape = fs
	floor_col.position.y = -0.5
	floor_body.add_child(floor_col)

	# Arena disc.
	var disc := MeshInstance3D.new()
	var dm := CylinderMesh.new()
	dm.top_radius = 16.0
	dm.bottom_radius = 16.0
	dm.height = 0.06
	disc.mesh = dm
	var disc_mat := StandardMaterial3D.new()
	disc_mat.albedo_color = Color(0.23, 0.2, 0.19)
	disc_mat.roughness = 0.9
	disc.material_override = disc_mat
	disc.position.y = 0.03
	add_child(disc)

	# Pillars for depth perception.
	var pillar_mat := StandardMaterial3D.new()
	pillar_mat.albedo_color = Color(0.3, 0.29, 0.33)
	pillar_mat.roughness = 0.85
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var p := MeshInstance3D.new()
			var pm := BoxMesh.new()
			pm.size = Vector3(1.4, 5.5, 1.4)
			p.mesh = pm
			p.material_override = pillar_mat
			p.position = Vector3(sx * 12.5, 2.75, sz * 12.5)
			add_child(p)

# ---------------------------------------------------------------- flow

func start_battle() -> void:
	if phase != Phase.INTRO:
		return
	phase = Phase.BATTLE
	hud.hide_intro()
	player.input_enabled = true
	boss.activate(player)

func _on_boss_skill_fired(center: Vector3, radius: float) -> void:
	if phase != Phase.BATTLE:
		return
	var to: Vector3 = player.global_position - center
	to.y = 0.0
	var inside := to.length() <= radius + AREA_MARGIN
	if not inside:
		return
	if player.is_invincible() or player.msec_since_dodge_start() <= JUST_WINDOW_MSEC:
		# Just dodge through the pillar: progress the steal condition.
		if not steal_ready:
			counter_count = mini(counter_count + 1, CONDITION_NEEDED)
			hud.set_condition(counter_count, CONDITION_NEEDED, steal_ready)
			if counter_count >= CONDITION_NEEDED:
				steal_ready = true
				boss.set_core_exposed(true)
				hud.set_condition(counter_count, CONDITION_NEEDED, true)
				hud.banner("奪取可能！ コアが露出している！")
			else:
				hud.banner("JUST! カウンター %d / %d" % [counter_count, CONDITION_NEEDED])
	else:
		player.take_damage(Boss.SKILL_DAMAGE)

func _on_boss_died() -> void:
	if steal_ready:
		phase = Phase.WON
		player.unlock_skill()
		hud.banner("スキル奪取！", Color(0.5, 1.0, 0.6))
		_spawn_dummy()
		hud.show_result("スキル奪取成功！\n\nフレイムダッシュ（ランクI）を奪った。\nQ キー／スキルボタンで発動できる。\n練習用ゴーレムを用意したので、試し斬りしてみよう。", true)
	else:
		phase = Phase.MISSED
		player.input_enabled = false
		hud.show_result("取り逃がし…\n\n条件未達（%d / %d）のまま倒したため、\nフレイムダッシュは失われた。\nアーケード式：この周回では二度と奪えない。\n（プロトタイプではリスタート＝新しい周回）" % [counter_count, CONDITION_NEEDED], false)

func _on_player_died() -> void:
	if phase == Phase.WON:
		return
	phase = Phase.DEAD
	player.input_enabled = false
	hud.show_result("倒れてしまった…\n\n条件の進捗は %d / %d だった。\nイグニスの動きを思い出して、もう一度挑もう。" % [counter_count, CONDITION_NEEDED], false)

func _spawn_dummy() -> void:
	if _dummy:
		return
	_dummy = PracticeDummy.new()
	_dummy.position = Vector3(5, 0, 2)
	add_child(_dummy)
