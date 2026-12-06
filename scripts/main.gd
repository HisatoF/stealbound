class_name StealMain
extends Node3D
## STEALBOUND prototype: the steal loop, now driven by the enemy
## factory (EnemyData). A run is three battles chosen on a branching
## "skill-hunting map" (proposal ch.07): each node shows the boss,
## the stealable skill and its conditions up front, and the road not
## taken does not exist for this run. Each boss is assembled from
## parts (frame x core x pattern x rank) and its steal condition is
## a list of layers that must ALL be filled before the kill, or the
## skill is lost for this run (arcade rule, ch.09). Dying restarts
## the current stage from its head; clearing a run records what was
## stolen and what was lost, and the codex (図鑑) persists across
## runs in user://.
##
## Presentation follows the approved art direction: a dark navy night
## ruin lit by a single strong attribute color per boss, a close
## combat camera, hitstop / shake / sparks, synthesized SFX, and the
## steal moment played as light streaming from the core to the player.

enum Phase { MAP, INTRO, ROAD, BATTLE, WON, MISSED, DEAD, RUN_END }

## Dodge counts as a "just dodge" if i-frames are active at the firing
## instant, or the dodge started within this window before it.
const JUST_WINDOW_MSEC := 320
const AREA_MARGIN := 0.4
const CAMERA_OFFSET := Vector3(0, 7.0, 7.6)  # v20: lower angle, boss reads tall
const CODEX_PATH := "user://stealbound_codex.json"
const RUN_STAGES := 6  ## v22: five hunts + the sovereign

var phase: int = Phase.MAP
var counter_count := 0  ## total progress across all layers
var steal_ready := false

var run_stage := 0  ## 0..RUN_STAGES-1
var battle_index := 0  ## alias of run_stage, kept for older callers
var current_options: Array = []  ## enemy ids offered on the map now
var current_enemy_id := ""
var fought: Array = []  ## base ids already fought this run, in order
var fought_ids: Array = []  ## exact enemy ids fought (elite repeats)
var _settings := {"bgm": 0.8, "sfx": 0.8, "guide": 2}
var _paused_game := false
var _hunger_t := 0.0  ## seconds since the player last damaged the boss
var _usurp_t := 0.0  ## sovereign steal-back timer
var _usurped_skill := ""
var _usurp_return_t := 0.0
var run_results: Array = []  ## [{name, skill_name, outcome, reason}]
var codex: Dictionary = {}  ## skill_id -> {name, stolen, seen}; "_enemies" -> per-enemy records (v20)
var codex_open := false
var road_enabled := true  ## tests may disable to jump straight to the boss
var _road_waves: Array = []
var _wave_index := 0  ## encounters spawned so far (v18: by trigger line)
var _mobs: Array = []
var _counter_taught := false
## v18 traversable road: encounters wait at trigger lines along the
## ruin corridor; the boss gate stays sealed until every encounter
## is cleared, then crossing into the arena starts the boss fight.
var _road_spawned: Array = []  ## per-encounter spawned flags
var _road_alive: Array = []  ## per-encounter living mob counts
var _road_cleared := 0  ## encounters fully cleared (gate seals)
var _road_gate_open := false
var _road_root: Node3D
var _gate_doors: Array = []  ## the two sliding gate slabs
var _gate_seal_mats: Array = []  ## one seal material per encounter
var _road_accent_mats: Array = []  ## guide lights / torch flames (boss colour)
var _road_cloths: Array = []  ## hanging banners, swayed in _process
var _camera_kick := 0.0  ## brief FOV punch on heavy hits (v18 weight)
var spec: Dictionary = {}
var layers: Array = []  ## alias of variations[0]["layers"] (rank I)

# STEP5: per-battle variation state (proposal ch.03/05/06). The
# granted skill is decided at the killing moment: the highest rank
# whose condition bundle is fulfilled, and only that one.
var variations: Array = []  ## runtime states from EnemyData.variation_states
var declared_rank := 0  ## 0 = no declaration; else the declared rank
var player_hits := 0  ## times the player was hurt this battle (rank IV gate)
var _wet_zone: Node3D = null  ## Volt's arena: a rain pool that conducts
var _wet_center := Vector3.ZERO
var _wet_timer := 0.0
var _wet_respawn := 0.0

## v12 build screen (proposal ch.08): owned vs equipped. The
## screen is a base-layer UI -- it opens on the map or at the
## disclosure (戦闘前), never mid-fight.
var build_open := false
var _build_return := "map"  ## "map" | "intro": where 閉じる returns to
var _build_candidate := ""  ## owned skill armed for a slot swap

var player: Player
var boss: Boss
var hud: HUD
var sfx: SfxBank
var _camera: Camera3D
var _dummy: PracticeDummy

## v11 guide layer: floating damage numbers + the guide density
## level (2 = full, 1 = no in-world condition label, 0 = also no
## part gauges / damage numbers; timing rings and JUST always stay,
## they exist only at the moment they matter). G cycles the level.
var _dmg_numbers: DamageNumbers
var guide_level := 2
var _debug_guide := false  ## ?guide=1: loop the guide demo for screenshots
var _debug_guide_t := 0.0
var _debug_justfx := false  ## ?justfx=1: loop the JUST presentation
var _debug_justfx_t := 0.0

var _trauma := 0.0
var _ts_until := 0  ## msec until Engine.time_scale restores
var _debug_charge := false  ## ?charge=1: force boss charges for screenshots
var _debug_charge_t := 0.0
var _debug_special := ""  ## ?special=<kind>: loop a v15 enemy attack for screenshots
var _debug_special_t := 0.0
var _debug_stealfx := false  ## ?stealfx=1: loop the steal stream for screenshots
var _debug_stealfx_t := 0.0
var _debug_closeup := false  ## ?closeup=1: park the camera on the hero
var _debug_anim := ""  ## ?anim=<slot>: loop an enemy clip (v17 screenshots)
var _debug_anim_t := 0.0
var _debug_mob: Mob  ## ?mob=<frame>_<core>_<pattern>: stage one mob
var _skill_light: OmniLight3D
var _burst_sparks: GPUParticles3D
var _burst_dust: GPUParticles3D
var _burst_cyan: GPUParticles3D
var _sparks_mat: StandardMaterial3D
var _embers_mat: StandardMaterial3D
var _ring_mat: StandardMaterial3D
var _accent := Color(1.0, 0.45, 0.1)  ## current boss's attribute color
var _orbs: Array = []  ## steal light-stream orbs {node, t, from, ctrl}
var _orb_pool: Array = []  ## pooled orb nodes (v9); one shared mesh + material
var _orb_mesh: SphereMesh
var _orb_mat: StandardMaterial3D
var _burst_debris: GPUParticles3D  ## dark stone chips on hits (v8)
var _rings: Array = []  ## shockwave ring pool {node, mat, t, dur, max_r}
var _ring_tex: Texture2D
var _scorches: Array = []  ## ground scorch decals {node, mat, age}
var _scorch_tex: Texture2D
var _steal_beam: MeshInstance3D
var _steal_from := Vector3.ZERO
var _steal_ignited := false
var _steal_strands: Array = []  ## v21 undulating light ribbons core -> hero
var _steal_t := 0.0  ## seconds of steal signature left (camera push)
var _lock_marker: MeshInstance3D  ## v21 lock-on / part marker
var _lock_marker_mat: StandardMaterial3D
var _curse_id := ""  ## v21 wild gimmick: missed steal leaves the boss's habit as a curse
var _curse_t := 0.0
var _curse_pending: Dictionary = {}  ## {at: Vector3, t: float}
var _lod_stats: Dictionary = {}  ## v19 static-scenery LOD counts
var _detail_instances := 0  ## v19 MultiMesh detail instances (chips / ash)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # pause/settings input
	_build_environment()
	_build_arena()
	_build_road()
	_apply_scenery_lod()
	_build_fx()
	_dmg_numbers = DamageNumbers.new()
	add_child(_dmg_numbers)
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
	player.landed.connect(func(strength: float) -> void:
		# v18 landing weight: dust, a soft ring, a breath of shake.
		_burst(_burst_dust, player.global_position + Vector3(0, 0.25, 0))
		_spawn_ring(player.global_position, Color(0.62, 0.66, 0.78), 1.6 + strength * 1.4, 0.32)
		_add_shake(0.05 + strength * 0.08)
		sfx.play("step", -10.0, 0.8))
	player.swung.connect(func(stage: int) -> void: sfx.play(["swing", "swing2", "swing3"][stage - 1], -5.0))
	player.hit_connected.connect(_on_player_hit_connected)
	player.damage_dealt.connect(_on_damage_dealt)
	player.hurt.connect(func() -> void:
		_add_shake(0.32)
		sfx.play("hurt", -3.0)
		# v11 hurt feedback, sorted: a red edge flash, the number,
		# and an arc on the side the blow came from -- "from where"
		# is information, not just impact.
		hud.flash_hurt()
		if player.has_hurt_from and _camera:
			var dir: Vector3 = player.last_hurt_from - player.global_position
			dir.y = 0.0
			if dir.length() > 0.3:
				var cb := _camera.global_transform.basis
				var dn := dir.normalized()
				hud.show_hurt_direction(atan2(cb.z.dot(dn), cb.x.dot(dn)))
		_dmg_numbers.spawn(player.global_position + Vector3(0, 2.1, 0), player.last_damage_taken, "player")
		if phase == Phase.BATTLE:
			player_hits += 1  # the rank IV gate counts real hits taken
			_refresh_condition_hud(false))
	player.skill_used.connect(func() -> void:
		if player.current_skill == "ignis_form" and player.is_formed():
			# Milestone staging (v11): the form ignites with a ring
			# and a burst, not just a stat change.
			_spawn_ring(player.global_position, Color(1.0, 0.5, 0.15), 3.4, 0.5)
			_burst(_burst_sparks, player.global_position + Vector3(0, 1.2, 0))
			_flash_skill_light(player.global_position + Vector3(0, 1.5, 0), 4.0)
		if player.current_skill == "lightning_dash":
			sfx.play("zap", -2.0, 1.35)
		elif player.current_skill.begins_with("gravity"):
			sfx.play("zap", -2.0, 0.65)
		else:
			sfx.play("dodge", -2.0, 1.35))
	hud.start_pressed.connect(start_battle)
	hud.map_chosen.connect(choose_branch)
	hud.declare_chosen.connect(set_declaration)
	hud.build_pressed.connect(open_build)
	hud.build_closed.connect(close_build)
	hud.build_owned_pressed.connect(build_owned_pressed)
	hud.build_slot_pressed.connect(build_slot_pressed)
	hud.codex_pressed.connect(open_codex)
	hud.codex_closed.connect(close_codex)
	hud.next_pressed.connect(advance_run)
	hud.retry_pressed.connect(retry_stage)
	hud.restart_pressed.connect(func() -> void: get_tree().reload_current_scene())
	hud.set_player_hp(player.hp, player.max_hp)
	hud.title_start_pressed.connect(func() -> void:
		hud.hide_title()
		_show_map())
	hud.pause_resume_pressed.connect(_toggle_pause)
	hud.settings_changed.connect(_on_settings_changed)
	_load_settings()
	_load_codex()
	_show_map()
	hud.show_title()
	_apply_debug_params()

func _exit_tree() -> void:
	Engine.time_scale = 1.0

## Verification shortcuts for web builds: ?battle=<enemy_id> jumps
## straight to that battle's disclosure (battle=2 is the legacy
## spelling of Volt and also grants Ignis's skill, as if stolen).
## ?summary=1 fabricates a finished run and shows its results.
func _apply_debug_params() -> void:
	if not OS.has_feature("web"):
		return
	if not Engine.has_singleton("JavaScriptBridge"):
		return
	var qs = JavaScriptBridge.eval("window.location.search")
	if typeof(qs) != TYPE_STRING:
		return
	if qs.contains("road=0"):
		road_enabled = false
	if qs.contains("route=elite"):
		debug_start_battle("ignis_ii")
	elif qs.contains("battle="):
		var token := String(qs.split("battle=")[1].split("&")[0])
		match token:
			"1":
				debug_start_battle("ignis")
			"2":
				debug_start_battle("volt", ["flame_dash"])
			_:
				debug_start_battle(token)
	if qs.contains("grant="):
		# Screenshot/verification shortcut: hold skills from the
		# start (comma-separated; overflow waits in 所持).
		var gtoken := String(qs.split("grant=")[1].split("&")[0])
		for g in gtoken.split(","):
			if EnemyData.SKILLS.has(g):
				player.unlock_skill(g)
	if qs.contains("build=1") or qs.contains("codex=1") or qs.contains("summary=1"):
		hud.hide_title()
	if qs.contains("codex=1"):
		open_codex()
	if qs.contains("build=1"):
		# v12 screenshot shortcut: five owned skills (one fresh and
		# unequipped), the build screen open on the map.
		for g in ["flame_dash", "brand_flare", "lightning_lance", "gravity_orb", "storm_judgment"]:
			player.unlock_skill(g)
		open_build()
	if qs.contains("parts=1") and boss:
		# Screenshot shortcut: the boss's part cores start broken.
		for p in spec.get("parts", []):
			boss.damage_part(String(p["id"]), 99999.0)
	if qs.contains("summary=1"):
		_debug_show_summary()
		return
	if qs.contains("start=1"):
		start_battle()
	if qs.contains("roadz=") and phase == Phase.ROAD:
		# Screenshot shortcut: stand at a road depth (triggers fire).
		var rz := float(qs.split("roadz=")[1].split("&")[0])
		player.global_position = Vector3(0, 0.1, rz)
		_update_road()
	if qs.contains("gate=1") and phase == Phase.ROAD:
		# Screenshot shortcut: road cleared, gate open, hero at it.
		for i in _road_waves.size():
			if not bool(_road_spawned[i]):
				_spawn_encounter(i)
		for mob in _mobs.duplicate():
			mob.take_damage(99999.0)
		player.global_position = Vector3(0, 0.1, 22.5)
	if qs.contains("charge=1"):
		_debug_charge = true
	if qs.contains("special="):
		_debug_special = String(qs.split("special=")[1].split("&")[0])
	if qs.contains("expose=1") and phase == Phase.BATTLE:
		# Screenshot shortcut: fill every layer so the core exposes.
		for l in layers:
			l["count"] = int(l["needed"])
			counter_count += int(l["needed"])
		_refresh_condition_hud(false)
		_check_steal_ready()
	if qs.contains("stealfx=1"):
		_debug_stealfx = true
	if qs.contains("closeup=1"):
		_debug_closeup = true
	if qs.contains("anim="):
		_debug_anim = String(qs.split("anim=")[1].split("&")[0])
	if qs.contains("mob=") and phase == Phase.BATTLE:
		var mtok := String(qs.split("mob=")[1].split("&")[0]).split("_")
		if mtok.size() == 3:
			_debug_mob = Mob.new()
			_debug_mob.spec = EnemyData.mob_spec(mtok[0], mtok[1], mtok[2])
			_debug_mob.position = player.global_position + Vector3(1.5, 0.1, -4.5)
			add_child(_debug_mob)
			_mobs.append(_debug_mob)
			_debug_mob.activate(player)
	if qs.contains("guide=1"):
		# v11 screenshot loop: damage numbers of every kind, a
		# near-break part gauge and a pinned telegraph timing ring.
		_debug_guide = true
		if boss and not spec.get("parts", []).is_empty():
			boss.damage_part(String(spec["parts"][0]["id"]), 42.0)
	if qs.contains("justfx=1"):
		_debug_justfx = true

## One loop of the guide demo (?guide=1): numbers of every kind
## over the boss, and a telegraph pinned mid-contraction so the
## timing ring is on screen whenever a screenshot lands.
func _debug_guide_demo() -> void:
	player.hp = player.max_hp
	var cp := boss.core_world_position()
	_dmg_numbers.spawn(cp + Vector3(-1.3, 0.7, 0), 12, "normal")
	_dmg_numbers.spawn(cp + Vector3(0.1, 1.25, 0), 20, "part")
	_dmg_numbers.spawn(cp + Vector3(1.4, 0.8, 0), 30, "detonate")
	_dmg_numbers.spawn(player.global_position + Vector3(0, 2.1, 0), 10, "player")
	if boss.motion_state() != "cast":
		boss._begin_telegraph()
	boss._telegraph_timer = boss._telegraph_duration * 0.35

## One loop of the v15 special demo (?special=<kind>): park the
## hero at the range the move is about, then fire it. Screenshot
## and real-input verification only -- never a gameplay path.
func _debug_run_special() -> void:
	var bp := boss.global_position
	match _debug_special:
		"breath":
			player.global_position = bp + Vector3(7.0, 0.1, 0.0)
			boss.debug_special("breath")
		"leap":
			player.global_position = bp + Vector3(7.0, 0.1, 0.0)
			boss.debug_special("leap")
		"pull":
			player.global_position = bp + Vector3(5.0, 0.1, 0.0)
			boss.debug_special("pull")
		"heavy", "scatter", "rain":
			player.global_position = bp + Vector3(6.0, 0.1, 0.0)
			boss.debug_throw_variant(_debug_special)
		"feint_delay", "feint_cancel":
			player.global_position = bp + Vector3(10.0, 0.1, 0.0)
			boss.debug_force_feint("delay" if _debug_special == "feint_delay" else "cancel")
			boss._begin_charge(true)
		"sweep":
			player.global_position = bp + Vector3(3.6, 0.1, 0.0)
			boss._melee_kinds = ["sweep"]
			boss._begin_melee_windup(0.85)
		"double":
			player.global_position = bp + Vector3(3.4, 0.1, 0.0)
			boss._melee_kinds = ["double"]
			boss._begin_melee_windup(0.85)

