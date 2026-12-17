extends Node
## Captura telas: godot --path . res://tests/screens_test.tscn -- --out=/tmp/x
var out := "/tmp"
func _shot(name: String) -> void:
	await get_tree().create_timer(0.8).timeout
	get_viewport().get_texture().get_image().save_jpg("%s/%s.jpg" % [out, name], 0.85)

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	for sc in ["title", "movelist", "import"]:
		var n: Node = load("res://scenes/%s.tscn" % sc).instantiate()
		add_child(n)
		await _shot(sc)
		if sc == "movelist":
			n.call("_select", "m_abigail_williams")
			await get_tree().process_frame
			var rows: Array = n.get("moves_box").get_children()
			# toca no Jutsu 2
			var m: Array = n.call("_moves", FighterDB.data("m_abigail_williams"))
			n.call("_play", m[3]["anims"], m[3]["name"])
			await get_tree().create_timer(1.2).timeout
			await _shot("movelist_abigail")
		n.queue_free()
		await get_tree().process_frame
	Game.p1_id = "m_abigail_williams" if Game.FIGHTER_IDS.has("m_abigail_williams") else "abigail"
	Game.p2_id = "sasuke"
	var b: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(b)
	await get_tree().create_timer(3.0).timeout
	(b.get("overlay") as Overlay).show_result(0)
	await _shot("result")
	get_tree().quit()
