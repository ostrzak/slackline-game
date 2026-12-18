extends SceneTree

const Game = preload("res://main.tscn")
const SlacklineGame = preload("res://scripts/slackline_game.gd")
const Controls = preload("res://scripts/controls.gd")
const Walker = preload("res://scripts/walker.gd")
const ElasticLine = preload("res://scripts/elastic_line.gd")
const CourseView = preload("res://scripts/course_view.gd")

const TICK := 1.0 / 120.0
const TEST_PAD := 13
const LEFT_BUMPER := 1 << Walker.Side.LEFT
const RIGHT_BUMPER := 1 << Walker.Side.RIGHT


class ScriptedControls extends Controls:
	func handle(event: InputEvent) -> void:
		if (event is InputEventJoypadButton or event is InputEventJoypadMotion) and event.device != TEST_PAD:
			return
		super.handle(event)

	func refresh_device() -> void:
		pass


var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_elastic_support()
	_test_catch_and_crouch()
	_test_deep_crouch(ElasticLine.MIN_PRETENSION)
	_test_deep_crouch(ElasticLine.MAX_PRETENSION)
	_test_balance_authority()
	_test_free_leg_width()
	_test_rigid_support()
	_test_manual_recovery()
	_test_manual_recovery(true)
	_test_postural_reflex()
	_test_fore_aft_bracing()
	_test_manual_stance()
	_test_contact_blend()
	for direction in [1.0, -1.0]:
		_test_weight_transfer(direction)
		for lift_original in [true, false]:
			_test_detach_transfer(direction, lift_original, _walker())
			_test_detach_transfer(direction, lift_original, _walker(ElasticLine.MIN_PRETENSION))
			_test_detach_transfer(direction, lift_original, _walker(ElasticLine.MAX_PRETENSION))
			_test_detach_transfer(direction, lift_original, _walker(ElasticLine.DEFAULT_PRETENSION, true))
	_test_manual_lift()
	_test_trailing_foot_reach(1)
	_test_trailing_foot_reach(-1)
	for starting_side in [Walker.Side.LEFT, Walker.Side.RIGHT]:
		_test_walking(1.0, starting_side)
		_test_walking(-1.0, starting_side)
	_test_regular_plant()
	_test_trigger_brace()
	_test_jumps()
	_test_manual_landings()
	_test_rail_rebound()
	_test_recover_on_one_foot(ElasticLine.DEFAULT_PRETENSION, Walker.Side.LEFT)
	_test_recover_on_one_foot(ElasticLine.MIN_PRETENSION, Walker.Side.RIGHT)
	_test_recover_from_two_feet()
	_test_turns()
	_test_turn_contacts()
	_test_turn_jumps()
	await _test_game_inputs()
	await _test_regular_inputs()
	await _test_hud_toggle()
	await _test_camera_controls()
	await _test_turn_inputs()
	await _test_courses_and_starts()
	print("%d/%d slackline checks passed" % [_checks - _failures, _checks])
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: ", description)


func _walker(tension := ElasticLine.DEFAULT_PRETENSION, rigid := false, mode := Walker.Mode.SIMULATION) -> Walker:
	var line := ElasticLine.new(6.4, 1.63, tension)
	line.rigid = rigid
	return Walker.new(line, mode)


func _test_elastic_support() -> void:
	var walker := _walker()
	var line := walker.line
	var station := walker.feet[0].station
	var start := line.point_at(0.0)
	var end := line.point_at(line.span)
	var loaded := line.point_at(station)
	var resting_pelvis := walker.pelvis
	_check(is_equal_approx(station, line.span / 3.0), "the starting foot is one third from the near anchor")
	_check(loaded.y < line.anchor_height - 0.45, "starting foot loads the strap")

	for frame in range(1200):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
	_check(walker.phase == Walker.Phase.BALANCING and walker.pelvis.distance_to(resting_pelvis) < 0.013,
		"the off-center loaded start stays steady over ten seconds")

	var old_pelvis := walker.pelvis
	for frame in range(36):
		line.begin_step()
		line.add_force(station, Vector3.RIGHT * 470.0)
		line.integrate(TICK / 4.0)
	for frame in range(18):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
	_check(absf(walker.pelvis.x - old_pelvis.x) > 0.008,
		"a disturbance applied to the strap feeds back into the body")
	_check(walker.feet[0].sole.is_equal_approx(line.point_at(station)),
		"the planted sole follows the deformed strap")
	_check(line.point_at(0.0) == start and line.point_at(line.span) == end, "anchors stay fixed")

	walker.reset()
	line.set_pretension(ElasticLine.MAX_PRETENSION)
	_check(line.point_at(station).is_equal_approx(loaded), "changing tension preserves the current strap shape")
	for frame in range(720):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
	_check(walker.phase == Walker.Phase.BALANCING and walker.feet[0].station == station
		and line.anchor_height - walker.feet[0].sole.y < 0.09,
		"the live 12,000 N setting reaches a taut, loaded stance")
	var loose := _walker(ElasticLine.MIN_PRETENSION)
	line.set_pretension(ElasticLine.MIN_PRETENSION)
	for frame in range(840):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
	_check(walker.phase == Walker.Phase.BALANCING and walker.feet[0].station == station
		and absf(walker.feet[0].sole.y - loose.feet[0].sole.y) < 0.04
		and line.point_at(0.0) == start and line.point_at(line.span) == end,
		"loosening from maximum tension preserves the contact and anchors")

	var lateral_deflections: Array[float] = []
	for tension in [ElasticLine.MIN_PRETENSION, ElasticLine.MAX_PRETENSION]:
		var tweaked := _walker(tension)
		for frame in range(110):
			tweaked.line.begin_step()
			tweaked.line.add_force(station, Vector3.RIGHT * 240.0)
			tweaked.line.integrate(TICK / 4.0)
		lateral_deflections.append(tweaked.line.point_at(station).x)
	_check(lateral_deflections[0] > lateral_deflections[1] + 0.035,
		"the tight setting deflects less under the same lateral load")


func _test_catch_and_crouch() -> void:
	var walker := _walker()
	var standing_height := walker.pelvis.y - walker.feet[0].sole.y
	for frame in range(58):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.8, 0.0, 0)
	_check(walker.pelvis.y - walker.feet[0].sole.y < standing_height - 0.13
		and walker.feet[0].planted, "a planted leg crouches under the body without releasing its contact")
	walker.reset()
	var foot := walker.feet[1]
	walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, RIGHT_BUMPER)
	_check(not foot.planted and foot.feedback == "MISSED THE LINE", "a bumper misses outside the window")

	var inward := -Walker.REST_WIDTH / Walker.SWING_SIDE_REACH
	for frame in range(14):
		walker.step(TICK, Vector2.ZERO, Vector2(inward, 0.0), 0.0, 0.0, 0)
	walker.step(TICK, Vector2.ZERO, Vector2(inward, 0.0), 0.0, 0.0, RIGHT_BUMPER)
	_check(not foot.planted and foot.feedback == "TOO CLOSE TO OTHER FOOT", "a shoe needs room to plant")

	var reach := Vector2(inward, 0.57)
	var resting_height := foot.sole.y
	for frame in range(30):
		walker.step(TICK, Vector2.ZERO, reach, 0.0, 0.9, 0)
	_check(foot.flex > 0.8 and walker.feet[0].flex == 0.0 and foot.sole.y > resting_height + 0.14,
		"the free leg's trigger tucks its foot independently")
	walker.step(TICK, Vector2.ZERO, reach, 0.0, 0.9, RIGHT_BUMPER)
	_check(not foot.planted and foot.feedback == "FOOT HEIGHT", "a tucked foot has to come down to plant")

	walker.reset()
	for frame in range(17):
		walker.step(TICK, Vector2.ZERO, reach, 0.0, 0.0, 0)
	walker.step(TICK, Vector2.ZERO, reach, 0.0, 0.0, RIGHT_BUMPER)
	_check(foot.planted and walker.feet[0].load > 0.0 and foot.load > 0.0,
		"both planted feet load separate points on the strap")
	for frame in range(36):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.62, 0.26, 0)
	_check(is_equal_approx(foot.flex, 0.62) and is_equal_approx(walker.feet[0].flex, 0.62),
		"the deeper left trigger flexes both planted legs")
	walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.26, 0.62, 0)
	_check(is_equal_approx(foot.flex, 0.62) and is_equal_approx(walker.feet[0].flex, 0.62),
		"the deeper right trigger gives the same crouch")
	_check(walker.lean == Vector2.ZERO, "triggers leave the torso command alone")
	walker.step(TICK, Vector2(0.0, 0.2), Vector2.ZERO, 0.0, 0.0, RIGHT_BUMPER)
	for frame in range(240):
		if not foot.planted:
			break
		_step_with_roles(walker, Walker.Side.LEFT, Vector2(_side_trim(walker), 0.0), Vector2.ZERO)
	_check(not foot.planted and walker.torso_owner == Walker.Side.LEFT,
		"lifting the newer contact keeps the original torso owner")


func _test_deep_crouch(tension: float) -> void:
	var walker := _walker(tension)
	var left := walker.feet[0]
	var right := walker.feet[1]
	walker.adjust_crouch(4)
	for frame in range(110):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.5, 0.0, 0)
	_check(is_equal_approx(walker.resting_crouch(), 0.4) and is_equal_approx(left.flex, 0.7)
		and is_equal_approx(right.flex, 0.4), "half trigger covers half the remaining crouch (%d N)" % tension)

	for frame in range(180):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 1.0, 0.0, 0)
	var single_clearance := walker.pelvis.y - left.sole.y
	_check(walker.phase == Walker.Phase.BALANCING and left.planted and is_equal_approx(left.flex, 1.0)
		and single_clearance > Walker.MIN_HIP_CLEARANCE and single_clearance < 0.37,
		"a full trigger reaches a supported deep crouch on one foot (%d N)" % tension)

	walker.adjust_crouch(3)
	walker.reset()
	_check(is_equal_approx(walker.resting_crouch(), 0.4) and is_equal_approx(left.flex, 0.4)
		and is_equal_approx(right.flex, 0.4) and is_equal_approx(right.sole.x - walker.pelvis.x, Walker.REST_WIDTH),
		"reset keeps the capped preset and neutral foot placement (%d N)" % tension)
	_plant_next_foot(walker, Walker.Side.LEFT, 1.0)
	_check(left.planted and right.planted, "a foot can plant at 40%% resting crouch (%d N)" % tension)
	for frame in range(110):
		walker.step(TICK, Vector2(_side_trim(walker), 0.0), Vector2.ZERO, 0.0, 1.0, 0)
	var dual_clearance := walker.pelvis.y - maxf(left.sole.y, right.sole.y)
	_check(walker.phase == Walker.Phase.BALANCING and left.planted and right.planted
		and is_equal_approx(left.flex, 1.0) and is_equal_approx(right.flex, 1.0) and dual_clearance < 0.37,
		"either trigger can finish a deep crouch with both feet planted (%d N)" % tension)


