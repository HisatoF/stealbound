extends Node
## Registers all gameplay input actions at runtime.
## Keyboard/mouse layout (touch UI feeds the same Player methods directly):
##   Move: WASD / Arrow keys        Attack: J / Left mouse
##   Dodge: Space / K / Right mouse Jump: U
##   Skill 1: Q / L   Skill 2: E   Skill 3: R   Skill 4: F

func _init() -> void:
	_add_key_action("move_left", [KEY_A, KEY_LEFT])
	_add_key_action("move_right", [KEY_D, KEY_RIGHT])
	_add_key_action("move_forward", [KEY_W, KEY_UP])
	_add_key_action("move_back", [KEY_S, KEY_DOWN])
	_add_key_action("attack", [KEY_J])
	_add_key_action("dodge", [KEY_SPACE, KEY_K])
	_add_key_action("jump", [KEY_U])
	_add_key_action("skill", [KEY_Q, KEY_L])
	_add_key_action("skill2", [KEY_E])
	_add_key_action("skill3", [KEY_R])
	_add_key_action("skill4", [KEY_F])
	_add_mouse_action("attack", MOUSE_BUTTON_LEFT)
	_add_mouse_action("dodge", MOUSE_BUTTON_RIGHT)

func _add_key_action(action: StringName, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)

func _add_mouse_action(action: StringName, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)
