class_name Stage
extends Node2D
## Arena de plataforma desenhada em código: céu ao entardecer, montanhas e penhascos com
## parallax, cachoeira, chão de pedra, três plataformas atravessáveis por baixo e folhas no ar.

const HALF_WIDTH := 1150.0
const PLATFORMS := [
	{"x": -620.0, "y": -250.0, "w": 400.0},
	{"x": 620.0, "y": -250.0, "w": 400.0},
	{"x": 0.0, "y": -470.0, "w": 440.0},
]

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 7
	_build_sky()
	_build_parallax(0.15, Color(0.33, 0.30, 0.48), 300.0, -420.0, 90.0, 3)
	_build_parallax(0.35, Color(0.21, 0.20, 0.34), 220.0, -300.0, 130.0, 5)
	_build_cliffs()
	_build_trees()
	_build_ground()
	for p in PLATFORMS:
		_build_platform(p["x"], p["y"], p["w"])
	_build_walls()
	_build_leaves()


func _painter(parent: Node, fn: Callable) -> Node2D:
	var n := Node2D.new()
	parent.add_child(n)
	n.draw.connect(fn.bind(n))
	n.queue_redraw()
	return n


func _build_sky() -> void:
	var layer := CanvasLayer.new()
	layer.layer = -20
	add_child(layer)
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(0.10, 0.08, 0.25), Color(0.55, 0.25, 0.45), Color(0.98, 0.55, 0.35), Color(1.0, 0.8, 0.5)])
	g.offsets = PackedFloat32Array([0.0, 0.45, 0.8, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(0, 1)
	tex.width = 4
	tex.height = 256
	var rect := TextureRect.new()
	rect.texture = tex
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(rect)
	# sol
	var sun := TextureRect.new()
	var sg := Gradient.new()
	sg.colors = PackedColorArray([Color(1, 0.95, 0.8, 1), Color(1, 0.75, 0.45, 0.6), Color(1, 0.6, 0.4, 0)])
	sg.offsets = PackedFloat32Array([0.0, 0.18, 1.0])
	var st := GradientTexture2D.new()
	st.gradient = sg
	st.fill = GradientTexture2D.FILL_RADIAL
	st.fill_from = Vector2(0.5, 0.5)
	st.fill_to = Vector2(1, 0.5)
	sun.texture = st
	sun.size = Vector2(520, 520)
	sun.position = Vector2(760, 40)
	sun.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(sun)


func _mountain_points(width: float, base_y: float, peak: float, count: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var x := -width
	pts.append(Vector2(-width, 400))
	while x <= width:
		var h := base_y - _rng.randf_range(0.0, peak)
		pts.append(Vector2(x, h))
		x += _rng.randf_range(90, 220)
		pts.append(Vector2(x, h + _rng.randf_range(40, peak * 0.8) * 0.6))
		x += _rng.randf_range(60, 160)
	pts.append(Vector2(width, 400))
	return pts


func _build_parallax(scroll: float, color: Color, peak: float, base_y: float, _jitter: float, _n: int) -> void:
	var px := Parallax2D.new()
	px.scroll_scale = Vector2(scroll, scroll * 0.5)
	add_child(px)
	var poly := Polygon2D.new()
	poly.polygon = _mountain_points(2600.0, base_y, peak, 10)
	poly.color = color
	px.add_child(poly)
	# névoa na base
	var fog := Polygon2D.new()
	fog.polygon = PackedVector2Array([Vector2(-2600, base_y + 40), Vector2(2600, base_y + 40), Vector2(2600, 400), Vector2(-2600, 400)])
	fog.vertex_colors = PackedColorArray([Color(1, 0.7, 0.6, 0.0), Color(1, 0.7, 0.6, 0.0), Color(1, 0.7, 0.6, 0.25), Color(1, 0.7, 0.6, 0.25)])
	px.add_child(fog)


func _build_cliffs() -> void:
	var px := Parallax2D.new()
	px.scroll_scale = Vector2(0.6, 0.8)
	add_child(px)
	var col := Color(0.16, 0.14, 0.22)
	var light := Color(0.32, 0.24, 0.32)
	for side in [-1.0, 1.0]:
		var poly := Polygon2D.new()
		var x0: float = side * 700.0
		var x1: float = side * 1900.0
		poly.polygon = PackedVector2Array([Vector2(x0, 300), Vector2(x0 + side * 40, -380), Vector2(x0 + side * 160, -520), Vector2(x0 + side * 420, -560), Vector2(x1, -600), Vector2(x1, 300)])
		poly.color = col
		px.add_child(poly)
		var edge := Line2D.new()
		edge.points = PackedVector2Array([Vector2(x0, 300), Vector2(x0 + side * 40, -380), Vector2(x0 + side * 160, -520), Vector2(x0 + side * 420, -560)])
		edge.width = 6
		edge.default_color = light
		px.add_child(edge)
	# cachoeira entre os penhascos
	var fall := Polygon2D.new()
	fall.polygon = PackedVector2Array([Vector2(-260, -420), Vector2(260, -420), Vector2(300, 300), Vector2(-300, 300)])
	fall.vertex_colors = PackedColorArray([Color(0.7, 0.85, 1, 0.65), Color(0.7, 0.85, 1, 0.65), Color(0.85, 0.92, 1, 0.35), Color(0.85, 0.92, 1, 0.35)])
	px.add_child(fall)
	var streaks := CPUParticles2D.new()
	streaks.position = Vector2(0, -420)
	streaks.amount = 40
	streaks.lifetime = 1.1
	streaks.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	streaks.emission_rect_extents = Vector2(250, 4)
	streaks.direction = Vector2.DOWN
	streaks.spread = 2
	streaks.initial_velocity_min = 500
	streaks.initial_velocity_max = 700
	streaks.gravity = Vector2(0, 300)
	streaks.scale_amount_min = 2
	streaks.scale_amount_max = 4
	streaks.color = Color(1, 1, 1, 0.35)
	px.add_child(streaks)


func _build_trees() -> void:
	var px := Parallax2D.new()
	px.scroll_scale = Vector2(0.85, 0.95)
	add_child(px)
	var col := Color(0.17, 0.12, 0.24, 0.92)
	for i in 12:
		var x := -2000.0 + i * 340.0 + _rng.randf_range(-60, 60)
		if absf(x) < 520.0:
			continue
		var h := _rng.randf_range(260, 420)
		var trunk := Polygon2D.new()
		trunk.polygon = PackedVector2Array([Vector2(x - 14, 40), Vector2(x - 8, -h), Vector2(x + 8, -h), Vector2(x + 14, 40)])
		trunk.color = col
		px.add_child(trunk)
		for k in 3:
			var cy := -h + k * 70.0
			var r := 85.0 - k * 8.0 + _rng.randf_range(-12, 12)
			var crown := Polygon2D.new()
			var pts := PackedVector2Array()
			for a in 14:
				var ang := TAU * a / 14.0
				var rr := r * _rng.randf_range(0.75, 1.0)
				pts.append(Vector2(x + cos(ang) * rr, cy + sin(ang) * rr * 0.55))
			crown.polygon = pts
			crown.color = col.lightened(0.05 * k)
			px.add_child(crown)


func _build_ground() -> void:
	var body := StaticBody2D.new()
	body.collision_layer = Fighter.LAYER_WORLD
	add_child(body)
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(HALF_WIDTH * 2.0 + 800.0, 400)
	shape.shape = rect
	shape.position = Vector2(0, 200)
	body.add_child(shape)
	_painter(self, func(n: Node2D) -> void:
		var w := HALF_WIDTH + 700.0
		n.draw_rect(Rect2(-w, 0, w * 2, 500), Color(0.18, 0.13, 0.13))
		n.draw_rect(Rect2(-w, 0, w * 2, 14), Color(0.55, 0.38, 0.30))
		n.draw_rect(Rect2(-w, 14, w * 2, 6), Color(0.30, 0.20, 0.18))
		var r := RandomNumberGenerator.new()
		r.seed = 3
		var x := -w
		var row := 0
		while x < w:
			var bw := r.randf_range(110, 190)
			n.draw_rect(Rect2(x + 3, 24, bw - 6, 60), Color(0.24, 0.17, 0.16))
			n.draw_rect(Rect2(x + 3 + bw * 0.5, 90, bw - 6, 60), Color(0.21, 0.15, 0.14))
			x += bw
			row += 1
	)


func _build_platform(x: float, y: float, w: float) -> void:
	var body := StaticBody2D.new()
	body.collision_layer = Fighter.LAYER_PLATFORM
	body.position = Vector2(x, y)
	add_child(body)
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(w, 20)
	shape.shape = rect
	shape.position = Vector2(0, 10)
	shape.one_way_collision = true
	body.add_child(shape)
	_painter(body, func(n: Node2D) -> void:
		# cordas que seguram a plataforma
		n.draw_line(Vector2(-w * 0.4, 0), Vector2(-w * 0.4 - 30, -900), Color(0.25, 0.2, 0.18), 3)
		n.draw_line(Vector2(w * 0.4, 0), Vector2(w * 0.4 + 30, -900), Color(0.25, 0.2, 0.18), 3)
		var pts := PackedVector2Array([Vector2(-w / 2, 0), Vector2(w / 2, 0), Vector2(w / 2 - 18, 26), Vector2(w / 2 - 50, 44), Vector2(-w / 2 + 50, 44), Vector2(-w / 2 + 18, 26)])
		n.draw_colored_polygon(pts, Color(0.30, 0.22, 0.20))
		n.draw_rect(Rect2(-w / 2, -6, w, 12), Color(0.62, 0.45, 0.33))
		n.draw_rect(Rect2(-w / 2, 4, w, 3), Color(0.20, 0.14, 0.12))
		var k := -w / 2 + 30
		while k < w / 2 - 20:
			n.draw_line(Vector2(k, -6), Vector2(k, 6), Color(0.45, 0.32, 0.24), 2)
			k += 46
	)


func _build_walls() -> void:
	for side in [-1.0, 1.0]:
		var body := StaticBody2D.new()
		body.collision_layer = Fighter.LAYER_WORLD
		body.position = Vector2(side * (HALF_WIDTH + 50.0), -1000)
		add_child(body)
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(100, 3000)
		shape.shape = rect
		body.add_child(shape)


func _build_leaves() -> void:
	var p := CPUParticles2D.new()
	p.position = Vector2(0, -900)
	p.amount = 26
	p.lifetime = 9.0
	p.preprocess = 9.0
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = Vector2(1400, 10)
	p.direction = Vector2(-0.3, 1)
	p.spread = 25
	p.initial_velocity_min = 40
	p.initial_velocity_max = 90
	p.gravity = Vector2(-20, 30)
	p.angular_velocity_min = -120
	p.angular_velocity_max = 120
	p.scale_amount_min = 4
	p.scale_amount_max = 7
	p.color = Color(0.95, 0.55, 0.35, 0.8)
	p.z_index = 5
	add_child(p)
