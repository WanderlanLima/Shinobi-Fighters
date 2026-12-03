extends Node
## Teste visual: o jogador executa cada golpe contra um boneco parado e a tela é capturada.
## godot --path . res://tests/showcase.tscn -- --p1=kakashi --shotdir=/tmp/x --shotevery=0.12

var battle: Node
var t := 0.0
var seq := []


func _ready() -> void:
	Game.mode = Game.Mode.TRAINING
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--p1="):
			Game.p1_id = a.substr(5)
			Game.p2_id = "sasuke" if Game.p1_id != "sasuke" else "kakashi"
	battle = load("res://scenes/battle.tscn").instantiate()
	add_child(battle)
	var T := 2.4
	for mv in ["light", "light", "light", "heavy", "special", "sub", "ult", "walkback", "depth"]:
		seq.append([T, mv])
		T += 0.25 if mv == "light" else (1.2 if mv == "sub" else (3.2 if mv != "ult" else 6.5))
	seq.append([T, "quit"])


func _physics_process(delta: float) -> void:
	t += delta
	var p1: Fighter = battle.get("fighters")[0]
	var p2: Fighter = battle.get("fighters")[1]
	if seq.is_empty():
		return
	if t >= float(seq[0][0]):
		var step: String = seq.pop_front()[1]
		if step == "quit":
			get_tree().quit()
			return
		if step == "depth":
			Input.action_press("p1_up")
			get_tree().create_timer(0.8).timeout.connect(func() -> void:
				Input.action_release("p1_up")
				Input.action_press("p1_down"))
			get_tree().create_timer(1.8).timeout.connect(func() -> void: Input.action_release("p1_down"))
			return
		if step == "walkback":
			Input.action_press("p1_left")
			get_tree().create_timer(1.0).timeout.connect(func() -> void: Input.action_release("p1_left"))
			return
		# reposiciona o boneco a uma distância média antes de cada golpe pesado
		if step in ["heavy", "special", "ult"] and p1.state == Fighter.S.IDLE:
			p2.global_position.x = p1.global_position.x + 330.0
			p2.hp = p2.max_hp
		Input.action_press("p1_" + step)
		get_tree().create_timer(0.05).timeout.connect(func() -> void: Input.action_release("p1_" + step))
	if t > 0.5 and int(t * 60) % 30 == 0:
		print("%.1f p1=%s x=%.0f frame=%d  p2 hp=%.0f x=%.0f" % [t, Fighter.S.keys()[p1.state], p1.global_position.x, p1.sprite.frame, p2.hp, p2.global_position.x])
