extends RefCounted

const ElasticLine = preload("res://scripts/elastic_line.gd")

enum Side { LEFT, RIGHT, NONE }
enum Phase { BALANCING, FALLING, LANDED }

const MASS := 58.0
const GRAVITY := 9.81
const START_FRACTION := 1.0 / 3.0
const STANDING_REACH := 0.89
const CROUCH_TRAVEL := 0.49
const MIN_HIP_CLEARANCE := 0.20
const PLANTED_FLEX_SPEED := 2.25
const FREE_FLEX_SPEED := 4.5
const LEG_STIFFNESS := 6600.0
const LEG_DAMPING := 520.0
const MAX_LEG_LOAD := 1350.0
const HIP_SPACING := 0.11
const ANKLE_HEIGHT := 0.060
const THIGH_LENGTH := 0.44
const SHIN_LENGTH := 0.43
const MAX_PLANTED_REACH := THIGH_LENGTH + SHIN_LENGTH + 0.035
const SWING_SIDE_REACH := 0.52
const SWING_FORWARD_REACH := 0.63
const SWING_SPEED := 4.8
const SWING_LEVER := 0.39
const ONE_FOOT_TORSO_SCALE := 0.30
const PLANT_HORIZONTAL := 0.097
const PLANT_HEIGHT := 0.13
const MIN_STEP := 0.225
const REST_WIDTH := 0.20
const CROUCH_PRESETS := [0.0, 0.20, 0.40, 0.60, 0.80, 0.90]
const LEG_SPREADS := [0.10, 0.15, REST_WIDTH, 0.27, 0.34]
const LEG_SPREAD_SPEED := 0.75
const HAND_REACH := 0.466
const LEAN_LIMIT := Vector2(0.50, 0.52)
const RIGID_LEAN_SPEED := 3.0
const SUBSTEPS := 4
const SOLE_HALF_WIDTH := 0.041
const HEEL_LEVER := 0.088
const TOE_LEVER := 0.115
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


class Foot:
	var planted := false
	var station := 0.0
	var sole := Vector3.ZERO
	var flex := 0.0
	var load := 0.0
	var pressure_point := Vector3.ZERO
	var feedback := ""
	var feedback_time := 0.0


var line: ElasticLine
var feet: Array[Foot] = [Foot.new(), Foot.new()]
var pelvis := Vector3.ZERO
var velocity := Vector3.ZERO
var torso_owner := Side.LEFT
var lean := Vector2.ZERO
var phase := Phase.BALANCING
var crouch_index := 0
var leg_spread_index := 2
var fall_progress := 0.0
var pending_lift := Side.NONE
var postural_reflex_enabled := true
var postural_roll := 0.0
var transfer_pitch := 0.0

var _resting_flex := 0.0
var _resting_width := REST_WIDTH
var _fall_direction := Vector2.UP
var _postural_roll_speed := 0.0


func _init(strap: ElasticLine) -> void:
	line = strap
	reset()


func reset(starting_side: int = Side.LEFT) -> void:
	var start_station := line.span * START_FRACTION
	line.reset(start_station, MASS * GRAVITY)
	phase = Phase.BALANCING
	torso_owner = starting_side
	fall_progress = 0.0
	lean = Vector2.ZERO
	velocity = Vector3.ZERO
	_resting_flex = resting_crouch()
	_resting_width = leg_spread()
	pending_lift = Side.NONE
	postural_roll = 0.0
	_postural_roll_speed = 0.0
	transfer_pitch = 0.0

	for foot in feet:
		foot.planted = false
		foot.station = start_station
		foot.flex = _resting_flex
		foot.load = 0.0
		foot.feedback = ""
		foot.feedback_time = 0.0

	var standing := feet[starting_side]
	standing.planted = true
	standing.load = MASS * GRAVITY
	standing.sole = line.point_at(standing.station)
	standing.pressure_point = standing.sole
	pelvis = standing.sole + Vector3.UP * (_leg_reach(_resting_flex) - MASS * GRAVITY / LEG_STIFFNESS)
	var other_side := 1 - starting_side
	feet[other_side].sole = _swing_target(other_side, Vector2.ZERO)


func adjust_crouch(change: int) -> void:
	crouch_index = clampi(crouch_index + change, 0, CROUCH_PRESETS.size() - 1)


func adjust_leg_spread(change: int) -> void:
	if phase == Phase.BALANCING and feet[Side.LEFT].planted != feet[Side.RIGHT].planted:
		leg_spread_index = clampi(leg_spread_index + change, 0, LEG_SPREADS.size() - 1)


func resting_crouch() -> float:
	return CROUCH_PRESETS[crouch_index]


func leg_spread() -> float:
	return LEG_SPREADS[leg_spread_index]


