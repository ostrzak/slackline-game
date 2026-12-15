extends Node3D

const Geometry = preload("res://scripts/geometry.gd")
const ElasticLine = preload("res://scripts/elastic_line.gd")
const STRAP_HALF_WIDTH := 0.045
const STRAP_DEPTH := 0.013

var _ribbon := ImmediateMesh.new()
var _webbing := StandardMaterial3D.new()
var _strap: MeshInstance3D
var _rail: MeshInstance3D
var _catch_mark: MeshInstance3D


func build(line: ElasticLine) -> void:
	_add_lighting()
	_add_ground(line.span)
	var steel := Geometry.material(Color("#31454a"), 0.53, 0.28)
	var rubber := Geometry.material(Color("#1e2b30"))
	var painted := Geometry.material(Color("#f2ad3f"), 0.65)
	_add_anchor(line.span * 0.5, line.anchor_height, steel, rubber, painted)
	_add_anchor(-line.span * 0.5, line.anchor_height, steel, rubber, painted)

	_webbing.vertex_color_use_as_albedo = true
	_webbing.roughness = 0.88
	_strap = Geometry.instance(self, _ribbon, _webbing)
	var rail_depth := 0.09
	_rail = Geometry.box(
		self, Vector3(STRAP_HALF_WIDTH * 2.0, rail_depth, line.span),
		Vector3(0.0, line.anchor_height - rail_depth * 0.5, 0.0), Geometry.material(Color("#a16b41"))
	)
	var catch_material := Geometry.material(Color("#55dfca"))
	catch_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_catch_mark = Geometry.box(self, Vector3(STRAP_HALF_WIDTH * 3.6, 0.006, 0.14), Vector3.ZERO, catch_material)
	_catch_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_catch_mark.hide()
	draw_line(line)


func _add_lighting() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#b8c5bc")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#cddfdf")
	environment.ambient_light_energy = 0.53
	environment.fog_enabled = true
	environment.fog_light_color = environment.background_color
	environment.fog_density = 0.012
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color("#ffecd4")
	sun.light_energy = 1.04
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 23.0
	sun.rotation_degrees = Vector3(-57.0, -35.0, 0.0)
	add_child(sun)


func _add_ground(span: float) -> void:
	var field := Geometry.material(Color("#62776b"))
	var court := Geometry.material(Color("#354a4c"))
	var edge := Geometry.material(Color("#546e6b"))
	var paint := Geometry.material(Color("#6d8b83"))
	var concrete := Geometry.material(Color("#82968a"))
	var extent := span + 1.65
	Geometry.box(self, Vector3(320.0, 0.3, 320.0), Vector3(0.0, -0.29, 0.0), field)
	Geometry.box(self, Vector3(4.5, 0.20, extent + 0.25), Vector3(0.0, -0.15, 0.0), edge)
	Geometry.box(self, Vector3(4.26, 0.10, extent), Vector3(0.0, -0.05, 0.0), court)

	for side in [-1.0, 1.0]:
		Geometry.box(self, Vector3(0.025, 0.006, extent - 0.68), Vector3(1.76 * side, 0.004, 0.0), paint)
		for i in range(-6, 7):
			var z := i * 0.48
			var length := 0.28 if i % 2 == 0 else 0.14
			Geometry.box(self, Vector3(length, 0.007, 0.025), Vector3(1.30 * side, 0.004, z), paint)
		for i in range(10):
			var stone_z := (i - 4.5) * 0.82
			Geometry.box(self, Vector3(0.22, 0.045, 0.60), Vector3(2.48 * side, -0.127, stone_z), concrete)

	var bushes := [
		Geometry.material(Color("#49665d")),
		Geometry.material(Color("#537666")),
		Geometry.material(Color("#698773")),
	]
	var random := RandomNumberGenerator.new()
	random.seed = 748529
	for i in range(48):
		var side := -1.0 if i < 24 else 1.0
		var x := side * random.randf_range(3.0, 10.0)
		var z := random.randf_range(-11.0, 10.0)
		var size := random.randf_range(0.27, 0.85)
		var plant := Geometry.ellipsoid(
			self, Vector3(size, size * 0.63, size * 1.12),
			Vector3(x, size * 0.13 - 0.12, z), bushes[i % bushes.size()]
		)
		plant.rotation.y = random.randf_range(-PI, PI)


