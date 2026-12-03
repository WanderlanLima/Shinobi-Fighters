extends CanvasLayer
## Controle de tela multitoque: joystick flutuante à esquerda e botões à direita.
## Aciona as mesmas ações do teclado (p1_*), então o lutador não sabe a diferença.

const STICK_RADIUS := 92.0
const DEAD := 0.32

var fighter: Fighter
var font: Font
var canvas: Control
var buttons := []
var touches := {} # índice do dedo -> "stick" ou nome do botão
var stick_index := -1
var stick_base := Vector2.ZERO
var stick_knob := Vector2.ZERO
var stick_dirs := {"p1_left": false, "p1_right": false, "p1_up": false, "p1_down": false}


func setup(f: Fighter) -> void:
	fighter = f
	layer = 20
	font = load("res://assets/fonts/barlow_condensed.ttf")
	canvas = Control.new()
	canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(canvas)
	canvas.draw.connect(_draw_controls)
	# [ação, rótulo, deslocamento a partir do canto inferior direito, raio, cor]
	buttons = [
		{"action": "p1_light", "label": "SOCO", "off": Vector2(330, 90), "r": 58.0, "color": Color(1.0, 0.75, 0.3)},
		{"action": "p1_heavy", "label": "FORTE", "off": Vector2(200, 110), "r": 58.0, "color": Color(1.0, 0.4, 0.3)},
		{"action": "p1_jump", "label": "PULO", "off": Vector2(80, 170), "r": 52.0, "color": Color(0.5, 1.0, 0.6)},
		{"action": "p1_guard", "label": "DEFESA", "off": Vector2(360, 215), "r": 46.0, "color": Color(0.6, 0.8, 1.0)},
		{"action": "p1_special", "label": "ESPECIAL", "off": Vector2(240, 240), "r": 52.0, "color": Color(0.35, 0.75, 1.0)},
		{"action": "p1_ult", "label": "ULTIMATE", "off": Vector2(110, 300), "r": 50.0, "color": Color(1.0, 0.3, 0.9)},
		{"action": "p1_charge", "label": "CHAKRA", "off": Vector2(470, 110), "r": 40.0, "color": Color(0.4, 0.9, 1.0)},
	]


func _button_pos(b: Dictionary) -> Vector2:
	var s := canvas.size
	return Vector2(s.x, s.y) - Vector2(b["off"])


func _default_stick() -> Vector2:
	return Vector2(170, canvas.size.y - 160)


func _in_stick_zone(p: Vector2) -> bool:
	return p.x < canvas.size.x - 540.0 and p.y > canvas.size.y * 0.3


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			_touch_down(t.index, t.position)
		else:
			_touch_up(t.index)
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if touches.get(d.index, "") == "stick":
			_update_stick(d.position)


func _touch_down(index: int, pos: Vector2) -> void:
	for b in buttons:
		if pos.distance_to(_button_pos(b)) <= float(b["r"]) * 1.2:
			touches[index] = b["action"]
			Input.action_press(b["action"])
			canvas.queue_redraw()
			get_viewport().set_input_as_handled()
			return
	if _in_stick_zone(pos) and stick_index == -1:
		stick_index = index
		touches[index] = "stick"
		stick_base = pos
		_update_stick(pos)
		get_viewport().set_input_as_handled()


func _touch_up(index: int) -> void:
	if not touches.has(index):
		return
	var what: String = touches[index]
	touches.erase(index)
	if what == "stick":
		stick_index = -1
		stick_knob = Vector2.ZERO
		_set_dirs(Vector2.ZERO)
	else:
		# só solta se nenhum outro dedo segura o mesmo botão
		if not touches.values().has(what):
			Input.action_release(what)
	canvas.queue_redraw()


func _update_stick(pos: Vector2) -> void:
	var v := pos - stick_base
	if v.length() > STICK_RADIUS:
		# a base acompanha o dedo, como em jogos de luta mobile
		stick_base = pos - v.normalized() * STICK_RADIUS
		v = pos - stick_base
	stick_knob = v
	_set_dirs(v / STICK_RADIUS)
	canvas.queue_redraw()


func _set_dirs(v: Vector2) -> void:
	var want := {
		"p1_left": v.x < -DEAD,
		"p1_right": v.x > DEAD,
		"p1_up": v.y < -0.62,
		"p1_down": v.y > 0.55,
	}
	for a in want:
		if want[a] != stick_dirs[a]:
			stick_dirs[a] = want[a]
			if want[a]:
				Input.action_press(a)
			else:
				Input.action_release(a)


func _process(_delta: float) -> void:
	canvas.queue_redraw()


func _exit_tree() -> void:
	for b in buttons:
		Input.action_release(b["action"])
	for a in stick_dirs:
		Input.action_release(a)


func _draw_controls() -> void:
	# joystick
	var base := stick_base if stick_index != -1 else _default_stick()
	canvas.draw_circle(base, STICK_RADIUS + 10, Color(0, 0, 0, 0.25))
	canvas.draw_arc(base, STICK_RADIUS + 10, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	for i in 4:
		var ang := i * PI * 0.5
		var tip := base + Vector2(cos(ang), sin(ang)) * (STICK_RADIUS - 8)
		canvas.draw_circle(tip, 5, Color(1, 1, 1, 0.3))
	canvas.draw_circle(base + stick_knob, 42, Color(1, 1, 1, 0.45 if stick_index != -1 else 0.28))
	canvas.draw_arc(base + stick_knob, 42, 0, TAU, 32, Color(1, 1, 1, 0.7), 2.0, true)

	var meter := fighter.meter if fighter else 0.0
	var t := Time.get_ticks_msec() / 1000.0
	for b in buttons:
		var p := _button_pos(b)
		var r: float = b["r"]
		var col: Color = b["color"]
		var down := touches.values().has(b["action"]) or Input.is_action_pressed(b["action"])
		var is_ready := true
		if b["action"] == "p1_special":
			is_ready = meter >= Fighter.METER_BAR or fighter.infinite_meter
		elif b["action"] == "p1_ult":
			is_ready = meter >= Fighter.METER_MAX or fighter.infinite_meter
		var alpha := 0.62 if down else (0.38 if is_ready else 0.18)
		canvas.draw_circle(p, r, Color(col.r * 0.35, col.g * 0.35, col.b * 0.35, alpha))
		canvas.draw_arc(p, r, 0, TAU, 40, Color(col.r, col.g, col.b, 0.9 if is_ready else 0.4), 3.0, true)
		if b["action"] == "p1_ult":
			var fill := clampf(meter / Fighter.METER_MAX, 0.0, 1.0)
			canvas.draw_arc(p, r + 7, -PI / 2, -PI / 2 + TAU * fill, 40, Color(1, 0.4, 0.95, 0.9), 5.0, true)
			if is_ready:
				canvas.draw_arc(p, r + 14 + 4 * sin(t * 6.0), 0, TAU, 40, Color(1, 0.5, 1, 0.5), 2.0, true)
		elif b["action"] == "p1_special" and is_ready:
			canvas.draw_arc(p, r + 6 + 3 * sin(t * 6.0), 0, TAU, 40, Color(0.5, 0.85, 1, 0.5), 2.0, true)
		var label: String = b["label"]
		var fs := 22 if r > 50.0 else 18
		var ts := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		canvas.draw_string_outline(font, p + Vector2(-ts.x / 2, fs * 0.35), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.8))
		canvas.draw_string(font, p + Vector2(-ts.x / 2, fs * 0.35), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.95 if is_ready else 0.5))