func _debug_show_summary() -> void:
	fought = ["ignis", "gravia", "volt"]
	run_results = [
		{"name": "炎の巨像 イグニス", "skill_name": "フレイムダッシュ", "outcome": "stolen", "reason": "", "boss_id": "ignis", "skill_id": "flame_dash",
			"unmet_rows": [{"skill_id": "brand_flare", "met": false, "unmet": [{"kind": "air", "air_kind": "exposed", "count": 2, "needed": 5}]}]},
		{"name": "重力の魔女 グラヴィア", "skill_name": "グラビティオーブ", "outcome": "missed", "reason": "条件未達のまま撃破（瓦礫の弾き返し 1/3）", "boss_id": "gravia", "skill_id": "gravity_orb",
			"unmet_rows": [{"skill_id": "gravity_orb", "met": false, "unmet": [{"kind": "layer", "source": "rubble", "count": 1, "needed": 3}]}]},
		{"name": "蒼嵐の騎士 ヴォルト", "skill_name": "ライトニングダッシュ", "outcome": "stolen", "reason": "", "boss_id": "volt", "skill_id": "lightning_dash", "unmet_rows": []},
	]
	# Seed the in-memory codex so the debug summary is self-consistent
	# (not saved: this path exists for screenshots and layout checks).
	codex = {
		"flame_dash": {"name": "フレイムダッシュ", "seen": true, "stolen": 1},
		"gravity_orb": {"name": "グラビティオーブ", "seen": true, "stolen": 0},
		"lightning_dash": {"name": "ライトニングダッシュ", "seen": true, "stolen": 1},
	}
	run_stage = RUN_STAGES - 1
	_show_run_summary()

# ---------------------------------------------------------------- run / map

## Show the branching map for the current stage: every node states
## the boss, the stealable skill and its conditions up front, and
## the road not taken is gone for this run (proposal ch.07).
func _show_map() -> void:
	phase = Phase.MAP
	if sfx:
		sfx.set_bgm_mood("map")
	hud.set_combat_hud_visible(false)
	current_options = EnemyData.branch_options(fought, fought_ids)
	var final := run_stage >= RUN_STAGES - 1
	var title := "技の狩猟マップ — 最終戦" if final else "技の狩猟マップ — 第%d戦" % (run_stage + 1)
	# v13: the map speaks in icons; the intro shrinks to one line.
	var intro := "嵐の遺跡で、核を持つ者たちが目覚めた。技を奪い、終核へ辿り着け。"
	if final:
		intro = "終核の簒奪者が、奪った全ての技を返せと待っている。"
	elif run_stage >= 4:
		intro = "所有が装備枠を超えた。何を持って終核へ行くか選べ。"
	elif run_stage > 0:
		intro = "選ばなかった道は、この周回では行けない。"
	var options: Array = []
	for eid in current_options:
		var sp := EnemyData.enemy_spec(eid)
		var skills: Array = []
		for v in sp["variations"]:
			skills.append({"skill_id": String(v["skill_id"]), "rank": int(v["rank"])})
		var v1: Dictionary = EnemyData.variation_states(sp)[0]
		var rec := _codex_enemy_record(String(sp["base_id"]))
		var state := "未遭遇"
		if int(rec.get("stolen_count", 0)) > 0:
			state = "奪取済み"
		elif int(rec.get("defeated", 0)) > 0:
			state = "撃破済み・未奪取"
		elif bool(rec.get("seen", false)):
			state = "遭遇済み"
		options.append({
			"id": eid,
			"place": sp["place"],
			"boss": sp["name"],
			"base_id": String(sp["base_id"]),
			"recipe": "%s×%s核×%s" % [EnemyData.FRAMES[sp["frame_id"]]["label"],
				EnemyData.CORES[sp["core_id"]]["label"], EnemyData.PATTERNS[sp["pattern_id"]]["label"]],
			"codex_state": state,
			"skills": skills,
			"conds": IconKit.components_of(v1, 0),
		})
	hud.set_build_button_fresh(player.fresh_ids.size())
	hud.show_map(title, intro, options, _map_footer_data())

## The map footer as data (v13): the equipped build as icons,
## owned and codex as bare counts.
func _map_footer_data() -> Dictionary:
	var eq: Array = []
	for i in 4:
		eq.append(player.equipped_skill(i))
	var stolen_total := 0
	for sid in codex:
		if not String(sid).begins_with("_") and typeof(codex[sid]) == TYPE_DICTIONARY \
				and int(codex[sid].get("stolen", 0)) > 0:
			stolen_total += 1
	return {"equip_ids": eq, "owned": player.skill_ids.size(), "codex": stolen_total}

## Map choice: commit to one branch and move to its disclosure.
func choose_branch(enemy_id: String) -> void:
	if phase != Phase.MAP or not current_options.has(enemy_id):
		return
	hud.hide_map()
	_setup_battle(enemy_id)

## Test/verification helper: jump straight to a battle's disclosure,
## optionally granting skills as if stolen earlier in the run.
func debug_start_battle(enemy_id: String, grants: Array = []) -> void:
	hud.hide_title()
	for g in grants:
		player.unlock_skill(g)
	_setup_battle(enemy_id)

## After a battle's result: either back to the map for the next
## branch, or to the run summary after the final battle.
func advance_run() -> void:
	if phase != Phase.WON and phase != Phase.MISSED:
		return
	hud.hide_result()
	if _dummy:
		_dummy.visible = false
		_dummy.remove_from_group("hostile")
	if run_stage >= RUN_STAGES - 1:
		_show_run_summary()
	else:
		run_stage += 1
		battle_index = run_stage
		_show_map()

## Death is not a run reset (proposal ch.09): the stage restarts
## from its head — road included — with stolen skills kept.
func retry_stage() -> void:
	if phase != Phase.DEAD or current_enemy_id == "":
		return
	hud.hide_result()
	_setup_battle(current_enemy_id)

# ---------------------------------------------------------------- build (v12)

## The build screen may open only at base: on the branch map or
## at the pre-battle disclosure. Mid-fight re-equipping is locked
## (proposal ch.08: 付け替えは拠点で).
func can_edit_build() -> bool:
	return phase == Phase.MAP or phase == Phase.INTRO

func open_build() -> void:
	if build_open or not can_edit_build():
		return
	build_open = true
	_build_return = "intro" if phase == Phase.INTRO else "map"
	_build_candidate = ""
	_refresh_build_screen()

func close_build() -> void:
	if not build_open:
		return
	build_open = false
	_build_candidate = ""
	player.mark_fresh_seen()  # the 新着 flags have been seen now
	hud.hide_build()
	_refresh_equip_display()
	if _build_return == "intro" and phase == Phase.INTRO:
		var stage_title := "最終戦" if run_stage >= RUN_STAGES - 1 else "第%d戦" % (run_stage + 1)
		hud.show_disclosure("%s — %s" % [stage_title, spec["place"]], String(spec["base_id"]), String(spec["name"]), _disclosure_text())
	else:
		_show_map()

## One tap grammar for mouse, touch and keys alike: tapping an
## owned skill equips it (free slot) or unequips it (equipped);
## with all four slots full the tap instead arms it as the swap
## candidate, and the next slot tap performs the swap.
func build_owned_pressed(skill_id: String) -> void:
	if not build_open:
		return
	if player.is_equipped(skill_id):
		player.unequip_skill(skill_id)
		if _build_candidate == skill_id:
			_build_candidate = ""
	elif player.equip_skill(skill_id):
		_build_candidate = ""
	else:
		_build_candidate = "" if _build_candidate == skill_id else skill_id
	_refresh_build_screen()
	_refresh_equip_display()

func build_slot_pressed(idx: int) -> void:
	if not build_open:
		return
	if _build_candidate != "":
		if player.swap_equip(idx, _build_candidate):
			_build_candidate = ""
	elif idx >= 0 and idx < player.equipped_ids.size():
		player.unequip_skill(player.equipped_ids[idx])
	_refresh_build_screen()
	_refresh_equip_display()

func _refresh_build_screen() -> void:
	hud.show_build(_build_screen_data())

func _build_screen_data() -> Dictionary:
	var keys := ["Q", "E", "R", "F"]
	var slots: Array = []
	for i in 4:
		var sid := player.equipped_skill(i)
		var d := {"key": keys[i], "id": sid, "candidate_armed": _build_candidate != ""}
		if sid != "":
			d["name"] = EnemyData.SKILLS[sid]["name"]
			d["element"] = EnemyData.skill_info(sid)["element"]
			d["rank_label"] = EnemyData.rank_label(int(EnemyData.SKILLS[sid]["rank"]))
		slots.append(d)
	var owned: Array = []
	for sid in player.skill_ids:
		owned.append({
			"id": sid,
			"name": EnemyData.SKILLS[sid]["name"],
			"element": EnemyData.skill_info(sid)["element"],
			"rank_label": EnemyData.rank_label(int(EnemyData.SKILLS[sid]["rank"])),
			"desc": EnemyData.skill_info(sid)["desc"],
			"slot": player.equipped_ids.find(sid),
			"fresh": player.fresh_ids.has(sid),
			"candidate": sid == _build_candidate,
		})
	# v13: synergies travel as data -- the build screen draws the
	# link between the two icons; no sentence carries it anymore.
	var syns: Array = []
	for s in EnemyData.synergy_states(player.equipped_ids):
		if s.has("elements"):
			var rep := ""
			for sid in player.equipped_ids:
				if String(EnemyData.skill_info(sid)["element_key"]) == String(s["elements"][0]):
					rep = sid
					break
			if rep == "":
				rep = "flame_dash"
			syns.append({"a_skill": rep, "b_element": String(s["elements"][1]),
				"active": bool(s["active"])})
		else:
			syns.append({"a_skill": String(s["brand_skill"]),
				"b_element": String(s["with_element"]), "active": bool(s["active"])})
	return {"slots": slots, "owned": owned, "synergies": syns}

## The combat-HUD equip strip + the map button's fresh badge.
func _refresh_equip_display() -> void:
	var ids: Array = []
	for i in 4:
		ids.append(player.equipped_skill(i))
	hud.set_equip_display(ids)
	hud.set_build_button_fresh(player.fresh_ids.size())

## Keyboard operation of the build screen: 1-8 tap owned skills,
## Q/E/R/F tap slots, Esc closes. (Buttons also take focus, so
## arrows + Enter work through the container navigation.)
func _handle_build_key(keycode: int) -> void:
	match keycode:
		KEY_ESCAPE:
			close_build()
		KEY_Q: build_slot_pressed(0)
		KEY_E: build_slot_pressed(1)
		KEY_R: build_slot_pressed(2)
		KEY_F: build_slot_pressed(3)
		_:
			if keycode >= KEY_1 and keycode <= KEY_8:
				var idx := keycode - KEY_1
				if idx < player.skill_ids.size():
					build_owned_pressed(player.skill_ids[idx])

# ---------------------------------------------------------------- codex