func _test_balance_authority() -> void:
	for direction in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var torso := _walker()
		var swing := _walker()
		var axis := Vector3(direction.x, 0.0, -direction.y)
		var original_sole := swing.feet[0].sole
		var stick: Vector2 = direction * 0.58
		for frame in range(24):
			torso.step(TICK, stick, Vector2.ZERO, 0.0, 0.0, 0)
			swing.step(TICK, Vector2.ZERO, stick, 0.0, 0.0, 0)
		var lean_speed := torso.velocity.dot(axis)
		var swing_speed := swing.velocity.dot(axis)
		var min_lean_speed := 0.027 if direction.x != 0.0 else 0.016
		var min_strap_shift := 0.008 if direction.x != 0.0 else 0.0045
		_check(lean_speed > min_lean_speed and swing_speed > lean_speed * 2.0 and swing.lean == Vector2.ZERO,
			"free-leg control outweighs torso control with one foot down (stick %s)" % direction)
		_check((swing.feet[0].sole - original_sole).dot(axis) < -min_strap_shift
			and swing.feet[0].planted and not swing.feet[1].planted,
			"the free leg loads and moves the strap through the standing foot (stick %s)" % direction)

	var dual := [_walker(), _walker(), _walker()]
	for walker: Walker in dual:
		var inward := -Walker.REST_WIDTH / Walker.SWING_SIDE_REACH
		var reach := Vector2(inward, 0.57)
		for frame in range(17):
			walker.step(TICK, Vector2.ZERO, reach, 0.0, 0.0, 0)
		walker.step(TICK, Vector2.ZERO, reach, 0.0, 0.0, RIGHT_BUMPER)
	_check(dual[0].feet[1].planted and dual[1].feet[1].planted and dual[2].feet[1].planted,
		"the authority comparison starts with both feet planted")
	for frame in range(24):
		dual[0].step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
		dual[1].step(TICK, Vector2.ZERO, Vector2.RIGHT * 0.58, 0.0, 0.0, 0)
		dual[2].step(TICK, Vector2.RIGHT * 0.58, Vector2.ZERO, 0.0, 0.0, 0)
	_check(dual[1].pelvis.x > dual[0].pelvis.x and dual[1].lean.is_equal_approx(dual[2].lean),
		"the newly planted leg's stick gains equal lean authority after a short delay")
	for owner in [Walker.Side.LEFT, Walker.Side.RIGHT]:
		var w := _walker()
		w.reset(owner)
		_plant_next_foot(w, owner, 1.0)
		var trim := Vector2(0.15, 0.0)
		for tick in 5:
			_step_with_roles(w, owner, trim, -trim)
		_check(w.lean.is_equal_approx(trim * Walker.LEAN_LIMIT), "only the new stick waits after planting")
		for tick in 6:
			_step_with_roles(w, owner, trim, -trim)
		_check(w.lean.is_zero_approx(), "opposite trims cancel once both sticks are active")
		_step_with_roles(w, owner, Vector2.RIGHT, Vector2.RIGHT)
		_check(is_equal_approx(w.lean.x, Walker.LEAN_LIMIT.x), "combined inputs respect the lean limit")
	_check(dual[2].pelvis.x > dual[0].pelvis.x + 0.012 and dual[2].lean.x > 0.20
		and dual[2].feet[1].planted, "torso control takes over when both feet are planted")


func _test_free_leg_width() -> void:
	for owner in [0, 1]:
		var w := _walker(1250.0, true, Walker.Mode.REGULAR)
		w.reset(owner)
		var free: int = 1 - owner
		var sign_x := w.side_sign(free)
		w.adjust_leg_spread(3)
		_idle(w, 1)
		_check((w.feet[free].sole.x - w.pelvis.x) * sign_x < 0.21, "width eases into a new setting")
		_idle(w, 24)
		_check(is_equal_approx(w.leg_spread(), 0.34) and w.lean.is_zero_approx()
			and (w.balance_center().x - w.pelvis.x) * sign_x > 0.05,
			"widening either free leg shifts balance without automatic counterlean")
		w.reset(owner)
		w.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0, true)
		_idle(w, 480)
		_check(w.recovery == Walker.Recovery.SETTLED and w.lean.x * sign_x < -0.4,
			"explicit recovery can hold a wider stance after reset")
		w.adjust_leg_spread(-5)
		w.reset(owner)
		_check(is_equal_approx((w.feet[free].sole.x - w.pelvis.x) * sign_x, 0.10),
			"narrowest free-leg setting survives reset")


func _test_rigid_support() -> void:
	var walker := _walker(ElasticLine.MAX_PRETENSION, true)
	var standing := walker.feet[Walker.Side.LEFT]
	var points := walker.line.points.duplicate()
	var start := walker.pelvis
	for tick in range(600):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
	_check(walker.phase == Walker.Phase.BALANCING and walker.pelvis.distance_to(start) < 0.001
		and is_equal_approx(standing.sole.y, walker.line.anchor_height) and walker.line.points == points,
		"the rigid rail stays level under load and supports a steady centered stance")

	walker.step(TICK, Vector2.RIGHT, Vector2.ZERO, 0.0, 0.0, 0)
	_check(walker.lean.x > 0.0 and walker.lean.x < Walker.LEAN_LIMIT.x * 0.25,
		"the torso begins leaning without snapping to its full angle on the rail")

	walker.reset()
	walker.pelvis.z += 0.16
	for tick in range(300):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
	_check(walker.phase == Walker.Phase.LANDED and walker.line.points == points,
		"the rigid rail cannot pull the hips back from beyond the sole with neutral input")


func _test_manual_recovery(rigid := false) -> void:
	var walker := _walker(ElasticLine.DEFAULT_PRETENSION, rigid)
	var failed := _walker(ElasticLine.DEFAULT_PRETENSION, rigid)
	for frame in range(16):
		walker.step(TICK, Vector2.ZERO, Vector2(0.72, 0.0), 0.0, 0.0, 0)
		failed.step(TICK, Vector2.ZERO, Vector2(0.72, 0.0), 0.0, 0.0, 0)
	for frame in range(24):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
		failed.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)

	for frame in range(300):
		var error := walker.pelvis.x - walker.feet[0].sole.x
		var target_speed := -2.0 * walker.pelvis.x
		var correction := (target_speed - walker.velocity.x) * 4.0 / 8.8 - error
		var stick := Vector2(correction / (Walker.SWING_SIDE_REACH * Walker.SWING_LEVER), 0.0).limit_length()
		walker.step(TICK, Vector2.ZERO, stick, 0.0, 0.0, 0)
		failed.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)

	var surface := "the rigid rail" if rigid else "the slackline"
	_check(failed.phase == Walker.Phase.LANDED, "a sustained lateral wobble needs player correction on %s" % surface)
	_check(walker.phase == Walker.Phase.BALANCING and walker.lean == Vector2.ZERO
		and absf(walker.pelvis.x) < 0.025 and absf(walker.velocity.x) < 0.04,
		"the free leg can recover a visible wobble with a neutral torso on %s" % surface)


func _test_postural_reflex() -> void:
	var slow := _walker(ElasticLine.DEFAULT_PRETENSION, true)
	var quick := _walker(ElasticLine.DEFAULT_PRETENSION, true)
	var far := _walker(ElasticLine.DEFAULT_PRETENSION, true)
	var disabled := _walker(ElasticLine.DEFAULT_PRETENSION, true)
	for walker in [slow, quick, far, disabled]:
		walker.pelvis.x += 0.045
	quick.velocity.x = 0.70
	far.pelvis.x += 0.17
	disabled.postural_reflex_enabled = false
	for walker in [slow, quick, far, disabled]:
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
	_check(slow.postural_roll < 0.0 and absf(slow.postural_roll) < 0.005 and slow.lean == Vector2.ZERO,
		"a small wobble gets a gradual corrective torso rotation")
	_check(absf(quick.postural_roll) < absf(slow.postural_roll) * 0.1 and is_zero_approx(far.postural_roll),
		"the same lean at high lateral speed and a lean beyond the recovery range get no meaningful reflex")
	_check(is_zero_approx(disabled.postural_roll), "the postural reflex can be disabled")
	var prepping := _walker(ElasticLine.DEFAULT_PRETENSION, true, Walker.Mode.REGULAR)
	prepping.pelvis.x += 0.045
	prepping.toggle_jump_prep()
	prepping.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.3, 0.0, 0)
	_check(prepping.postural_roll < 0.0 and prepping.feet[0].brace == 0.0,
		"Jump Prep preserves the small postural reflex while disabling trigger bracing")
	prepping.toggle_jump_prep()
	prepping.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.3, 0.0, 0)
	_check(prepping.postural_roll < 0.0 and prepping.feet[0].brace > 0.0,
		"leaving Jump Prep resumes trigger bracing alongside the reflex")


func _test_fore_aft_bracing() -> void:
	for direction in [-1.0, 1.0]:
		var walker := _walker()
		var origin := walker.pelvis.z
		for frame in range(16):
			walker.step(TICK, Vector2.ZERO, Vector2(0.0, direction * 0.65), 0.0, 0.0, 0)
		_check((origin - walker.pelvis.z) * direction > 0.0025,
			"ankle bracing still allows the free leg to drive fore-aft weight shifts")
		for frame in range(480):
			walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
		_check(walker.phase == Walker.Phase.BALANCING and walker.lean == Vector2.ZERO
			and absf(walker.pelvis.z - origin) < 0.026 and absf(walker.velocity.z) < 0.026,
			"fore-aft support absorbs a small wobble with a neutral torso")

		walker.reset()
		for frame in range(195):
			walker.step(TICK, Vector2.ZERO, Vector2(0.0, direction), 0.0, 0.0, 0)
		_check(walker.phase != Walker.Phase.BALANCING,
			"a sustained full fore-aft swing can overpower the automatic support")


func _centered_stance(rail: bool, crouch: int) -> Walker:
	var walker := _walker(ElasticLine.DEFAULT_PRETENSION, rail, Walker.Mode.REGULAR)
	walker.automatic_weight_transfer = false
	walker.adjust_crouch(crouch)
	walker.reset()
	_place_pair(walker)
	return walker


func _place_pair(walker: Walker) -> void:
	var middle := walker.line.span * 0.5
	walker.line.reset(middle, Walker.MASS * Walker.GRAVITY)
	for side in range(2):
		var foot := walker.feet[side]
		foot.station = middle + walker.side_sign(side) * 0.18
		foot.sole = walker.line.point_at(foot.station)
		foot.planted = true
		foot.load = Walker.MASS * Walker.GRAVITY * 0.5
	var height := Walker.STANDING_REACH - Walker.CROUCH_TRAVEL * walker.resting_crouch()
	walker.pelvis = walker.line.point_at(middle) + Vector3.UP * (height - 0.06)


# Start single-support scenarios at rest in a stance reached on two feet.
func _turned_start(w: Walker, direction: int, count: int) -> void:
	var owner := w.torso_owner
	w.reset(owner)
	_place_pair(w)
	for tap in count:
		w.request_turn(direction)
	_idle(w, 24 * count)
	var heading := w.heading
	var stance := w.stance
	var facing := w.facing
	w.reset(owner)
	w.heading = heading
	w.stance = stance
	w.facing = facing
	w.feet[owner].support_heading = heading
	w.feet[1 - owner].sole = w._swing_target(1 - owner, Vector2.ZERO)


func _test_manual_stance() -> void:
	for rail in [true, false]:
		for crouch in [0, 4]:
			var walker := _centered_stance(rail, crouch)
			for tick in range(360):
				walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
			_check(walker.phase == Walker.Phase.BALANCING and absf(walker.pelvis.z) < 0.001
				and walker.feet[0].load > 250.0 and absf(walker.feet[0].load - walker.feet[1].load) < 1.0,
				"centered manual stance holds equal pressure for three seconds (rail %s, preset %d)" % [rail, crouch])

	for direction in [-1.0, 1.0]:
		var walker := _centered_stance(true, 0)
		var taking_load := walker.feet[1 if direction > 0 else 0]
		var unloading := walker.feet[0 if direction > 0 else 1]
		for tick in range(120):
			walker.step(TICK, Vector2(0.0, direction * 0.35), Vector2.ZERO, 0.0, 0.0, 0)
		_check(taking_load.load > 450.0 and unloading.load < 1.0 and unloading.planted
			and walker.transfer_pitch == 0.0 and walker.pending_lift == Walker.Side.NONE,
			"manual lean can fully unload a planted foot without assist or release (%s)" % direction)

	var unbraced := _centered_stance(false, 4)
	var braced := _centered_stance(false, 4)
	unbraced.brace_strength = 0.0
	for walker in [unbraced, braced]:
		for tick in range(360):
			walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
		walker.velocity.z = -0.30
		for tick in range(60):
			walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
	_check(braced.velocity.z > unbraced.velocity.z and braced.velocity.z < unbraced.velocity.z * 0.90
		and braced.velocity.z < -0.20, "a braced glide retains most forward speed on the moving strap")


