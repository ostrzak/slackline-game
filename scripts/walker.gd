extends RefCounted

const ElasticLine = preload("res://scripts/elastic_line.gd")

enum Side { LEFT, RIGHT, NONE }
enum End { NEAR, FAR }
enum Phase { BALANCING, FALLING, LANDED, AIRBORNE, LANDING }
enum Mode { REGULAR, SIMULATION }
enum Recovery { IDLE, WAITING, CORRECTING, SETTLED }

const MASS := 58.0
const GRAVITY := 9.81
const START_FRACTION := 1.0 / 3.0
const STANDING_REACH := 0.89
const CROUCH_TRAVEL := 0.49
const MIN_HIP_CLEARANCE := 0.20
const PLANTED_FLEX_SPEED := 2.25
const PUSH_OFF_SPEED := 7.0
const MAX_PUSH_LOAD := 2000.0
const BOTH_FEET := 3
const LANDING_CHORD_TIME := 0.085
const IMPACT_TIME := 0.20
const REBOUND_DAMPING := 480.0
const LANDING_REACH_X := 0.16
const LANDING_PRESSURE_OFFSET := 0.024
const FREE_FLEX_SPEED := 4.5
const LEG_STIFFNESS := 6600.0
const LEG_DAMPING := 520.0
const MAX_LEG_LOAD := 1350.0
const HIP_SPACING := 0.11
const ANKLE_HEIGHT := 0.060
const THIGH_LENGTH := 0.44
const SHIN_LENGTH := 0.43
const MAX_PLANTED_REACH := THIGH_LENGTH + SHIN_LENGTH + 0.035
const REGULAR_TRAILING_REACH_GRACE := 0.035
const SWING_SIDE_REACH := 0.52
const SWING_FORWARD_REACH := 0.63
const SWING_SPEED := 4.8
const SWING_LEVER := 0.39
const TORSO_LEVER := 0.43
const ONE_FOOT_TORSO_SCALE := 0.30
const PLANT_HORIZONTAL := 0.097
const PLANT_HEIGHT := 0.13
const REGULAR_PLANT_HORIZONTAL := 0.15
const PLANT_BUFFER_TIME := 0.20
const PLANT_APPROACH_HORIZONTAL := 0.28
const MIN_STEP := 0.225
const REST_WIDTH := 0.20
const CROUCH_PRESETS := [0.0, 0.10, 0.20, 0.30, 0.40]
const LEG_SPREADS := [0.10, 0.15, REST_WIDTH, 0.27, 0.34]
const LEG_SPREAD_SPEED := 0.75
const HAND_REACH := 0.466
const LEAN_LIMIT := Vector2(0.50, 0.52)
const RIGID_LEAN_SPEED := 3.0
const SUBSTEPS := 4
const TURN_SECONDS := 0.20
const SOLE_HALF_WIDTH := 0.041
const HEEL_LEVER := 0.088
const TOE_LEVER := 0.115
const KNEE_COMPLIANCE := 0.85
const LOAD_LOOKAHEAD := 0.04
const CONTACT_BLEND_TIME := 0.06
const PLANT_STICK_DELAY := 0.05
const PLANT_STICK_RAMP := 0.03
const NEW_FOOT_SHARE := 0.64
const TRANSFER_LEAN_SPEED := 2.4
const TRANSFER_MAX_SPEED := 0.40
const PLANT_PITCH_LIMIT := 0.30
const LIFT_PITCH_LIMIT := 0.55
const LIFT_MIN_LOAD_SHARE := 0.55
const LIFT_MIN_LOAD := MASS * GRAVITY * 0.40
const LIFT_MAX_RELATIVE_SPEED := 0.18
const REFLEX_MAX_ACCEL := 1.6
const REFLEX_RETURN_SPRING := 28.0
const REFLEX_DAMPING := 9.0
const REGULAR_LATERAL_DAMPING := 18.0
const TRIGGER_LATERAL_DAMPING := 300.0
const TRIGGER_FORE_AFT_DAMPING := 12.0
const BRACE_FORCE_SHARE := 0.32
const MAX_BRACE_STRENGTH := 1.5
const RECOVERY_RELEASE_TIME := 0.65
const RECOVERY_INPUT_THRESHOLD := 0.06
const RECOVERY_STICK_SPEED := 18.0
const RECOVERY_BRACE := 0.22
const RECOVERY_SETTLE_TIME := 0.30


class Foot:
	var planted := false
	var support_heading := 1
	var station := 0.0
	var sole := Vector3.ZERO
	var flex := 0.0
	var extension_speed := 0.0
	var load := 0.0
	var pressure_point := Vector3.ZERO
	var feedback := ""
	var feedback_time := 0.0
	var plant_request_time := 0.0
	var brace := 0.0
	var takeoff_offset := 0.0
	var last_gap := 0.0


var line: ElasticLine
var feet: Array[Foot] = [Foot.new(), Foot.new()]
var pelvis := Vector3.ZERO
var velocity := Vector3.ZERO
var torso_owner := Side.LEFT
# Heading tracks the last anchor faced. Stance is relative to it (-1 left, 0 straight, 1 right).
var heading := 1
var stance := 0
var facing := Basis.IDENTITY
var turn_direction := 0
var turn_progress := 0.0
var _turn_queue: Array[int] = []
var lean := Vector2.ZERO
var phase := Phase.BALANCING
var crouch_index := 0
var leg_spread_index := 2
var fall_progress := 0.0
var fall_limit_y := 0.0
var pending_lift := Side.NONE
var postural_reflex_enabled := true
var automatic_weight_transfer := true:
	set(enabled):
		automatic_weight_transfer = enabled
		if not enabled and recovery != Recovery.CORRECTING:
			pending_lift = Side.NONE
