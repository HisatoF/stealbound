extends Node
## Headless logic tests for the steal loop.
## Run: godot --headless --path . res://tests/test_main.tscn
## Drives the real Main scene: just-dodge counting (success and failure
## branches), steal success, steal miss, and player death.

var _passes := 0
var _failures := 0

func _check(cond: bool, name: String) -> void:
	if cond:
		_passes += 1
		print("PASS: ", name)
	else:
		_failures += 1
		print("FAIL: ", name)

func _ready() -> void:
	call_deferred("_run")

func _wait_frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _make_main() -> StealMain:
	var m := (load("res://scenes/main.tscn") as PackedScene).instantiate() as StealMain
	# Determinism: presentation slow-mo is wall-clock based and made
	# fixed physics-frame waits flaky under load. Tests run at 1.0.
	m.time_warp_enabled = false
	Engine.time_scale = 1.0
	add_child(m)
	return m

func _run() -> void:
	# --- Test 1: a run opens on the branch map ----------------------------
	var main0 := await _fresh_main()
	_check(main0.player != null, "player exists")
	_check(main0.phase == StealMain.Phase.MAP, "run starts on the branch map")
	_check(main0.current_options == ["ignis", "volt", "cinder_knight"], "stage 1 offers ignis, volt or the cinder knight mid-boss")
	_check(main0.boss == null, "no boss before a branch is chosen")
	_check(main0.counter_count == 0, "counter starts at 0")
	main0.choose_branch("volt")
	_check(main0.boss != null and main0.boss.enemy_id == "volt", "choosing a branch sets up its boss")
	_check(main0.phase == StealMain.Phase.INTRO, "branch choice moves to disclosure")
	main0.choose_branch("ignis")
	_check(main0.boss.enemy_id == "volt", "branch cannot be changed after choosing")
	main0.queue_free()
	await _wait_frames(3)

	# --- Test 2: 3 just dodges -> steal ready -> kill -> WON + skill ------
	var main := await _fresh_main()
	main.start_battle()
	_check(main.phase == StealMain.Phase.BATTLE, "battle starts")
	main.boss._skill_timer = 99999.0  # manual driving only
	for i in 3:
		await _wait_frames(80)  # let dodge cooldown expire (slow-mo stretches it)
		main.player.global_position = main.boss.global_position + Vector3(3, 0, 0)
		main.boss._begin_telegraph()
		main.player.try_dodge()
		main.boss._fire_skill()
		_check(main.counter_count == i + 1, "counter increments to %d" % (i + 1))
	_check(main.steal_ready, "steal ready after 3 just dodges")
	main.boss.take_damage(99999.0)
	_check(main.phase == StealMain.Phase.WON, "phase WON when killed with condition met")
	_check(main.player.has_skill, "player gained the skill")
	# Deterministic: clear motion timers directly instead of
	# waiting wall-clock frames (slow-mo stretches them under load).
	main.player._dodge_timer = 0.0
	main.player._skill_timer = 0.0
	main.player._skill_cooldown = 0.0
	main.player.try_skill()
	_check(main.player._skill_cooldown > 0.0, "stolen skill activates")
	main.queue_free()
	await _wait_frames(3)

	# --- Test 3: no dodge -> damage, no counter; kill -> MISSED -----------
	var main2 := await _fresh_main()
	main2.start_battle()
	main2.boss._skill_timer = 99999.0
	main2.player.global_position = main2.boss.global_position + Vector3(3, 0, 0)
	var hp_before := main2.player.hp
	main2.boss._begin_telegraph()
	main2.boss._fire_skill()
	_check(main2.counter_count == 0, "no counter without a dodge")
	_check(main2.player.hp < hp_before, "pillar damages a player who does not dodge")
	main2.boss.take_damage(99999.0)
	_check(main2.phase == StealMain.Phase.MISSED, "phase MISSED when killed without condition")
	_check(not main2.player.has_skill, "no skill on a miss")
	main2.queue_free()
	await _wait_frames(3)

	# --- Test 4: dodging outside the area does not count ------------------
	var main3 := await _fresh_main()
	main3.start_battle()
	main3.boss._skill_timer = 99999.0
	main3.player.global_position = main3.boss.global_position + Vector3(3, 0, 0)
	main3.boss._begin_telegraph()  # center locked on the player
	main3.player.global_position = main3.boss.global_position + Vector3(12, 0, 0)  # step out
	main3.player.try_dodge()
	main3.boss._fire_skill()
	_check(main3.counter_count == 0, "no counter when dodging outside the area")

	# --- Test 5: player death -> DEAD --------------------------------------
	await get_tree().create_timer(0.5).timeout  # let i-frames expire
	main3.player.take_damage(99999.0)
	_check(main3.phase == StealMain.Phase.DEAD, "phase DEAD on player death")
	main3.queue_free()
	await _wait_frames(3)

	# --- Test 6: 3-stage combo chains from a buffered press -----------------
	var main4 := await _fresh_main()
	main4.start_battle()
	main4.boss._skill_timer = 99999.0
	main4.player.global_position = main4.boss.global_position + Vector3(2.2, 0, 0)
	main4.player.try_attack()
	_check(main4.player._combo_stage == 1, "combo stage 1 starts on attack")
	_check(main4.player.motion_state() == "attack", "motion state is attack during a swing")
	main4.player.try_attack()  # buffered during stage 1
	await _wait_frames(32)
	_check(main4.player._combo_stage == 2, "buffered press chains into combo stage 2")
	await _wait_frames(80)
	_check(main4.player._combo_stage == 0, "combo ends after the last swing")
	main4.player.try_dodge()
	_check(main4.player.motion_state() == "dodge", "motion state is dodge while rolling")
	await _wait_frames(45)
	main4.queue_free()
	await _wait_frames(3)

	# --- Test 7: boss enrages at 50% HP --------------------------------------
	var main5 := await _fresh_main()
	main5.start_battle()
	main5.boss._skill_timer = 99999.0
	_check(not main5.boss.enraged, "boss not enraged at full HP")
	main5.boss.take_damage(Boss.MAX_HP * 0.4)
	_check(not main5.boss.enraged, "boss not enraged above 50 percent HP")
	main5.boss.take_damage(Boss.MAX_HP * 0.2)
	_check(main5.boss.enraged, "boss enraged at or below 50 percent HP")
	main5.queue_free()
	await _wait_frames(3)

	# --- Test 8: skill sequence fires a chain of pillars (phase 1: 2) --------
	var main6 := await _fresh_main()
	main6.start_battle()
	main6.boss._skill_timer = 99999.0
	var fires := [0]
	main6.boss.skill_fired.connect(func(_c: Vector3, _r: float, _t: String) -> void: fires[0] += 1)
	main6.boss._begin_skill_sequence()
	_check(main6.boss.motion_state() == "cast", "motion state is cast during the telegraph")
	var guard := 0
	while fires[0] < 2 and guard < 600:
		await _wait_frames(10)
		guard += 10
	_check(fires[0] == 2, "skill sequence fires 2 pillars in phase 1 (got %d)" % fires[0])
	main6.queue_free()
	await _wait_frames(3)

	# --- Test 9: boss melee windup motion + strike damage ---------------------
	var main7 := await _fresh_main()
	main7.start_battle()
	main7.boss._skill_timer = 99999.0
	main7.player.global_position = main7.boss.global_position + Vector3(2.5, 0, 0)
	var saw_windup := false
	for i in 40:
		await _wait_frames(3)
		if main7.boss.motion_state() == "melee_windup":
			saw_windup = true
			break
	_check(saw_windup, "boss shows melee_windup motion near the player")
	var hp7 := main7.player.hp
	await _wait_frames(45)
	_check(main7.player.hp < hp7, "melee strike damages the player after the windup")
	main7.queue_free()

	# ---- 9. factory: parts compose into distinct enemies
	var volt_spec := EnemyData.enemy_spec("volt")
	_check(volt_spec["core_id"] == "lightning", "volt uses the lightning core")
	_check(int(volt_spec["rank"]) == 2, "volt is rank II")
	_check((volt_spec["conditions"] as Array).size() == 1, "volt rank I has one condition layer (the charge counter)")
	_check(volt_spec["frame_id"] == EnemyData.enemy_spec("ignis")["frame_id"], "volt shares the colossus frame with ignis")
	_check(EnemyData.variations_for("ignis").size() == 4, "ignis offers four variations (proposal ch.03)")
	_check(EnemyData.variations_for("volt").size() == 3, "volt offers three variations")
	_check(EnemyData.variations_for("gravia").size() == 3, "gravia offers three variations")
	_check(EnemyData.enemy_spec("ignis_ii")["skill_id"] == "flame_dash", "every ignis encounter headlines its rank I skill")
	var combo := Boss.new()
	combo.spec = EnemyData.compose("knight", "flame", "siege", 1)
	add_child(combo)
	_check(combo.max_hp > 0.0, "arbitrary part combination builds a boss")
	combo.queue_free()

	# ---- 10. volt: rank I steal path (charge counter x3, proposal ch.06)
	var main8 := await _fresh_main()
	main8.debug_start_battle("volt", ["flame_dash"])
	_check(main8.boss.enemy_id == "volt", "debug jump sets up volt")
	main8.start_battle()
	main8.boss._skill_timer = 99999.0
	main8.boss._melee_cooldown = 99999.0
	main8.player.global_position = main8.boss.global_position + Vector3(3, 0.1, 0)
	main8.boss._begin_telegraph()
	main8.player.try_dodge()
	main8.boss._fire_skill()
	await _wait_frames(2)
	_check(not main8.steal_ready, "strikes alone do not complete volt's rank I (counter only)")
	_check(int(main8.variations[0]["layers"][0]["count"]) == 0, "a strike dodge does not feed the counter layer")
	await _counter_charge_once(main8)
	_check(main8.boss.motion_state() == "stagger", "a hit during the charge stops it (stagger)")
	await _counter_charge_once(main8)
	await _counter_charge_once(main8)
	_check(main8.steal_ready, "three counters expose the core: steal ready")
	main8.boss.take_damage(99999.0)
	_check(main8.phase == StealMain.Phase.WON, "volt killed while ready -> WON")
	_check(main8.player.has_skill and "lightning_lance" in main8.player.skill_ids, "lightning lance stolen (volt rank I)")
	main8.player.try_skill()
	_check(main8.player._skill_cooldown > 0.0, "lightning lance activates")
	main8.queue_free()

	# ---- 11. volt missed: killed without the counter -> lost
	var main9 := await _fresh_main()
	main9.debug_start_battle("volt", ["flame_dash"])
	main9.start_battle()
	main9.boss.take_damage(99999.0)
	_check(main9.phase == StealMain.Phase.MISSED, "volt killed without conditions -> MISSED")
	_check("lightning_lance" not in main9.player.skill_ids, "lightning lance is lost for the run")
	main9.queue_free()

	# ---- 12. ignis II: rank II = break BOTH arm cores (proposal ch.06)
	var main10 := await _fresh_main()
	main10.debug_start_battle("ignis_ii")
	_check(main10.boss.enemy_id == "ignis_ii", "debug jump sets up ignis II")
	main10.start_battle()
	main10.boss._skill_timer = 99999.0
	main10.boss._melee_cooldown = 99999.0
	main10.boss.set_process(false)  # freeze the pose: a geometry lab
	main10.boss.set_physics_process(false)
	# The right arm core, broken by real positioned player attacks:
	# stand nearer the part than the body's centre and swing.
	var hp_r0: float = main10.boss.part_hp("arm_r")
	for i in 12:
		if main10.boss.part_is_broken("arm_r"):
			break
		var pp: Vector3 = main10.boss.part_positions()["arm_r"]
		var away: Vector3 = pp - main10.boss.global_position
		away.y = 0.0
		main10.player.global_position = pp + away.normalized() * 1.1 + Vector3(0, 0.1, 0)
		main10.player._face_towards(main10.boss.global_position - main10.player.global_position)
		main10.player.try_attack()
		await _wait_frames(30)
	_check(main10.boss.part_hp("arm_r") < hp_r0, "positioned attacks damage the arm core, not the body")
	_check(main10.boss.part_is_broken("arm_r"), "right arm core breaks under focused attacks")
	_check(int(main10.variations[1]["parts_broken"]) == 1, "the break feeds the rank II variation")
	main10.boss.damage_part("arm_l", 9999.0)
	_check(main10.boss.part_is_broken("arm_l"), "left arm core breaks too")
	_check(not main10.steal_ready, "core exposure is rank I only: parts alone do not expose it")
	main10.boss.take_damage(99999.0)
	_check(main10.phase == StealMain.Phase.WON, "ignis II killed with both cores broken -> WON")
	_check("flame_dash_2" in main10.player.skill_ids, "rank II flame dash stolen via part breaks")
	_check("flame_dash" not in main10.player.skill_ids, "only ONE skill per fight: rank I is not also granted")
	main10.queue_free()

	# ---- 13. a full branching run: map -> 3 battles -> summary + codex
	var main11 := await _fresh_main()
	main11.start_battle()  # auto-picks the first branch (ignis)
	_check(main11.boss.enemy_id == "ignis", "run opens against ignis")
	main11.boss._skill_timer = 99999.0
	main11.boss._melee_cooldown = 99999.0
	for i in 3:
		await _just_dodge_once(main11)
	main11.boss.take_damage(99999.0)
	_check(main11.phase == StealMain.Phase.WON, "battle 1 won")
	main11.advance_run()
	_check(main11.phase == StealMain.Phase.MAP, "advance returns to the branch map")
	_check(main11.current_options == ["gravia", "storm_imp", "ignis_iii"], "stage 2 offers gravia, the storm imp or an ignis elite re-hunt")
	_check("flame_dash" in main11.player.skill_ids, "stolen skill carries into stage 2")
	main11.choose_branch("ignis")
	_check(main11.phase == StealMain.Phase.MAP, "a fought boss cannot be chosen again")
	main11.choose_branch("gravia")
	_check(main11.boss.enemy_id == "gravia", "stage 2 is gravia")
	main11.start_battle()
	main11.boss._skill_timer = 99999.0
	main11.boss._melee_cooldown = 99999.0
	for i in 3:
		await _reflect_once(main11)
	_check(main11.steal_ready, "three reflected rubbles expose gravia's core")
	main11.boss.take_damage(99999.0)
	_check(main11.phase == StealMain.Phase.WON, "battle 2 won")
	_check("gravity_orb" in main11.player.skill_ids, "gravity orb stolen")
	main11.advance_run()
	_check(main11.current_options == ["storm_imp", "volt", "ignis_iii"], "stage 3 still offers hunts, not a final")
	main11.choose_branch("volt")
	main11.start_battle()
	main11.boss._skill_timer = 99999.0
	main11.boss._melee_cooldown = 99999.0
	for i in 2:
		await _counter_charge_once(main11)
	_check(not main11.steal_ready, "two counters are not enough for volt rank I")
	await _counter_charge_once(main11)
	_check(main11.steal_ready, "the third counter completes volt rank I")
	main11.boss.take_damage(99999.0)
	_check(main11.phase == StealMain.Phase.WON, "battle 3 won")
	_check("lightning_lance" in main11.player.skill_ids, "the run's third steal is the lightning lance")
	main11.advance_run()
	main11.choose_branch("storm_imp")
	main11.start_battle()
	main11.boss._skill_timer = 99999.0
	main11.boss._melee_cooldown = 99999.0
	for i in 2:
		await _counter_charge_once(main11)
	main11.boss.take_damage(99999.0)
	_check("spark_hop" in main11.player.skill_ids, "battle 4 steal is the spark hop")
	main11.advance_run()
	main11.choose_branch("cinder_knight")
	main11.start_battle()
	main11.boss._skill_timer = 99999.0
	main11.boss._melee_cooldown = 99999.0
	main11.boss.take_damage(99999.0)
	_check(main11.phase == StealMain.Phase.MISSED, "battle 5 missed steal still advances the run")
	main11.advance_run()
	_check(main11.current_options == ["sovereign"], "sixth battle is the sovereign")
	main11.choose_branch("sovereign")
	main11.start_battle()
	main11.boss._skill_timer = 99999.0
	main11.boss._melee_cooldown = 99999.0
	main11.boss.take_damage(99999.0)
	main11.advance_run()
	_check(main11.phase == StealMain.Phase.RUN_END, "run ends on the summary")
	_check(main11.run_results.size() == 6, "summary records all six battles")
	_check(int(main11.codex["flame_dash"]["stolen"]) >= 1, "codex records the stolen flame dash")
	_check(int(main11.codex["gravity_orb"]["stolen"]) >= 1, "codex records the stolen gravity orb")
	main11.queue_free()
	await _wait_frames(3)

	# ---- 14. road sections (v18): a traversable ruin corridor, three
	# encounters at trigger lines, a sealed boss gate, then the arena.
	_check(EnemyData.road_waves("ignis").size() == 3, "ignis road has three encounters")
	_check(EnemyData.road_waves("volt").size() == 3, "volt road has three encounters")
	_check(EnemyData.road_waves("gravia").size() == 3, "gravia road has three encounters")
	var has_charger := false
	for w in EnemyData.road_waves("volt"):
		for parts in w:
			if parts["pattern"] == "charge":
				has_charger = true
	_check(has_charger, "volt road includes a charger (counter practice)")
	var mspec := EnemyData.mob_spec("imp", "lightning", "charge")
	_check(float(mspec["max_hp"]) > 0.0 and float(mspec["charge_speed"]) > 0.0, "mob spec composes from parts")
	_check(String(mspec["skill_id"]) == "", "mobs carry no steal skill yet (future expansion)")
	# Corridor bounds: the gate stops a closed road, the doorway
	# funnels an open one, mobs never enter the arena.
	_check(MeshKit.clamp_player_to_road(Vector3(0, 0, 10), false).z >= MeshKit.ROAD_CLOSED_MIN_Z - 0.01,
		"closed gate stops the player at its face")
	_check(absf(MeshKit.clamp_player_to_road(Vector3(6, 0, 19), true).x) <= 2.6,
		"open gate funnels the player through the doorway")
	_check(MeshKit.clamp_mob_to_road(Vector3(0, 0, 0)).z > MeshKit.ROAD_GATE_Z,
		"road mobs never enter the boss arena")
	for model in ["road_wall_a", "road_wall_b", "road_wall_c", "road_doorway", "road_pillar", "road_torch"]:
		_check(ResourceLoader.exists("res://models/%s.glb" % model),
			"SimpleDungeon prop converted: %s" % model)

	var main12 := await _make_main()
	await _wait_frames(3)
	main12.debug_start_battle("volt")  # volt, road enabled
	main12.start_battle()
	_check(main12.phase == StealMain.Phase.ROAD, "battle opens with the road section")
	_check(main12.player.global_position.z > 45.0, "hero starts at the road entrance")
	_check(main12.player.travel_mode, "hero clamps to the road corridor")
	_check(main12._mobs.is_empty(), "no encounter before the hero advances")
	_check(main12.boss.target == null, "boss waits sealed beyond the gate")
	_check(not main12._road_gate_open, "boss gate starts sealed")
	# Advance to the first trigger: the caster emerges from its alcove.
	main12.player.global_position = Vector3(0, 0.1, 45.0)
	main12._update_road()
	_check(main12._mobs.size() == 1, "first encounter triggers by progress")
	var caster: Mob = main12._mobs[0]
	_check(caster.travel_mode, "road mob clamps to the corridor")
	_check(caster.global_position.z < main12.player.global_position.z,
		"encounter waits ahead of the hero, not around the arena")
	main12.player.global_position = caster.global_position + Vector3(2.0, 0.1, 0)
	var hp_cast := main12.player.hp
	caster._begin_cast()
	caster._fire_cast()
	_check(main12.player.hp < hp_cast, "mob caster's mini strike damages the player")
	for mob in main12._mobs.duplicate():
		mob.take_damage(99999.0)
	_check(main12._road_cleared == 1, "clearing encounter 1 snuffs one gate seal")
	_check(not main12._road_gate_open, "gate stays sealed with seals remaining")
	_check(main12._mobs.is_empty(), "next encounter waits for further progress")
	# Encounter 2: counter the charger's charge, like the boss's.
	main12.player.global_position = Vector3(0, 0.1, 35.0)
	main12._update_road()
	_check(main12._mobs.size() == 2, "second encounter triggers further down the road")
	var charger: Mob = null
	for mob in main12._mobs:
		if mob.spec["pattern_id"] == "charge":
			charger = mob
	_check(charger != null, "charger present in encounter 2")
	main12.player.take_damage(20.0)
	var hp_road := main12.player.hp
	main12.player.global_position = charger.global_position + Vector3(0, 0.1, 8.0)
	charger._begin_charge_windup()
	await _wait_frames(50)
	_check(charger.motion_state() == "charge", "charger enters its charge")
	charger.take_damage(1.0)
	_check(charger.motion_state() == "stagger", "a hit stops the mob charge (counter practice)")
	for mob in main12._mobs.duplicate():
		mob.take_damage(99999.0)
	_check(main12._road_cleared == 2, "clearing encounter 2 snuffs the second seal")
	# Encounter 3: the gate guard.
	main12.player.global_position = Vector3(0, 0.1, 26.0)
	main12._update_road()
	_check(main12._mobs.size() == 1, "gate guard triggers before the gate")
	_check(main12._mobs[0].global_position.z > MeshKit.ROAD_GATE_Z,
		"gate guard holds the road in front of the gate")
	for mob in main12._mobs.duplicate():
		mob.take_damage(99999.0)
	_check(main12._road_gate_open, "clearing every encounter opens the boss gate")
	_check(main12.phase == StealMain.Phase.ROAD, "gate opening alone does not start the boss")
	_check(main12.boss.target == null, "boss still waits until the hero crosses")
	# Crossing the threshold starts the arena fight, HP restored.
	main12.player.global_position = Vector3(0, 0.1, 15.0)
	main12._update_road()
	_check(main12.phase == StealMain.Phase.BATTLE, "crossing the gate starts the boss fight")
	_check(main12.player.hp > hp_road, "player HP is restored for the boss")
	_check(main12.boss.target != null, "boss activates after the road")
	_check(not main12.player.travel_mode, "arena bounds take over in the boss fight")
	main12.queue_free()
	await _wait_frames(3)

	# Rushing past every encounter cannot soft-lock: all three
	# trigger, the sealed gate corners the hero with the mobs, and
	# clearing them there still opens the gate.
	var main12b := await _make_main()
	await _wait_frames(3)
	main12b.debug_start_battle("ignis")
	main12b.start_battle()
	main12b.player.global_position = Vector3(0, 0.1, 19.0)
	main12b._update_road()
	_check(main12b._mobs.size() >= 4, "rushing triggers every encounter (%d mobs)" % main12b._mobs.size())
	_check(not main12b._road_gate_open, "rushed gate stays sealed")
	main12b.player.global_position = Vector3(0, 0.1, 10.0)
	main12b.player._clamp_to_arena()
	_check(main12b.player.global_position.z >= MeshKit.ROAD_CLOSED_MIN_Z - 0.01,
		"sealed gate physically stops the rush")
	for mob in main12b._mobs.duplicate():
		mob.take_damage(99999.0)
	_check(main12b._road_gate_open, "clearing the cornered fight still opens the gate")
	main12b.queue_free()
	await _wait_frames(3)

	# Camera framing (v18): a distant boss pulls the camera back and
	# weights the midpoint, instead of shrinking at the screen top.
	var main12c := await _fresh_main()
	main12c.start_battle()
	main12c.player.global_position = Vector3(0, 0.1, 12.0)
	main12c.boss.global_position = Vector3(0, 0.1, -8.0)
	var far_frame := main12c._camera_frame()
	main12c.player.global_position = Vector3(0, 0.1, -4.0)
	var near_frame := main12c._camera_frame()
	_check((far_frame["desired"] as Vector3).y > (near_frame["desired"] as Vector3).y + 2.0,
		"camera pulls back when the boss is distant")
	_check((far_frame["focus"] as Vector3).z < 4.0,
		"distant-boss focus weights toward the midpoint")
	# Mob hit weight: a blow from the hero knocks a chasing mob back.
	var kb_mob := Mob.new()
	kb_mob.spec = EnemyData.mob_spec("imp", "flame", "chase")
	kb_mob.position = Vector3(3, 0.1, 0)
	main12c.add_child(kb_mob)
	kb_mob.activate(main12c.player)
	var kb_before := kb_mob.global_position.x
	kb_mob.take_damage(10.0, Vector3(0, 0.1, 0))
	await _wait_frames(12)
	_check(kb_mob.global_position.x > kb_before + 0.15,
		"a landed blow knocks the mob back (%.2f -> %.2f)" % [kb_before, kb_mob.global_position.x])
	main12c.queue_free()
	await _wait_frames(3)

	# ---- 15. branching data: exclusivity of the hunting map
	_check(EnemyData.branch_options([]) == ["ignis", "volt", "cinder_knight"], "stage 1 branches ignis / volt / cinder knight")
	_check(EnemyData.branch_options(["ignis"]) == ["gravia", "storm_imp", "ignis_iii"], "after ignis: gravia / storm imp / ignis elite re-hunt")
	_check(EnemyData.branch_options(["volt"]) == ["gravia", "storm_imp", "volt_ii"], "after volt: gravia / storm imp / volt elite re-hunt")
	_check(EnemyData.branch_options(["ignis", "gravia", "volt", "cinder_knight", "storm_imp"]) == ["sovereign"], "v22: sixth battle is the sovereign")

	# ---- 16. gravia: factory composition + missed steal
	var gspec := EnemyData.enemy_spec("gravia")
	_check(gspec["frame_id"] == "float" and gspec["core_id"] == "gravity", "gravia is float frame x gravity core")
	_check(gspec["skill_id"] == "gravity_orb", "gravia grants the gravity orb")
	_check((gspec["conditions"] as Array).size() == 1, "gravia rank I has one condition layer")
	var main13 := await _fresh_main()
	main13.debug_start_battle("gravia")
	main13.start_battle()
	main13.boss.take_damage(99999.0)
	_check(main13.phase == StealMain.Phase.MISSED, "gravia killed without reflections -> MISSED")
	_check("gravity_orb" not in main13.player.skill_ids, "gravity orb is lost for the run")
	_check(main13.run_results.size() == 1 and main13.run_results[0]["outcome"] == "missed", "the miss is recorded with its reason")
	main13.queue_free()
	await _wait_frames(3)

	# ---- 17. gravity orb: third skill slot, pull and burst
	var main14 := await _fresh_main()
	main14.debug_start_battle("gravia", ["flame_dash", "lightning_dash"])
	main14.start_battle()
	main14.boss._skill_timer = 99999.0
	main14.boss._melee_cooldown = 99999.0
	for i in 3:
		await _reflect_once(main14)
	main14.boss.take_damage(99999.0)
	_check("gravity_orb" in main14.player.skill_ids, "gravity orb stolen (slot 3)")
	# Two unactivated mobs as orb targets: one beside the orb's path
	# (must be dragged in), one at the burst point (must take damage).
	# Positions are set BEFORE entering the tree: teleporting a fresh
	# body onto the player's spot depenetrates violently.
	var pull_mob := Mob.new()
	pull_mob.spec = EnemyData.mob_spec("imp", "none", "chase")
	pull_mob.position = Vector3(1.6, 0.1, -3.0)
	main14.add_child(pull_mob)
	var burst_mob := Mob.new()
	burst_mob.spec = EnemyData.mob_spec("imp", "none", "chase")
	burst_mob.position = Vector3(0, 0.1, -5.6)
	main14.add_child(burst_mob)
	await _wait_frames(2)
	main14.player.global_position = Vector3(0, 0.1, 8)
	main14.player._face_towards(Vector3(0, 0, -1))
	var burst_hp := burst_mob.hp
	main14.player.try_skill_slot(2)
	_check(main14.player._orbs.size() == 1, "skill slot 3 looses the gravity orb")
	_check(main14.player._skill_cooldown > 0.0, "gravity orb starts its cooldown")
	# Deterministic: advance the orb clock in fixed steps until it
	# bursts, instead of trusting 90 rendered frames to cover it.
	var orb_guard := 0
	while not main14.player._orbs.is_empty() and orb_guard < 40:
		main14.player._update_orbs(0.1)
		orb_guard += 1
	_check(pull_mob.global_position.x < 1.2, "orb drags a nearby enemy toward itself (x %.2f)" % pull_mob.global_position.x)
	_check(burst_mob.hp < burst_hp, "orb burst damages enemies at its end point")
	main14.queue_free()
	await _wait_frames(3)

	# ---- 18. attack aiming: per-swing re-aim, soft assist, dodge facing
	var main15 := await _fresh_main()
	main15.start_battle()
	main15.boss._skill_timer = 99999.0
	main15.boss._melee_cooldown = 99999.0
	main15.boss.set_process(false)  # keep the boss out of the aiming lab
	main15.boss.global_position = Vector3(0, 0.1, -13)
	# Positions set before entering the tree (fresh-body teleports
	# onto the player's spot depenetrate violently).
	var mob_e := Mob.new()
	mob_e.spec = EnemyData.mob_spec("imp", "none", "chase")
	mob_e.position = Vector3(2.2, 0.1, 0)
	main15.add_child(mob_e)
	mob_e.set_physics_process(false)  # aiming lab: targets must not wander
	var mob_w := Mob.new()
	mob_w.spec = EnemyData.mob_spec("imp", "none", "chase")
	mob_w.position = Vector3(-2.2, 0.1, 0)
	main15.add_child(mob_w)
	mob_w.set_physics_process(false)
	await _wait_frames(2)
	main15.player.global_position = Vector3(0, 0.1, 0)
	var e_hp := mob_e.hp
	var w_hp := mob_w.hp
	Input.action_press("move_right")
	main15.player.try_attack()
	_check(absf(angle_difference(main15.player._facing, 3.0 * PI / 2.0)) < 0.05, "swing 1 turns toward the held direction (east)")
	await _wait_frames(14)
	_check(mob_e.hp < e_hp, "swing 1 hits the eastern enemy")
	main15.player.global_position = Vector3(0, 0.1, 0)  # undo swing-1 lunge drift
	main15.player.try_attack()  # buffered into stage 2
	Input.action_release("move_right")
	Input.action_press("move_left")
	await _wait_frames(26)
	_check(absf(angle_difference(main15.player._facing, PI / 2.0)) < 0.05, "swing 2 re-aims to the new direction (west)")
	var swing2_guard := 0
	while mob_w.hp >= w_hp and swing2_guard < 70:
		await _wait_frames(1)
		swing2_guard += 1
	_check(mob_w.hp < w_hp, "swing 2 hits the western enemy")
	Input.action_release("move_left")
	await _wait_frames(50)
	# Soft assist: no input, enemy inside the front cone -> face it.
	main15.player._face_towards(Vector3(0, 0, -1))
	mob_e.global_position = main15.player.global_position + Vector3(1.3, 0, -1.7)
	var e_hp2 := mob_e.hp
	main15.player.try_attack()
	_check(main15.player._facing != 0.0 and absf(angle_difference(main15.player._facing, atan2(1.3, -1.7) + PI)) < 0.05, "no-input swing softly aims at the enemy in the front cone")
	await _wait_frames(14)
	_check(mob_e.hp < e_hp2, "soft-aimed swing connects")
	await _wait_frames(50)
	# No snap to enemies behind: facing must stay put.
	mob_e.global_position = Vector3(14, 0.1, 14)  # exile the assist target
	main15.player._face_towards(Vector3(0, 0, -1))
	mob_w.global_position = main15.player.global_position + Vector3(0, 0, 2.1)
	var w_hp2 := mob_w.hp
	main15.player.try_attack()
	_check(absf(angle_difference(main15.player._facing, 0.0)) < 0.05, "no snap toward an enemy behind")
	await _wait_frames(14)
	_check(mob_w.hp == w_hp2, "enemy behind is not hit")
	await _wait_frames(40)
	# Dodge follows input, and facing follows the dodge.
	Input.action_press("move_left")
	main15.player.try_dodge()
	_check(absf(angle_difference(main15.player._facing, PI / 2.0)) < 0.05, "dodge turns the player toward the dodge direction")
	Input.action_release("move_left")
	main15.queue_free()
	await _wait_frames(3)

	# ---- 19. death restarts the stage head, skills kept (ch.09)
	var main16 := await _fresh_main()
	main16.debug_start_battle("volt", ["flame_dash"])
	main16.start_battle()
	main16.player.take_damage(99999.0)
	_check(main16.phase == StealMain.Phase.DEAD, "player death -> DEAD")
	main16.retry_stage()
	_check(main16.phase == StealMain.Phase.INTRO, "retry returns to the stage disclosure")
	_check(main16.boss != null and main16.boss.hp >= main16.boss.max_hp, "boss is restored on retry")
	_check(main16.player.hp >= main16.player.max_hp, "player HP is restored on retry")
	_check("flame_dash" in main16.player.skill_ids, "stolen skills survive a death")
	main16.queue_free()

	# ---- 20. STEP5: jump and air attacks
	var main17 := await _fresh_main()
	main17.debug_start_battle("ignis")
	main17.start_battle()
	main17.boss._skill_timer = 99999.0
	main17.boss._melee_cooldown = 99999.0
	main17.player.global_position = main17.boss.global_position + Vector3(0, 0.1, 2.0)
	var guard0 := 0
	while not main17.player.is_on_floor() and guard0 < 60:
		await _wait_frames(2)
		guard0 += 2
	main17.player.try_jump()
	await _wait_frames(8)
	_check(main17.player.is_airborne(), "jump leaves the ground")
	_check(main17.player.motion_state() == "air", "motion state is air while airborne")
	var air_hp0: float = main17.boss.hp
	main17.player.try_attack()
	await _wait_frames(16)
	_check(main17.boss.hp < air_hp0, "an air attack damages the boss")
	var guard20 := 0
	while main17.player.is_airborne() and guard20 < 90:
		await _wait_frames(2)
		guard20 += 2
	_check(not main17.player.is_airborne(), "the player lands again")
	main17.queue_free()

	# ---- 21. STEP5 ignis III: air hits count only while exposed; air finish
	var main18 := await _fresh_main()
	main18.debug_start_battle("ignis")
	main18.start_battle()
	main18.boss._skill_timer = 99999.0
	main18.boss._melee_cooldown = 99999.0
	await _air_hit_once(main18)
	_check(int(main18.variations[2]["air_count"]) == 0, "air hits before exposure do not count for rank III")
	main18.boss._skill_timer = 99999.0
	main18.boss._melee_cooldown = 99999.0
	for i in 3:
		await _just_dodge_once(main18)
	_check(main18.steal_ready, "exposure reached for the rank III setup")
	main18.boss._skill_timer = 99999.0
	main18.boss._melee_cooldown = 99999.0
	for i in 5:
		await _air_hit_once(main18)
	_check(int(main18.variations[2]["air_count"]) == 5, "five air hits land while the core is exposed")
	main18.boss.take_damage(main18.boss.hp - 8.0)
	await _air_kill(main18)
	_check(main18.phase == StealMain.Phase.WON, "air finish with rank III met -> WON")
	_check("brand_flare" in main18.player.skill_ids, "brand flare stolen (ignis rank III)")
	_check("flame_dash" not in main18.player.skill_ids, "rank I is not also granted: one skill per fight")
	main18.queue_free()

	# ---- 22. STEP5 ignis IV: all lower components + hit limit -> the form
	var main19 := await _fresh_main()
	main19.debug_start_battle("ignis")
	main19.start_battle()
	for i in 3:
		await _just_dodge_once(main19)
	main19.boss._skill_timer = 99999.0
	main19.boss._melee_cooldown = 99999.0
	main19.boss.damage_part("arm_r", 9999.0)
	main19.boss.damage_part("arm_l", 9999.0)
	for i in 5:
		await _air_hit_once(main19)
	_check(main19.player_hits <= 3, "rank IV setup stayed within the hit limit (hits %d)" % main19.player_hits)
	main19.boss.take_damage(main19.boss.hp - 8.0)
	await _air_kill(main19)
	_check("ignis_form" in main19.player.skill_ids, "ignis form stolen (rank IV outranks III)")
	_check("brand_flare" not in main19.player.skill_ids, "rank III is not also granted")
	main19.queue_free()

	# ---- 23. STEP5 ignis IV gate: a 4th hit taken forfeits the form
	var main20 := await _fresh_main()
	main20.debug_start_battle("ignis")
	main20.start_battle()
	for i in 3:
		await _just_dodge_once(main20)
	main20.boss._skill_timer = 99999.0
	main20.boss._melee_cooldown = 99999.0
	main20.boss.damage_part("arm_r", 9999.0)
	main20.boss.damage_part("arm_l", 9999.0)
	for i in 5:
		await _air_hit_once(main20)
	main20.player_hits = 0  # isolate the gate count from setup hits
	for i in 4:
		main20.player._dodge_timer = 0.0
		main20.player._skill_timer = 0.0  # deterministic: clear i-frames directly
		main20.player.take_damage(1.0)
	_check(main20.player_hits == 4, "four real hits are counted against rank IV")
	main20.boss.take_damage(main20.boss.hp - 8.0)
	await _air_kill(main20)
	_check("ignis_form" not in main20.player.skill_ids, "the form is forfeited after a 4th hit")
	_check("brand_flare" in main20.player.skill_ids, "the kill falls back to rank III")
	main20.queue_free()

	# ---- 24. STEP5 declaration: set, toggle off, detailed display
	var main21 := await _fresh_main()
	main21.debug_start_battle("volt")
	main21.set_declaration(2)
	_check(main21.declared_rank == 2, "declaration sets the target rank")
	_check(main21.hud.condition_declared_expanded(), "the declared variation expands into per-component icon rows")
	_check(bool(main21.hud.condition_state()["variations"][1]["declared"]), "the condition state flags the declared variation")
	main21.set_declaration(2)
	_check(main21.declared_rank == 0, "declaring the same rank again withdraws it")
	main21.set_declaration(3)
	_check(main21.declared_rank == 3, "another rank can be declared instead")
	main21.queue_free()

	# ---- 25. STEP5 synergy: brand, then detonate with lightning
	var main22 := await _fresh_main()
	main22.debug_start_battle("ignis", ["brand_flare", "lightning_lance"])
	main22.start_battle()
	main22.boss._skill_timer = 99999.0
	main22.boss._melee_cooldown = 99999.0
	main22.player.global_position = main22.boss.global_position + Vector3(3.5, 0.1, 0)
	main22.player._face_towards(main22.boss.global_position - main22.player.global_position)
	main22.player.try_skill_slot(0)
	await _wait_frames(40)
	_check(main22.player.is_branded(main22.boss), "brand flare brands the boss it cuts through")
	var brand_hp: float = main22.boss.hp
	await _wait_frames(70)  # lance cooldown from the brand dash
	main22.player.global_position = main22.boss.global_position + Vector3(3.5, 0.1, 0)
	main22.player._face_towards(main22.boss.global_position - main22.player.global_position)
	main22.player.try_skill_slot(1)
	await _wait_frames(40)
	_check(not main22.player.is_branded(main22.boss), "a lightning skill detonates the brand")
	_check(brand_hp - main22.boss.hp >= 60.0, "detonation adds burst damage on top of the lance (%.0f)" % (brand_hp - main22.boss.hp))
	main22.queue_free()

	# ---- 26. STEP5 volt II: break the spear tip
	var main23 := await _fresh_main()
	main23.debug_start_battle("volt")
	main23.start_battle()
	main23.boss.damage_part("spear", 9999.0)
	_check(main23.boss.part_is_broken("spear"), "the spear tip core breaks")
	main23.boss.take_damage(99999.0)
	_check(main23.phase == StealMain.Phase.WON, "volt killed with the spear broken -> WON")
	_check("lightning_step" in main23.player.skill_ids, "lightning step stolen (volt rank II)")
	main23.queue_free()

	# ---- 27. STEP5 volt III: conduct his own strike through the wet ground
	var main24 := await _fresh_main()
	main24.debug_start_battle("volt")
	main24.start_battle()
	main24.boss._skill_timer = 99999.0
	main24.boss._melee_cooldown = 99999.0
	main24._spawn_wet_zone(main24.boss.global_position)
	main24.player.global_position = main24.boss.global_position + Vector3(1.0, 0.1, 0)
	main24.boss._begin_telegraph()
	main24.boss._fire_skill()
	await _wait_frames(4)
	_check(main24.boss.is_electrocuted(), "the strike in the pool electrocutes volt himself")
	main24.boss.take_damage(99999.0)
	_check(main24.phase == StealMain.Phase.WON, "killed while electrocuted -> WON")
	_check("storm_judgment" in main24.player.skill_ids, "storm judgment stolen (volt rank III)")
	main24.queue_free()

	# ---- 28. STEP5 gravia II: air hits knock her down, then kill
	var main25 := await _fresh_main()
	main25.debug_start_battle("gravia")
	main25.start_battle()
	main25.boss._skill_timer = 99999.0
	main25.boss._melee_cooldown = 99999.0
	main25.boss.set_process(false)  # hold her in place: an air-hit lab
	main25.boss.set_physics_process(false)
	for i in 5:
		await _air_hit_once(main25)
	_check(main25.boss.is_downed(), "five air hits knock gravia out of the sky")
	_check(bool(main25.variations[1].get("downed_done", false)), "the topple feeds the rank II variation")
	main25.boss.take_damage(99999.0)
	_check(main25.phase == StealMain.Phase.WON, "gravia killed after the topple -> WON")
	_check("anti_gravity_field" in main25.player.skill_ids, "anti-gravity field stolen (gravia rank II)")
	main25.queue_free()

	# ---- 29. STEP5 gravia III: kill from the ceiling during her flip
	var main26 := await _fresh_main()
	main26.debug_start_battle("gravia")
	main26.start_battle()
	main26.boss._skill_timer = 99999.0
	main26.boss._melee_cooldown = 99999.0
	main26.boss.debug_start_flip()
	var guard29 := 0
	while not main26.boss.is_flipped() and guard29 < 150:
		await _wait_frames(2)
		guard29 += 2
	_check(main26.boss.is_flipped(), "gravia's gravity flip begins")
	_check(main26.player.gravity_flip, "the flip reaches the player")
	guard29 = 0
	while main26.player.global_position.y < 2.5 and guard29 < 150:
		await _wait_frames(2)
		guard29 += 2
	_check(main26.player.global_position.y >= 2.5, "the player is carried to the ceiling side")
	main26.boss.take_damage(99999.0)
	_check(main26.phase == StealMain.Phase.WON, "killed during the flip -> WON")
	_check("heaven_drop" in main26.player.skill_ids, "heaven drop stolen (gravia rank III)")
	main26.queue_free()

	# ---- 30. STEP5 priority: rank I + II both met -> II wins
	var main27 := await _fresh_main()
	main27.debug_start_battle("ignis")
	main27.start_battle()
	for i in 3:
		await _just_dodge_once(main27)
	main27.boss.damage_part("arm_r", 9999.0)
	main27.boss.damage_part("arm_l", 9999.0)
	main27.boss.take_damage(99999.0)
	_check(main27.phase == StealMain.Phase.WON, "ignis killed with I and II met -> WON")
	_check("flame_dash_2" in main27.player.skill_ids, "the higher rank wins (II over I)")
	_check("flame_dash" not in main27.player.skill_ids, "the lower rank is not also granted")
	main27.queue_free()

	# ---- 31. STEP5 ignis form: activation, power, pillar recast, expiry
	var main28 := await _fresh_main()
	main28.debug_start_battle("ignis", ["ignis_form"])
	main28.start_battle()
	main28.boss._skill_timer = 99999.0
	main28.boss._melee_cooldown = 99999.0
	main28.player.try_skill_slot(0)
	_check(main28.player.is_formed(), "ignis form activates")
	main28.player.global_position = main28.boss.global_position + Vector3(0, 0.1, 2.0)
	var form_hp0: float = main28.boss.hp
	main28.player.try_attack()
	await _wait_frames(16)
	_check(form_hp0 - main28.boss.hp >= 20.0, "formed combo hits far harder (%.0f)" % (form_hp0 - main28.boss.hp))
	await _wait_frames(80)  # form recast cooldown
	var pillar_hp0: float = main28.boss.hp
	main28.player.try_skill_slot(0)
	await _wait_frames(50)
	_check(main28.boss.hp < pillar_hp0, "recasting while formed calls the flame pillar")
	main28.player._form_t = 0.05
	await _wait_frames(15)
	_check(not main28.player.is_formed(), "the form expires")
	main28.queue_free()

	# ---- 32. v11 guides: damage numbers, ghost bar, timing ring,
	# part gauges + near-break, hurt direction, world condition label
	var main28b := await _fresh_main()
	var dn = main28b._dmg_numbers
	dn.spawn(Vector3(0, 2, 0), 12, "normal")
	dn.spawn(Vector3(0, 2, 0), 20, "part")
	dn.spawn(Vector3(0, 2, 0), 30, "detonate")
	_check(dn.active_count() == 3, "damage numbers spawn per kind")
	_check(DamageNumbers.style_for("part")["color"] != DamageNumbers.style_for("normal")["color"], "part hits read in a different colour than body hits")
	_check(float(DamageNumbers.style_for("finish")["scale"]) > float(DamageNumbers.style_for("normal")["scale"]), "the finishing blow is the biggest number")
	for i in 40:
		dn.spawn(Vector3(0, 2, 0), 5, "normal")
	_check(dn.active_count() <= DamageNumbers.POOL, "the number pool is capped (no clutter flood)")
	main28b.queue_free()
	await _wait_frames(3)

	# Ghost bar: the pale afterimage lags, then drains to the truth.
	var main29 := await _fresh_main()
	main29.start_battle()
	main29.hud.set_boss_hp(300.0, 300.0)
	main29.hud.set_boss_hp(200.0, 300.0)
	_check(main29.hud.boss_ghost_value() > 200.0, "boss HP ghost lags behind the real bar")
	await get_tree().create_timer(2.4).timeout
	_check(absf(main29.hud.boss_ghost_value() - 200.0) < 1.5, "boss HP ghost drains to the real value")

	# Timing ring: starts wide, contracts, and MEETS the blast
	# radius at the firing instant (ignis radius = 2.4).
	main29.boss._skill_timer = 99999.0
	main29.boss._melee_cooldown = 99999.0
	main29.player.global_position = main29.boss.global_position + Vector3(12, 0.1, 0)
	main29.boss._begin_telegraph()
	var ring0 := main29.boss.telegraph_timing_radius()
	_check(ring0 > 2.4 * 1.8, "timing ring starts wide of the blast radius (%.2f)" % ring0)
	main29.boss._telegraph_timer = main29.boss._telegraph_duration * 0.5
	await _wait_frames(3)
	var ring1 := main29.boss.telegraph_timing_radius()
	_check(ring1 > 2.4 and ring1 < ring0, "timing ring contracts toward the blast radius (%.2f)" % ring1)
	main29.boss._telegraph_timer = main29.boss._telegraph_duration * 0.05
	await _wait_frames(2)
	var ring2 := main29.boss.telegraph_timing_radius()
	_check(ring2 > 0.0 and absf(ring2 - 2.4) < 0.35, "timing ring meets the blast radius at the firing instant (%.2f)" % ring2)
	await _wait_frames(10)  # let it fire harmlessly (player is clear)

	# Part gauges + the near-break warning (once per part).
	var nb := [0]
	main29.boss.part_near_break.connect(func(_id: String) -> void: nb[0] += 1)
	await _wait_frames(6)
	_check(main29.hud.part_gauge_visible_count() == 2, "both arm cores show part gauges in battle")
	main29.boss.damage_part("arm_r", 30.0)  # 60 -> 30 (50%)
	_check(nb[0] == 0, "no near-break warning at half HP")
	main29.boss.damage_part("arm_r", 12.0)  # -> 18 (30%)
	_check(nb[0] == 1, "near-break warning fires under 35 percent")
	main29.boss.damage_part("arm_r", 3.0)
	_check(nb[0] == 1, "near-break warning fires only once per part")
	_check(main29.boss.part_frac("arm_r") < 0.35, "part fraction tracks the damage")

	# A real combo hit floats a damage number.
	main29.boss.set_process(false)
	main29.boss.set_physics_process(false)
	main29.player.global_position = main29.boss.global_position + Vector3(2.2, 0.1, 0)
	main29.player._face_towards(main29.boss.global_position - main29.player.global_position)
	var dn_before: int = main29._dmg_numbers.active_count()
	main29.player.try_attack()
	await _wait_frames(16)
	_check(main29._dmg_numbers.active_count() > dn_before, "a landed combo hit floats a damage number")
	main29.queue_free()
	await _wait_frames(3)

	# Hurt direction: a blow from straight ahead (north, away from
	# the camera) points the arc at the TOP of the screen.
	var main30 := await _fresh_main()
	main30.start_battle()
	await _wait_frames(6)
	main30.player.take_damage(5.0, main30.player.global_position + Vector3(0, 0, -5))
	_check(main30.hud.hurt_arc_strength() > 0.5, "hurt direction arc shows on damage")
	_check(absf(angle_difference(main30.hud.hurt_arc_angle(), -PI / 2.0)) < 0.35, "a blow from ahead points the arc up-screen")
	_check(main30.player.last_damage_taken == 5.0, "the taken damage is recorded for its number")
	main30.queue_free()
	await _wait_frames(3)

	# In-world condition label + the JUST presentation + guide level.
	var main31 := await _fresh_main()
	main31.start_battle()
	main31.boss._skill_timer = 99999.0
	main31.boss._melee_cooldown = 99999.0
	await _just_dodge_once(main31)
	var wstate := main31.boss.condition_display_state()
	_check(wstate.size() >= 1 and int(wstate[0]["count"]) == 1 and int(wstate[0]["needed"]) == 3, "the world strip over the core shows the count as pips (1/3)")
	_check(main31.boss.condition_label_visible(), "the world condition label is visible in battle")
	_check(main31.hud.just_banner_text().begins_with("JUST!"), "the just dodge uses the dedicated JUST display")
	main31._present_just("JUST! テスト")
	_check(main31.hud.just_alpha() > 0.3, "the JUST display is up right after presentation")
	main31.cycle_guide_level()  # 2 -> 1
	_check(not main31.boss.condition_label_visible(), "guide level 1 hides the world condition label")
	main31.cycle_guide_level()  # 1 -> 0
	_check(not main31._dmg_numbers.numbers_enabled, "guide level 0 turns damage numbers off")
	main31.cycle_guide_level()  # 0 -> 2
	_check(main31.boss.condition_label_visible(), "guide level full restores the world label")
	main31.queue_free()
	await _wait_frames(3)

	# Mob cast timing ring: contracts onto the cast radius (1.7).
	var main32 := await _fresh_main()
	var cmob := Mob.new()
	cmob.spec = EnemyData.mob_spec("imp", "flame", "cast")
	cmob.position = Vector3(5, 0.1, 5)
	main32.add_child(cmob)
	cmob.target = main32.player
	cmob._begin_cast()
	_check(cmob.cast_ring_radius() > 1.7 * 1.5, "mob cast ring starts wide (%.2f)" % cmob.cast_ring_radius())
	cmob._t = 0.12
	await _wait_frames(3)
	_check(cmob.cast_ring_radius() > 0.0 and absf(cmob.cast_ring_radius() - 1.7) < 0.35, "mob cast ring meets the cast radius at firing (%.2f)" % cmob.cast_ring_radius())
	main32.queue_free()
	await _wait_frames(3)

	# Rubble reflect marker: on while it can be batted back, off the
	# moment it is reflected.
	var main33 := await _fresh_main()
	main33.debug_start_battle("gravia")
	main33.start_battle()
	main33.boss._skill_timer = 99999.0
	main33.boss._melee_cooldown = 99999.0
	main33.player.global_position = main33.boss.global_position + Vector3(3, 0.1, 0)
	main33.boss._begin_telegraph()
	main33.boss._fire_skill()
	await _wait_frames(4)
	var rub = main33.boss.get_active_rubble()
	_check(rub != null and rub.marker_visible(), "the flying rubble shows its reflect marker")
	if rub != null:
		rub.reflect()
		_check(not rub.marker_visible(), "the marker hides the moment the rubble is reflected")
	main33.queue_free()
	await _wait_frames(3)

	# --- Test 34: build screen (v12, proposal ch.08) ----------------------
	# Player level: owned vs equipped separation.
	var main34 := await _fresh_main()
	var p34 := main34.player
	for sid in ["flame_dash", "brand_flare", "lightning_lance", "gravity_orb"]:
		p34.unlock_skill(sid)
	_check(p34.equipped_ids.size() == 4, "four stolen skills auto-equip into free slots")
	p34.unlock_skill("storm_judgment")
	_check(p34.skill_ids.size() == 5 and p34.equipped_ids.size() == 4, "the fifth skill is owned but waits unequipped")
	_check(p34.fresh_ids.has("storm_judgment"), "the overflow skill is flagged fresh (新着)")
	_check(not p34.equip_skill("storm_judgment"), "equipping into full slots is refused")
	_check(EnemyData.active_synergies(p34.equipped_ids).size() == 4, "v22: four synergies live in a fire/brand/lightning/gravity build")
	_check(p34.swap_equip(3, "storm_judgment") and p34.is_equipped("storm_judgment") and not p34.is_equipped("gravity_orb"), "a slot swap equips the candidate and shelves the old skill")
	_check(p34.skill_ids.has("gravity_orb"), "the swapped-out skill stays owned, never lost")
	_check(p34.unequip_skill("brand_flare") and EnemyData.active_synergies(p34.equipped_ids).size() == 1, "brand synergy goes dark when unequipped, fire x lightning remains")
	# Main level: open / candidate / swap / keys / close / combat lock.
	p34.reset_full()
	for sid in ["flame_dash", "brand_flare", "lightning_lance", "gravity_orb", "storm_judgment"]:
		p34.unlock_skill(sid)
	_check(main34.can_edit_build(), "the build can open on the branch map")
	main34.open_build()
	_check(main34.build_open and main34.hud.is_build_visible(), "the build screen opens on the map")
	var bdata := main34._build_screen_data()
	_check(bdata["slots"].size() == 4 and bdata["owned"].size() == 5, "the build screen shows 4 slots and all 5 owned skills")
	var syn_found := false
	for s in bdata["synergies"]:
		if bool(s["active"]):
			syn_found = true
	_check(syn_found, "the build screen data flags the live synergy")
	_check(main34.hud.build_synergy_active(), "the build screen draws the live synergy link")
	main34.build_owned_pressed("storm_judgment")
	_check(main34._build_candidate == "storm_judgment" and p34.equipped_ids.size() == 4, "tapping an owned skill with full slots arms it as the swap candidate")
	main34.build_slot_pressed(0)
	_check(p34.equipped_ids[0] == "storm_judgment" and not p34.is_equipped("flame_dash") and p34.skill_ids.has("flame_dash"), "tapping a slot swaps the candidate in, the old skill stays owned")
	main34.build_owned_pressed("storm_judgment")
	_check(p34.equipped_ids.size() == 3, "tapping an equipped skill unequips it")
	main34.build_owned_pressed("storm_judgment")
	_check(p34.equipped_ids.size() == 4, "tapping it again re-equips into the free slot")
	var ev5 := InputEventKey.new()
	ev5.keycode = KEY_5
	ev5.pressed = true
	main34._input(ev5)
	_check(p34.equipped_ids.size() == 3, "the number keys operate the build screen (5 = fifth owned skill)")
	var evq := InputEventKey.new()
	evq.keycode = KEY_Q
	evq.pressed = true
	main34._input(evq)
	_check(p34.equipped_ids.size() == 2, "Q taps slot 1 and unequips it")
	var evesc := InputEventKey.new()
	evesc.keycode = KEY_ESCAPE
	evesc.pressed = true
	main34._input(evesc)
	_check(not main34.build_open and p34.fresh_ids.is_empty(), "closing the build screen clears the fresh flags")
	_check(main34.phase == StealMain.Phase.MAP, "closing returns to the branch map")
	# Disclosure is the other base: the build opens there too.
	main34.choose_branch("ignis")
	_check(main34.can_edit_build(), "the build can open at the disclosure")
	main34.open_build()
	main34.close_build()
	_check(main34.phase == StealMain.Phase.INTRO and not main34.build_open, "closing at the disclosure returns to the disclosure")
	# Combat lock + equipped-only firing + death keeps the build.
	p34.reset_full()
	p34.unlock_skill("flame_dash")
	p34.unlock_skill("lightning_lance")
	main34.start_battle()
	main34.boss._skill_timer = 99999.0
	main34.boss._melee_cooldown = 99999.0
	main34.open_build()
	_check(not main34.build_open, "the build screen is locked during combat")
	p34.try_skill_slot(1)
	await _wait_frames(3)
	_check(p34.current_skill == "lightning_lance", "slot 2 fires the second equipped skill")
	var guard34 := 0
	while p34.current_skill != "" and guard34 < 120:
		await _wait_frames(2)
		guard34 += 2
	await _wait_frames(10)  # out of the dash and its i-frames
	p34.take_damage(99999.0)
	_check(main34.phase == StealMain.Phase.DEAD, "death still reaches DEAD with a build set")
	main34.retry_stage()
	_check(p34.equipped_ids == ["flame_dash", "lightning_lance"] and p34.skill_ids.size() == 2, "equipment and ownership survive death and retry")
	main34.queue_free()
	await _wait_frames(3)

	# --- Test 35: v12 mob visibility + attack telegraphs ------------------
	# Data level: every normal attack carries >= 0.45 s of windup.
	for bid in ["ignis", "volt", "gravia", "ignis_ii", "volt_ii", "gravia_ii", "ignis_iii"]:
		var bs := EnemyData.enemy_spec(bid)
		_check(float(bs["melee_windup"]) >= 0.45 and float(bs["melee_windup_chain"]) >= 0.45, "boss %s melee windups are >= 0.45 s" % bid)
	for core in ["flame", "lightning", "gravity", "none"]:
		for pat in ["chase", "cast", "charge"]:
			var ms := EnemyData.mob_spec("imp", core, pat)
			var ok35 := float(ms["melee_windup"]) >= 0.45 and float(ms["charge_windup"]) >= 0.45
			if pat == "cast":
				ok35 = ok35 and float(ms["cast_telegraph"]) >= 0.45
			_check(ok35, "mob %s/%s attacks all carry >= 0.45 s windups" % [core, pat])
	# Instance level: the ground marker and the readability scale.
	var main35 := await _fresh_main()
	var mob := Mob.new()
	mob.spec = EnemyData.mob_spec("imp", "flame", "chase")
	mob.position = Vector3(0, 0.1, 0)
	main35.add_child(mob)
	await _wait_frames(3)
	_check(mob.has_ground_marker(), "the mob shows its attribute ground marker")
	_check(mob.scale.x >= 0.6, "the mob scale is bumped for readability (%.2f)" % mob.scale.x)
	# The windup really lasts, and standing in front really hurts.
	mob.target = main35.player
	main35.player.global_position = mob.global_position + Vector3(0, 0, 1.5)
	mob._face_target()
	mob._begin_melee()
	var wframes := 0
	while mob.motion_state() == "melee_windup" and wframes < 60:
		await _wait_frames(1)
		wframes += 1
	_check(wframes >= 27, "the mob melee windup lasts >= 0.45 s (%d frames)" % wframes)
	_check(main35.player.hp < main35.player.max_hp, "the mob strike hits a player who stays in front")
	# Stepping behind during the windup is a guaranteed dodge:
	# no re-aim, and the strike only lands in the frontal arc.
	var mob2 := Mob.new()
	mob2.spec = EnemyData.mob_spec("imp", "lightning", "chase")
	mob2.position = Vector3(6, 0.1, 0)
	main35.add_child(mob2)
	mob2.target = main35.player
	main35.player.hp = main35.player.max_hp
	main35.player.global_position = mob2.global_position + Vector3(0, 0, 1.5)
	mob2._face_target()
	mob2._begin_melee()
	await _wait_frames(5)
	main35.player.global_position = mob2.global_position + mob2.global_transform.basis.z * 2.0
	var guard35 := 0
	while mob2.motion_state() == "melee_windup" and guard35 < 60:
		await _wait_frames(1)
		guard35 += 1
	await _wait_frames(4)
	_check(main35.player.hp >= main35.player.max_hp, "stepping behind during the windup dodges the mob strike")
	main35.queue_free()
	await _wait_frames(3)

	# Boss slam: the same frontal-arc rule.
	var main36 := await _fresh_main()
	main36.debug_start_battle("ignis")
	main36.start_battle()
	main36.boss._skill_timer = 99999.0
	main36.player.global_position = main36.boss.global_position + Vector3(0, 0.1, 2.6)
	var guard36 := 0
	while main36.boss.motion_state() != "melee_windup" and guard36 < 120:
		await _wait_frames(1)
		guard36 += 1
	_check(main36.boss.motion_state() == "melee_windup", "the boss enters its melee windup")
	main36.player.global_position = main36.boss.global_position + main36.boss.global_transform.basis.z * 2.8
	guard36 = 0
	while main36.boss.motion_state() == "melee_windup" and guard36 < 90:
		await _wait_frames(1)
		guard36 += 1
	await _wait_frames(4)
	_check(main36.player.hp >= main36.player.max_hp, "stepping behind the boss during its windup dodges the slam")
	main36.queue_free()
	await _wait_frames(3)

	# --- Test 37: v13 visual language (icons + pips, detail toggles) -----
	# Every skill owns an icon; different elements draw differently.
	var icons_ok := true
	for sid in EnemyData.SKILLS:
		var t := IconKit.skill_icon(sid)
		if t == null or t.get_width() <= 0:
			icons_ok = false
	_check(icons_ok, "every skill id has a drawn icon")
	var fire_px := IconKit.skill_image("flame_dash").get_pixel(64, 70)
	var grav_px := IconKit.skill_image("gravity_orb").get_pixel(56, 56)
	_check(fire_px.r > 0.9 and fire_px.g > 0.35 and fire_px.g < 0.55 and fire_px.b < 0.2,
		"the flame dash icon burns fire-orange at its body (%.2f, %.2f, %.2f)" % [fire_px.r, fire_px.g, fire_px.b])
	_check(grav_px.b > 0.9 and grav_px.r > 0.6 and grav_px.r < 0.85 and grav_px.g < 0.45,
		"the gravity orb icon reads purple at its core (%.2f, %.2f, %.2f)" % [grav_px.r, grav_px.g, grav_px.b])
	_check(IconKit.skill_image("flame_dash").get_data()
		!= IconKit.skill_image("gravity_orb").get_data(),
		"different skills draw different icons")
	_check(IconKit.element_color("fire") != IconKit.element_color("lightning")
		and IconKit.element_color("lightning") != IconKit.element_color("gravity"),
		"element colours are mutually distinct")
	for kind in ["pillar", "strike", "melee", "charge", "rubble", "parts", "parts_broken",
			"air", "downed", "hits", "hits_over", "finish_air_exposed", "finish_electrocuted",
			"finish_flipped", "all_lower", "core", "core_dark", "steal", "flag", "fresh", "empty", "met", "hero"]:
		_check(IconKit.cond_icon(kind).get_width() > 0, "condition icon exists: %s" % kind)
	for base in ["ignis", "volt", "gravia"]:
		_check(IconKit.boss_icon(base).get_width() > 0, "boss icon exists: %s" % base)
	# Component extraction: rank IV carries the chain + the shield.
	var ivs: Dictionary = EnemyData.variation_states(EnemyData.enemy_spec("ignis"))[3]
	var kinds37: Array = []
	for comp in IconKit.components_of(ivs, 2):
		kinds37.append(String(comp["kind"]))
	_check(kinds37.has("all_lower") and kinds37.has("hits"), "rank IV components carry the chain and the hit-limit shield")
	var iii37: Dictionary = EnemyData.variation_states(EnemyData.enemy_spec("volt"))[2]
	var fin37 := IconKit.components_of(iii37, 0)
	_check(fin37.size() == 1 and String(fin37[0]["kind"]) == "finish"
		and IconKit.comp_icon_kind(fin37[0]) == "finish_electrocuted",
		"volt III is a finish-only component with the electrocution icon")
	# The map offers its branches as icon cards.
	var main37 := await _fresh_main()
	_check(main37.hud.map_option_count() == 3, "the map shows three icon branch cards")
	# Disclosure: cards up front, sentences behind the detail toggle.
	main37.choose_branch("ignis")
	_check(not main37.hud.detail_open(), "the disclosure detail text starts closed")
	main37.hud._disc_detail_btn.pressed.emit()
	_check(main37.hud.detail_open(), "the detail toggle opens the full disclosure text")
	main37.hud._disc_detail_btn.pressed.emit()
	_check(not main37.hud.detail_open(), "the detail toggle closes it again")
	# Pips track live progress: one just dodge fills one pip.
	main37.start_battle()
	main37.boss._skill_timer = 99999.0
	main37.boss._melee_cooldown = 99999.0
	await _just_dodge_once(main37)
	_check(main37.hud.condition_pip_filled(0, 0) == 1, "one just dodge fills exactly one pip on the panel")
	var strip := main37.boss.condition_display_state()
	_check(strip.size() >= 1 and int(strip[0]["count"]) == 1, "the world strip carries the same count")
	# A naked kill: the result panel explains the miss in icons.
	main37.boss.take_damage(99999.0)
	_check(main37.phase == StealMain.Phase.MISSED, "the naked kill still misses")
	_check(main37.hud.result_row_count() == main37.variations.size(), "the result panel rows one icon line per variation")
	_check(main37.hud.result_unmet_count() > 0, "the result panel shows the unmet components as icons")
	_check(not main37.hud.result_detail_open(), "the result sentences start behind the detail toggle")
	main37.hud._result_detail_btn.pressed.emit()
	_check(main37.hud.result_detail_open(), "the result detail toggle opens the sentences")
	# The equip strip shows icons, not names.
	_check(main37.hud.equip_icon_ids().size() == 4, "the combat equip strip holds four icon slots")
	main37.queue_free()
	await _wait_frames(3)

	# ---- 38. v15 enemy attack variations --------------------------------
	# Melee kind plans: the spear leads with its thrust, flame and
	# gravity mix in the sweep, broken arms fall back to the slam.
	var main38 := await _fresh_main()
	main38.debug_start_battle("volt")
	main38.start_battle()
	_check(main38.boss._plan_melee_kinds(1) == ["thrust"], "v15: volt's chain opens with the spear thrust")
	_check(main38.boss._plan_melee_kinds(2) == ["thrust", "sweep"], "v15: volt's chain is thrust then sweep")
	main38.queue_free()
	var main38b := await _fresh_main()
	main38b.debug_start_battle("ignis")
	main38b.start_battle()
	_check(main38b.boss._plan_melee_kinds(2).has("sweep"), "v15: ignis mixes a sweep into the chain")
	main38b.boss._arm_broken["arm_r"] = true
	main38b.boss._arm_broken["arm_l"] = true
	_check(main38b.boss._plan_melee_kinds(2) == ["slam"], "v15: both arms broken -> plain body slam only")
	main38b.queue_free()

	# Sweep reach: it lands where a slam whiffs (3.9 > 3.1 + 0.5).
	var main38c := await _fresh_main()
	main38c.debug_start_battle("ignis")
	main38c.start_battle()
	main38c.boss._skill_timer = 99999.0
	main38c.boss._melee_cooldown = 99999.0
	main38c.player.global_position = main38c.boss.global_position + Vector3(3.9, 0.1, 0)
	main38c.boss._melee_kinds = ["slam"]
	main38c.boss._begin_melee_windup(0.45)
	await _wait_frames(40)
	_check(main38c.player.hp >= main38c.player.max_hp, "v15: a slam whiffs at sweep distance")
	main38c.player.global_position = main38c.boss.global_position + Vector3(3.9, 0.1, 0)
	main38c.boss._melee_kinds = ["sweep"]
	main38c.boss._begin_melee_windup(0.45)
	await _wait_frames(40)
	_check(main38c.player.hp < main38c.player.max_hp, "v15: the sweep reaches further than the slam")
	# Swing kinds report through the SAME melee_struck path as the
	# slam: with a melee layer live, a just-dodged sweep advances
	# it exactly like a slam dodge does (condition contract).
	main38c.queue_free()
	var main38d := await _fresh_main()
	main38d.debug_start_battle("ignis_ii")
	main38d.start_battle()
	main38d.boss._skill_timer = 99999.0
	main38d.boss._melee_cooldown = 99999.0
	main38d.variations[0]["layers"].append({"source": "melee", "needed": 2, "text": "近接の振り下ろしをジャスト回避", "count": 0})
	main38d.player.global_position = main38d.boss.global_position + Vector3(3.0, 0.1, 0)
	main38d.boss._melee_kinds = ["sweep"]
	main38d.boss._begin_melee_windup(0.5)
	main38d.player.try_dodge()
	main38d.boss._windup_timer = 0.01
	await _wait_frames(4)
	var melee_fed := false
	for l in main38d.variations[0]["layers"]:
		if String(l["source"]) == "melee" and int(l["count"]) >= 1:
			melee_fed = true
	_check(melee_fed, "v15: a just-dodged sweep feeds the melee layer like a slam")
	main38d.queue_free()

	# Thrust: long but narrow -- a sidestep beats it clean.
	var main38e := await _fresh_main()
	main38e.debug_start_battle("volt")
	main38e.start_battle()
	main38e.boss._skill_timer = 99999.0
	main38e.boss._melee_cooldown = 99999.0
	main38e.player.global_position = main38e.boss.global_position + Vector3(4.3, 0.1, 0)
	main38e.boss._melee_kinds = ["thrust"]
	main38e.boss._begin_melee_windup(0.45)
	await _wait_frames(40)
	_check(main38e.player.hp < main38e.player.max_hp, "v15: the thrust reaches past slam range")
	main38e.player.hp = main38e.player.max_hp
	main38e.player.global_position = main38e.boss.global_position + Vector3(3.0, 0.1, 0)
	main38e.boss._melee_kinds = ["thrust"]
	main38e.boss._begin_melee_windup(0.45)
	await _wait_frames(5)
	main38e.player.global_position = main38e.boss.global_position + main38e.boss.global_transform.basis.x * 3.0
	await _wait_frames(40)
	_check(main38e.player.hp >= main38e.player.max_hp, "v15: a sidestep dodges the narrow thrust")
	main38e.queue_free()

	# Double slam: a floor shock -- jumping it is the answer.
	var main38f := await _fresh_main()
	main38f.debug_start_battle("ignis")
	main38f.start_battle()
	main38f.boss._skill_timer = 99999.0
	main38f.boss._melee_cooldown = 99999.0
	main38f.player.global_position = main38f.boss.global_position + Vector3(3.5, 0.1, 0)
	main38f.boss._melee_kinds = ["double"]
	main38f.boss._begin_melee_windup(0.5)
	await _wait_frames(45)
	_check(main38f.player.hp < main38f.player.max_hp, "v15: the double slam hits a grounded player")
	main38f.player.hp = main38f.player.max_hp
	main38f.player.global_position = main38f.boss.global_position + Vector3(3.5, 1.6, 0)
	await _wait_frames(3)
	main38f.boss._melee_kinds = ["double"]
	main38f.boss._begin_melee_windup(0.05)
	await _wait_frames(10)
	_check(main38f.player.hp >= main38f.player.max_hp, "v15: an airborne player is not in the floor shock")
	main38f.queue_free()

	# Breath: the lane is the telegraph; it hits inside the fan,
	# spares the side, and a dodge inside it feeds NO steal layer.
	var main38g := await _fresh_main()
	main38g.debug_start_battle("ignis")
	main38g.start_battle()
	main38g.boss._skill_timer = 99999.0
	main38g.boss._melee_cooldown = 99999.0
	main38g.player.global_position = main38g.boss.global_position + Vector3(6.0, 0.1, 0)
	main38g.boss.debug_special("breath")
	_check(main38g.boss.motion_state() == "breath_tele", "v15: breath opens with its lane telegraph")
	await _wait_frames(30)
	var bring := main38g.boss.telegraph_timing_radius()
	main38g.boss._breath_timer = 0.06
	await _wait_frames(2)
	var bring2 := main38g.boss.telegraph_timing_radius()
	_check(bring > bring2 and absf(bring2 - 4.3) < 0.6, "v15: the breath timing ring lands on the lane reach (%.2f)" % bring2)
	await _wait_frames(30)
	_check(main38g.player.hp < main38g.player.max_hp, "v15: standing in the lane burns")
	main38g.player.hp = main38g.player.max_hp
	main38g.player.global_position = main38g.boss.global_position + Vector3(6.0, 0.1, 0)
	main38g.boss.debug_special("breath")
	# The direction locked at the start: stepping out of the lane
	# during the telegraph is the dodge.
	main38g.player.global_position = main38g.boss.global_position + Vector3(0, 0.1, 6.0)
	await _wait_frames(70)
	_check(main38g.player.hp >= main38g.player.max_hp, "v15: beside the lane is safe")
	main38g.player.global_position = main38g.boss.global_position + Vector3(6.0, 0.1, 0)
	main38g.boss.debug_special("breath")
	main38g.player.try_dodge()
	main38g.boss._breath_timer = 0.01
	await _wait_frames(5)
	_check(main38g.player.hp >= main38g.player.max_hp, "v15: dodging the ignition avoids the breath")
	_check(main38g.counter_count == 0 and int(main38g.variations[0]["layers"][0]["count"]) == 0,
		"v15: the breath feeds no steal layer (specials contract)")
	main38g.queue_free()

	# Leap thrust: the landing circle locks; leaving it is the dodge.
	var main38h := await _fresh_main()
	main38h.debug_start_battle("volt")
	main38h.start_battle()
	main38h.boss._skill_timer = 99999.0
	main38h.boss._melee_cooldown = 99999.0
	main38h.player.global_position = main38h.boss.global_position + Vector3(7.0, 0.1, 0)
	main38h.boss.debug_special("leap")
	_check(main38h.boss.motion_state() == "leap_windup", "v15: the leap opens with its crouch")
	_check(absf(main38h.boss.telegraph_radius() - 2.3) < 0.01, "v15: the leap telegraphs its landing radius")
	await _wait_frames(80)
	_check(main38h.player.hp < main38h.player.max_hp, "v15: staying in the circle takes the landing")
	main38h.player.hp = main38h.player.max_hp
	main38h.player.global_position = main38h.boss.global_position + Vector3(7.0, 0.1, 0)
	main38h.boss.debug_special("leap")
	var guard38 := 0
	while main38h.boss.motion_state() != "leap_air" and guard38 < 60:
		await _wait_frames(1)
		guard38 += 1
	main38h.player.global_position = main38h.boss.global_position + Vector3(-6.0, 0.1, 0)
	await _wait_frames(60)
	_check(main38h.player.hp >= main38h.player.max_hp, "v15: leaving the locked circle dodges the leap")
	main38h.queue_free()

	# Feints: delay stretches the REAL windup; cancel trades the
	# charge for a strike telegraph and never charges at all.
	var main38i := await _fresh_main()
	main38i.debug_start_battle("volt")
	main38i.start_battle()
	main38i.boss._skill_timer = 99999.0
	main38i.boss._melee_cooldown = 99999.0
	main38i.player.global_position = main38i.boss.global_position + Vector3(10, 0.1, 0)
	main38i.boss.debug_force_feint("delay")
	main38i.boss._begin_charge(true)
	_check(main38i.boss._charge_windup_duration >= 1.0, "v15: the delay feint stretches the windup (%.2f)" % main38i.boss._charge_windup_duration)
	guard38 = 0
	while main38i.boss.motion_state() != "charge" and guard38 < 140:
		await _wait_frames(1)
		guard38 += 1
	_check(main38i.boss.motion_state() == "charge", "v15: the delayed charge still launches")
	main38i.queue_free()
	var main38j := await _fresh_main()
	main38j.debug_start_battle("volt")
	main38j.start_battle()
	main38j.boss._skill_timer = 99999.0
	main38j.boss._melee_cooldown = 99999.0
	main38j.player.global_position = main38j.boss.global_position + Vector3(10, 0.1, 0)
	main38j.boss.debug_force_feint("cancel")
	main38j.boss._begin_charge(true)
	var saw_charge38 := false
	var saw_cast38 := false
	guard38 = 0
	while guard38 < 110:
		await _wait_frames(1)
		guard38 += 1
		if main38j.boss.motion_state() == "charge":
			saw_charge38 = true
		if main38j.boss.motion_state() == "cast":
			saw_cast38 = true
	_check(saw_cast38 and not saw_charge38, "v15: the cancel feint becomes a strike telegraph, never a charge")
	main38j.queue_free()

	# Pull & repel: the drag moves a standing player, the blast
	# punishes whoever rode it in, running out escapes both.
	var main38k := await _fresh_main()
	main38k.debug_start_battle("gravia")
	main38k.start_battle()
	main38k.boss._skill_timer = 99999.0
	main38k.boss._melee_cooldown = 99999.0
	main38k.player.global_position = main38k.boss.global_position + Vector3(5.0, 0.1, 0)
	main38k.boss.debug_special("pull")
	_check(main38k.boss.motion_state() == "pull_warn", "v15: the pull opens with its warning ring")
	await _wait_frames(125)
	_check(main38k.player.hp < main38k.player.max_hp, "v15: riding the drag into the blast hurts")
	_check(main38k.counter_count == 0, "v15: the pull feeds no steal layer (specials contract)")
	main38k.player.hp = main38k.player.max_hp
	main38k.player.global_position = main38k.boss.global_position + Vector3(5.0, 0.1, 0)
	main38k.boss.debug_special("pull")
	for i in 26:
		await _wait_frames(5)
		main38k.player.global_position = main38k.boss.global_position + Vector3(8.5, 0.1, 0)
	_check(main38k.player.hp >= main38k.player.max_hp, "v15: running out escapes the drag and the blast")
	main38k.queue_free()

	# Special selection: band, cooldown and no-repeat are rules,
	# not dice -- all three refuse deterministically.
	var main38l := await _fresh_main()
	main38l.debug_start_battle("ignis")
	main38l.start_battle()
	main38l.boss._attack_cds.clear()
	main38l.boss._last_special = ""
	_check(not main38l.boss._try_special(3.0), "v15: the breath stays out of its band (too close)")
	_check(not main38l.boss._try_special(15.0), "v15: the breath stays out of its band (too far)")
	main38l.boss._set_cd("breath", 5.0)
	_check(not main38l.boss._try_special(7.0), "v15: a special respects its cooldown")
	main38l.boss._attack_cds.clear()
	main38l.boss._last_special = "breath"
	_check(not main38l.boss._try_special(7.0), "v15: the same special never repeats back to back")
	main38l.queue_free()

	# Gravia's throw variants: heavy stays reflectable and hits
	# harder over a wider mark; shards never reflect.
	var main38m := await _fresh_main()
	main38m.debug_start_battle("gravia")
	main38m.start_battle()
	main38m.boss._skill_timer = 99999.0
	main38m.boss._melee_cooldown = 99999.0
	var area38: float = main38m.boss.get_area_damage()
	main38m.player.global_position = main38m.boss.global_position + Vector3(6.0, 0.1, 0)
	main38m.boss.debug_throw_variant("heavy")
	_check(absf(main38m.boss.telegraph_radius() - 2.3 * 1.45) < 0.05, "v15: the heavy throw telegraphs its wider mark")
	main38m.boss._fire_skill()
	await _wait_frames(2)
	var heavy38 = main38m.boss.get_active_rubble()
	_check(heavy38 != null and heavy38.can_reflect and absf(heavy38.land_damage - area38 * 1.5) < 0.1,
		"v15: the heavy chunk is reflectable and lands harder")
	main38m.boss._dismiss_rubbles()
	await _wait_frames(2)
	main38m.boss.debug_throw_variant("scatter")
	main38m.boss._fire_skill()
	await _wait_frames(2)
	var shards_ok := main38m.boss._active_rubbles.size() >= 3
	for r in main38m.boss._active_rubbles:
		if (r as Rubble).can_reflect:
			shards_ok = false
	_check(shards_ok, "v15: the scatter throws three shards and none can be reflected")
	main38m.boss.debug_throw_variant("rain")
	main38m.boss._fire_skill()
	await _wait_frames(2)
	var rain38 = main38m.boss._active_rubbles[main38m.boss._active_rubbles.size() - 1] as Rubble
	_check(not rain38.can_reflect and absf(rain38.land_radius - 1.5) < 0.01, "v15: a rain shard is small and unreflectable")
	main38m.boss._begin_telegraph()
	main38m.boss._fire_skill()
	await _wait_frames(2)
	var plain38 = main38m.boss._active_rubbles[main38m.boss._active_rubbles.size() - 1] as Rubble
	_check(plain38.can_reflect and absf(plain38.land_damage - area38) < 0.1,
		"v15: the plain throw (the rank I teacher) is unchanged")
	main38m.queue_free()

	# Mob signatures: kinds per frame, the knight's chain, the
	# colossus slam's safe back, the caster's shove, residue.
	for fr in ["imp", "knight", "colossus"]:
		for pat in ["chase", "cast", "charge"]:
			var ms := EnemyData.mob_spec(fr, "flame", pat)
			_check(float(ms["leap_windup"]) >= 0.45 and float(ms["bash_windup"]) >= 0.45
				and float(ms["thrust_windup"]) >= 0.45 and float(ms["slam_windup"]) >= 0.45
				and float(ms["shove_windup"]) >= 0.45,
				"v15: every new mob windup obeys the 0.45 s floor (%s/%s)" % [fr, pat])
	_check(String(EnemyData.mob_spec("imp", "none", "chase")["melee_kind"]) == "slash", "v15: the imp's melee is the slash")
	_check(String(EnemyData.mob_spec("knight", "none", "chase")["melee_kind"]) == "bash", "v15: the knight's melee is the shield bash")
	_check(String(EnemyData.mob_spec("colossus", "none", "chase")["melee_kind"]) == "slam", "v15: the colossus melee is the ground slam")
	_check(bool(EnemyData.mob_spec("imp", "flame", "chase")["residue"]) and not bool(EnemyData.mob_spec("imp", "none", "chase")["residue"]),
		"v15: only attribute cores leave residue")
	var main38n := await _fresh_main()
	var knight := Mob.new()
	knight.spec = EnemyData.mob_spec("knight", "none", "chase")
	knight.position = Vector3(-6, 0.1, 0)
	main38n.add_child(knight)
	knight.target = main38n.player
	main38n.player.global_position = knight.global_position + Vector3(0, 0, 1.5)
	knight._face_target()
	knight._begin_melee()
	_check(knight.last_attack_kind() == "bash", "v15: the knight opens with the bash")
	guard38 = 0
	while knight.last_attack_kind() != "thrust" and guard38 < 90:
		await _wait_frames(1)
		guard38 += 1
	_check(knight.last_attack_kind() == "thrust", "v15: the bash chains into the thrust")
	_check(main38n.player.hp < main38n.player.max_hp, "v15: the bash connects on a standing player")
	guard38 = 0
	while knight.motion_state() == "melee_windup" and guard38 < 60:
		await _wait_frames(1)
		guard38 += 1
	await _wait_frames(3)
	knight.take_damage(99999.0)  # clear the stage for the next act
	# The imp leaps; the flame core leaves its residue behind.
	var imp := Mob.new()
	imp.spec = EnemyData.mob_spec("imp", "flame", "chase")
	imp.position = Vector3(6, 0.1, 0)
	main38n.add_child(imp)
	imp.target = main38n.player
	main38n.player.hp = main38n.player.max_hp
	main38n.player.global_position = imp.global_position + Vector3(3.5, 0, 0)
	imp._begin_leap()
	_check(imp.motion_state() == "leap_windup", "v15: the imp leap opens with its crouch windup")
	guard38 = 0
	while imp.motion_state() != "chase" and guard38 < 120:
		await _wait_frames(1)
		guard38 += 1
	_check(main38n.player.hp < main38n.player.max_hp, "v15: the leap slash lands on a player who stays")
	_check(imp.residue_active(), "v15: the flame imp leaves a burning residue")
	imp.take_damage(99999.0)
	# The colossus slam is frontal: stepping behind during the
	# windup is safe (the aim locked at the windup's start).
	var colo := Mob.new()
	colo.spec = EnemyData.mob_spec("colossus", "none", "chase")
	colo.position = Vector3(0, 0.1, -6)
	main38n.add_child(colo)
	colo.target = main38n.player
	main38n.player.hp = main38n.player.max_hp
	main38n.player.global_position = colo.global_position + Vector3(0, 0, 2.0)
	colo._face_target()
	colo._begin_melee()
	await _wait_frames(5)
	main38n.player.global_position = colo.global_position + colo.global_transform.basis.z * 2.0
	guard38 = 0
	while colo.motion_state() == "melee_windup" and guard38 < 80:
		await _wait_frames(1)
		guard38 += 1
	await _wait_frames(3)
	_check(main38n.player.hp >= main38n.player.max_hp, "v15: behind the colossus the slam cannot reach")
	colo.take_damage(99999.0)
	# The caster shoves a point-blank hero away.
	var caster38 := Mob.new()
	caster38.spec = EnemyData.mob_spec("imp", "flame", "cast")
	caster38.position = Vector3(0, 0.1, 6)
	main38n.add_child(caster38)
	main38n.player.global_position = caster38.global_position + Vector3(1.5, 0, 0)
	caster38.activate(main38n.player)
	guard38 = 0
	while caster38.last_attack_kind() != "shove" and guard38 < 90:
		await _wait_frames(1)
		guard38 += 1
	_check(caster38.last_attack_kind() == "shove", "v15: the caster answers point-blank with a shove")
	guard38 = 0
	while caster38.motion_state() == "melee_windup" and guard38 < 60:
		await _wait_frames(1)
		guard38 += 1
	await _wait_frames(3)
	_check(main38n.player.global_position.distance_to(caster38.global_position) > 2.4,
		"v15: the shove pushes the hero back out")
	main38n.queue_free()

	# The form's recasts alternate pillar / breath (the boss's own
	# two mouth techniques, mirrored by the stolen style).
	var main38o := await _fresh_main()
	main38o.debug_start_battle("ignis", ["ignis_form"])
	main38o.start_battle()
	main38o.boss._skill_timer = 99999.0
	main38o.boss._melee_cooldown = 99999.0
	main38o.player.try_skill_slot(0)
	_check(main38o.player.is_formed(), "v15: the form still activates")
	await _wait_frames(80)
	main38o.player.try_skill_slot(0)  # first recast: the pillar
	await _wait_frames(60)
	var form_hp38: float = main38o.boss.hp
	await _wait_frames(80)
	var fwd38: Vector3 = -main38o.player.global_transform.basis.z
	fwd38.y = 0.0
	main38o.boss.global_position = main38o.player.global_position + fwd38.normalized() * 5.0 + Vector3(0, 0.1, 0)
	main38o.player.try_skill_slot(0)  # second recast: the breath
	await _wait_frames(10)
	_check(main38o.boss.hp < form_hp38, "v15: the form's second recast breathes fire on the boss in front")
	main38o.queue_free()
	await _wait_frames(3)

	# --- Test 39: v16 skeletal hero, animation states, VFX gate ------------
	var main39 := await _fresh_main()
	main39.debug_start_battle("volt", ["storm_judgment", "flame_dash"])
	main39.start_battle()
	main39.boss._skill_timer = 99999.0
	main39.boss._melee_cooldown = 99999.0
	_check(main39.player.is_skeletal(), "v16: the skeletal hero model is in use")
	_check(await _wait_anim(main39.player, "Locomotion", 90), "v16: animation rests in the locomotion hub")
	Input.action_press("move_forward")
	await _wait_frames(30)
	_check(main39.player.anim_state() == "Locomotion", "v16: running stays in the locomotion blend")
	_check(main39.player._planar_speed > 1.0, "v16: the blend is driven by real planar speed")
	Input.action_release("move_forward")
	await _wait_frames(20)
	main39.player.try_attack()
	_check(await _wait_anim(main39.player, "Attack1", 12), "v16: the first swing plays Attack1")
	main39.player.try_attack()  # buffered
	_check(await _wait_anim(main39.player, "Attack2", 40), "v16: the chained swing plays Attack2")
	_check(await _wait_anim(main39.player, "Locomotion", 120), "v16: the combo returns to locomotion")
	main39.player.try_dodge()
	_check(await _wait_anim(main39.player, "Dodge", 12), "v16: dodging plays the roll state")
	await _wait_frames(40)
	main39.player.try_jump()
	_check(await _wait_anim(main39.player, "Jump", 12), "v16: jumping plays the jump state")
	await _wait_frames(50)
	_check(main39.player.anim_state() in ["Fall", "Locomotion"], "v16: the fall (or landing) follows the jump")
	var land_guard := 0
	while main39.player.is_airborne() and land_guard < 60:
		await _wait_frames(2)
		land_guard += 2
	main39.player.try_skill_slot(0)  # storm judgment: a cast
	_check(await _wait_anim(main39.player, "Cast", 12), "v16: an orb/judgment skill plays the cast state")
	var cd_guard := 0  # the skill cooldown is shared across slots
	while main39.player._skill_cooldown > 0.0 and cd_guard < 400:
		await _wait_frames(2)
		cd_guard += 2
	main39.player.try_skill_slot(1)  # flame dash: a dash
	_check(await _wait_anim(main39.player, "Dash", 20), "v16: a dash skill plays the dash state")
	await _wait_frames(50)
	main39.player.take_damage(3.0)
	_check(await _wait_anim(main39.player, "Hurt", 12), "v16: taking a hit plays the hurt state")
	await _wait_frames(40)
	# VFX accent gate: Forward+ only, and every load is guarded.
	_check(Boss.vfx_accents_enabled() == (RenderingServer.get_current_rendering_method() == "forward_plus"),
		"v16: VFX accents gate on Forward+ only")
	var kids39: int = main39.get_child_count()
	main39.boss._spawn_vfx_accent("res://Vefects/no_such_file.tscn", Vector3.ZERO, 0.1, true)
	_check(main39.get_child_count() == kids39, "v16: a missing accent path is a safe no-op")
	main39.boss._spawn_vfx_accent(Boss.ZAP_ACCENT_PATH, main39.boss.global_position, 0.5, true)
	var expect39: bool = Boss.vfx_accents_enabled() and ResourceLoader.exists(Boss.ZAP_ACCENT_PATH)
	_check((main39.get_child_count() > kids39) == expect39, "v16: the zap accent spawns exactly when the gate is open")
	main39.player.take_damage(99999.0)
	_check(await _wait_anim(main39.player, "Death", 12), "v16: death plays the death state")
	main39.queue_free()
	await _wait_frames(3)

	# --- Test 40: v17 enemy skeleton standardisation ---------------------
	# One standard skeleton + one shared in-place clip library for
	# every enemy; gameplay timings and steal conditions unchanged
	# (the whole suite above is the condition contract).
	var lib40 := EnemyAnim.library()
	_check(lib40 != null, "v17: shared enemy animation library loads")
	var clips_ok := lib40 != null
	var in_place := true
	if lib40 != null:
		for clip in EnemyAnim.CLIPS:
			if not lib40.has_animation(clip):
				clips_ok = false
			else:
				var a40 := lib40.get_animation(clip)
				for t in a40.get_track_count():
					if a40.track_get_type(t) == Animation.TYPE_POSITION_3D:
						in_place = false
	_check(clips_ok, "v17: every clip slot exists in the shared library")
	_check(in_place, "v17: clips are in-place (no translation tracks)")
	_check(EnemyAnim.mixamo_to_standard("mixamorig:LeftArm") == "LeftUpperArm",
		"v17: Mixamo LeftArm maps to LeftUpperArm")
	_check(EnemyAnim.mixamo_to_standard("mixamorig:RightUpLeg") == "RightUpperLeg",
		"v17: Mixamo RightUpLeg maps to RightUpperLeg")
	_check(EnemyAnim.mixamo_to_standard("mixamorig:Spine2") == "Chest",
		"v17: Mixamo Spine2 maps to Chest")
	var bmap40 := EnemyAnim.make_bone_map()
	_check(bmap40.get_skeleton_bone_name("Hips") == "Hips"
		and bmap40.get_skeleton_bone_name("LeftUpperArm") == "LeftUpperArm",
		"v17: BoneMap covers the humanoid profile names")
	for frame40 in ["colossus", "knight", "imp", "float"]:
		_check(EnemyData.frame_model(frame40, "flame") != "",
			"v17: frame %s has a skeletal shell" % frame40)
	var main40 := await _fresh_main()
	main40.debug_start_battle("ignis")
	main40.start_battle()
	await _wait_frames(5)
	_check(main40.boss.is_skeletal(), "v17: ignis is skeletal")
	var bones40: Array = main40.boss.skeleton_bone_names()
	bones40.sort()
	var want40: Array = EnemyAnim.BONES.duplicate()
	want40.sort()
	_check(bones40 == want40, "v17: ignis carries exactly the standard bones")
	var sk40: Skeleton3D = main40.boss._skel
	_check(sk40.get_bone_name(sk40.get_bone_parent(sk40.find_bone("Chest"))) == "Spine",
		"v17: Chest hangs under Spine")
	_check(sk40.get_bone_name(sk40.get_bone_parent(sk40.find_bone("RightLowerArm"))) == "RightUpperArm",
		"v17: LowerArm hangs under UpperArm (elbow split)")
	_check(sk40.get_bone_name(sk40.get_bone_parent(sk40.find_bone("Prop_WeaponR"))) == "RightHand",
		"v17: weapon prop bone hangs under RightHand")
	# Cast clip starts with the telegraph; impact-synced by design.
	main40.boss._skill_timer = 99999.0
	main40.player.global_position = main40.boss.global_position + Vector3(6, 0.1, 0)
	main40.boss._begin_telegraph()
	_check(main40.boss.anim_state() == "cast", "v17: telegraph plays the cast clip")
	main40.boss._fire_skill()
	# Melee clip + part core riding the arm bone.
	main40.player.global_position = main40.boss.global_position + Vector3(2.5, 0.1, 0)
	var part_before: Vector3 = main40.boss.part_positions()["arm_r"]
	main40.boss._melee_kinds = ["slam"]
	main40.boss._melee_chain_left = 1
	main40.boss._begin_melee_windup(0.5)
	_check(main40.boss.anim_state() in ["slam", "slam_l"],
		"v17: melee windup plays the slam clip")
	await _wait_frames(18)
	var part_after: Vector3 = main40.boss.part_positions()["arm_r"]
	_check(part_before.distance_to(part_after) > 0.15,
		"v17: arm part core follows the arm bone (moved %.2f)" % part_before.distance_to(part_after))
	# Core shutters still hinge open on exposure.
	var cover_rot0: float = main40.boss._cover_r.rotation.y
	main40.boss.set_core_exposed(true)
	await _wait_frames(40)
	_check(absf(main40.boss._cover_r.rotation.y - cover_rot0) > 0.3,
		"v17: core shutters swing open on the skeletal shell")
	# Enrage roar (presentation only; stats flip as before).
	main40.boss.hp = main40.boss.max_hp
	main40.boss.enraged = false
	main40.boss._was_enraged = false
	main40.boss._state = Boss.State.CHASE
	main40.boss.take_damage(main40.boss.max_hp * 0.55)
	var roar_seen := false
	for i in 30:
		await _wait_frames(1)
		if main40.boss.anim_state() == "roar":
			roar_seen = true
			break
	_check(roar_seen, "v17: enrage plays the roar clip")
	main40.queue_free()
	await _wait_frames(3)
	# Gravia: hover idle, down, get-up.
	var main41 := await _fresh_main()
	main41.debug_start_battle("gravia")
	main41.start_battle()
	await _wait_frames(5)
	_check(main41.boss.is_skeletal(), "v17: gravia is skeletal")
	_check(main41.boss.anim_state() in ["hover", "walk", "idle"],
		"v17: gravia hovers on the shared library")
	main41.boss._enter_downed()
	var down_seen := await _wait_process_until(
		func() -> bool: return main41.boss.anim_state() == "down", 60)
	_check(down_seen, "v17: toppled gravia plays down")
	main41.boss._downed_timer = 0.01
	var getup_seen := await _wait_process_until(
		func() -> bool: return main41.boss.anim_state() == "getup", 240)
	_check(getup_seen, "v17: gravia gets up with the getup clip")
	# Mobs: knight (new shell), imp caster, colossus/float frames.
	var knight40 := Mob.new()
	knight40.spec = EnemyData.mob_spec("knight", "lightning", "chase")
	knight40.position = Vector3(3, 0.1, 0)
	main41.add_child(knight40)
	await _wait_frames(3)
	_check(knight40.is_skeletal(), "v17: knight mob has a skeletal shell (no primitives)")
	var kbones: Array = knight40.skeleton_bone_names()
	kbones.sort()
	_check(kbones == want40, "v17: knight mob carries the standard bones")
	knight40.activate(main41.player)
	knight40.global_position = main41.player.global_position + Vector3(1.5, 0.1, 0)
	knight40._face_target()
	knight40._begin_melee("bash")
	_check(knight40.anim_state() == "bash", "v17: knight shield bash plays bash")
	knight40._strike()
	_check(knight40.anim_state() == "thrust", "v17: bash chains into the thrust clip")
	var caster40 := Mob.new()
	caster40.spec = EnemyData.mob_spec("imp", "flame", "cast")
	caster40.position = Vector3(-3, 0.1, 0)
	main41.add_child(caster40)
	await _wait_frames(3)
	_check(caster40.is_skeletal(), "v17: imp caster is skeletal")
	caster40.activate(main41.player)
	caster40._begin_cast()
	_check(caster40.anim_state() == "cast", "v17: imp cast plays the cast clip")
	caster40.take_damage(99999.0)
	_check(caster40.anim_state() == "death", "v17: mob death plays the death clip")
	for frame41 in ["colossus", "float"]:
		var brute40 := Mob.new()
		brute40.spec = EnemyData.mob_spec(frame41, "gravity", "chase")
		brute40.position = Vector3(0, 0.1, 5)
		main41.add_child(brute40)
		await _wait_frames(3)
		_check(brute40.is_skeletal(), "v17: %s-frame mob is skeletal" % frame41)
		brute40.queue_free()
		await _wait_frames(2)
	main41.queue_free()
	await _wait_frames(3)

	# ---- 46. v19 scenery LOD + weathering detail + form shell
	var main42 := await _fresh_main()
	var lod42: Dictionary = main42.lod_stats()
	_check(int(lod42.get("meshes", 0)) > 200,
		"v19: scenery LOD classified the arena+road meshes (%d)" % int(lod42.get("meshes", 0)))
	_check(int(lod42.get("detail", 0)) > 40,
		"v19: small detail culls past 30m (%d meshes)" % int(lod42.get("detail", 0)))
	_check(int(lod42.get("mid", 0)) > 20,
		"v19: mid props cull past 54m (%d meshes)" % int(lod42.get("mid", 0)))
	_check(int(lod42.get("kept", 0)) > 20,
		"v19: architecture and guide glow always draw (%d meshes)" % int(lod42.get("kept", 0)))
	_check(main42.detail_instance_count() >= 350,
		"v19: chips/ash scatter is MultiMesh detail (%d instances)" % main42.detail_instance_count())
	main42.debug_start_battle("ignis", ["ignis_form"])
	main42.start_battle()
	main42.boss._skill_timer = 99999.0
	main42.boss._melee_cooldown = 99999.0
	_check(not main42.player.form_shell_visible(), "v19: form shell hidden before transforming")
	main42.player.try_skill_slot(0)
	await _wait_frames(3)
	_check(main42.player.is_formed(), "v19: form still activates for 12s")
	_check(main42.player.form_shell_visible(),
		"v19: ignis form wears the dedicated colossus shell, hero hidden")
	_check(main42.player.form_shell_clip() in ["roar", "idle", "walk", "run"],
		"v19: form shell is posed by the shared enemy clips (%s)" % main42.player.form_shell_clip())
	main42.player.global_position = main42.boss.global_position + Vector3(0, 0.1, 2.2)
	main42.player.try_attack()
	await _wait_process_until(
		func() -> bool: return main42.player.form_shell_clip() in ["slash", "slash_l", "slam"], 90)
	_check(main42.player.form_shell_clip() in ["slash", "slash_l", "slam"],
		"v19: formed combo swings the shell (%s)" % main42.player.form_shell_clip())
	main42.player._form_t = 0.05
	await _wait_frames(15)
	_check(not main42.player.form_shell_visible(), "v19: shell comes off when the form expires")
	# Knight shield carries the readability rim.
	var knight42 := Mob.new()
	knight42.spec = EnemyData.mob_spec("knight", "flame", "chase")
	knight42.position = Vector3(3, 0.1, 3)
	main42.add_child(knight42)
	await _wait_frames(3)
	var shield_rim := false
	for m42 in knight42._body_mats:
		if (m42 as StandardMaterial3D).rim_enabled and (m42 as StandardMaterial3D).rim >= 0.4:
			shield_rim = true
	_check(shield_rim, "v19: knight shield carries the strong attribute rim")
	main42.queue_free()
	await _wait_frames(3)

	# ---- 47. v20 mid-bosses + codex screen
	var cinder_spec := EnemyData.enemy_spec("cinder_knight")
	_check(cinder_spec["frame_id"] == "knight" and cinder_spec["core_id"] == "flame" \
			and cinder_spec["pattern_id"] == "orbit",
		"v20: cinder knight is knight x flame x orbit")
	var storm_spec := EnemyData.enemy_spec("storm_imp")
	_check(storm_spec["frame_id"] == "imp" and storm_spec["core_id"] == "lightning" \
			and bool(storm_spec["has_charge"]),
		"v20: storm imp is imp x lightning x storm with a charge")
	for mid in EnemyData.MID_BOSSES:
		_check(EnemyData.variations_for(mid).size() == 2,
			"v20: %s offers two steal variations" % mid)
		_check(EnemyData.road_waves(mid).size() == 3,
			"v20: %s road rehearses in three encounters" % mid)
		_check(not EnemyData.parts_for(mid).is_empty(),
			"v20: %s has a breakable part core" % mid)
	_check(EnemyData.codex_entries().size() == 6, "v22: codex catalogues six huntable enemies incl. sovereign")
	var main43 := await _fresh_main()
	main43.open_codex()
	_check(main43.hud.is_codex_visible() and main43.hud.codex_entry_count() == 6,
		"v22: codex screen opens from the map with six entries")
	main43.close_codex()
	_check(not main43.hud.is_codex_visible() and main43.phase == StealMain.Phase.MAP,
		"v20: codex closes back to the hunting map")
	# Shield-core route: break the part, kill, steal rank II only.
	main43.debug_start_battle("cinder_knight")
	main43.start_battle()
	main43.boss._skill_timer = 99999.0
	main43.boss._melee_cooldown = 99999.0
	_check(main43.boss.part_positions().has("arm_l"), "v20: cinder shield core is targetable")
	main43.boss.damage_part("arm_l", 99999.0)
	_check(main43.boss.part_is_broken("arm_l"), "v20: cinder shield core breaks")
	main43.boss.take_damage(99999.0)
	_check(main43.phase == StealMain.Phase.WON and "ember_brand" in main43.player.skill_ids,
		"v20: breaking the shield steals the ember brand")
	_check("ember_step" not in main43.player.skill_ids,
		"v20: mid-boss still grants only one skill per fight")
	var cinder_rec: Dictionary = main43._codex_enemy_record("cinder_knight")
	_check(bool(cinder_rec.get("seen", false)) and int(cinder_rec.get("defeated", 0)) >= 1 \
			and int(cinder_rec.get("stolen_count", 0)) >= 1,
		"v20: codex records cinder seen / defeated / stolen")
	main43.queue_free()
	await _wait_frames(3)
	# Counter route at imp speed.
	var main44 := await _fresh_main()
	main44.debug_start_battle("storm_imp")
	main44.start_battle()
	main44.boss._skill_timer = 99999.0
	main44.boss._melee_cooldown = 99999.0
	await _counter_charge_once(main44)
	await _wait_frames(30)
	await _counter_charge_once(main44)
	_check(main44.steal_ready, "v20: two counter-stops expose the storm imp core")
	main44.boss.take_damage(99999.0)
	_check("spark_hop" in main44.player.skill_ids, "v20: counter route steals the spark hop")
	main44.queue_free()
	await _wait_frames(3)
	# New stolen skills actually fire through the equip slots.
	var main45 := await _fresh_main()
	main45.debug_start_battle("cinder_knight", ["ember_step", "spark_hop", "ember_brand", "thunder_chain"])
	main45.start_battle()
	main45.boss._skill_timer = 99999.0
	main45.boss._melee_cooldown = 99999.0
	for slot45 in 4:
		main45.player._skill_cooldown = 0.0
		main45.player._skill_timer = 0.0
		main45.player._drop_phase = ""
		main45.player.try_skill_slot(slot45)
		_check(main45.player._skill_cooldown > 0.0,
			"v20: mid-boss skill in slot %d activates" % slot45)
		await _wait_frames(20)
	# Weathering patch: irregular fan, rim alpha fades to zero.
	var patch45 := main45._ground_patch(main45, Vector3(0, 0.2, 0), 1.2, 0.6, 20.0,
		main45._weather_mats()["wet"])
	var patch_arrays: Array = (patch45.mesh as ArrayMesh).surface_get_arrays(0)
	var patch_colors: PackedColorArray = patch_arrays[Mesh.ARRAY_COLOR]
	var min_alpha := 1.0
	var max_alpha := 0.0
	for pc in patch_colors:
		min_alpha = minf(min_alpha, pc.a)
		max_alpha = maxf(max_alpha, pc.a)
	_check(min_alpha <= 0.001 and max_alpha > 0.2,
		"v20: weathering patch rim fades out instead of ending as a disc")
	main45.queue_free()
	await _wait_frames(3)

	# ---- 48. v21 signatures, lock-on, strong attack, gamepad map
	var main46 := await _fresh_main()
	main46.debug_start_battle("volt")
	main46.start_battle()
	main46.boss._skill_timer = 99999.0
	main46.boss._melee_cooldown = 99999.0
	_check(main46.player.find_child("SignatureSilhouette", true, false) != null,
		"v21: hero carries the hood/cape/back-sigil signature")
	_check(main46.boss.find_child("SignatureSilhouette", true, false) != null,
		"v21: boss carries its family signature silhouette")
	for action46 in ["strong_attack", "lock_on", "part_cycle"]:
		_check(InputMap.has_action(action46), "v21: input action %s exists" % action46)
	var joy_events := 0
	for ev46 in InputMap.action_get_events("attack"):
		if ev46 is InputEventJoypadButton:
			joy_events += 1
	_check(joy_events >= 1, "v21: gamepad button is mapped to attack")
	var axis_events := 0
	for ev46 in InputMap.action_get_events("move_forward"):
		if ev46 is InputEventJoypadMotion:
			axis_events += 1
	_check(axis_events >= 1, "v21: left stick axis is mapped to movement")
	main46.player.global_position = main46.boss.global_position + Vector3(0, 0.1, 2.4)
	main46.player.toggle_lock_on()
	_check(main46.player.lock_target_node() == main46.boss,
		"v21: lock-on acquires the boss")
	main46.player.cycle_lock_part()
	_check(main46.player.locked_part_id() != "",
		"v21: part cycle moves the lock onto a breakable part (%s)" % main46.player.locked_part_id())
	var locked_part := main46.player.locked_part_id()
	var part_hp_before := main46.boss.part_hp(locked_part)
	main46.player.try_strong_attack()
	_check(main46.player.is_strong_attacking(), "v21: strong attack starts")
	# Deterministic: advance the strong clock directly instead of
	# waiting wall-clock frames (the v20 flake class).
	main46.player._update_strong(0.40)
	_check(main46.boss.part_hp(locked_part) < part_hp_before,
		"v21: strong attack breaks into the locked part")
	main46.player._update_strong(0.30)
	_check(not main46.player.is_strong_attacking(), "v21: strong attack recovers")
	main46.player.toggle_lock_on()
	_check(main46.player.lock_target_node() == null, "v21: lock-on releases")
	# Steal signature strands build and show.
	main46._start_steal_fx(main46.boss.core_world_position(), false)
	_check(main46._steal_strands.size() == 5,
		"v21: steal signature builds five light strands")
	_check((main46._steal_strands[0] as MeshInstance3D).visible,
		"v21: steal strands are visible during the flow")
	main46.queue_free()
	await _wait_frames(3)
	var mob46 := Mob.new()
	mob46.spec = EnemyData.mob_spec("knight", "flame", "chase")
	var host46 := Node3D.new()
	add_child(host46)
	host46.add_child(mob46)
	await _wait_frames(3)
	_check(mob46.find_child("SignatureSilhouette", true, false) != null,
		"v21: road mob carries its frame signature")
	host46.queue_free()
	await _wait_frames(3)

	# v21 wild gimmick: missed steal -> curse of the boss's habit.
	var main47 := await _fresh_main()
	main47.debug_start_battle("ignis")
	main47.start_battle()
	main47.boss._skill_timer = 99999.0
	main47.boss._melee_cooldown = 99999.0
	main47.boss.take_damage(99999.0)
	_check(main47.phase == StealMain.Phase.MISSED and main47.curse_id() == "flame",
		"v21: missed steal leaves the flame curse (%s)" % main47.curse_id())
	# Curse erupts deterministically and can be weaponised.
	main47.phase = StealMain.Phase.BATTLE
	main47.player.input_enabled = true
	main47.player.hp = main47.player.max_hp
	var curse_mob := Mob.new()
	curse_mob.spec = EnemyData.mob_spec("imp", "none", "chase")
	curse_mob.position = main47.player.global_position + Vector3(1.0, 0.1, 0)
	main47.add_child(curse_mob)
	await _wait_frames(2)
	var curse_mob_hp := curse_mob.hp
	main47._curse_t = 0.0
	main47._update_curse(0.01)  # telegraph locks at hero feet
	_check(not main47._curse_pending.is_empty(), "v21: curse telegraphs before erupting")
	main47.player.global_position += Vector3(6, 0, 0)  # step out: fair, dodgeable
	main47._update_curse(0.9)  # erupt
	_check(curse_mob.hp < curse_mob_hp, "v21: curse burst damages enemies lured into it")
	_check(main47.player.hp == main47.player.max_hp, "v21: curse does not hit a hero who left the ring")
	main47.queue_free()
	await _wait_frames(3)


	# ---- v22: six-battle run, final boss, pressure, usurp, synergies
	_check(StealMain.RUN_STAGES == 6, "v22: run is six battles")
	var sov := EnemyData.enemy_spec("sovereign")
	_check(sov["base_id"] == "sovereign" and sov["skill_id"] == "void_ward", "v22: sovereign offers the void ward")
	var main48 := await _fresh_main()
	_check(main48.hud.title_visible(), "v22: title screen opens the run")
	main48.hud.hide_title()
	for g in ["flame_dash", "lightning_lance", "gravity_orb", "ember_step", "spark_hop"]:
		main48.player.unlock_skill(g)
	_check(main48.player.skill_ids.size() == 5 and main48.player.equipped_ids.size() == 4,
		"v22: owned skills exceed the four equip slots before the final")
	_check(EnemyData.active_synergies(main48.player.equipped_ids).size() >= 3,
		"v22: element synergies live in a mixed build")
	main48.debug_start_battle("sovereign")
	main48.start_battle()
	main48.boss._skill_timer = 99999.0
	main48.boss._melee_cooldown = 99999.0
	# Hunger pressure: waiting without damaging the boss stacks hunger.
	main48._hunger_t = 17.0
	main48._update_hunger(0.01)
	_check(main48.boss.hunger_stacks >= 2, "v22: waiting feeds core hunger (%d)" % main48.boss.hunger_stacks)
	main48._on_damage_dealt(1.0, Vector3.ZERO, "normal", main48.boss)
	_check(main48.boss.hunger_stacks == 0, "v22: attacking resets hunger")
	# Usurp: the sovereign steals an equipped skill back for a while.
	var eq_before := main48.player.equipped_ids.size()
	main48._usurp_t = 0.0
	main48._update_usurp(0.01)
	_check(main48.player.equipped_ids.size() == eq_before - 1 and main48._usurped_skill != "",
		"v22: sovereign steals an equipped skill back")
	_check(main48.player.skill_ids.size() == 5, "v22: usurped skill stays owned")
	main48._usurp_return_t = 0.0
	main48._update_usurp(0.01)
	_check(main48.player.equipped_ids.size() == eq_before, "v22: usurped skill returns")
	# Pause/settings overlay.
	main48._toggle_pause()
	_check(main48.hud.pause_visible() and get_tree().paused, "v22: pause overlay opens and pauses")
	main48._toggle_pause()
	_check(not get_tree().paused, "v22: pause resumes")
	main48.queue_free()
	await _wait_frames(3)

	print("RESULT: passes=%d failures=%d" % [_passes, _failures])
	get_tree().quit(1 if _failures > 0 else 0)

