extends Camera3D

enum Setting { YAW, PITCH, ZOOM, PAN_X, PAN_Y }

const DEFAULT_OFFSET := Vector3(2.28, 2.18, 3.96)
const LIMITS := [Vector2(-180.0, 180.0), Vector2(0.0, 80.0), Vector2(0.51, 2.20),
	Vector2(-3.0, 3.0), Vector2(-1.2, 1.2)]
const STEPS := [1.0, 1.0, 0.01, 0.05, 0.05]
const LABELS := ["Orbit left / right", "Orbit up / down", "Zoom", "Pan left / right", "Pan up / down"]
const FORMATS := ["%.0f°", "%.0f°", "%.2f×", "%.2f m", "%.2f m"]

var _settings: Array[float] = []


func _ready() -> void:
	reset_view()


func follow(follow_z: float, facing: Basis) -> void:
	# Keep the chosen orbit and look-ahead relative to the athlete throughout the pivot.
	var yaw := deg_to_rad(_settings[Setting.YAW])
	var pitch := deg_to_rad(_settings[Setting.PITCH])
	var back := facing * Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	var right := Vector3.UP.cross(back).normalized()
	var up := back.cross(right)
	var center := Vector3(0.0, 1.29, follow_z) - facing.z * 0.34
	center += right * _settings[Setting.PAN_X] + up * _settings[Setting.PAN_Y]
	position = center + back * DEFAULT_OFFSET.length() / _settings[Setting.ZOOM]
	look_at(center, Vector3.UP)


func settings() -> Array[float]:
	return _settings.duplicate()


func set_adjustment(value: float, index: int) -> void:
	var bounds: Vector2 = LIMITS[index]
	_settings[index] = clampf(value, bounds.x, bounds.y)


func reset_view() -> void:
	_settings = [
		rad_to_deg(atan2(DEFAULT_OFFSET.x, DEFAULT_OFFSET.z)),
		rad_to_deg(atan2(DEFAULT_OFFSET.y, Vector2(DEFAULT_OFFSET.x, DEFAULT_OFFSET.z).length())),
		1.0, 0.0, 0.0
	]
