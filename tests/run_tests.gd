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
	main6.boss.skill_fired.connect(func(_c: Vector3, _r: float) -> void: fires[0] += 1)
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

	print("RESULT: passes=%d failures=%d" % [_passes, _failures])
	get_tree().quit(1 if _failures > 0 else 0)

func _fresh_main() -> StealMain:
	var m := _make_main()
	await _wait_frames(3)
	return m