## Poll a condition on process frames (animation drivers run in
## _process, so physics-frame waits can miss clip changes).
func _wait_process_until(cond: Callable, guard: int) -> bool:
	for i in guard:
		if cond.call():
			return true
		await get_tree().process_frame
	return cond.call()

func _fresh_main() -> StealMain:
	var m := _make_main()
	m.road_enabled = false  # legacy boss tests jump straight to the boss
	await _wait_frames(3)
	return m

## One just dodge through the boss's area skill (the test-2 pattern).
func _just_dodge_once(m: StealMain) -> void:
	m.player.global_position = m.boss.global_position + Vector3(3, 0.1, 0)
	m.boss._begin_telegraph()
	m.player.try_dodge()
	m.boss._fire_skill()
	await _wait_frames(80)  # outlast the dodge cooldown (slow-mo stretches it)

## One counter-stop of the boss's charge (the test-10 pattern).
func _counter_charge_once(m: StealMain) -> void:
	m.player.global_position = m.boss.global_position + Vector3(10, 0.1, 0)
	m.boss._begin_charge()
	var guard := 0
	while m.boss.motion_state() != "charge" and guard < 90:
		await _wait_frames(2)
		guard += 2
	m.boss.take_damage(5.0)

## One rubble reflection against Gravia: she throws, the player
## chases the rubble down and bats it back with a real swing held
## toward it, then waits for the counter to land.
func _reflect_once(m: StealMain) -> void:
	var before := m.counter_count
	m.player.hp = m.player.max_hp
	m.player.global_position = m.boss.global_position + Vector3(3, 0.1, 0)
	m.boss._begin_telegraph()
	m.boss._fire_skill()
	await _wait_frames(5)
	var rubble := m.boss.get_active_rubble()
	if rubble == null:
		return
	Input.action_press("move_forward")  # input wins over the soft assist
	m.player.try_attack()
	var guard := 0
	while is_instance_valid(rubble) and not rubble.is_reflected() and guard < 40:
		var rp := rubble.global_position
		m.player.global_position = Vector3(rp.x, 0.1, rp.z + 1.3)
		m.player.hp = m.player.max_hp
		await _wait_frames(2)
		guard += 2
	Input.action_release("move_forward")
	guard = 0
	while m.counter_count == before and guard < 120:
		await _wait_frames(2)
		guard += 2
	await _wait_frames(30)  # let the combo finish before the next throw

