extends RefCounted

const Geometry = preload("res://scripts/geometry.gd")

const HIGHLINE_LEDGE_Y := 0.92
const SUMMITS := [
	Vector3(-141, -7, -114), Vector3(-84, -5, -168), Vector3(-36, -13, -105),
	Vector3(36, -9, -153), Vector3(108, -12, -121), Vector3(147, -5, -142),
	Vector3(-121, -5, 151), Vector3(-67, -11, 111), Vector3(5, -8, 151),
	Vector3(84, -13, 118), Vector3(141, -7, 152), Vector3(121, -17, 91),
]
const LEDGE_OUTLINE := [
	Vector2(-2.65, 0.89), Vector2(-1.12, -0.57), Vector2(1.09, -0.47), Vector2(2.84, 0.93),
	Vector2(3.8, 3.35), Vector2(3.05, 6.4), Vector2(0.55, 7.1), Vector2(-2.4, 6.3),
	Vector2(-3.6, 3.5),
]


static func add_forest(parent: Node3D) -> void:
	var relief := FastNoiseLite.new()
	relief.seed = 67401
	relief.frequency = 0.073
	var height := _forest_height.bind(relief)
	_terrain(parent, "ForestTerrain", 68, 1.25, height, _forest_color.bind(relief))

	var rng := RandomNumberGenerator.new()
	rng.seed = 8022
	var trees := _surface()
	var bark := Geometry.material(Color("#5a4839"))
	var needles := [Color("#284e3d"), Color("#375941"), Color("#3d6046"), Color("#4b6747")]
	for row in range(-5, 6):
		for column in range(-5, 6):
			var x := column * 4.7 + rng.randf_range(-1.85, 1.85)
			var z := row * 4.7 + rng.randf_range(-1.85, 1.85)
			if Vector2(x / 5.3, z / 9.2).length_squared() < 1.0:
				continue
			var tree_base := Vector3(x, _forest_height(x, z, relief) - 0.08, z)
			_pine(trees, tree_base, rng.randf_range(5.1, 10.1), rng.randf_range(0.86, 1.65),
				rng.randf_range(0.0, TAU), needles[rng.randi_range(0, needles.size() - 1)])
			if absf(x) < 8.0 and absf(z) < 12.0:
				_exposed_roots(parent, tree_base, bark, relief, rng)
	_finish(parent, "Pines", trees)

	var plants := _surface()
	var moss := Geometry.material(Color("#69785b"))
	var shale := Geometry.material(Color("#77766a"))
	var stone := SphereMesh.new()
	stone.radial_segments = 8
	stone.rings = 3
	for i in range(210):
		var x := rng.randf_range(-19.0, 19.0)
		var z := rng.randf_range(-22.0, 22.0)
		if absf(x) < 1.2 and absf(z) < 4.2:
			continue
		var p := Vector3(x, _forest_height(x, z, relief), z)
		if i % 6 == 0:
			var size := rng.randf_range(0.19, 0.68)
			_place_rock(parent, stone, moss if i % 12 == 0 else shale, p, size, rng.randf_range(0.0, TAU))
		var tint := Color("#658051").lerp(Color("#9da46a"), rng.randf())
		_grass(plants, p, rng.randf_range(0.12, 0.42), tint, rng.randf_range(0.0, TAU))
	# Frame the clearing with a few clusters close enough to give a sense of scale.
	for edge: Vector2 in [Vector2(-2.0, 1.05), Vector2(2.25, -0.85), Vector2(-3.3, -3.4), Vector2(3.1, 3.8)]:
		for i in range(4):
			var x := edge.x + signf(edge.x) * rng.randf_range(0.0, 0.65)
			var z := edge.y + (i - 1.5) * 0.42
			var p := Vector3(x, _forest_height(x, z, relief), z)
			var size := 1.25 if i == 1 else rng.randf_range(0.36, 0.63)
			_place_rock(parent, stone, moss if i < 3 else shale, p, size, rng.randf_range(0.0, TAU))
			_grass(plants, p + Vector3(0.13, 0.0, 0.24), 0.25, Color("#6a8553"), rng.randf_range(0.0, TAU))
	_finish(parent, "Understory", plants, true)


