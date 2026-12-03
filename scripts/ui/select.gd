extends Control
## Seleção de personagem: o jogador escolhe o seu ninja e o oponente (CPU).

var font: Font
var cards := {}
var picking := 0 # 0 = jogador, 1 = oponente
var info: Label
var fight_button: Button


func _ready() -> void:
	font = load("res://assets/fonts/barlow_condensed.ttf")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	size = get_viewport_rect().size
	get_viewport().size_changed.connect(func() -> void: size = get_viewport_rect().size)
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.05, 0.1)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var head := Label.new()
	head.text = "ESCOLHA SEU NINJA"
	head.add_theme_font_override("font", font)
	head.add_theme_font_size_override("font_size", 54)
	head.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.set_anchors_preset(Control.PRESET_TOP_WIDE)
	head.position.y = 14
	add_child(head)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 40)
	row.set_anchors_preset(Control.PRESET_CENTER)
	add_child(row)
	for fid in Game.FIGHTER_IDS:
		var card := _card(fid)
		row.add_child(card)
		cards[fid] = card

	info = Label.new()
	info.add_theme_font_override("font", font)
	info.add_theme_font_size_override("font_size", 24)
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	info.position.y = -110
	add_child(info)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 20)
	add_child(bar)
	var back := _button("VOLTAR", func() -> void: Game.goto("res://scenes/title.tscn"))
	bar.add_child(back)
	var swap := _button("OPONENTE", func() -> void:
		picking = 1 - picking
		_refresh())
	bar.add_child(swap)
	fight_button = _button("LUTAR!", func() -> void: Game.goto("res://scenes/battle.tscn"))
	bar.add_child(fight_button)
	_refresh()
	await get_tree().process_frame
	row.position = Vector2((size.x - row.size.x) * 0.5, 78)
	bar.position = Vector2((size.x - bar.size.x) * 0.5, size.y - 72)
	info.set_anchors_preset(Control.PRESET_TOP_LEFT)
	info.position = Vector2(0, row.position.y + row.size.y + 4)
	info.size = Vector2(size.x, 70)


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(220, 60)
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", 28)
	b.pressed.connect(cb)
	return b


func _card(fid: String) -> Control:
	var d := FighterDB.data(fid)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(330, 450)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.1, 0.18)
	sb.border_color = Color(String(d.get("color", "#ffffff")))
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(10)
	panel.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	panel.add_child(v)
	var art := TextureRect.new()
	art.texture = FighterDB.texture(fid, "full")
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.custom_minimum_size = Vector2(320, 340)
	v.add_child(art)
	var name_l := Label.new()
	name_l.text = String(d.get("name", fid)).to_upper()
	name_l.add_theme_font_override("font", font)
	name_l.add_theme_font_size_override("font_size", 36)
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(name_l)
	var tag := Label.new()
	tag.name = "Tag"
	tag.add_theme_font_override("font", font)
	tag.add_theme_font_size_override("font_size", 24)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(tag)
	panel.gui_input.connect(func(e: InputEvent) -> void:
		if (e is InputEventMouseButton and e.pressed) or (e is InputEventScreenTouch and e.pressed):
			_pick(fid))
	return panel


func _pick(fid: String) -> void:
	if picking == 0:
		Game.p1_id = fid
		picking = 1
	else:
		Game.p2_id = fid
		picking = 0
	_refresh()


func _refresh() -> void:
	for fid in cards:
		var tag: Label = cards[fid].find_child("Tag", true, false)
		var parts: Array[String] = []
		if Game.p1_id == fid:
			parts.append("JOGADOR")
		if Game.p2_id == fid:
			parts.append("CPU")
		tag.text = " / ".join(parts)
		tag.add_theme_color_override("font_color", Color(1, 0.8, 0.3) if Game.p1_id == fid else Color(0.6, 0.7, 1))
	var labels: Dictionary = FighterDB.data(Game.p1_id).get("labels", {})
	info.text = ("Toque no card para escolher o %s" % ("JOGADOR" if picking == 0 else "OPONENTE (CPU)")) + \
		"\nEspecial: %s  ·  Ultimate: %s" % [labels.get("special", "-"), labels.get("ultimate", "-")]
