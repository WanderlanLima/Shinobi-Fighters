class_name Updater
extends Node
## Verifica no GitHub se há um APK mais novo (release "latest" do repositório) e avisa quem
## chamou. O Android não deixa um app se instalar sozinho, então o jogo mostra o aviso e abre o
## download; o APK novo instala por cima do antigo porque o workflow sempre assina com a mesma chave.

signal update_available(version: String, url: String)

var local_version := "1.0.0"
var local_code := 0
var repo := ""
var _http: HTTPRequest


func _ready() -> void:
	var info: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://version.json"))
	if info is Dictionary:
		local_version = String(info.get("version", local_version))
		local_code = int(info.get("code", 0))
		repo = String(info.get("repo", ""))


func check() -> void:
	# só faz sentido em builds feitos pelo workflow (code > 0)
	if repo == "" or local_code <= 0 or OS.has_feature("editor"):
		return
	_http = HTTPRequest.new()
	_http.timeout = 8.0
	add_child(_http)
	_http.request_completed.connect(_on_done)
	var err := _http.request("https://api.github.com/repos/%s/releases/latest" % repo, ["Accept: application/vnd.github+json", "User-Agent: ShinobiFighters"])
	if err != OK:
		_http.queue_free()


func _on_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_http.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var rel: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not rel is Dictionary:
		return
	var tag := String(rel.get("tag_name", "")).trim_prefix("v")
	var parts := tag.split(".")
	if parts.size() < 3 or int(parts[2]) <= local_code:
		return
	var url := String(rel.get("html_url", ""))
	for a in rel.get("assets", []):
		if String(a.get("name", "")).ends_with(".apk"):
			url = String(a.get("browser_download_url", url))
	update_available.emit(tag, url)