static func add_highline(parent: Node3D, span: float) -> void:
	var relief := FastNoiseLite.new()
	relief.seed = 6047
	relief.frequency = 0.028
	_terrain(parent, "AlpineValley", 106, 4.4, _alpine_height.bind(relief), _alpine_color.bind(relief))
	_add_stream(parent)

	var rng := RandomNumberGenerator.new()
	rng.seed = 10001
	var trees := _surface()
	for i in range(160):
		var x := rng.randf_range(-148.0, 148.0)
		var bank := -1.0 if i % 2 == 0 else 1.0
		var z := _stream_center(x) + bank * rng.randf_range(7.5, 44.0)
		var base := Vector3(x, _alpine_height(x, z, relief) - 0.35, z)
		var tint := Color("#2d5554").lerp(Color("#4b6960"), rng.randf())
		_pine(trees, base, rng.randf_range(2.4, 6.2), rng.randf_range(0.48, 1.04),
			rng.randf_range(0.0, TAU), tint)
	_finish(parent, "ValleyPines", trees)

	var ledges := _surface()
	var plants := _surface()
	for end: float in [-1.0, 1.0]:
		_cliff(ledges, plants, span * 0.5 * end, end, rng)
	_finish(parent, "RockLedges", ledges)
	_finish(parent, "AlpineGrass", plants, true)


static func _terrain(
	parent: Node3D, mesh_name: String, cells: int, step: float, height: Callable, color: Callable
) -> void:
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var row_size := cells + 1
	vertices.resize(row_size * row_size)
	colors.resize(vertices.size())
	for row in range(row_size):
		for column in range(row_size):
			var x := (column - cells * 0.5) * step
			var z := (row - cells * 0.5) * step
			var i := row * row_size + column
			vertices[i] = Vector3(x, height.call(x, z), z)
			colors[i] = color.call(vertices[i])

	var surface := _surface()
	surface.set_smooth_group(-1)
	for row in range(cells):
		for column in range(cells):
			var i := row * row_size + column
			var diagonal := i + row_size + 1
			for index: int in [i, i + 1, diagonal, i, diagonal, i + row_size]:
				surface.set_color(colors[index])
				surface.add_vertex(vertices[index])
	surface.generate_normals()
	_finish(parent, mesh_name, surface)


static func _forest_height(x: float, z: float, relief: FastNoiseLite) -> float:
	var clearing_distance := Vector2(x, z * 0.3).length()
	return smoothstep(1.7, 8.6, clearing_distance) * (relief.get_noise_2d(x, z) * 1.85 + 0.42)


static func _forest_color(p: Vector3, relief: FastNoiseLite) -> Color:
	var fleck := relief.get_noise_2d(p.x * 2.3 + 9.0, p.z * 2.3) * 0.5 + 0.5
	return Color("#415b38").lerp(Color("#72844b"), fleck)


static func _exposed_roots(
	parent: Node3D, base: Vector3, bark: Material, relief: FastNoiseLite, rng: RandomNumberGenerator
) -> void:
	var rotation := rng.randf_range(0.0, TAU)
	for root in range(3):
		var direction := _radial(rotation + root * TAU / 3.0)
		var tip := base + direction * rng.randf_range(0.65, 1.16)
		tip.y = _forest_height(tip.x, tip.z, relief) + 0.005
		var mesh := Geometry.cylinder(parent, 0.077, 0.015, 1.0, bark)
		Geometry.connect_ends(mesh, base + Vector3.UP * 0.13, tip)


static func _place_rock(parent: Node3D, stone: Mesh, surface: Material, base: Vector3, size: float, angle: float) -> void:
	var rock := Geometry.instance(parent, stone, surface, base + Vector3.UP * size * 0.06)
	rock.scale = Vector3(1.35, 0.6, 0.9) * size
	rock.rotation.y = angle


static func _stream_center(x: float) -> float:
	return x * 0.58 + sin(x * 0.055) * 4.9 + sin(x * 0.127) * 1.3


