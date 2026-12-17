extends CanvasLayer
## HUD estilo KOF: retrato, barra de vida com rastro de dano, barra de chakra em 3 níveis,
## timer, vitórias por round, contador de combo e nome do golpe.

const FONT_PATH := "res://assets/fonts/barlow_condensed.ttf"

var fighters: Array = []
var battle: Node
var font: Font
var canvas: Control
var trail := [1.0, 1.0]
var wins := [0, 0]
var combo_labels: Array[Label] = []
var move_labels: Array[Label] = []
var toast_label: Label
var portraits: Array[TextureRect] = []


func setup(f: Array, b: Node) -> void:
	fighters = f
	battle = b
	layer = 10
	font = load(FONT_PATH)
	canvas = Control.new()
	canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(canvas)
	canvas.draw.connect(_draw_hud)
	for i in 2:
		var p := TextureRect.new()
		p.texture = FighterDB.texture(fighters[i].id, "portrait")
		p.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		p.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		p.size = Vector2(74, 74)
		p.clip_contents = true
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.flip_h = i == 1
		p.texture_filter = FighterDB.filter_for(fighters[i].id)
		canvas.add_child(p)
		portraits.append(p)
		var cl := _label(46, Color(1, 0.85, 0.3))
		cl.modulate.a = 0.0
		combo_labels.append(cl)
		var ml := _label(26, Color(1, 1, 1))
		ml.modulate.a = 0.0
		move_labels.append(ml)
	toast_label = _label(24, Color(1, 0.8, 0.6))
	toast_label.modulate.a = 0.0


