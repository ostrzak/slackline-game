extends RefCounted

const Walker = preload("res://scripts/walker.gd")
const CAPTURE_SECONDS := 5

var _physics_hz := Engine.physics_ticks_per_second
var _tick := 0
var _run := 1
var _frames: Array[Dictionary] = []


func start_run() -> void:
	_run += 1


func duration() -> float:
	return float(_frames.size()) / _physics_hz


func record(
	walker: Walker, left: Vector2, right: Vector2, left_trigger: float, right_trigger: float, bumpers: int,
	recover_requested := false, turn_presses: Array[int] = []
) -> void:
	_tick += 1
	var mapped_left := walker.map_stick(left)
	var mapped_right := walker.map_stick(right)
	var feet: Array[Dictionary] = []
	for foot in walker.feet:
		feet.append({
			"planted": foot.planted,
			"station_m": foot.station,
			"sole_m": _xyz(foot.sole),
			"load_n": foot.load,
			"flex": foot.flex,
			"trigger_brace": foot.brace,
			"plant_buffer_s": foot.plant_request_time,
			"pressure_point_m": _xyz(foot.pressure_point) if foot.planted else null,
			"line_velocity_m_s": _xyz(walker.line.velocity_at(foot.station)) if foot.planted else null,
			"feedback": foot.feedback if foot.feedback_time > 0.0 else ""
		})
	if _frames.size() >= _physics_hz * CAPTURE_SECONDS:
		_frames.pop_front()
	_frames.append({
		"tick": _tick,
		"run": _run,
		"support": "rail" if walker.line.rigid else "slackline",
		"mode": Walker.Mode.keys()[walker.mode],
		"jump_prepared": walker.jump_prepared,
		"landing_feet": walker.landing_feet,
		"manual_landing": walker.manual_landing,
		"brace_strength": walker.brace_strength,
		"recovery": Walker.Recovery.keys()[walker.recovery],
		"tension_n": walker.line.pretension,
		"line_midpoint_m": _xyz(walker.line.point_at(walker.line.span * 0.5)),
		"line_midpoint_velocity_m_s": _xyz(walker.line.velocity_at(walker.line.span * 0.5)),
		"phase": Walker.Phase.keys()[walker.phase],
		"heading": walker.heading,
		"body_relative_steering": true,
		"stance": walker.stance,
		"turn_direction": walker.turn_direction,
		"turn_progress": walker.turn_progress,
		"torso_owner": Walker.Side.keys()[walker.torso_owner],
		"pending_lift": Walker.Side.keys()[walker.pending_lift],
		"postural_reflex_enabled": walker.postural_reflex_enabled,
		"automatic_weight_transfer": walker.automatic_weight_transfer,
		"postural_roll_rad": walker.postural_roll,
		"transfer_pitch_rad": walker.transfer_pitch,
		"pelvis_m": _xyz(walker.pelvis),
		"pelvis_velocity_m_s": _xyz(walker.velocity),
		"player_lean_rad": [walker.lean.x, walker.lean.y],
		"crouch": walker.resting_crouch(),
		"hand_reach_m": Walker.HAND_REACH,
		"leg_spread_m": walker.leg_spread(),
		"feet": feet,
		"input": {
			"left_stick": [left.x, left.y],
			"right_stick": [right.x, right.y],
			"turn_presses": turn_presses.duplicate(),
			"mapped_left_stick": [mapped_left.x, mapped_left.y],
			"mapped_right_stick": [mapped_right.x, mapped_right.y],
			"left_trigger": left_trigger,
			"right_trigger": right_trigger,
			"lift_plant_buttons": bumpers,
			"recover_pressed": recover_requested
		}
	})


func save(path: String) -> Error:
	if _frames.is_empty():
		return ERR_UNAVAILABLE
	var header := {
		"schema_version": 1,
		"physics_hz": _physics_hz,
		"duration_s": duration(),
		"axes": ["lateral", "up", "along_line"],
		"forward_axis": "-z",
		"feet_order": ["LEFT", "RIGHT"]
	}
	var rows := PackedStringArray()
	for frame in _frames:
		rows.append(JSON.stringify(frame))
	var json := JSON.stringify(header).trim_suffix("}") + ',\n"frames":[\n' + ",\n".join(rows) + "\n]}\n"

	var temporary := "%s.%d-%d.tmp" % [path, OS.get_process_id(), Time.get_ticks_usec()]
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var written := file.store_string(json)
	file.close()
	var error := DirAccess.rename_absolute(temporary, path) if written else ERR_FILE_CANT_WRITE
	if error != OK:
		DirAccess.remove_absolute(temporary)
	return error


func _xyz(vector: Vector3) -> Array[float]:
	return [vector.x, vector.y, vector.z]