static func _alpine_height(x: float, z: float, relief: FastNoiseLite) -> float:
	var gorge := absf(z - _stream_center(x)) * 0.86
	var noise := relief.get_noise_2d(x, z)
	var height := -54.0 + smoothstep(7.0, 30.0, gorge) * (8.0 + noise * 6.0)
	height += smoothstep(28.0, 84.0, gorge) * (8.0 + noise * 7.0)
	var valley_side := smoothstep(12.0, 41.0, gorge)
	for summit: Vector3 in SUMMITS:
		var distance := Vector2((x - summit.x) * 0.89, z - summit.z).length()
		var ridge := summit.y - distance * 0.69 + noise * 8.0
		height = maxf(height, lerpf(-55.0, ridge, valley_side))
	return height


static func _alpine_color(p: Vector3, relief: FastNoiseLite) -> Color:
	var patch := relief.get_noise_2d(p.x * 2.1, p.z * 2.1)
	var green := Color("#4b6c61").lerp(Color("#7c8868"), patch * 0.5 + 0.5)
	var bank := Color("#a9a58a").lerp(green, smoothstep(2.0, 11.0, absf(p.z - _stream_center(p.x))))
	var shale := Color("#4e5e70").lerp(Color("#80909b"), patch * 0.5 + 0.5)
	var rock := bank.lerp(shale, smoothstep(-44.0, -18.0, p.y + patch * 11.0))
	return rock.lerp(Color("#dce4e8"), smoothstep(-18.0, -5.0, p.y + patch * 9.0))


static func _add_stream(parent: Node3D) -> void:
	var stream := _surface()
	for i in range(-70, 70):
		var x := float(i) * 2.8
		var next_x := x + 2.8
		var center := _stream_center(x)
		var next_center := _stream_center(next_x)
		var width := 3.0 + 0.54 * sin(x * 0.051)
		var next_width := 3.0 + 0.54 * sin(next_x * 0.051)
		var a := Vector3(x, -53.12, center - width)
		var b := Vector3(next_x, -53.12, next_center - next_width)
		var c := Vector3(next_x, -53.12, next_center + next_width)
		var d := Vector3(x, -53.12, center + width)
		var water := Color("#418f92").lerp(Color("#82c3bc"), sin(x * 0.16) * 0.18 + 0.4)
		_triangle(stream, a, b, c, water)
		_triangle(stream, a, c, d, water)
	_finish(parent, "Stream", stream)


static func _cliff(
	surface: SurfaceTool, plants: SurfaceTool, anchor_z: float, end: float, rng: RandomNumberGenerator
) -> void:
	var heights := [0.0, -0.84, -2.35, -5.0, -6.2, -13.1, -24.0, -38.0, -54.0]
	var spreads := [1.0, 1.03, 0.94, 1.0, 1.05, 1.07, 1.29, 1.62, 2.0]
	var band_colors := [
		Color("#98917e"), Color("#79786e"), Color("#89877c"), Color("#6a6d68"),
		Color("#777e7f"), Color("#646e75"), Color("#788085"), Color("#626e72"),
	]
	var crest := [0.13, -0.025, 0.022, -0.12, 0.3, 0.54, 0.12, 0.40, 0.16]
	var rings: Array[PackedVector3Array] = []
	for level in range(heights.size()):
		var ring := PackedVector3Array()
		for i in range(LEDGE_OUTLINE.size()):
			var index := i if end > 0.0 else LEDGE_OUTLINE.size() - 1 - i
			var p: Vector2 = LEDGE_OUTLINE[index]
			var rough := sin(index * 3.2 + level * 1.7 + end) * minf(level * 0.16, 0.6)
			var y: float = HIGHLINE_LEDGE_Y + crest[index] if level == 0 else heights[level] + rough
			var x: float = p.x * spreads[level] + rough * 1.3
			var z: float = anchor_z + (p.y * spreads[level] + rough + level * 0.28) * end
			ring.append(Vector3(x, y, z))
		rings.append(ring)

	var center := Vector3(0.0, HIGHLINE_LEDGE_Y + 0.02, anchor_z + 2.65 * end)
	for i in range(LEDGE_OUTLINE.size()):
		var next := (i + 1) % LEDGE_OUTLINE.size()
		var top := Color("#a29b84").lerp(Color("#898778"), float(i % 4) / 3.0)
		_triangle(surface, center, rings[0][i], rings[0][next], top)
		for tuft in range(4):
			var edge := rings[0][i].lerp(rings[0][next], rng.randf_range(0.15, 0.85))
			var p := center.lerp(edge, rng.randf_range(0.35, 0.88))
			if absf(p.x) > 0.65:
				_grass(plants, p + Vector3.UP * 0.014, rng.randf_range(0.09, 0.23),
					Color("#9c9b6b"), rng.randf_range(0.0, TAU))
		for level in range(heights.size() - 1):
			var a := rings[level + 1][i]
			var b := rings[level + 1][next]
			var c := rings[level][next]
			var d := rings[level][i]
			var color: Color = band_colors[level].darkened(float((i * 3 + level) % 5) * 0.036)
			_triangle(surface, a, b, c, color)
			_triangle(surface, a, c, d, color.lightened(0.045))