func step(
	delta: float,
	left_stick: Vector2,
	right_stick: Vector2,
	left_trigger: float,
	right_trigger: float,
	bumpers: int
) -> void:
	if phase != Phase.BALANCING:
		_step_fall(delta)
		return

	for foot in feet:
		foot.feedback_time = maxf(0.0, foot.feedback_time - delta)
	_resting_width = move_toward(_resting_width, leg_spread(), LEG_SPREAD_SPEED * delta)
	_update_swing(Side.LEFT, left_stick, delta)
	_update_swing(Side.RIGHT, right_stick, delta)
	_toggle_feet(bumpers)
	_finish_weight_transfer()

	if torso_owner == Side.NONE:
		_begin_fall()
		return

	var stick := left_stick if torso_owner == Side.LEFT else right_stick
	var target_lean := stick.limit_length() * LEAN_LIMIT
	lean = lean.move_toward(target_lean, RIGID_LEAN_SPEED * delta) if line.rigid else target_lean
	if feet[Side.LEFT].planted and feet[Side.RIGHT].planted:
		var crouch := maxf(left_trigger, right_trigger)
		left_trigger = crouch
		right_trigger = crouch
	var rest := resting_crouch()
	_resting_flex = move_toward(_resting_flex, rest, FREE_FLEX_SPEED * delta)
	_update_flex(feet[Side.LEFT], rest, left_trigger, delta)
	_update_flex(feet[Side.RIGHT], rest, right_trigger, delta)
	_update_transfer_pitch(delta, stick.y)
	_update_postural_reflex(delta)

	var weight_shift := _balance_shift()
	for substep in range(SUBSTEPS):
		_step_coupled_bodies(delta / SUBSTEPS, weight_shift)

	var beyond_reach := false
	for side in range(feet.size()):
		var foot := feet[side]
		if foot.planted:
			foot.sole = line.point_at(foot.station)
			var ankle := foot.sole + Vector3.UP * ANKLE_HEIGHT
			beyond_reach = beyond_reach or hip_at(side).distance_to(ankle) > MAX_PLANTED_REACH
			beyond_reach = beyond_reach or pelvis.y < foot.sole.y + MIN_HIP_CLEARANCE
	if beyond_reach:
		_begin_fall()


func _update_flex(foot: Foot, rest: float, trigger: float, delta: float) -> void:
	# A planted leg lowers the body's weight over time.
	var speed := PLANTED_FLEX_SPEED if foot.planted else FREE_FLEX_SPEED
	foot.flex = move_toward(foot.flex, lerpf(rest, 1.0, trigger), speed * delta)


func _balance_shift() -> Vector3:
	var body_up := torso_basis().y
	var torso_shift := Vector3(body_up.x, 0.0, body_up.z) * 0.43
	var other_side := 1 - torso_owner
	var other := feet[other_side]
	if other.planted:
		return torso_shift

	# The free leg's actual extension from its resting pose shifts the load
	# through the standing leg. The torso makes smaller trims in this stance.
	var extension := other.sole - _swing_target(other_side, Vector2.ZERO)
	var swing_shift := Vector3(extension.x, 0.0, extension.z) * SWING_LEVER
	return torso_shift * ONE_FOOT_TORSO_SCALE + swing_shift


func _toggle_feet(bumpers: int) -> void:
	if bumpers == 0:
		return

	var lifts := 0
	for side in range(feet.size()):
		var bit := 1 << side
		if (bumpers & bit) == 0:
			continue
		if feet[side].planted:
			lifts |= bit
		else:
			_try_plant(side)

	if feet[Side.LEFT].planted and feet[Side.RIGHT].planted:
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
	var offset := pelvis.z - standing.sole.z
	var relative_speed := velocity.z - line.velocity_at(standing.station).z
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
	if feet[Side.LEFT].planted and feet[Side.RIGHT].planted:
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
		target_pitch = clampf((velocity.z - speed) * 2.5, -limit, limit) * (1.0 - absf(stick_pitch))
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


func _try_plant(side: int) -> void:
	var foot := feet[side]
	var station := line.closest_station(foot.sole)
	var contact := line.point_at(station)
	var offset := foot.sole - contact

	var reason := ""
	if station < 0.19 or station > line.span - 0.19:
		reason = "AT THE ANCHOR"
	elif Vector2(offset.x, offset.z).length() > PLANT_HORIZONTAL:
		reason = "MISSED THE LINE"
	elif offset.y < -0.07 or offset.y > PLANT_HEIGHT:
		reason = "FOOT HEIGHT"
	elif hip_at(side).distance_to(contact + Vector3.UP * ANKLE_HEIGHT) > MAX_PLANTED_REACH - 0.025:
		reason = "OUT OF REACH"
	else:
		var other := feet[1 - side]
		if other.planted and absf(other.station - station) < MIN_STEP:
			reason = "TOO CLOSE TO OTHER FOOT"

	if not reason.is_empty():
		foot.feedback = reason
		foot.feedback_time = 0.75
		return

	foot.planted = true
	foot.station = station
	foot.sole = contact
	foot.feedback_time = 0.0


