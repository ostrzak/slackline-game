extends CanvasLayer

const Walker = preload("res://scripts/walker.gd")
const ElasticLine = preload("res://scripts/elastic_line.gd")
const Controls = preload("res://scripts/controls.gd")
const AthleteView = preload("res://scripts/athlete_view.gd")
const FollowCamera = preload("res://scripts/follow_camera.gd")
const CourseView = preload("res://scripts/course_view.gd")

signal dev_settings_requested
signal tension_changed(value: float)
signal brace_strength_changed(value: float)
signal simulation_toggled(enabled: bool)
signal rigid_support_toggled(enabled: bool)
signal postural_reflex_toggled(enabled: bool)
signal weight_transfer_toggled(enabled: bool)
signal capture_save_requested
signal camera_settings_requested
signal camera_settings_closed
signal camera_adjusted(value: float, index: int)
signal camera_reset_requested
signal reset_requested
signal course_choice_requested
signal course_selected(kind: int)

const INK := Color("#edf7ed")
const QUIET := Color("#aac4bd")
const SURFACE := Color("#14262aee")


class BalanceDot extends Node2D:
	const OUTLINE := Color("#101b23")
	const GRAVITY_COLOR := Color("#ff334d")

	func show_balance(walker: Walker, camera: Camera3D, enabled: bool) -> void:
		if not enabled or walker.phase == Walker.Phase.AIRBORNE or walker.torso_owner == Walker.Side.NONE:
			hide()
			return
		var center := walker.balance_center()
		center.y = walker.feet[walker.torso_owner].sole.y
		visible = not camera.is_position_behind(center)
		if visible:
			position = camera.unproject_position(center)

	func _draw() -> void:
		draw_circle(Vector2.ZERO, 6.0, OUTLINE, true, -1.0, true)
		draw_circle(Vector2.ZERO, 4.5, GRAVITY_COLOR, true, -1.0, true)


var _gameplay := Control.new()
var _hud_toggle := CheckButton.new()
var _balance_dot := BalanceDot.new()
var _foot_assignments: Array[Label] = []
var _foot_prompts: Array[Label] = []
var _reset: Button
var _hint: Label
var _camera_button: Button
var _camera_overlay: ColorRect
var _camera_sliders: Array[HSlider] = []
var _camera_values: Array[Label] = []
var _camera_reset: Button
var _camera_back: Button
var _mode_label: Label
var _fall: CenterContainer
var _fall_hint: Label
var _dev_button: Button
var _dev_overlay: ColorRect
var _dev_slider: HSlider
var _dev_value: Label
var _brace_slider: HSlider
var _brace_value: Label
var _balance_dot_toggle: CheckButton
var _dev_keys: Label
var _simulation: CheckButton
var _rigid_support: CheckButton
var _postural_reflex: CheckButton
var _weight_transfer: CheckButton
var _save_capture: Button
var _capture_status: Label
var _dev_resume: Button
var _course_button: Button
var _course_overlay: ColorRect
var _course_choices: Array[Control] = []
var _start_overlay: ColorRect
var _type := SystemFont.new()