func _test_contact_blend() -> void:
	var walker := _walker(ElasticLine.DEFAULT_PRETENSION, true, Walker.Mode.REGULAR)
	walker.automatic_weight_transfer = false
	var aim := Vector2(-0.385, 0.58)
	for frame in range(20):
		walker.step(TICK, Vector2.ZERO, aim, 0.0, 0.0, 0)
	var before := walker.balance_center() - walker.pelvis
	walker.step(TICK, Vector2.ZERO, aim, 0.0, 0.0, RIGHT_BUMPER)
	_check(walker.feet[1].planted and before.z < -0.10
		and (walker.balance_center() - walker.pelvis).distance_to(before) < 0.001,
		"planting carries the free leg's leverage through the first contact tick")
	for frame in range(18):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
	_check(absf(walker.balance_center().z - walker.pelvis.z) < 0.001,
		"the swing contribution fades as the stance takes load")
	walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, LEFT_BUMPER)
	_check(walker.torso_owner == Walker.Side.RIGHT and not walker.feet[0].planted
		and absf(walker.balance_center().z - walker.pelvis.z) < 0.001,
		"manual lift changes controls immediately without a counterweight jump")


func _test_weight_transfer(direction: float) -> void:
	var neutral := _walker()
	var leaning := _walker()
	_plant_next_foot(neutral, Walker.Side.LEFT, direction)
	_plant_next_foot(leaning, Walker.Side.LEFT, direction)
	var neutral_load := neutral.feet[1].load
	var neutral_z := neutral.pelvis.z
	for frame in range(145):
		_step_with_roles(neutral, Walker.Side.LEFT, Vector2(_side_trim(neutral), 0.0), Vector2.ZERO)
		_step_with_roles(leaning, Walker.Side.LEFT, Vector2(_side_trim(leaning), direction * 0.16), Vector2.ZERO)
	_check(neutral.feet[0].planted and neutral.feet[1].planted and absf(neutral.lean.y) < 0.001
		and (neutral_z - neutral.pelvis.z) * direction > 0.10 and neutral.feet[1].load > neutral_load + 55.0,
		"the second foot gains weight without fore-aft stick input")
	_check((neutral.pelvis.z - leaning.pelvis.z) * direction > 0.02
		and leaning.feet[1].load > neutral.feet[1].load + 24.0,
		"a small torso lean can quicken the transfer toward the new foot")

	for frame in range(280):
		_step_with_roles(neutral, Walker.Side.LEFT, Vector2(_side_trim(neutral), 0.0), Vector2.ZERO)
	var near_limit := minf(neutral.feet[0].sole.z, neutral.feet[1].sole.z)
	var far_limit := maxf(neutral.feet[0].sole.z, neutral.feet[1].sole.z)
	_check(neutral.phase == Walker.Phase.BALANCING and neutral.feet[0].planted and neutral.feet[1].planted
		and neutral.pelvis.z >= near_limit and neutral.pelvis.z <= far_limit and absf(neutral.velocity.z) < 0.065,
		"two planted feet can settle without forcing the player to take another step")


func _test_detach_transfer(direction: float, lift_original: bool, walker: Walker) -> void:
	_plant_next_foot(walker, Walker.Side.LEFT, direction)
	# Lift early to continue the step, or lift the new foot after weight has shifted to it.
	var transfer_ticks := 24 if lift_original else 150
	for tick in range(transfer_ticks):
		_step_with_roles(walker, Walker.Side.LEFT, Vector2(_side_trim(walker), 0.0), Vector2.ZERO)

	var lifted_side := Walker.Side.LEFT if lift_original else Walker.Side.RIGHT
	var remaining_side := 1 - lifted_side
	var lifted := walker.feet[lifted_side]
	var standing := walker.feet[remaining_side]
	var started_planted := lifted.planted and standing.planted
	var early_lift := absf(walker.pelvis.z - standing.sole.z) > 0.15
	_step_with_roles(walker, Walker.Side.LEFT, Vector2(_side_trim(walker), 0.0), Vector2.ZERO, 1 << lifted_side)
	var respected_support := not early_lift or (lifted.planted and walker.pending_lift == lifted_side)
	for tick in range(360):
		var owner := walker.torso_owner
		if owner == Walker.Side.NONE:
			break
		_step_with_roles(walker, owner, Vector2(_side_trim(walker), 0.0), Vector2.ZERO)

	var planted_direction := "forward" if direction > 0.0 else "backward"
	var lifted_foot := "original" if lift_original else "newly planted"
	var surface := "rail" if walker.line.rigid else "%d N slackline" % walker.line.pretension
	_check(started_planted and respected_support and walker.phase == Walker.Phase.BALANCING
		and not lifted.planted and standing.planted and walker.torso_owner == remaining_side
		and absf(walker.pelvis.z - standing.sole.z) < 0.06,
		"lifting the %s foot after a %s plant transfers load before release on the %s"
		% [lifted_foot, planted_direction, surface])


func _test_walking(direction: float, starting_side: int, turn := 0) -> void:
	var walker := _walker()
	walker.reset(starting_side)
	if turn != 0:
		_turned_start(walker, turn, 2)
		_check(walker.heading == -1, "two taps reverse the walking direction")
	var transfers := 0
	var start_z := walker.pelvis.z
	for stride in range(4):
		var owner := walker.torso_owner
		var other := 1 - owner
		_plant_next_foot(walker, owner, direction)
		if not walker.feet[other].planted:
			break
		for frame in range(102):
			_step_with_roles(walker, owner, Vector2(_side_trim(walker), direction * 0.18), Vector2.ZERO)
		_step_with_roles(walker, owner, Vector2(_side_trim(walker), 0.0), Vector2.ZERO, 1 << owner)
		for frame in range(240):
			if walker.torso_owner != owner:
				break
			_step_with_roles(walker, owner, Vector2(_side_trim(walker), 0.0), Vector2.ZERO)
		for frame in range(90):
			_step_with_roles(walker, other, Vector2(_side_trim(walker), 0.0), Vector2.ZERO)
		if walker.phase != Walker.Phase.BALANCING or walker.torso_owner != other:
			break
		transfers += 1

	var label := "forward" if direction > 0.0 else "backward"
	var foot := "left" if starting_side == Walker.Side.LEFT else "right"
	_check(transfers == 4 and walker.phase == Walker.Phase.BALANCING
		and (start_z - walker.pelvis.z) * direction * walker.heading > 1.36,
		"four steps %s starting on the %s foot after turn %d" % [label, foot, turn])


func _plant_next_foot(walker: Walker, owner: int, direction: float) -> void:
	var other := 1 - owner
	var support := walker.feet[owner]
	var width := Walker.REST_WIDTH * walker.side_sign(other)
	var aim := Vector2(0.0, 0.58 * direction)
	for frame in range(20):
		var offset := (support.sole.x - walker.pelvis.x) * walker.heading
		aim.x = clampf((offset - width) / Walker.SWING_SIDE_REACH, -0.65, 0.65)
		_step_with_roles(walker, owner, Vector2(_side_trim(walker), 0.0), aim)
	_step_with_roles(walker, owner, Vector2(_side_trim(walker), 0.0), aim, 1 << other)


func _side_trim(walker: Walker) -> float:
	return walker.heading * clampf(-walker.pelvis.x * 7.0 - walker.velocity.x * 2.4, -0.4, 0.4)


func _step_with_roles(walker: Walker, owner: int, torso: Vector2, swing: Vector2, bumper := 0) -> void:
	var left := torso if owner == Walker.Side.LEFT else swing
	var right := torso if owner == Walker.Side.RIGHT else swing
	walker.step(TICK, left, right, 0.0, 0.0, bumper)


func _test_manual_lift() -> void:
	var walker := _walker(ElasticLine.DEFAULT_PRETENSION, true, Walker.Mode.REGULAR)
	_plant_next_foot(walker, Walker.Side.LEFT, 1.0)
	walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, LEFT_BUMPER)
	_check(walker.feet[0].planted and walker.feet[1].planted and walker.pending_lift == Walker.Side.LEFT,
		"an assisted lift waits for the front foot to take the weight")

	walker.automatic_weight_transfer = false
	_check(walker.pending_lift == Walker.Side.NONE, "turning off assistance clears the queued lift")
	walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, LEFT_BUMPER)
	_check(not walker.feet[0].planted and walker.feet[1].planted and walker.torso_owner == Walker.Side.RIGHT
		and walker.pending_lift == Walker.Side.NONE, "manual lift immediately releases the rear foot and hands over the torso")


func _test_trailing_foot_reach(heading: int) -> void:
	for mode in [Walker.Mode.REGULAR, Walker.Mode.SIMULATION]:
		var walker := _walker(ElasticLine.DEFAULT_PRETENSION, true, mode)
		walker.automatic_weight_transfer = false
		if heading < 0:
			_turned_start(walker, -1, 2)
			var rear := walker.feet[0]
			rear.station = walker.line.span - rear.station
			rear.sole = walker.line.point_at(rear.station)
			rear.support_heading = heading
		walker.feet[0].load = 0.0
		var front := walker.feet[1]
		front.planted = true
		front.support_heading = heading
		front.station = 2.6283 if heading > 0 else walker.line.span - 2.6283
		front.sole = walker.line.point_at(front.station)
		front.load = 559.0
		# Just before the rear leg overextends in the rail capture.
		walker.pelvis = Vector3(heading * 0.0241, walker.line.anchor_height + 0.8047, heading * 0.560)
		walker.velocity = Vector3(heading * 0.028, -0.0025, heading * -0.1995)
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
		if mode == Walker.Mode.REGULAR:
			_check(walker.phase == Walker.Phase.BALANCING and walker.feet[0].planted and front.planted,
				"Regular lets the hips move a little farther over the loaded front foot")
			walker.pelvis.z -= heading * 0.06
			walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
			_check(walker.phase == Walker.Phase.FALLING, "a larger forward overreach still causes a fall")
		else:
			_check(walker.phase == Walker.Phase.FALLING, "Simulation uses the original reach limit")


func _test_regular_plant() -> void:
	var regular := _walker(ElasticLine.DEFAULT_PRETENSION, false, Walker.Mode.REGULAR)
	var simulation := _walker()
	var aim := Vector2(-0.385, 0.59)
	for walker in [regular, simulation]:
		walker.step(TICK, Vector2.ZERO, aim, 0.0, 0.0, RIGHT_BUMPER)
	_check(regular.feet[1].plant_request_time > 0.0 and not regular.feet[1].planted
		and simulation.feet[1].plant_request_time == 0.0, "an early plant tap waits only in Regular")
	for frame in range(20):
		for walker in [regular, simulation]:
			walker.step(TICK, Vector2.ZERO, aim, 0.0, 0.0, 0)
	_check(regular.feet[1].planted and regular.feet[1].plant_request_time == 0.0 and not simulation.feet[1].planted,
		"the queued tap catches as soon as the foot reaches the line")

	regular.reset()
	regular.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, RIGHT_BUMPER)
	for frame in range(28):
		regular.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
	for frame in range(20):
		regular.step(TICK, Vector2.ZERO, aim, 0.0, 0.0, 0)
	_check(not regular.feet[1].planted and regular.feet[1].plant_request_time == 0.0 and regular.catch_station() >= 0.0,
		"the catch marker appears when a foot can plant, even after an earlier tap expires")

	regular.reset()
	simulation.reset()
	var graze := Vector2(-0.16, 0.61)
	for walker in [regular, simulation]:
		for frame in range(16):
			walker.step(TICK, Vector2.ZERO, graze, 0.0, 0.0, 0)
		walker.step(TICK, Vector2.ZERO, graze, 0.0, 0.0, RIGHT_BUMPER)
	_check(regular.feet[1].planted and not simulation.feet[1].planted,
		"a deliberate graze catches within the wider horizontal window")


