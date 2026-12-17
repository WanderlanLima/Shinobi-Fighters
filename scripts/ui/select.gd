extends Control
## Seleção de personagem: duas abas (VOCÊ / CPU) dizem quem está sendo escolhido; o card
## tocado vai para a aba ativa. Depois de escolher o seu ninja, a tela passa sozinha para a CPU.

const COLOR_P1 := Color(1.0, 0.6, 0.15)
const COLOR_CPU := Color(0.45, 0.65, 1.0)

var font: Font
var cards := {}
var picking := 0 # 0 = jogador, 1 = CPU
var info: Label
var tabs: Array[Button] = []
var row: HBoxContainer


func _ready() -> void:
	font = load("res://assets/fonts/barlow_condensed.ttf")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	size = get_viewport_rect().size
	get_viewport().size_changed.connect(func() -> void:
		size = get_viewport_rect().size
		_layout())
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.05, 0.1)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# abas: quem está sendo escolhido
	for i in 2:
		var t := Button.new()
		t.toggle_mode = true
		t.focus_mode = Control.FOCUS_NONE
		t.add_theme_font_override("font", font)
		t.add_theme_font_size_override("font_size", 30)
		t.custom_minimum_size = Vector2(380, 62)
		var idx := i
		t.pressed.connect(func() -> void:
			picking = idx
			_refresh())
		add_child(t)
		tabs.append(t)

	row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	add_child(row)
	for fid in Game.FIGHTER_IDS:
		var card := _card(fid)
		row.add_child(card)
		cards[fid] = card

	info = Label.new()
	info.add_theme_font_override("font", font)
	info.add_theme_font_size_override("font_size", 22)
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(info)

	var bar := HBoxContainer.new()
	bar.name = "Bar"
	bar.add_theme_constant_override("separation", 20)
	add_child(bar)
	bar.add_child(_button("VOLTAR", func() -> void: Game.goto("res://scenes/title.tscn")))
	bar.add_child(_button("CPU ALEATÓRIA", func() -> void:
		var ids: Array = Game.FIGHTER_IDS.duplicate()
		ids.erase(Game.p1_id)
		Game.p2_id = ids[randi() % ids.size()] if not ids.is_empty() else Game.p1_id
		picking = 1
		_refresh()))
	bar.add_child(_button("GOLPES", func() -> void:
		get_tree().root.set_meta("movelist_back", "res://scenes/select.tscn")
		Game.goto("res://scenes/movelist.tscn")))
	bar.add_child(_button("LUTAR!", func() -> void: Game.goto("res://scenes/battle.tscn")))
	_refresh()
	await get_tree().process_frame
	_layout()


func _layout() -> void:
	if row == null:
		return
	var n := maxi(1, cards.size())
	var cw := clampf((size.x - 60.0 - 22.0 * (n - 1)) / n, 180.0, 320.0)
	var ch := clampf(size.y - 300.0, 260.0, 430.0)
	for fid in cards:
		var c: Control = cards[fid]
		c.custom_minimum_size = Vector2(cw, ch)
		var art: Control = c.find_child("Art", true, false)
		art.custom_minimum_size = Vector2(cw - 12, ch - 90)
	row.size = Vector2.ZERO
	await get_tree().process_frame
	var tab_w := tabs[0].size.x * 2 + 16
	tabs[0].position = Vector2((size.x - tab_w) * 0.5, 12)
	tabs[1].position = tabs[0].position + Vector2(tabs[0].size.x + 16, 0)
	row.position = Vector2((size.x - row.size.x) * 0.5, 88)
	info.position = Vector2(0, row.position.y + row.size.y + 4)
	info.size = Vector2(size.x, 34)
	var bar: Control = get_node("Bar")
	bar.position = Vector2((size.x - bar.size.x) * 0.5, size.y - 70)


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(210, 58)
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", 26)
	b.pressed.connect(cb)
	return b


func _card(fid: String) -> Control:
	var d := FighterDB.data(fid)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(v)
	var art := TextureRect.new()
	art.name = "Art"
	art.texture = FighterDB.texture(fid, "full")
	art.texture_filter = FighterDB.filter_for(fid)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(art)
	var name_l := Label.new()
	name_l.text = String(d.get("name", fid)).to_upper()
	name_l.add_theme_font_override("font", font)
	name_l.add_theme_font_size_override("font_size", 26)
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_l.clip_text = true
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(name_l)
	var tag := Label.new()
	tag.name = "Tag"
	tag.add_theme_font_override("font", font)
	tag.add_theme_font_size_override("font_size", 22)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(tag)
	# Só o clique conta: no celular o toque já chega como clique (emulado), e no PC o clique
	# também gera um toque emulado. Tratar os dois escolhia o mesmo ninja para você e a CPU.
	panel.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_pick(fid))
	return panel


func _pick(fid: String) -> void:
	if picking == 0:
		Game.p1_id = fid
		picking = 1 # agora escolha o adversário
	else:
		Game.p2_id = fid
	_refresh()


func _refresh() -> void:
	var names := {}
	for fid in cards:
		names[fid] = String(FighterDB.data(fid).get("name", fid))
	tabs[0].text = "VOCÊ: " + String(names.get(Game.p1_id, Game.p1_id)).to_upper()
	tabs[1].text = "CPU: " + String(names.get(Game.p2_id, Game.p2_id)).to_upper()
	for i in 2:
		var active := picking == i
		tabs[i].button_pressed = active
		var col := COLOR_P1 if i == 0 else COLOR_CPU
		var sb := StyleBoxFlat.new()
		sb.bg_color = col.darkened(0.55) if active else Color(0.13, 0.12, 0.18)
		sb.border_color = col if active else Color(0.3, 0.3, 0.38)
		sb.set_border_width_all(3)
		sb.set_corner_radius_all(10)
		for st in ["normal", "pressed", "hover", "hover_pressed"]:
			tabs[i].add_theme_stylebox_override(st, sb)
		tabs[i].add_theme_color_override("font_color", Color.WHITE if active else Color(0.75, 0.75, 0.8))
		tabs[i].add_theme_color_override("font_pressed_color", Color.WHITE)
	for fid in cards:
		var is_p1: bool = Game.p1_id == fid
		var is_cpu: bool = Game.p2_id == fid
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.12, 0.1, 0.18)
		sb.border_color = COLOR_P1 if is_p1 else (COLOR_CPU if is_cpu else Color(0.28, 0.27, 0.36))
		sb.set_border_width_all(5 if (is_p1 or is_cpu) else 2)
		sb.set_corner_radius_all(10)
		if is_p1 and is_cpu:
			sb.shadow_color = COLOR_CPU
			sb.shadow_size = 6
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		sb.content_margin_top = 6
		sb.content_margin_bottom = 6
		cards[fid].add_theme_stylebox_override("panel", sb)
		var tag: Label = cards[fid].find_child("Tag", true, false)
		var parts: Array[String] = []
		if is_p1:
			parts.append("VOCÊ")
		if is_cpu:
			parts.append("CPU")
		tag.text = " + ".join(parts)
		tag.add_theme_color_override("font_color", COLOR_P1 if is_p1 else COLOR_CPU)
	var labels: Dictionary = FighterDB.data(Game.p1_id if picking == 0 else Game.p2_id).get("labels", {})
	info.text = ("Toque no card para escolher o SEU ninja" if picking == 0 else "Toque no card para escolher o ninja da CPU") + \
		"   ·   Jutsu 2: %s   ·   Ougi: %s" % [labels.get("special", "-"), labels.get("ultimate", "-")]
