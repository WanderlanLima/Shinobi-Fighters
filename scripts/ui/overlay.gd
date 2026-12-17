class_name Overlay
extends CanvasLayer
## Anúncios (ROUND / LUTEM / K.O.), cut-in de ultimate (vídeo + arte), pausa e resultado.

var battle: Node
var font: Font
var root: Control
var announce_label: Label
var pause_panel: Control
var pause_button: Button


func setup(b: Node) -> void:
	battle = b
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	font = load("res://assets/fonts/barlow_condensed.ttf")
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	announce_label = Label.new()
	announce_label.add_theme_font_override("font", font)
	announce_label.add_theme_font_size_override("font_size", 110)
	announce_label.add_theme_color_override("font_color", Color(1, 0.88, 0.3))
	announce_label.add_theme_color_override("font_outline_color", Color(0.25, 0.05, 0.0))
	announce_label.add_theme_constant_override("outline_size", 22)
	announce_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	announce_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	announce_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	announce_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	announce_label.modulate.a = 0.0
	root.add_child(announce_label)

	pause_button = Button.new()
	pause_button.text = "II"
	pause_button.add_theme_font_override("font", font)
	pause_button.add_theme_font_size_override("font_size", 26)
	pause_button.set_anchors_preset(Control.PRESET_CENTER_TOP)
	pause_button.position = Vector2(-28, 74)
	pause_button.size = Vector2(56, 44)
	pause_button.focus_mode = Control.FOCUS_NONE
	pause_button.pressed.connect(toggle_pause)
	root.add_child(pause_button)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		toggle_pause()