func _load_codex() -> void:
	codex = {}
	if not FileAccess.file_exists(CODEX_PATH):
		return
	var f := FileAccess.open(CODEX_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if typeof(parsed) == TYPE_DICTIONARY:
		codex = parsed

func _save_codex() -> void:
	var f := FileAccess.open(CODEX_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(codex))

func _codex_record(spec: Dictionary, stolen: bool) -> void:
	_codex_record_skill(String(spec.get("skill_id", "")), String(spec.get("skill_name", "")), stolen)

func _codex_record_skill(sid: String, sname: String, stolen: bool) -> void:
	if sid == "" or sid.begins_with("_"):
		return
	var e: Dictionary = codex.get(sid, {"name": sname, "stolen": 0, "seen": false})
	e["name"] = sname
	e["seen"] = true
	if stolen:
		e["stolen"] = int(e.get("stolen", 0)) + 1
	codex[sid] = e
	_save_codex()

## Per-enemy codex record (v20), stored under "_enemies" inside the
## same JSON so older saves keep working untouched: skill entries
## stay top-level, enemy history rides alongside them.
func _codex_enemy_record(base_id: String) -> Dictionary:
	var enemies: Dictionary = codex.get("_enemies", {})
	return enemies.get(base_id, {})

func _codex_record_enemy(enemy_spec: Dictionary, event: String, granted: Dictionary = {}) -> void:
	var base := String(enemy_spec.get("base_id", ""))
	if base == "":
		return
	var enemies: Dictionary = codex.get("_enemies", {})
	var e: Dictionary = enemies.get(base, {"seen": false, "defeated": 0,
		"stolen_count": 0, "best_rank": 0, "stolen_skills": {}, "conditions": []})
	e["seen"] = true
	var conds: Array = []
	for v in enemy_spec.get("variations", []):
		conds.append(String(v["desc"]))
	e["conditions"] = conds
	if event == "defeated":
		e["defeated"] = int(e.get("defeated", 0)) + 1
		if not granted.is_empty():
			e["stolen_count"] = int(e.get("stolen_count", 0)) + 1
			e["best_rank"] = maxi(int(e.get("best_rank", 0)), int(granted.get("rank", 0)))
			var stolen_skills: Dictionary = e.get("stolen_skills", {})
			var sid := String(granted.get("skill_id", ""))
			stolen_skills[sid] = int(stolen_skills.get(sid, 0)) + 1
			e["stolen_skills"] = stolen_skills
	enemies[base] = e
	codex["_enemies"] = enemies
	_save_codex()

func codex_screen_data() -> Dictionary:
	var entries: Array = []
	var seen_n := 0
	var defeated_n := 0
	for entry in EnemyData.codex_entries():
		var e: Dictionary = entry.duplicate(true)
		var rec := _codex_enemy_record(String(e["base_id"]))
		var stolen_skills: Dictionary = rec.get("stolen_skills", {})
		# A skill stolen before v20 still marks its enemy in the
		# codex, even with no enemy record yet (old-save merge).
		var legacy_stolen := 0
		for v in e["variations"]:
			var sid := String(v["skill_id"])
			var skill_rec: Dictionary = codex.get(sid, {})
			var stolen := int(stolen_skills.get(sid, 0)) > 0 or int(skill_rec.get("stolen", 0)) > 0
			v["stolen"] = stolen
			if stolen:
				legacy_stolen += 1
		e["seen"] = bool(rec.get("seen", false)) or legacy_stolen > 0
		e["defeated"] = int(rec.get("defeated", 0))
		e["stolen_count"] = maxi(int(rec.get("stolen_count", 0)), legacy_stolen)
		e["best_rank"] = int(rec.get("best_rank", 0))
		e["recipe"] = "%s×%s核×%s・ランク%s" % [e["frame_label"], e["core_label"],
			e["pattern_label"], EnemyData.rank_label(int(e["rank"]))]
		if bool(e["seen"]):
			seen_n += 1
		if int(e["defeated"]) > 0:
			defeated_n += 1
		entries.append(e)
	var stolen_kinds := 0
	for sid in codex:
		if not String(sid).begins_with("_") and typeof(codex[sid]) == TYPE_DICTIONARY \
				and int(codex[sid].get("stolen", 0)) > 0:
			stolen_kinds += 1
	return {"entries": entries, "seen": seen_n, "defeated": defeated_n,
		"stolen_kinds": stolen_kinds, "total": entries.size()}

func open_codex() -> void:
	if codex_open or build_open or not can_edit_build():
		return
	codex_open = true
	hud.show_codex(codex_screen_data())

func close_codex() -> void:
	if not codex_open:
		return
	codex_open = false
	hud.hide_codex()
	if phase == Phase.INTRO:
		var stage_title := "最終戦" if run_stage >= RUN_STAGES - 1 else "第%d戦" % (run_stage + 1)
		hud.show_disclosure("%s — %s" % [stage_title, spec["place"]], String(spec["base_id"]), String(spec["name"]), _disclosure_text())
	else:
		_show_map()

## G cycles the guide density (v11): full -> standard -> minimal.
## While the build screen is open, keys drive it instead (v12).
func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k := event as InputEventKey
		if not (k.pressed and not k.echo):
			return
		if build_open or codex_open:
			if build_open:
				_handle_build_key(k.keycode)
			elif k.keycode == KEY_ESCAPE or k.keycode == KEY_C:
				close_codex()
		elif k.keycode == KEY_ESCAPE or k.keycode == KEY_P:
			if not hud.title_visible():
				_toggle_pause()
		elif k.keycode == KEY_C:
			open_codex()
		elif k.keycode == KEY_G:
			cycle_guide_level()

func cycle_guide_level() -> void:
	guide_level = (guide_level + 2) % 3  # 2 -> 1 -> 0 -> 2
	_apply_guide_level()
	hud.banner("ガイド表示：%s（Gキーで切替）" % ["最小", "標準", "フル"][guide_level], Color(0.8, 0.9, 1.0))

func _apply_guide_level() -> void:
	_dmg_numbers.numbers_enabled = guide_level >= 1
	if guide_level < 1:
		hud.set_part_gauges([])
	_update_condition_world_label()

## Project the boss's live part cores into HUD part gauges (v11).
func _update_part_gauges() -> void:
	if phase != Phase.BATTLE or boss == null or guide_level < 1 or _camera == null:
		hud.set_part_gauges([])
		return
	var entries: Array = []
	var positions := boss.part_positions()
	for p in spec.get("parts", []):
		var pid := String(p["id"])
		if not positions.has(pid):
			continue
		var wp: Vector3 = positions[pid]
		if _camera.is_position_behind(wp):
			continue
		var sp := _camera.unproject_position(wp + Vector3(0, 0.55, 0))
		var frac := boss.part_frac(pid)
		entries.append({"screen": sp, "frac": frac, "label": String(p["label"]), "warn": frac < 0.35})
	hud.set_part_gauges(entries)

func _process(delta: float) -> void:
	if _paused_game:
		return
	if _ts_until > 0 and Time.get_ticks_msec() >= _ts_until:
		_ts_until = 0
		Engine.time_scale = 1.0
	_update_part_gauges()
	if _debug_guide and phase == Phase.BATTLE and boss:
		_debug_guide_t += delta
		if _debug_guide_t > 1.15:
			_debug_guide_t = 0.0
			_debug_guide_demo()
	if _debug_justfx and phase == Phase.BATTLE:
		_debug_justfx_t += delta
		if _debug_justfx_t > 1.5:
			_debug_justfx_t = 0.0
			_present_just("JUST! 炎柱ジャスト 2 / 3")
	if _debug_charge and phase == Phase.BATTLE and boss and boss.active:
		_debug_charge_t += delta
		if _debug_charge_t > 2.2 and boss.motion_state() in ["walk", "idle"]:
			_debug_charge_t = 0.0
			boss._begin_charge()
	if _debug_special != "" and phase == Phase.BATTLE and boss and boss.active:
		_debug_special_t += delta
		player.hp = player.max_hp
		if _debug_special_t > 2.6 and boss.motion_state() in ["walk", "idle"]:
			_debug_special_t = 0.0
			_debug_run_special()
	if _debug_anim != "" and phase == Phase.BATTLE:
		_debug_anim_t += delta
		if _debug_anim_t > 1.8:
			_debug_anim_t = 0.0
			player.hp = player.max_hp
			var anim: EnemyAnim = _debug_mob._anim if _debug_mob else (boss._anim if boss else null)
			if anim != null:
				if EnemyAnim.IMPACT.has(_debug_anim):
					anim.play_impact(_debug_anim, 0.9)
				else:
					anim.play_timed(_debug_anim, 1.5)
	if _debug_stealfx and phase == Phase.BATTLE and boss:
		_debug_stealfx_t += delta
		if _debug_stealfx_t > 1.6:
			_debug_stealfx_t = 0.0
			_start_steal_fx(boss.core_world_position(), false)
	if _skill_light:
		_skill_light.light_energy = maxf(0.0, _skill_light.light_energy - delta * 9.0)
	_update_orbs(delta)
	_update_lock_marker(delta)
	_update_curse(delta)
	_update_hunger(delta)
	_update_usurp(delta)
	_update_rings(delta)
	_update_scorches(delta)
	_update_wet_zone(delta)
	if phase == Phase.ROAD:
		_update_road()
	# Hanging road banners breathe in the storm wind.
	var sway_t := Time.get_ticks_msec() * 0.001
	for i in _road_cloths.size():
		var cloth := _road_cloths[i] as Node3D
		if is_instance_valid(cloth):
			cloth.rotation.x = 0.10 + sin(sway_t * 1.7 + float(i) * 1.3) * 0.09
			cloth.rotation.z = sin(sway_t * 1.1 + float(i) * 2.1) * 0.05
	if _camera and player:
		var frame := _camera_frame()
		var focus: Vector3 = frame["focus"]
		var desired: Vector3 = frame["desired"]
		if _debug_closeup:
			# Screenshot framing: tight on the hero, front three-quarter.
			focus = player.global_position
			desired = player.global_position + Vector3(2.3, 1.5, -3.1)
		_camera.global_position = _camera.global_position.lerp(desired, 1.0 - pow(0.001, delta))
		_trauma = maxf(0.0, _trauma - delta * 1.7)
		if _trauma > 0.0:
			var sh := _trauma * _trauma
			_camera.global_position += Vector3(randf_range(-1, 1), randf_range(-0.7, 0.7), randf_range(-0.4, 0.4)) * sh * 0.55
		_camera.look_at(focus + Vector3(0, 1.85, 0), Vector3.UP)
		# v18 hit weight: a brief FOV punch on connected blows,
		# decaying in ~0.15 s. Presentation only.
		_camera_kick = maxf(0.0, _camera_kick - delta * 6.5)
		_camera.fov = 52.0 - _camera_kick * 2.6


## v21 curse of the missed steal. The boss's habit lives in the
## hero: every few seconds it telegraphs at the hero's feet, then
## erupts. Fair by construction (locked position, 0.85 s warning,
## dodgeable) and deliberately usable as a weapon -- the failure
## state is a new verb, not a waiting penalty.
func curse_id() -> String:
	return _curse_id

func _update_curse(delta: float) -> void:
	if _curse_id == "" or player == null or player.hp <= 0.0:
		return
	if phase not in [Phase.BATTLE, Phase.ROAD]:
		return
	var col := _curse_color()
	if not _curse_pending.is_empty():
		_curse_pending["t"] = float(_curse_pending["t"]) - delta
		if float(_curse_pending["t"]) <= 0.0:
			var at: Vector3 = _curse_pending["at"]
			_curse_pending.clear()
			_spawn_ring(at + Vector3(0, 0.15, 0), col, 2.6, 0.45)
			_burst(_burst_debris, at + Vector3(0, 0.8, 0))
			_flash_skill_light(at + Vector3(0, 1.2, 0), 4.0)
			sfx.play("hit", 0.7)
			if player.global_position.distance_to(at) <= 2.3 and not player.is_dodging():
				player.take_damage(8.0, at)
			if boss and is_instance_valid(boss) and boss.hp > 0.0 and boss.global_position.distance_to(at) <= 3.2:
				boss.take_damage(24.0)
			for m in get_tree().get_nodes_in_group("hostile"):
				var mob := m as Mob
				if mob and is_instance_valid(mob) and mob.global_position.distance_to(at) <= 2.6:
					mob.take_damage(24.0, at)
		return
	_curse_t -= delta
	if _curse_t <= 0.0:
		_curse_t = 5.5
		var at := player.global_position
		at.y = 0.1
		_curse_pending = {"at": at, "t": 0.85}
		_spawn_ring(at + Vector3(0, 0.12, 0), col, 2.3, 0.85)
		hud.banner("呪いが疼く…", col)

func _curse_color() -> Color:
	match _curse_id:
		"lightning":
			return Color(0.35, 0.85, 1.0)
		"gravity":
			return Color(0.85, 0.45, 1.0)
		_:
			return Color(1.0, 0.5, 0.15)

## Camera framing (v18). The road camera sits higher and looks
## ahead of the hero, so the route, the next encounter and the gate
## read before they are reached. The boss camera pulls back with
## player-boss distance and weights the midpoint more evenly, so a
## distant boss no longer shrinks against the top of the screen;
## close in, it tightens for telegraph readability.
func _camera_frame() -> Dictionary:
	var focus := player.global_position
	var offset := CAMERA_OFFSET
	if phase == Phase.ROAD:
		focus = player.global_position + Vector3(0, 0, -3.4)
		offset = Vector3(0, 7.4, 10.4)
	elif _steal_t > 0.0 and boss:
		# v21 signature framing: push in on the core->hero line so
		# the light flow fills the frame, not the floor.
		focus = _steal_from.lerp(player.global_position + Vector3(0, 1.3, 0), 0.55)
		offset = Vector3(0, 5.4, 9.8)
	elif boss and boss.hp > 0.0 and phase == Phase.BATTLE:
		# v20 framing: lower俯角 and a boss-weighted focus so the
		# boss occupies real screen height and its head stays clear
		# of the top HUD instead of shrinking under it.
		var dist := player.global_position.distance_to(boss.global_position)
		var k := clampf((dist - 5.0) / 11.0, 0.0, 1.0)
		focus = player.global_position.lerp(boss.global_position, lerpf(0.42, 0.48, k))
		if player.lock_target_node() != null:
			focus = focus.lerp(player.lock_world_position(), 0.22)
		offset = Vector3(0, lerpf(5.6, 8.4, k), lerpf(6.4, 9.6, k))
	focus.y = player.global_position.y * 0.55  # follow jumps and the flipped ceiling
	return {"focus": focus, "desired": focus + offset}

# ---------------------------------------------------------------- juice

func _add_shake(amount: float) -> void:
	_trauma = minf(1.0, _trauma + amount)

## Brief time warp (hitstop / slow motion), restored on real time.
var time_warp_enabled := true  ## tests disable presentation slow-mo for determinism
func _time_warp(scale: float, dur_ms: int) -> void:
	if not time_warp_enabled:
		return
	var until := Time.get_ticks_msec() + dur_ms
	if until >= _ts_until:
		_ts_until = until
		Engine.time_scale = scale

func _build_fx() -> void:
	_burst_sparks = _make_burst(Color(1.0, 0.62, 0.18), 26, 7.0, 0.09, -12.0)
	_sparks_mat = _burst_sparks.draw_pass_1.surface_get_material(0) as StandardMaterial3D
	_burst_dust = _make_burst(Color(0.45, 0.42, 0.5), 20, 4.0, 0.14, -3.0)
	_burst_cyan = _make_burst(Color(0.3, 0.9, 1.0), 22, 5.5, 0.08, -6.0)
	# Stone debris (v8): bigger, darker, barely-glowing chips that
	# bounce the hit into the physical world alongside the sparks.
	_burst_debris = _make_burst(Color(0.32, 0.30, 0.36), 14, 5.0, 0.13, -16.0)
	var deb_mat := _burst_debris.draw_pass_1.surface_get_material(0) as StandardMaterial3D
	deb_mat.emission_energy_multiplier = 0.25
	_skill_light = OmniLight3D.new()
	_skill_light.light_color = Color(1.0, 0.45, 0.1)
	_skill_light.light_energy = 0.0
	_skill_light.omni_range = 11.0
	add_child(_skill_light)
	_build_ring_pool()
	_build_scorch_pool()
	_build_steal_beam()
	_build_lock_marker()

# ------------------------------------------------------------- v8 FX pools

## Annulus texture for the shockwave rings.
func _make_ring_texture() -> Texture2D:
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	for y in 128:
		for x in 128:
			var d := Vector2(x - 64, y - 64).length() / 64.0
			var a := clampf(1.0 - absf(d - 0.78) / 0.20, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	return ImageTexture.create_from_image(img)

## Blotchy dark radial for scorch marks.
func _make_scorch_texture() -> Texture2D:
	var noise := FastNoiseLite.new()
	noise.seed = 5150
	noise.frequency = 0.09
	noise.fractal_octaves = 3
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	for y in 128:
		for x in 128:
			var d := Vector2(x - 64, y - 64).length() / 64.0
			var n := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var a := clampf((1.0 - d) * (0.55 + n * 0.6), 0.0, 1.0)
			img.set_pixel(x, y, Color(0.02, 0.015, 0.02, a))
	return ImageTexture.create_from_image(img)

func _build_ring_pool() -> void:
	_ring_tex = _make_ring_texture()
	for i in 6:
		var mi := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(2, 2)
		mi.mesh = qm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.albedo_texture = _ring_tex
		m.albedo_color = Color(1, 1, 1, 0)
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		mi.material_override = m
		mi.rotation_degrees.x = -90.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		_rings.append({"node": mi, "mat": m, "t": 1.0, "dur": 0.4, "max_r": 3.0})

## An expanding ground shockwave: fast out, quick fade.
func _spawn_ring(at: Vector3, color: Color, max_r: float, dur := 0.4) -> void:
	for e in _rings:
		if float(e["t"]) >= float(e["dur"]):
			e["t"] = 0.0
			e["dur"] = dur
			e["max_r"] = max_r
			var mi := e["node"] as MeshInstance3D
			mi.global_position = Vector3(at.x, 0.14, at.z)
			mi.visible = true
			(e["mat"] as StandardMaterial3D).albedo_color = Color(color.r, color.g, color.b, 0.85)
			return

func _update_rings(delta: float) -> void:
	for e in _rings:
		if float(e["t"]) >= float(e["dur"]):
			continue
		e["t"] = float(e["t"]) + delta
		var k := clampf(float(e["t"]) / float(e["dur"]), 0.0, 1.0)
		var mi := e["node"] as MeshInstance3D
		var r := lerpf(0.4, float(e["max_r"]), 1.0 - pow(1.0 - k, 2.2))
		mi.scale = Vector3(r, r, r)
		(e["mat"] as StandardMaterial3D).albedo_color.a = 0.85 * (1.0 - k)
		if k >= 1.0:
			mi.visible = false

func _build_scorch_pool() -> void:
	_scorch_tex = _make_scorch_texture()
	for i in 10:
		var mi := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(2, 2)
		mi.mesh = qm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_texture = _scorch_tex
		m.albedo_color = Color(1, 1, 1, 0)
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		mi.material_override = m
		mi.rotation_degrees.x = -90.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		_scorches.append({"node": mi, "mat": m, "age": 999.0})

## A burn/scar mark burned into the paving where a big attack
## landed. Fades over ~25 s; the pool recycles the oldest.
func _spawn_scorch(at: Vector3, radius: float) -> void:
	var best: Dictionary = _scorches[0]
	for e in _scorches:
		if float(e["age"]) > float(best["age"]):
			best = e
	best["age"] = 0.0
	var mi := best["node"] as MeshInstance3D
	mi.global_position = Vector3(at.x, 0.10 + randf() * 0.02, at.z)
	mi.rotation_degrees.y = randf() * 360.0
	mi.scale = Vector3(radius, radius, radius)
	mi.visible = true
	(best["mat"] as StandardMaterial3D).albedo_color = Color(1, 1, 1, 0.62)

func _update_scorches(delta: float) -> void:
	for e in _scorches:
		if float(e["age"]) > 30.0:
			continue
		e["age"] = float(e["age"]) + delta
		var a := clampf(1.0 - float(e["age"]) / 25.0, 0.0, 1.0)
		(e["mat"] as StandardMaterial3D).albedo_color.a = 0.62 * a
		if a <= 0.0:
			(e["node"] as MeshInstance3D).visible = false

## The steal beam: a live cylinder of light strung between the
## core and the hero's chest while the stream orbs fly.
func _build_steal_beam() -> void:
	_steal_beam = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.07
	cm.bottom_radius = 0.12
	cm.height = 1.0
	cm.radial_segments = 10
	_steal_beam.mesh = cm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(1, 1, 1, 0.0)
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_steal_beam.material_override = m
	_steal_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_steal_beam.visible = false
	add_child(_steal_beam)

func _update_steal_beam() -> void:
	if _steal_beam == null:
		return
	if _orbs.is_empty() or player == null:
		_steal_beam.visible = false
		return
	var to := player.global_position + Vector3(0, 1.3, 0)
	var mid := (_steal_from + to) * 0.5
	var dir := to - _steal_from
	var len := dir.length()
	if len <= 0.05:
		_steal_beam.visible = false
		return
	_steal_beam.visible = true
	# Cylinder axis is +Y: build a basis whose Y is the beam dir.
	var y := dir.normalized()
	var x := Vector3.UP.cross(y)
	if x.length() < 0.01:
		x = Vector3.RIGHT
	x = x.normalized()
	var z := x.cross(y).normalized()
	var basis := Basis(x, y, z).scaled(Vector3(1.0, len, 1.0))
	_steal_beam.global_transform = Transform3D(basis, mid)
	var bm := _steal_beam.material_override as StandardMaterial3D
	bm.albedo_color = Color(_accent.r, _accent.g, _accent.b, 0.32)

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

## v11: damage numbers + kind-scaled hit FX. The number's colour
## carries the judgement (part / detonation / finish); the extra
## ring does the same for the hit effect itself, so a part hit and
## a body hit FEEL different, not just read different.
func _on_damage_dealt(amount: float, at: Vector3, kind: String, target_node: Node) -> void:
	if target_node == boss:
		_hunger_t = 0.0
		if boss and boss.hunger_stacks > 0:
			boss.hunger_stacks = 0
	var k := kind
	if target_node == boss and boss != null and boss.hp <= 0.0 and kind != "detonate":
		k = "finish"  # this blow ended the fight: gold and large
	_dmg_numbers.spawn(at, amount, k)
	match k:
		"part":
			_spawn_ring(at, Color(1.0, 0.62, 0.15), 1.5, 0.3)
			_burst(_burst_debris, at)
		"detonate":
			_spawn_ring(at, Color(0.45, 0.95, 1.0), 3.0, 0.4)
			_burst(_burst_cyan, at)
		"finish":
			_spawn_ring(at, Color(1.0, 0.85, 0.3), 4.2, 0.55)
			_burst(_burst_sparks, at)

## The JUST presentation (v11), one funnel for every just success:
## the chime + the metallic ring, a breath of slow motion, a cyan
## burst and ring at the player, the oversized JUST display and a
## faint cyan edge flash. Words alone never carried this before.
func _present_just(text: String) -> void:
	sfx.play("just", -1.0)
	sfx.play("just_ring", -4.0)
	_time_warp(0.3, 240)
	_burst(_burst_cyan, player.global_position + Vector3(0, 1.0, 0))
	_spawn_ring(player.global_position, Color(0.45, 0.95, 1.0), 3.4, 0.45)
	hud.just_banner(text)
	hud.flash_just()

func _on_player_hit_connected(at: Vector3, heavy: bool) -> void:
	_burst(_burst_sparks, at)
	_burst(_burst_debris, at)
	_flash_skill_light(at, 2.6 if heavy else 1.4)
	_camera_kick = maxf(_camera_kick, 1.0 if heavy else 0.45)
	if heavy:
		_spawn_ring(at, Color(1.0, 0.75, 0.45), 2.6, 0.35)
		_time_warp(0.03, 75)
		_add_shake(0.2)
		sfx.play("hit3", -2.0)
	else:
		_time_warp(0.05, 45)
		_add_shake(0.07)
		sfx.play("hit", -4.0)

func _on_ground_slam(at: Vector3) -> void:
	_burst(_burst_dust, at + Vector3(0, 0.3, 0))
	_burst(_burst_debris, at + Vector3(0, 0.3, 0))
	_spawn_ring(at, Color(0.75, 0.68, 0.6), 4.2, 0.5)
	_spawn_scorch(at, 2.4)
	_add_shake(0.2)
	sfx.play("slam", -4.0)

## Boss specials (v15): the boss applied its own damage and owns
## its own judgement; main adds only the read -- an attribute
## light flash, a shake scaled to the move, its sound, and the
## JUST display when a dodge beat it. No steal layer ever
## advances here: that is the specials' contract, pinned by tests.
func _on_boss_special_fired(kind: String, at: Vector3, just_dodged: bool) -> void:
	if phase != Phase.BATTLE or boss == null:
		return
	match kind:
		"breath":
			_flash_skill_light(at + Vector3(0, 1.5, 0), 5.0)
			_add_shake(0.16)
			sfx.play("pillar", -3.0)
		"leap":
			_add_shake(0.22)
			sfx.play("slam", -3.0)
		"pull":
			_flash_skill_light(at + Vector3(0, 2.0, 0), 4.0)
			_add_shake(0.2)
			sfx.play("slam", -5.0)
		"feint":
			sfx.play("zap", -6.0)
			_burst(_burst_cyan, at + Vector3(0, 1.6, 0))
	if just_dodged:
		_present_just("JUST")

func _on_boss_stepped() -> void:
	if player and boss and phase == Phase.BATTLE:
		if player.global_position.distance_to(boss.global_position) < 11.0:
			_add_shake(0.045)
			sfx.play("step", -16.0)

func _on_boss_phase_changed() -> void:
	hud.banner(spec.get("enrage_banner", "敵が激化した！"), Color(1.0, 0.42, 0.25))
	_add_shake(0.3)
	sfx.play("enrage", -2.0)
	# Milestone staging (v11): the enrage bursts outward, visibly.
	_spawn_ring(boss.global_position, Color(1.0, 0.45, 0.2), 6.0, 0.6)
	_burst(_burst_debris, boss.global_position + Vector3(0, 1.4, 0))
	_flash_skill_light(boss.global_position + Vector3(0, 2.0, 0), 5.0)

# ---------------------------------------------------------------- world

func _build_environment() -> void:
	# Sky (v16): Sky3D (MIT, Tokisan Games) owns the background -- a
	# fixed storm night: sun below the horizon, a bright moon up,
	# heavy cumulus drifting fast. Time is frozen (game_time_enabled
	# = false), so the dome keeps exactly the coords set below and
	# nothing drifts into daylight. The grade stays ours: SkyDome
	# only drives the sky shader, the sun/moon lights and the
	# ambient COLOUR; tonemap / fog / glow / SSAO below are still
	# set on the Environment as before, and SkyDome's own fog quad
	# is disabled so the tuned Environment fog stands alone.
	var we := Sky3D.new()
	add_child(we)
	# Grade OUR settings onto the Environment Sky3D auto-created
	# (reassigning `environment` from code trips Sky3D's _set sync
	# while its dome is still nil, so the resource is never swapped,
	# only re-graded). Its sky already carries the Sky3D shader.
	var env := we.environment
	# Grade (v6): back to a deep, desaturated navy -- the v3 pass had
	# lifted everything into a vivid blue-purple and lost the mood.
	# Readability is carried by the emissives (cores, telegraphs, rim
	# light, ground markers) and value contrast, not by ambient wash.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.24, 0.32, 0.52)
	env.ambient_light_energy = 0.58
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.adjustment_enabled = true
	env.adjustment_brightness = 0.98
	env.adjustment_saturation = 0.92
	env.adjustment_contrast = 1.08
	env.fog_enabled = true
	env.fog_light_color = Color(0.045, 0.06, 0.105)
	env.fog_light_energy = 1.0
	env.fog_density = 0.0075
	env.fog_sky_affect = 0.35
	# Post (v8). The project master is the PC build on Forward+;
	# the Web build is the smartphone check mirror and falls back
	# to Compatibility, where glow still applies but SSAO and
	# volumetric fog are silently skipped -- the scene is graded
	# so nothing depends on them for readability.
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_strength = 1.15
	env.glow_bloom = 0.03
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.ssao_enabled = true
	env.ssao_radius = 1.4
	env.ssao_intensity = 1.2
	env.ssao_power = 1.6
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.006
	env.volumetric_fog_albedo = Color(0.10, 0.13, 0.22)
	env.volumetric_fog_length = 48.0
	# Keep our exact grade: Sky3D would otherwise attach practical
	# camera attributes (auto exposure) to the environment.
	we.camera_attributes = null
	# Freeze the night and place the moon as the key light. The
	# dome's own fog is off (Environment fog above does that job).
	var tod := we.tod
	if tod != null:
		tod.game_time_enabled = false
		tod.editor_time_enabled = false
	var dome := we.sky
	if dome != null:
		dome.fog_visible = false
		dome.sun_altitude = deg_to_rad(122.0)  # SkyDome: 0=zenith, 90=horizon; 122 buries the sun
		dome.sun_azimuth = deg_to_rad(140.0)
		dome.moon_altitude = deg_to_rad(44.0)  # high moon = key light
		dome.moon_azimuth = deg_to_rad(-38.0)
		dome.moon_light_energy = 1.45  # the old hand-placed moonlight, now Sky3D's
		dome.moon_light_color = Color(0.55, 0.66, 0.98)
		dome.atm_night_tint = Color(0.10, 0.13, 0.22)
		dome.atm_day_tint = Color(0.10, 0.14, 0.24)
		dome.atm_horizon_light_tint = Color(0.16, 0.20, 0.32)
		dome.clouds_night_color = Color(0.05, 0.06, 0.10)
		dome.cirrus_visible = false
		dome.cumulus_visible = true
		dome.cumulus_intensity = 0.5
		dome.wind_speed = 3.2  # storm drift
		if we.sky_material != null:
			we.sky_material.set_shader_parameter("cumulus_coverage", 0.82)
	# Cold moon rim from behind the boss. v20: the old constant
	# orange rim washed every arena warm grey-brown and broke the
	# art direction; attribute colour must come from the boss's
	# own core / telegraphs, never from a standing wash.
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-18, 145, 0)
	rim.light_color = Color(0.45, 0.60, 0.98)
	rim.light_energy = 0.38
	rim.shadow_enabled = false
	add_child(rim)
	# v21: burying the sun (SkyDome altitude convention) exposed a
	# half-black arena from moon shadow; a cold shadowless fill
	# keeps the navy night readable without warm wash.
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-52, -35, 0)
	fill.light_color = Color(0.42, 0.55, 0.92)
	fill.light_energy = 0.42
	fill.shadow_enabled = false
	add_child(fill)

