extends Node3D

const Geometry = preload("res://scripts/geometry.gd")
const ElasticLine = preload("res://scripts/elastic_line.gd")
const CourseLandscape = preload("res://scripts/course_landscape.gd")

enum Kind { COURT, FOREST, HIGHLINE }

const NAMES := ["Practice court", "Forest", "Mountain highline"]
const STRAP_HALF_WIDTH := 0.045
const STRAP_DEPTH := 0.013

var _ribbon := ImmediateMesh.new()
var _webbing := StandardMaterial3D.new()
var _strap: MeshInstance3D
var _rail: MeshInstance3D
var _catch_mark: MeshInstance3D


func build(line: ElasticLine, kind: int) -> void:
	_add_lighting(kind)
	match kind:
		Kind.FOREST:
			CourseLandscape.add_forest(self)
		Kind.HIGHLINE:
			CourseLandscape.add_highline(self, line.span)
		_:
			_add_ground(line.span)
	_add_anchors(line, kind)

	_webbing.vertex_color_use_as_albedo = true
	_webbing.roughness = 0.88
	_strap = Geometry.instance(self, _ribbon, _webbing)
	var rail_depth := 0.09
	var rail_color := Color("#a16b41")
	if kind == Kind.FOREST:
		rail_color = Color("#80502f")
	elif kind == Kind.HIGHLINE:
		rail_color = Color("#d99b4d")
	_rail = Geometry.box(
		self, Vector3(STRAP_HALF_WIDTH * 2.0, rail_depth, line.span),
		Vector3(0.0, line.anchor_height - rail_depth * 0.5, 0.0), Geometry.material(rail_color)
	)
	var catch_material := Geometry.material(Color("#55dfca"))
	catch_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_catch_mark = Geometry.box(self, Vector3(STRAP_HALF_WIDTH * 3.6, 0.006, 0.14), Vector3.ZERO, catch_material)
	_catch_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_catch_mark.hide()
	draw_line(line)


func _add_lighting(kind: int) -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#b8c5bc")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#cddfdf")
	environment.ambient_light_energy = 0.53
	environment.fog_enabled = true
	environment.fog_light_color = environment.background_color
	environment.fog_density = 0.012
	var sun := DirectionalLight3D.new()
	sun.light_color = Color("#ffecd4")
	sun.light_energy = 1.04
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 23.0
	sun.rotation_degrees = Vector3(-57.0, -35.0, 0.0)
	match kind:
		Kind.FOREST:
			_set_sky(environment, Color("#7198b1"), Color("#c8d6bf"))
			environment.ambient_light_color = Color("#d2dfcc")
			environment.ambient_light_energy = 0.66
			environment.fog_density = 0.016
			sun.light_color = Color("#fff1d2")
			sun.light_energy = 0.95
			sun.rotation_degrees = Vector3(-51.0, -49.0, 0.0)
			sun.directional_shadow_max_distance = 34.0
		Kind.HIGHLINE:
			_set_sky(environment, Color("#6098c2"), Color("#bfd6df"))
			environment.ambient_light_color = Color("#c3d6e5")
			environment.ambient_light_energy = 0.63
			environment.fog_density = 0.0043
			sun.light_color = Color("#fff0d4")
			sun.light_energy = 1.08
			sun.rotation_degrees = Vector3(-48.0, -66.0, 0.0)
			sun.directional_shadow_max_distance = 36.0
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	add_child(sun)


func _set_sky(environment: Environment, zenith: Color, horizon: Color) -> void:
	var colors := ProceduralSkyMaterial.new()
	colors.sky_top_color = zenith
	colors.sky_horizon_color = horizon
	colors.ground_horizon_color = horizon
	colors.ground_bottom_color = horizon.darkened(0.16)
	environment.sky = Sky.new()
	environment.sky.sky_material = colors
	environment.background_mode = Environment.BG_SKY
	environment.fog_light_color = horizon
	environment.fog_sky_affect = 0.38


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


