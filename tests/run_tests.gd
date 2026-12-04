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

	print("RESULT: passes=%d failures=%d" % [_passes, _failures])
	get_tree().quit(1 if _failures > 0 else 0)

func _fresh_main() -> StealMain:
	var m := _make_main()
	await _wait_frames(3)
	return m