## The arena's stone paving: the Blender-baked paving set (v8) --
## big weathered slabs, thin grout, micro-cracks -- under the
## caller's tint, tiled `repeat` times across the surface. (The
## runtime-noise paving of earlier iterations is gone.)
func _paved_mat(color: Color, rough: float, repeat: float) -> StandardMaterial3D:
	var m := TexLib.pbr("paving", color, 0.0, rough, 0.9).duplicate() as StandardMaterial3D
	m.uv1_scale = Vector3(repeat, repeat, repeat)
	return m

## v19 scenery LOD: applied once to everything built so far
## (arena + road). Gameplay nodes are built afterwards and never
## pass through here, so telegraphs / cores / actors cannot be
## culled by mistake. Counts are kept for tests and the report.
func _apply_scenery_lod() -> void:
	_lod_stats = {"detail": 0, "mid": 0, "kept": 0, "meshes": 0}
	for child in get_children():
		var s := MeshKit.apply_visibility_lod(child)
		for k in _lod_stats:
			_lod_stats[k] = int(_lod_stats[k]) + int(s.get(k, 0))

func lod_stats() -> Dictionary:
	return _lod_stats.duplicate()

func detail_instance_count() -> int:
	return _detail_instances

## Weathering materials (v19): wet stone, ash drift, damp moss and
## old scorch. All darker / cooler than the paving so the eye reads
## age and water, never a new gameplay colour.
func _weather_mats() -> Dictionary:
	var wet := StandardMaterial3D.new()
	wet.albedo_color = Color(0.04, 0.055, 0.09, 0.42)
	wet.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wet.metallic = 0.72
	wet.roughness = 0.16
	var ash := StandardMaterial3D.new()
	ash.albedo_color = Color(0.10, 0.105, 0.13, 0.38)
	ash.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ash.roughness = 0.98
	var moss := StandardMaterial3D.new()
	moss.albedo_color = Color(0.035, 0.075, 0.07, 0.36)
	moss.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	moss.roughness = 0.96
	var scorch := StandardMaterial3D.new()
	scorch.albedo_color = Color(0.02, 0.02, 0.03, 0.42)
	scorch.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	scorch.roughness = 0.9
	var crack := StandardMaterial3D.new()
	crack.albedo_color = Color(0.015, 0.018, 0.028, 0.62)
	crack.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	crack.roughness = 1.0
	return {"wet": wet, "ash": ash, "moss": moss, "scorch": scorch, "crack": crack}

## One irregular ground patch: a low-segment disc sunk into the
## paving, stretched and turned so no two read alike. This replaces
## the flat rectangular centre slabs that looked like placeholders.
func _ground_patch(parent: Node, pos: Vector3, radius: float, stretch: float,
		yaw_deg: float, mat: Material) -> MeshInstance3D:
	# v20: an irregular fan with a fading rim instead of a disc --
	# the v19 cylinders read as coloured coins on capture. Vertex
	# alpha carries the fade; radii jitter per patch (seeded by
	# position, so the layout is stable) breaks the circle.
	var mi := MeshInstance3D.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(absf(pos.x * 131.0 + pos.z * 197.0 + yaw_deg * 17.0)) + 7
	var segs := 14
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var tint := Color.WHITE
	if mat is StandardMaterial3D:
		tint = (mat as StandardMaterial3D).albedo_color
	var rings := [[0.0, 1.0], [0.55, 0.62], [1.0, 0.0]]
	var ring_pts: Array = []
	for ri in rings.size():
		var pts: Array = []
		for i in segs:
			var a := TAU * float(i) / float(segs)
			var jitter := 1.0 if ri == 0 else rng.randf_range(0.72, 1.18)
			var r := radius * float(rings[ri][0]) * jitter
			pts.append(Vector3(cos(a) * r, 0.0, sin(a) * r * stretch))
		ring_pts.append(pts)
	for ri in rings.size() - 1:
		for i in segs:
			var j := (i + 1) % segs
			var quad := [ring_pts[ri][i], ring_pts[ri][j], ring_pts[ri + 1][j],
				ring_pts[ri][i], ring_pts[ri + 1][j], ring_pts[ri + 1][i]]
			var alphas := [float(rings[ri][1]), float(rings[ri][1]), float(rings[ri + 1][1]),
				float(rings[ri][1]), float(rings[ri + 1][1]), float(rings[ri + 1][1])]
			for k in 6:
				verts.append(quad[k])
				normals.append(Vector3.UP)
				colors.append(Color(tint.r, tint.g, tint.b, tint.a * alphas[k]))
				uvs.append(Vector2(quad[k].x, quad[k].z) * 0.35 + Vector2(0.5, 0.5))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mi.mesh = mesh
	var m := mat.duplicate() as StandardMaterial3D
	if m:
		# The tint rides in the vertex colour (with the rim fade in
		# its alpha); the material keeps texture / roughness.
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
		m.albedo_color = Color.WHITE
		if tint.a < 0.999:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mi.material_override = m
	else:
		mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees.y = yaw_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

## A branching crack: three thin dark seams meeting at a point.
func _crack(parent: Node, pos: Vector3, length: float, yaw_deg: float, mat: Material) -> void:
	for spec_c in [[0.0, 1.0], [38.0, 0.62], [-44.0, 0.5]]:
		var seam := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var l := length * float(spec_c[1])
		bm.size = Vector3(0.026, 0.012, l)
		seam.mesh = bm
		seam.material_override = mat
		var a := deg_to_rad(yaw_deg + float(spec_c[0]))
		seam.position = pos + Vector3(sin(a), 0.0, cos(a)) * l * 0.5
		seam.rotation_degrees.y = yaw_deg + float(spec_c[0])
		seam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(seam)

## Hundreds of small stones / ash lumps as ONE draw call (v19).
## `spots` are world positions; sizes and turns come from the rng.
func _scatter_multimesh(parent: Node, spots: Array, mat: Material,
		rng: RandomNumberGenerator, flat := false) -> void:
	if spots.is_empty():
		return
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.17, 0.07, 0.14) if flat else Vector3(0.15, 0.11, 0.13)
	mesh.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = spots.size()
	for i in spots.size():
		var s := rng.randf_range(0.55, 1.9)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)) \
			* Basis(Vector3.RIGHT, rng.randf_range(-0.28, 0.28))
		basis = basis.scaled(Vector3(s, s * rng.randf_range(0.5, 1.0), s))
		mm.set_instance_transform(i, Transform3D(basis, spots[i]))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 30.0
	mmi.visibility_range_end_margin = 4.0
	mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	parent.add_child(mmi)
	_detail_instances += spots.size()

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
	floor_mesh.material_override = _paved_mat(Color(0.04, 0.05, 0.075), 0.97, 10.0)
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
	var disc_mat := _paved_mat(Color(0.065, 0.075, 0.11), 0.55, 8.0)
	disc_mat.metallic = 0.12
	disc.material_override = disc_mat
	disc.position.y = 0.03
	add_child(disc)

	# Glowing boundary ring: the sealed arena reads at a glance.
	# (A squashed torus: a filled cylinder here would carpet the arena.)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 15.55
	tm.outer_radius = 15.85
	tm.rings = 96
	tm.ring_segments = 8
	ring.mesh = tm
	ring.scale.y = 0.1
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.albedo_color = Color(1.0, 0.42, 0.06)
	_ring_mat.emission_enabled = true
	_ring_mat.emission = Color(1.0, 0.38, 0.04)
	_ring_mat.emission_energy_multiplier = 0.45
	ring.material_override = _ring_mat
	ring.position.y = 0.05
	add_child(ring)

	# Ruined classical architecture (v6): round columns with bases
	# and capitals at the corners, each ruined differently, a broken
	# arch standing behind the boss, and fallen column drums.
	var pillar_mat := _paved_mat(Color(0.13, 0.14, 0.19), 0.9, 1.5)
	var pillar_mat2 := _paved_mat(Color(0.09, 0.10, 0.14), 0.94, 1.5)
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
			bm.size = Vector3(rng.randf_range(0.9, 1.6), 0.22, rng.randf_range(0.7, 1.2))
		else:
			var s := rng.randf_range(0.3, 1.3)
			bm.size = Vector3(s, s * rng.randf_range(0.5, 0.9), s)
		r.mesh = bm
		r.material_override = pillar_mat if i % 2 == 0 else pillar_mat2
		var ang := rng.randf_range(0.0, TAU)
		var rad := rng.randf_range(9.5, 15.2) if flat else rng.randf_range(13.0, 20.0)
		r.position = Vector3(cos(ang) * rad, bm.size.y * 0.5 + 0.02, sin(ang) * rad)
		r.rotation.y = rng.randf_range(0.0, TAU)
		if flat:
			# Broken slabs sit tilted and half-sunk, never as flat plates.
			r.rotation.x = rng.randf_range(-0.16, 0.16)
			r.rotation.z = rng.randf_range(-0.16, 0.16)
			r.position.y = 0.05
		else:
			r.rotation.z = rng.randf_range(-0.25, 0.25)
		add_child(r)

	# Weathering (v19): wet sheen, ash, old scorch and cracks break
	# the paving repeat; broken coping stones ring the disc where
	# the boundary ring has not already claimed the eye.
	var wm := _weather_mats()
	var patch_mats: Array = [wm["wet"], wm["ash"], wm["scorch"], wm["moss"]]
	for i in 22:
		var ang := rng.randf_range(0.0, TAU)
		var rad := rng.randf_range(3.2, 15.0)
		_ground_patch(self, Vector3(cos(ang) * rad, 0.075, sin(ang) * rad),
			rng.randf_range(0.6, 1.5), rng.randf_range(0.45, 0.85),
			rng.randf_range(0.0, 180.0), patch_mats[i % patch_mats.size()])
	for i in 12:
		var ang := rng.randf_range(0.0, TAU)
		var rad := rng.randf_range(2.5, 14.5)
		_crack(self, Vector3(cos(ang) * rad, 0.085, sin(ang) * rad),
			rng.randf_range(0.8, 1.8), rng.randf_range(0.0, 360.0), wm["crack"])
	for i in 40:
		if i % 5 == 3:
			continue  # missing stones: the ring is ruined, not tiled
		var ang := TAU * float(i) / 40.0
		var cope := MeshInstance3D.new()
		var cbm := BoxMesh.new()
		cbm.size = Vector3(rng.randf_range(1.5, 2.2), rng.randf_range(0.16, 0.34), 0.55)
		cope.mesh = cbm
		cope.material_override = pillar_mat if i % 2 == 0 else pillar_mat2
		cope.position = Vector3(cos(ang) * 16.45, cbm.size.y * 0.5, sin(ang) * 16.45)
		cope.rotation_degrees = Vector3(rng.randf_range(-3.0, 3.0),
			-rad_to_deg(ang) + 90.0, rng.randf_range(-4.0, 4.0))
		add_child(cope)
	var arena_chips: Array = []
	for i in 95:
		var ang := rng.randf_range(0.0, TAU)
		var rad := rng.randf_range(4.0, 19.5)
		arena_chips.append(Vector3(cos(ang) * rad, 0.10, sin(ang) * rad))
	_scatter_multimesh(self, arena_chips, pillar_mat2, rng)
	var arena_ash: Array = []
	for i in 70:
		var ang := rng.randf_range(0.0, TAU)
		var rad := rng.randf_range(2.0, 15.5)
		arena_ash.append(Vector3(cos(ang) * rad, 0.085, sin(ang) * rad))
	_scatter_multimesh(self, arena_ash, wm["ash"], rng, true)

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

# ---------------------------------------------------------------- road world (v18)
## The traversable ruin road: a walled classical causeway running
## south from the boss gate to the stage entrance. Geometry mixes
## SimpleDungeon pieces (MIT, Ascaron50 -- walls / doorway / pillar /
## torch, converted by tools/blender/build_road_props.py and
## re-skinned with the baked PBR sets so they sit in the same navy
## night as the arena) with in-house columns, lintels, banners and
## rubble. Attribute-coloured guide lights and torch flames carry
## the boss's colour down the road: the way forward glows, nothing
## else does.

var _road_lights: Array = []

func _road_mats() -> Dictionary:
	var accent_mat := MeshKit.glow_mat(_accent, 2.6, 0.4)
	_road_accent_mats.append(accent_mat)
	return {
		"stone": TexLib.pbr("stone1k", Color(0.30, 0.32, 0.41), 0.0, 0.92, 0.85).duplicate(),
		"dark": TexLib.pbr("stone1k", Color(0.17, 0.18, 0.24), 0.0, 0.95, 0.85).duplicate(),
		"metal": TexLib.pbr("metal1k", Color(0.42, 0.46, 0.56)).duplicate(),
		"leather": TexLib.pbr("leather", Color(0.55, 0.42, 0.30)).duplicate(),
		"glow": accent_mat,
	}

## One converted SimpleDungeon prop, re-materialised by name prefix.
func _road_prop(model: String, pos: Vector3, yaw_deg: float, scl: Vector3, mats: Dictionary) -> Node3D:
	var path := "res://models/%s.glb" % model
	if not ResourceLoader.exists(path):
		return null
	var root := (load(path) as PackedScene).instantiate() as Node3D
	if root == null:
		return null
	root.position = pos
	root.rotation_degrees.y = yaw_deg
	root.scale = scl
	_road_root.add_child(root)
	MeshKit.map_materials(root, mats)
	return root