func build() -> void:
	_type.font_names = PackedStringArray(["Bahnschrift", "Segoe UI"])
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(_balance_dot)
	# Keep menus outside the gameplay layer so the player can always restore it.
	_gameplay.name = "Gameplay"
	_gameplay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_gameplay)
	_gameplay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margin := MarginContainer.new()
	_gameplay.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 30)
	margin.add_theme_constant_override("margin_right", 30)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 20)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 13)
	margin.add_child(layout)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 9)
	layout.add_child(header)
	header.add_child(_label("SLACKLINE", 30, Color("#193431")))
	_spacer(header)
	_course_button = _button("C   Courses")
	_course_button.pressed.connect(course_choice_requested.emit)
	header.add_child(_course_button)
	_dev_button = _button("P   Dev settings")
	_dev_button.pressed.connect(dev_settings_requested.emit)
	header.add_child(_dev_button)
	_reset = _button("R   Reset")
	_reset.pressed.connect(reset_requested.emit)
	header.add_child(_reset)

	_spacer(layout)

	var feet_row := HBoxContainer.new()
	feet_row.add_theme_constant_override("separation", 8)
	layout.add_child(feet_row)
	_add_foot(feet_row, 0)
	_add_foot(feet_row, 1)
	_spacer(feet_row)
	var mode_panel := _panel(SURFACE, Color("#415a5b"), 12, 8)
	mode_panel.size_flags_vertical = Control.SIZE_SHRINK_END
	feet_row.add_child(mode_panel)
	_mode_label = _label("", 15, INK)
	mode_panel.add_child(_mode_label)

	var prompt_panel := _panel(SURFACE, Color("#415a5b"), 12, 6)
	prompt_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	layout.add_child(prompt_panel)
	_hint = _label("", 15, QUIET)
	prompt_panel.add_child(_hint)

	_fall = CenterContainer.new()
	_fall.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gameplay.add_child(_fall)
	_fall.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_fall.offset_left = -158.0
	_fall.offset_right = 158.0
	_fall.offset_top = -266.0
	_fall.offset_bottom = -156.0
	var fall_panel := _panel(Color("#14262afa"), Color("#ffb176"), 23, 12)
	_fall.add_child(fall_panel)
	var fall_text := VBoxContainer.new()
	fall_text.add_theme_constant_override("separation", 4)
	fall_panel.add_child(fall_text)
	var title := _label("Off the line", 24, INK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fall_text.add_child(title)
	_fall_hint = _label("", 16, QUIET)
	_fall_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fall_text.add_child(_fall_hint)
	_fall.hide()
	_build_dev_settings(root)
	_build_camera_settings(root)
	_build_course_choice(root)
	_build_start_choice(root)


func toggle_hud() -> void:
	_hud_toggle.button_pressed = not _hud_toggle.button_pressed


func hud_enabled() -> bool:
	return _hud_toggle.button_pressed


func markers_enabled() -> bool:
	return _balance_dot_toggle.button_pressed


func _build_dev_settings(root: Control) -> void:
	_dev_overlay = ColorRect.new()
	_dev_overlay.name = "DevSettings"
	var body := _modal_body(root, _dev_overlay, 432.0)
	body.add_theme_constant_override("separation", 9)
	body.add_child(_label("Dev settings", 25, INK))

	_hud_toggle.name = "ShowHUD"
	_hud_toggle.text = "Show HUD (H)"
	_hud_toggle.button_pressed = true
	_hud_toggle.add_theme_font_override("font", _type)
	_hud_toggle.toggled.connect(_gameplay.set_visible)
	body.add_child(_hud_toggle)

	_simulation = CheckButton.new()
	_simulation.name = "SimulationMode"
	_simulation.text = "Simulation mode"
	_simulation.add_theme_font_override("font", _type)
	_simulation.toggled.connect(simulation_toggled.emit)
	body.add_child(_simulation)

	_rigid_support = CheckButton.new()
	_rigid_support.name = "RigidSupport"
	_rigid_support.text = "Rigid practice rail"
	_rigid_support.add_theme_font_override("font", _type)
	_rigid_support.toggled.connect(_on_rigid_support_toggled)
	body.add_child(_rigid_support)

	_postural_reflex = CheckButton.new()
	_postural_reflex.name = "PosturalReflex"
	_postural_reflex.text = "Postural reflex"
	_postural_reflex.button_pressed = true
	_postural_reflex.add_theme_font_override("font", _type)
	_postural_reflex.toggled.connect(postural_reflex_toggled.emit)
	body.add_child(_postural_reflex)

	_weight_transfer = CheckButton.new()
	_weight_transfer.name = "WeightTransfer"
	_weight_transfer.text = "Automatic weight transfer"
	_weight_transfer.add_theme_font_override("font", _type)
	_weight_transfer.toggled.connect(weight_transfer_toggled.emit)
	body.add_child(_weight_transfer)

	_balance_dot_toggle = CheckButton.new()
	_balance_dot_toggle.name = "BalanceDotToggle"
	_balance_dot_toggle.text = "Balance dot and foot placement"
	_balance_dot_toggle.button_pressed = true
	_balance_dot_toggle.add_theme_font_override("font", _type)
	body.add_child(_balance_dot_toggle)

	var row := HBoxContainer.new()
	body.add_child(row)
	row.add_child(_label("Slack tension", 17, INK))
	_spacer(row)
	_dev_value = _label("", 17, AthleteView.SIDE_COLORS[0])
	row.add_child(_dev_value)

	_dev_slider = HSlider.new()
	_dev_slider.name = "LineTension"
	_dev_slider.min_value = ElasticLine.MIN_PRETENSION
	_dev_slider.max_value = ElasticLine.MAX_PRETENSION
	_dev_slider.step = ElasticLine.PRETENSION_STEP
	_dev_slider.custom_minimum_size.y = 25.0
	_dev_slider.value_changed.connect(_on_dev_tension_changed)
	body.add_child(_dev_slider)

	row = HBoxContainer.new()
	body.add_child(row)
	row.add_child(_label("Regular brace strength", 17, INK))
	_spacer(row)
	_brace_value = _label("", 17, AthleteView.SIDE_COLORS[0])
	row.add_child(_brace_value)

	_brace_slider = HSlider.new()
	_brace_slider.name = "BraceStrength"
	_brace_slider.max_value = Walker.MAX_BRACE_STRENGTH
	_brace_slider.step = 0.05
	_brace_slider.custom_minimum_size.y = 25.0
	_brace_slider.value_changed.connect(_on_brace_strength_changed)
	body.add_child(_brace_slider)

	_camera_button = _button("Camera…")
	_camera_button.name = "CameraSettingsButton"
	_camera_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_camera_button.pressed.connect(camera_settings_requested.emit)
	body.add_child(_camera_button)

	_save_capture = _button("Save balance data")
	_save_capture.name = "SaveCapture"
	_save_capture.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_save_capture.pressed.connect(capture_save_requested.emit)
	body.add_child(_save_capture)
	_capture_status = _label("", 14, QUIET)
	_capture_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_capture_status)

	var footer := HBoxContainer.new()
	body.add_child(footer)
	_dev_keys = _label("", 14, QUIET)
	footer.add_child(_dev_keys)
	_spacer(footer)
	_dev_resume = _button("Resume")
	_dev_resume.pressed.connect(dev_settings_requested.emit)
	footer.add_child(_dev_resume)


