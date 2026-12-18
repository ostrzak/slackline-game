extends RefCounted

const STICK_DEADZONE := 0.13
const TRIGGER_DEADZONE := 0.05

var gamepad_prompts := false
var bumpers := 0
var dpad_x := 0
var spread_change := 0
var turn_presses: Array[int] = []
var dpad_y := 0
var reset_requested := false
var course_requested := false
var jump_prep_requested := false
var recover_requested := false
var dev_settings_requested := false
var confirm_requested := false

var _device := -1


func _init() -> void:
	_find_device()
	gamepad_prompts = _device >= 0


func handle(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		_handle_key(event.physical_keycode)
	elif event is InputEventJoypadButton and event.pressed:
		_device = event.device
		gamepad_prompts = true
		_handle_button(event.button_index)
	elif event is InputEventJoypadMotion and absf(event.axis_value) > 0.22:
		_device = event.device
		gamepad_prompts = true


func _handle_key(key: int) -> void:
	match key:
		KEY_Q:
			bumpers |= 1
		KEY_O:
			bumpers |= 2
		KEY_LEFT:
			dpad_x -= 1
			turn_presses.append(-1)
		KEY_RIGHT:
			dpad_x += 1
			turn_presses.append(1)
		KEY_MINUS:
			spread_change -= 1
		KEY_EQUAL:
			spread_change += 1
		KEY_UP:
			dpad_y += 1
		KEY_DOWN:
			dpad_y -= 1
		KEY_R:
			reset_requested = true
		KEY_C:
			course_requested = true
		KEY_F:
			jump_prep_requested = true
		KEY_SPACE:
			recover_requested = true
		KEY_P:
			dev_settings_requested = true
		KEY_ENTER, KEY_KP_ENTER:
			confirm_requested = true
		KEY_W, KEY_A, KEY_S, KEY_D, KEY_I, KEY_J, KEY_K, KEY_L, KEY_Z, KEY_M:
			pass
		_:
			return
	gamepad_prompts = false


func _handle_button(button: int) -> void:
	match button:
		JOY_BUTTON_LEFT_SHOULDER:
			bumpers |= 1
		JOY_BUTTON_RIGHT_SHOULDER:
			bumpers |= 2
		JOY_BUTTON_LEFT_STICK, JOY_BUTTON_RIGHT_STICK:
			jump_prep_requested = true
		JOY_BUTTON_DPAD_LEFT:
			dpad_x -= 1
			spread_change -= 1
		JOY_BUTTON_DPAD_RIGHT:
			dpad_x += 1
			spread_change += 1
		JOY_BUTTON_DPAD_UP:
			dpad_y += 1
		JOY_BUTTON_DPAD_DOWN:
			dpad_y -= 1
		JOY_BUTTON_Y:
			reset_requested = true
		JOY_BUTTON_X:
			turn_presses.append(-1)
		JOY_BUTTON_B:
			turn_presses.append(1)
		JOY_BUTTON_BACK:
			course_requested = true
		JOY_BUTTON_START:
			dev_settings_requested = true
		JOY_BUTTON_A:
			confirm_requested = true
			recover_requested = true


func refresh_device() -> void:
	var connected := Input.get_connected_joypads()
	if not connected.has(_device):
		var before := _device
		_find_device()
		if before != _device:
			gamepad_prompts = _device >= 0


func _find_device() -> void:
	var connected := Input.get_connected_joypads()
	_device = -1 if connected.is_empty() else connected[0]


func stick(side: int) -> Vector2:
	var digital := _keys(KEY_A, KEY_D, KEY_S, KEY_W) if side == 0 else _keys(KEY_J, KEY_L, KEY_K, KEY_I)
	if digital != Vector2.ZERO or _device < 0:
		return digital

	var horizontal := JOY_AXIS_LEFT_X if side == 0 else JOY_AXIS_RIGHT_X
	var vertical := JOY_AXIS_LEFT_Y if side == 0 else JOY_AXIS_RIGHT_Y
	var raw := Vector2(Input.get_joy_axis(_device, horizontal), -Input.get_joy_axis(_device, vertical))
	return remap_stick(raw)


static func remap_stick(raw: Vector2) -> Vector2:
	var length := raw.length()
	if length <= STICK_DEADZONE:
		return Vector2.ZERO
	return raw / length * clampf(inverse_lerp(STICK_DEADZONE, 1.0, length), 0.0, 1.0)


func trigger(side: int) -> float:
	var key := KEY_Z if side == 0 else KEY_M
	if Input.is_physical_key_pressed(key):
		return 1.0
	if _device < 0:
		return 0.0
	var axis := JOY_AXIS_TRIGGER_LEFT if side == 0 else JOY_AXIS_TRIGGER_RIGHT
	return clampf(inverse_lerp(TRIGGER_DEADZONE, 1.0, Input.get_joy_axis(_device, axis)), 0.0, 1.0)


func _keys(left: int, right: int, back: int, forward: int) -> Vector2:
	var stick := Vector2(
		float(Input.is_physical_key_pressed(right)) - float(Input.is_physical_key_pressed(left)),
		float(Input.is_physical_key_pressed(forward)) - float(Input.is_physical_key_pressed(back))
	).limit_length()
	return stick * 0.55 if Input.is_physical_key_pressed(KEY_SHIFT) else stick


func clear_presses() -> void:
	bumpers = 0
	dpad_x = 0
	spread_change = 0
	turn_presses.clear()
	dpad_y = 0
	reset_requested = false
	course_requested = false
	jump_prep_requested = false
	recover_requested = false
	dev_settings_requested = false
	confirm_requested = false