func _road_box(size: Vector3, pos: Vector3, mat: Material, yaw_deg := 0.0, parent: Node = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees.y = yaw_deg
	(parent if parent != null else _road_root).add_child(mi)
	return mi

func _build_road() -> void:
	_road_root = Node3D.new()
	_road_root.name = "Road"
	add_child(_road_root)
	var mats := _road_mats()
	var stone: Material = mats["stone"]
	var dark: Material = mats["dark"]
	var metal: Material = mats["metal"]
	var glow: Material = mats["glow"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261206

	# Ground: a broad dark apron under the whole road, then the
	# causeway surface itself, a step brighter so the route reads
	# by value alone (readability before mood).
	var floor_body := StaticBody3D.new()
	_road_root.add_child(floor_body)
	var apron := MeshInstance3D.new()
	var am := BoxMesh.new()
	am.size = Vector3(34, 1, 48)
	apron.mesh = am
	apron.material_override = _paved_mat(Color(0.065, 0.07, 0.095), 0.97, 9.0)
	apron.position = Vector3(0, -0.52, 38)
	floor_body.add_child(apron)
	var floor_col := CollisionShape3D.new()
	var fs := BoxShape3D.new()
	fs.size = Vector3(34, 1, 48)
	floor_col.shape = fs
	floor_col.position = Vector3(0, -0.5, 38)
	floor_body.add_child(floor_col)
	var causeway := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(13.8, 0.12, 39.0)
	causeway.mesh = cm
	var causeway_mat := _paved_mat(Color(0.085, 0.105, 0.17), 0.6, 7.0)
	causeway_mat.metallic = 0.10
	causeway.material_override = causeway_mat
	causeway.position = Vector3(0, 0.0, 35.0)
	_road_root.add_child(causeway)
	# Worn walking line (v19): irregular sunken patches in three
	# paving tints, cracked and chipped, instead of the flat
	# rectangular slabs that read as placeholders on capture.
	var wm := _weather_mats()
	var slab_mats: Array = [
		_paved_mat(Color(0.068, 0.085, 0.135), 0.8, 2.0),
		_paved_mat(Color(0.078, 0.092, 0.14), 0.9, 1.6),
		_paved_mat(Color(0.06, 0.075, 0.12), 0.65, 2.4),
	]
	for i in 16:
		var px := rng.randf_range(-2.6, 2.6)
		var pz := 19.0 + float(i) * 2.25
		_ground_patch(_road_root, Vector3(px, 0.075, pz),
			rng.randf_range(0.75, 1.25), rng.randf_range(0.5, 0.9),
			rng.randf_range(0.0, 180.0), slab_mats[i % slab_mats.size()])
		if i % 2 == 0:
			_crack(_road_root, Vector3(px, 0.095, pz),
				rng.randf_range(0.9, 1.8), rng.randf_range(0.0, 360.0), wm["crack"])
	# Wet / ash / moss weathering down the whole corridor.
	var road_patch_mats: Array = [wm["wet"], wm["ash"], wm["moss"], wm["scorch"]]
	for i in 42:
		_ground_patch(_road_root,
			Vector3(rng.randf_range(-5.6, 5.6), 0.07, rng.randf_range(18.5, 53.5)),
			rng.randf_range(0.55, 1.35), rng.randf_range(0.4, 0.85),
			rng.randf_range(0.0, 180.0), road_patch_mats[i % road_patch_mats.size()])
	# Attribute guide stones along both edges: the way to the boss.
	var guide_mat := MeshKit.glow_mat(_accent, 0.9, 0.4)
	_road_accent_mats.append(guide_mat)
	for i in 9:
		for sx in [-1.0, 1.0]:
			var guide := _road_box(Vector3(0.16, 0.09, 0.42),
				Vector3(sx * 6.05, 0.12, 20.0 + float(i) * 4.0), guide_mat)
			guide.set_meta("lod_keep", true)  # the way forward never culls
			guide.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Side walls from the SimpleDungeon variants, ruined unevenly:
	# some segments stand full height, some are sheared down, one
	# leans. The corridor they form is the playable bound.
	var wall_models := ["road_wall_a", "road_wall_b", "road_wall_c"]
	for side in [-1.0, 1.0]:
		for i in 8:
			var z := 20.6 + float(i) * 4.45
			var broken := (i + (1 if side > 0.0 else 0)) % 3 == 2
			var h := 0.68 if broken else rng.randf_range(1.02, 1.22)
			var wall := _road_prop(wall_models[(i + (1 if side > 0.0 else 0)) % 3],
				Vector3(side * 7.35, -0.12, z), 90.0, Vector3(1.0, h, 1.0), mats)
			if wall and broken:
				wall.rotation_degrees.z = side * rng.randf_range(2.0, 5.0)
	# Alcove doorways where the first two encounters emerge.
	for z in [40.5, 30.5]:
		for side in [-1.0, 1.0]:
			_road_prop("road_doorway", Vector3(side * 7.05, 0.0, z),
				-90.0 * side, Vector3(0.92, 0.92, 0.92), mats)
	# Classical columns outside the walls + cross lintels with
	# hanging banners at the encounter thresholds.
	for z in [24.0, 34.0, 44.0, 52.0]:
		for side in [-1.0, 1.0]:
			_column(Vector3(side * 9.4, 0, z), rng.randf_range(3.4, 6.2),
				stone if int(z) % 20 == 4 else dark, z > 30.0, 0.03 * side, rng.randf_range(-0.1, 0.1))
	# Threshold frames: paired columns with side banners. No cross
	# lintel -- at road camera height it would band across the
	# screen and hide the gate (checked on capture).
	var cloth_mat := TexLib.pbr("cloth", Color(0.24, 0.30, 0.52)).duplicate() as StandardMaterial3D
	for z in [36.0, 27.0]:
		for side in [-1.0, 1.0]:
			_column(Vector3(side * 8.3, 0, z), 5.6, stone, true, 0.0, 0.0)
			_road_box(Vector3(2.0, 0.55, 1.1), Vector3(side * 7.6, 6.55, z), stone)
			var banner := Node3D.new()
			banner.position = Vector3(side * 7.15, 6.3, z)
			_road_root.add_child(banner)
			_road_box(Vector3(0.95, 2.3, 0.07), Vector3(0, -1.15, 0), cloth_mat, 0.0, banner)
			_road_box(Vector3(0.95, 0.16, 0.09), Vector3(0, -2.24, 0), guide_mat, 0.0, banner)
			_road_cloths.append(banner)
	# Torches on the inner walls, flames in the boss's colour, with
	# two real lights so the corridor pools with attribute light.
	for i in 8:
		var side := -1.0 if i % 2 == 0 else 1.0
		var torch := _road_prop("road_torch", Vector3(side * 6.55, 1.1, 22.0 + float(i) * 4.2),
			-90.0 * side, Vector3(1.9, 1.9, 1.9), mats)
		if torch:
			torch.set_meta("lod_keep", true)
	for z in [27.0, 40.0]:
		var light := OmniLight3D.new()
		light.light_color = _accent
		light.light_energy = 0.35
		light.omni_range = 10.5
		light.position = Vector3(0, 3.4, z)
		_road_root.add_child(light)
		_road_lights.append(light)
	# Rubble, fallen drums and rain puddles along the edges.
	for i in 42:
		var side := -1.0 if i % 2 == 0 else 1.0
		var s := rng.randf_range(0.35, 1.25)
		var rock_h := s * rng.randf_range(0.45, 0.8)
		var rock := _road_box(Vector3(s, rock_h, s),
			Vector3(side * rng.randf_range(4.9, 6.1), rock_h * 0.5 - 0.03, rng.randf_range(19.0, 53.0)),
			stone if i % 3 == 0 else dark, rng.randf_range(0.0, 180.0))
		rock.rotation_degrees.z = rng.randf_range(-14.0, 14.0)
	for spec_d in [[-5.2, 33.0], [5.4, 45.0], [-5.5, 49.5]]:
		var drum := MeshInstance3D.new()
		var dcm := CylinderMesh.new()
		dcm.top_radius = 0.72
		dcm.bottom_radius = 0.72
		dcm.height = 1.6
		dcm.radial_segments = 14
		drum.mesh = dcm
		drum.material_override = dark
		drum.position = Vector3(spec_d[0], 0.72, spec_d[1])
		drum.rotation_degrees = Vector3(0, rng.randf_range(0.0, 180.0), 88.0)
		_road_root.add_child(drum)
	# Wall weathering (v19): grime streaks and damp moss on the
	# inner faces, broken coping along the wall tops, buttress
	# rubble at the feet -- the same three wall models stop reading
	# as one repeated segment.
	for side in [-1.0, 1.0]:
		for i in 14:
			var z := 19.5 + float(i) * 2.55 + rng.randf_range(-0.5, 0.5)
			var streak := _road_box(Vector3(0.06, rng.randf_range(0.9, 2.2), rng.randf_range(0.35, 0.8)),
				Vector3(side * 6.78, rng.randf_range(0.9, 1.9), z),
				wm["moss"] if i % 3 == 0 else wm["scorch"])
			streak.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if i % 4 != 2:
				var cope := _road_box(Vector3(0.7, rng.randf_range(0.18, 0.42), rng.randf_range(1.2, 2.0)),
					Vector3(side * 7.35, rng.randf_range(3.05, 3.3), z + 0.8),
					stone if i % 2 == 0 else dark, rng.randf_range(-6.0, 6.0))
				cope.rotation_degrees.z = side * rng.randf_range(-5.0, 5.0)
	# Stone chips and ash lumps down the corridor: two draw calls.
	var road_chips: Array = []
	for i in 115:
		road_chips.append(Vector3(rng.randf_range(-6.1, 6.1), 0.10, rng.randf_range(18.5, 53.5)))
	_scatter_multimesh(_road_root, road_chips, dark, rng)
	var road_ash: Array = []
	for i in 90:
		road_ash.append(Vector3(rng.randf_range(-5.8, 5.8), 0.085, rng.randf_range(18.5, 53.5)))
	_scatter_multimesh(_road_root, road_ash, wm["ash"], rng, true)
	var puddle_mat := StandardMaterial3D.new()
	puddle_mat.albedo_color = Color(0.07, 0.11, 0.20, 0.58)
	puddle_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puddle_mat.metallic = 0.65
	puddle_mat.roughness = 0.22
	for spec_p in [[-2.6, 31.5, 1.7], [3.1, 42.5, 1.3], [0.8, 23.5, 1.1], [-3.4, 48.0, 1.2], [2.2, 36.5, 0.9]]:
		# Irregular main pool + a satellite lobe + a thin streak of
		# the boss's colour reflected toward the gate (v19).
		_ground_patch(_road_root, Vector3(spec_p[0], 0.08, spec_p[1]),
			spec_p[2], 0.58, spec_p[0] * 18.0, puddle_mat)
		_ground_patch(_road_root, Vector3(spec_p[0] + spec_p[2] * 0.75, 0.078, spec_p[1] + 0.5),
			spec_p[2] * 0.45, 0.7, spec_p[0] * -24.0, puddle_mat)
		var streak := _road_box(Vector3(0.08, 0.02, spec_p[2] * 0.8),
			Vector3(spec_p[0] * 0.82, 0.10, spec_p[1] - 0.3), guide_mat)
		streak.set_meta("lod_keep", true)
		streak.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Distant ruin silhouettes beyond the walls.
	for spec_s in [[-14.0, 30.0, 7.5], [15.0, 42.0, 9.0], [-16.0, 50.0, 6.0], [13.5, 22.0, 5.5]]:
		_column(Vector3(spec_s[0], 0, spec_s[1]), spec_s[2], dark, true, 0.05, rng.randf_range(-0.2, 0.2))
	# Drifting embers over the road, tinted per boss like the arena's.
	var embers := GPUParticles3D.new()
	embers.amount = 90
	embers.lifetime = 7.0
	embers.preprocess = 7.0
	var epm := ParticleProcessMaterial.new()
	epm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	epm.emission_box_extents = Vector3(7, 2.0, 18)
	epm.direction = Vector3(0, 1, 0)
	epm.spread = 22.0
	epm.initial_velocity_min = 0.3
	epm.initial_velocity_max = 0.75
	epm.gravity = Vector3(0.12, 0.32, 0.05)
	epm.scale_min = 0.6
	epm.scale_max = 1.5
	epm.color = _accent
	embers.process_material = epm
	var em := BoxMesh.new()
	em.size = Vector3(0.06, 0.06, 0.06)
	em.material = glow
	embers.draw_pass_1 = em
	embers.position = Vector3(0, 0.6, 35)
	_road_root.add_child(embers)

	_build_boss_gate(mats)

## The boss gate at the arena's south edge: a great SimpleDungeon
## arch, square pillars, and two stone doors sealed by one glowing
## seal per road encounter. Clearing an encounter snuffs its seal;
## clearing all three slides the doors into the walls.
func _build_boss_gate(mats: Dictionary) -> void:
	var stone: Material = mats["stone"]
	var dark: Material = mats["dark"]
	var metal: Material = mats["metal"]
	# The arch itself (opening recentred: the model's doorway sits
	# left of its bounding centre).
	_road_prop("road_doorway", Vector3(1.46, 0, 16.9), 0.0, Vector3(3.1, 1.9, 1.6), mats)
	for side in [-1.0, 1.0]:
		_road_prop("road_pillar", Vector3(side * 4.1, 0, 17.6), 0.0,
			Vector3(1.5, 1.95, 1.5), mats)
		_road_prop("road_torch", Vector3(side * 3.35, 2.5, 18.15),
			0.0, Vector3(2.6, 2.6, 2.6), mats)
	# The two doors.
	_gate_doors.clear()
	for side in [-1.0, 1.0]:
		var door := Node3D.new()
		door.position = Vector3(side * 1.56, 0, MeshKit.ROAD_GATE_Z + 0.25)
		_road_root.add_child(door)
		_road_box(Vector3(3.08, 4.55, 0.5), Vector3(0, 2.28, 0), dark, 0.0, door)
		for by in [0.75, 2.28, 3.8]:
			_road_box(Vector3(3.14, 0.3, 0.56), Vector3(0, by, 0), metal, 0.0, door)
		_road_box(Vector3(0.34, 4.55, 0.56), Vector3(-side * 1.38, 2.28, 0), stone, 0.0, door)
		_gate_doors.append(door)
	# One seal per encounter, burning above the doors.
	_gate_seal_mats.clear()
	for i in 3:
		var seal_mat := MeshKit.glow_mat(_accent, 1.6, 0.4)
		_gate_seal_mats.append(seal_mat)
		var seal := MeshInstance3D.new()
		var sm := CylinderMesh.new()
		sm.top_radius = 0.32
		sm.bottom_radius = 0.32
		sm.height = 0.14
		sm.radial_segments = 24
		seal.mesh = sm
		seal.material_override = seal_mat
		seal.position = Vector3((float(i) - 1.0) * 1.7, 5.05, MeshKit.ROAD_GATE_Z + 0.55)
		seal.rotation_degrees.x = 90.0
		seal.set_meta("lod_keep", true)  # seals read from the entrance
		_road_root.add_child(seal)
	# A lit threshold strip on the approach (guide-level glow;
	# a full-glow slab blows out to a white rectangle on capture).
	var threshold_mat := MeshKit.glow_mat(_accent, 0.55, 0.4)
	_road_accent_mats.append(threshold_mat)
	var threshold := _road_box(Vector3(1.8, 0.05, 0.5),
		Vector3(0, 0.08, MeshKit.ROAD_GATE_Z + 1.5), threshold_mat)
	threshold.set_meta("lod_keep", true)
	threshold.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

## Reset the gate to sealed (stage setup / retry) and re-tint every
## road accent to the current boss's attribute colour.
func _reset_road_gate() -> void:
	_road_gate_open = false
	for i in _gate_doors.size():
		var door := _gate_doors[i] as Node3D
		if is_instance_valid(door):
			door.position.x = (-1.56 if i == 0 else 1.56)
	for mat in _gate_seal_mats:
		var m := mat as StandardMaterial3D
		m.albedo_color = _accent
		m.emission = _accent
		m.emission_energy_multiplier = 3.0
	for mat in _road_accent_mats:
		var m := mat as StandardMaterial3D
		m.albedo_color = _accent
		m.emission = _accent
	for light in _road_lights:
		(light as OmniLight3D).light_color = _accent

# ---------------------------------------------------------------- battle setup

func _setup_battle(enemy_id: String) -> void:
	current_enemy_id = enemy_id
	hud.set_combat_hud_visible(true)
	battle_index = run_stage
	for mob in _mobs:
		if is_instance_valid(mob):
			mob.queue_free()
	_mobs.clear()
	_wave_index = 0
	_road_spawned = [false, false, false]
	_road_alive = [0, 0, 0]
	_road_cleared = 0
	_counter_taught = false
	if boss:
		boss.cleanup_visuals()
		remove_child(boss)
		boss.queue_free()
	spec = EnemyData.enemy_spec(enemy_id)
	variations = EnemyData.variation_states(spec)
	layers = variations[0]["layers"] if not variations.is_empty() else []
	declared_rank = 0
	player_hits = 0
	for v in variations:
		_codex_record_skill(v["skill_id"], v["skill_name"], false)
	_codex_record_enemy(spec, "seen")
	counter_count = 0
	steal_ready = false
	_clear_wet_zone()
	player.gravity_flip = false
	phase = Phase.INTRO

	boss = Boss.new()
	boss.spec = spec
	boss.position = Vector3(0, 0.1, -6)
	add_child(boss)
	boss.look_at(Vector3(0, 0.1, 8), Vector3.UP)
	# The entrance spectacle plays when the fight actually starts
	# (_begin_boss_fight): on the road the boss is a sealed presence
	# beyond the gate, not yet landed in front of the hero.
	boss.hp_changed.connect(func(c: float, m: float) -> void: hud.set_boss_hp(c, m))
	boss.died.connect(_on_boss_died)
	boss.skill_fired.connect(_on_boss_skill_fired)
	boss.ground_slam.connect(_on_ground_slam)
	boss.stepped.connect(_on_boss_stepped)
	boss.phase_changed.connect(_on_boss_phase_changed)
	boss.melee_struck.connect(_on_boss_melee_struck)
	boss.special_fired.connect(_on_boss_special_fired)
	boss.charge_started.connect(_on_charge_started)
	boss.charge_stopped.connect(_on_charge_stopped)
	boss.rubble_reflected.connect(_on_rubble_reflected)
	boss.hit_registered.connect(_on_boss_hit_registered)
	boss.part_broken.connect(_on_boss_part_broken)
	boss.part_near_break.connect(_on_boss_part_near_break)
	boss.toppled.connect(_on_boss_toppled)
	boss.electrocuted.connect(_on_boss_electrocuted)
	boss.gravity_flip_warning.connect(func() -> void:
		if phase == Phase.BATTLE:
			hud.banner("重力が逆転する…！ 天井に備えろ", Color(0.85, 0.6, 1.0))
			sfx.play("zap", -4.0, 0.6))
	boss.gravity_flip_started.connect(_on_gravity_flip_started)
	boss.gravity_flip_ended.connect(_on_gravity_flip_ended)

	# v18: the hero starts at the road's entrance, the boss sealed
	# in its arena beyond the gate. Road-disabled stages (tests)
	# keep the old arena start.
	var has_road := road_enabled and not EnemyData.road_waves(enemy_id).is_empty()
	player.travel_mode = has_road
	player.gate_open = false
	player.global_position = MeshKit.ROAD_START if has_road else Vector3(0, 0.1, 8)
	if _camera:
		# Snap to the stage framing: the disclosure is read from the
		# road entrance (gate far ahead), not mid-pan from the arena.
		var cam_offset := Vector3(0, 7.4, 10.4) if has_road else CAMERA_OFFSET
		var cam_focus := player.global_position + (Vector3(0, 0, -3.4) if has_road else Vector3.ZERO)
		_camera.global_position = cam_focus + cam_offset
		_camera.look_at(cam_focus + Vector3(0, 1.1, 0), Vector3.UP)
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
	_reset_road_gate()  # seals relight in this boss's colour

	hud.set_boss_name(spec["name"], Color(1.0, 0.9, 0.75))
	hud.set_boss_fill(spec["bar_color"])
	hud.set_boss_hp(boss.hp, boss.max_hp)
	_refresh_equip_display()
	_refresh_condition_hud(false)
	var stage_title := "最終戦" if run_stage >= RUN_STAGES - 1 else "第%d戦" % (run_stage + 1)
	hud.show_disclosure("%s — %s" % [stage_title, spec["place"]], String(spec["base_id"]), String(spec["name"]), _disclosure_text())
	hud.setup_declarations(variations)

func _disclosure_text() -> String:
	var lines := PackedStringArray()
	lines.append("中ボス：%s" % spec["name"])
	lines.append("")
	lines.append("奪えるスキルは %d 種。倒した瞬間に満たしていた最上位ランクが優先され、奪えるのは1戦で1種だけ。" % variations.size())
	for v in variations:
		lines.append("【ランク%s】%s" % [EnemyData.rank_label(int(v["rank"])), v["skill_name"]])
		lines.append("　条件：%s" % v["desc"])
	lines.append("")
	lines.append("下のボタンで狙うバリエーションを宣言できる（任意・宣言なしでも最上位優先で奪える）。宣言中は進捗表示が詳しくなる。")
	lines.append("満たさずに倒すと、その周回では二度と奪えない。")
	lines.append("まずは遺跡の道中を進む（雑魚はボスの小型版＝予習）。遭遇を退けるとボス門の封印が消え、全て消えれば門が開く。ボス戦の開始時にHPは回復する。")
	if spec.get("note", "") != "":
		lines.append(spec["note"])
	lines.append("操作：WASD 移動 ／ J・クリック 攻撃 ／ I 強攻撃 ／ Tab ロックオン・V 部位切替 ／ Space・右クリック 回避 ／ U ジャンプ（パッド対応）")
	lines.append("攻撃は入力方向へ向き直って振る。スキル：Q / E / R / F = 装備中の技（最大4つ）。付け替えはマップかこの画面でのみ可能。")
	return "\n".join(lines)

## Declaration (proposal ch.05): pick the one variation to hunt.
## Declaring is optional and never gates the steal -- it only buys
## the detailed progress display. Choosing the declared rank again
## withdraws the declaration.
func set_declaration(rank: int) -> void:
	declared_rank = 0 if declared_rank == rank else rank
	hud.set_declared(declared_rank)
	_refresh_condition_hud(false)
	if declared_rank > 0:
		for v in variations:
			if int(v["rank"]) == declared_rank:
				hud.banner("宣言：ランク%s「%s」を狙う" % [EnemyData.rank_label(declared_rank), v["skill_name"]], Color(1.0, 0.85, 0.4))
				break

## Are a variation's non-finish components all fulfilled?
func _components_met(v: Dictionary) -> bool:
	for l in v["layers"]:
		if int(l["count"]) < int(l["needed"]):
			return false
	if int(v["parts_broken"]) < int(v["parts_needed"]):
		return false
	if int(v["air_count"]) < int(v["air_needed"]):
		return false
	if bool(v["needs_downed"]) and not bool(v.get("downed_done", false)):
		return false
	return true

func _hits_ok(v: Dictionary) -> bool:
	return int(v["max_hits"]) < 0 or player_hits <= int(v["max_hits"])

## Full fulfilment at the killing moment, including the finishing
## context and (for the top rank) every lower rank's components.
func _variation_met(v: Dictionary, ctx: Dictionary) -> bool:
	if not _components_met(v) or not _hits_ok(v):
		return false
	match String(v["finish"]):
		"air_exposed":
			if not (bool(ctx["airborne_kill"]) and bool(ctx["exposed"])):
				return false
		"electrocuted":
			if not bool(ctx["electrocuted"]):
				return false
		"flipped":
			if not bool(ctx["flipped"]):
				return false
	if bool(v["all_lower"]):
		for o in variations:
			if int(o["rank"]) < int(v["rank"]) and not _components_met(o):
				return false
	return true

## Why a variation was NOT granted -- for the result screen and the
## run summary (proposal ch.05: misses are explained, never silent).
func _variation_unmet_reason(v: Dictionary, ctx: Dictionary) -> String:
	var bits := PackedStringArray()
	for l in v["layers"]:
		if int(l["count"]) < int(l["needed"]):
			bits.append("%s %d/%d" % [l["text"], int(l["count"]), int(l["needed"])])
	if int(v["parts_broken"]) < int(v["parts_needed"]):
		bits.append("部位破壊 %d/%d" % [int(v["parts_broken"]), int(v["parts_needed"])])
	if int(v["air_count"]) < int(v["air_needed"]):
		var what := "露出中の空中攻撃" if String(v["air_kind"]) == "exposed" else "浮遊への空中攻撃"
		bits.append("%s %d/%d" % [what, int(v["air_count"]), int(v["air_needed"])])
	if bool(v["needs_downed"]) and not bool(v.get("downed_done", false)):
		bits.append("落下させていない")
	if not _hits_ok(v):
		bits.append("被弾 %d回（上限 %d）" % [player_hits, int(v["max_hits"])])
	if bool(v["all_lower"]):
		for o in variations:
			if int(o["rank"]) < int(v["rank"]) and not _components_met(o):
				bits.append("ランク%sの条件が未達" % EnemyData.rank_label(int(o["rank"])))
	match String(v["finish"]):
		"air_exposed":
			if _components_met(v) and not (bool(ctx["airborne_kill"]) and bool(ctx["exposed"])):
				bits.append("とどめが空中＋露出中ではなかった")
		"electrocuted":
			if _components_met(v) and not bool(ctx["electrocuted"]):
				bits.append("感電状態でのとどめではなかった")
		"flipped":
			if _components_met(v) and not bool(ctx["flipped"]):
				bits.append("重力反転中のとどめではなかった")
	return "、".join(bits) if not bits.is_empty() else "条件は満たしていたが上位が優先された"

## The same "why not" as structured components (v13): the result
## screen draws these as icon + pips (a cracked shield for the hit
## limit, a hollow finish ring for a mistimed killing blow), so a
## miss explains itself without a paragraph. An empty list with
## met=true reads as "fulfilled, but outranked".
func _variation_unmet_components(v: Dictionary, ctx: Dictionary) -> Array:
	var out: Array = []
	for l in v["layers"]:
		if int(l["count"]) < int(l["needed"]):
			out.append({"kind": "layer", "source": String(l["source"]),
				"count": int(l["count"]), "needed": int(l["needed"])})
	if int(v["parts_broken"]) < int(v["parts_needed"]):
		out.append({"kind": "parts", "count": int(v["parts_broken"]),
			"needed": int(v["parts_needed"])})
	if int(v["air_count"]) < int(v["air_needed"]):
		out.append({"kind": "air", "air_kind": String(v["air_kind"]),
			"count": int(v["air_count"]), "needed": int(v["air_needed"])})
	if bool(v["needs_downed"]) and not bool(v.get("downed_done", false)):
		out.append({"kind": "downed", "done": false, "count": 0, "needed": 1})
	if not _hits_ok(v):
		out.append({"kind": "hits", "count": player_hits,
			"needed": int(v["max_hits"]), "ok": false})
	if bool(v["all_lower"]):
		var lower_open := false
		for o in variations:
			if int(o["rank"]) < int(v["rank"]) and not _components_met(o):
				lower_open = true
		if lower_open:
			out.append({"kind": "all_lower", "done": false, "count": 0, "needed": 1})
	match String(v["finish"]):
		"air_exposed":
			if _components_met(v) and not (bool(ctx["airborne_kill"]) and bool(ctx["exposed"])):
				out.append({"kind": "finish", "finish": "air_exposed", "done": false, "count": 0, "needed": 0})
		"electrocuted":
			if _components_met(v) and not bool(ctx["electrocuted"]):
				out.append({"kind": "finish", "finish": "electrocuted", "done": false, "count": 0, "needed": 0})
		"flipped":
			if _components_met(v) and not bool(ctx["flipped"]):
				out.append({"kind": "finish", "finish": "flipped", "done": false, "count": 0, "needed": 0})
	return out

## Is a variation's component bundle fulfilled for DISPLAY --
## including the all_lower chain and the hit limit (the panel's
## gold check must mean the same thing as the grant logic)?
func _display_met(v: Dictionary) -> bool:
	if not _components_met(v):
		return false
	if bool(v["all_lower"]):
		if not _hits_ok(v):
			return false
		for o in variations:
			if int(o["rank"]) < int(v["rank"]) and not _components_met(o):
				return false
	return true

## The condition state every surface renders (v13): per variation
## the component list (IconKit), the declared flag and the met
## flag. The HUD turns it into icons + pips; nothing here is a
## sentence anymore.
func _condition_state() -> Dictionary:
	var vars: Array = []
	for v in variations:
		var comps := IconKit.components_of(v, player_hits)
		var declared := int(v["rank"]) == declared_rank
		if declared and boss != null:
			# The declaration bonus: per-part HP as data for bars.
			for comp in comps:
				if String(comp.get("kind", "")) == "parts":
					var detail: Array = []
					for p in spec.get("parts", []):
						var pid := String(p["id"])
						detail.append({"frac": boss.part_frac(pid),
							"broken": boss.part_is_broken(pid)})
					comp["detail"] = detail
		if bool(v["all_lower"]):
			for comp in comps:
				if String(comp.get("kind", "")) == "all_lower":
					comp["done"] = _display_met(v)
					comp["count"] = 1 if _display_met(v) else 0
		vars.append({
			"skill_id": String(v["skill_id"]), "rank": int(v["rank"]),
			"declared": declared, "met": _display_met(v),
			"components": comps,
		})
	return {"mode": "battle", "ready": steal_ready, "variations": vars,
		"boss_id": String(spec.get("base_id", ""))}

func _refresh_condition_hud(pop: bool) -> void:
	hud.set_condition_state(_condition_state())
	_update_condition_world_label()
	if pop:
		hud.pop_condition()

## The in-world condition strip (v11 text -> v13 icons): the
## FOCUSED variation only -- the declared one, else rank I -- as
## an icon strip over the boss's core. "あとどれだけ" without
## looking at the panel, and without words (proposal ch.05).
func _focused_variation() -> Dictionary:
	var v: Dictionary = variations[0]
	for o in variations:
		if int(o["rank"]) == declared_rank:
			v = o
			break
	return v

func _update_condition_world_label() -> void:
	if boss == null:
		return
	if guide_level < 2 or phase != Phase.BATTLE or variations.is_empty():
		boss.set_condition_display([], null, false)
		return
	var v := _focused_variation()
	var comps := IconKit.components_of(v, player_hits)
	if bool(v["all_lower"]):
		for comp in comps:
			if String(comp.get("kind", "")) == "all_lower":
				comp["done"] = _display_met(v)
				comp["count"] = 1 if _display_met(v) else 0
	var tex := IconKit.render_strip(String(v["skill_id"]), int(v["rank"]), comps, steal_ready)
	boss.set_condition_display(comps, tex, steal_ready)

func start_battle() -> void:
	if phase == Phase.MAP and not current_options.is_empty():
		choose_branch(current_options[0])  # convenience: first branch
	if phase != Phase.INTRO:
		return
	hud.hide_intro()
	player.input_enabled = true
	# Each stage is road first, boss second: the road mobs rehearse
	# the boss's tricks at small scale.
	if road_enabled and not EnemyData.road_waves(current_enemy_id).is_empty():
		_start_road()
	else:
		_begin_boss_fight()

func _begin_boss_fight() -> void:
	phase = Phase.BATTLE
	_hunger_t = 0.0
	_usurp_t = 10.0
	sfx.set_bgm_mood("final" if String(spec.get("base_id", "")) == "sovereign" else "battle")
	if String(spec.get("base_id", "")) == "sovereign" and _curse_id != "":
		_curse_id = ""
		_curse_pending.clear()
		hud.banner("簒奪者が呪いを食った。代わりに飢えが増す", Color(0.85, 0.6, 1.0))
		if boss:
			boss.hunger_stacks = 2
	player.travel_mode = false  # the arena disc takes over (v18)
	player.gate_open = false
	player.reset_hp()
	player_hits = 0
	hud.set_boss_bar_visible(true)
	hud.set_player_hp(player.hp, player.max_hp)
	_refresh_condition_hud(false)
	hud.banner("%s が現れた！" % spec["name"], Color(1.0, 0.6, 0.3))
	sfx.play("enrage", -3.0)
	# Entrance spectacle (v8, moved to the real start in v18): the
	# colossus lands -- dust and debris burst outward, a shock ring
	# rolls across the paving, the attribute light flares.
	_burst(_burst_dust, boss.position + Vector3(0, 0.6, 0))
	_burst(_burst_debris, boss.position + Vector3(0, 0.6, 0))
	_spawn_ring(boss.position, Color(0.8, 0.75, 0.7), 5.5, 0.6)
	_flash_skill_light(boss.position + Vector3(0, 2.0, 0), 4.5)
	_add_shake(0.25)
	boss.activate(player)
	# Volt's arena is rain-slick: a standing pool waits to conduct
	# his own lightning back into him (his rank III condition).
	if String(spec.get("base_id", "")) == "volt":
		_wet_respawn = 1.2

# ---------------------------------------------------------------- road section
## v18: the road is a traversable ruin corridor, not arena waves.
## Encounters wait at trigger lines (MeshKit.ROAD_TRIGGER_Z) and
## emerge from the alcoves / gate front as the hero advances. Each
## cleared encounter snuffs one seal on the boss gate; clearing all
## three slides the doors open, and crossing the threshold into the
## arena starts the boss fight. Rushing past an encounter is legal
## -- the mobs pursue down the corridor and the sealed gate corners
## the hero with them -- so there is no soft-lock and no waiting.

func _start_road() -> void:
	phase = Phase.ROAD
	_road_waves = EnemyData.road_waves(current_enemy_id)
	_wave_index = 0
	_road_spawned = [false, false, false]
	_road_alive = [0, 0, 0]
	_road_cleared = 0
	player.travel_mode = true
	player.gate_open = false
	hud.set_boss_bar_visible(false)
	_refresh_road_hud()
	hud.banner("遺跡を進め — ボス門の封印を消せ")
	sfx.play("zap", -10.0, 0.7)

## The road panel: boss portrait + encounter pips + the rank I
## condition icons (the rehearsal read at a glance, v13).
func _refresh_road_hud() -> void:
	var st := _condition_state()
	st["mode"] = "road"
	st["variations"] = [st["variations"][0]] if not st["variations"].is_empty() else []
	st["road_done"] = _road_cleared
	st["road_total"] = _road_waves.size()
	hud.set_condition_state(st)

## Per-frame road logic: trigger encounters by progress, and start
## the boss fight when the hero crosses the open gate.
func _update_road() -> void:
	for i in _road_waves.size():
		if not bool(_road_spawned[i]) and player.global_position.z <= MeshKit.ROAD_TRIGGER_Z[i]:
			_spawn_encounter(i)
	if _road_gate_open and player.global_position.z <= MeshKit.ROAD_ENTRY_Z:
		hud.banner("道中突破！")
		_begin_boss_fight()

func _spawn_encounter(i: int) -> void:
	_road_spawned[i] = true
	_wave_index = i + 1
	var wave: Array = _road_waves[i]
	var n := wave.size()
	_road_alive[i] = n
	# Spawn posts: a lone mob steps from an alcove, a pair flanks
	# the causeway, the gate guard holds the centre of the road.
	var posts: Array = []
	match n:
		1:
			posts = [Vector3(-4.6 if i == 0 else 0.0, 0.1, MeshKit.ROAD_SPAWN_Z[i])]
		2:
			posts = [Vector3(-4.5, 0.1, MeshKit.ROAD_SPAWN_Z[i]),
				Vector3(4.5, 0.1, MeshKit.ROAD_SPAWN_Z[i] - 1.2)]
		_:
			for k in n:
				posts.append(Vector3((float(k) - float(n - 1) * 0.5) * 3.6, 0.1,
					MeshKit.ROAD_SPAWN_Z[i] - float(k % 2) * 1.4))
	for k in n:
		var parts: Dictionary = wave[k]
		var mob := Mob.new()
		mob.spec = EnemyData.mob_spec(parts["frame"], parts["core"], parts["pattern"])
		mob.travel_mode = true
		mob.position = posts[k]
		mob.set_meta("road_encounter", i)
		add_child(mob)
		mob.look_at(Vector3(player.global_position.x, 0.1, player.global_position.z), Vector3.UP)
		mob.died.connect(_on_mob_died)
		mob.cast_fired.connect(_on_mob_cast_fired)
		mob.melee_struck.connect(_on_mob_melee_struck)
		mob.charge_stopped.connect(_on_mob_charge_stopped)
		mob.activate(player)
		_mobs.append(mob)
		# Spawn cue: a ring and a light flash in the mob's attribute
		# colour, so the emergence registers at the corridor's edge.
		_spawn_ring(mob.position, mob.spec["light_color"], 2.4, 0.45)
		_flash_skill_light(mob.position + Vector3(0, 1.2, 0), 2.5)
	sfx.play("zap", -12.0, 0.8)
	hud.banner("道中 遭遇 %d / %d" % [i + 1, _road_waves.size()])

## Legacy alias: older callers/tests spawn by wave index.
func _spawn_wave(i: int) -> void:
	if i >= 0 and i < _road_waves.size() and not bool(_road_spawned[i]):
		_spawn_encounter(i)

func _on_mob_died(mob: Mob) -> void:
	_mobs.erase(mob)
	sfx.play("die", -6.0, 1.4)
	# v18 death weight: the core bursts in its attribute colour.
	_burst(_burst_sparks, mob.global_position + Vector3(0, 1.1, 0))
	_spawn_ring(mob.global_position, mob.spec["light_color"], 2.6, 0.4)
	if phase != Phase.ROAD:
		return
	var enc := int(mob.get_meta("road_encounter", -1))
	if enc >= 0 and enc < _road_alive.size():
		_road_alive[enc] = maxi(0, int(_road_alive[enc]) - 1)
		if int(_road_alive[enc]) == 0 and bool(_road_spawned[enc]):
			_road_cleared += 1
			_snuff_gate_seal(_road_cleared - 1)
			_refresh_road_hud()
			if _road_cleared >= _road_waves.size():
				_open_boss_gate()
			else:
				hud.banner("封印が消えた %d / %d — 先へ進め" % [_road_cleared, _road_waves.size()])

func _snuff_gate_seal(i: int) -> void:
	if i < 0 or i >= _gate_seal_mats.size():
		return
	var m := _gate_seal_mats[i] as StandardMaterial3D
	m.albedo_color = Color(0.16, 0.17, 0.22)
	m.emission = Color(0.16, 0.17, 0.22)
	m.emission_energy_multiplier = 0.15
	_spawn_ring(Vector3((float(i) - 1.0) * 1.7, 0.2, MeshKit.ROAD_GATE_Z + 1.6), _accent, 3.0, 0.5)
	sfx.play("counter", -6.0, 0.8)

func _open_boss_gate() -> void:
	if _road_gate_open:
		return
	_road_gate_open = true
	player.gate_open = true
	hud.banner("ボス門が開いた！")
	sfx.play("enrage", -5.0, 0.7)
	_add_shake(0.3)
	_spawn_ring(Vector3(0, 0.2, MeshKit.ROAD_GATE_Z + 1.0), _accent, 6.0, 0.65)
	_burst(_burst_dust, Vector3(0, 1.2, MeshKit.ROAD_GATE_Z + 0.6))
	_flash_skill_light(Vector3(0, 2.6, MeshKit.ROAD_GATE_Z + 1.0), 5.0)
	for i in _gate_doors.size():
		var door := _gate_doors[i] as Node3D
		if not is_instance_valid(door):
			continue
		var target_x := -4.85 if i == 0 else 4.85
		var tw := create_tween()
		tw.tween_property(door, "position:x", target_x, 1.15) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)

func _on_mob_cast_fired(center: Vector3, radius: float, tag: String, damage: float) -> void:
	if phase != Phase.ROAD:
		return
	sfx.play("thunder" if tag == "strike" else "pillar", -6.0)
	var to: Vector3 = player.global_position - center
	to.y = 0.0
	if to.length() > radius + AREA_MARGIN:
		return
	if player.is_invincible() or player.msec_since_dodge_start() <= JUST_WINDOW_MSEC:
		_present_just("JUST! その調子だ")
	else:
		player.take_damage(damage, center)

func _on_mob_melee_struck(mob: Mob, _at: Vector3) -> void:
	if phase != Phase.ROAD:
		return
	# Feedback only: the mob itself applies damage on a clean hit.
	if player.global_position.distance_to(mob.global_position) > float(mob.spec["melee_range"]) + 1.2:
		return
	if player.is_invincible() or player.msec_since_dodge_start() <= JUST_WINDOW_MSEC:
		_present_just("JUST! かわした")

func _on_mob_charge_stopped(_mob: Mob) -> void:
	if phase != Phase.ROAD:
		return
	sfx.play("counter", -2.0)
	_add_shake(0.2)
	if not _counter_taught:
		_counter_taught = true
		hud.banner("突進を止めた！ ボスにも通用する")

# ---------------------------------------------------------------- condition events

## Fill every matching layer across ALL variations (one just dodge
## can feed several ranks at once); returns true if any advanced.
func _advance_layers(source: String) -> bool:
	var advanced := false
	for v in variations:
		for l in v["layers"]:
			if l["source"] == source and int(l["count"]) < int(l["needed"]):
				l["count"] = int(l["count"]) + 1
				counter_count += 1
				advanced = true
	if advanced:
		_refresh_condition_hud(true)
		_check_steal_ready()
	return advanced

## The core exposes when the rank I variation's components are met
## (proposal ch.10) -- exposure is also rank III's stage.
func _check_steal_ready() -> void:
	if steal_ready or variations.is_empty():
		return
	if not _components_met(variations[0]):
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
	if tag == "pillar" or tag == "strike":
		# The impact burns itself into the paving and throws a
		# ring of debris and dust across the stone.
		_spawn_scorch(center, radius * 0.95)
		_spawn_ring(center, _accent, radius + 0.6, 0.45)
		_burst(_burst_debris, center + Vector3(0, 0.4, 0))
		_burst(_burst_dust, center + Vector3(0, 0.4, 0))
	if tag == "strike" and _wet_zone != null and is_instance_valid(_wet_zone):
		# Volt III, staged: his bolt lands in the rain pool while he
		# stands in it -- the water conducts it straight back.
		var bd := Vector2(boss.global_position.x - _wet_center.x,
			boss.global_position.z - _wet_center.z).length()
		var sd := Vector2(center.x - _wet_center.x, center.z - _wet_center.z).length()
		if bd <= 3.4 and sd <= 3.6:
			_clear_wet_zone()
			_wet_respawn = 6.0
			boss.electrocute()
	var to: Vector3 = player.global_position - center
	to.y = 0.0
	var inside := to.length() <= radius + AREA_MARGIN
	if not inside:
		return
	if player.is_invincible() or player.msec_since_dodge_start() <= JUST_WINDOW_MSEC:
		# Just dodge through the area skill: progress the steal
		# condition. The JUST display carries the count only --
		# which condition it fed is the icon panel's job (v13).
		var jtext := "JUST!"
		if _advance_layers(tag) and not steal_ready:
			for l in layers:
				if l["source"] == tag:
					jtext = "JUST! %d / %d" % [int(l["count"]), int(l["needed"])]
					break
		_present_just(jtext)
	else:
		player.take_damage(boss.get_area_damage(), center)

func _on_boss_melee_struck(at: Vector3) -> void:
	if phase != Phase.BATTLE:
		return
	# A melee swing dodged at the last moment also reads as a just dodge.
	var dist := player.global_position.distance_to(boss.global_position)
	if dist > boss.get_melee_range() + 1.4:
		return
	if player.is_invincible() or player.msec_since_dodge_start() <= JUST_WINDOW_MSEC:
		if _advance_layers("melee"):
			_present_just("JUST! 振り下ろしをかわした！" if not steal_ready else "JUST!")

## A reflected rubble hit Gravia: her signature condition layer.
func _on_rubble_reflected() -> void:
	if phase != Phase.BATTLE:
		return
	sfx.play("counter", -1.0)
	_add_shake(0.3)
	_time_warp(0.3, 200)
	_burst(_burst_sparks, boss.global_position + Vector3(0, 2.0, 0))
	_spawn_ring(boss.global_position, Color(0.78, 0.5, 1.0), 3.4, 0.4)
	if _advance_layers("rubble") and not steal_ready:
		for l in layers:
			if l["source"] == "rubble":
				hud.banner("弾き返した！ %d / %d" % [int(l["count"]), int(l["needed"])])
				break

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
	_spawn_ring(boss.global_position, Color(0.45, 0.95, 1.0), 3.2, 0.4)
	if _advance_layers("charge") and not steal_ready:
		hud.banner("突進を止めた！")

# ---------------------------------------------------------------- STEP5 trackers

## Every landed hit reports its context. Airborne hits feed the
## air components: on Ignis they count only while his core is
## exposed; on Gravia they count toward knocking her down.
func _on_boss_hit_registered(airborne: bool) -> void:
	if phase != Phase.BATTLE or not airborne:
		return
	var changed := false
	for v in variations:
		if String(v["air_kind"]) == "exposed" and steal_ready:
			if int(v["air_count"]) < int(v["air_needed"]):
				v["air_count"] = int(v["air_count"]) + 1
				changed = true
		elif String(v["air_kind"]) == "float":
			if int(v["air_count"]) < int(v["air_needed"]):
				v["air_count"] = int(v["air_count"]) + 1
				changed = true
	if changed:
		_refresh_condition_hud(true)
		_check_steal_ready()

## A part core crossed under 35% HP (v11): the warning pulse --
## sound + a named banner, once per part per fight.
func _on_boss_part_near_break(part_id: String) -> void:
	if phase != Phase.BATTLE:
		return
	sfx.play("warn", -2.0)
	for p in spec.get("parts", []):
		if String(p["id"]) == part_id:
			hud.banner("%sが限界に近い！ あと少しだ" % String(p["label"]), Color(1.0, 0.55, 0.3))
			break

func _on_boss_part_broken(part_id: String) -> void:
	if phase != Phase.BATTLE:
		return
	sfx.play("part_break", -1.0)
	sfx.play("counter", -3.0, 0.7)
	_add_shake(0.3)
	for v in variations:
		if int(v["parts_needed"]) > 0:
			v["parts_broken"] = mini(int(v["parts_broken"]) + 1, int(v["parts_needed"]))
	var label := part_id
	for p in spec.get("parts", []):
		if String(p["id"]) == part_id:
			label = String(p["label"])
			break
	hud.banner("%sを破壊した！" % label, Color(1.0, 0.8, 0.4))
	_refresh_condition_hud(true)
	_check_steal_ready()

func _on_boss_toppled() -> void:
	if phase != Phase.BATTLE:
		return
	sfx.play("counter", -1.0, 0.6)
	_add_shake(0.4)
	for v in variations:
		if bool(v["needs_downed"]):
			v["downed_done"] = true
	hud.banner("落下させた！ 今が好機だ", Color(0.85, 0.6, 1.0))
	_refresh_condition_hud(true)
	_check_steal_ready()

func _on_boss_electrocuted() -> void:
	if phase != Phase.BATTLE:
		return
	sfx.play("thunder", -1.0, 0.7)
	_add_shake(0.4)
	_burst(_burst_sparks, boss.global_position + Vector3(0, 1.6, 0))
	hud.banner("感電した！ その状態でとどめを刺せ！", Color(0.55, 0.95, 1.0))
	_refresh_condition_hud(false)

func _on_gravity_flip_started() -> void:
	player.gravity_flip = true
	if phase == Phase.BATTLE:
		hud.banner("重力反転！ 天井が床になる", Color(0.85, 0.6, 1.0))
		sfx.play("zap", -3.0, 0.5)

func _on_gravity_flip_ended() -> void:
	player.gravity_flip = false

# ---------------------------------------------------------------- wet ground (Volt III)

func _clear_wet_zone() -> void:
	if _wet_zone != null and is_instance_valid(_wet_zone):
		_wet_zone.queue_free()
	_wet_zone = null
	_wet_timer = 0.0
	_wet_respawn = 0.0

## A rain pool appears somewhere fightable. Public: the condition
## is staged through this in verification, exactly as in play.
func _spawn_wet_zone(at: Vector3) -> void:
	_clear_wet_zone()
	_wet_center = Vector3(at.x, 0.0, at.z)
	var node := Node3D.new()
	var disc := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 2.6
	cm.bottom_radius = 2.6
	cm.height = 0.03
	disc.mesh = cm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.35, 0.55, 0.75)
	m.metallic = 0.85
	m.roughness = 0.08
	disc.material_override = m
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(disc)
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 2.45
	tm.outer_radius = 2.6
	tm.rings = 40
	tm.ring_segments = 6
	rim.mesh = tm
	rim.scale.y = 0.1
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.albedo_color = Color(0.6, 0.85, 1.0, 0.5)
	rim.material_override = rmat
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rim.position.y = 0.03
	node.add_child(rim)
	add_child(node)
	node.global_position = _wet_center + Vector3(0, 0.09, 0)
	_wet_zone = node
	_wet_timer = 11.0

