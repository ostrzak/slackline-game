extends RefCounted

const SEGMENTS := 24
const RIGIDITY := 5500.0
const NODE_MASS := 2.2
const AXIAL_DAMPING := 32.0
const AIR_DAMPING := 8.0
const WEIGHT_PER_METER := 2.4
const MIN_PRETENSION := 600.0
const MAX_PRETENSION := 12000.0
const DEFAULT_PRETENSION := 1250.0
const PRETENSION_STEP := 25.0
const TENSION_RATE := 850.0
const HIGH_TENSION_RATE := 0.90

var span: float
var anchor_height: float
var pretension: float
var rigid := false
var points := PackedVector3Array()
var velocities := PackedVector3Array()

var _forces := PackedVector3Array()
var _tensions := PackedVector3Array()
var _spacing: float
var _rest_length: float
var _applied_pretension: float


func _init(length: float, height: float, tension: float) -> void:
	span = length
	anchor_height = height
	_spacing = span / SEGMENTS
	set_pretension(tension)
	_apply_pretension(pretension)
	points.resize(SEGMENTS + 1)
	velocities.resize(SEGMENTS + 1)
	_forces.resize(SEGMENTS + 1)
	_tensions.resize(SEGMENTS)


func set_pretension(value: float) -> void:
	pretension = clampf(value, MIN_PRETENSION, MAX_PRETENSION)


func _apply_pretension(value: float) -> void:
	_applied_pretension = value
	_rest_length = _spacing / (1.0 + value / RIGIDITY)


func reset(station: float, weight: float) -> void:
	_apply_pretension(pretension)
	var load_station := clampf(station, _spacing, span - _spacing)
	var sag := 0.0 if rigid else _loaded_sag(load_station, weight)
	for i in range(SEGMENTS + 1):
		var along := i * _spacing
		var fraction := along / load_station if along <= load_station else (span - along) / (span - load_station)
		points[i] = Vector3(0.0, anchor_height - sag * fraction, span * 0.5 - along)
	velocities.fill(Vector3.ZERO)
	if rigid:
		return

	# Relax the strap under the starting foot before play begins.
	for i in range(1440):
		begin_step()
		add_force(load_station, Vector3.DOWN * weight)
		integrate(1.0 / 480.0)
	velocities.fill(Vector3.ZERO)


func _loaded_sag(station: float, weight: float) -> float:
	var near_span := station
	var far_span := span - station
	var rest_ratio := _rest_length / _spacing
	var low := 0.0
	var high := span * 0.75
	for i in range(18):
		var sag := (high + low) * 0.5
		var near_length := Vector2(near_span, sag).length()
		var far_length := Vector2(far_span, sag).length()
		var near_strain := near_length / (near_span * rest_ratio) - 1.0
		var far_strain := far_length / (far_span * rest_ratio) - 1.0
		var support := RIGIDITY * sag * (near_strain / near_length + far_strain / far_length)
		if support > weight:
			high = sag
		else:
			low = sag
	return (low + high) * 0.5


func begin_step() -> void:
	if rigid:
		return
	for i in range(SEGMENTS):
		var difference := points[i + 1] - points[i]
		var length := difference.length()
		if length < 0.0001:
			_tensions[i] = Vector3.ZERO
			continue
		var direction := difference / length
		var strain := length / _rest_length - 1.0
		var stretch_rate := (velocities[i + 1] - velocities[i]).dot(direction)
		var tension := maxf(0.0, RIGIDITY * strain + AXIAL_DAMPING * stretch_rate)
		_tensions[i] = direction * tension

	# Subtract the adjacent tensions as a pair so symmetric loading stays
	# symmetric even as the one-foot stance amplifies real disturbances.
	var weight := Vector3.DOWN * WEIGHT_PER_METER * _spacing
	_forces[0] = Vector3.ZERO
	_forces[SEGMENTS] = Vector3.ZERO
	for i in range(1, SEGMENTS):
		var tension_difference := _tensions[i] - _tensions[i - 1]
		_forces[i] = tension_difference + weight - velocities[i] * AIR_DAMPING


func add_force(station: float, force: Vector3) -> void:
	if rigid:
		return
	var sample_index := _sample_index(station)
	var segment := mini(int(sample_index), SEGMENTS - 1)
	var blend := sample_index - segment
	_forces[segment] += force * (1.0 - blend)
	_forces[segment + 1] += force * blend


func integrate(delta: float) -> void:
	if rigid:
		return
	for i in range(1, SEGMENTS):
		velocities[i] += _forces[i] * (delta / NODE_MASS)
		points[i] += velocities[i] * delta
	# A live tension change reels the strap in over time, without moving its contacts.
	if _applied_pretension != pretension:
		var rate := maxf(TENSION_RATE, _applied_pretension * HIGH_TENSION_RATE)
		_apply_pretension(move_toward(_applied_pretension, pretension, rate * delta))


func point_at(station: float) -> Vector3:
	var sample_index := _sample_index(station)
	var segment := mini(int(sample_index), SEGMENTS - 1)
	return points[segment].lerp(points[segment + 1], sample_index - segment)


func velocity_at(station: float) -> Vector3:
	var sample_index := _sample_index(station)
	var segment := mini(int(sample_index), SEGMENTS - 1)
	return velocities[segment].lerp(velocities[segment + 1], sample_index - segment)


func tangent_at(station: float) -> Vector3:
	return (point_at(station + 0.08) - point_at(station - 0.08)).normalized()


func station_at_z(z: float) -> float:
	# The material stations move along Z as the line stretches and rebounds.
	for i in range(SEGMENTS):
		if points[i + 1].z <= z:
			var dz := maxf(0.00001, points[i].z - points[i + 1].z)
			return (i + clampf((points[i].z - z) / dz, 0.0, 1.0)) * _spacing
	return span


func closest_station(point: Vector3) -> float:
	var best_distance := INF
	var nearest := 0.0
	for i in range(SEGMENTS):
		var start := points[i]
		var edge := points[i + 1] - start
		var blend := clampf((point - start).dot(edge) / maxf(edge.length_squared(), 0.00001), 0.0, 1.0)
		var distance := point.distance_squared_to(start + edge * blend)
		if distance < best_distance:
			best_distance = distance
			nearest = (i + blend) * _spacing
	return nearest


func _sample_index(station: float) -> float:
	return clampf(station / span, 0.0, 1.0) * SEGMENTS