func announce(text: String, hold: float) -> void:
	announce_label.text = text
	announce_label.pivot_offset = root.size * 0.5
	announce_label.scale = Vector2(2.2, 2.2)
	announce_label.modulate.a = 0.0
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(announce_label, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(announce_label, "modulate:a", 1.0, 0.15)
	tw.chain().tween_interval(hold)
	tw.chain().tween_property(announce_label, "modulate:a", 0.0, 0.2)
	await tw.finished


## Cut-in da ultimate: vídeo MP4 convertido (.ogv) do jogo original e depois a arte em close.
func ultimate_cutin(f: Fighter) -> void:
	var size := root.size
	var stream := FighterDB.video(f.id)
	if stream != null:
		var bg := ColorRect.new()
		bg.color = Color.BLACK
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(bg)
		var vp := VideoStreamPlayer.new()
		vp.stream = stream
		vp.expand = true
		vp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var vh := size.y
		var vw := vh * 16.0 / 9.0
		vp.size = Vector2(vw, vh)
		vp.position = Vector2((size.x - vw) * 0.5, 0)
		root.add_child(vp)
		vp.play()
		var t := 0.0
		while vp.is_playing() and t < 2.0:
			await get_tree().process_frame
			t += get_process_delta_time()
		vp.queue_free()
		bg.queue_free()
		return

	# faixa diagonal com a arte em close
	var band := Control.new()
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(band)
	var stripe := ColorRect.new()
	var col := Color(String(f.data.get("color", "#ffaa33")))
	stripe.color = col.darkened(0.55)
	stripe.size = Vector2(size.x * 1.6, size.y * 0.42)
	stripe.position = Vector2(-size.x * 0.3, size.y * 0.29)
	stripe.rotation = -0.06
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_child(stripe)
	var line := ColorRect.new()
	line.color = col
	line.size = Vector2(size.x * 1.6, 8)
	line.position = stripe.position + Vector2(0, -4)
	line.rotation = -0.06
	band.add_child(line)
	var art := TextureRect.new()
	art.texture = FighterDB.texture(f.id, "closeup")
	art.texture_filter = FighterDB.filter_for(f.id)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	art.size = Vector2(size.y * 0.75 * 860.0 / 585.0, size.y * 0.75)
	art.flip_h = f.facing < 0
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var from_x := -art.size.x if f.facing > 0 else size.x
	var to_x := size.x * 0.06 if f.facing > 0 else size.x * 0.94 - art.size.x
	art.position = Vector2(from_x, size.y * 0.13)
	band.add_child(art)
	var title := Label.new()
	title.text = String(f.data.get("labels", {}).get("ultimate", "ULTIMATE"))
	title.add_theme_font_override("font", font)
	title.add_theme_font_size_override("font_size", 54)
	title.add_theme_color_override("font_color", Color.WHITE)
	title.add_theme_color_override("font_outline_color", col.darkened(0.7))
	title.add_theme_constant_override("outline_size", 14)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_child(title)
	var tsize := title.get_minimum_size()
	var ty := size.y * 0.6
	title.position = Vector2(size.x if f.facing > 0 else -tsize.x, ty)
	var tx := size.x - tsize.x - 40 if f.facing > 0 else 40.0
	Sfx.play(_voice(f), 0.0)
	band.modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(band, "modulate:a", 1.0, 0.12)
	tw.tween_property(art, "position:x", to_x, 0.3).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(title, "position:x", tx, 0.3).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.chain().tween_interval(0.75)
	tw.chain().tween_property(band, "modulate:a", 0.0, 0.18)
	await tw.finished
	band.queue_free()


func _voice(f: Fighter) -> AudioStream:
	var sounds: Dictionary = f.data.get("sounds", {})
	var keys := sounds.keys()
	keys.sort()
	for k in keys:
		if String(k).begins_with("yy_"):
			return FighterDB.sound(f.id, k)
	return null


func toggle_pause() -> void:
	if pause_panel != null:
		_close_pause()
		return
	get_tree().paused = true
	pause_panel = _menu_panel("PAUSA", [["Continuar", _close_pause], ["Reiniciar luta", battle.restart_match], ["Menu principal", battle.to_menu]])


func _close_pause() -> void:
	if pause_panel:
		pause_panel.queue_free()
		pause_panel = null
	get_tree().paused = false


func show_result(winner: int) -> void:
	pause_button.visible = false
	var title := "VITÓRIA!" if winner == 0 else "DERROTA"
	var panel := _menu_panel(title, [["Revanche", battle.restart_match], ["Trocar ninja", func() -> void: Game.goto("res://scenes/select.tscn")], ["Menu principal", battle.to_menu]])
	var f: Fighter = battle.get("fighters")[winner]
	var art := TextureRect.new()
	art.texture = FighterDB.texture(f.id, "full")
	art.texture_filter = FighterDB.filter_for(f.id)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# posição explícita: a arte ocupa a coluna esquerda inteira, sem sair da tela
	art.set_anchors_preset(Control.PRESET_TOP_LEFT)
	art.position = Vector2(root.size.x * 0.02, root.size.y * 0.06)
	art.size = Vector2(root.size.x * 0.4, root.size.y * 0.9)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(art)
	panel.move_child(art, 1)


func _menu_panel(title: String, items: Array) -> Control:
	var panel := Control.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(panel)
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.72)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)
	var t := Label.new()
	t.text = title
	t.add_theme_font_override("font", font)
	t.add_theme_font_size_override("font_size", 72)
	t.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	t.add_theme_color_override("font_outline_color", Color.BLACK)
	t.add_theme_constant_override("outline_size", 12)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	for it in items:
		var b := Button.new()
		b.text = it[0]
		b.custom_minimum_size = Vector2(320, 64)
		b.add_theme_font_override("font", font)
		b.add_theme_font_size_override("font_size", 32)
		b.pressed.connect(it[1])
		box.add_child(b)
	box.position = root.size * 0.5 - box.get_combined_minimum_size() * 0.5
	if root.size.x > 900 and title != "PAUSA":
		box.position.x = root.size.x * 0.62 - box.get_combined_minimum_size().x * 0.5
	return panel