var postural_roll := 0.0
var transfer_pitch := 0.0
var recovery := Recovery.IDLE
var jump_prepared := false
var landing_feet := 0
var manual_landing := false
var _takeoff_feet := 0
var _takeoff_owner := Side.NONE
var _push_time := 0.0
var _air_time := 0.0
var _landing_time := 0.0
var _landing_roll := 0.0
var _chord_time := 0.0
var _last_bumper := 0
var _tuck := 0.0
var _landing_aim := Vector2.ZERO
var brace_strength := 1.0
var mode := Mode.SIMULATION:
	set(value):
		if mode == value:
			return
		mode = value
		jump_prepared = false
		_push_time = 0.0
		_clear_recovery()
		for foot in feet:
			foot.plant_request_time = 0.0
			foot.brace = 0.0

var _resting_flex := 0.0
var _resting_width := REST_WIDTH
var _contact_shift := Vector3.ZERO
var _last_shift := Vector3.ZERO
var _contact_blend := 0.0
var _second_stick_time := 0.0
var _changed_foot := Side.NONE
var _fall_direction := Vector2.UP
var _postural_roll_speed := 0.0
var _recovery_wait := 0.0
var _recovery_still_time := 0.0
var _recovery_stick := Vector2.ZERO
var _recovery_brace := 0.0
var _recovery_lift := Side.NONE


func _init(strap: ElasticLine, handling := Mode.SIMULATION) -> void:
	line = strap
	mode = handling
	reset()


func reset(starting_side: int = Side.LEFT, start_end: int = End.NEAR, start_inset := -1.0) -> void:
	var inset := line.span * START_FRACTION if start_inset < 0.0 else start_inset
	var start_station := inset if start_end == End.NEAR else line.span - inset
	line.reset(start_station, MASS * GRAVITY)
	phase = Phase.BALANCING
	torso_owner = starting_side
	heading = 1 if start_end == End.NEAR else -1
	stance = 0
	facing = Basis.IDENTITY if heading > 0 else Basis(Vector3.LEFT, Vector3.UP, Vector3.FORWARD)
	turn_direction = 0
	turn_progress = 0.0
	clear_turn_queue()
	fall_progress = 0.0
	lean = Vector2.ZERO
	velocity = Vector3.ZERO
	_resting_flex = resting_crouch()
	_resting_width = leg_spread()
	_last_shift = Vector3.ZERO
	_contact_blend = 0.0
	_second_stick_time = 0.0
	_changed_foot = Side.NONE
	pending_lift = Side.NONE
	postural_roll = 0.0
	_postural_roll_speed = 0.0
	transfer_pitch = 0.0
	jump_prepared = false
	manual_landing = false
	landing_feet = 0
	_push_time = 0.0
	_clear_recovery()

	for foot in feet:
		foot.planted = false
		foot.support_heading = heading
		foot.station = start_station
		foot.flex = _resting_flex
		foot.extension_speed = 0.0
		foot.load = 0.0
		foot.feedback = ""
		foot.feedback_time = 0.0
		foot.plant_request_time = 0.0
		foot.brace = 0.0

	var standing := feet[starting_side]
	standing.planted = true
	standing.load = MASS * GRAVITY
	standing.sole = line.point_at(standing.station)
	standing.pressure_point = standing.sole
	pelvis = standing.sole + Vector3.UP * (_leg_reach(_resting_flex) - MASS * GRAVITY / LEG_STIFFNESS)
	var other_side := 1 - starting_side
	feet[other_side].sole = _swing_target(other_side, Vector2.ZERO)


func map_stick(stick: Vector2) -> Vector2:
	var world := facing * Vector3(stick.x, 0.0, -stick.y)
	return Vector2(world.x, -world.z)


func can_turn() -> bool:
	return phase == Phase.BALANCING and feet[0].planted and feet[1].planted


func request_turn(direction: int) -> void:
	if can_turn() and direction in [-1, 1]:
		_turn_queue.append(direction)


func clear_turn_queue() -> void:
	_turn_queue.clear()


func _advance_turn(delta: float) -> void:
	# Finish an accepted pivot, but never start a queued one after a lift.
	if not can_turn():
		clear_turn_queue()
	if turn_direction == 0:
		if _turn_queue.is_empty():
			return
		turn_direction = _turn_queue.pop_front()

	# Rotate the resting pose without counting the sweep as a balance command.
	var free := Side.NONE
	var old_neutral := Vector3.ZERO
	if phase == Phase.BALANCING and feet[0].planted != feet[1].planted:
		free = Side.RIGHT if feet[0].planted else Side.LEFT
		old_neutral = _swing_target(free, Vector2.ZERO)

	turn_progress = minf(1.0, turn_progress + delta / TURN_SECONDS)
	var quarter := stance + turn_direction * smoothstep(0.0, 1.0, turn_progress)
	if heading < 0:
		quarter += 2.0
	# Interpolate a signed quarter, including across 0°, never the wrapped endpoints.
	facing = Basis(Vector3.UP, -quarter * PI * 0.5)
	if is_equal_approx(turn_progress, 1.0):
		stance += turn_direction
		if absi(stance) == 2:
			heading = -heading
			stance = 0
		turn_direction = 0
		turn_progress = 0.0
		facing = Basis(facing.x.round(), Vector3.UP, facing.z.round())

	if free != Side.NONE:
		feet[free].sole += _swing_target(free, Vector2.ZERO) - old_neutral


func adjust_crouch(change: int) -> void:
	crouch_index = clampi(crouch_index + change, 0, CROUCH_PRESETS.size() - 1)


func adjust_leg_spread(change: int) -> void:
	if phase == Phase.BALANCING and feet[Side.LEFT].planted != feet[Side.RIGHT].planted:
		leg_spread_index = clampi(leg_spread_index + change, 0, LEG_SPREADS.size() - 1)


func resting_crouch() -> float:
	return CROUCH_PRESETS[crouch_index]


func leg_spread() -> float:
	return LEG_SPREADS[leg_spread_index]


func toggle_jump_prep() -> void:
	if mode != Mode.REGULAR or phase in [Phase.FALLING, Phase.LANDED]:
		return
	_clear_recovery()
	jump_prepared = not jump_prepared
	_push_time = 0.0
	if jump_prepared:
		for foot in feet:
			foot.brace = 0.0