func _step_coupled_bodies(delta: float, weight_shift: Vector3) -> void:
	line.begin_step()
	var body_force := Vector3.DOWN * MASS * GRAVITY
	for foot in feet:
		if not foot.planted:
			continue
		var contact := line.point_at(foot.station)
		var leg := pelvis - contact
		var reach := _leg_reach(foot.flex)
		var relative_velocity := velocity - line.velocity_at(foot.station)
		var travel_rate := relative_velocity.dot(leg.normalized())
		var load := LEG_STIFFNESS * (reach - leg.length()) - LEG_DAMPING * travel_rate
		foot.load = clampf(load, 0.0, MAX_LEG_LOAD)

		# Ankle tension moves pressure within the sole. Heel to toe has more
		# leverage and damping than the narrow strip across the line.
		var roll := leg.x * 0.79 + relative_velocity.x * 0.125 + weight_shift.x * 0.17
		var pitch := leg.z * 1.13 + relative_velocity.z * 0.21 + weight_shift.z * 0.19
		var pressure_station := foot.station - clampf(pitch, -TOE_LEVER, HEEL_LEVER)
		var pressure_point := line.point_at(pressure_station)
		pressure_point.x += clampf(roll, -SOLE_HALF_WIDTH, SOLE_HALF_WIDTH)
		foot.pressure_point = pressure_point
		var brace := pelvis + weight_shift - pressure_point
		brace.x *= 0.73
		brace.z *= 0.73
		var force := brace.normalized() * foot.load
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


func _swing_target(side: int, stick: Vector2) -> Vector3:
	var sweep := smoothstep(0.58, 1.0, absf(stick.x))
	var horizontal := side_sign(side) * _resting_width + stick.x * SWING_SIDE_REACH
	horizontal += signf(stick.x) * sweep * 0.16
	var forward := stick.y * SWING_FORWARD_REACH
	var foot := pelvis + Vector3(horizontal, 0.0, -forward)
	var strap := line.point_at(line.span * 0.5 - foot.z)
	# Crouching lowers the hips. Extra trigger flex on the free leg lifts its shoe.
	var tuck := maxf(0.0, feet[side].flex - _resting_flex)
	foot.y = maxf(pelvis.y - 0.76 + 0.22 * tuck, strap.y + 0.060 + 0.19 * tuck) + sweep * 0.10
	var hip := hip_at(side)
	var ankle := foot + Vector3.UP * ANKLE_HEIGHT
	var reach := THIGH_LENGTH + SHIN_LENGTH - 0.014
	return hip + (ankle - hip).limit_length(reach) - Vector3.UP * ANKLE_HEIGHT


func _leg_reach(flex: float) -> float:
	return STANDING_REACH - CROUCH_TRAVEL * flex


func hip_at(side: int) -> Vector3:
	return pelvis + Vector3.RIGHT * HIP_SPACING * side_sign(side)


func side_sign(side: int) -> float:
	return -1.0 if side == Side.LEFT else 1.0


func torso_basis() -> Basis:
	var tilt := lean + Vector2(postural_roll, transfer_pitch)
	if phase != Phase.BALANCING:
		tilt = tilt.lerp(_fall_direction * 1.42, fall_progress)
	return Basis.from_euler(Vector3(-tilt.y, 0.0, -tilt.x))


func _begin_fall() -> void:
	phase = Phase.FALLING
	torso_owner = Side.NONE
	pending_lift = Side.NONE
	var direction := Vector2(velocity.x, -velocity.z)
	_fall_direction = direction.normalized() if direction.length() > 0.08 else Vector2.DOWN
	for foot in feet:
		foot.planted = false
		foot.load = 0.0
		foot.feedback_time = 0.0


func _step_fall(delta: float) -> void:
	for substep in range(SUBSTEPS):
		line.begin_step()
		line.integrate(delta / SUBSTEPS)
	if phase == Phase.LANDED:
		return

	fall_progress = minf(1.0, fall_progress + delta * 2.8)
	velocity.y -= GRAVITY * delta
	pelvis += velocity * delta
	if pelvis.y < 0.23:
		pelvis.y = 0.23
		velocity = Vector3.ZERO
		fall_progress = 1.0
		phase = Phase.LANDED
	for side in range(feet.size()):
		var offset := Vector3(side_sign(side) * 0.21, -0.67, 0.18)
		offset += Vector3(-_fall_direction.x, 0.0, _fall_direction.y) * fall_progress * 0.43
		var loose_foot := pelvis + offset
		loose_foot.y = maxf(loose_foot.y, 0.015)
		feet[side].sole = feet[side].sole.move_toward(loose_foot, delta * 10.0)