func _build_camera_settings(root: Control) -> void:
	_camera_overlay = ColorRect.new()
	_camera_overlay.name = "CameraSettings"
	var body := _modal_body(root, _camera_overlay, 328.0, true)
	body.add_child(_label("Camera", 25, INK))
	for index in range(FollowCamera.LABELS.size()):
		var row := HBoxContainer.new()
		body.add_child(row)
		row.add_child(_label(FollowCamera.LABELS[index], 15, INK))
		_spacer(row)
		var value := _label("", 15, QUIET)
		row.add_child(value)
		_camera_values.append(value)
		var slider := HSlider.new()
		slider.name = FollowCamera.Setting.keys()[index]
		slider.min_value = FollowCamera.LIMITS[index].x
		slider.max_value = FollowCamera.LIMITS[index].y
		slider.step = FollowCamera.STEPS[index]
		slider.value_changed.connect(_on_camera_slider_changed.bind(index))
		body.add_child(slider)
		_camera_sliders.append(slider)

	var footer := HBoxContainer.new()
	body.add_child(footer)
	_camera_reset = _button("Reset view")
	_camera_reset.name = "ResetCameraView"
	_camera_reset.pressed.connect(camera_reset_requested.emit)
	footer.add_child(_camera_reset)
	_spacer(footer)
	_camera_back = _button("Back")
	_camera_back.pressed.connect(camera_settings_closed.emit)
	footer.add_child(_camera_back)
	body.add_child(_label("Tab / Bumpers   Select     ← →   Adjust", 14, QUIET))


func show_camera_settings(open: bool) -> void:
	_camera_overlay.visible = open
	if open:
		_camera_sliders[0].grab_focus()


func show_camera_values(values: Array[float]) -> void:
	for index in range(_camera_sliders.size()):
		_camera_sliders[index].set_value_no_signal(values[index])
		_camera_values[index].text = FollowCamera.FORMATS[index] % values[index]


func move_camera_focus(direction: int) -> void:
	var choices: Array[Control] = []
	choices.append_array(_camera_sliders)
	choices.append(_camera_reset)
	choices.append(_camera_back)
	_move_focus(choices, direction)


func adjust_camera_slider(steps: int) -> bool:
	var slider := get_viewport().gui_get_focus_owner() as HSlider
	if not _camera_sliders.has(slider):
		return false
	slider.value += slider.step * steps
	return true


