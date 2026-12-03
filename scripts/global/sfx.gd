extends Node
## Pool simples de AudioStreamPlayer para efeitos sonoros.

const POOL := 12
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _cache := {}
var music: AudioStreamPlayer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in POOL:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	music = AudioStreamPlayer.new()
	music.volume_db = -10.0
	add_child(music)


func play(stream: AudioStream, volume_db := 0.0, pitch := 1.0) -> void:
	if stream == null:
		return
	var p := _players[_next]
	_next = (_next + 1) % POOL
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()


func play_path(path: String, volume_db := 0.0, pitch := 1.0) -> void:
	if not _cache.has(path):
		_cache[path] = load(path) if ResourceLoader.exists(path) else null
	play(_cache[path], volume_db, pitch)


## Toca res://assets/music/<name>.ogg/.mp3 se existir (coloque sua trilha lá).
func play_music(music_name: String) -> void:
	for ext in [".ogg", ".mp3"]:
		var path: String = "res://assets/music/" + music_name + String(ext)
		if ResourceLoader.exists(path):
			var s: AudioStream = load(path)
			if s is AudioStreamOggVorbis:
				(s as AudioStreamOggVorbis).loop = true
			elif s is AudioStreamMP3:
				(s as AudioStreamMP3).loop = true
			music.stream = s
			music.play()
			return


func stop_music() -> void:
	music.stop()
