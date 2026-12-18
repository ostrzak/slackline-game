extends Node3D

const ElasticLine = preload("res://scripts/elastic_line.gd")
const Walker = preload("res://scripts/walker.gd")
const Controls = preload("res://scripts/controls.gd")
const CourseView = preload("res://scripts/course_view.gd")
const AthleteView = preload("res://scripts/athlete_view.gd")
const GameHud = preload("res://scripts/game_hud.gd")
const GameplayCapture = preload("res://scripts/gameplay_capture.gd")
const FollowCamera = preload("res://scripts/follow_camera.gd")

const SPAN := 6.4
const ANCHOR_HEIGHT := 1.63
const HIGHLINE_SPAN := 12.0
const START_INSET := 0.9
const HIGHLINE_FALL_LIMIT := -12.0

enum Menu { NONE, DEV_SETTINGS, CAMERA_SETTINGS, COURSE, START_CHOICE }

@export_range(ElasticLine.MIN_PRETENSION, ElasticLine.MAX_PRETENSION, ElasticLine.PRETENSION_STEP, "suffix:N")
var pretension := ElasticLine.DEFAULT_PRETENSION

var line: ElasticLine
var walker: Walker
var controls := Controls.new()
var capture := GameplayCapture.new()

var _course: CourseView
var _course_kind := CourseView.Kind.FOREST
var _athlete := AthleteView.new()
var _hud := GameHud.new()
var _camera := FollowCamera.new()
var _follow_z := 0.0
var _menu := Menu.NONE
var _starting_side := Walker.Side.LEFT
var _starting_end := Walker.End.NEAR


func _ready() -> void:
	line = ElasticLine.new(SPAN, ANCHOR_HEIGHT, pretension)
	line.rigid = true
	walker = Walker.new(line, Walker.Mode.REGULAR)
	walker.automatic_weight_transfer = false
	_restart_run()
	_build_course()
	_athlete.name = "Athlete"
	add_child(_athlete)
	_athlete.build()
	_hud.name = "HUD"
	add_child(_hud)
	_hud.build()
	_hud.dev_settings_requested.connect(_toggle_dev_settings)
	_hud.tension_changed.connect(func(value: float) -> void: line.set_pretension(value))
	_hud.brace_strength_changed.connect(func(value: float) -> void: walker.brace_strength = value)
	_hud.simulation_toggled.connect(_set_simulation_mode)
	_hud.rigid_support_toggled.connect(_set_rigid_support)
	_hud.postural_reflex_toggled.connect(func(enabled: bool) -> void: walker.postural_reflex_enabled = enabled)
	_hud.weight_transfer_toggled.connect(func(enabled: bool) -> void: walker.automatic_weight_transfer = enabled)
	_hud.capture_save_requested.connect(_save_capture)
	_hud.camera_settings_requested.connect(_open_camera_settings)
	_hud.camera_settings_closed.connect(_close_camera_settings)
	_hud.camera_adjusted.connect(_camera.set_adjustment)
	_hud.camera_reset_requested.connect(_reset_camera)
	_hud.reset_requested.connect(_open_start_choice)
	_hud.course_choice_requested.connect(_open_course_choice)
	_hud.course_selected.connect(_select_course)
	_camera.name = "FollowCamera"
	_camera.fov = 49.0
	_camera.near = 0.06
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_athlete.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_camera)
	_camera.make_current()
	_camera.follow(_follow_z, walker.facing)
	Input.joy_connection_changed.connect(_on_controller_changed)
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_min_size(Vector2i(820, 460))


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.physical_keycode == KEY_H and event.pressed and not event.echo:
		_hud.toggle_hud()
		get_viewport().set_input_as_handled()
		return
	controls.handle(event)
	if _menu == Menu.START_CHOICE:
		_handle_start_choice(event)
	elif _menu == Menu.COURSE:
		_handle_course_choice(event)
	elif _menu == Menu.CAMERA_SETTINGS:
		if controls.dev_settings_requested or event.is_action_pressed("ui_cancel"):
			_close_camera_settings()
			get_viewport().set_input_as_handled()
		elif event is InputEventJoypadButton and controls.bumpers in [1, 2]:
			_hud.move_camera_focus(-1 if controls.bumpers == 1 else 1)
			get_viewport().set_input_as_handled()
		elif controls.dpad_x != 0 and _hud.adjust_camera_slider(controls.dpad_x):
			get_viewport().set_input_as_handled()
		controls.clear_presses()
	elif controls.dev_settings_requested or (_menu == Menu.DEV_SETTINGS and event.is_action_pressed("ui_cancel")):
		_toggle_dev_settings()
		get_viewport().set_input_as_handled()
	elif _menu == Menu.DEV_SETTINGS:
		if event is InputEventJoypadButton and controls.bumpers in [1, 2]:
			_hud.move_dev_focus(-1 if controls.bumpers == 1 else 1)
			get_viewport().set_input_as_handled()
		elif event is InputEventJoypadButton and controls.confirm_requested and _hud.confirm_dev_selection():
			get_viewport().set_input_as_handled()
		elif controls.dpad_y != 0:
			_hud.move_dev_focus(-signi(controls.dpad_y))
			get_viewport().set_input_as_handled()
		elif controls.dpad_x != 0 and _hud.adjust_dev_slider(controls.dpad_x):
			get_viewport().set_input_as_handled()
		controls.clear_presses()
	elif controls.course_requested:
		_open_course_choice()
		get_viewport().set_input_as_handled()
	elif controls.reset_requested:
		_open_start_choice()
		get_viewport().set_input_as_handled()
	elif controls.recover_requested or controls.dpad_y != 0 or controls.spread_change != 0 or not controls.turn_presses.is_empty():
		get_viewport().set_input_as_handled()