func _on_camera_slider_changed(value: float, index: int) -> void:
	_camera_values[index].text = FollowCamera.FORMATS[index] % value
	camera_adjusted.emit(value, index)


func _build_course_choice(root: Control) -> void:
	_course_overlay = ColorRect.new()
	_course_overlay.name = "CourseChoice"
	var body := _modal_body(root, _course_overlay, 350.0)
	body.add_child(_label("Courses", 25, INK))
	for kind in range(CourseView.NAMES.size()):
		var choice := _button(CourseView.NAMES[kind])
		choice.custom_minimum_size.y = 42.0
		choice.pressed.connect(course_selected.emit.bind(kind))
		body.add_child(choice)
		_course_choices.append(choice)


func show_course_choice(open: bool, selected: int) -> void:
	_course_overlay.visible = open
	if open:
		_course_choices[selected].grab_focus()


func move_course_focus(direction: int) -> void:
	_move_focus(_course_choices, direction)


func confirm_course_choice() -> void:
	for kind in range(_course_choices.size()):
		if _course_choices[kind].has_focus():
			course_selected.emit(kind)
			return


func _build_start_choice(root: Control) -> void:
	_start_overlay = ColorRect.new()
	_start_overlay.name = "StartChoice"
	var body := _modal_body(root, _start_overlay, 400.0)
	body.add_child(_label("Choose a start", 25, INK))
	body.add_child(_label("Press a D-pad direction or arrow key", 15, QUIET))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	body.add_child(row)
	for end in range(2):
		var column := VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.add_theme_constant_override("separation", 7)
		row.add_child(column)
		var near_end := end == Walker.End.NEAR
		column.add_child(_label("Near end" if near_end else "Far end", 16, INK))
		var arrows := ["←", "→"] if near_end else ["↑", "↓"]
		for side in range(2):
			var accent: Color = AthleteView.SIDE_COLORS[side]
			var card := _panel(Color("#1b3035"), accent.darkened(0.42), 12, 8)
			var foot := "Left foot" if side == Walker.Side.LEFT else "Right foot"
			card.add_child(_label("%s    %s" % [arrows[side], foot], 18, accent))
			column.add_child(card)


func _modal_body(root: Control, overlay: ColorRect, width: float, left_aligned := false) -> VBoxContainer:
	overlay.color = Color.TRANSPARENT if left_aligned else Color("#0b191d99")
	root.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	overlay.add_child(center)
	if left_aligned:
		center.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
		center.offset_left = 22.0
		center.offset_right = 22.0 + width
	else:
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := _panel(SURFACE, Color("#6a908a"), 24, 20)
	panel.custom_minimum_size.x = width
	center.add_child(panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	panel.add_child(body)
	overlay.hide()
	return body


func show_start_choice(open: bool) -> void:
	_start_overlay.visible = open


func show_dev_settings(open: bool, walker: Walker) -> void:
	_dev_overlay.visible = open
	if open:
		var rigid := walker.line.rigid
		_dev_slider.set_value_no_signal(walker.line.pretension)
		_dev_value.text = "%d N" % roundi(walker.line.pretension)
		_brace_slider.set_value_no_signal(walker.brace_strength)
		_brace_value.text = "%d%%" % roundi(walker.brace_strength * 100.0)
		_simulation.set_pressed_no_signal(walker.mode == Walker.Mode.SIMULATION)
		_rigid_support.set_pressed_no_signal(rigid)
		_weight_transfer.set_pressed_no_signal(walker.automatic_weight_transfer)
		_dev_slider.editable = not rigid
		if rigid:
			_rigid_support.grab_focus()
		else:
			_dev_slider.grab_focus()


func show_capture_status(seconds: float, message := "") -> void:
	_save_capture.disabled = seconds <= 0.0
	if not message.is_empty():
		_capture_status.text = message
	elif seconds > 0.0:
		_capture_status.text = "%.1f seconds of gameplay data ready" % seconds
	else:
		_capture_status.text = "Play to collect balance data."


func move_dev_focus(direction: int) -> void:
	var choices: Array[Control] = [_hud_toggle, _simulation, _rigid_support, _postural_reflex,
		_weight_transfer, _balance_dot_toggle]
	if _dev_slider.editable:
		choices.append(_dev_slider)
	choices.append(_brace_slider)
	choices.append(_camera_button)
	if not _save_capture.disabled:
		choices.append(_save_capture)
	choices.append(_dev_resume)
	_move_focus(choices, direction)


func confirm_dev_selection() -> bool:
	var button := get_viewport().gui_get_focus_owner() as BaseButton
	if button == null or button.disabled or not _dev_overlay.is_ancestor_of(button):
		return false
	if button.toggle_mode:
		button.button_pressed = not button.button_pressed
	button.pressed.emit()
	return true


func _move_focus(choices: Array[Control], direction: int) -> void:
	var current := choices.find(get_viewport().gui_get_focus_owner())
	choices[posmod(current + direction, choices.size())].grab_focus()


func adjust_dev_slider(steps: int) -> bool:
	if _dev_slider.editable and _dev_slider.has_focus():
		_dev_slider.value += _dev_slider.step * steps
		return true
	if _brace_slider.has_focus():
		_brace_slider.value += _brace_slider.step * steps
		return true
	return false


func _on_dev_tension_changed(value: float) -> void:
	_dev_value.text = "%d N" % roundi(value)
	tension_changed.emit(value)


func _on_brace_strength_changed(value: float) -> void:
	_brace_value.text = "%d%%" % roundi(value * 100.0)
	brace_strength_changed.emit(value)


func _on_rigid_support_toggled(enabled: bool) -> void:
	_dev_slider.editable = not enabled
	rigid_support_toggled.emit(enabled)


func _add_foot(row: HBoxContainer, side: int) -> void:
	var accent: Color = AthleteView.SIDE_COLORS[side]
	var panel := _panel(SURFACE, accent.darkened(0.39), 11, 8)
	panel.custom_minimum_size.x = 174.0
	row.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 3)
	panel.add_child(column)
	var top := HBoxContainer.new()
	column.add_child(top)
	top.add_child(_label("LEFT" if side == 0 else "RIGHT", 15, accent))
	_spacer(top)
	var prompt := _label("", 13, QUIET)
	top.add_child(prompt)
	_foot_prompts.append(prompt)
	var assignment := _label("", 15, INK)
	column.add_child(assignment)
	_foot_assignments.append(assignment)


