extends Node
## Importa um .zip MUGEN pelo importador do jogo: godot --headless res://tests/import_test.tscn -- --zip=/caminho.zip
func _ready() -> void:
	var path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--zip="):
			path = a.substr(6)
	var imp := MugenImporter.new()
	imp.progress.connect(func(p: float, t: String) -> void: print("[%3d%%] %s" % [int(p * 100), t]))
	var t0 := Time.get_ticks_msec()
	var res := imp.import_zip(path)
	await get_tree().process_frame
	print("RESULT ", res, " em ", (Time.get_ticks_msec() - t0) / 1000.0, " s")
	if res["ok"]:
		var d := FighterDB.data(res["id"])
		for k in ["l1", "l2", "l3", "l4", "air", "heavy", "special", "ultimate"]:
			if d["anims"].has(k):
				var a: Dictionary = d["anims"][k]
				print(k, " frames=", a["frames"].size(), " hits=", a["move"]["hits"].map(func(h): return [h["f"], h["dmg"]]) if a.has("move") else "")
		print("labels ", d["labels"])
		print("movelist ", d["movelist"])
	get_tree().quit()