func _toggle_dev_settings() -> void:
	var opening := _menu != Menu.DEV_SETTINGS
	_set_menu(Menu.DEV_SETTINGS if opening else Menu.NONE)
	if opening:
		_hud.show_capture_status(capture.duration())
	_hud.show_dev_settings(opening, walker)


func _set_menu(menu: Menu) -> void:
	_menu = menu
	walker.clear_turn_queue()
	controls.clear_presses()


func _open_camera_settings() -> void:
	_set_menu(Menu.CAMERA_SETTINGS)
	_hud.show_dev_settings(false, walker)
	_hud.show_camera_values(_camera.settings())
	_hud.show_camera_settings(true)


func _close_camera_settings() -> void:
	_set_menu(Menu.DEV_SETTINGS)
	_hud.show_camera_settings(false)
	_hud.show_dev_settings(true, walker)


func _reset_camera() -> void:
	_camera.reset_view()
	_hud.show_camera_values(_camera.settings())


func _set_simulation_mode(enabled: bool) -> void:
	walker.mode = Walker.Mode.SIMULATION if enabled else Walker.Mode.REGULAR


func _set_rigid_support(enabled: bool) -> void:
	if line.rigid == enabled:
		return
	line.rigid = enabled
	_restart_run()


func _build_course() -> void:
	if _course != null:
		remove_child(_course)
		_course.queue_free()
	_course = CourseView.new()
	_course.name = "Course"
	_course.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_course)
	_course.build(line, _course_kind)


func _open_course_choice() -> void:
	_set_menu(Menu.COURSE)
	_hud.show_course_choice(true, _course_kind)


func _close_course_choice() -> void:
	_set_menu(Menu.NONE)
	_hud.show_course_choice(false, _course_kind)


func _handle_course_choice(event: InputEvent) -> void:
	if controls.course_requested or event.is_action_pressed("ui_cancel"):
		_close_course_choice()
	elif controls.dpad_y != 0:
		_hud.move_course_focus(-signi(controls.dpad_y))
	elif controls.confirm_requested:
		_hud.confirm_course_choice()
	else:
		controls.clear_presses()
		return
	controls.clear_presses()
	get_viewport().set_input_as_handled()