func step(
	delta: float,
	left_stick: Vector2,
	right_stick: Vector2,
	left_trigger: float,
	right_trigger: float,
	bumpers: int,
	recover_requested := false
) -> void:
	_advance_turn(delta)
	# Recovery and forces always use world axes.
	left_stick = map_stick(left_stick)
	right_stick = map_stick(right_stick)
	if phase in [Phase.FALLING, Phase.LANDED]:
		_step_fall(delta)
		return

	for foot in feet:
		foot.feedback_time = maxf(0.0, foot.feedback_time - delta)

	var manual_input := (
		maxf(left_stick.length(), right_stick.length()) > RECOVERY_INPUT_THRESHOLD
		or maxf(left_trigger, right_trigger) > RECOVERY_INPUT_THRESHOLD
	)
	if phase == Phase.AIRBORNE:
		_step_airborne(delta, left_stick, right_stick, left_trigger, right_trigger, bumpers)
		# A requested recovery can wait for real support, never steer flight.
		if phase != Phase.FALLING:
			_update_recovery(delta, recover_requested, manual_input, false)
		return
	if phase == Phase.LANDING:
		_continue_landing(delta)
	_update_recovery(delta, recover_requested, manual_input, bumpers != 0)
	if recovery == Recovery.CORRECTING or recovery == Recovery.SETTLED:
		var correction := _recovery_correction(delta)
		var flex := _recovery_knee_flex(delta, correction.x)
		left_stick = correction
		right_stick = correction
		left_trigger = flex if feet[Side.LEFT].planted else 0.0
		right_trigger = flex if feet[Side.RIGHT].planted else 0.0

	_resting_width = move_toward(_resting_width, leg_spread(), LEG_SPREAD_SPEED * delta)
	if not _awaiting_contact(Side.LEFT):
		_update_swing(Side.LEFT, left_stick, delta)
	if not _awaiting_contact(Side.RIGHT):
		_update_swing(Side.RIGHT, right_stick, delta)
	var was_left := feet[Side.LEFT].planted
	var was_right := feet[Side.RIGHT].planted
	if bumpers != 0 and phase == Phase.LANDING:
		_finish_landing()
	_toggle_feet(bumpers, delta)
	if (not was_left and feet[0].planted) or (not was_right and feet[1].planted):
		# Only a new walking plant returns control to the walking assists.
		manual_landing = false
	_finish_weight_transfer()

	if torso_owner == Side.NONE:
		_begin_fall()
		return

	var stick := left_stick if torso_owner == Side.LEFT else right_stick
	if feet[Side.LEFT].planted and feet[Side.RIGHT].planted:
		# Give the reach/aim stick a moment to return, then allow either stick
		# full lean. Recovery already supplies the same correction to both.
		if recovery < Recovery.CORRECTING:
			var other_stick := right_stick if torso_owner == Side.LEFT else left_stick
			var gain := smoothstep(PLANT_STICK_DELAY, PLANT_STICK_DELAY + PLANT_STICK_RAMP, _second_stick_time)
			stick = (stick + other_stick * gain).limit_length()
		_second_stick_time += delta
		var crouch := maxf(left_trigger, right_trigger)
		left_trigger = crouch
		right_trigger = crouch
	else:
		_second_stick_time = 0.0
		if recovery >= Recovery.CORRECTING:
			stick += _recovery_rest_lean() / LEAN_LIMIT
	var target_lean := stick.limit_length() * LEAN_LIMIT
	lean = lean.move_toward(target_lean, RIGID_LEAN_SPEED * delta) if line.rigid else target_lean
	var rest := resting_crouch()
	_resting_flex = move_toward(_resting_flex, rest, FREE_FLEX_SPEED * delta)
	_update_flex(feet[Side.LEFT], rest, left_trigger, delta)
	_update_flex(feet[Side.RIGHT], rest, right_trigger, delta)
	if not manual_landing:
		_update_transfer_pitch(delta, stick.y)
		_update_postural_reflex(delta)

	if was_left != feet[Side.LEFT].planted or was_right != feet[Side.RIGHT].planted:
		_changed_foot = Side.LEFT if was_left != feet[Side.LEFT].planted else Side.RIGHT
		_contact_shift = _last_shift
		_contact_blend = 1.0
	elif _contact_blend > 0.0:
		# Transfer leverage faster when the new support is carrying weight.
		var support := _changed_foot if feet[_changed_foot].planted else torso_owner
		var loaded := smoothstep(0.0, LIFT_MIN_LOAD, feet[support].load)
		_contact_blend = maxf(0.0, _contact_blend - delta * lerpf(0.6, 1.6, loaded) / CONTACT_BLEND_TIME)
	_last_shift = _balance_shift()
	for substep in range(SUBSTEPS):
		_step_coupled_bodies(delta / SUBSTEPS, _last_shift)

	if jump_prepared and _try_takeoff(delta):
		return
	var beyond_reach := false
	for side in range(feet.size()):
		var foot := feet[side]
		if foot.planted:
			foot.sole = line.point_at(foot.station)
			var ankle := foot.sole + Vector3.UP * ANKLE_HEIGHT
			var reach := hip_at(side) - ankle
			var other := feet[1 - side]
			if (
				mode == Mode.REGULAR and heading * reach.z < 0.0 and other.planted
				and heading * (other.station - foot.station) > 0.0
				and other.load >= LIFT_MIN_LOAD
			):
				# Allow a little forward travel over the loaded foot while the rear foot is light.
				var unload := 1.0 - smoothstep(0.0, MASS * GRAVITY * 0.10, foot.load)
				reach.z = heading * minf(0.0, heading * reach.z + REGULAR_TRAILING_REACH_GRACE * unload)
			beyond_reach = beyond_reach or reach.length() > MAX_PLANTED_REACH
			beyond_reach = beyond_reach or pelvis.y < foot.sole.y + MIN_HIP_CLEARANCE
	if beyond_reach:
		_begin_fall()
	elif recovery == Recovery.CORRECTING:
		_check_recovery_settled(delta)


