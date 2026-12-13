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
const HAND_REACHES := [0.14, 0.27, 0.39, 0.46]
const HAND_LABELS := ["TUCKED", "CLOSE", "OUT", "EXTENDED"]
const LEAN_LIMIT := Vector2(0.50, 0.52)
const RIGID_LEAN_SPEED := 3.0
const SUBSTEPS := 4
const SOLE_HALF_WIDTH := 0.041
const HEEL_LEVER := 0.088
const TOE_LEVER := 0.115
const FORE_AFT_SUPPORT := 0.45
const FORE_AFT_SPRING := 21.0
const FORE_AFT_DAMPING := 6.0
const SINGLE_SUPPORT_ACCEL := 1.6
const DOUBLE_SUPPORT_ACCEL := 4.3
const NEW_FOOT_SHARE := 0.64
const DETACH_ASSIST_TIME := 0.85
const DETACH_SUPPORT_ACCEL := 8.5
const DETACH_SUPPORT_STRENGTH := 0.90
const DETACH_SUPPORT_REACH_BONUS := 0.25


class Foot:
	var planted := false
	var station := 0.0
	var sole := Vector3.ZERO
	var flex := 0.0
	var load := 0.0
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
var hand_reach_index := 2
var fall_progress := 0.0

var _resting_flex := 0.0
var _fall_direction := Vector2.UP
var _detach_assist_remaining := 0.0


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
	_detach_assist_remaining = 0.0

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
	pelvis = standing.sole + Vector3.UP * (_leg_reach(_resting_flex) - MASS * GRAVITY / LEG_STIFFNESS)
	var other_side := 1 - starting_side
	feet[other_side].sole = _swing_target(other_side, Vector2.ZERO)


func adjust_crouch(change: int) -> void:
	crouch_index = clampi(crouch_index + change, 0, CROUCH_PRESETS.size() - 1)


func adjust_hand_reach(change: int) -> void:
	hand_reach_index = clampi(hand_reach_index + change, 0, HAND_REACHES.size() - 1)


func resting_crouch() -> float:
	return CROUCH_PRESETS[crouch_index]


func hand_reach() -> float:
	return HAND_REACHES[hand_reach_index]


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
	_update_swing(Side.LEFT, left_stick, delta)
	_update_swing(Side.RIGHT, right_stick, delta)
	_toggle_feet(bumpers)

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

	var weight_shift := _balance_shift()
	for substep in range(SUBSTEPS):
		_step_coupled_bodies(delta / SUBSTEPS, weight_shift)
	_detach_assist_remaining = maxf(0.0, _detach_assist_remaining - delta)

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
		var single_lift := lifts == (1 << Side.LEFT) or lifts == (1 << Side.RIGHT)
		_detach_assist_remaining = DETACH_ASSIST_TIME if single_lift else 0.0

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
		var brace := pelvis + weight_shift - pressure_point
		brace.x *= 0.73
		brace.z *= 0.73
		var force := brace.normalized() * foot.load
		body_force += force
		line.add_force(pressure_station, -force)
	# On the rigid rail the center of pressure stays within heel, toe and sole reach.
	if not line.rigid:
		body_force.z += _apply_fore_aft_support(weight_shift.z)
	line.integrate(delta)
	velocity += body_force * (delta / MASS)
	pelvis += velocity * delta


func _apply_fore_aft_support(lean_shift: float) -> float:
	var standing := feet[torso_owner]
	var other := feet[1 - torso_owner]
	var load := standing.load + other.load
	if load < 1.0:
		return 0.0

	var standing_z := line.point_at(standing.station).z
	var other_z := standing_z
	var target_z := standing_z
	var target_speed := line.velocity_at(standing.station).z
	var max_accel := SINGLE_SUPPORT_ACCEL
	var strength := FORE_AFT_SUPPORT
	var reach_bonus := 0.0
	if other.planted:
		other_z = line.point_at(other.station).z
		target_z = lerpf(standing_z, other_z, NEW_FOOT_SHARE) + lean_shift * 0.58
		target_z = clampf(target_z, minf(standing_z, other_z), maxf(standing_z, other_z))
		target_speed = lerpf(target_speed, line.velocity_at(other.station).z, NEW_FOOT_SHARE)
		max_accel = DOUBLE_SUPPORT_ACCEL
	elif _detach_assist_remaining > 0.0:
		# Help the hips settle over the remaining foot before returning to normal support.
		var assist := smoothstep(0.0, DETACH_ASSIST_TIME, _detach_assist_remaining)
		max_accel = lerpf(max_accel, DETACH_SUPPORT_ACCEL, assist)
		strength = lerpf(strength, DETACH_SUPPORT_STRENGTH, assist)
		reach_bonus = DETACH_SUPPORT_REACH_BONUS * assist

	# Support acts within reach, through the same planted feet that carry the load.
	var outside := absf(pelvis.z - clampf(pelvis.z, minf(standing_z, other_z), maxf(standing_z, other_z)))
	var within_reach := 1.0 - smoothstep(0.16 + reach_bonus, 0.42 + reach_bonus, outside)
	var supported := minf(1.0, load / (MASS * GRAVITY))
	var request := (target_z - pelvis.z) * FORE_AFT_SPRING + (target_speed - velocity.z) * FORE_AFT_DAMPING
	var accel := clampf(request, -max_accel, max_accel) * strength * within_reach * supported
	var brace := Vector3.BACK * (MASS * accel)
	for foot in feet:
		if foot.planted:
			line.add_force(foot.station, -brace * (foot.load / load))
	return brace.z


func _update_swing(side: int, stick: Vector2, delta: float) -> void:
	var foot := feet[side]
	if foot.planted:
		return
	foot.sole = foot.sole.move_toward(_swing_target(side, stick.limit_length()), SWING_SPEED * delta)


func _swing_target(side: int, stick: Vector2) -> Vector3:
	var sweep := smoothstep(0.58, 1.0, absf(stick.x))
	var horizontal := side_sign(side) * REST_WIDTH + stick.x * SWING_SIDE_REACH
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
	var tilt := lean
	if phase != Phase.BALANCING:
		tilt = lean.lerp(_fall_direction * 1.42, fall_progress)
	return Basis.from_euler(Vector3(-tilt.y, 0.0, -tilt.x))


func _begin_fall() -> void:
	phase = Phase.FALLING
	torso_owner = Side.NONE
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
