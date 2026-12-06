extends Node
## Registers all gameplay input actions at runtime.
## Keyboard/mouse layout (touch UI feeds the same Player methods directly):
##   Move: WASD / Arrow keys        Attack: J / Left mouse
##   Strong: I                      Lock-on: Tab / Middle mouse
##   Part cycle: V                  Dodge: Space / K / Right mouse
##   Jump: U                        Skill 1-4: Q/E/R/F (L = skill 1)
## Gamepad (v21, standard layout):
##   Left stick move, X attack, Y strong, B dodge, A jump,
##   RB/LB/RT/LT skills 1-4, R3 lock-on, L3 part cycle, D-pad move.

func _init() -> void:
	_add_key_action("move_left", [KEY_A, KEY_LEFT])
	_add_key_action("move_right", [KEY_D, KEY_RIGHT])
	_add_key_action("move_forward", [KEY_W, KEY_UP])
	_add_key_action("move_back", [KEY_S, KEY_DOWN])
	_add_key_action("attack", [KEY_J])
	_add_key_action("strong_attack", [KEY_I])
	_add_key_action("lock_on", [KEY_TAB])
	_add_key_action("part_cycle", [KEY_V])
	_add_key_action("dodge", [KEY_SPACE, KEY_K])
	_add_key_action("jump", [KEY_U])
	_add_key_action("skill", [KEY_Q, KEY_L])
	_add_key_action("skill2", [KEY_E])
	_add_key_action("skill3", [KEY_R])
	_add_key_action("skill4", [KEY_F])
	_add_mouse_action("attack", MOUSE_BUTTON_LEFT)
	_add_mouse_action("dodge", MOUSE_BUTTON_RIGHT)
	_add_mouse_action("lock_on", MOUSE_BUTTON_MIDDLE)
	_add_joy_button("attack", JOY_BUTTON_X)
	_add_joy_button("strong_attack", JOY_BUTTON_Y)
	_add_joy_button("dodge", JOY_BUTTON_B)
	_add_joy_button("jump", JOY_BUTTON_A)
	_add_joy_button("skill", JOY_BUTTON_RIGHT_SHOULDER)
	_add_joy_button("skill2", JOY_BUTTON_LEFT_SHOULDER)
	_add_joy_axis("skill3", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_add_joy_axis("skill4", JOY_AXIS_TRIGGER_LEFT, 1.0)
	_add_joy_button("lock_on", JOY_BUTTON_RIGHT_STICK)
	_add_joy_button("part_cycle", JOY_BUTTON_LEFT_STICK)
	_add_joy_button("move_left", JOY_BUTTON_DPAD_LEFT)
	_add_joy_button("move_right", JOY_BUTTON_DPAD_RIGHT)
	_add_joy_button("move_forward", JOY_BUTTON_DPAD_UP)
	_add_joy_button("move_back", JOY_BUTTON_DPAD_DOWN)
	_add_joy_axis("move_left", JOY_AXIS_LEFT_X, -1.0)
	_add_joy_axis("move_right", JOY_AXIS_LEFT_X, 1.0)
	_add_joy_axis("move_forward", JOY_AXIS_LEFT_Y, -1.0)
	_add_joy_axis("move_back", JOY_AXIS_LEFT_Y, 1.0)
	for action in ["move_left", "move_right", "move_forward", "move_back"]:
		InputMap.action_set_deadzone(action, 0.22)

func _ensure(action: StringName) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)

func _add_key_action(action: StringName, keys: Array) -> void:
	_ensure(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)

func _add_mouse_action(action: StringName, button: MouseButton) -> void:
	_ensure(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)

func _add_joy_button(action: StringName, button: JoyButton) -> void:
	_ensure(action)
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)

func _add_joy_axis(action: StringName, axis: JoyAxis, value: float) -> void:
	_ensure(action)
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	InputMap.action_add_event(action, ev)