func _try_takeoff(delta: float) -> bool:
	var support := 0
	var load := 0.0
	var separating := false
	_push_time = maxf(0.0, _push_time - delta)
	for side in range(2):
		var foot := feet[side]
		if not foot.planted:
			continue
		support |= 1 << side
		foot.sole = line.point_at(foot.station)
		load += foot.load
		if foot.extension_speed > 1.2:
			_push_time = 0.8
		if velocity.y > line.velocity_at(foot.station).y:
			separating = true

	# Only a new push can release the feet. A passive rebound can briefly
	# unload both shoes without starting another flight.
	if _push_time <= 0.0 or not separating or load >= MASS * GRAVITY * 0.60 or velocity.y <= 0.55:
		return false

	phase = Phase.AIRBORNE
	_second_stick_time = 0.0
	_takeoff_feet = support
	_takeoff_owner = torso_owner
	landing_feet = support
	manual_landing = true
	_air_time = 0.0
	_chord_time = 0.0
	_push_time = 0.0
	_tuck = clampf(0.25 + velocity.y * 0.08, 0.30, 0.46)
	_contact_blend = 0.0
	pending_lift = Side.NONE
	transfer_pitch = 0.0
	postural_roll = 0.0
	_postural_roll_speed = 0.0
	_clear_recovery()
	for foot in feet:
		foot.takeoff_offset = foot.sole.z - pelvis.z
		foot.last_gap = foot.sole.y - line.point_at(line.station_at_z(foot.sole.z)).y
		foot.planted = false
		foot.plant_request_time = 0.0
		foot.feedback_time = 0.0
		foot.load = 0.0
	return true


func _step_airborne(delta: float, left: Vector2, right: Vector2, lt: float, rt: float, bumpers: int) -> void:
	_air_time += delta
	_chord_time = maxf(0.0, _chord_time - delta)
	if bumpers != 0:
		# Two fingers seldom press on exactly the same physics tick.
		landing_feet = bumpers | _last_bumper if _chord_time > 0.0 else bumpers
		_last_bumper = bumpers
		_chord_time = LANDING_CHORD_TIME if landing_feet != BOTH_FEET else 0.0
	var torso := left if torso_owner == Side.LEFT else right
	lean = torso.limit_length() * LEAN_LIMIT
	_landing_aim = (right if torso_owner == Side.LEFT else left).limit_length()
	if landing_feet == BOTH_FEET:
		lt = maxf(lt, rt)
		rt = lt
	_resting_flex = resting_crouch()
	_update_flex(feet[0], _resting_flex, lt, delta)
	_update_flex(feet[1], _resting_flex, rt, delta)

	# Only gravity acts on the body. The unloaded line keeps oscillating.
	var initial := pelvis
	var dt := delta / SUBSTEPS
	for substep in range(SUBSTEPS):
		line.begin_step()
		line.integrate(dt)
		velocity.y -= GRAVITY * dt
		pelvis += velocity * dt
	for side in range(2):
		feet[side].sole += pelvis - initial
		if landing_feet & (1 << side):
			_reach_for_landing(side, delta)
		else:
			_update_swing(side, Vector2.ZERO, delta)
			var foot := feet[side]
			foot.last_gap = foot.sole.y - line.point_at(line.station_at_z(foot.sole.z)).y

	if feet[0].planted or feet[1].planted:
		if not feet[torso_owner].planted:
			torso_owner = 1 - torso_owner
		phase = Phase.LANDING
		_landing_time = IMPACT_TIME
		# The first supporting hip loads the inside edge of the shoe. A
		# two-foot catch spreads that pressure, and soft catches barely roll.
		var foot := feet[torso_owner]
		var closing_speed := line.velocity_at(foot.station).y - velocity.y
		var impact := smoothstep(0.0, 2.5, closing_speed)
		var centered := 1.0 - smoothstep(0.01, 0.07, absf(pelvis.x - foot.sole.x))
		_landing_roll = -heading * side_sign(torso_owner) * LANDING_PRESSURE_OFFSET * impact * centered
		_last_shift = _balance_shift()
	elif pelvis.y < maxf(0.23, line.point_at(line.closest_station(pelvis)).y + MIN_HIP_CLEARANCE):
		_begin_fall()


func _awaiting_contact(side: int) -> bool:
	return phase == Phase.LANDING and (landing_feet & (1 << side)) != 0 and not feet[side].planted


func _continue_landing(delta: float) -> void:
	_landing_time -= delta
	_air_time += delta
	for side in range(2):
		if _awaiting_contact(side):
			_reach_for_landing(side, delta)
	if _landing_time <= 0.0:
		_finish_landing()


func _finish_landing() -> void:
	phase = Phase.BALANCING
	landing_feet = 0


func _reach_for_landing(side: int, delta: float) -> void:
	var foot := feet[side]
	var offset := 0.0
	if landing_feet == BOTH_FEET and _takeoff_feet == BOTH_FEET:
		offset = foot.takeoff_offset
	elif landing_feet == BOTH_FEET:
		offset = heading * (0.18 if side == _takeoff_owner else -0.18)
	var z := pelvis.z + offset - _landing_aim.y * 0.32
	var station := line.station_at_z(z)
	var contact := line.point_at(station)
	# Foot guidance follows the strap across a small miss, even if the
	# player is still holding the aiming stick. It never moves the hips.
	var lateral := contact.x - pelvis.x
	var reach_x := LANDING_REACH_X + maxf(0.0, signf(lateral) * _landing_aim.x) * 0.24
	var x := pelvis.x + clampf(lateral, -reach_x, reach_x)
	# Tuck briefly to clear the rebounding webbing, then extend to the
	# player's chosen flex. The sole must actually reach the moving surface.
	var tuck := _tuck * (1.0 - smoothstep(0.10, 0.24, _air_time))
	# Reach with the toes before loading a bent knee. Keep part of the
	# requested travel available for yielding after contact.
	var reach := maxf(0.33, _leg_reach(foot.flex * 0.30) - tuck)
	var horizontal := Vector2(x - pelvis.x, z - pelvis.z)
	var height := sqrt(maxf(0.0, reach * reach - horizontal.length_squared()))
	var target := Vector3(x, pelvis.y - height, z)
	foot.sole = foot.sole.move_toward(target, SWING_SPEED * delta)
	station = line.station_at_z(foot.sole.z)
	contact = line.point_at(station)
	var gap := foot.sole.y - contact.y
	var crossed := foot.last_gap > 0.0 and gap <= 0.0
	foot.last_gap = gap
	if not crossed:
		return
	if Vector2(foot.sole.x - contact.x, foot.sole.z - contact.z).length() > SOLE_HALF_WIDTH:
		return
	if station < 0.19 or station > line.span - 0.19:
		return
	var other := feet[1 - side]
	if other.planted and absf(other.station - station) < MIN_STEP:
		return
	if hip_at(side).distance_to(contact + Vector3.UP * ANKLE_HEIGHT) > MAX_PLANTED_REACH:
		return
	foot.planted = true
	foot.support_heading = heading
	foot.station = station
	foot.sole = contact