func _update_wet_zone(delta: float) -> void:
	if phase != Phase.BATTLE or String(spec.get("base_id", "")) != "volt":
		return
	if _wet_zone != null and is_instance_valid(_wet_zone):
		_wet_timer -= delta
		if _wet_timer <= 0.0:
			_clear_wet_zone()
			_wet_respawn = 2.5
	elif _wet_respawn > 0.0:
		_wet_respawn -= delta
		if _wet_respawn <= 0.0 and boss != null and boss.hp > 0.0:
			var ang := randf() * TAU
			var at := boss.global_position + Vector3(cos(ang), 0, sin(ang)) * randf_range(2.0, 5.0)
			at = MeshKit.clamp_to_radius(at, Vector3.ZERO, 12.5)
			_spawn_wet_zone(at)

# ---------------------------------------------------------------- outcomes

func _progress_summary() -> String:
	var parts := PackedStringArray()
	for l in layers:
		parts.append("%s %d/%d" % [l["text"], int(l["count"]), int(l["needed"])])
	return "、".join(parts)

func _on_boss_died() -> void:
	sfx.play("die", -1.0)
	_add_shake(0.45)
	boss.set_condition_display([], null, false)
	# Death spectacle (v8): a double shockwave, debris and dust at
	# the falling colossus, and a hard flash of its own light.
	_spawn_ring(boss.global_position, _accent, 6.0, 0.6)
	_spawn_ring(boss.global_position, Color(0.9, 0.88, 0.85), 3.6, 0.45)
	_burst(_burst_debris, boss.global_position + Vector3(0, 1.4, 0))
	_burst(_burst_dust, boss.global_position + Vector3(0, 0.8, 0))
	_flash_skill_light(boss.global_position + Vector3(0, 2.0, 0), 6.5)
	var last := run_stage >= RUN_STAGES - 1
	var base := String(spec.get("base_id", current_enemy_id))
	if not fought.has(base):
		fought.append(base)
	if not fought_ids.has(current_enemy_id):
		fought_ids.append(current_enemy_id)
	if _usurped_skill != "" and not player.is_equipped(_usurped_skill):
		player.equip_skill(_usurped_skill)
	_usurped_skill = ""
	# The killing moment decides (proposal ch.03): the highest rank
	# whose condition bundle is fulfilled RIGHT NOW is granted --
	# and only that one. The context is captured before anything
	# else touches the corpse.
	var ctx := {
		"airborne_kill": player.is_airborne(),
		"electrocuted": boss.is_electrocuted(),
		"flipped": boss.is_flipped(),
		"exposed": steal_ready,
	}
	player.gravity_flip = false
	var granted: Dictionary = {}
	for v in variations:
		if _variation_met(v, ctx):
			if granted.is_empty() or int(v["rank"]) > int(granted["rank"]):
				granted = v
	_codex_record_enemy(spec, "defeated", granted)
	if not granted.is_empty():
		phase = Phase.WON
		player.unlock_skill(granted["skill_id"])
		_codex_record_skill(granted["skill_id"], granted["skill_name"], true)
		var others := PackedStringArray()
		var rows: Array = []
		var unmet_rows: Array = []
		rows.append({"skill_id": String(granted["skill_id"]), "boss_id": "",
			"outcome": "stolen", "met": true, "unmet": []})
		for v in variations:
			if v["skill_id"] == granted["skill_id"]:
				continue
			var vmet := _variation_met(v, ctx)
			var vunmet: Array = [] if vmet else _variation_unmet_components(v, ctx)
			rows.append({"skill_id": String(v["skill_id"]), "boss_id": "",
				"outcome": "", "met": vmet, "unmet": vunmet})
			unmet_rows.append({"skill_id": String(v["skill_id"]), "met": vmet, "unmet": vunmet})
			if vmet:
				others.append("・ランク%s %s も条件を満たしていたが、最上位優先で今回は奪えない" % [EnemyData.rank_label(int(v["rank"])), v["skill_name"]])
			else:
				others.append("・ランク%s %s：%s" % [EnemyData.rank_label(int(v["rank"])), v["skill_name"], _variation_unmet_reason(v, ctx)])
		run_results.append({"name": spec["name"], "skill_name": granted["skill_name"],
			"outcome": "stolen", "boss_id": String(spec.get("base_id", "")),
			"skill_id": String(granted["skill_id"]), "unmet_rows": unmet_rows,
			"reason": "他バリエーション：%s" % "／".join(others) if not others.is_empty() else ""})
		_start_steal_fx(boss.core_world_position())
		sfx.play("steal", -1.0)
		if _curse_id != "":
			_curse_id = ""
			_curse_pending.clear()
			hud.banner("解呪！ 奪った技が呪いを食った", Color(0.6, 1.0, 0.8))
		hud.banner("スキル奪取！", Color(0.5, 1.0, 0.6))
		_spawn_dummy()
		_refresh_equip_display()
		var text := "スキル奪取成功！\n\n%s（ランク%s）を奪った。\n" % [granted["skill_name"], EnemyData.rank_label(int(granted["rank"]))]
		if not player.is_equipped(granted["skill_id"]):
			# Slots were full: the skill waits in 所持, flagged 新着
			# until the next build screen (v12, proposal ch.08).
			text += "装備枠が満杯のため所持に入った。次のマップのビルド画面で付け替えできる（新着）。\n"
		if not others.is_empty():
			text += "\n他のバリエーション：\n%s\n" % "\n".join(others)
		if last:
			text += "\n全ての戦いを終えた！ 周回の結果を見よう。"
		else:
			text += "練習用ゴーレムで試すか、次の戦いへ進もう。"
		hud.show_result({"kind": "won", "headline_skill": String(granted["skill_id"]),
			"rows": rows, "detail": text}, true, true, "周回の結果へ" if last else "次の戦いへ")
	else:
		phase = Phase.MISSED
		boss.extinguish_core()  # the unclaimed core shatters dark
		# v21 wild gimmick: you failed to steal the skill, so the
		# boss's HABIT steals into you instead. The curse periodically
		# erupts at your feet -- telegraphed, dodgeable, and usable:
		# lure enemies into your own curse burst. Stealing the next
		# boss's skill cleanses it.
		_curse_id = String(spec.get("core_id", "flame"))
		_curse_t = 4.0
		_curse_pending.clear()
		player.input_enabled = false
		var reasons := PackedStringArray()
		var mrows: Array = []
		var munmet_rows: Array = []
		for v in variations:
			reasons.append("ランク%s %s：%s" % [EnemyData.rank_label(int(v["rank"])), v["skill_name"], _variation_unmet_reason(v, ctx)])
			var vunmet := _variation_unmet_components(v, ctx)
			mrows.append({"skill_id": String(v["skill_id"]), "boss_id": "",
				"outcome": "missed", "met": false, "unmet": vunmet})
			munmet_rows.append({"skill_id": String(v["skill_id"]), "met": false, "unmet": vunmet})
		run_results.append({"name": spec["name"], "skill_name": spec["skill_name"],
			"outcome": "missed", "boss_id": String(spec.get("base_id", "")),
			"skill_id": String(spec.get("skill_id", "")), "unmet_rows": munmet_rows,
			"reason": "どのバリエーションも未達（%s）" % "／".join(reasons)})
		var text := "取り逃がし…\n\nどのバリエーションの条件も満たさないまま倒したため、技は全て失われた。\n%s\nアーケード式：この周回では二度と奪えない。\n代わりにボスの癖が呪いとして憑いた：足元で周期的に爆発する（予告あり・回避可・敵を巻き込める）。次の奪取成功で解呪。\n" % "\n".join(reasons)
		if last:
			text += "\n全ての戦いを終えた。周回の結果を見よう。"
		else:
			text += "次の戦いへ進むことはできる。"
		hud.show_result({"kind": "missed", "headline_skill": "",
			"rows": mrows, "detail": text}, false, true, "周回の結果へ" if last else "次の戦いへ")