func _label(size: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	l.add_theme_constant_override("outline_size", 8)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(l)
	return l


func _process(delta: float) -> void:
	if fighters.is_empty():
		return
	var w := canvas.size.x
	for i in 2:
		var f: Fighter = fighters[i]
		var ratio := f.hp / f.max_hp
		if trail[i] > ratio:
			trail[i] = maxf(ratio, trail[i] - delta * (0.35 if f.combo_taken == 0 else 0.0))
		else:
			trail[i] = ratio
		portraits[i].position = Vector2(14 if i == 0 else w - 88, 12)
	canvas.queue_redraw()


func _draw_hud() -> void:
	if fighters.is_empty():
		return
	var w := canvas.size.x
	var bar_w := minf(w * 0.36, 470.0)
	var top := 18.0
	for i in 2:
		var f: Fighter = fighters[i]
		var left := i == 0
		var x0 := 96.0 if left else w - 96.0 - bar_w
		# moldura do retrato
		var px := 12.0 if left else w - 90.0
		canvas.draw_rect(Rect2(px, 10, 78, 78), Color(0, 0, 0, 0.6))
		canvas.draw_rect(Rect2(px, 10, 78, 78), Color(1, 0.85, 0.4), false, 2.0)
		# vida
		var ratio := f.hp / f.max_hp
		canvas.draw_rect(Rect2(x0 - 3, top - 3, bar_w + 6, 30), Color(0, 0, 0, 0.75))
		canvas.draw_rect(Rect2(x0, top, bar_w, 24), Color(0.25, 0.05, 0.08))
		var tr: float = trail[i]
		var col_trail := Color(1, 0.9, 0.9)
		var col := Color(1, 0.85, 0.15).lerp(Color(0.95, 0.2, 0.1), clampf(1.0 - ratio * 1.6, 0.0, 1.0))
		if left:
			canvas.draw_rect(Rect2(x0 + bar_w * (1.0 - tr), top, bar_w * tr, 24), col_trail)
			canvas.draw_rect(Rect2(x0 + bar_w * (1.0 - ratio), top, bar_w * ratio, 24), col)
		else:
			canvas.draw_rect(Rect2(x0, top, bar_w * tr, 24), col_trail)
			canvas.draw_rect(Rect2(x0, top, bar_w * ratio, 24), col)
		canvas.draw_rect(Rect2(x0, top, bar_w, 7), Color(1, 1, 1, 0.22))
		# nome
		var nm := String(f.data.get("name", f.id)).to_upper()
		var nx := x0 if left else x0 + bar_w - font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
		canvas.draw_string_outline(font, Vector2(nx, top + 50), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 6, Color.BLACK)
		canvas.draw_string(font, Vector2(nx, top + 50), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)
		# vitórias
		for k in Game.rounds_to_win:
			var cx := (x0 + bar_w - 14.0 - k * 22.0) if left else (x0 + 14.0 + k * 22.0)
			var won: bool = wins[i] > k
			canvas.draw_circle(Vector2(cx, top + 42), 8, Color(0, 0, 0, 0.7))
			canvas.draw_circle(Vector2(cx, top + 42), 6, Color(1, 0.8, 0.2) if won else Color(0.3, 0.3, 0.35))
		# chakra (3 barras)
		var mw := bar_w * 0.62
		var mx := x0 if left else x0 + bar_w - mw
		var my := top + 62.0
		var nseg := int(Fighter.METER_MAX / Fighter.METER_BAR)
		var seg := mw / float(nseg)
		var level := int(f.meter / Fighter.METER_BAR)
		var t := Time.get_ticks_msec() / 1000.0
		for s in nseg:
			var sx := mx + s * seg if left else mx + mw - (s + 1) * seg
			canvas.draw_rect(Rect2(sx + 1, my, seg - 2, 12), Color(0, 0, 0, 0.7))
			var fill := clampf((f.meter - s * Fighter.METER_BAR) / Fighter.METER_BAR, 0.0, 1.0)
			if fill > 0.0:
				var c := Color(0.25, 0.65, 1.0)
				if fill >= 1.0:
					c = Color(0.35, 0.8, 1.0).lerp(Color(1, 1, 1), 0.25 + 0.25 * sin(t * 8.0))
				var fw := (seg - 4) * fill
				var fx0 := sx + 2 if left else sx + seg - 2 - fw
				canvas.draw_rect(Rect2(fx0, my + 2, fw, 8), c)
		var lvl_txt := "OUGI!" if level >= nseg else "%d/%d" % [level, nseg]
		var lx := mx + mw + 8 if left else mx - 8 - font.get_string_size(lvl_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
		var lcol := Color(1, 0.4, 0.9) if level >= nseg else Color(0.6, 0.85, 1.0)
		canvas.draw_string_outline(font, Vector2(lx, my + 14), lvl_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 5, Color.BLACK)
		canvas.draw_string(font, Vector2(lx, my + 14), lvl_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, lcol)
	# timer
	var cx2 := w * 0.5
	canvas.draw_rect(Rect2(cx2 - 38, 8, 76, 58), Color(0, 0, 0, 0.75))
	canvas.draw_rect(Rect2(cx2 - 38, 8, 76, 58), Color(1, 0.85, 0.4), false, 2.0)
	var secs := "--" if Game.mode == Game.Mode.TRAINING else str(int(ceil(float(battle.get("time_left")))))
	var ts := font.get_string_size(secs, HORIZONTAL_ALIGNMENT_LEFT, -1, 46)
	canvas.draw_string(font, Vector2(cx2 - ts.x / 2.0, 54), secs, HORIZONTAL_ALIGNMENT_LEFT, -1, 46, Color.WHITE)


func update_wins(w: Array) -> void:
	wins = w.duplicate()


func show_combo(index: int, hits: int) -> void:
	if hits < 2:
		return
	var l := combo_labels[index]
	l.text = "%d HITS" % hits
	var w := canvas.size.x
	l.position = Vector2(30 if index == 0 else w - 230, 210)
	l.scale = Vector2(1.35, 1.35)
	l.modulate.a = 1.0
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector2.ONE, 0.12)
	tw.tween_interval(0.9)
	tw.tween_property(l, "modulate:a", 0.0, 0.3)


func show_move_name(index: int, text: String) -> void:
	var l := move_labels[index]
	l.text = text
	var w := canvas.size.x
	l.position = Vector2(30 if index == 0 else w - 30 - l.get_minimum_size().x, 160)
	l.modulate.a = 1.0
	var tw := l.create_tween()
	tw.tween_interval(1.0)
	tw.tween_property(l, "modulate:a", 0.0, 0.4)


func toast(text: String) -> void:
	toast_label.text = text
	toast_label.position = Vector2(canvas.size.x * 0.5 - toast_label.get_minimum_size().x * 0.5, 110)
	toast_label.modulate.a = 1.0
	var tw := toast_label.create_tween()
	tw.tween_interval(0.8)
	tw.tween_property(toast_label, "modulate:a", 0.0, 0.3)
