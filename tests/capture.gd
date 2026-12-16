extends SceneTree

const SlacklineGame = preload("res://scripts/slackline_game.gd")


class CaptureTestGame extends SlacklineGame:
	var test_directory := ""

	func _capture_directory() -> String:
		return test_directory if not test_directory.is_empty() else super._capture_directory()


var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game := CaptureTestGame.new()
	_check(game._capture_directory() == ProjectSettings.globalize_path("res://captures"),
		"project runs save to the project captures folder")
	var directory := OS.get_user_data_dir().path_join("capture-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	game.test_directory = directory
	root.add_child(game)
	var capture = game.capture
	var dev_panel := game.find_child("DevSettings", true, false) as Control
	var reset_panel := game.find_child("StartFootChoice", true, false) as Control
	var save_button := dev_panel.find_child("SaveCapture", true, false) as Button
	var full_clip := directory.path_join("full.json")
	var paused_clip := directory.path_join("paused.json")

	_key_event(KEY_SHIFT, true)
	_key_event(KEY_I, true)
	_key_event(KEY_J, true)
	await _ticks(18)
	_key_tap(KEY_O)
	await _ticks(2)
	_key_event(KEY_SHIFT, false)
	_key_event(KEY_I, false)
	_key_event(KEY_J, false)
	_key_tap(KEY_RIGHT)
	_key_tap(KEY_RIGHT)
	await _ticks(60)
	_key_event(KEY_A, true)
	_key_event(KEY_I, true)
	await _ticks(3)
	_key_event(KEY_A, false)
	_key_event(KEY_I, false)
	await _ticks(81)
	_key_tap(KEY_P)
	await _ticks(2)
	var before: float = capture.duration()
	_check(before > 0.5 and before < 5.0 and not save_button.disabled, "play collects samples before the menu opens")
	await _ticks(18)
	_check(capture.duration() == before, "Dev settings freezes the sample buffer")

	save_button.pressed.emit()
	save_button.pressed.emit()
	var files := DirAccess.get_files_at(directory)
	_check(files.size() == 2 and capture.duration() == before,
		"two menu saves create separate clips in one folder while capture stays paused")
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(directory.path_join(files[0]))) if not files.is_empty() else null
	_check(saved is Dictionary and saved.get("schema_version") == 1
		and saved.get("frames", []).size() == roundi(before * Engine.physics_ticks_per_second),
		"the menu saves versioned JSON with the buffered samples")
	if saved is Dictionary:
		var pressed := false
		var sideways := false
		var reversed := false
		for frame in saved.frames:
			pressed = pressed or frame.input.turn_presses == [1.0, 1.0]
			sideways = sideways or (frame.stance == 1 and frame.heading == 1
				and frame.turn_direction == 1 and frame.turn_progress > 0.0)
			reversed = reversed or (frame.heading == -1 and frame.stance == 0
				and frame.input.left_stick[0] == -1 and frame.input.mapped_left_stick[0] == 1
				and frame.input.right_stick[1] == 1 and frame.input.mapped_right_stick[1] == -1)
		_check(pressed and sideways and reversed, "a reversal records ordered taps, pivot and both mapped inputs")

	_key_tap(KEY_ESCAPE)
	await _ticks(630)
	_check(not dev_panel.visible and is_equal_approx(capture.duration(), 5.0),
		"capture resumes and keeps only five seconds")
	_key_tap(KEY_R)
	await _ticks(2)
	_check(reset_panel.visible and capture.save(full_clip) == OK, "a full clip can be saved from the paused run")
	var full: Variant = JSON.parse_string(FileAccess.get_file_as_string(full_clip))
	if full is Dictionary and full.get("frames", []).size() == Engine.physics_ticks_per_second * 5:
		var first: Dictionary = full.frames.front()
		var last: Dictionary = full.frames.back()
		_check(last.tick - first.tick == full.frames.size() - 1 and last.feet.size() == 2
			and last.has("pelvis_velocity_m_s") and last.input.has("left_stick") and last.has("postural_roll_rad")
			and last.mode == "CLASSIC" and last.has("recovery") and last.feet[0].has("trigger_brace")
			and last.has("jump_prepared") and last.has("brace_strength") and last.input.has("recover_pressed"),
			"the last five seconds contain continuous physics ticks and balance diagnostics")
	else:
		_check(false, "a full recording contains five seconds of physics samples")
	await _ticks(18)
	_check(capture.save(paused_clip) == OK and FileAccess.get_sha256(full_clip) == FileAccess.get_sha256(paused_clip),
		"the reset menu leaves even a full capture unchanged")

	for filename in files:
		DirAccess.remove_absolute(directory.path_join(filename))
	for path in [full_clip, paused_clip]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(directory)
	print("Capture checks completed with %d failures." % _failures)
	quit(0 if _failures == 0 else 1)


func _ticks(count: int) -> void:
	Input.flush_buffered_events()
	for i in range(count):
		await physics_frame


func _key_tap(key: Key) -> void:
	_key_event(key, true)
	_key_event(key, false)


func _key_event(key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: ", message)
