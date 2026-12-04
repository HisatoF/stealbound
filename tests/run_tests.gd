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
	add_child(m)
	return m

func _run() -> void:
	# --- Test 1: a run opens on the branch map ----------------------------
	var main0 := await _fresh_main()
	_check(main0.player != null, "player exists")
	_check(main0.phase == StealMain.Phase.MAP, "run starts on the branch map")
	_check(main0.current_options == ["ignis", "volt"], "stage 1 offers ignis or volt")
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
	await _wait_frames(30)  # let the last dodge motion finish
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
	_check((volt_spec["conditions"] as Array).size() == 2, "volt has two condition layers")
	_check(volt_spec["frame_id"] == EnemyData.enemy_spec("ignis")["frame_id"], "volt shares the colossus frame with ignis")
	_check(EnemyData.enemy_spec("ignis_ii")["skill_id"] == "flame_dash_2", "ignis II grants the rank II flame dash")
	var combo := Boss.new()
	combo.spec = EnemyData.compose("knight", "flame", "siege", 1)
	add_child(combo)
	_check(combo.max_hp > 0.0, "arbitrary part combination builds a boss")
	combo.queue_free()

	# ---- 10. volt: full steal path (strikes x2 + counter x1)
	var main8 := await _fresh_main()
	main8.debug_start_battle("volt", ["flame_dash"])
	_check(main8.boss.enemy_id == "volt", "debug jump sets up volt")
	main8.start_battle()
	main8.boss._skill_timer = 99999.0
	main8.boss._melee_cooldown = 99999.0
	for i in 2:
		main8.player.global_position = main8.boss.global_position + Vector3(3, 0.1, 0)
		main8.boss._begin_telegraph()
		main8.player.try_dodge()
		main8.boss._fire_skill()
		await _wait_frames(2)
	_check(not main8.steal_ready, "strikes alone do not complete volt's layers")
	main8.player.global_position = main8.boss.global_position + Vector3(10, 0.1, 0)
	main8.boss._begin_charge()
	await _wait_frames(60)
	_check(main8.boss.motion_state() == "charge", "volt enters the charge")
	main8.boss.take_damage(5.0)
	_check(main8.boss.motion_state() == "stagger", "a hit during the charge stops it (stagger)")
	_check(main8.steal_ready, "counter fills the last layer: steal ready")
	main8.boss.take_damage(99999.0)
	_check(main8.phase == StealMain.Phase.WON, "volt killed while ready -> WON")
	_check(main8.player.has_skill and "lightning_dash" in main8.player.skill_ids, "lightning dash stolen")
	main8.player.try_skill()
	_check(main8.player._skill_cooldown > 0.0, "lightning dash activates")
	main8.queue_free()

	# ---- 11. volt missed: killed without the counter -> lost
	var main9 := await _fresh_main()
	main9.debug_start_battle("volt", ["flame_dash"])
	main9.start_battle()
	main9.boss.take_damage(99999.0)
	_check(main9.phase == StealMain.Phase.MISSED, "volt killed without conditions -> MISSED")
	_check("lightning_dash" not in main9.player.skill_ids, "lightning dash is lost for the run")
	main9.queue_free()

	# ---- 12. ignis II: rank II needs BOTH layers
	var main10 := await _fresh_main()
	main10.debug_start_battle("ignis_ii")
	_check(main10.boss.enemy_id == "ignis_ii", "debug jump sets up ignis II")
	main10.start_battle()
	main10.boss._skill_timer = 99999.0
	main10.boss._melee_cooldown = 99999.0
	for i in 3:
		main10.player.global_position = main10.boss.global_position + Vector3(3, 0.1, 0)
		main10.boss._begin_telegraph()
		main10.player.try_dodge()
		main10.boss._fire_skill()
		await _wait_frames(2)
	_check(not main10.steal_ready, "pillar layer alone is not enough at rank II")
	for i in 2:
		main10.player.global_position = main10.boss.global_position + Vector3(2.5, 0.1, 0)
		main10.player.try_dodge()
		main10._on_boss_melee_struck(main10.boss.global_position)
		await _wait_frames(60)  # outlast the dodge cooldown even through slow motion
	_check(main10.steal_ready, "melee layer completes ignis II: steal ready")
	main10.boss.take_damage(99999.0)
	_check(main10.phase == StealMain.Phase.WON, "ignis II killed while ready -> WON")
	_check("flame_dash_2" in main10.player.skill_ids, "rank II flame dash stolen")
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
	_check(main11.current_options == ["gravia", "volt_ii"], "stage 2 offers gravia or the unchosen boss's elite")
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
	_check(main11.current_options == ["volt_ii"], "final stage is the unfought boss's elite")
	main11.choose_branch("volt_ii")
	main11.start_battle()
	main11.boss._skill_timer = 99999.0
	main11.boss._melee_cooldown = 99999.0
	for i in 3:
		await _just_dodge_once(main11)
	_check(not main11.steal_ready, "volt II strikes alone do not complete the layers")
	await _counter_charge_once(main11)
	_check(main11.steal_ready, "volt II counter completes the layers")
	main11.boss.take_damage(99999.0)
	_check(main11.phase == StealMain.Phase.WON, "final battle won")
	_check(main11.player.skill_ids.size() == 3, "three skills held by run end")
	main11.advance_run()
	_check(main11.phase == StealMain.Phase.RUN_END, "run ends on the summary")
	_check(main11.run_results.size() == 3, "summary records all three battles")
	_check(int(main11.codex["flame_dash"]["stolen"]) >= 1, "codex records the stolen flame dash")
	_check(int(main11.codex["gravity_orb"]["stolen"]) >= 1, "codex records the stolen gravity orb")
	main11.queue_free()
	await _wait_frames(3)

	# ---- 14. road sections: mobs from the same factory, then the boss
	_check(EnemyData.road_waves("ignis").size() == 2, "ignis road has two encounters")
	_check(EnemyData.road_waves("volt").size() == 2, "volt road has two encounters")
	var has_charger := false
	for w in EnemyData.road_waves("volt"):
		for parts in w:
			if parts["pattern"] == "charge":
				has_charger = true
	_check(has_charger, "volt road includes a charger (counter practice)")
	var mspec := EnemyData.mob_spec("imp", "lightning", "charge")
	_check(float(mspec["max_hp"]) > 0.0 and float(mspec["charge_speed"]) > 0.0, "mob spec composes from parts")
	_check(String(mspec["skill_id"]) == "", "mobs carry no steal skill yet (future expansion)")

	var main12 := await _make_main()
	await _wait_frames(3)
	main12.debug_start_battle("volt")  # volt, road enabled
	main12.start_battle()
	_check(main12.phase == StealMain.Phase.ROAD, "battle opens with the road section")
	_check(main12._mobs.size() == 1, "first encounter spawns")
	_check(main12.boss.target == null, "boss waits while the road is fought")
	# Encounter 1: a lightning caster rehearsing the boss's strike.
	var caster: Mob = main12._mobs[0]
	main12.player.global_position = caster.global_position + Vector3(2.0, 0.1, 0)
	var hp_cast := main12.player.hp
	caster._begin_cast()
	caster._fire_cast()
	_check(main12.player.hp < hp_cast, "mob caster's mini strike damages the player")
	for mob in main12._mobs.duplicate():
		mob.take_damage(99999.0)
	_check(main12._mobs.size() == 2, "second encounter spawns after the first falls")
	# Encounter 2: counter the charger's charge, like the boss's.
	var charger: Mob = null
	for mob in main12._mobs:
		if mob.spec["pattern_id"] == "charge":
			charger = mob
	_check(charger != null, "charger present in encounter 2")
	main12.player.take_damage(20.0)
	var hp_road := main12.player.hp
	main12.player.global_position = charger.global_position + Vector3(-10, 0.1, 0)
	charger._begin_charge_windup()
	await _wait_frames(50)
	_check(charger.motion_state() == "charge", "charger enters its charge")
	charger.take_damage(1.0)
	_check(charger.motion_state() == "stagger", "a hit stops the mob charge (counter practice)")
	for mob in main12._mobs.duplicate():
		mob.take_damage(99999.0)
	_check(main12.phase == StealMain.Phase.BATTLE, "clearing the road starts the boss fight")
	_check(main12.player.hp > hp_road, "player HP is restored for the boss")
	_check(main12.boss.target != null, "boss activates after the road")
	main12.queue_free()

	# ---- 15. branching data: exclusivity of the hunting map
	_check(EnemyData.branch_options([]) == ["ignis", "volt"], "stage 1 branches ignis / volt")
	_check(EnemyData.branch_options(["ignis"]) == ["gravia", "volt_ii"], "after ignis: gravia or volt elite")
	_check(EnemyData.branch_options(["volt"]) == ["gravia", "ignis_ii"], "after volt: gravia or ignis elite")
	_check(EnemyData.branch_options(["ignis", "gravia"]) == ["volt_ii"], "final is the unfought volt elite")
	_check(EnemyData.branch_options(["volt", "gravia"]) == ["ignis_iii"], "final is the unfought ignis elite")
	_check(EnemyData.branch_options(["ignis", "volt"]) == ["gravia_ii"], "final is the unfought gravia elite")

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
	await _wait_frames(90)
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
	var mob_w := Mob.new()
	mob_w.spec = EnemyData.mob_spec("imp", "none", "chase")
	mob_w.position = Vector3(-2.2, 0.1, 0)
	main15.add_child(mob_w)
	await _wait_frames(2)
	main15.player.global_position = Vector3(0, 0.1, 0)
	var e_hp := mob_e.hp
	var w_hp := mob_w.hp
	Input.action_press("move_right")
	main15.player.try_attack()
	_check(absf(angle_difference(main15.player._facing, 3.0 * PI / 2.0)) < 0.05, "swing 1 turns toward the held direction (east)")
	await _wait_frames(14)
	_check(mob_e.hp < e_hp, "swing 1 hits the eastern enemy")
	main15.player.try_attack()  # buffered into stage 2
	Input.action_release("move_right")
	Input.action_press("move_left")
	await _wait_frames(26)
	_check(absf(angle_difference(main15.player._facing, PI / 2.0)) < 0.05, "swing 2 re-aims to the new direction (west)")
	await _wait_frames(14)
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

	print("RESULT: passes=%d failures=%d" % [_passes, _failures])
	get_tree().quit(1 if _failures > 0 else 0)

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