func _update_flex(foot: Foot, rest: float, trigger: float, delta: float) -> void:
	# A planted leg lowers the body's weight over time.
	var speed := PLANTED_FLEX_SPEED if foot.planted else FREE_FLEX_SPEED
	var flex_target := lerpf(rest, 1.0, trigger)
	var previous := foot.flex
	if jump_prepared and foot.planted and flex_target < previous:
		speed = PUSH_OFF_SPEED
	elif foot.planted and flex_target > previous:
		_push_time = 0.0
	foot.flex = move_toward(foot.flex, flex_target, speed * delta)
	foot.extension_speed = maxf(0.0, previous - foot.flex) * CROUCH_TRAVEL / delta
	var brace_target := 0.0
	if mode == Mode.REGULAR and foot.planted and not jump_prepared:
		# Recovery uses its tuned brace, independent of the player's trigger setting.
		var strength := 1.0 if recovery >= Recovery.CORRECTING else brace_strength
		brace_target = minf(1.0, flex_target / 0.65) * strength
	foot.brace = move_toward(foot.brace, brace_target, delta * 10.0)


func balance_center() -> Vector3:
	return pelvis if torso_owner == Side.NONE else pelvis + _last_shift


func _balance_shift() -> Vector3:
	var body_up := torso_basis().y
	var torso_shift := Vector3(body_up.x, 0.0, body_up.z) * TORSO_LEVER
	var other_side := 1 - torso_owner
	var other := feet[other_side]
	if other.planted or _awaiting_contact(other_side):
		return torso_shift.lerp(_contact_shift, _contact_blend)

	# Changing the resting pose moves real weight. Keep the original 20 cm
	# reference so a wider leg can counter a lean toward the other side.
	var extension := other.sole - _swing_target(other_side, Vector2.ZERO, REST_WIDTH)
	var swing_shift := Vector3(extension.x, 0.0, extension.z) * SWING_LEVER
	var shift := torso_shift * ONE_FOOT_TORSO_SCALE + swing_shift
	return shift.lerp(_contact_shift, _contact_blend)


func _toggle_feet(bumpers: int, delta: float) -> void:
	var lifts := 0
	for side in range(feet.size()):
		var bit := 1 << side
		var pressed := (bumpers & bit) != 0
		var foot := feet[side]
		if foot.planted:
			if pressed:
				lifts |= bit
		elif pressed or foot.plant_request_time > 0.0:
			_try_plant(side, delta)

	if lifts == 0:
		return

	if automatic_weight_transfer and not manual_landing and feet[Side.LEFT].planted and feet[Side.RIGHT].planted:
		if lifts == (1 << Side.LEFT) or lifts == (1 << Side.RIGHT):
			var side := Side.LEFT if lifts == (1 << Side.LEFT) else Side.RIGHT
			pending_lift = Side.NONE if pending_lift == side else side
			return

	pending_lift = Side.NONE
	for side in range(feet.size()):
		if (lifts & (1 << side)) != 0:
			feet[side].planted = false
			feet[side].load = 0.0

	if torso_owner != Side.NONE and feet[torso_owner].planted:
		return
	torso_owner = Side.NONE
	for side in range(feet.size()):
		if feet[side].planted:
			torso_owner = side
			break


func _finish_weight_transfer() -> void:
	if pending_lift == Side.NONE:
		return
	var lifting := feet[pending_lift]
	var standing_side := 1 - pending_lift
	var standing := feet[standing_side]
	var load := lifting.load + standing.load
	var offset := heading * (pelvis.z - standing.sole.z)
	var relative_speed := heading * (velocity.z - line.velocity_at(standing.station).z)
	var projected_offset := offset + relative_speed * 0.25
	if standing.load < maxf(LIFT_MIN_LOAD, load * LIFT_MIN_LOAD_SHARE) or absf(relative_speed) > LIFT_MAX_RELATIVE_SPEED:
		return
	if offset < -TOE_LEVER or offset > HEEL_LEVER or projected_offset < -TOE_LEVER or projected_offset > HEEL_LEVER:
		return
	lifting.planted = false
	lifting.load = 0.0
	torso_owner = standing_side
	pending_lift = Side.NONE


func _update_transfer_pitch(delta: float, stick_pitch: float) -> void:
	var target_pitch := 0.0
	var assist := automatic_weight_transfer or recovery == Recovery.CORRECTING
	if assist and feet[Side.LEFT].planted and feet[Side.RIGHT].planted:
		var standing_z := feet[torso_owner].sole.z
		var other_z := feet[1 - torso_owner].sole.z
		var target_z := lerpf(standing_z, other_z, NEW_FOOT_SHARE)
		var limit := PLANT_PITCH_LIMIT
		if pending_lift != Side.NONE:
			target_z = feet[1 - pending_lift].sole.z
			limit = LIFT_PITCH_LIMIT
		else:
			var within_stance := clampf(pelvis.z, minf(standing_z, other_z), maxf(standing_z, other_z))
			limit *= 1.0 - smoothstep(0.04, 0.15, absf(pelvis.z - within_stance))
		var speed := clampf((target_z - pelvis.z) * 2.5, -TRANSFER_MAX_SPEED, TRANSFER_MAX_SPEED)
		target_pitch = clampf((velocity.z - speed) * 2.5, -limit, limit)
		# Yield faster when the controller would counter the player's lean.
		var gain := 1.0 - absf(stick_pitch)
		target_pitch *= gain * gain * gain if target_pitch * stick_pitch < 0.0 else gain
	transfer_pitch = move_toward(transfer_pitch, target_pitch, TRANSFER_LEAN_SPEED * delta)