func _test_trigger_brace() -> void:
	var regular := _walker(ElasticLine.DEFAULT_PRETENSION, false, Walker.Mode.REGULAR)
	var simulation := _walker()
	var peak_slip: Array[float] = [0.0, 0.0]
	var strap_sway := 0.0
	for index in range(2):
		var walker := regular if index == 0 else simulation
		for frame in range(95):
			walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.35, 0.0, 0)
		for frame in range(27):
			walker.step(TICK, Vector2.ZERO, Vector2(0.7, 0.0), 0.35, 0.0, 0)
		for frame in range(90):
			walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.35, 0.0, 0)
			if walker.phase != Walker.Phase.BALANCING:
				break
			var standing := walker.feet[0]
			var slip := absf(walker.velocity.x - walker.line.velocity_at(standing.station).x)
			peak_slip[index] = maxf(peak_slip[index], slip)
			if walker == regular:
				strap_sway = maxf(strap_sway, absf(standing.sole.x))
	_check(peak_slip[0] < peak_slip[1] * 0.60 and strap_sway > 0.025 and regular.phase == Walker.Phase.BALANCING,
		"a partial trigger squeeze reduces relative slip while the elastic strap sways")
	_check(regular.feet[0].brace > 0.4 and simulation.feet[0].brace == 0.0,
		"only Regular adds trigger damping to the same knee flex")
	for frame in range(15):
		regular.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.65, 0)
	_check(regular.feet[0].brace == 0.0 and regular.feet[1].brace == 0.0 and regular.feet[1].flex > 0.5,
		"releasing the loaded trigger disengages the brace, and the free trigger flexes independently")
	regular.adjust_crouch(2)
	regular.reset()
	for frame in range(45):
		regular.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.5, 0.0, 0)
	_check(is_equal_approx(regular.feet[0].flex, 0.6) and is_equal_approx(regular.feet[0].brace, 0.6 / 0.65)
		and regular.feet[1].brace == 0.0, "the preset and half trigger share the loaded leg's flex and brace")
	for frame in range(45):
		regular.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
	_check(is_equal_approx(regular.feet[0].flex, 0.2) and is_equal_approx(regular.feet[0].brace, 0.2 / 0.65),
		"releasing the trigger returns flex and bracing to the preset")


func _launch(walker: Walker, depth := 1.0) -> void:
	if not walker.jump_prepared:
		walker.toggle_jump_prep()
	for tick in range(145):
		var left := depth if walker.feet[0].planted else 0.0
		var right := depth if walker.feet[1].planted else 0.0
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, left, right, 0)
	for tick in range(130):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
		if walker.phase != Walker.Phase.BALANCING:
			break
	_check(walker.phase == Walker.Phase.AIRBORNE and walker.velocity.y > 0.0
		and not walker.feet[0].planted and not walker.feet[1].planted,
		"a trigger push launches from loaded contact without a bumper")


func _land(walker: Walker, buttons := 0, flex := 0.0) -> void:
	for tick in range(180):
		if walker.phase != Walker.Phase.AIRBORNE:
			break
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, flex, flex, buttons if tick == 0 else 0)


func _test_jumps() -> void:
	var dropped := _walker(1250.0, true, Walker.Mode.REGULAR)
	dropped.toggle_jump_prep()
	dropped.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, LEFT_BUMPER)
	_check(dropped.phase == Walker.Phase.FALLING, "lifting the last foot in Jump Prep cannot generate thrust")

	for side in [Walker.Side.LEFT, Walker.Side.RIGHT]:
		var hop := _walker(1250.0, false, Walker.Mode.REGULAR)
		hop.reset(side)
		_launch(hop)
		var point := hop.line.point_at(hop.feet[side].station)
		_land(hop)
		_check(hop.phase == Walker.Phase.LANDING and hop.feet[side].planted and not hop.feet[1 - side].planted
			and hop.torso_owner == side and hop.jump_prepared and point.distance_to(hop.feet[side].sole) > 0.03,
			"an untapped hop follows the moving strap and retains its support leg")
		for tick in range(120):
			hop.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
		var sway := hop.pelvis.x * hop.side_sign(side)
		_check(sway > 0.005 and sway < 0.05 and hop.manual_landing and hop.recovery == Walker.Recovery.IDLE,
			"a centered impact leaves a small manual correction toward either supporting hip")

	for direction in [-1.0, 1.0]:
		var travel := _walker(1250.0, false, Walker.Mode.REGULAR)
		travel.toggle_jump_prep()
		var start := travel.feet[0].station
		for tick in range(145):
			travel.step(TICK, Vector2.ZERO, Vector2.ZERO, 1.0, 0.0, 0)
		for tick in range(150):
			travel.step(TICK, Vector2.ZERO, Vector2(0.0, direction * 0.5), 0.0, 0.0, 0)
			if travel.phase == Walker.Phase.LANDING:
				break
		_check(travel.phase == Walker.Phase.LANDING and travel.feet[0].planted
			and (travel.feet[0].station - start) * direction > 0.1,
			"holding a fore-aft input through a jump needs no timed catch (%s)" % direction)

	var dual := _centered_stance(true, 0)
	_launch(dual, 0.65)
	var separation := dual.feet[0].sole.z - dual.feet[1].sole.z
	_land(dual)
	_check(dual.feet[0].planted and dual.feet[1].planted
		and absf(dual.feet[0].sole.z - dual.feet[1].sole.z - separation) < 0.002,
		"an untapped two-foot jump keeps stance width and order")

	var uneven := _walker(ElasticLine.MIN_PRETENSION, false, Walker.Mode.REGULAR)
	_launch(uneven)
	_land(uneven, Walker.BOTH_FEET)
	var staggered := uneven.feet[0].planted != uneven.feet[1].planted
	for tick in range(10):
		uneven.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
	_check(staggered and uneven.feet[0].planted and uneven.feet[1].planted and uneven.manual_landing,
		"the two shoes can contact a sloping line on separate ticks")

	var pump := _walker(1250.0, false, Walker.Mode.REGULAR)
	_launch(pump, 0.8)
	var first_speed := pump.velocity.y
	_land(pump)
	_launch(pump, 0.8)
	_check(pump.velocity.y > first_speed and pump.jump_prepared,
		"a timed second extension on the moving strap can launch faster without rearming")

	var swap := _walker(1250.0, true, Walker.Mode.REGULAR)
	_launch(swap)
	var launch_speed := swap.velocity
	for tick in range(16):
		var button := LEFT_BUMPER if tick == 0 else (RIGHT_BUMPER if tick == 4 else 0)
		swap.step(TICK, Vector2(0.35, 0.15), Vector2(0.2, 0.40), 0.0, 0.0, button)
	_check(swap.landing_feet == Walker.BOTH_FEET and swap.torso_owner == Walker.Side.LEFT
		and swap.lean.x > 0.10 and swap.feet[1].sole.z < swap.pelvis.z - 0.20,
		"staggered bumper taps select both feet while the sticks keep separate lean and aim roles")
	_check(swap.velocity.distance_to(launch_speed + Vector3.DOWN * Walker.GRAVITY * TICK * 16) < 0.001,
		"airborne stick and bumper input cannot steer the ballistic trajectory")
	_land(swap, RIGHT_BUMPER)
	_check(swap.phase == Walker.Phase.LANDING and swap.torso_owner == Walker.Side.RIGHT
		and swap.feet[1].planted and not swap.feet[0].planted, "a later tap replaces both feet with a right-foot catch")

	var miss := _walker(1250.0, true, Walker.Mode.REGULAR)
	_launch(miss)
	miss.velocity.x = 1.2
	_land(miss)
	_check(miss.phase == Walker.Phase.FALLING and miss.velocity.x > 1.1 and miss.recovery == Walker.Recovery.IDLE,
		"an unreachable strap produces a miss without pulling the body back")
	miss.reset()
	_check(miss.phase == Walker.Phase.BALANCING and not miss.manual_landing
		and miss.landing_feet == 0 and not miss.jump_prepared, "reset clears the landing selection and jump state")


func _test_manual_landings() -> void:
	var drift := _walker(1250.0, true, Walker.Mode.REGULAR)
	_launch(drift)
	drift.velocity.x = 0.15
	for tick in range(120):
		drift.step(TICK, Vector2.ZERO, Vector2.RIGHT, 0.0, 0.0, 0)
		if drift.phase != Walker.Phase.AIRBORNE:
			break
	_check(drift.phase == Walker.Phase.LANDING and drift.feet[0].planted and drift.pelvis.x > 0.06
		and is_equal_approx(drift.velocity.x, 0.15), "a slight sideways miss catches without centering the stick or body")

	var walker := _walker(1250.0, true, Walker.Mode.REGULAR)
	_launch(walker)
	walker.velocity.x = 0.035
	walker.velocity.z = -0.12
	_land(walker, Walker.BOTH_FEET)
	_check(walker.feet[0].planted and walker.feet[1].planted and walker.velocity.y < -2.0
		and absf(walker.velocity.z + 0.12) < 0.001 and walker.pelvis.x > 0.01,
		"both shoes catch without cancelling vertical or horizontal momentum")
	for tick in range(36):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
	_check(walker.automatic_weight_transfer and walker.postural_reflex_enabled and walker.manual_landing
		and walker.transfer_pitch == 0.0 and walker.postural_roll == 0.0 and walker.pending_lift == Walker.Side.NONE
		and walker.recovery == Walker.Recovery.IDLE, "walking assists stay silent after a two-foot landing")
	walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0, true)
	_check(walker.recovery == Walker.Recovery.CORRECTING and not walker.jump_prepared
		and not walker.manual_landing, "only an explicit Recover starts balance corrections on touchdown")

	var peaks := []
	for bend in [0.0, 0.25]:
		var landing := _walker(1250.0, true, Walker.Mode.REGULAR)
		_launch(landing)
		_land(landing, 0, bend)
		var peak := 0.0
		for tick in range(60):
			landing.step(TICK, Vector2.ZERO, Vector2.ZERO, bend, 0.0, 0)
			peak = maxf(peak, landing.feet[0].load)
		peaks.append(peak)
	_check(peaks[1] > Walker.MASS * Walker.GRAVITY and peaks[1] < peaks[0] * 0.95,
		"a yielding knee reduces the peak force of the same landing")


func _test_rail_rebound() -> void:
	# Two-foot touchdown from the Dec 16 rail capture, tick 20110.
	var walker := _centered_stance(true, 0)
	walker.toggle_jump_prep()
	walker.phase = Walker.Phase.LANDING
	walker.manual_landing = true
	walker.landing_feet = Walker.BOTH_FEET
	walker._landing_time = Walker.IMPACT_TIME
	walker._landing_roll = Walker.LANDING_PRESSURE_OFFSET
	walker.pelvis = Vector3(-0.00205, 2.46819, 0.77299)
	walker.velocity = Vector3(-0.00609, -4.80698, -0.01550)
	for side in range(2):
		var foot := walker.feet[side]
		foot.station = 2.14897 if side == 0 else 2.59065
		foot.sole = walker.line.point_at(foot.station)
		foot.load = 0.0
	var lowest := walker.pelvis.y
	var stayed_planted := true
	var fastest_rise := 0.0
	for tick in range(120):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
		stayed_planted = stayed_planted and walker.feet[0].planted and walker.feet[1].planted
		lowest = minf(lowest, walker.pelvis.y)
		fastest_rise = maxf(fastest_rise, walker.velocity.y)
	_check(stayed_planted and walker.jump_prepared and walker.torso_owner == Walker.Side.LEFT,
		"passive rebound keeps both feet on the rail and Jump Prep available")
	_check(walker.pelvis.y - lowest > 0.10 and fastest_rise < 1.2 and absf(walker.velocity.y) < 0.05,
		"the knees compress, then stand back up without launching again")


