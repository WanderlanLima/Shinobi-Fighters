extends Node
## Teste: simula o jogador apertando ações (as mesmas do controle de tela).
## godot --headless res://tests/input_test.tscn

var battle: Node
var t := 0.0
var steps := [
	[2.6, "p1_right", true], [3.3, "p1_right", false],
	[3.4, "p1_light", true], [3.45, "p1_light", false],
	[3.6, "p1_light", true], [3.65, "p1_light", false],
	[3.8, "p1_light", true], [3.85, "p1_light", false],
	[5.0, "p1_jump", true], [5.05, "p1_jump", false],
	[5.25, "p1_jump", true], [5.3, "p1_jump", false],
	[5.4, "p1_light", true], [5.45, "p1_light", false],
	[6.5, "p1_charge", true], [8.0, "p1_charge", false],
	[8.2, "p1_special", true], [8.25, "p1_special", false],
	[11.0, "p1_guard", true], [11.8, "p1_guard", false],
]
var log_states := []


func _ready() -> void:
	battle = load("res://scenes/battle.tscn").instantiate()
	add_child(battle)
	await get_tree().process_frame
	var f: Fighter = battle.get("fighters")[0]
	f.state_changed.connect(func(_x: Fighter, s: int) -> void: log_states.append("%.2f %s %s" % [t, Fighter.S.keys()[s], f.cur_move]))
	(battle.get("fighters")[1] as Fighter).controller.set("training_dummy", true)


func _physics_process(delta: float) -> void:
	t += delta
	while steps.size() > 0 and t >= float(steps[0][0]):
		var s: Array = steps.pop_front()
		if s[2]:
			Input.action_press(s[1])
		else:
			Input.action_release(s[1])
	if t > 13.0:
		for l in log_states:
			print(l)
		var f: Fighter = battle.get("fighters")[0]
		print("p1 pos=", f.global_position, " meter=", f.meter, "  p2 hp=", battle.get("fighters")[1].hp)
		get_tree().quit()