func _update_postural_reflex(delta: float) -> void:
	var standing := feet[torso_owner]
	var other := feet[1 - torso_owner]
	var support := standing.sole
	var load := standing.load + other.load
	if other.planted and load > 0.0:
		support = support.lerp(other.sole, other.load / load)
	var sway := atan2(pelvis.x - support.x, maxf(MIN_HIP_CLEARANCE, pelvis.y - support.y))
	var tilt := maxf(absf(sway), absf(sway + lean.x))
	var tilt_gain := 1.0 - smoothstep(0.035, 0.18, tilt)
	var speed_gain := 1.0 - smoothstep(0.12, 0.65, absf(velocity.x))
	var correction := 0.0
	if postural_reflex_enabled and load > 1.0:
		correction = clampf(-sway * 18.0, -REFLEX_MAX_ACCEL, REFLEX_MAX_ACCEL) * tilt_gain * speed_gain

	# Integrate the reflex as torso rotation. Translation still comes from contact forces.
	var angular_accel := correction - postural_roll * REFLEX_RETURN_SPRING - _postural_roll_speed * REFLEX_DAMPING
	_postural_roll_speed += angular_accel * delta
	postural_roll += _postural_roll_speed * delta


func _update_recovery(delta: float, requested: bool, manual_input: bool, pressed_bumper: bool) -> void:
	if mode != Mode.REGULAR:
		return
	if pressed_bumper:
		_clear_recovery()
		return

	if requested and recovery == Recovery.IDLE:
		recovery = Recovery.WAITING
		_recovery_wait = RECOVERY_RELEASE_TIME

	if recovery == Recovery.WAITING:
		var supported := feet[0].load + feet[1].load > MASS * GRAVITY * 0.20
		if not manual_input and supported:
			_begin_recovery()
		else:
			_recovery_wait -= delta
			if _recovery_wait <= 0.0:
				_clear_recovery()
	elif recovery != Recovery.IDLE and manual_input:
		_clear_recovery()


func _begin_recovery() -> void:
	if phase == Phase.LANDING:
		_finish_landing()
	manual_landing = false
	recovery = Recovery.CORRECTING
	jump_prepared = false
	for foot in feet:
		foot.plant_request_time = 0.0
		foot.feedback_time = 0.0
	if feet[0].planted and feet[1].planted and pending_lift == Side.NONE:
		# Use the usual weight transfer and lift checks to get back to one foot.
		var other := 1 - torso_owner
		pending_lift = torso_owner if feet[other].load > feet[torso_owner].load else other
		_recovery_lift = pending_lift


func _recovery_rest_lean() -> Vector2:
	# Only explicit Recover supplies the counterlean for a custom stance.
	var offset := (_resting_width - REST_WIDTH) * side_sign(1 - torso_owner)
	var angle := asin(-offset * SWING_LEVER / (TORSO_LEVER * ONE_FOOT_TORSO_SCALE))
	return Vector2(facing.x.x, -facing.x.z) * angle


func _recovery_correction(delta: float) -> Vector2:
	var standing := feet[torso_owner]
	var other := feet[1 - torso_owner]
	var support := standing.sole
	var support_speed := line.velocity_at(standing.station)
	var leverage := LEAN_LIMIT * TORSO_LEVER
	if other.planted:
		var share := other.load / maxf(1.0, standing.load + other.load)
		support = support.lerp(other.sole, share)
		support_speed = support_speed.lerp(line.velocity_at(other.station), share)
	else:
		leverage = leverage * ONE_FOOT_TORSO_SCALE + Vector2(SWING_SIDE_REACH, SWING_FORWARD_REACH) * SWING_LEVER

	# Recompute the same stick commands a player can give as the body and strap move.
	var offset := pelvis - support
	var sway_speed := velocity - support_speed * 0.35
	var shift := -1.75 * Vector2(offset.x, -offset.z) - 0.46 * Vector2(sway_speed.x, -sway_speed.z)
	if other.planted:
		shift.y = 0.0
	_recovery_stick = _recovery_stick.move_toward((shift / leverage).limit_length(), RECOVERY_STICK_SPEED * delta)
	return _recovery_stick


func _recovery_knee_flex(delta: float, sideways_input: float) -> float:
	var target := RECOVERY_BRACE * smoothstep(0.08, 0.8, absf(sideways_input))
	var rate := 0.85 if target > _recovery_brace else 0.19
	_recovery_brace = move_toward(_recovery_brace, target, rate * delta)
	var support_speed := line.velocity_at(feet[torso_owner].station)
	var slip := absf(velocity.x - support_speed.x)
	var arrest := 0.28 * smoothstep(0.30, 0.96, slip)
	# Let the knee yield on the rebound and extend gently as the strap sinks.
	return clampf(_recovery_brace + arrest + velocity.y * 0.09, 0.0, 0.48)


func _check_recovery_settled(delta: float) -> void:
	var standing := feet[torso_owner]
	var other_side := 1 - torso_owner
	var other := feet[other_side]
	var offset := pelvis - standing.sole
	var still := (
		not other.planted and Vector2(offset.x, offset.z).length() < 0.004
		and velocity.length() < 0.005 and lean.distance_to(_recovery_rest_lean()) < 0.014
		and absf(postural_roll) < 0.008 and absf(transfer_pitch) < 0.008
		and absf(standing.flex - resting_crouch()) < 0.01
		and other.sole.distance_to(_swing_target(other_side, Vector2.ZERO)) < 0.009
	)
	if still:
		for node_speed in line.velocities:
			if node_speed.length_squared() > 0.008 * 0.008:
				still = false
				break

	# Closed-loop corrections taper to neutral and can hold the resting stance until
	# the player moves again. No pose, velocity, contact or strap state is reset.
	_recovery_still_time = _recovery_still_time + delta if still else 0.0
	if _recovery_still_time >= RECOVERY_SETTLE_TIME:
		recovery = Recovery.SETTLED