func show_state(walker: Walker, controls: Controls, camera: Camera3D, starting_end: int) -> void:
	_balance_dot.show_balance(walker, camera, markers_enabled())
	var pad := controls.gamepad_prompts
	var reset := "△ / Y" if pad else "R"
	_reset.text = "%s   Reset" % reset
	_course_button.text = "Select / View   Courses" if pad else "C   Courses"
	_dev_button.text = "Options / Menu   Dev settings" if pad else "P   Dev settings"
	_dev_keys.text = "↑ ↓ / Bumpers   Select" if pad else "↑ ↓ / Tab   Select"
	if _brace_slider.has_focus():
		_dev_keys.text = "← → Brace strength\n" + _dev_keys.text
	elif not walker.line.rigid:
		_dev_keys.text = "← → Slack tension\n" + _dev_keys.text
	_foot_prompts[0].text = "L1 / LB" if pad else "Q"
	_foot_prompts[1].text = "R1 / RB" if pad else "O"

	for side in range(walker.feet.size()):
		var foot := walker.feet[side]
		var assignment := _foot_assignments[side]
		if walker.phase == Walker.Phase.AIRBORNE:
			var selected := (walker.landing_feet & (1 << side)) != 0
			assignment.text = "LAND" if selected else "FREE"
			assignment.text += "  /  LEAN" if side == walker.torso_owner else "  /  AIM"
		elif walker.torso_owner == Walker.Side.NONE:
			assignment.text = "FREE"
		elif walker.pending_lift == side:
			assignment.text = "SHIFTING WEIGHT"
		elif foot.planted:
			var state := "BRACING" if foot.brace > 0.14 else "PLANTED"
			assignment.text = state + "  /  LEAN"
		elif foot.plant_request_time > 0.0:
			assignment.text = "PLANT QUEUED"
		elif foot.feedback_time > 0.0:
			assignment.text = foot.feedback
		else:
			assignment.text = "BALANCE / REACH"
		var color := Color("#ffcb93") if foot.feedback_time > 0.0 else INK
		assignment.add_theme_color_override("font_color", color)

	var mode := "Regular" if walker.mode == Walker.Mode.REGULAR else "Simulation"
	_mode_label.text = "Rail  ·  " + mode if walker.line.rigid else mode
	if (walker.heading > 0) != (starting_end == Walker.End.NEAR):
		_mode_label.text += "  ·  Returning"
	if walker.phase == Walker.Phase.AIRBORNE:
		_mode_label.text += "  ·  In air"
	elif walker.jump_prepared:
		_mode_label.text += "  ·  Jump prep"
	if walker.manual_landing and walker.phase != Walker.Phase.AIRBORNE:
		_mode_label.text += "  ·  Manual"
	_mode_label.text += "  ·  Knee flex %d%%" % roundi(walker.resting_crouch() * 100.0)
	if walker.phase == Walker.Phase.AIRBORNE:
		var keys := "L1 / R1" if pad else "Q / O"
		var aim := "Right stick" if pad else "IJKL"
		if walker.torso_owner == Walker.Side.RIGHT:
			aim = "Left stick" if pad else "WASD"
		_hint.text = "%s   Choose landing foot     Both   Land on two feet" % keys
		_hint.text += "\nNo press   Keep stance     %s   Aim feet" % aim
	elif walker.recovery == Walker.Recovery.WAITING:
		_hint.text = "Ready to recover. Release the sticks and triggers."
	elif walker.recovery == Walker.Recovery.CORRECTING:
		_hint.text = "Recovering balance… Move a stick to take over."
	elif walker.recovery == Walker.Recovery.SETTLED:
		_hint.text = "Balanced. Move when ready."
	elif walker.pending_lift != Walker.Side.NONE:
		_hint.text = "Shifting onto the other foot. Press %s again to cancel." % _foot_prompts[walker.pending_lift].text
	else:
		var bracing := walker.mode == Walker.Mode.REGULAR and not walker.jump_prepared
		var flex := "Flex / brace" if bracing else "Flex"
		if pad:
			_hint.text = "Sticks   Lean / reach     Bumpers   Plant / lift     Triggers   %s" % flex
		else:
			_hint.text = "WASD / IJKL   Lean / reach     Q / O   Plant / lift     Z / M   %s     Shift   Fine tilt" % flex
		if walker.can_turn():
			_hint.text += "     □ ○ / X B   Turn" if pad else "     ← →   Turn"
		elif walker.phase == Walker.Phase.BALANCING:
			var width_keys := "D-pad ← →" if pad else "− / ="
			_hint.text += "     %s   Free leg %d cm" % [width_keys, roundi(walker.leg_spread() * 100.0)]
		if walker.jump_prepared:
			_hint.text += "\nCrouch, then release on the rebound"
		else:
			_hint.text += "\nD-pad ↑ ↓   Knee flex" if pad else "\n↑ ↓   Knee flex"
		if walker.mode == Walker.Mode.REGULAR and walker.torso_owner != Walker.Side.NONE:
			var prep_key := "L3 / R3" if pad else "F"
			var toggle := "Return to brace" if walker.jump_prepared else "Jump prep"
			var recover := "✕ / A" if pad else "Space"
			_hint.text += "     %s   %s     %s   Recover" % [prep_key, toggle, recover]
	_fall.visible = walker.phase == Walker.Phase.LANDED
	_fall_hint.text = _reset.text


func _spacer(parent: BoxContainer) -> void:
	var space := Control.new()
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(space)


func _label(words: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = words
	label.add_theme_font_override("font", _type)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _panel(fill: Color, outline: Color, inset_x: int, inset_y: int) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _style(fill, outline, inset_x, inset_y))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return panel


func _button(words: String) -> Button:
	var button := Button.new()
	button.text = words
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_override("font", _type)
	button.add_theme_font_size_override("font_size", 15)
	button.add_theme_color_override("font_color", INK)
	button.add_theme_stylebox_override("normal", _style(SURFACE, Color("#415a5b"), 10, 6))
	button.add_theme_stylebox_override("hover", _style(Color("#254348"), Color("#78a49b"), 10, 6))
	button.add_theme_stylebox_override("pressed", _style(Color("#31555a"), Color("#78a49b"), 10, 6))
	return button


func _style(fill: Color, outline: Color, inset_x: int, inset_y: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = outline
	style.set_border_width_all(1)
	style.set_corner_radius_all(7)
	style.content_margin_left = inset_x
	style.content_margin_right = inset_x
	style.content_margin_top = inset_y
	style.content_margin_bottom = inset_y
	return style
