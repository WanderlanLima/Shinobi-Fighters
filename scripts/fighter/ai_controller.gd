class_name AIController
extends RefCounted
## CPU no estilo Naruto Mobile: alinha a faixa de profundidade antes de atacar, troca de faixa
## para desviar de jutsus e ougis, usa a substituição quando entra em combo, lança os jutsus
## quando saem da recarga e a ougi com 4 pontos.

var me: Fighter
var difficulty := 1
var training_dummy := false

var _out := {}
var _think := 0.0
var _hold := {}
var _dodge_dir := 0
var _dodge_time := 0.0
var _rng := RandomNumberGenerator.new()


func _init(fighter: Fighter, level: int) -> void:
	me = fighter
	difficulty = level
	_rng.randomize()


func _react_time() -> float:
	return [0.3, 0.18, 0.1][difficulty]


func _chance(p: float) -> bool:
	return _rng.randf() < p


func get_input() -> Dictionary:
	if training_dummy:
		return {}
	var dt := 1.0 / 60.0
	for k in _hold.keys():
		_hold[k] -= dt
		if _hold[k] <= 0.0:
			_hold.erase(k)
	_think -= dt
	_dodge_time -= dt
	if _think <= 0.0:
		_think = _react_time() * _rng.randf_range(0.7, 1.3)
		_decide()
	var out := _out.duplicate()
	if _dodge_time > 0.0:
		out["y"] = _dodge_dir
	for k in _hold.keys():
		out[k] = true
	return out


func _tap(button: String, time := 0.06) -> void:
	_hold[button] = time


func _lane_toward(op: Fighter) -> int:
	var dz := op.depth() - me.depth()
	if absf(dz) < 14.0:
		return 0
	return 1 if dz > 0.0 else -1


## Sai da faixa do oponente para o lado com mais espaço.
func _dodge() -> void:
	var up_room := me.depth() - Stage.Z_FAR
	var down_room := Stage.Z_NEAR - me.depth()
	_dodge_dir = -1 if up_room > down_room else 1
	_dodge_time = 0.45


func _decide() -> void:
	var op := me.opponent
	if op == null:
		return
	var dx := op.global_position.x - me.global_position.x
	var dist := absf(dx)
	var dz := absf(op.depth() - me.depth())
	var toward := 1 if dx > 0.0 else -1
	_out = {"x": 0, "y": 0}

	if me.state in [Fighter.S.KO, Fighter.S.LOCKED, Fighter.S.WIN, Fighter.S.KNOCKDOWN, Fighter.S.GETUP]:
		return

	# levando combo: substituição
	if me.state in [Fighter.S.HITSTUN, Fighter.S.AIR_HITSTUN]:
		if me.skill_ready("sub") and me.combo_taken >= 2 and _chance([0.12, 0.35, 0.6][difficulty]):
			_tap("sub")
		return

	# continuar combo
	if me.state == Fighter.S.ATTACK:
		if me.move_connected and me.cur_move in ["l1", "l2", "l3"] and _chance(0.55 + 0.2 * difficulty):
			_tap("light")
		elif me.move_connected and me.cur_move in ["l2", "l3"]:
			if me.meter >= Fighter.METER_MAX and _chance(0.6):
				_tap("ult")
			elif me.skill_ready("special") and _chance(0.3 + 0.2 * difficulty):
				_tap("special")
			elif me.skill_ready("heavy") and _chance(0.3):
				_tap("heavy")
		return

	# o oponente soltou algo perigoso na minha faixa: troca de faixa ou substituição
	if op.is_attacking() and dist < 700.0:
		var kind := String(op.cur_move_data.get("kind", ""))
		if kind in ["special", "ultimate", "heavy"] and dz < 110.0 and _chance([0.25, 0.55, 0.8][difficulty]):
			if kind == "ultimate" and me.skill_ready("sub") and dist < 300.0 and _chance(0.4):
				_tap("sub")
			else:
				_dodge()
			return

	# ougi
	if me.meter >= Fighter.METER_MAX and dist < 520.0 and dz < 60.0 and _chance(0.5):
		_tap("ult")
		return
	# jutsus quando alinhado
	if dz < 30.0:
		if me.skill_ready("special") and dist < 520.0 and _chance(0.2 + 0.1 * difficulty):
			_tap("special")
			return
		if me.skill_ready("heavy") and dist < 230.0 and _chance(0.25 + 0.1 * difficulty):
			_tap("heavy")
			return

	# anti-aéreo
	if op.state == Fighter.S.AIR and op.air_y < -80.0 and dist < 220.0 and dz < 40.0 and me.skill_ready("heavy") and _chance(0.3 + 0.2 * difficulty):
		_tap("heavy")
		return

	# perto e na mesma faixa: atacar
	if dist < 170.0 and dz < 26.0:
		var r := _rng.randf()
		if r < 0.7:
			_tap("light")
		elif r < 0.82:
			_dodge()
		else:
			_tap("jump", 0.1)
			_out["x"] = toward
		return

	# aproximar e alinhar a faixa
	_out["y"] = _lane_toward(op)
	if dist > 140.0:
		_out["x"] = toward
	elif dz >= 26.0:
		_out["x"] = 0
	# de vez em quando muda de faixa para confundir
	if _chance(0.05):
		_dodge()