static func _pine(surface: SurfaceTool, base: Vector3, height: float, width: float, twist: float, tint: Color) -> void:
	var trunk_top := base + Vector3.UP * height * 0.94
	_frustum(surface, base, trunk_top, width * 0.14, width * 0.025, twist, Color("#624c3a"))
	for tier in range(4):
		var y := 0.31 + tier * 0.145
		var top := 1.0 if tier == 3 else y + 0.29
		var flare := width * (1.0 - tier * 0.18)
		var bend := _radial(twist + tier) * (tier * 0.035 * width)
		var lower := base + Vector3.UP * height * y + bend
		var upper := base + Vector3.UP * height * top + bend
		_frustum(surface, lower, upper, flare, flare * 0.037, twist + tier * 0.23, tint.lightened(tier * 0.038))


static func _frustum(
	surface: SurfaceTool, base: Vector3, top: Vector3, radius: float, tip: float, angle: float, color: Color
) -> void:
	const SIDES := 7
	for i in range(SIDES):
		var v := _radial(angle + i * TAU / SIDES)
		var w := _radial(angle + (i + 1) * TAU / SIDES)
		var a := base + v * radius * (1.0 + 0.08 * sin(i * 3.1 + angle))
		var b := base + w * radius * (1.0 + 0.08 * sin(((i + 1) % SIDES) * 3.1 + angle))
		var c := top + w * tip
		var d := top + v * tip
		var side := color.darkened(float((i * 2) % SIDES) * 0.021)
		_triangle(surface, a, b, c, side)
		_triangle(surface, a, c, d, side)
		_triangle(surface, base, b, a, side.darkened(0.19))
		_triangle(surface, top, d, c, side)


static func _grass(surface: SurfaceTool, base: Vector3, height: float, color: Color, angle: float) -> void:
	for i in range(4):
		var direction := _radial(angle + i * TAU / 4.0)
		var across := direction.cross(Vector3.UP) * height * 0.11
		var root := base + direction * height * 0.09
		var tip := root + height * (Vector3.UP * (0.78 + i * 0.06) + direction * 0.63)
		_triangle(surface, root - across, root + across, tip, color.darkened(i * 0.055))


static func _radial(angle: float) -> Vector3:
	return Vector3(cos(angle), 0.0, sin(angle))


static func _surface() -> SurfaceTool:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	return surface


static func _triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, tint: Color) -> void:
	surface.set_color(tint)
	surface.set_normal((c - a).cross(b - a).normalized())
	surface.add_vertex(a)
	surface.add_vertex(b)
	surface.add_vertex(c)


static func _finish(parent: Node3D, mesh_name: String, surface: SurfaceTool, two_sided := false) -> void:
	var material := Geometry.material(Color.WHITE)
	material.vertex_color_use_as_albedo = true
	if two_sided:
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mesh := Geometry.instance(parent, surface.commit(), material)
	mesh.name = mesh_name
