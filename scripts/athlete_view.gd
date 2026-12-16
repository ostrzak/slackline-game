extends Node3D

const Geometry = preload("res://scripts/geometry.gd")
const Walker = preload("res://scripts/walker.gd")

const SIDE_COLORS := [Color("#65d9c8"), Color("#ffb176")]
const UPPER_ARM_LENGTH := 0.245
const FOREARM_LENGTH := 0.227

var _body := Node3D.new()
var _hips: MeshInstance3D
var _shoes: Array[Node3D] = []
var _thighs: Array[MeshInstance3D] = []
var _shins: Array[MeshInstance3D] = []
var _knees: Array[MeshInstance3D] = []
var _upper_arms: Array[MeshInstance3D] = []
var _forearms: Array[MeshInstance3D] = []
var _elbows: Array[MeshInstance3D] = []
var _hands: Array[MeshInstance3D] = []


func build() -> void:
	var clothing := Geometry.material(Color("#d3dfd8"))
	var fabric := Geometry.material(Color("#285157"))
	var trousers := Geometry.material(Color("#26363d"))
	var panels := Geometry.material(Color("#415961"))
	var rubber := Geometry.material(Color("#18272c"))
	var skin := Geometry.material(Color("#ce9673"))
	var hair := Geometry.material(Color("#463934"))

	add_child(_body)
	_hips = Geometry.ellipsoid(self, Vector3(0.40, 0.24, 0.268), Vector3.ZERO, trousers)
	var jacket := Geometry.capsule(_body, 0.227, 0.47, Vector3(0.0, 0.244, 0.0), clothing)
	jacket.scale = Vector3(1.0, 1.0, 0.64)
	Geometry.cylinder(_body, 0.057, 0.075, 0.09, fabric, Vector3(0.0, 0.447, 0.0))
	Geometry.ellipsoid(_body, Vector3(0.204, 0.251, 0.215), Vector3(0.0, 0.582, -0.020), skin)
	Geometry.ellipsoid(_body, Vector3(0.212, 0.19, 0.207), Vector3(0.0, 0.629, 0.011), hair)
	Geometry.ellipsoid(_body, Vector3(0.112, 0.152, 0.026), Vector3(0.0, 0.262, 0.140), fabric)

	for side in range(2):
		var stripe := Geometry.material(SIDE_COLORS[side])
		var arm_side := -1.0 if side == 0 else 1.0
		Geometry.ellipsoid(
			_body, Vector3(0.145, 0.15, 0.15), Vector3(0.205 * arm_side, 0.346, 0.0), stripe
		)
		_upper_arms.append(Geometry.cylinder(_body, 0.069, 0.05, 1.0, fabric))
		_forearms.append(Geometry.cylinder(_body, 0.049, 0.033, 1.0, clothing))
		_elbows.append(Geometry.ellipsoid(_body, Vector3(0.10, 0.10, 0.10), Vector3.ZERO, fabric))
		_hands.append(Geometry.ellipsoid(_body, Vector3(0.085, 0.062, 0.073), Vector3.ZERO, skin))

		_thighs.append(Geometry.cylinder(self, 0.107, 0.069, 1.0, trousers))
		_shins.append(Geometry.cylinder(self, 0.068, 0.042, 1.0, panels))
		_knees.append(Geometry.ellipsoid(self, Vector3(0.133, 0.133, 0.139), Vector3.ZERO, trousers))
		_shoes.append(_build_shoe(stripe, rubber))


func _build_shoe(accent: Material, sole: Material) -> Node3D:
	var root := Node3D.new()
	add_child(root)
	Geometry.box(root, Vector3(0.123, 0.026, 0.212), Vector3(0.0, 0.014, -0.038), sole)
	Geometry.ellipsoid(root, Vector3(0.120, 0.082, 0.208), Vector3(0.0, 0.054, -0.042), accent)
	Geometry.ellipsoid(root, Vector3(0.099, 0.082, 0.113), Vector3(0.0, 0.075, 0.006), accent)
	Geometry.box(root, Vector3(0.085, 0.022, 0.031), Vector3(0.0, 0.082, -0.054), sole)
	return root


func show_pose(walker: Walker) -> void:
	var torso := walker.torso_basis() * walker.facing
	_body.transform = Transform3D(torso, walker.pelvis + Vector3.UP * 0.02)
	_hips.position = walker.pelvis
	# When the contacts are in reverse order, leave room for the legs to cross.
	var across := walker.feet[1].sole - walker.feet[0].sole
	var crossed := smoothstep(0.0, 0.24, -across.dot(walker.facing.x))
	var twist := 0.60 * crossed * walker.facing.x.z * walker.heading
	var hips := walker.facing * Basis(Vector3.UP, twist)
	_hips.basis = hips.scaled_local(Vector3(0.40, 0.24, 0.268))
	for side in range(2):
		_show_leg(walker, side, hips, crossed)
		_show_arm(walker.side_sign(side), side)


func _show_leg(walker: Walker, side: int, hips: Basis, crossed: float) -> void:
	var foot := walker.feet[side]
	var shoe_basis := Basis.IDENTITY
	if foot.planted:
		var forward := walker.line.tangent_at(foot.station)
		var right := forward.cross(Vector3.UP).normalized()
		shoe_basis = Basis(right, right.cross(forward).normalized(), -forward) * walker.facing
	else:
		shoe_basis = walker.facing * Basis(Vector3.RIGHT, -foot.flex * 0.23)
	_shoes[side].transform = Transform3D(shoe_basis, foot.sole)

	var hip := walker.pelvis + hips.x * Walker.HIP_SPACING * walker.side_sign(side)
	var ankle := foot.sole + shoe_basis.y * Walker.ANKLE_HEIGHT
	var pole := -hips.z + hips.x * walker.side_sign(side) * crossed * 0.55
	var knee_direction := pole.lerp(Vector3.UP, walker.fall_progress)
	var knee := _bend_joint(hip, ankle, Walker.THIGH_LENGTH, Walker.SHIN_LENGTH, knee_direction)
	_knees[side].position = knee
	Geometry.connect_ends(_thighs[side], hip, knee)
	Geometry.connect_ends(_shins[side], knee, ankle)


func _bend_joint(
	start: Vector3, end: Vector3, upper_length: float, lower_length: float, bend_toward: Vector3
) -> Vector3:
	var limb := end - start
	var axis := limb.normalized()
	var distance := clampf(limb.length(), 0.08, upper_length + lower_length - 0.001)
	var upper_squared := upper_length * upper_length
	var lower_squared := lower_length * lower_length
	var along := (distance * distance + upper_squared - lower_squared) / (2.0 * distance)
	var bend := sqrt(maxf(0.0, upper_squared - along * along))
	var pole := bend_toward - axis * bend_toward.dot(axis)
	if pole.length_squared() < 0.01:
		pole = Vector3.RIGHT - axis * Vector3.RIGHT.dot(axis)
	return start + axis * along + pole.normalized() * bend


func _show_arm(side: float, index: int) -> void:
	var shoulder := Vector3(side * 0.205, 0.346, 0.0)
	var wrist := shoulder + Vector3(side * Walker.HAND_REACH, -0.036, -0.019)
	var elbow := _bend_joint(shoulder, wrist, UPPER_ARM_LENGTH, FOREARM_LENGTH, Vector3.BACK)
	Geometry.connect_ends(_upper_arms[index], shoulder, elbow)
	Geometry.connect_ends(_forearms[index], elbow, wrist)
	_elbows[index].position = elbow
	_hands[index].position = wrist + (wrist - elbow).normalized() * 0.034
