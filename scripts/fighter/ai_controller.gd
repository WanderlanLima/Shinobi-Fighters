class_name AIController
extends RefCounted
## CPU: aproxima, defende quando o jogador ataca, faz combos, anti-aéreo, usa especial e
## ultimate quando tem chakra, sobe nas plataformas atrás do oponente.

var me: Fighter
var difficulty := 1
var training_dummy := false

var _out := {}
var _think := 0.0
var _hold := {}
var _rng := RandomNumberGenerator.new()


func _init(fighter: Fighter, level: int) -> void:
	me = fighter
	difficulty = level
	_rng.randomize()


func _react_time() -> float:
	return [0.32, 0.2, 0.11][difficulty]


func _chance(p: float) -> bool:
	return _rng.randf() < p


func get_input() -> Dictionary:
	if training_dummy:
		return {}
	var dt := 1.0 / 60.0
	# botões são "apertados" por alguns frames para gerar a borda de pressão
	for k in _hold.keys():
		_hold[k] -= dt
		if _hold[k] <= 0.0:
			_hold.erase(k)
	_think -= dt
	if _think <= 0.0:
		_think = _react_time() * _rng.randf_range(0.7, 1.3)
		_decide()
	var out := _out.duplicate()
	for k in _hold.keys():
		out[k] = true
	return out


func _tap(button: String, time := 0.06) -> void:
	_hold[button] = time


func _decide() -> void:
	var op := me.opponent
	if op == null:
		return
	var dx := op.global_position.x - me.global_position.x
	var dist := absf(dx)
	var dy := op.global_position.y - me.global_position.y
	var toward := 1 if dx > 0.0 else -1
	_out = {"x": 0, "y": 0}

	if me.state in [Fighter.S.HITSTUN, Fighter.S.AIR_HITSTUN, Fighter.S.KNOCKDOWN, Fighter.S.KO, Fighter.S.LOCKED]:
		return

	# continuar combo
	if me.state == Fighter.S.ATTACK:
		if me.move_connected and me.cur_move in ["l1", "l2"] and _chance(0.55 + 0.2 * difficulty):
			_tap("light")
		elif me.move_connected and me.cur_move == "l3":
			if me.meter >= Fighter.METER_MAX and _chance(0.6):
				_tap("ult")
			elif me.meter >= Fighter.METER_BAR and _chance(0.25 + 0.2 * difficulty):
				_tap("special")
		return

	# defender quando o oponente ataca por perto
	if op.is_attacking() and dist < 420.0 and absf(dy) < 160.0:
		var block_p: float = [0.2, 0.5, 0.78][difficulty]
		if String(op.cur_move_data.get("kind", "")) == "ultimate":
			# ultimate não se defende: tenta pular para longe
			if _chance(0.35 + 0.2 * difficulty):
				_out["x"] = -toward
				_tap("jump", 0.1)
			return
		if _chance(block_p):
			_out["guard"] = true
			_out["x"] = -toward
			return

	# anti-aéreo
	if op.state == Fighter.S.AIR and dy < -80.0 and dist < 230.0 and _chance(0.3 + 0.2 * difficulty):
		_tap("heavy")
		return

	# perseguir em cima de plataformas
	if dy < -150.0 and op.is_on_floor() and me.is_on_floor():
		_out["x"] = toward if dist > 120.0 else 0
		if dist < 420.0:
			_tap("jump", 0.1)
		return
	if dy > 150.0 and me.is_on_floor() and me.global_position.y < -20.0:
		_out["y"] = 1
		_tap("jump", 0.08)
		return

	# ultimate e especial
	if me.meter >= Fighter.METER_MAX and dist < 330.0 and absf(dy) < 120.0 and _chance(0.4):
		_tap("ult")
		return
	if me.meter >= Fighter.METER_BAR and dist > 160.0 and dist < 420.0 and absf(dy) < 120.0 and _chance(0.12 + 0.08 * difficulty):
		_tap("special")
		return

	# carregar chakra de longe
	if dist > 600.0 and me.meter < Fighter.METER_MAX and _chance(0.35):
		_out["charge"] = true
		return

	# atacar perto
	if dist < 190.0 and absf(dy) < 120.0:
		var r := _rng.randf()
		if r < 0.55:
			_tap("light")
		elif r < 0.75:
			_tap("heavy")
		elif r < 0.85:
			_out["x"] = -toward
			_out["guard"] = true
		else:
			_tap("jump", 0.1)
			_out["x"] = toward
		return

	# aproximar
	if dist > 160.0:
		_out["x"] = toward
		if _chance(0.06):
			_tap("jump", 0.1)