func _test_recover_on_one_foot(tension: float, side: int) -> void:
	var walker := _walker(tension, false, Walker.Mode.REGULAR)
	walker.reset(side)
	var standing := walker.feet[side]
	var original_station := standing.station
	var sweep := Vector2(-walker.side_sign(side) * 0.85, 0.0)
	for frame in range(30):
		_step_with_roles(walker, side, Vector2.ZERO, sweep)
	for frame in range(8):
		_step_with_roles(walker, side, Vector2.ZERO, Vector2.ZERO)
	var inside := Vector2(0.15, 0.0)
	walker.step(TICK, inside, inside, 0.0, 0.0, 0, true)
	_check(walker.recovery == Walker.Recovery.WAITING, "Recover waits for the sticks to be released")
	var pelvis_before := walker.pelvis
	var strap_before := walker.line.points.duplicate()
	walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
	_check(walker.recovery == Walker.Recovery.CORRECTING and walker.pelvis.distance_to(pelvis_before) < 0.02
		and walker.velocity.length() > 0.10 and standing.station == original_station,
		"Recover starts with the existing position, momentum and support foot")
	var strap_travel := 0.0
	for frame in range(1050):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
		strap_travel = maxf(strap_travel, walker.line.points[8].distance_to(strap_before[8]))
		if walker.recovery == Walker.Recovery.SETTLED:
			break
	_check(walker.recovery == Walker.Recovery.SETTLED and strap_travel > 0.08 and standing.station == original_station
		and walker.torso_owner == side and walker.velocity.length() < 0.005 and walker.lean.length() < 0.014,
		"the athlete and elastic strap settle on the same foot at %.0f N" % tension)
	var settled_position := walker.pelvis
	for frame in range(240):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
	_check(walker.pelvis.distance_to(settled_position) < 0.008 and walker.velocity.length() < 0.005,
		"the recovered stance stays still with the sticks released")


func _test_recover_from_two_feet() -> void:
	var walker := _walker(ElasticLine.DEFAULT_PRETENSION, false, Walker.Mode.REGULAR)
	_plant_next_foot(walker, Walker.Side.LEFT, 1.0)
	for frame in range(36):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
	walker.automatic_weight_transfer = false
	walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0, true)
	_check(walker.feet[0].planted and walker.feet[1].planted and walker.pending_lift != Walker.Side.NONE,
		"recovery with two feet requests a real weight transfer before lifting")
	var manual_lean := Vector2(0.18, 0.0)
	walker.step(TICK, manual_lean, Vector2.ZERO, 0.0, 0.0, 0)
	_check(walker.recovery == Walker.Recovery.IDLE and walker.pending_lift == Walker.Side.NONE
		and walker.lean == manual_lean * Walker.LEAN_LIMIT, "the stick takes over and cancels recovery's queued lift")
	var original_stations := Vector2(walker.feet[0].station, walker.feet[1].station)
	walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0, true)
	for frame in range(960):
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
		if walker.recovery == Walker.Recovery.SETTLED:
			break
	_check(walker.recovery == Walker.Recovery.SETTLED and walker.feet[0].planted != walker.feet[1].planted
		and original_stations == Vector2(walker.feet[0].station, walker.feet[1].station),
		"recovery from a two-foot stance settles on one of the existing contacts")
	walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1 << walker.torso_owner)
	walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0, true)
	_check(walker.phase == Walker.Phase.FALLING and walker.recovery == Walker.Recovery.IDLE,
		"Recover leaves an unsupported fall to the physics")

	walker.reset()
	walker.feet[0].load = 0.0
	walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0, true)
	_check(walker.recovery == Walker.Recovery.WAITING, "an unloaded contact can still accept a recovery request")
	walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)
	_check(walker.recovery == Walker.Recovery.CORRECTING, "the queued recovery starts after the foot loads again")


func _idle(walker: Walker, ticks: int) -> void:
	for tick in ticks:
		walker.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0)


func _test_turns() -> void:
	for direction in [-1, 1]:
		for owner in [0, 1]:
			_test_walking(1.0, owner, direction)
			for rigid in [false, true]:
				var w := _walker(1250.0, rigid, Walker.Mode.REGULAR)
				var reference := _walker(1250.0, rigid, Walker.Mode.REGULAR)
				w.reset(owner)
				reference.reset(owner)
				w.request_turn(direction)
				_idle(w, 24)
				_check(w.stance == 0 and w.turn_direction == 0, "one planted foot cannot start a turn")
				_place_pair(w)
				_place_pair(reference)
				w.automatic_weight_transfer = false
				reference.automatic_weight_transfer = false
				var other: int = 1 - owner
				var station := w.feet[owner].station
				var trim := Vector2(-0.04, 0.03)
				var reach := Vector2(0.06, 0.05)
				var same_forces := true
				for tick in 32:
					if tick == 8:
						w.request_turn(direction)
					_step_with_roles(w, owner, trim, reach)
					_step_with_roles(reference, owner, w.map_stick(trim), w.map_stick(reach))
					same_forces = same_forces and w.velocity.distance_to(reference.velocity) < 0.0002 \
						and w.balance_center().distance_to(reference.balance_center()) < 0.0001 \
						and absf(w.feet[owner].load - reference.feet[owner].load) < 0.1 \
						and w.feet[owner].sole.distance_to(reference.feet[owner].sole) < 0.0001
				_check(same_forces and w.feet[owner].station == station and w.torso_owner == owner
					and w.phase == Walker.Phase.BALANCING and w.recovery == Walker.Recovery.IDLE,
					"quarter turn preserves forces for equivalent world inputs (%d, foot %d, rail %s)" % [direction, owner, rigid])
				_check(w.stance == direction and w.heading == 1 and -w.facing.z == Vector3.RIGHT * direction
					and w.lean.is_equal_approx(Vector2(trim.y + reach.y, -trim.x - reach.x) * direction * Walker.LEAN_LIMIT),
					"quarter turn rotates the held lean with the body")
				_step_with_roles(w, owner, trim, reach, 1 << other)
				w.request_turn(direction)
				_idle(w, 20)
				_check(w.stance == direction and w.turn_direction == 0, "cannot turn after lifting a foot")
				var neutral := w._swing_target(other, Vector2.ZERO)
				_check(absf(neutral.x - w.pelvis.x) < 0.001
					and (neutral.z - w.pelvis.z) * w.side_sign(other) * direction > 0.19,
					"sideways free shoe rests on its anatomical side along the line")
				for tick in 6:
					_step_with_roles(w, owner, trim, Vector2(-0.14, 0.10))
				var extension := w.feet[other].sole - w._swing_target(other, Vector2.ZERO)
				_check(extension.x * direction > 0.04 and extension.z * direction < -0.07 and w.lean.x * direction > 0.0,
					"diagonal up-left reaches forward and left relative to the body")
				for tick in 9:
					_step_with_roles(w, owner, Vector2.LEFT * 0.1, Vector2.LEFT * 0.1)
				extension = w.feet[other].sole - w._swing_target(other, Vector2.ZERO)
				_check(w.lean.y * direction > 0.04 and extension.z * direction < -0.05
					and w.map_stick(Vector2(0, 1)) == Vector2.RIGHT * direction,
					"body left follows the shoulders for lean and free leg, forward follows the chest")
				_turned_start(w, direction, 1)
				_idle(w, 150)
				_check(w.stance == direction and w.phase == Walker.Phase.BALANCING
					and w.catch_station() < 0.0 and absf(w.velocity.x) < 0.001,
					"sideways idle has no timeout, free plant or sideways kick")
				_place_pair(w)
				w.request_turn(-direction)
				_idle(w, 24)
				_check(w.facing == Basis.IDENTITY and w.heading == 1 and w.stance == 0,
					"opposite tap returns to the same anchor")
				for tap in 4:
					w.request_turn(direction)
				_idle(w, 40)
				for tick in 7:
					_step_with_roles(w, owner, trim, reach)
				_check(w.heading == 1 and w.turn_direction == direction, "line heading stays unchanged until tick 48")
				var before := w.velocity
				_step_with_roles(w, owner, trim, reach)
				_check(w.heading == -1 and w.lean.is_equal_approx(-(trim + reach) * Walker.LEAN_LIMIT)
					and w.facing.z == Vector3.FORWARD
					and before.distance_to(w.velocity) < 0.02, "held trims reverse without a velocity spike")
				_idle(w, 24)
				_check(w.heading == -1 and w.stance == direction and w.facing.z == Vector3.RIGHT * direction,
					"third tap is relative to the reversed view")
				_idle(w, 24)
				_check(w.heading == 1 and w.stance == 0 and w.facing == Basis.IDENTITY,
					"four same-direction taps restore original facing")


func _test_turn_contacts() -> void:
	for turn in [-1, 1]:
		for assisted in [false, true]:
			for owner in [0, 1]:
				for lift in [0, 1]:
					var w := _centered_stance(true, 0)
					w.automatic_weight_transfer = assisted
					w.torso_owner = owner
					var stations := Vector2(w.feet[0].station, w.feet[1].station)
					w.request_turn(turn)
					_idle(w, 60)
					_check(w.feet[0].planted and w.feet[1].planted and w.torso_owner == owner
						and Vector2(w.feet[0].station, w.feet[1].station) == stations
						and w.stance == turn and w.phase == Walker.Phase.BALANCING,
						"sideways pivot preserves both loaded contacts and the owner")
					w.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1 << lift)
					if assisted:
						_check(w.torso_owner == owner and w.pending_lift == lift and w.feet[lift].planted,
							"assisted pivot waits for a real weight transfer")
						for tick in 300:
							if not w.feet[lift].planted:
								break
							_idle(w, 1)
					_check(not w.feet[lift].planted and w.torso_owner == 1 - lift and w.feet[1 - lift].planted,
						"sideways lift keeps ownership on the remaining support")
		var w := _walker(1250.0, true, Walker.Mode.REGULAR)
		_turned_start(w, turn, 1)
		var aim := Vector2(0.25, 0)
		for tick in 12:
			_step_with_roles(w, 0, Vector2.ZERO, aim)
		_check(w.catch_station() >= 0.0, "intentional sideways step gets the catch marker")
		_step_with_roles(w, 0, Vector2.ZERO, aim, RIGHT_BUMPER)
		var plant := w.feet[1].station
		w.request_turn(turn)
		_idle(w, 24)
		_check(w.heading == -1 and w.feet[1].planted and w.feet[1].station == plant
			and w.feet[0].planted and w.torso_owner == 0, "reverse under load preserves the new plant")
		w.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 0, true)
		_idle(w, 720)
		_check(w.recovery == Walker.Recovery.SETTLED, "recovery commands stay in world space after reversal")


func _test_turn_jumps() -> void:
	for count in [1, 2]:
		for buttons in [0, Walker.BOTH_FEET]:
			var w := _walker(1250.0, true, Walker.Mode.REGULAR)
			_turned_start(w, 1, count)
			w.toggle_jump_prep()
			_check(w.jump_prepared, "turning preserves jump preparation")
			var facing := w.facing
			_launch(w)
			w.request_turn(-1)
			_land(w, buttons)
			_check(w.phase == Walker.Phase.LANDING and w.manual_landing and w.feet[0].planted
				and w.feet[1].planted == (buttons != 0) and w.facing == facing,
				"turned jump keeps requested support and ignores airborne turns")
			if buttons == 0:
				_check(w._landing_roll * w.heading > 0.0, "landing roll follows the active heading")
			else:
				_check((w.feet[1].station - w.feet[0].station) * w.heading > 0.30,
					"generated two-foot spacing follows the current anchor")
			w.request_turn(1)
			_idle(w, 30)
			_check(w.facing == facing and w.manual_landing, "landing ignores turns without enabling assists")
	var fall := _centered_stance(true, 0)
	fall.request_turn(1)
	fall.request_turn(1)
	fall.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, LEFT_BUMPER)
	_idle(fall, 48)
	_check(fall.stance == 1 and fall.heading == 1, "lifting a foot cancels the queued reversal")
	fall.step(TICK, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, RIGHT_BUMPER)
	fall.request_turn(1)
	_idle(fall, 120)
	_check(fall.phase == Walker.Phase.LANDED and fall.stance == 1 and fall.heading == 1,
		"fall completes only the active pivot and rejects later taps")
	fall.reset()
	_check(fall.facing == Basis.IDENTITY and fall.stance == 0, "reset clears the fallen stance")


