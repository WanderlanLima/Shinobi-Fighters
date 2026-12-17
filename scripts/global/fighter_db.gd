extends Node
## Carrega fighter.json (gerado por tools/build_fighters.py) e monta SpriteFrames com
## AtlasTexture. Cada frame foi recortado (trim) no atlas; a margem da AtlasTexture devolve o
## tamanho original da célula, então o pivô dos pés vale para todos os frames da animação.

const ROOT := "res://assets/fighters/"
const USER_ROOT := "user://fighters/" # personagens importados no celular


## Pasta do lutador: embutido no jogo ou importado.
func root(id: String) -> String:
	if FileAccess.file_exists(ROOT + id + "/fighter.json"):
		return ROOT + id + "/"
	return USER_ROOT + id + "/"


func is_imported(id: String) -> bool:
	return root(id).begins_with("user://")


## Carrega imagem: recurso importado (res://) ou PNG solto (user://).
func _load_texture(path: String) -> Texture2D:
	if path.begins_with("user://"):
		var img := Image.load_from_file(path)
		return ImageTexture.create_from_image(img) if img else null
	return load(path) as Texture2D


func forget(id: String) -> void:
	_data.erase(id)
	_frames.erase(id)

var _data := {}
var _frames := {}
var _textures := {}
var _empty: ImageTexture


func data(id: String) -> Dictionary:
	if not _data.has(id):
		var path := root(id) + "fighter.json"
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(parsed) != TYPE_DICTIONARY:
			push_error("fighter.json inválido: " + path)
			parsed = {}
		_data[id] = parsed
	return _data[id]


func anim(id: String, anim_name: String) -> Dictionary:
	var anims: Dictionary = data(id).get("anims", {})
	return anims.get(anim_name, {})


## Personagens em pixel art (MUGEN) são desenhados sem suavização.
func is_pixel(id: String) -> bool:
	return bool(data(id).get("pixel", false))


func filter_for(id: String) -> int:
	return CanvasItem.TEXTURE_FILTER_NEAREST if is_pixel(id) else CanvasItem.TEXTURE_FILTER_PARENT_NODE


func move(id: String, anim_name: String) -> Dictionary:
	return anim(id, anim_name).get("move", {})


func texture(id: String, key: String) -> Texture2D:
	var arts: Dictionary = data(id).get("arts", {})
	if not arts.has(key):
		return null
	var path := root(id) + String(arts[key])
	if not _textures.has(path):
		_textures[path] = _load_texture(path)
	return _textures[path]


func sound(id: String, sound_name: String) -> AudioStream:
	var sounds: Dictionary = data(id).get("sounds", {})
	if not sounds.has(sound_name):
		return null
	var path := root(id) + String(sounds[sound_name])
	if not _textures.has(path):
		if path.begins_with("user://"):
			if path.ends_with(".wav"):
				_textures[path] = AudioStreamWAV.load_from_file(path)
			elif path.ends_with(".ogg"):
				_textures[path] = AudioStreamOggVorbis.load_from_file(path)
			else:
				_textures[path] = null
		else:
			_textures[path] = load(path) if ResourceLoader.exists(path) else null
	return _textures[path]


func video(id: String) -> VideoStream:
	var v: Variant = data(id).get("video")
	if v == null:
		return null
	var path := root(id) + String(v)
	return load(path) if ResourceLoader.exists(path) else null


func sprite_frames(id: String) -> SpriteFrames:
	if _frames.has(id):
		return _frames[id]
	var d := data(id)
	var pages: Array[Texture2D] = []
	for p in d.get("pages", []):
		pages.append(_load_texture(root(id) + String(p)))
	if _empty == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		_empty = ImageTexture.create_from_image(img)
	var sf := SpriteFrames.new()
	var anims: Dictionary = d.get("anims", {})
	for anim_name in anims:
		var a: Dictionary = anims[anim_name]
		sf.add_animation(anim_name)
		sf.set_animation_speed(anim_name, float(a.get("fps", 24.0)))
		sf.set_animation_loop(anim_name, bool(a.get("loop", false)))
		var s := float(a.get("scale", 1.0))
		var cell: Array = a.get("cell", [160, 160])
		var cw := roundi(float(cell[0]) * s)
		var ch := roundi(float(cell[1]) * s)
		for fr in a.get("frames", []):
			var page := int(fr["p"])
			if page < 0 or page >= pages.size():
				sf.add_frame(anim_name, _empty)
				continue
			var r: Array = fr["r"]
			var o: Array = fr["o"]
			var at := AtlasTexture.new()
			at.atlas = pages[page]
			at.region = Rect2(r[0], r[1], r[2], r[3])
			at.margin = Rect2(o[0], o[1], maxf(0.0, cw - float(r[2])), maxf(0.0, ch - float(r[3])))
			at.filter_clip = true
			sf.add_frame(anim_name, at)
	_frames[id] = sf
	return sf


## Libera a memória dos atlas de quem não está na luta (importante em Android).
func keep_only(ids: Array) -> void:
	for id in _frames.keys():
		if not ids.has(id):
			_frames.erase(id)