func _select_course(kind: int) -> void:
	_close_course_choice()
	if kind == _course_kind:
		return
	_course_kind = kind
	var highline := kind == CourseView.Kind.HIGHLINE
	var span := HIGHLINE_SPAN if highline else SPAN
	var next_line := ElasticLine.new(span, ANCHOR_HEIGHT, line.pretension)
	next_line.rigid = line.rigid
	line = next_line
	walker.line = line
	walker.fall_limit_y = HIGHLINE_FALL_LIMIT if highline else 0.0
	_restart_run()
	_build_course()


func _capture_directory() -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://captures")
	var executable_dir := OS.get_executable_path().get_base_dir()
	for directory: String in [executable_dir, executable_dir.get_base_dir()]:
		if FileAccess.file_exists(directory.path_join("project.godot")):
			return directory.path_join("captures")
	return OS.get_user_data_dir().path_join("captures")


func _save_capture() -> void:
	var seconds := capture.duration()
	if _menu != Menu.DEV_SETTINGS or seconds <= 0.0:
		return
	var directory := _capture_directory()
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var filename := "Slackline-balance-%s-%d-%d.json" % [stamp, OS.get_process_id(), Time.get_ticks_usec()]
	var error := DirAccess.make_dir_recursive_absolute(directory)
	if error == OK or error == ERR_ALREADY_EXISTS:
		error = capture.save(directory.path_join(filename))
	var message := "Saved %s/%s" % [directory.get_file(), filename]
	if error != OK:
		message = "Could not save the capture (%s)." % error_string(error)
	_hud.show_capture_status(seconds, message)


func _open_start_choice() -> void:
	_set_menu(Menu.START_CHOICE)
	_hud.show_start_choice(true)


func _handle_start_choice(event: InputEvent) -> void:
	if controls.reset_requested or event.is_action_pressed("ui_cancel"):
		_close_start_choice()
	elif controls.dpad_x != 0:
		_reset_on(Walker.Side.LEFT if controls.dpad_x < 0 else Walker.Side.RIGHT, Walker.End.NEAR)
	elif controls.dpad_y != 0:
		_reset_on(Walker.Side.LEFT if controls.dpad_y > 0 else Walker.Side.RIGHT, Walker.End.FAR)
	controls.clear_presses()
	get_viewport().set_input_as_handled()


func _close_start_choice() -> void:
	_set_menu(Menu.NONE)
	_hud.show_start_choice(false)


func _reset_on(side: int, end: int) -> void:
	_starting_side = side
	_starting_end = end
	_restart_run()
	_close_start_choice()


func _restart_run() -> void:
	var inset := -1.0 if _course_kind == CourseView.Kind.COURT else START_INSET
	walker.reset(_starting_side, _starting_end, inset)
	capture.start_run()
	_follow_z = walker.pelvis.z


func _on_controller_changed(_device: int, _connected: bool) -> void:
	controls.refresh_device()


func _physics_process(delta: float) -> void:
	if _menu != Menu.NONE:
		return
	walker.adjust_crouch(-controls.dpad_y)
	walker.adjust_leg_spread(controls.spread_change)
	for direction in controls.turn_presses:
		walker.request_turn(direction)
	if controls.jump_prep_requested:
		walker.toggle_jump_prep()
	var left := controls.stick(Walker.Side.LEFT)
	var right := controls.stick(Walker.Side.RIGHT)
	var left_trigger := controls.trigger(Walker.Side.LEFT)
	var right_trigger := controls.trigger(Walker.Side.RIGHT)
	walker.step(delta, left, right, left_trigger, right_trigger, controls.bumpers, controls.recover_requested)
	capture.record(walker, left, right, left_trigger, right_trigger, controls.bumpers,
		controls.recover_requested, controls.turn_presses)
	controls.clear_presses()


func _process(delta: float) -> void:
	_follow_z = lerpf(_follow_z, walker.pelvis.z, 1.0 - exp(-delta * 5.0))
	_camera.follow(_follow_z, walker.facing)
	_course.draw_line(line)
	_course.show_catch(line, walker.catch_station() if _hud.markers_enabled() else -1.0)
	_athlete.visible = _course_kind != CourseView.Kind.HIGHLINE or walker.phase != Walker.Phase.LANDED
	_athlete.show_pose(walker)
	_hud.show_state(walker, controls, _camera, _starting_end)
