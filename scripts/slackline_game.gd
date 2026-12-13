extends Node3D

const ElasticLine = preload("res://scripts/elastic_line.gd")
const Walker = preload("res://scripts/walker.gd")
const Controls = preload("res://scripts/controls.gd")
const CourseView = preload("res://scripts/course_view.gd")
const AthleteView = preload("res://scripts/athlete_view.gd")
const GameHud = preload("res://scripts/game_hud.gd")

const SPAN := 6.4
const ANCHOR_HEIGHT := 1.63

enum Menu { NONE, DEV_SETTINGS, START_FOOT }

@export_range(ElasticLine.MIN_PRETENSION, ElasticLine.MAX_PRETENSION, ElasticLine.PRETENSION_STEP, "suffix:N")
var pretension := ElasticLine.DEFAULT_PRETENSION

var line: ElasticLine
var walker: Walker
var controls := Controls.new()

var _course := CourseView.new()
var _athlete := AthleteView.new()
var _hud := GameHud.new()
var _camera := Camera3D.new()
var _follow_z := 0.0
var _menu := Menu.NONE
var _starting_side := Walker.Side.LEFT


func _ready() -> void:
	line = ElasticLine.new(SPAN, ANCHOR_HEIGHT, pretension)
	walker = Walker.new(line)
	_course.name = "Course"
	add_child(_course)
	_course.build(line)
	_athlete.name = "Athlete"
	add_child(_athlete)
	_athlete.build()
	_hud.name = "HUD"
	add_child(_hud)
	_hud.build()
	_hud.dev_settings_requested.connect(_toggle_dev_settings)
	_hud.tension_changed.connect(line.set_pretension)
	_hud.reset_requested.connect(_open_start_choice)
	_hud.start_foot_selected.connect(_reset_on)
	_hud.start_choice_cancelled.connect(_close_start_choice)

	_camera.name = "FollowCamera"
	_camera.fov = 49.0
	_camera.near = 0.06
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_course.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_athlete.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_camera)
	_camera.make_current()
	_follow_z = walker.pelvis.z
	_update_camera()
	Input.joy_connection_changed.connect(_on_controller_changed)
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_min_size(Vector2i(820, 460))


func _input(event: InputEvent) -> void:
	controls.handle(event)
	if _menu == Menu.START_FOOT:
		_handle_start_choice(event)
	elif controls.dev_settings_requested or (_menu == Menu.DEV_SETTINGS and event.is_action_pressed("ui_cancel")):
		_toggle_dev_settings()
		get_viewport().set_input_as_handled()
	elif _menu == Menu.DEV_SETTINGS:
		if controls.dpad_x != 0 or controls.dpad_y != 0:
			_hud.adjust_dev_tension(controls.dpad_x, controls.dpad_y)
			get_viewport().set_input_as_handled()
		controls.clear_presses()
	elif controls.reset_requested:
		_open_start_choice()
		get_viewport().set_input_as_handled()


func _toggle_dev_settings() -> void:
	_menu = Menu.NONE if _menu == Menu.DEV_SETTINGS else Menu.DEV_SETTINGS
	controls.clear_presses()
	_hud.show_dev_settings(_menu == Menu.DEV_SETTINGS, line.pretension)


func _open_start_choice() -> void:
	_menu = Menu.START_FOOT
	controls.clear_presses()
	_hud.show_start_choice(true)
	_hud.focus_start_foot(_starting_side)


func _handle_start_choice(event: InputEvent) -> void:
	var bumpers := controls.bumpers
	var direction := controls.dpad_x
	var confirm := controls.confirm_requested
	controls.clear_presses()
	if event.is_action_pressed("ui_cancel"):
		_close_start_choice()
	elif bumpers == (1 << Walker.Side.LEFT):
		_reset_on(Walker.Side.LEFT)
	elif bumpers == (1 << Walker.Side.RIGHT):
		_reset_on(Walker.Side.RIGHT)
	elif direction != 0:
		_hud.focus_start_foot(Walker.Side.LEFT if direction < 0 else Walker.Side.RIGHT)
	elif confirm:
		_hud.confirm_start_choice()
	else:
		return
	get_viewport().set_input_as_handled()


func _close_start_choice() -> void:
	_menu = Menu.NONE
	controls.clear_presses()
	_hud.show_start_choice(false)


func _reset_on(side: int) -> void:
	_starting_side = side
	walker.reset(side)
	_follow_z = walker.pelvis.z
	_close_start_choice()


func _on_controller_changed(_device: int, _connected: bool) -> void:
	controls.refresh_device()


func _physics_process(delta: float) -> void:
	if _menu != Menu.NONE:
		return
	walker.adjust_hand_reach(controls.dpad_x)
	walker.adjust_crouch(-controls.dpad_y)
	walker.step(
		delta, controls.stick(Walker.Side.LEFT), controls.stick(Walker.Side.RIGHT),
		controls.trigger(Walker.Side.LEFT), controls.trigger(Walker.Side.RIGHT), controls.bumpers
	)
	controls.clear_presses()


func _process(delta: float) -> void:
	_follow_z = lerpf(_follow_z, walker.pelvis.z, 1.0 - exp(-delta * 5.0))
	_update_camera()
	_course.draw_line(line)
	_athlete.show_pose(walker)
	_hud.show_state(walker, controls)


func _update_camera() -> void:
	var center := Vector3(0.0, 1.29, _follow_z - 0.34)
	_camera.position = Vector3(2.28, 3.47, _follow_z + 3.62)
	_camera.look_at(center, Vector3.UP)