func _add_anchors(line: ElasticLine, kind: int) -> void:
	var half_span := line.span * 0.5
	if kind == Kind.FOREST:
		var bark := Geometry.material(Color("#59402d"))
		var cut_wood := Geometry.material(Color("#bd9567"))
		var grain := Geometry.material(Color("#8d6743"))
		var loop := Geometry.material(Color("#c58c49"))
		for z: float in [half_span, -half_span]:
			_add_stump(z, line.anchor_height, bark, cut_wood, grain, loop)
		return

	var steel := Geometry.material(Color("#31454a"), 0.53, 0.28)
	var rubber := Geometry.material(Color("#1e2b30"))
	var painted := Geometry.material(Color("#f2ad3f"), 0.65)
	var ground_y := CourseLandscape.HIGHLINE_LEDGE_Y if kind == Kind.HIGHLINE else 0.0
	for z: float in [half_span, -half_span]:
		_add_metal_anchor(z, line.anchor_height, ground_y, steel, rubber, painted)


func _add_stump(z: float, height: float, bark: Material, cut_wood: Material, grain: Material, loop: Material) -> void:
	const TOP_RADIUS := 0.185
	const BASE_RADIUS := 0.245
	var top_y := height + 0.19
	var line_radius := lerpf(BASE_RADIUS, TOP_RADIUS, height / top_y)
	var center := Vector3(0.0, 0.0, z + signf(z) * line_radius)
	var stump := Geometry.cylinder(self, TOP_RADIUS, BASE_RADIUS, top_y, bark, center + Vector3.UP * top_y * 0.5)
	stump.name = "FarAnchor" if z < 0.0 else "NearAnchor"
	for angle: float in [0.24, 2.43, 4.58]:
		var root := Geometry.cylinder(self, 0.075, 0.016, 1.0, bark)
		var tip := Vector3(cos(angle) * 0.47, 0.015, sin(angle) * 0.47)
		Geometry.connect_ends(root, center + Vector3.UP * 0.19, center + tip)

	var crown := center + Vector3.UP * top_y
	Geometry.cylinder(self, 0.173, 0.173, 0.01, cut_wood, crown)
	for radius: float in [0.068, 0.106, 0.142]:
		var ring := TorusMesh.new()
		ring.inner_radius = radius
		ring.outer_radius = radius + 0.009
		ring.rings = 24
		ring.ring_segments = 6
		Geometry.instance(self, ring, grain, crown + Vector3(0.007, 0.006, -0.003))

	var loop_radius := line_radius + 0.011
	Geometry.cylinder(self, loop_radius, loop_radius, 0.086, loop, center + Vector3.UP * (height - 0.038))


func _add_metal_anchor(z: float, height: float, ground_y: float, steel: Material, base: Material, paint: Material) -> void:
	var away := signf(z)
	var pillar_height := height + 0.22 - ground_y
	Geometry.box(self, Vector3(0.66, 0.10, 0.64), Vector3(0.0, ground_y + 0.049, z), base)
	var pillar := Geometry.box(
		self, Vector3(0.20, pillar_height, 0.22),
		Vector3(0.0, ground_y + pillar_height * 0.5, z + away * 0.10), steel
	)
	pillar.name = "FarAnchor" if z < 0.0 else "NearAnchor"
	var brace := Geometry.cylinder(self, 0.052, 0.071, 1.0, steel)
	var brace_y := height - 0.51 * (height - ground_y) / height
	Geometry.connect_ends(brace, Vector3(0.0, brace_y, z + away * 0.13),
		Vector3(0.0, ground_y + 0.10, z + away * 0.57))
	Geometry.box(self, Vector3(0.29, 0.135, 0.27), Vector3(0.0, height, z + away * 0.09), base)
	Geometry.box(self, Vector3(0.216, 0.053, 0.234), Vector3(0.0, height + 0.195, z + away * 0.10), paint)
	for x in [-0.20, 0.20]:
		for end in [-0.19, 0.19]:
			Geometry.cylinder(self, 0.031, 0.031, 0.02, steel, Vector3(x, ground_y + 0.108, z + end))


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
