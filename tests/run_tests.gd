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
	# --- Test 1: scene builds, actors exist -------------------------------
	var main := await _fresh_main()
	_check(main.player != null, "player exists")
	_check(main.boss != null, "boss exists")
	_check(main.phase == StealMain.Phase.INTRO, "starts in INTRO")
	_check(main.counter_count == 0, "counter starts at 0")

	# --- Test 2: 3 just dodges -> steal ready -> kill -> WON + skill ------
	main.start_battle()
	_check(main.phase == StealMain.Phase.BATTLE, "battle starts")
	main.boss._skill_timer = 99999.0  # manual driving only
	for i in 3:
		await _wait_frames(45)  # let dodge cooldown expire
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
	main8.debug_goto_battle(1)
	_check(main8.boss.enemy_id == "volt", "battle 2 is volt")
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
	main9.debug_goto_battle(1)
	main9.start_battle()
	main9.boss.take_damage(99999.0)
	_check(main9.phase == StealMain.Phase.MISSED, "volt killed without conditions -> MISSED")
	_check("lightning_dash" not in main9.player.skill_ids, "lightning dash is lost for the run")
	main9.queue_free()

	# ---- 12. ignis II: rank II needs BOTH layers
	var main10 := await _fresh_main()
	main10.choose_route("elite")
	_check(main10.boss.enemy_id == "ignis_ii", "elite route opens with ignis II")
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

	# ---- 13. two-battle progression keeps stolen skills
	var main11 := await _fresh_main()
	main11.start_battle()
	main11.boss._skill_timer = 99999.0
	main11.boss._melee_cooldown = 99999.0
	for i in 3:
		main11.player.global_position = main11.boss.global_position + Vector3(3, 0.1, 0)
		main11.boss._begin_telegraph()
		main11.player.try_dodge()
		main11.boss._fire_skill()
		await _wait_frames(2)
	main11.boss.take_damage(99999.0)
	_check(main11.phase == StealMain.Phase.WON, "battle 1 won")
	main11.next_battle()
	_check(main11.battle_index == 1 and main11.boss.enemy_id == "volt", "advanced to battle 2 (volt)")
	_check(main11.phase == StealMain.Phase.INTRO, "battle 2 starts at disclosure")
	_check("flame_dash" in main11.player.skill_ids, "stolen skill carries into battle 2")
	main11.queue_free()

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
	main12.debug_goto_battle(1)  # volt, road enabled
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

	print("RESULT: passes=%d failures=%d" % [_passes, _failures])
	get_tree().quit(1 if _failures > 0 else 0)

func _fresh_main() -> StealMain:
	var m := _make_main()
	m.road_enabled = false  # legacy boss tests jump straight to the boss
	await _wait_frames(3)
	return m
