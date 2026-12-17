extends Control
## Importar personagem MUGEN: escolhe um .zip (seletor de arquivos do Android) ou baixa de um
## link; a conversão roda numa thread com barra de progresso. Lista e apaga os importados.

const ACCENT := Color(1.0, 0.6, 0.15)

var font: Font
var status: Label
var bar: ProgressBar
var log_box: Label
var url_edit: LineEdit
var list_box: VBoxContainer
var buttons: Array[Button] = []
var dialog: FileDialog
var http: HTTPRequest
var _thread: Thread
var _importer: MugenImporter
var _confirm := ""


func _ready() -> void:
	font = load("res://assets/fonts/barlow_condensed.ttf")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	size = get_viewport_rect().size
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.05, 0.1)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	scroll.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_child(col)

	col.add_child(_label("IMPORTAR PERSONAGEM MUGEN", 46, ACCENT))
	col.add_child(_label("1. Compacte em .zip a pasta do personagem (a que tem o arquivo .def, o .sff, o .air…).\n" +
		"2. Toque em ESCOLHER .ZIP, ou cole um link direto para o .zip.\n" +
		"A conversão roda aqui no celular: monta as animações, as caixas de acerto reais (Clsn) e os golpes.", 20, Color(1, 1, 1, 0.8)))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	row.add_child(_button("ESCOLHER .ZIP", _pick_file, 300))
	url_edit = LineEdit.new()
	url_edit.placeholder_text = "https://…/personagem.zip"
	url_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	url_edit.add_theme_font_override("font", font)
	url_edit.add_theme_font_size_override("font_size", 22)
	row.add_child(url_edit)
	row.add_child(_button("BAIXAR LINK", _download, 220))

	bar = ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 26)
	bar.max_value = 1.0
	bar.show_percentage = false
	col.add_child(bar)
	status = _label("Nenhuma importação em andamento.", 24, Color.WHITE)
	col.add_child(status)
	log_box = _label("", 17, Color(1, 1, 1, 0.55))
	col.add_child(log_box)

	col.add_child(_label("PERSONAGENS IMPORTADOS", 30, ACCENT))
	list_box = VBoxContainer.new()
	list_box.add_theme_constant_override("separation", 8)
	col.add_child(list_box)

	var back_row := HBoxContainer.new()
	back_row.add_theme_constant_override("separation", 12)
	col.add_child(back_row)
	back_row.add_child(_button("VOLTAR", func() -> void: Game.goto("res://scenes/title.tscn"), 220))
	back_row.add_child(_button("LISTA DE GOLPES", func() -> void:
		get_tree().root.set_meta("movelist_back", "res://scenes/import.tscn")
		Game.goto("res://scenes/movelist.tscn"), 260))

	dialog = FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.filters = PackedStringArray(["*.zip ; Personagem MUGEN (.zip)"])
	dialog.title = "Escolha o .zip do personagem"
	dialog.file_selected.connect(_start_import)
	add_child(dialog)
	http = HTTPRequest.new()
	http.request_completed.connect(_on_downloaded)
	add_child(http)
	_refresh_list()


func _label(text: String, size_px: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(get_viewport_rect().size.x - 80, 0)
	return l


func _button(text: String, cb: Callable, w: float) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(w, 56)
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", 24)
	b.pressed.connect(cb)
	buttons.append(b)
	return b


func _busy() -> bool:
	return _thread != null


func _pick_file() -> void:
	if _busy():
		return
	if OS.get_name() == "Android":
		OS.request_permissions()
	dialog.popup_centered_ratio(0.8)


func _download() -> void:
	if _busy():
		return
	var url := url_edit.text.strip_edges()
	if not url.begins_with("http"):
		status.text = "Cole um link que comece com http:// ou https://"
		return
	status.text = "Baixando…"
	bar.value = 0.02
	http.download_file = "user://download_import.zip"
	if http.request(url) != OK:
		status.text = "Não consegui iniciar o download."


func _on_downloaded(result: int, code: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code >= 400:
		status.text = "Falha no download (código %d)." % code
		return
	_start_import("user://download_import.zip")


func _start_import(path: String) -> void:
	if _busy():
		return
	if not FileAccess.file_exists(path):
		status.text = "Não consegui abrir o arquivo escolhido. Tente pelo link, ou copie o .zip para a pasta Download e escolha de novo."
		return
	log_box.text = ""
	status.text = "Importando…"
	_importer = MugenImporter.new()
	_importer.progress.connect(_on_progress)
	_thread = Thread.new()
	_thread.start(_importer.import_zip.bind(path))
	for b in buttons:
		b.disabled = true


func _on_progress(pct: float, text: String) -> void:
	bar.value = pct
	status.text = text
	var lines := log_box.text.split("\n", false)
	lines.append(text)
	log_box.text = "\n".join(lines.slice(maxi(0, lines.size() - 6)))


func _process(_delta: float) -> void:
	if _thread != null and not _thread.is_alive():
		var res: Dictionary = _thread.wait_to_finish()
		_thread = null
		for b in buttons:
			b.disabled = false
		if res.get("ok", false):
			Game.refresh_fighters()
			FighterDB.forget(res["id"])
			status.text = "%s importado! Já aparece na seleção de personagem." % res["name"]
		else:
			status.text = "Não deu certo: " + String(res.get("error", "erro desconhecido"))
		_refresh_list()


func _refresh_list() -> void:
	for c in list_box.get_children():
		c.queue_free()
	var items := MugenImporter.imported_list()
	if items.is_empty():
		list_box.add_child(_label("Nenhum personagem importado ainda.", 22, Color(1, 1, 1, 0.6)))
		return
	for e in items:
		var id := String(e["id"])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var pic := TextureRect.new()
		pic.texture = FighterDB.texture(id, "portrait")
		pic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.custom_minimum_size = Vector2(56, 56)
		row.add_child(pic)
		var name_l := _label(String(e.get("name", id)), 26, Color.WHITE)
		name_l.custom_minimum_size = Vector2(380, 0)
		row.add_child(name_l)
		var del := Button.new()
		del.text = "APAGAR"
		del.focus_mode = Control.FOCUS_NONE
		del.custom_minimum_size = Vector2(160, 50)
		del.add_theme_font_override("font", font)
		del.add_theme_font_size_override("font_size", 22)
		del.pressed.connect(func() -> void:
			if _confirm != id:
				_confirm = id
				del.text = "CONFIRMAR?"
				return
			_confirm = ""
			FighterDB.forget(id)
			MugenImporter.remove_imported(id)
			Game.refresh_fighters()
			status.text = "%s apagado." % String(e.get("name", id))
			_refresh_list())
		row.add_child(del)
		list_box.add_child(row)


func _exit_tree() -> void:
	if _thread != null:
		_thread.wait_to_finish()
