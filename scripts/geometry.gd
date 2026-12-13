extends RefCounted


static func material(color: Color, roughness := 0.83, metal := 0.0) -> StandardMaterial3D:
	var surface := StandardMaterial3D.new()
	surface.albedo_color = color
	surface.roughness = roughness
	surface.metallic = metal
	return surface


static func instance(
	parent: Node3D, model: Mesh, surface: Material, location := Vector3.ZERO
) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = model
	node.material_override = surface
	parent.add_child(node)
	node.position = location
	return node


static func box(
	parent: Node3D, size: Vector3, location: Vector3, surface: Material
) -> MeshInstance3D:
	var model := BoxMesh.new()
	model.size = size
	return instance(parent, model, surface, location)


static func cylinder(
	parent: Node3D, top: float, bottom: float, height: float, surface: Material,
	location := Vector3.ZERO
) -> MeshInstance3D:
	var model := CylinderMesh.new()
	model.top_radius = top
	model.bottom_radius = bottom
	model.height = height
	model.radial_segments = 16
	model.rings = 0
	return instance(parent, model, surface, location)


static func ellipsoid(
	parent: Node3D, size: Vector3, location: Vector3, surface: Material
) -> MeshInstance3D:
	var model := SphereMesh.new()
	model.radius = 0.5
	model.height = 1.0
	model.radial_segments = 20
	model.rings = 10
	var node := instance(parent, model, surface, location)
	node.scale = size
	return node


static func capsule(
	parent: Node3D, radius: float, height: float, location: Vector3, surface: Material
) -> MeshInstance3D:
	var model := CapsuleMesh.new()
	model.radius = radius
	model.height = height
	model.radial_segments = 24
	model.rings = 10
	return instance(parent, model, surface, location)


static func connect_ends(mesh: Node3D, from: Vector3, to: Vector3) -> void:
	var difference := from - to
	var length := maxf(difference.length(), 0.0001)
	var rotation := Basis(Quaternion(Vector3.UP, difference / length))
	var scaled := rotation.scaled_local(Vector3(1.0, length, 1.0))
	mesh.transform = Transform3D(scaled, (from + to) * 0.5)
