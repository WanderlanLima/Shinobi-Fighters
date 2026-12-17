extends Node
## Teste da seleção: toca no Sasuke (vira o seu ninja) e depois na Abigail (vira a CPU).
func _click(p: Vector2) -> void:
	var m := InputEventMouseButton.new()
	m.position = p; m.global_position = p; m.button_index = MOUSE_BUTTON_LEFT; m.pressed = true
	Input.parse_input_event(m)
	Input.flush_buffered_events()
	await get_tree().process_frame
	var m2 := m.duplicate(); m2.pressed = false
	Input.parse_input_event(m2)
	Input.flush_buffered_events()
	for i in 3:
		await get_tree().process_frame

func _ready() -> void:
	var s = load("res://scenes/select.tscn").instantiate()
	add_child(s)
	for i in 6:
		await get_tree().process_frame
	print("inicio p1=", Game.p1_id, " cpu=", Game.p2_id, " escolhendo=", s.picking)
	await _click(s.cards["sasuke"].get_global_rect().get_center())
	print("toque Sasuke: p1=", Game.p1_id, " cpu=", Game.p2_id, " escolhendo=", s.picking)
	await _click(s.cards["abigail"].get_global_rect().get_center())
	print("toque Abigail: p1=", Game.p1_id, " cpu=", Game.p2_id, " escolhendo=", s.picking)
	await _click(s.tabs[0].get_global_rect().get_center())
	await _click(s.cards["kakashi"].get_global_rect().get_center())
	print("aba VOCE + Kakashi: p1=", Game.p1_id, " cpu=", Game.p2_id)
	for fid in s.cards: print(fid, " card ", s.cards[fid].get_global_rect())
	await get_tree().create_timer(0.5).timeout
	pass
	get_tree().quit()