func _on_player_died() -> void:
	if phase == Phase.WON:
		return
	phase = Phase.DEAD
	player.input_enabled = false
	# v13: the death panel shows how far the focused hunt got, as
	# the same icon + pips; the sentences sit behind 詳細.
	var rows: Array = []
	if not variations.is_empty():
		var v := _focused_variation()
		rows.append({"skill_id": String(v["skill_id"]), "boss_id": "",
			"outcome": "", "met": false,
			"unmet": IconKit.components_of(v, player_hits)})
	hud.show_result({"kind": "dead", "headline_skill": "", "rows": rows,
		"detail": "倒れてしまった…\n\n条件の進捗は %s だった。\n周回は没収されない（アーケード式なのは技だけ）。\n%sのいるステージ頭から再挑戦できる。" % [_progress_summary(), spec["name"]]},
		false, false, "次の戦いへ", true)

## Run summary (proposal ch.05): what was stolen, what was missed
## and why, and which roads were never taken — nothing is lost
## silently. The codex keeps the record beyond this run.
func _show_run_summary() -> void:
	phase = Phase.RUN_END
	hud.set_combat_hud_visible(false)
	hud.hide_map()
	player.input_enabled = false
	var lines := PackedStringArray()
	lines.append("周回結果 — %d戦を終えた" % run_results.size())
	var stolen_n := run_results.filter(func(r: Dictionary) -> bool: return r["outcome"] == "stolen").size()
	if stolen_n >= 5:
		lines.append("結末：終核は砕け、奪った技は全て主人公のものになった。嵐は止んだ。")
	elif stolen_n >= 3:
		lines.append("結末：終核は砕けた。取り逃がした技の残響だけが、遺跡に残る。")
	else:
		lines.append("結末：終核は砕けたが、主人公の手は軽い。次の狩猟で取り返せ。")
	lines.append("")
	var stolen_lines := PackedStringArray()
	var missed_lines := PackedStringArray()
	for r in run_results:
		if r["outcome"] == "stolen":
			stolen_lines.append("・%s（%s）" % [r["skill_name"], r["name"]])
		else:
			missed_lines.append("・%s（%s）" % [r["skill_name"], r["name"]])
			missed_lines.append("　理由：%s" % r["reason"])
	lines.append("奪った技（%d）" % stolen_lines.size())
	if stolen_lines.is_empty():
		lines.append("・なし")
	else:
		lines.append_array(stolen_lines)
	lines.append("")
	lines.append("取り逃がした技（%d）" % run_results.filter(func(r: Dictionary) -> bool: return r["outcome"] == "missed").size())
	if missed_lines.is_empty():
		lines.append("・なし")
	else:
		lines.append_array(missed_lines)
	var untaken := PackedStringArray()
	for base in EnemyData.CODEX_BOSSES:
		if not fought.has(base):
			var sp := EnemyData.enemy_spec(base)
			untaken.append("・%s（%s／%s）" % [sp["skill_name"], sp["name"], sp["place"]])
	if not untaken.is_empty():
		lines.append("")
		lines.append("行かなかった道")
		lines.append_array(untaken)
	var kinds := 0
	for sid in codex:
		if not String(sid).begins_with("_") and typeof(codex[sid]) == TYPE_DICTIONARY \
				and int(codex[sid].get("stolen", 0)) > 0:
			kinds += 1
	lines.append("")
	lines.append("図鑑に記録された技は通算 %d 種。次の周回は素の状態から始まる。" % kinds)
	# v13: the summary is icon rows -- boss portrait, stolen skill,
	# outcome icon, and (for a miss) the first unmet components.
	# The full account stays behind the 詳細 toggle.
	var rows: Array = []
	var n_stolen := 0
	var n_missed := 0
	for r in run_results:
		if r["outcome"] == "stolen":
			n_stolen += 1
		else:
			n_missed += 1
		var unmet: Array = []
		if r["outcome"] == "missed":
			for ur in r.get("unmet_rows", []):
				if not ur.get("unmet", []).is_empty():
					unmet = ur["unmet"]
					break
		rows.append({"skill_id": String(r.get("skill_id", "")),
			"boss_id": String(r.get("boss_id", "")), "outcome": String(r["outcome"]),
			"met": r["outcome"] == "stolen", "unmet": unmet})
	for base in EnemyData.CODEX_BOSSES:
		if not fought.has(base):
			var sp := EnemyData.enemy_spec(base)
			rows.append({"skill_id": String(sp["skill_id"]), "boss_id": base,
				"outcome": "", "met": false, "unmet": []})
	hud.show_result({"kind": "summary", "headline_skill": "", "rows": rows,
		"counts": {"stolen": n_stolen, "missed": n_missed, "codex": kinds},
		"detail": "\n".join(lines)}, false, false)

