class_name FX
extends Node2D
## Efeitos de impacto e partículas gerados em código (sem arquivos extras):
## faíscas de golpe, anel de choque, poeira, defesa, chakra, rastro de corrida.

var glow_tex: Texture2D
var dot_tex: Texture2D
var ring_tex: Texture2D
var add_mat: CanvasItemMaterial


func _ready() -> void:
	add_mat = CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	glow_tex = _radial(128, [Color(1, 1, 1, 1), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0)], [0.0, 0.25, 1.0])
	dot_tex = _radial(32, [Color(1, 1, 1, 1), Color(1, 1, 1, 0)], [0.0, 1.0])
	ring_tex = _radial(256, [Color(1, 1, 1, 0), Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 0)], [0.0, 0.72, 0.86, 1.0])


func _radial(size: int, colors: Array, offsets: Array) -> GradientTexture2D:
	var g := Gradient.new()
	g.colors = PackedColorArray(colors)
	g.offsets = PackedFloat32Array(offsets)
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = size
	t.height = size
	return t


func _burst(pos: Vector2, amount: int, color: Color, speed: float, life: float, spread := 180.0, dir := Vector2.RIGHT, grav := Vector2.ZERO, size := 1.0, additive := true) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.position = pos
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = life
	p.texture = dot_tex
	p.direction = dir
	p.spread = spread
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.gravity = grav
	p.damping_min = speed * 0.8
	p.damping_max = speed * 1.6
	p.scale_amount_min = 0.4 * size
	p.scale_amount_max = 1.1 * size
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([color, Color(color.r, color.g, color.b, 0.0)])
	p.color_ramp = ramp
	if additive:
		p.material = add_mat
	add_child(p)
	p.emitting = true
	get_tree().create_timer(life + 0.2, false).timeout.connect(p.queue_free)
	return p


func _sprite(pos: Vector2, tex: Texture2D, color: Color, from_scale: float, to_scale: float, time: float, additive := true) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = tex
	s.position = pos
	s.modulate = color
	s.scale = Vector2.ONE * from_scale
	if additive:
		s.material = add_mat
	add_child(s)
	var tw := s.create_tween().set_parallel(true)
	tw.tween_property(s, "scale", Vector2.ONE * to_scale, time).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(s, "modulate:a", 0.0, time)
	tw.chain().tween_callback(s.queue_free)
	return s


## Ponto de impacto de um golpe.
func hit(pos: Vector2, color: Color, strength: float, dir: int) -> void:
	_sprite(pos, glow_tex, Color(1, 1, 1, 0.95), 0.3, 1.3 * strength, 0.18)
	_sprite(pos, glow_tex, color, 0.5, 2.0 * strength, 0.3)
	_sprite(pos, ring_tex, color.lightened(0.3), 0.15, 0.9 * strength, 0.28)
	_burst(pos, int(14 * strength) + 6, color.lightened(0.4), 900.0 * strength, 0.35, 70.0, Vector2(dir, -0.2), Vector2(0, 900), 1.0)
	_burst(pos, 10, Color(1, 0.95, 0.7), 500.0, 0.25, 180.0, Vector2.RIGHT, Vector2.ZERO, 0.7)
	# traço diagonal de corte
	var slash := Line2D.new()
	slash.width = 10.0 * strength
	slash.default_color = Color(1, 1, 1, 0.9)
	slash.material = add_mat
	var ang := randf_range(-0.9, 0.9)
	var v := Vector2(cos(ang), sin(ang)) * 90.0 * strength
	slash.points = PackedVector2Array([pos - v, pos + v])
	var wc := Curve.new()
	wc.add_point(Vector2(0, 0))
	wc.add_point(Vector2(0.5, 1))
	wc.add_point(Vector2(1, 0))
	slash.width_curve = wc
	add_child(slash)
	var tw := slash.create_tween()
	tw.tween_property(slash, "modulate:a", 0.0, 0.16)
	tw.tween_callback(slash.queue_free)