func _test_turn_inputs() -> void:
	var game := Game.instantiate() as SlacklineGame
	game.controls = ScriptedControls.new()
	root.add_child(game)
	var w: Walker = game.walker
	var camera := game._camera
	var athlete := game._athlete
	_place_pair(w)
	game._follow_z = w.pelvis.z
	camera.set_adjustment(18.0, 0)
	camera.set_adjustment(33.0, 1)
	camera.set_adjustment(1.2, 2)
	camera.set_adjustment(-0.15, 3)
	camera.set_adjustment(0.10, 4)
	var settings := camera.settings()
	var pivot := Vector3(0, 0, w.pelvis.z)
	camera.follow(w.pelvis.z, w.facing)
	var start := camera.position
	var start_basis := camera.basis
	_key_event(KEY_RIGHT, true)
	await _ticks(56)
	_key_event(KEY_RIGHT, false)
	await _ticks(2)
	var quarter := Basis(Vector3.UP, -PI / 2.0)
	_check(w.stance == 1 and w.heading == 1 and camera.settings() == settings
		and camera.position.distance_to(pivot + quarter * (start - pivot)) < 0.001
		and camera.basis.is_equal_approx(quarter * start_basis),
		"one quarter turn keeps the custom view relative to the athlete")
	_pad_button(JOY_BUTTON_X)
	_pad_button(JOY_BUTTON_X)
	await _ticks(10)
	_key_tap(KEY_P)
	await _ticks(2)
	var progress := w.turn_progress
	_pad_button(JOY_BUTTON_DPAD_RIGHT)
	await _ticks(20)
	_check(progress > 0.0 and progress == w.turn_progress, "settings pause the pivot")
	_check(camera.basis.is_equal_approx(w.facing * start_basis)
		and camera.position.distance_to(pivot + w.facing * (start - pivot)) < 0.001,
		"framing follows the athlete during the pivot")
	_key_tap(KEY_ESCAPE)
	await _ticks(48)
	_check(w.stance == 0 and w.heading == 1 and w.turn_direction == 0,
		"resume finishes one pivot and drops queued and menu inputs")
	_pad_button(JOY_BUTTON_B)
	_pad_button(JOY_BUTTON_X)
	await _ticks(26)
	_check(w.stance == 1 and w.turn_direction == -1, "opposite taps in one tick preserve order")
	await _ticks(24)
	_pad_button(JOY_BUTTON_B)
	_pad_button(JOY_BUTTON_B)
	await _ticks(52)
	await process_frame
	await process_frame
	var mirrored := pivot + (start - pivot).rotated(Vector3.UP, PI)
	_check(w.heading == -1 and camera.position.distance_to(mirrored) < 0.001 and camera.settings() == settings,
		"rapid double tap mirrors custom orbit, pan and look-ahead")
	_check(athlete._shoes[0].position == w.feet[0].sole and athlete._shoes[0].basis.z == Vector3.FORWARD
		and athlete._body.basis.y.is_equal_approx(w.torso_basis().y), "posed shoe and torso respect contact and tilt")
	_pad_button(JOY_BUTTON_RIGHT_SHOULDER)
	await _ticks(16)
	_pad_stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, Vector2(-0.12, 0.12))
	_pad_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2(-0.20, 0.20))
	await _ticks(10)
	var reach := w.feet[1].sole - w._swing_target(1, Vector2.ZERO)
	_check(w.lean.x > 0 and w.lean.y < 0 and reach.x > 0.08 and reach.z > 0.08,
		"reversed gamepad moves both sticks toward screen up-left")
	_pad_stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, Vector2.ZERO)
	_pad_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2.ZERO)
	_key_tap(KEY_R)
	_pad_button(JOY_BUTTON_RIGHT_SHOULDER)
	_key_tap(KEY_ESCAPE)
	await _ticks(3)
	_check(w.heading == -1 and w.turn_direction == 0, "cancelled reset retains the reversed view")
	game._reset_camera()
	_check(w.heading == -1, "camera reset keeps the return direction")
	game._set_rigid_support(false)
	_check(w.heading == 1 and w.stance == 0 and w.turn_direction == 0, "new support resets the heading")
	game.queue_free()


func _test_game_inputs() -> void:
	var game := Game.instantiate()
	# Keep physical controllers from taking over the scripted gamepad.
	game.controls = ScriptedControls.new()
	game._course_kind = CourseView.Kind.COURT
	root.add_child(game)
	_check(game.line.rigid and not game.walker.automatic_weight_transfer,
		"the game starts on the rigid rail with manual weight transfer")
	# Exercise assisted walking on the elastic line in this scenario.
	game._set_rigid_support(false)
	game.walker.automatic_weight_transfer = true
	_pad_button(JOY_BUTTON_A)
	await _ticks(2)
	var walker: Walker = game.walker
	var chooser := game.find_child("StartChoice", true, false) as Control
	_check(walker.torso_owner == Walker.Side.LEFT and walker.feet[0].planted and not walker.feet[1].planted,
		"the main scene starts with one planted foot")

	var starting_sole := walker.feet[0].sole
	_pad_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2.RIGHT)
	await _ticks(24)
	_check(walker.lean == Vector2.ZERO and walker.feet[1].sole.x - walker.pelvis.x > 0.67
		and walker.feet[0].sole.x < starting_sole.x - 0.045 and walker.velocity.x > 0.16,
		"the gamepad's full free-leg sweep visibly extends the leg and loads the strap")
	_pad_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2.ZERO)
	_pad_button(JOY_BUTTON_Y)
	await _ticks(2)
	var paused_on_choice := walker.pelvis
	var paused_line := walker.line.points.duplicate()
	await _ticks(12)
	_check(chooser.visible and walker.pelvis == paused_on_choice and walker.line.points == paused_line,
		"gamepad reset waits for an end and foot with the active run paused")
	_pad_button(JOY_BUTTON_DPAD_RIGHT)
	await _ticks(2)
	_check(not chooser.visible and walker.feet[1].planted and not walker.feet[0].planted
		and walker.torso_owner == Walker.Side.RIGHT and walker.feet[0].sole.x < walker.pelvis.x - 0.15
		and is_equal_approx(walker.feet[1].station, walker.line.span / 3.0),
		"D-pad right starts on the right foot at the court's near start")
	var right_lean := Vector2(0.20, 0.21)
	_pad_stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, Vector2(-0.49, 0.0))
	_pad_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, right_lean)
	await _ticks(12)
	_check(walker.lean.distance_to(right_lean * Walker.LEAN_LIMIT) < 0.002
		and walker.feet[0].sole.x < walker.pelvis.x - 0.39,
		"a right-foot start maps the torso to the right stick and the free leg to the left")

	_pad_stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, Vector2.ZERO)
	_pad_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2.ZERO)
	_pad_button(JOY_BUTTON_Y)
	_pad_button(JOY_BUTTON_RIGHT_SHOULDER)
	_pad_button(JOY_BUTTON_A)
	await _ticks(2)
	_check(chooser.visible and walker.torso_owner == Walker.Side.RIGHT,
		"bumper and confirm presses leave the reset choice open")
	_pad_button(JOY_BUTTON_DPAD_LEFT)
	await _ticks(2)
	_check(not chooser.visible and walker.feet[0].planted and not walker.feet[1].planted,
		"a single D-pad left press chooses the left-foot start")

	var hands: Array = game.get_node("Athlete").get("_hands")
	var elbows: Array = game.get_node("Athlete").get("_elbows")
	var right_hand: Vector3 = hands[1].position
	var right_elbow: Vector3 = elbows[1].position
	var upper_arm := right_elbow - Vector3(0.205, 0.346, 0.0)
	var forearm := right_hand - right_elbow
	_check(right_hand.x > 0.65 and right_hand.y < 0.346 and right_hand.y > 0.27
		and upper_arm.normalized().dot(forearm.normalized()) > 0.90,
		"the athlete holds the arms slightly below horizontal with a shallow elbow bend")
	_pad_button(JOY_BUTTON_DPAD_LEFT)
	_pad_button(JOY_BUTTON_DPAD_DOWN)
	await _ticks(2)
	_check(is_equal_approx(walker.leg_spread(), 0.15) and is_equal_approx(walker.resting_crouch(), 0.10),
		"D-pad left brings the free leg closer while down adds knee flex")
	_pad_button(JOY_BUTTON_DPAD_RIGHT)
	_pad_button(JOY_BUTTON_DPAD_UP)
	await _ticks(2)
	_check(is_equal_approx(walker.leg_spread(), Walker.REST_WIDTH) and walker.resting_crouch() == 0.0,
		"D-pad right widens the stance while up removes knee flex")
	_pad_button(JOY_BUTTON_Y)
	_pad_button(JOY_BUTTON_DPAD_LEFT)
	await _ticks(2)

	_pad_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2(-0.385, 0.59))
	await _ticks(17)
	_check(absf(walker.feet[1].sole.x) < 0.03 and walker.feet[1].sole.z < walker.pelvis.z - 0.30,
		"gamepad right stick aims the free foot across and along the strap")
	_pad_button(JOY_BUTTON_RIGHT_SHOULDER)
	await _ticks(2)
	_check(walker.feet[1].planted and walker.torso_owner == Walker.Side.LEFT and walker.lean == Vector2.ZERO,
		"RB plants the foot without immediately applying the reach input to the torso")
	_pad_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2.ZERO)

	var planting_z := walker.pelvis.z
	_pad_stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, Vector2(0.12, 0.0))
	await _ticks(44)
	_pad_stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, Vector2.ZERO)
	await _ticks(85)
	_check(walker.feet[0].planted and walker.feet[1].planted and walker.lean == Vector2.ZERO
		and walker.pelvis.z < planting_z - 0.15 and walker.feet[1].load > 190.0,
		"after the gamepad plant, support brings the hips and load toward the new foot")

	var left_command := Vector2(-0.22, 0.28)
	var right_command := Vector2(0.31, 0.48)
	_pad_stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, left_command)
	_pad_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, right_command)
	await _ticks(2)
	_check(walker.lean.distance_to((left_command + right_command) * Walker.LEAN_LIMIT) < 0.002,
		"with two feet planted both sticks contribute to the lean angle")
	_pad_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2.ZERO)
	_pad_stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, Vector2(_side_trim(walker), 0.0))
	_pad_button(JOY_BUTTON_LEFT_SHOULDER)
	for tick in range(260):
		await _ticks(1)
		if walker.torso_owner != Walker.Side.LEFT:
			break
		_pad_stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, Vector2(_side_trim(walker), 0.0))
	_check(not walker.feet[0].planted and walker.torso_owner == Walker.Side.RIGHT
		and walker.lean.is_zero_approx(), "the queued gamepad lift leaves only the remaining stick in control")
	_pad_button(JOY_BUTTON_LEFT_STICK)
	await _ticks(2)
	_check(walker.jump_prepared, "L3 enables jump prep with right-foot support")
	_pad_button(JOY_BUTTON_RIGHT_STICK)
	await _ticks(2)
	_check(not walker.jump_prepared, "R3 returns to bracing after L3")

	_pad_stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, Vector2.ZERO)
	_pad_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2.ZERO)
	_pad_button(JOY_BUTTON_Y)
	_pad_button(JOY_BUTTON_DPAD_LEFT)
	await _ticks(2)
	_pad_axis(JOY_AXIS_TRIGGER_LEFT, 0.75)
	await _ticks(14)
	_check(walker.feet[0].flex > 0.2 and walker.feet[1].flex == 0.0 and walker.lean == Vector2.ZERO,
		"gamepad LT flexes the planted left leg independently")
	_pad_axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	_pad_axis(JOY_AXIS_TRIGGER_RIGHT, 0.75)
	await _ticks(16)
	_check(walker.feet[1].flex > 0.3 and walker.feet[0].flex < 0.01,
		"gamepad RT flexes the free right leg independently")
	_pad_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)

	_key_tap(KEY_Q)
	await _ticks(2)
	_check(walker.phase == Walker.Phase.FALLING and walker.torso_owner == Walker.Side.NONE,
		"lifting the last foot releases support")
	await _ticks(90)
	_check(walker.phase == Walker.Phase.LANDED, "a fall reaches the ground")
	_key_tap(KEY_R)
	await _ticks(2)
	_check(chooser.visible and walker.phase == Walker.Phase.LANDED, "keyboard reset opens the chooser after a fall")
	_key_tap(KEY_ESCAPE)
	await _ticks(2)
	_check(not chooser.visible and walker.phase == Walker.Phase.LANDED, "cancel leaves the fallen run in place")
	_key_tap(KEY_R)
	_key_tap(KEY_LEFT)
	await _ticks(2)
	_check(not chooser.visible and walker.phase == Walker.Phase.BALANCING and walker.feet[0].planted
		and not walker.feet[1].planted and walker.velocity.length() < 0.005
		and is_equal_approx(walker.feet[0].station, walker.line.span / 3.0),
		"the left arrow chooses a left-foot start after keyboard reset")
	_key_event(KEY_SHIFT, true)
	_key_event(KEY_I, true)
	_key_event(KEY_J, true)
	await _ticks(18)
	_key_tap(KEY_O)
	await _ticks(2)
	_check(walker.feet[1].planted, "the keyboard fine-tilt controls can reach and plant a foot")
	_key_event(KEY_SHIFT, false)
	_key_event(KEY_I, false)
	_key_event(KEY_J, false)

	var panel := game.find_child("DevSettings", true, false) as Control
	var old_tension := walker.line.pretension
	var old_spread := walker.leg_spread()
	var old_crouch := walker.crouch_index
	_pad_button(JOY_BUTTON_DPAD_RIGHT)
	_key_tap(KEY_BACKSPACE)
	await _ticks(2)
	_check(walker.feet[0].planted and walker.feet[1].planted and walker.leg_spread() == old_spread
		and walker.turn_direction == 0 and not chooser.visible and not walker.jump_prepared,
		"D-pad right preserves two-foot contacts without turning")
	_key_tap(KEY_P)
	await _ticks(3)
	var paused_pelvis := walker.pelvis
	var paused_strap := walker.line.points.duplicate()
	_key_tap(KEY_RIGHT)
	_key_tap(KEY_RIGHT)
	_pad_button(JOY_BUTTON_DPAD_LEFT)
	_pad_button(JOY_BUTTON_DPAD_UP)
	await _ticks(2)
	var dot_toggle := panel.find_child("BalanceDotToggle", true, false) as CheckButton
	var balance_dot := game.get_node("HUD").get("_balance_dot") as Node2D
	_check(dot_toggle.has_focus() and balance_dot.visible,
		"D-pad up leaves the tension slider and focuses the center of gravity toggle")
	_pad_button(JOY_BUTTON_A)
	await _ticks(2)
	_check(not balance_dot.visible, "the gamepad toggle hides the center of gravity dot")
	_pad_button(JOY_BUTTON_A)
	await _ticks(2)
	_check(balance_dot.visible, "the gamepad toggle shows the center of gravity dot again")
	_pad_button(JOY_BUTTON_DPAD_UP)
	await _ticks(2)
	var weight_transfer := panel.find_child("WeightTransfer", true, false) as CheckButton
	_check(weight_transfer.has_focus() and weight_transfer.button_pressed,
		"the center of gravity toggle sits next to automatic weight transfer")
	_pad_button(JOY_BUTTON_A)
	await _ticks(2)
	_check(not weight_transfer.button_pressed and not walker.automatic_weight_transfer,
		"the south face button toggles the focused Dev setting")
	_pad_button(JOY_BUTTON_DPAD_DOWN)
	_pad_button(JOY_BUTTON_DPAD_DOWN)
	_pad_button(JOY_BUTTON_DPAD_DOWN)
	await _ticks(2)
	var brace_slider := panel.find_child("BraceStrength", true, false) as HSlider
	_check(brace_slider.has_focus(), "D-pad down moves through both the dot and the tension slider to brace strength")
	_key_tap(KEY_Q)
	await _ticks(15)
	_check(panel.visible and walker.pelvis == paused_pelvis and walker.line.points == paused_strap
		and walker.feet[0].planted and walker.feet[1].planted, "P opens dev settings and pauses gameplay inputs")
	var test_tension := old_tension + ElasticLine.PRETENSION_STEP
	_check(walker.line.pretension == test_tension
		and walker.leg_spread() == old_spread and walker.crouch_index == old_crouch,
		"only horizontal menu input adjusts tension")
	_pad_button(JOY_BUTTON_START)
	await _ticks(12)
	_check(not panel.visible and walker.line.points != paused_strap and walker.feet[1].planted,
		"the controller resumes the live line with its new tension")
	_pad_button(JOY_BUTTON_START)
	await _ticks(2)
	_check(panel.visible, "the controller can open dev settings")
	_key_tap(KEY_ESCAPE)
	_key_tap(KEY_R)
	_key_tap(KEY_RIGHT)
	await _ticks(2)
	_check(not panel.visible and not chooser.visible and walker.feet[1].planted and not walker.feet[0].planted
		and walker.line.pretension == test_tension
		and is_equal_approx(walker.feet[1].station, walker.line.span / 3.0),
		"the right arrow chooses a right-foot start at the selected tension")

	_key_tap(KEY_P)
	await _ticks(2)
	var rail := panel.find_child("RigidSupport", true, false) as CheckButton
	var slider := panel.find_child("LineTension", true, false) as HSlider
	rail.button_pressed = true
	_check(panel.visible and walker.line.rigid and not slider.editable and walker.feet[1].planted
		and is_equal_approx(walker.feet[1].sole.y, walker.line.anchor_height),
		"the menu switches to the fixed rail at the chosen starting foot")
	rail.button_pressed = false
	_check(not walker.line.rigid and slider.editable and walker.line.pretension == test_tension
		and walker.feet[1].sole.y < walker.line.anchor_height,
		"switching back restores the slack course and its selected tension")
	game.queue_free()


