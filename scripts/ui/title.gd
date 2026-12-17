extends Control
## Tela inicial.

var font: Font
var diff_button: Button
var touch_button: Button


func _ready() -> void:
	font = load("res://assets/fonts/barlow_condensed.ttf")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	size = get_viewport_rect().size
	get_viewport().size_changed.connect(func() -> void: size = get_viewport_rect().size)
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.05, 0.12)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	# os dois ninjas lado a lado, como na capa de um jogo de luta
	var ids: Array = Game.FIGHTER_IDS.slice(0, 2)
	for i in ids.size():
		var art := TextureRect.new()
		art.texture = FighterDB.texture(ids[i], "full")
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.size = Vector2(size.x * 0.42, size.y * 1.05)
		art.position = Vector2(-size.x * 0.04 + i * size.x * 0.25, size.y * 0.0)
		art.modulate = Color(1, 1, 1, 0.95 - i * 0.25)
		art.flip_h = i == 1
		add_child(art)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.02, 0.06, 0.35)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)

	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	col.add_theme_constant_override("separation", 12)
	add_child(col)

	var title := Label.new()
	title.text = "SHINOBI\nFIGHTERS"
	title.add_theme_font_override("font", font)
	title.add_theme_font_size_override("font_size", 92)
	title.add_theme_color_override("font_color", Color(1, 0.82, 0.25))
	title.add_theme_color_override("font_outline_color", Color(0.3, 0.05, 0.0))
	title.add_theme_constant_override("outline_size", 18)
	title.add_theme_constant_override("line_spacing", -26)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)

	_button(col, "LUTAR  (vs CPU)", func() -> void:
		Game.mode = Game.Mode.VERSUS_CPU
		Game.goto("res://scenes/select.tscn"))
	_button(col, "TREINO", func() -> void:
		Game.mode = Game.Mode.TRAINING
		Game.goto("res://scenes/select.tscn"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	col.add_child(row)
	var moves := _button(row, "GOLPES", func() -> void: _open_moves())
	moves.custom_minimum_size = Vector2(170, 56)
	var imp := _button(row, "IMPORTAR PERSONAGEM", func() -> void: Game.goto("res://scenes/import.tscn"))
	imp.custom_minimum_size = Vector2(260, 56)
	diff_button = _button(col, "", func() -> void:
		Game.difficulty = (Game.difficulty + 1) % 3
		_refresh())
	touch_button = _button(col, "", func() -> void:
		Game.touch_controls = [1, 0, -1][Game.touch_controls + 1]
		_refresh())
	var help := Label.new()
	help.text = "Teclado: WASD andar · Espaço pular · J ataque · K/L jutsus · I ougi · U substituição"
	help.add_theme_font_override("font", font)
	help.add_theme_font_size_override("font_size", 18)
	help.add_theme_color_override("font_color", Color(1, 1, 1, 0.75))
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.custom_minimum_size = Vector2(440, 0)
	col.add_child(help)
	_refresh()
	await get_tree().process_frame
	col.position = Vector2(size.x - col.size.x - 60, (size.y - col.size.y) * 0.5)
	Sfx.play_music("title")
	var updater := Updater.new()
	add_child(updater)
	var ver := Label.new()
	ver.text = "v" + updater.local_version
	ver.add_theme_font_override("font", font)
	ver.add_theme_font_size_override("font_size", 18)
	ver.add_theme_color_override("font_color", Color(1, 1, 1, 0.5))
	ver.position = Vector2(14, size.y - 32)
	add_child(ver)
	updater.update_available.connect(func(version: String, url: String) -> void:
		var b := _button(col, "Nova versão v%s — Baixar" % version, func() -> void: OS.shell_open(url))
		b.add_theme_color_override("font_color", Color(0.4, 1.0, 0.5))
		col.move_child(b, 1)
		col.position.y = (size.y - col.get_combined_minimum_size().y) * 0.5)
	updater.check()


func _button(parent: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(440, 56)
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", 30)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _refresh() -> void:
	diff_button.text = "Dificuldade: " + Game.DIFFICULTY_NAMES[Game.difficulty]
	var t := {-1: "Automático", 0: "Desligado", 1: "Ligado"}
	touch_button.text = "Controle na tela: " + t[Game.touch_controls]


func _open_moves() -> void:
	get_tree().root.set_meta("movelist_back", "res://scenes/title.tscn")
	Game.goto("res://scenes/movelist.tscn")