func _spawn_dummy() -> void:
	if not _dummy:
		_dummy = PracticeDummy.new()
		_dummy.position = Vector3(5, 0, 2)
		add_child(_dummy)
	_dummy.visible = true
	_dummy.add_to_group("hostile")


# ---------------------------------------------------------------- v22 settings / pause / pressure / usurp
func _load_settings() -> void:
	if FileAccess.file_exists("user://stealbound_settings.json"):
		var f := FileAccess.open("user://stealbound_settings.json", FileAccess.READ)
		if f:
			var parsed = JSON.parse_string(f.get_as_text())
			if typeof(parsed) == TYPE_DICTIONARY:
				for k in _settings:
					if parsed.has(k):
						_settings[k] = parsed[k]
	guide_level = int(_settings["guide"])
	_apply_settings()

func _apply_settings() -> void:
	var bgm_idx := AudioServer.get_bus_index("BGM")
	var sfx_idx := AudioServer.get_bus_index("SFX")
	if bgm_idx >= 0:
		AudioServer.set_bus_volume_db(bgm_idx, linear_to_db(maxf(0.001, float(_settings["bgm"]))))
	if sfx_idx >= 0:
		AudioServer.set_bus_volume_db(sfx_idx, linear_to_db(maxf(0.001, float(_settings["sfx"]))))
	_apply_guide_level()

func _on_settings_changed(bgm: float, sfxv: float, guide: int) -> void:
	_settings = {"bgm": bgm, "sfx": sfxv, "guide": guide}
	guide_level = guide
	_apply_settings()
	var f := FileAccess.open("user://stealbound_settings.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_settings))

func _toggle_pause() -> void:
	_paused_game = not _paused_game
	get_tree().paused = _paused_game
	if _paused_game:
		hud.show_pause(float(_settings["bgm"]), float(_settings["sfx"]), guide_level)
	else:
		hud.hide_pause()

## Anti-wait pressure: if the player stops damaging the boss, the
## core hungers -- the boss moves faster and casts more often.
## Waiting for condition supply is no longer free; attacking (the
## pleasurable verb) is what keeps the fight fair.
func _update_hunger(delta: float) -> void:
	if phase != Phase.BATTLE or boss == null or boss.hp <= 0.0:
		return
	_hunger_t += delta
	var stacks := clampi(int((_hunger_t - 10.0) / 6.0) + 1, 0, 3) if _hunger_t > 10.0 else 0
	if stacks > boss.hunger_stacks:
		boss.hunger_stacks = stacks
		hud.banner("核が飢えている… 攻め続けろ", Color(1.0, 0.65, 0.35))
		sfx.play("warn", -4.0)

## The sovereign steals back: periodically an equipped skill is
## ripped out of the build for 12 seconds (owned, not lost). The
## build you assembled is the boss's weapon rack.
func _update_usurp(delta: float) -> void:
	if _usurped_skill != "":
		_usurp_return_t -= delta
		if _usurp_return_t <= 0.0:
			if player.equip_skill(_usurped_skill):
				hud.banner("技が戻った：%s" % EnemyData.SKILLS[_usurped_skill]["name"], Color(0.6, 1.0, 0.8))
				_refresh_equip_display()
			_usurped_skill = ""
	if phase != Phase.BATTLE or String(spec.get("base_id", "")) != "sovereign":
		return
	if boss == null or boss.hp <= 0.0 or player.equipped_ids.is_empty():
		return
	_usurp_t -= delta
	if _usurp_t > 0.0:
		return
	_usurp_t = 18.0
	var sid := String(player.equipped_ids[randi() % player.equipped_ids.size()])
	if player.unequip_skill(sid):
		_usurped_skill = sid
		_usurp_return_t = 12.0
		hud.banner("簒奪！ %s を奪い返された" % EnemyData.SKILLS[sid]["name"], Color(0.9, 0.55, 1.0))
		sfx.play("steal", -2.0, 0.6)
		_start_steal_fx(player.global_position + Vector3(0, 1.3, 0), false)
		_refresh_equip_display()

# ---------------------------------------------------------------- steal FX

## The key visual: light streams from the boss's core into the player.
func _start_steal_fx(from: Vector3, signature := true) -> void:
	_flash_skill_light(from, 6.0)
	_steal_from = from
	_steal_ignited = false
	_steal_t = 1.6
	_spawn_ring(from, _accent, 3.2, 0.5)
	_spawn_ring(from, _accent, 1.8, 0.8)
	if player:
		player.steal_reach()
		player._face_towards(from - player.global_position)
	if signature:
		# A breath of slow motion while the core empties into the
		# hero. Presentation only; the fight is already decided.
		_time_warp(0.35, 650)
	_build_steal_strands()
	# The 26 stream orbs are pooled (v9): nodes, the sphere mesh and
	# the (uniformly accented) material are shared and recycled;
	# only positions/control points are rolled per steal.
	if _orb_mesh == null:
		_orb_mesh = SphereMesh.new()
		_orb_mesh.radius = 0.14
		_orb_mesh.height = 0.18
		_orb_mat = StandardMaterial3D.new()
		_orb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_orb_mat.emission_enabled = true
		_orb_mat.emission_energy_multiplier = 3.5
	_orb_mat.albedo_color = _accent
	_orb_mat.emission = _accent
	for i in 42:
		var orb: MeshInstance3D
		if _orb_pool.is_empty():
			orb = MeshInstance3D.new()
			orb.mesh = _orb_mesh
			orb.material_override = _orb_mat
			add_child(orb)
		else:
			orb = _orb_pool.pop_back()
		orb.scale = Vector3.ONE
		orb.visible = true
		var start := from + Vector3(randf_range(-0.5, 0.5), randf_range(-0.5, 0.5), randf_range(-0.5, 0.5))
		orb.global_position = start
		_orbs.append({
			"node": orb, "t": -0.05 * i, "from": start,
			"ctrl": from + Vector3(randf_range(-2.5, 2.5), randf_range(1.0, 3.0), randf_range(-2.5, 2.5)),
		})

func _update_orbs(delta: float) -> void:
	_update_steal_beam()
	_update_steal_strands(delta)
	for i in range(_orbs.size() - 1, -1, -1):
		var e: Dictionary = _orbs[i]
		e["t"] = float(e["t"]) + delta / 0.85
		var t := float(e["t"])
		var n: MeshInstance3D = e["node"]
		if t >= 1.0:
			_burst(_burst_sparks, player.global_position + Vector3(0, 1.3, 0))
			if not _steal_ignited:
				# The first light arrives: the hero ignites in the
				# stolen attribute's colour (the key visual).
				_steal_ignited = true
				player.ignite(_accent)
				_spawn_ring(player.global_position, _accent, 2.8, 0.45)
				_flash_skill_light(player.global_position + Vector3(0, 1.4, 0), 4.0)
			n.visible = false
			_orb_pool.append(n)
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


# ---------------------------------------------------------------- v21 lock marker + steal strands

## Lock-on marker: a small attribute-coloured diamond ring riding
## the locked body or part. Part locks shrink and brighten so the
## player can tell body from part at a glance.
func _build_lock_marker() -> void:
	_lock_marker = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.30
	tm.outer_radius = 0.40
	tm.rings = 4
	tm.ring_segments = 4
	_lock_marker.mesh = tm
	_lock_marker_mat = StandardMaterial3D.new()
	_lock_marker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_lock_marker_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_lock_marker_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_lock_marker_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_lock_marker.material_override = _lock_marker_mat
	_lock_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lock_marker.visible = false
	_lock_marker.top_level = true
	add_child(_lock_marker)

func _update_lock_marker(delta: float) -> void:
	if _lock_marker == null or player == null:
		return
	var target := player.lock_target_node()
	if target == null:
		_lock_marker.visible = false
		return
	_lock_marker.visible = true
	var part := player.locked_part_id() != ""
	_lock_marker.global_position = player.lock_world_position() + Vector3(0, 0.15, 0)
	_lock_marker.rotation.y += delta * 2.6
	_lock_marker.rotation.x = PI * 0.5
	var pulse := 1.0 + 0.12 * sin(Time.get_ticks_msec() * 0.008)
	_lock_marker.scale = Vector3.ONE * pulse * (0.72 if part else 1.25)
	_lock_marker_mat.albedo_color = Color(_accent.r, _accent.g, _accent.b,
		0.95 if part else 0.65)

## Five undulating ribbons from the exposed core into the hero's
## chest -- the key visual's light flow, rebuilt every frame as
## camera-facing strips along sine-bent quadratic curves.
func _build_steal_strands() -> void:
	for mi in _steal_strands:
		(mi as MeshInstance3D).visible = false
	while _steal_strands.size() < 5:
		var mi := MeshInstance3D.new()
		mi.mesh = ImmediateMesh.new()
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.vertex_color_use_as_albedo = true
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.top_level = true
		add_child(mi)
		_steal_strands.append(mi)
	for mi in _steal_strands:
		(mi as MeshInstance3D).visible = true

func _update_steal_strands(delta: float) -> void:
	_steal_t = maxf(0.0, _steal_t - delta)
	if _steal_strands.is_empty() or player == null:
		return
	var active := _steal_t > 0.0 or not _orbs.is_empty()
	var to := player.global_position + Vector3(0, 1.32, 0)
	var now := Time.get_ticks_msec() * 0.001
	for idx in _steal_strands.size():
		var mi := _steal_strands[idx] as MeshInstance3D
		mi.visible = active
		if not active:
			continue
		var phase_off := TAU * float(idx) / float(_steal_strands.size())
		var ctrl := (_steal_from + to) * 0.5 + Vector3(
			sin(phase_off) * 1.15, 1.05 + 0.35 * cos(phase_off * 2.0),
			cos(phase_off) * 1.15)
		var im := mi.mesh as ImmediateMesh
		im.clear_surfaces()
		im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		var steps := 18
		for i in steps + 1:
			var t := float(i) / float(steps)
			var p: Vector3 = _steal_from.lerp(ctrl, t).lerp(ctrl.lerp(to, t), t)
			var wave := sin(t * 9.0 - now * 7.0 + phase_off) * 0.16 * sin(t * PI)
			p += Vector3(wave, wave * 0.6, wave * 0.8)
			var tangent: Vector3 = (ctrl - _steal_from).lerp(to - ctrl, t).normalized()
			var side := tangent.cross(Vector3.UP)
			if side.length() < 0.01:
				side = Vector3.RIGHT
			side = side.normalized()
			var width := 0.028 + 0.05 * sin(t * PI)
			var alpha := (0.12 + 0.42 * sin(t * PI)) * clampf(_steal_t, 0.0, 1.0)
			var col := Color(_accent.r, _accent.g, _accent.b, alpha)
			im.surface_set_color(col)
			im.surface_add_vertex(p - side * width)
			im.surface_set_color(col)
			im.surface_add_vertex(p + side * width)
		im.surface_end()