func _test_hud_toggle() -> void:
	var game := Game.instantiate() as SlacklineGame
	game.controls = ScriptedControls.new()
	game._course_kind = CourseView.Kind.COURT
	root.add_child(game)
	await _ticks(3)
	var hud := game._hud
	var title := hud._gameplay.find_children("*", "Label", true, false).filter(
		func(label: Label) -> bool: return label.text == "SLACKLINE").front() as Label
	_check(title.is_visible_in_tree() and hud._mode_label.text.contains("Regular"), "Regular HUD starts visible")
	_pad_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2(-0.385, 0.59))
	await _ticks(17)
	_pad_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2.ZERO)
	_key_tap(KEY_H)
	_pad_button(JOY_BUTTON_START)
	await _ticks(2)
	var marker := game._course._catch_mark
	_check(not title.is_visible_in_tree() and hud._balance_dot.is_visible_in_tree() and marker.is_visible_in_tree()
		and not hud._hint.is_visible_in_tree() and hud._dev_overlay.is_visible_in_tree(),
		"H hides the title and hints while keeping both markers and settings accessible")
	hud._balance_dot_toggle.button_pressed = false
	await _ticks(3)
	_check(not hud._balance_dot.is_visible_in_tree() and not marker.is_visible_in_tree(),
		"the marker toggle hides both indicators while the HUD is off")
	_pad_button(JOY_BUTTON_DPAD_UP)
	_pad_button(JOY_BUTTON_DPAD_UP)
	_pad_button(JOY_BUTTON_A)
	await _ticks(2)
	_check(hud.hud_enabled() and title.is_visible_in_tree(), "controller restores the HUD from Dev settings")
	_check(not hud._balance_dot.is_visible_in_tree() and not marker.is_visible_in_tree(),
		"restoring the HUD respects the separate marker preference")
	hud._balance_dot_toggle.button_pressed = true
	await _ticks(3)
	_check(hud._balance_dot.is_visible_in_tree() and marker.is_visible_in_tree(),
		"the marker toggle restores both indicators")
	game.queue_free()


func _test_regular_inputs() -> void:
	var game := Game.instantiate()
	game.controls = ScriptedControls.new()
	game._course_kind = CourseView.Kind.COURT
	root.add_child(game)
	var walker: Walker = game.walker
	var chooser := game.find_child("StartChoice", true, false) as Control
	_check(walker.mode == Walker.Mode.REGULAR and walker.feet[0].planted and not walker.feet[1].planted,
		"Regular opens on the left foot")
	_key_tap(KEY_P)
	await _ticks(2)
	var rail := game.find_child("RigidSupport", true, false) as CheckButton
	var transfer := game.find_child("WeightTransfer", true, false) as CheckButton
	_check(rail.has_focus() and rail.button_pressed and not transfer.button_pressed,
		"Dev settings reflect rigid support and manual weight transfer on startup")
	_pad_button(JOY_BUTTON_A)
	_key_tap(KEY_ESCAPE)
	await _ticks(2)
	_check(not walker.line.rigid and not walker.automatic_weight_transfer,
		"switching to the elastic line leaves weight transfer manual")

	_pad_button(JOY_BUTTON_RIGHT_STICK)
	await _ticks(2)
	_check(walker.jump_prepared, "R3 enables jump prep with left-foot support")
	_pad_axis(JOY_AXIS_TRIGGER_LEFT, 0.35)
	await _ticks(16)
	_check(walker.jump_prepared and walker.feet[0].brace == 0.0 and walker.feet[0].flex > 0.28
		and walker.feet[0].planted, "jump prep keeps trigger flex while releasing the trigger brace")
	_pad_button(JOY_BUTTON_LEFT_STICK)
	await _ticks(12)
	_check(not walker.jump_prepared and walker.feet[0].brace > 0.4, "L3 returns to bracing after R3")
	_pad_axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	_pad_button(JOY_BUTTON_Y)
	_pad_button(JOY_BUTTON_DPAD_LEFT)
	await _ticks(2)

	_pad_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2(0.75, 0.0))
	await _ticks(23)
	_pad_button(JOY_BUTTON_A)
	await _ticks(2)
	_check(walker.recovery == Walker.Recovery.WAITING, "the south face button requests recovery during gameplay")
	_pad_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2.ZERO)
	await _ticks(3)
	_check(walker.recovery == Walker.Recovery.CORRECTING, "releasing the gamepad sticks starts the corrections")
	_pad_stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, Vector2(0.22, 0.0))
	await _ticks(2)
	_check(walker.recovery == Walker.Recovery.IDLE and walker.lean.x > 0.09, "gamepad steering takes over immediately")
	_pad_stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, Vector2.ZERO)

	_pad_button(JOY_BUTTON_Y)
	await _ticks(2)
	_check(chooser.visible, "the north face button opens the start chooser")
	_pad_button(JOY_BUTTON_DPAD_RIGHT)
	await _ticks(2)
	_check(not chooser.visible and walker.phase == Walker.Phase.BALANCING and walker.torso_owner == Walker.Side.RIGHT
		and not walker.feet[0].planted and not walker.jump_prepared
		and is_equal_approx(walker.feet[1].station, walker.line.span / 3.0),
		"reset uses the chosen starting foot and clears jump prep")

	_key_tap(KEY_P)
	await _ticks(2)
	var brace_slider := game.find_child("BraceStrength", true, false) as HSlider
	_pad_button(JOY_BUTTON_RIGHT_SHOULDER)
	_pad_button(JOY_BUTTON_DPAD_LEFT)
	await _ticks(2)
	_check(brace_slider.has_focus() and is_equal_approx(walker.brace_strength, 0.95),
		"Dev settings uses bumpers to focus brace strength and the D-pad to adjust it")
	brace_slider.value = 0.50
	_key_tap(KEY_ESCAPE)
	_pad_axis(JOY_AXIS_TRIGGER_RIGHT, 0.40)
	await _ticks(16)
	_check(walker.feet[1].brace > 0.27 and walker.feet[1].brace < 0.30,
		"the brace-strength slider changes the loaded trigger's effect")
	_pad_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)

	_key_tap(KEY_P)
	await _ticks(2)
	var simulation := game.find_child("SimulationMode", true, false) as CheckButton
	simulation.button_pressed = true
	_key_tap(KEY_ESCAPE)
	_key_tap(KEY_F)
	_key_tap(KEY_SPACE)
	await _ticks(2)
	_check(walker.mode == Walker.Mode.SIMULATION and walker.recovery == Walker.Recovery.IDLE and not walker.jump_prepared,
		"Simulation leaves the Regular jump prep and recovery commands inactive")

	_key_tap(KEY_P)
	await _ticks(2)
	simulation.button_pressed = false
	_key_tap(KEY_ESCAPE)
	_key_tap(KEY_F)
	await _ticks(2)
	_check(walker.jump_prepared, "F toggles the same jump preparation on the keyboard")
	_key_tap(KEY_SPACE)
	await _ticks(2)
	_check(walker.recovery == Walker.Recovery.CORRECTING and not walker.jump_prepared,
		"keyboard Recover returns from jump prep and starts the corrections")
	_key_tap(KEY_R)
	_key_tap(KEY_RIGHT)
	await _ticks(2)
	_check(walker.recovery == Walker.Recovery.IDLE and walker.torso_owner == Walker.Side.RIGHT
		and not chooser.visible and is_equal_approx(walker.brace_strength, 0.50),
		"keyboard reset clears recovery and keeps the brace-strength setting")
	game.queue_free()