func block(pos: Vector2, dir: int) -> void:
	_sprite(pos, ring_tex, Color(0.4, 0.75, 1.0, 1.0), 0.2, 0.8, 0.22)
	_sprite(pos, glow_tex, Color(0.3, 0.6, 1.0, 0.8), 0.3, 1.0, 0.2)
	_burst(pos, 12, Color(0.6, 0.85, 1.0), 600.0, 0.25, 50.0, Vector2(-dir, -0.3), Vector2(0, 600), 0.8)


func dust(pos: Vector2, dir: int) -> void:
	_burst(pos + Vector2(0, -6), 10, Color(0.85, 0.8, 0.7, 0.55), 260.0, 0.5, 30.0, Vector2(-dir, -0.25), Vector2(0, -40), 2.6, false)


func ring(pos: Vector2, color: Color, size: float) -> void:
	_sprite(pos, ring_tex, color, 0.1, size, 0.3)


func chakra_spark(f: Node2D, color: Color) -> void:
	var pos := f.global_position + Vector2(randf_range(-45, 45), randf_range(-30, 0))
	_burst(pos, 3, color, 120.0, 0.7, 25.0, Vector2.UP, Vector2(0, -260), 1.2)


func afterimage(f: Fighter, color: Color) -> void:
	var spr := f.sprite
	var tex := spr.sprite_frames.get_frame_texture(spr.animation, spr.frame)
	if tex == null:
		return
	var s := Sprite2D.new()
	s.texture = tex
	s.centered = false
	s.offset = spr.offset
	s.global_position = spr.global_position
	s.scale = Vector2(spr.scale.x * f.visual.scale.x, spr.scale.y)
	s.modulate = Color(color.r, color.g, color.b, 0.55)
	s.material = add_mat
	add_child(s)
	var tw := s.create_tween()
	tw.tween_property(s, "modulate:a", 0.0, 0.25)
	tw.tween_callback(s.queue_free)


## Clarão de chakra quando um especial começa.
func special_flash(f: Fighter, color: Color) -> void:
	var pos := f.global_position + Vector2(0, -110)
	_sprite(pos, glow_tex, color, 0.5, 3.5, 0.45)
	_sprite(pos, ring_tex, Color(1, 1, 1, 0.9), 0.2, 2.2, 0.35)
	_burst(pos, 26, color.lightened(0.5), 700.0, 0.5, 180.0, Vector2.UP, Vector2.ZERO, 1.2)


## Tronco da substituição + fumaça.
func substitution(pos: Vector2, dir: int) -> void:
	_burst(pos + Vector2(0, -90), 22, Color(0.92, 0.92, 0.95, 0.85), 260.0, 0.7, 180.0, Vector2.UP, Vector2(0, -60), 4.0, false)
	var log := Node2D.new()
	log.position = pos + Vector2(0, -60)
	add_child(log)
	log.draw.connect(func() -> void:
		log.draw_rect(Rect2(-18, -55, 36, 110), Color(0.52, 0.34, 0.20))
		log.draw_rect(Rect2(-18, -55, 8, 110), Color(0.42, 0.27, 0.16))
		log.draw_set_transform(Vector2(0, -55), 0.0, Vector2(1, 0.35))
		log.draw_circle(Vector2.ZERO, 18, Color(0.78, 0.6, 0.4))
		log.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		log.draw_line(Vector2(-10, -10), Vector2(10, 5), Color(0.3, 0.2, 0.1), 3))
	log.queue_redraw()
	var tw := log.create_tween().set_parallel(true)
	tw.tween_property(log, "position:y", log.position.y + 50.0, 0.5).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tw.tween_property(log, "rotation", 1.4 * dir, 0.5)
	tw.chain().tween_interval(0.4)
	tw.chain().tween_property(log, "modulate:a", 0.0, 0.3)
	tw.chain().tween_callback(log.queue_free)


func ko_burst(pos: Vector2) -> void:
	_sprite(pos, glow_tex, Color(1, 1, 1, 1), 1.0, 9.0, 0.7)
	_sprite(pos, ring_tex, Color(1, 0.9, 0.6, 1), 0.3, 5.0, 0.6)
	_burst(pos, 50, Color(1, 0.85, 0.5), 1400.0, 0.8, 180.0, Vector2.UP, Vector2(0, 800), 1.6)
