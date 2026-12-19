extends Node
## Registers every input action in code, in one place.
## Autoloaded as `GameInput`, so other scripts use e.g. `GameInput.MOVE_LEFT`.
## Keys use physical positions, so WASD works on any keyboard layout.

const MOVE_LEFT := &"move_left"
const MOVE_RIGHT := &"move_right"
const MOVE_UP := &"move_up"
const MOVE_DOWN := &"move_down"

const STICK_DEADZONE := 0.2


func _enter_tree() -> void:
	_bind(MOVE_LEFT, [KEY_A, KEY_LEFT], JOY_AXIS_LEFT_X, -1.0)
	_bind(MOVE_RIGHT, [KEY_D, KEY_RIGHT], JOY_AXIS_LEFT_X, 1.0)
	_bind(MOVE_UP, [KEY_W, KEY_UP], JOY_AXIS_LEFT_Y, -1.0)
	_bind(MOVE_DOWN, [KEY_S, KEY_DOWN], JOY_AXIS_LEFT_Y, 1.0)


func _bind(action: StringName, keys: Array[Key], axis: JoyAxis, axis_direction: float) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, STICK_DEADZONE)

	for key in keys:
		var key_event := InputEventKey.new()
		key_event.physical_keycode = key
		InputMap.action_add_event(action, key_event)

	var stick_event := InputEventJoypadMotion.new()
	stick_event.axis = axis
	stick_event.axis_value = axis_direction
	InputMap.action_add_event(action, stick_event)