## Poll the skeletal AnimationTree until it reaches a state (the
## state machine travels during tree processing, so state checks
## after a gameplay call are asynchronous by a few frames).
func _wait_anim(p: Player, state: String, max_frames: int) -> bool:
	var g := 0
	while p.anim_state() != state and g < max_frames:
		await _wait_frames(1)
		g += 1
	return p.anim_state() == state

## One air attack against the boss: step in south of her, jump,
## swing at the rise, and wait to land before the next one.
func _air_hit_once(m: StealMain) -> void:
	m.player.hp = m.player.max_hp
	m.player.global_position = m.boss.global_position + Vector3(0, 0.1, 2.0)
	var g := 0
	while not m.player.is_on_floor() and g < 60:
		await _wait_frames(2)
		g += 2
	m.player.try_jump()
	await _wait_frames(6)
	m.player.try_attack()
	await _wait_frames(16)
	var guard := 0
	while m.player.is_airborne() and guard < 90:
		await _wait_frames(2)
		guard += 2
	await _wait_frames(20)  # attack-end cooldown

## The airborne killing blow: the boss is already at death's door;
## jump beside her and finish her from the air.
func _air_kill(m: StealMain) -> void:
	m.player.hp = m.player.max_hp
	m.player.global_position = m.boss.global_position + Vector3(0, 0.1, 2.0)
	var g := 0
	while not m.player.is_on_floor() and g < 60:
		await _wait_frames(2)
		g += 2
	m.player.try_jump()
	await _wait_frames(6)
	m.player.try_attack()
	await _wait_frames(20)
