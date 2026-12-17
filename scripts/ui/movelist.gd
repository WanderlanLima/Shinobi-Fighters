extends Control
## Lista de golpes de cada personagem (do jogo e importados), com prévia animada: toque num
## golpe para vê-lo. Mostra o botão, nome, dano, acertos, recarga e, nos importados, o estado
## e o comando original do MUGEN.

const ACCENT := Color(1.0, 0.6, 0.15)
const VIS := 1.15

var font: Font
var fighter_id := ""
var fighter_box: VBoxContainer
var moves_box: VBoxContainer
var title_l: Label
var stage: Panel
var holder: Node2D
var sprite: AnimatedSprite2D
var caption: Label
var _queue: Array = []


func _ready() -> void:
	font = load("res://assets/fonts/barlow_condensed.ttf")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	size = get_viewport_rect().size
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.05, 0.1)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var root := HBoxContainer.new()
	root.position = Vector2(20, 16)
	root.size = size - Vector2(40, 32)
	root.add_theme_constant_override("separation", 18)
	add_child(root)

	# coluna 1: personagens
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(250, 0)
	left.add_theme_constant_override("separation", 8)
	root.add_child(left)
	left.add_child(_label("PERSONAGENS", 30, ACCENT))
	var fscroll := ScrollContainer.new()
	fscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(fscroll)
	fighter_box = VBoxContainer.new()
	fighter_box.add_theme_constant_override("separation", 6)
	fighter_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fscroll.add_child(fighter_box)
	var back := _button("VOLTAR", func() -> void:
		Game.goto(String(get_tree().root.get_meta("movelist_back", "res://scenes/title.tscn"))))
	left.add_child(back)

	# coluna 2: golpes
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 8)
	root.add_child(mid)
	title_l = _label("", 32, Color.WHITE)
	mid.add_child(title_l)
	var mscroll := ScrollContainer.new()
	mscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	mid.add_child(mscroll)
	moves_box = VBoxContainer.new()
	moves_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	moves_box.add_theme_constant_override("separation", 6)
	mscroll.add_child(moves_box)

	# coluna 3: prévia
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(minf(420.0, size.x * 0.33), 0)
	root.add_child(right)
	stage = Panel.new()
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.clip_contents = true
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.11, 0.1, 0.16)
	sb.set_corner_radius_all(10)
	stage.add_theme_stylebox_override("panel", sb)
	right.add_child(stage)
	holder = Node2D.new()
	stage.add_child(holder)
	sprite = AnimatedSprite2D.new()
	sprite.centered = false
	holder.add_child(sprite)
	sprite.animation_finished.connect(_next_in_queue)
	caption = _label("Toque num golpe para ver", 22, Color(1, 1, 1, 0.75))
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	right.add_child(caption)

	for fid in Game.FIGHTER_IDS:
		var nm := String(FighterDB.data(fid).get("name", fid))
		if FighterDB.is_imported(fid):
			nm += "  (importado)"
		var b := _button(nm, _select.bind(fid))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		fighter_box.add_child(b)
	await get_tree().process_frame
	_select(Game.p1_id if Game.FIGHTER_IDS.has(Game.p1_id) else Game.FIGHTER_IDS[0])


func _label(text: String, size_px: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 52)
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", 22)
	b.pressed.connect(cb)
	return b


func _select(fid: String) -> void:
	fighter_id = fid
	var d := FighterDB.data(fid)
	var extra := ""
	if FighterDB.is_imported(fid):
		extra = "  ·  importado (MUGEN%s)" % (", " + String(d.get("author", "")) if String(d.get("author", "")) != "" else "")
	elif String(d.get("source", "")) == "mugen":
		extra = "  ·  MUGEN"
	title_l.text = String(d.get("name", fid)).to_upper() + extra
	sprite.sprite_frames = FighterDB.sprite_frames(fid)
	sprite.texture_filter = FighterDB.filter_for(fid)
	for c in moves_box.get_children():
		c.queue_free()
	for m in _moves(d):
		moves_box.add_child(_move_row(m))
	_play(["idle"], "Parado")