func _clear_recovery() -> void:
	if _recovery_lift != Side.NONE and pending_lift == _recovery_lift:
		pending_lift = Side.NONE
	recovery = Recovery.IDLE
	_recovery_wait = 0.0
	_recovery_still_time = 0.0
	_recovery_stick = Vector2.ZERO
	_recovery_brace = 0.0
	_recovery_lift = Side.NONE


func catch_station() -> float:
	if mode != Mode.REGULAR or phase != Phase.BALANCING or recovery != Recovery.IDLE or torso_owner == Side.NONE:
		return -1.0
	var side := 1 - torso_owner
	var foot := feet[side]
	if foot.planted:
		return -1.0
	var station := line.closest_station(foot.sole)
	return station if _plant_rejection(side, station, line.point_at(station)).is_empty() else -1.0


func _try_plant(side: int, delta: float) -> void:
	var foot := feet[side]
	var station := line.closest_station(foot.sole)
	var contact := line.point_at(station)
	var offset := foot.sole - contact
	var reason := _plant_rejection(side, station, contact)
	if not reason.is_empty():
		if foot.plant_request_time > 0.0:
			foot.plant_request_time = maxf(0.0, foot.plant_request_time - delta)
			if foot.plant_request_time > 0.0:
				return
		elif (
			mode == Mode.REGULAR and Vector2(offset.x, offset.z).length() <= PLANT_APPROACH_HORIZONTAL
			and offset.y >= -0.13 and offset.y <= PLANT_HEIGHT + 0.09
		):
			foot.plant_request_time = PLANT_BUFFER_TIME
			foot.feedback_time = 0.0
			return
		foot.feedback = reason
		foot.feedback_time = 0.75
		return

	foot.planted = true
	foot.support_heading = heading
	foot.station = station
	foot.sole = contact
	foot.feedback_time = 0.0
	foot.plant_request_time = 0.0


func _plant_rejection(side: int, station: float, contact: Vector3) -> String:
	var offset := feet[side].sole - contact
	var horizontal := REGULAR_PLANT_HORIZONTAL if mode == Mode.REGULAR else PLANT_HORIZONTAL
	if station < 0.19 or station > line.span - 0.19:
		return "AT THE ANCHOR"
	if Vector2(offset.x, offset.z).length() > horizontal:
		return "MISSED THE LINE"
	if offset.y < -0.07 or offset.y > PLANT_HEIGHT:
		return "FOOT HEIGHT"
	var ankle := contact + Vector3.UP * ANKLE_HEIGHT
	if hip_at(side).distance_to(ankle) > MAX_PLANTED_REACH - 0.025:
		return "OUT OF REACH"
	var other := feet[1 - side]
	if other.planted and absf(other.station - station) < MIN_STEP:
		return "TOO CLOSE TO OTHER FOOT"
	return ""


func _load_legs(weight_shift: Vector3) -> float:
	var max_load := MAX_PUSH_LOAD if jump_prepared else MAX_LEG_LOAD
	for foot in feet:
		if not foot.planted:
			continue
		foot.sole = line.point_at(foot.station)
		var leg := pelvis - foot.sole
		var reach := _leg_reach(foot.flex)
		var relative_velocity := velocity - line.velocity_at(foot.station)
		var travel_rate := relative_velocity.dot(leg.normalized())
		# During push-off the spring's rest length is itself moving. The
		# extra drive passes through the shoe and loads the line equally.
		if jump_prepared:
			travel_rate -= foot.extension_speed
		var compression := reach - leg.length()
		var load := LEG_STIFFNESS * compression - LEG_DAMPING * travel_rate
		if phase == Phase.LANDING:
			# Straight knees stiffen under deep compression. Flexing gives the
			# impact more travel before that stiffer part of the spring engages.
			if travel_rate <= 0.0:
				load += LEG_STIFFNESS * maxf(0.0, compression - 0.10 - foot.flex * 0.25)
			else:
				# Yield on the way back up without damping a fresh leg drive.
				load -= REBOUND_DAMPING * travel_rate
		foot.load = clampf(load, 0.0, max_load)

	var left := feet[Side.LEFT]
	var right := feet[Side.RIGHT]
	var total := left.load + right.load
	if not left.planted or not right.planted or total < 0.001:
		return pelvis.z

	# Keep the springs' combined support and let the knees yield differentially.
	# The share follows the player, with a little lead for relative momentum.
	var span := right.sole.z - left.sole.z
	var raw_share := right.load / total
	if absf(span) < 0.001:
		return lerpf(left.sole.z, right.sole.z, raw_share)
	var support_speed := lerpf(line.velocity_at(left.station).z, line.velocity_at(right.station).z, raw_share)
	var projected := pelvis.z + weight_shift.z * 0.70 + (velocity.z - support_speed) * LOAD_LOOKAHEAD
	var share := clampf((projected - left.sole.z) / span, 0.0, 1.0)
	right.load = clampf(lerpf(right.load, total * share, KNEE_COMPLIANCE),
		maxf(0.0, total - max_load), minf(total, max_load))
	left.load = total - right.load
	return lerpf(left.sole.z, right.sole.z, right.load / total)