func _add_anchor(z: float, height: float, steel: Material, base: Material, paint: Material) -> void:
	var away := signf(z)
	Geometry.box(self, Vector3(0.66, 0.10, 0.64), Vector3(0.0, 0.049, z), base)
	var pillar := Geometry.box(
		self, Vector3(0.20, height + 0.22, 0.22),
		Vector3(0.0, (height + 0.22) * 0.5, z + away * 0.10), steel
	)
	pillar.name = "FarAnchor" if z < 0.0 else "NearAnchor"
	var brace := Geometry.cylinder(self, 0.052, 0.071, 1.0, steel)
	Geometry.connect_ends(brace, Vector3(0.0, height - 0.51, z + away * 0.13), Vector3(0.0, 0.10, z + away * 0.57))
	Geometry.box(self, Vector3(0.29, 0.135, 0.27), Vector3(0.0, height, z + away * 0.09), base)
	Geometry.box(self, Vector3(0.216, 0.053, 0.234), Vector3(0.0, height + 0.195, z + away * 0.10), paint)
	for x in [-0.20, 0.20]:
		for end in [-0.19, 0.19]:
			Geometry.cylinder(self, 0.031, 0.031, 0.02, steel, Vector3(x, 0.108, z + end))


func draw_line(line: ElasticLine) -> void:
	_rail.visible = line.rigid
	_strap.visible = not line.rigid
	if line.rigid:
		return

	var top := Color("#ffd059")
	var stripe := Color("#e0a843")
	var underside := Color("#a96e26")
	var last := line.points.size() - 1
	_ribbon.clear_surfaces()
	_ribbon.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _webbing)

	var start := line.points[0]
	var across_start := _across(line, 0)
	for i in range(last):
		var finish := line.points[i + 1]
		var across_finish := _across(line, i + 1)
		var a := start - across_start
		var b := start + across_start
		var c := finish + across_finish
		var d := finish - across_finish
		var normal := (b - a).cross(finish - start).normalized()
		var down := normal * STRAP_DEPTH
		var front_color := stripe if i % 4 == 3 else top
		_quad(a, b, c, d, normal, front_color)
		_quad(d - down, c - down, b - down, a - down, -normal, underside)
		_quad(a - down, a, d, d - down, -across_start.normalized(), underside)
		_quad(b, b - down, c - down, c, across_start.normalized(), underside)
		start = finish
		across_start = across_finish

	_ribbon.surface_end()


func show_catch(line: ElasticLine, station: float) -> void:
	_catch_mark.visible = station >= 0.0
	if _catch_mark.visible:
		var forward := line.tangent_at(station)
		var right := forward.cross(Vector3.UP).normalized()
		var up := right.cross(forward).normalized()
		_catch_mark.transform = Transform3D(Basis(right, up, -forward), line.point_at(station) + up * 0.007)


func _across(line: ElasticLine, i: int) -> Vector3:
	var before := line.points[maxi(0, i - 1)]
	var after := line.points[mini(line.points.size() - 1, i + 1)]
	return (after - before).cross(Vector3.UP).normalized() * STRAP_HALF_WIDTH


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, color: Color) -> void:
	_ribbon.surface_set_normal(normal)
	_ribbon.surface_set_color(color)
	_ribbon.surface_add_vertex(a)
	_ribbon.surface_add_vertex(c)
	_ribbon.surface_add_vertex(b)
	_ribbon.surface_add_vertex(a)
	_ribbon.surface_add_vertex(d)
	_ribbon.surface_add_vertex(c)