func _test_courses_and_starts() -> void:
	var game := Game.instantiate() as SlacklineGame
	game.controls = ScriptedControls.new()
	root.add_child(game)
	await _ticks(2)
	_check(game._course_kind == CourseView.Kind.FOREST and game.get_node("Course").has_node("ForestTerrain")
		and is_equal_approx(game.walker.feet[Walker.Side.LEFT].station, SlacklineGame.START_INSET),
		"the main scene opens on the forest at its near start")
	_pad_button(JOY_BUTTON_BACK)
	_pad_button(JOY_BUTTON_DPAD_UP)
	_pad_button(JOY_BUTTON_A)
	await _ticks(2)
	var camera := game._camera
	camera.set_adjustment(18.0, 0)
	camera.set_adjustment(1.13, 2)
	var view := camera.settings()
	game._set_rigid_support(false)
	game.line.set_pretension(1775.0)
	var walker := game.walker
	var course_menu := game.find_child("CourseChoice", true, false) as Control
	var starts := [
		Vector3i(JOY_BUTTON_DPAD_LEFT, Walker.End.NEAR, Walker.Side.LEFT),
		Vector3i(JOY_BUTTON_DPAD_RIGHT, Walker.End.NEAR, Walker.Side.RIGHT),
		Vector3i(JOY_BUTTON_DPAD_UP, Walker.End.FAR, Walker.Side.LEFT),
		Vector3i(JOY_BUTTON_DPAD_DOWN, Walker.End.FAR, Walker.Side.RIGHT),
	]
	for kind: int in [CourseView.Kind.FOREST, CourseView.Kind.HIGHLINE]:
		_pad_button(JOY_BUTTON_BACK)
		await _ticks(2)
		var before := game.capture.duration()
		await _ticks(4)
		_check(course_menu.visible and game.capture.duration() == before,
			"the course picker pauses the run and its capture")
		_pad_button(JOY_BUTTON_DPAD_DOWN)
		_pad_button(JOY_BUTTON_A)
		await _ticks(4)
		var highline := kind == CourseView.Kind.HIGHLINE
		var terrain := "AlpineValley" if highline else "ForestTerrain"
		var span := 12.0 if highline else 6.4
		_check(not course_menu.visible and game.get_node("Course").has_node(terrain)
			and is_equal_approx(game.line.span, span) and is_equal_approx(game.line.anchor_height, 1.63),
			"the controller loads %s with the expected line dimensions" % CourseView.NAMES[kind])
		_check(walker.line == game.line and game._camera == camera and camera.settings() == view
			and not game.line.rigid and game.line.pretension == 1775.0,
			"changing course retains the camera and line settings")
		for start: Vector3i in starts:
			_pad_button(JOY_BUTTON_Y)
			_pad_button(start.x)
			await _ticks(3)
			await process_frame
			await process_frame
			var heading := 1 if start.y == Walker.End.NEAR else -1
			var station := 0.9 if heading > 0 else span - 0.9
			_check(walker.phase == Walker.Phase.BALANCING and walker.heading == heading
				and walker.torso_owner == start.z and walker.feet[start.z].planted
				and not walker.feet[1 - start.z].planted
				and is_equal_approx(walker.feet[start.z].station, station)
				and camera.settings() == view and camera.basis.z.dot(walker.facing.z) > 0.5,
				"%s start %s / %s places the chosen foot near its anchor with an inward view" % [
					CourseView.NAMES[kind], Walker.End.keys()[start.y], Walker.Side.keys()[start.z],
				])
			_plant_next_foot(walker, start.z, 1.0)
			var other := walker.feet[1 - start.z]
			_check(other.planted and heading * (other.station - station) >= Walker.MIN_STEP - 0.001,
				"%s takes a forward step into the span from the %s end" % [
					CourseView.NAMES[kind], Walker.End.keys()[start.y],
				])

	walker._begin_fall()
	await _ticks(104)
	_check(walker.phase == Walker.Phase.FALLING and walker.pelvis.y < 0.0,
		"a missed step on the highline continues below the practice floor")
	await _ticks(120)
	await process_frame
	_check(walker.phase == Walker.Phase.LANDED and not game._athlete.visible,
		"the highline ends the drop and clears the athlete from the canyon view")
	_pad_button(JOY_BUTTON_Y)
	_pad_button(JOY_BUTTON_DPAD_UP)
	await _ticks(3)
	_check(walker.phase == Walker.Phase.BALANCING and game._athlete.visible and walker.heading == -1,
		"the far end remains available for an immediate highline retry")

	_key_tap(KEY_C)
	_key_tap(KEY_DOWN)
	_key_tap(KEY_ENTER)
	await _ticks(3)
	_check(game._course_kind == CourseView.Kind.COURT and walker.fall_limit_y == 0.0
		and walker.heading == -1 and walker.torso_owner == Walker.Side.LEFT,
		"keyboard course selection returns to the court with the chosen end and foot")
	game.queue_free()


func _ticks(count: int) -> void:
	# Deliver scripted taps before counting physics ticks, even on a slow render frame.
	Input.flush_buffered_events()
	for i in range(count):
		await physics_frame


func _pad_stick(axis_x: int, axis_y: int, value: Vector2) -> void:
	var deadzone := Controls.STICK_DEADZONE
	var raw := value.normalized() * lerpf(deadzone, 1.0, value.length())
	_pad_axis(axis_x, raw.x)
	_pad_axis(axis_y, -raw.y)


func _test_camera_controls() -> void:
	var game := Game.instantiate()
	game.controls = ScriptedControls.new()
	root.add_child(game)
	var camera := game.get_node("FollowCamera") as Camera3D
	var start := camera.position
	var center := Vector3(0.0, 1.29, game.walker.pelvis.z - 0.34)
	var start_distance := start.distance_to(center)

	_key_tap(KEY_P)
	await _ticks(2)
	var settings := game.find_child("DevSettings", true, false) as Control
	var camera_panel := game.find_child("CameraSettings", true, false) as Control
	var open_camera := settings.find_child("CameraSettingsButton", true, false) as Button
	open_camera.pressed.emit()
	await _ticks(2)
	_check(camera_panel.visible and not settings.visible and camera.position.distance_to(start) < 0.01,
		"Dev settings opens a paused camera preview at the current framing")

	var yaw := camera_panel.find_child("YAW", true, false) as HSlider
	var pitch := camera_panel.find_child("PITCH", true, false) as HSlider
	var original_yaw := yaw.value
	_pad_button(JOY_BUTTON_DPAD_RIGHT)
	await _ticks(2)
	_check(yaw.value > original_yaw and game.walker.leg_spread() == Walker.REST_WIDTH,
		"the camera panel routes the D-pad to the focused slider while play is paused")
	yaw.value += 25.0
	pitch.value += 14.0
	await _ticks(3)
	await process_frame
	await process_frame
	var orbit := camera.position
	_check(orbit.x > start.x + 0.3 and orbit.y > start.y + 0.3
		and absf(orbit.distance_to(center) - start_distance) < 0.01,
		"camera sliders orbit in both axes while keeping the zoom")

	var basis := camera.basis
	var pan_x := camera_panel.find_child("PAN_X", true, false) as HSlider
	var pan_y := camera_panel.find_child("PAN_Y", true, false) as HSlider
	pan_x.value = 0.75
	pan_y.value = 0.50
	await _ticks(3)
	await process_frame
	await process_frame
	var panned := camera.position
	_check((panned - orbit).distance_to(basis.x * 0.75 + basis.y * 0.50) < 0.01
		and camera.basis.is_equal_approx(basis),
		"pan translates the view in screen space without changing its angle")

	var zoom := camera_panel.find_child("ZOOM", true, false) as HSlider
	zoom.value = 1.35
	await _ticks(3)
	await process_frame
	await process_frame
	_check((panned - camera.position).dot(basis.z) > 1.0, "higher zoom moves the camera closer")
	var adjusted_view := camera.position

	_key_tap(KEY_ESCAPE)
	await _ticks(2)
	_key_tap(KEY_P)
	await _ticks(2)
	_pad_button(JOY_BUTTON_DPAD_RIGHT)
	await _ticks(3)
	_check(not camera_panel.visible and not settings.visible and camera.position.distance_to(adjusted_view) < 0.01
		and is_equal_approx(game.walker.leg_spread(), 0.27),
		"the camera keeps its framing when the D-pad returns to adjusting free-leg distance")

	_key_tap(KEY_P)
	await _ticks(2)
	open_camera.pressed.emit()
	var reset_view := camera_panel.find_child("ResetCameraView", true, false) as Button
	reset_view.pressed.emit()
	await _ticks(3)
	await process_frame
	await process_frame
	_check(camera.position.distance_to(start) < 0.01 and is_zero_approx(pan_x.value) and is_zero_approx(pan_y.value),
		"Reset view restores the original zoom, orbit and pan")
	game.queue_free()


func _pad_axis(axis: int, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = TEST_PAD
	event.axis = axis
	event.axis_value = value
	Input.parse_input_event(event)


func _pad_button(button: int) -> void:
	var event := InputEventJoypadButton.new()
	event.device = TEST_PAD
	event.button_index = button
	event.pressed = true
	Input.parse_input_event(event)
	var release := event.duplicate() as InputEventJoypadButton
	release.pressed = false
	Input.parse_input_event(release)


func _key_tap(key: int) -> void:
	_key_event(key, true)
	_key_event(key, false)


func _key_event(key: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)