## Golpes na ordem do controle de tela.
func _moves(d: Dictionary) -> Array:
	var anims: Dictionary = d.get("anims", {})
	var labels: Dictionary = d.get("labels", {})
	var mugen := {}
	for e in d.get("movelist", []):
		mugen[String(e["key"])] = e
	var out := []
	var chain := []
	var dmg := 0.0
	var hits := 0
	for k in ["l1", "l2", "l3", "l4"]:
		if anims.has(k):
			chain.append(k)
			var mv: Dictionary = anims[k].get("move", {})
			for h in mv.get("hits", []):
				dmg += float(h["dmg"])
				hits += 1
	if not chain.is_empty():
		out.append({"button": "ATAQUE ×%d" % chain.size(), "name": "Combo de %d golpes (toque ATAQUE seguido; o último lança)" % chain.size(),
			"info": "%d de dano · %d acertos" % [roundi(dmg), hits], "anims": chain, "mugen": _mugen_line(mugen, chain)})
	if anims.has("air"):
		out.append(_row(anims, "air", "PULO + ATAQUE", "Ataque aéreo", "", mugen))
	if anims.has("heavy"):
		out.append(_row(anims, "heavy", "JUTSU 1", String(labels.get("heavy", "Jutsu 1")), "recarga %ds" % int(Fighter.COOLDOWNS["heavy"]), mugen))
	if anims.has("special"):
		out.append(_row(anims, "special", "JUTSU 2", String(labels.get("special", "Jutsu 2")), "recarga %ds" % int(Fighter.COOLDOWNS["special"]), mugen))
	if anims.has("ultimate"):
		out.append(_row(anims, "ultimate", "OUGI", String(labels.get("ultimate", "Ougi")), "4 pontos de luta · não pode ser defendida", mugen))
	out.append({"button": "SUBST.", "name": "Substituição: deixa um tronco e reaparece atrás do oponente", "info": "recarga %ds · sai de combos" % int(Fighter.COOLDOWNS["sub"]), "anims": ["jump"], "mugen": ""})
	out.append({"button": "↔ ×2", "name": "Correr (toque duplo para frente) · recuo (toque duplo para trás)", "info": "", "anims": ["run"], "mugen": ""})
	out.append({"button": "PULO ×2", "name": "Pulo duplo · cima/baixo no joystick troca de faixa", "info": "", "anims": ["jump"], "mugen": ""})
	return out


func _row(anims: Dictionary, key: String, button: String, name: String, extra: String, mugen: Dictionary) -> Dictionary:
	var mv: Dictionary = anims[key].get("move", {})
	var dmg := 0.0
	var hits: Array = mv.get("hits", [])
	for h in hits:
		dmg += float(h["dmg"])
	if bool(mv.get("single", false)) and not hits.is_empty():
		dmg = float(hits[0]["dmg"])
	var info := "%d de dano · %d acerto%s" % [roundi(dmg), hits.size(), "" if hits.size() == 1 else "s"]
	if extra != "":
		info += " · " + extra
	return {"button": button, "name": name, "info": info, "anims": [key], "mugen": _mugen_line(mugen, [key])}


func _mugen_line(mugen: Dictionary, keys: Array) -> String:
	var parts := []
	for k in keys:
		if mugen.has(k):
			var e: Dictionary = mugen[k]
			var s := "estado %d" % int(e.get("state", 0))
			if String(e.get("input", "")) != "":
				s += " (" + String(e["input"]) + ")"
			parts.append(s)
	return ("MUGEN: " + ", ".join(parts)) if not parts.is_empty() else ""


func _move_row(m: Dictionary) -> Control:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.12, 0.19)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	panel.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(h)
	var key := _label(String(m["button"]), 22, ACCENT)
	key.custom_minimum_size = Vector2(130, 0)
	key.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(key)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(v)
	var n := _label(String(m["name"]), 22, Color.WHITE)
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(n)
	var info := String(m["info"])
	if String(m["mugen"]) != "":
		info += ("  ·  " if info != "" else "") + String(m["mugen"])
	if info != "":
		var i := _label(info, 18, Color(1, 1, 1, 0.6))
		i.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(i)
	panel.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_play(m["anims"], String(m["name"])))
	return panel


func _play(anims: Array, text: String) -> void:
	_queue = anims.duplicate()
	caption.text = text
	_next_in_queue()


func _next_in_queue() -> void:
	if _queue.is_empty():
		# repete o último golpe depois de uma pausa curta
		await get_tree().create_timer(0.5).timeout
		if sprite.sprite_frames and sprite.sprite_frames.has_animation(sprite.animation) and not sprite.is_playing():
			_start(String(sprite.animation))
		return
	var anim: String = _queue.pop_front()
	_start(anim)
	if _queue.is_empty():
		_queue = []


func _start(anim: String) -> void:
	if sprite.sprite_frames == null or not sprite.sprite_frames.has_animation(anim):
		return
	var a := FighterDB.anim(fighter_id, anim)
	var s := float(a.get("scale", 1.0))
	var pivot: Array = a.get("pivot", [0, 0])
	var bounds: Array = a.get("bounds", [-100, -200, 100, 0])
	# escala pela altura do personagem parado (golpes longos podem sair do quadro);
	# pés a 85% da altura, recuado para a esquerda se o golpe avança para a frente
	var idle: Array = FighterDB.anim(fighter_id, "idle").get("bounds", bounds)
	var h := maxf(1.0, -float(idle[1]) * VIS)
	var zoom := clampf(stage.size.y * 0.45 / h, 0.5, 2.5)
	var reach := float(bounds[2]) * VIS * zoom
	var fx := clampf(stage.size.x - 24.0 - reach, stage.size.x * 0.38, stage.size.x * 0.55)
	holder.scale = Vector2.ONE * zoom
	holder.position = Vector2(fx, stage.size.y * 0.85)
	sprite.scale = Vector2.ONE * (VIS / s)
	sprite.offset = Vector2(-float(pivot[0]) * s, -float(pivot[1]) * s)
	sprite.position = Vector2.ZERO
	sprite.play(anim)
	sprite.frame = 0
	if bool(a.get("loop", false)):
		_queue = []

