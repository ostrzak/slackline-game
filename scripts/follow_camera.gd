extends Camera3D

const DEFAULT_OFFSET := Vector3(2.28, 2.18, 3.96)
const MIN_PITCH := deg_to_rad(-5.0)
const MAX_PITCH := deg_to_rad(80.0)
const MIN_DISTANCE := 2.3
const MAX_DISTANCE := 10.0
const MOUSE_ORBIT_SPEED := 0.006
const PAD_ORBIT_STEP := deg_to_rad(10.0)
const ZOOM_FACTOR := 0.88

var _yaw := 0.0
var _pitch := 0.0
var _distance := 0.0


func _ready() -> void:
	_reset_view()


func follow(follow_z: float) -> void:
	var center := Vector3(0.0, 1.29, follow_z - 0.34)
	var horizontal := cos(_pitch) * _distance
	position = center + Vector3(sin(_yaw) * horizontal, sin(_pitch) * _distance, cos(_yaw) * horizontal)
	look_at(center, Vector3.UP)


func handle_input(event: InputEvent) -> bool:
	if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0:
		_orbit(Vector2(event.screen_relative.x, -event.screen_relative.y) * MOUSE_ORBIT_SPEED)
		return true
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				var direction := 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
				_zoom(direction * (event.factor if event.factor > 0.0 else 1.0))
				return true
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_HOME:
		_reset_view()
		return true
	if event is InputEventJoypadButton and Input.is_joy_button_pressed(event.device, JOY_BUTTON_RIGHT_STICK):
		return _handle_pad_button(event)
	return false


func _handle_pad_button(event: InputEventJoypadButton) -> bool:
	if not event.pressed:
		return false
	match event.button_index:
		JOY_BUTTON_DPAD_LEFT:
			_orbit(Vector2.LEFT * PAD_ORBIT_STEP)
		JOY_BUTTON_DPAD_RIGHT:
			_orbit(Vector2.RIGHT * PAD_ORBIT_STEP)
		JOY_BUTTON_DPAD_UP:
			_orbit(Vector2(0.0, PAD_ORBIT_STEP))
		JOY_BUTTON_DPAD_DOWN:
			_orbit(Vector2(0.0, -PAD_ORBIT_STEP))
		JOY_BUTTON_X:
			_zoom(1.0)
		JOY_BUTTON_B:
			_zoom(-1.0)
		JOY_BUTTON_A:
			_reset_view()
		_:
			return false
	return true


func _orbit(angles: Vector2) -> void:
	_yaw = wrapf(_yaw + angles.x, -PI, PI)
	_pitch = clampf(_pitch + angles.y, MIN_PITCH, MAX_PITCH)


func _zoom(steps: float) -> void:
	_distance = clampf(_distance * pow(ZOOM_FACTOR, steps), MIN_DISTANCE, MAX_DISTANCE)


func _reset_view() -> void:
	_yaw = atan2(DEFAULT_OFFSET.x, DEFAULT_OFFSET.z)
	_pitch = atan2(DEFAULT_OFFSET.y, Vector2(DEFAULT_OFFSET.x, DEFAULT_OFFSET.z).length())
	_distance = DEFAULT_OFFSET.length()
