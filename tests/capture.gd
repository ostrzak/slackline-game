extends SceneTree

const Game = preload("res://main.tscn")
const Capture = preload("res://scripts/gameplay_capture.gd")

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Capture checks require a rendered window. Run with --fixed-fps 20.")
		quit(1)
		return

	var game := Game.instantiate()
	root.add_child(game)
	var capture := game.get_node("GameplayCapture") as Capture
	var dialog := game.get_node("CaptureSaveDialog") as FileDialog
	var dev_panel := game.find_child("DevSettings", true, false) as Control
	var reset_panel := game.find_child("StartFootChoice", true, false) as Control
	var save_button := dev_panel.find_child("SaveCapture", true, false) as Button
	var directory := OS.get_user_data_dir().path_join("capture-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	DirAccess.make_dir_absolute(directory)
	var menu_clip := directory.path_join("menu.avi")
	var full_clip := directory.path_join("full.avi")
	var paused_clip := directory.path_join("paused.avi")

	await _frames(24)
	_key_tap(KEY_P)
	await _frames(2)
	var before := capture.duration()
	_check(before > 0.5 and before < 5.0 and not save_button.disabled, "play buffers a clip before the menu opens")
	await _frames(18)
	_check(capture.duration() == before, "Dev settings stops capturing gameplay frames")

	save_button.pressed.emit()
	await _frames(4)
	_check(dialog.visible and capture.duration() == before, "the save dialog opens while capture remains paused")
	dialog.current_path = menu_clip
	dialog.get_ok_button().pressed.emit()
	await _frames(4)
	var header := FileAccess.get_file_as_bytes(menu_clip)
	_check(header.slice(0, 4).get_string_from_ascii() == "RIFF"
		and header.slice(8, 12).get_string_from_ascii() == "AVI ", "the menu saves an AVI video")
	if dialog.visible:
		dialog.hide()

	_key_tap(KEY_ESCAPE)
	await _frames(110)
	_check(not dev_panel.visible and is_equal_approx(capture.duration(), 5.0),
		"capture resumes and keeps only five seconds")
	_key_tap(KEY_R)
	await _frames(2)
	_check(reset_panel.visible and capture.save(full_clip) == OK, "a full clip can be saved from the paused run")
	await _frames(18)
	_check(capture.save(paused_clip) == OK and FileAccess.get_sha256(full_clip) == FileAccess.get_sha256(paused_clip),
		"the reset menu leaves even a full capture unchanged")

	for path in [menu_clip, full_clip, paused_clip]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(directory)
	print("Capture checks completed with %d failures." % _failures)
	quit(0 if _failures == 0 else 1)


func _frames(count: int) -> void:
	for i in range(count):
		await process_frame


func _key_tap(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = true
	Input.parse_input_event(event)
	var release := event.duplicate() as InputEventKey
	release.pressed = false
	Input.parse_input_event(release)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: ", message)
