class_name PlayerController
extends RefCounted
## Lê as ações p1_* (teclado, gamepad ou controle de tela).

var prefix := "p1_"


func get_input() -> Dictionary:
	var x := 0
	if Input.is_action_pressed(prefix + "left"):
		x -= 1
	if Input.is_action_pressed(prefix + "right"):
		x += 1
	var y := 0
	if Input.is_action_pressed(prefix + "up"):
		y -= 1
	if Input.is_action_pressed(prefix + "down"):
		y += 1
	return {
		"x": x,
		"y": y,
		"light": Input.is_action_pressed(prefix + "light"),
		"heavy": Input.is_action_pressed(prefix + "heavy"),
		"special": Input.is_action_pressed(prefix + "special"),
		"ult": Input.is_action_pressed(prefix + "ult"),
		"jump": Input.is_action_pressed(prefix + "jump"),
		"guard": Input.is_action_pressed(prefix + "guard"),
		"charge": Input.is_action_pressed(prefix + "charge"),
	}