func _step_coupled_bodies(delta: float, weight_shift: Vector3) -> void:
	line.begin_step()
	var body_force := Vector3.DOWN * MASS * GRAVITY
	var support_z := _load_legs(weight_shift)
	var both := feet[Side.LEFT].planted and feet[Side.RIGHT].planted
	for foot in feet:
		if not foot.planted:
			continue
		var leg := pelvis - foot.sole
		var relative_velocity := velocity - line.velocity_at(foot.station)
		# Ankle tension moves pressure within the sole. Heel to toe has more
		# leverage and damping than the narrow strip across the line.
		var roll := leg.x * 0.79 + relative_velocity.x * 0.125 + weight_shift.x * 0.17
		if phase == Phase.LANDING:
			var edge := _landing_roll * smoothstep(0.0, IMPACT_TIME, _landing_time)
			roll += edge * (0.55 if both else 1.0) * (1.0 - foot.flex * 0.75)
		var pitch := leg.z * 1.13 + relative_velocity.z * 0.21 + weight_shift.z * 0.19
		if both:
			# One shared ankle correction avoids opposing toe and heel stops.
			pitch = pelvis.z - support_z + relative_velocity.z * 0.04 + weight_shift.z * 0.19
		# Ease the asymmetric pressure limits as the shoe turns toward the other anchor.
		var pressure := clampf(heading * pitch, -TOE_LEVER, HEEL_LEVER)
		if turn_direction != 0 and turn_direction == stance:
			var reversed := clampf(heading * pitch, -HEEL_LEVER, TOE_LEVER)
			pressure = lerpf(pressure, reversed, smoothstep(0.0, 1.0, turn_progress))
		var pressure_station := foot.station - heading * pressure
		var pressure_point := line.point_at(pressure_station)
		pressure_point.x += clampf(roll, -SOLE_HALF_WIDTH, SOLE_HALF_WIDTH)
		foot.pressure_point = pressure_point
		var brace := pelvis + weight_shift - pressure_point
		brace.x *= 0.73
		brace.z *= 0.73
		var force := brace.normalized() * foot.load
		if mode == Mode.REGULAR:
			# Resist relative motion only. Fore-aft bracing is deliberately much
			# weaker so the athlete can ride the moving line.
			var slip := velocity - line.velocity_at(pressure_station)
			var damping := REGULAR_LATERAL_DAMPING + TRIGGER_LATERAL_DAMPING * foot.brace
			var limit := foot.load * BRACE_FORCE_SHARE
			var load_ratio := foot.load / (MASS * GRAVITY)
			force.x += clampf(-slip.x * damping * load_ratio, -limit, limit)
			force.z -= slip.z * TRIGGER_FORE_AFT_DAMPING * foot.brace * load_ratio
		body_force += force
		line.add_force(pressure_station, -force)
	line.integrate(delta)
	velocity += body_force * (delta / MASS)
	pelvis += velocity * delta


func _update_swing(side: int, stick: Vector2, delta: float) -> void:
	var foot := feet[side]
	if foot.planted:
		return
	foot.sole = foot.sole.move_toward(_swing_target(side, stick.limit_length()), SWING_SPEED * delta)


func _swing_target(side: int, stick: Vector2, width: float = _resting_width) -> Vector3:
	var sweep := smoothstep(0.58, 1.0, absf(stick.x))
	var neutral := facing.x * side_sign(side) * width
	var horizontal := stick.x * SWING_SIDE_REACH
	horizontal += signf(stick.x) * sweep * 0.16
	var forward := stick.y * SWING_FORWARD_REACH
	var foot := pelvis + neutral + Vector3(horizontal, 0.0, -forward)
	var strap := line.point_at(line.span * 0.5 - foot.z)
	# Crouching lowers the hips. Extra trigger flex on the free leg lifts its shoe.
	var tuck := maxf(0.0, feet[side].flex - _resting_flex)
	foot.y = maxf(pelvis.y - 0.76 + 0.22 * tuck, strap.y + 0.060 + 0.19 * tuck) + sweep * 0.10
	var hip := pelvis + facing.x * HIP_SPACING * side_sign(side)
	var ankle := foot + Vector3.UP * ANKLE_HEIGHT
	var reach := THIGH_LENGTH + SHIN_LENGTH - 0.014
	return hip + (ankle - hip).limit_length(reach) - Vector3.UP * ANKLE_HEIGHT


func _leg_reach(flex: float) -> float:
	return STANDING_REACH - CROUCH_TRAVEL * flex


func hip_at(side: int) -> Vector3:
	# Keep the reach reference fixed for the lifetime of a loaded contact.
	var direction := feet[side].support_heading if feet[side].planted else heading
	return pelvis + Vector3.RIGHT * HIP_SPACING * side_sign(side) * direction


func side_sign(side: int) -> float:
	return -1.0 if side == Side.LEFT else 1.0


func torso_basis() -> Basis:
	var tilt := lean + Vector2(postural_roll, transfer_pitch)
	if phase in [Phase.FALLING, Phase.LANDED]:
		tilt = tilt.lerp(_fall_direction * 1.42, fall_progress)
	return Basis.from_euler(Vector3(-tilt.y, 0.0, -tilt.x))


func _begin_fall() -> void:
	phase = Phase.FALLING
	manual_landing = false
	landing_feet = 0
	torso_owner = Side.NONE
	pending_lift = Side.NONE
	jump_prepared = false
	_clear_recovery()
	var direction := Vector2(velocity.x, -velocity.z)
	_fall_direction = direction.normalized() if direction.length() > 0.08 else Vector2.DOWN
	for foot in feet:
		foot.planted = false
		foot.load = 0.0
		foot.feedback_time = 0.0
		foot.plant_request_time = 0.0
		foot.brace = 0.0


func _step_fall(delta: float) -> void:
	for substep in range(SUBSTEPS):
		line.begin_step()
		line.integrate(delta / SUBSTEPS)
	if phase == Phase.LANDED:
		return

	fall_progress = minf(1.0, fall_progress + delta * 2.8)
	velocity.y -= GRAVITY * delta
	pelvis += velocity * delta
	if pelvis.y < fall_limit_y + 0.23:
		pelvis.y = fall_limit_y + 0.23
		velocity = Vector3.ZERO
		fall_progress = 1.0
		phase = Phase.LANDED
	for side in range(feet.size()):
		var offset := facing * Vector3(side_sign(side) * 0.21, -0.67, 0.18)
		offset += Vector3(-_fall_direction.x, 0.0, _fall_direction.y) * fall_progress * 0.43
		var loose_foot := pelvis + offset
		loose_foot.y = maxf(loose_foot.y, fall_limit_y + 0.015)
		feet[side].sole = feet[side].sole.move_toward(loose_foot, delta * 10.0)
