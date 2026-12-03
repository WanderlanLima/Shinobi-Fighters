class_name Fighter
extends CharacterBody2D
## Lutador 2D. As animações vêm do fighter.json; o pivô (pés) de cada animação é a origem do nó.
## Estados no estilo Street Fighter / KOF: andar, correr, pular (com pulo duplo para as
## plataformas), defender, carregar chakra, combos, especial, ultimate, hitstun, knockdown.

signal hit_frame(fighter: Fighter, move_name: String, hit: Dictionary)
signal knocked_out(fighter: Fighter)
signal ultimate_started(fighter: Fighter)
signal state_changed(fighter: Fighter, state: int)

enum S { IDLE, WALK, RUN, JUMPSQUAT, AIR, ATTACK, HITSTUN, AIR_HITSTUN, KNOCKDOWN, GETUP, GUARD, GUARDSTUN, CHARGE, KO, WIN, LOCKED }

const VIS := 1.45 # escala visual: 1 px do sprite original = 1,45 px na arena
const GRAVITY := 2900.0
const MAX_FALL := 1700.0
const METER_MAX := 300.0
const METER_BAR := 100.0
const BUFFER_TIME := 0.18
const LAYER_WORLD := 1
const LAYER_PLATFORM := 2
const BUTTONS := ["light", "heavy", "special", "ult", "jump", "guard", "charge"]

var id := ""
var data: Dictionary = {}
var player_index := 0
var controller: Object
var opponent: Fighter
var battle: Node

var max_hp := 1000.0
var hp := 1000.0
var meter := 0.0
var facing := 1
var state: int = S.LOCKED
var state_time := 0.0
var walk_speed := 260.0
var run_speed := 560.0
var jump_speed := 1180.0
var air_jumps := 1
var air_attack_used := false

var cur_move := ""
var cur_move_data: Dictionary = {}
var hits_emitted := {}
var move_connected := false
var stun_time := 0.0
var invuln_time := 0.0
var hitstop := 0.0
var frozen := false
var juggle_count := 0
var combo_taken := 0
var infinite_meter := false

var _input: Dictionary = {}
var _prev: Dictionary = {}
var _buffer := {}
var _last_tap_dir := 0
var _last_tap_time := -10.0
var _clock := 0.0
var _drop_timer := 0.0
var _was_on_floor := true

var visual: Node2D
var sprite: AnimatedSprite2D
var aura: AnimatedSprite2D
var shadow_ray: RayCast2D
var _anim := ""
var _flash_time := 0.0


func setup(fighter_id: String, index: int, ctrl: Object, arena: Node) -> void:
	id = fighter_id
	player_index = index
	controller = ctrl
	battle = arena
	data = FighterDB.data(id)
	var stats: Dictionary = data.get("stats", {})
	max_hp = float(stats.get("hp", 1000))
	hp = max_hp
	walk_speed = float(stats.get("walk", 210)) * 1.25
	run_speed = float(stats.get("run", 430)) * 1.3
	jump_speed = float(stats.get("jump", 820)) * 1.45
	_build_nodes()


func _build_nodes() -> void:
	collision_layer = 0
	collision_mask = LAYER_WORLD | LAYER_PLATFORM
	floor_snap_length = 8.0
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(46, 180)
	shape.shape = rect
	shape.position = Vector2(0, -90)
	add_child(shape)

	shadow_ray = RayCast2D.new()
	shadow_ray.target_position = Vector2(0, 900)
	shadow_ray.collision_mask = LAYER_WORLD | LAYER_PLATFORM
	add_child(shadow_ray)

	visual = Node2D.new()
	add_child(visual)
	sprite = AnimatedSprite2D.new()
	sprite.centered = false
	sprite.sprite_frames = FighterDB.sprite_frames(id)
	visual.add_child(sprite)
	sprite.frame_changed.connect(_on_frame_changed)
	sprite.animation_finished.connect(_on_animation_finished)

	aura = AnimatedSprite2D.new()
	aura.centered = false
	aura.sprite_frames = sprite.sprite_frames
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	aura.material = mat
	aura.visible = false
	visual.add_child(aura)
	_place(aura, "aura")
	play_anim("idle")


# ---------------------------------------------------------------- animação

func _place(spr: AnimatedSprite2D, anim_name: String) -> void:
	var a := FighterDB.anim(id, anim_name)
	var s := float(a.get("scale", 1.0))
	var pivot: Array = a.get("pivot", [80, 150])
	spr.scale = Vector2.ONE * (VIS / s)
	spr.offset = Vector2(-float(pivot[0]) * s, -float(pivot[1]) * s)


func play_anim(anim_name: String, restart := true) -> void:
	if not sprite.sprite_frames.has_animation(anim_name):
		anim_name = "idle"
	if _anim == anim_name and not restart and sprite.is_playing():
		return
	_anim = anim_name
	_place(sprite, anim_name)
	sprite.play(anim_name)
	sprite.frame = 0
	sprite.speed_scale = 1.0
	_on_frame_changed()


func anim_has(anim_name: String) -> bool:
	return sprite.sprite_frames.has_animation(anim_name)


func _on_frame_changed() -> void:
	var f := sprite.frame
	var a := FighterDB.anim(id, _anim)
	for s in a.get("sounds", []):
		if int(s["f"]) == f:
			Sfx.play(FighterDB.sound(id, String(s["n"])), -4.0)
	if state == S.ATTACK and _anim == cur_move:
		var hits: Array = cur_move_data.get("hits", [])
		for i in hits.size():
			if int(hits[i]["f"]) == f and not hits_emitted.has(i):
				hits_emitted[i] = true
				hit_frame.emit(self, cur_move, hits[i])


func _on_animation_finished() -> void:
	match state:
		S.ATTACK:
			_end_attack()
		S.KNOCKDOWN:
			if hp > 0:
				set_state(S.GETUP)
				play_anim("getup")
		S.GETUP:
			invuln_time = 0.25
			set_state(S.IDLE)
		S.JUMPSQUAT:
			pass


# ---------------------------------------------------------------- estado

func set_state(s: int) -> void:
	if state == S.CHARGE and s != S.CHARGE:
		aura.visible = false
		aura.stop()
	state = s
	state_time = 0.0
	state_changed.emit(self, s)


func is_grounded_state() -> bool:
	return state in [S.IDLE, S.WALK, S.RUN, S.GUARD, S.CHARGE]


func is_invulnerable() -> bool:
	if invuln_time > 0.0:
		return true
	if state in [S.KNOCKDOWN, S.GETUP, S.KO, S.WIN]:
		return true
	if state == S.ATTACK and cur_move_data.get("kind", "") == "ultimate":
		return true
	return false


func is_attacking() -> bool:
	return state == S.ATTACK


func lock() -> void:
	set_state(S.LOCKED)
	velocity = Vector2.ZERO
	play_anim("idle")


func unlock() -> void:
	if state == S.LOCKED:
		set_state(S.IDLE)


func reset_for_round(pos: Vector2, face: int) -> void:
	global_position = pos
	velocity = Vector2.ZERO
	hp = max_hp
	facing = face
	visual.scale.x = facing
	stun_time = 0.0
	invuln_time = 0.0
	hitstop = 0.0
	juggle_count = 0
	combo_taken = 0
	cur_move = ""
	sprite.modulate = Color.WHITE
	lock()


# ---------------------------------------------------------------- entrada

func _read_input(delta: float) -> void:
	_prev = _input
	_input = controller.call("get_input") if controller else {}
	for k in _buffer.keys():
		_buffer[k] -= delta
		if _buffer[k] <= 0.0:
			_buffer.erase(k)
	for b in BUTTONS:
		if held(b) and not bool(_prev.get(b, false)):
			_buffer[b] = BUFFER_TIME
	if int(_input.get("y", 0)) < 0 and int(_prev.get("y", 0)) >= 0:
		_buffer["jump"] = BUFFER_TIME
	# toque duplo para correr / recuar
	var x := int(_input.get("x", 0))
	if x != 0 and int(_prev.get("x", 0)) != x:
		if x == _last_tap_dir and _clock - _last_tap_time < 0.28:
			_buffer["dash"] = BUFFER_TIME
			_buffer["dash_dir"] = BUFFER_TIME
			_last_tap_time = -10.0
		else:
			_last_tap_dir = x
			_last_tap_time = _clock


func held(button: String) -> bool:
	return bool(_input.get(button, false))


func pressed(button: String) -> bool:
	if _buffer.has(button):
		_buffer.erase(button)
		return true
	return false


func peek(button: String) -> bool:
	return _buffer.has(button)


func in_x() -> int:
	return int(_input.get("x", 0))


func in_y() -> int:
	return int(_input.get("y", 0))


func holding_back() -> bool:
	return in_x() == -facing


# ---------------------------------------------------------------- laço

func _physics_process(delta: float) -> void:
	_clock += delta
	if _flash_time > 0.0:
		_flash_time -= delta
		if _flash_time <= 0.0:
			sprite.modulate = Color.WHITE
	if frozen:
		sprite.speed_scale = 0.0
		aura.speed_scale = 0.0
		return
	if hitstop > 0.0:
		hitstop -= delta
		sprite.speed_scale = 0.0
		return
	sprite.speed_scale = 1.0
	aura.speed_scale = 1.0
	state_time += delta
	invuln_time = maxf(0.0, invuln_time - delta)
	if _drop_timer > 0.0:
		_drop_timer -= delta
		if _drop_timer <= 0.0:
			set_collision_mask_value(LAYER_PLATFORM, true)
	_read_input(delta)

	match state:
		S.IDLE, S.WALK:
			_st_ground(delta)
		S.RUN:
			_st_run(delta)
		S.JUMPSQUAT:
			if state_time >= 0.07:
				_do_jump()
		S.AIR:
			_st_air(delta)
		S.ATTACK:
			_st_attack(delta)
		S.HITSTUN, S.GUARDSTUN:
			velocity.x = move_toward(velocity.x, 0.0, 1800.0 * delta)
			stun_time -= delta
			if stun_time <= 0.0:
				combo_taken = 0
				juggle_count = 0
				set_state(S.IDLE if is_on_floor() else S.AIR)
				play_anim("idle" if is_on_floor() else "jump")
		S.AIR_HITSTUN:
			if is_on_floor() and state_time > 0.08:
				_land_knockdown()
		S.KNOCKDOWN, S.GETUP:
			velocity.x = move_toward(velocity.x, 0.0, 2400.0 * delta)
		S.GUARD:
			_st_guard()
		S.CHARGE:
			_st_charge(delta)
		S.KO, S.WIN, S.LOCKED:
			velocity.x = move_toward(velocity.x, 0.0, 2400.0 * delta)

	if not is_on_floor():
		velocity.y = minf(velocity.y + GRAVITY * delta, MAX_FALL)
	_was_on_floor = is_on_floor()
	move_and_slide()
	if is_on_floor() and not _was_on_floor:
		_on_landed()


func _face_opponent() -> void:
	if opponent == null:
		return
	var dx := opponent.global_position.x - global_position.x
	if absf(dx) > 6.0:
		facing = 1 if dx > 0.0 else -1
		visual.scale.x = facing


func _try_neutral_actions() -> bool:
	if pressed("ult"):
		if meter >= METER_MAX or infinite_meter:
			start_move("ultimate")
			return true
		battle.call("notify", self, "Chakra insuficiente!")
	if pressed("special"):
		if meter >= METER_BAR or infinite_meter:
			start_move("special")
			return true
		battle.call("notify", self, "Precisa de 1 barra de chakra")
	if pressed("heavy"):
		start_move("heavy")
		return true
	if pressed("light"):
		start_move("l1")
		return true
	if pressed("jump"):
		if in_y() > 0 and _on_platform():
			_drop_through()
		else:
			set_state(S.JUMPSQUAT)
			play_anim("jump_squat" if anim_has("jump_squat") else "jump")
		return true
	return false


func _st_ground(_delta: float) -> void:
	_face_opponent()
	if not is_on_floor():
		set_state(S.AIR)
		play_anim("jump")
		return
	if _try_neutral_actions():
		return
	if held("guard"):
		set_state(S.GUARD)
		play_anim("guard")
		return
	if held("charge"):
		set_state(S.CHARGE)
		play_anim("charge")
		aura.visible = true
		aura.play("aura")
		return
	if pressed("dash"):
		_buffer.erase("dash_dir")
		if in_x() == facing:
			set_state(S.RUN)
			play_anim("run")
			battle.call("spawn_dust", global_position, facing)
			return
		elif in_x() == -facing:
			# recuo rápido (backstep)
			velocity = Vector2(-facing * 520.0, -420.0)
			set_state(S.AIR)
			play_anim("dash")
			invuln_time = 0.12
			return
	var x := in_x()
	if x != 0:
		velocity.x = x * walk_speed
		if state != S.WALK:
			set_state(S.WALK)
		play_anim("walk", false)
		sprite.speed_scale = 1.0 if x == facing else -1.0
	else:
		velocity.x = 0.0
		if state != S.IDLE:
			set_state(S.IDLE)
		play_anim("idle", false)


func _st_run(_delta: float) -> void:
	if not is_on_floor():
		set_state(S.AIR)
		play_anim("jump")
		return
	if _try_neutral_actions():
		return
	if in_x() != facing:
		set_state(S.IDLE)
		play_anim("idle")
		velocity.x = 0.0
		return
	velocity.x = facing * run_speed
	if int(state_time * 10.0) % 2 == 0:
		battle.call("spawn_afterimage", self)


func _do_jump() -> void:
	var x := in_x()
	velocity.y = -jump_speed
	velocity.x = x * walk_speed * 1.15
	if _last_state_was_run():
		velocity.x = facing * run_speed * 0.85
	air_jumps = 1
	air_attack_used = false
	set_state(S.AIR)
	play_anim("jump")
	battle.call("spawn_dust", global_position, facing)


func _last_state_was_run() -> bool:
	return absf(velocity.x) > walk_speed * 1.5


func _st_air(delta: float) -> void:
	var x := in_x()
	velocity.x = move_toward(velocity.x, x * walk_speed * 1.15, 1600.0 * delta)
	if pressed("jump") and air_jumps > 0:
		air_jumps -= 1
		velocity.y = -jump_speed * 0.88
		play_anim("jump")
		battle.call("spawn_ring", global_position + Vector2(0, -20), Color(0.8, 0.9, 1.0, 0.8), 0.6)
	if not air_attack_used and (pressed("light") or pressed("heavy")):
		air_attack_used = true
		start_move("air")


func _st_guard() -> void:
	_face_opponent()
	velocity.x = 0.0
	if not held("guard"):
		set_state(S.IDLE)
		play_anim("idle")


func _st_charge(delta: float) -> void:
	velocity.x = 0.0
	meter = minf(METER_MAX, meter + 62.0 * delta)
	if int(state_time * 20.0) % 3 == 0:
		battle.call("spawn_chakra_spark", self)
	if not held("charge"):
		set_state(S.IDLE)
		play_anim("idle")


func _on_landed() -> void:
	match state:
		S.AIR:
			set_state(S.IDLE)
			play_anim("idle")
			velocity.x = 0.0
			battle.call("spawn_dust", global_position, facing)
		S.ATTACK:
			if cur_move == "air":
				set_state(S.IDLE)
				play_anim("idle")
				velocity.x = 0.0


func _on_platform() -> bool:
	return is_on_floor() and global_position.y < -20.0


func _drop_through() -> void:
	set_collision_mask_value(LAYER_PLATFORM, false)
	_drop_timer = 0.3
	global_position.y += 4.0
	set_state(S.AIR)
	play_anim("jump")


# ---------------------------------------------------------------- golpes

func start_move(move_name: String) -> void:
	if not anim_has(move_name):
		return
	cur_move = move_name
	cur_move_data = FighterDB.move(id, move_name)
	hits_emitted.clear()
	move_connected = false
	var cost := float(cur_move_data.get("cost", 0)) * METER_BAR
	if cost > 0.0 and not infinite_meter:
		meter = maxf(0.0, meter - cost)
	if is_on_floor():
		velocity.x = 0.0
		_face_opponent()
	set_state(S.ATTACK)
	var kind := String(cur_move_data.get("kind", ""))
	if kind == "ultimate":
		ultimate_started.emit(self)
	elif kind == "special":
		battle.call("special_flash", self)
	play_anim(move_name)


func _st_attack(delta: float) -> void:
	if is_on_floor():
		velocity.x = move_toward(velocity.x, 0.0, 2600.0 * delta)
	var kind := String(cur_move_data.get("kind", ""))
	var hits: Array = cur_move_data.get("hits", [])
	var first_hit := int(hits[0]["f"]) if hits.size() > 0 else 0
	var after_hit := sprite.frame >= first_hit
	# cancelamentos estilo KOF: especial/ultimate a partir de golpes que acertaram
	if move_connected and kind in ["light", "heavy"]:
		if peek("ult") and (meter >= METER_MAX or infinite_meter):
			pressed("ult")
			start_move("ultimate")
			return
		if peek("special") and (meter >= METER_BAR or infinite_meter):
			pressed("special")
			start_move("special")
			return
	if kind == "light" and after_hit:
		if peek("heavy") and move_connected:
			pressed("heavy")
			start_move("heavy")
			return
		if peek("light"):
			if cur_move == "l1" and anim_has("l2"):
				pressed("light")
				start_move("l2")
				return
			if cur_move == "l2" and anim_has("l3"):
				pressed("light")
				start_move("l3")
				return


func _end_attack() -> void:
	cur_move = ""
	cur_move_data = {}
	if is_on_floor():
		set_state(S.IDLE)
		play_anim("idle")
	else:
		set_state(S.AIR)
		play_anim("jump")


## Caixa de impacto em coordenadas de mundo. box = [x0, y0, x1, y1] em px do sprite a partir dos pés.
func hitbox_world(box: Array) -> Rect2:
	var x0 := float(box[0]) * VIS
	var x1 := float(box[2]) * VIS
	var y0 := float(box[1]) * VIS
	var y1 := float(box[3]) * VIS
	if facing < 0:
		var t := x0
		x0 = -x1
		x1 = -t
	return Rect2(global_position + Vector2(x0, y0), Vector2(x1 - x0, y1 - y0))


func hurtbox_world() -> Rect2:
	var h := 205.0
	if state in [S.AIR_HITSTUN]:
		h = 150.0
	return Rect2(global_position + Vector2(-40, -h), Vector2(80, h))


## Chamado pela arena quando um golpe do oponente encosta. Retorna "hit" ou "block".
func receive_hit(attacker: Fighter, move_data: Dictionary, hit: Dictionary, dmg: float) -> String:
	var kind := String(move_data.get("kind", ""))
	var from_front := signf(attacker.global_position.x - global_position.x) == float(facing) or absf(attacker.global_position.x - global_position.x) < 10.0
	var can_block := state in [S.IDLE, S.WALK, S.GUARD, S.GUARDSTUN] and is_on_floor()
	var wants_block := held("guard") or holding_back() or state == S.GUARDSTUN
	if can_block and wants_block and from_front and not bool(move_data.get("unblockable", false)):
		var chip := dmg * (0.12 if kind in ["special", "ultimate"] else 0.0)
		hp = maxf(1.0, hp - chip)
		meter = minf(METER_MAX, meter + 6.0)
		stun_time = 0.14 + (0.1 if kind in ["heavy", "special"] else 0.0)
		velocity.x = -facing * (220.0 if kind == "light" else 380.0)
		set_state(S.GUARDSTUN)
		play_anim("guard")
		sprite.modulate = Color(0.6, 0.8, 1.6)
		_flash_time = 0.08
		return "block"

	hp = maxf(0.0, hp - dmg)
	meter = minf(METER_MAX, meter + dmg * 0.35)
	combo_taken += 1
	sprite.modulate = Color(2.2, 2.2, 2.2)
	_flash_time = 0.06
	var knock: Array = move_data.get("knock", [150, 0])
	var dir := float(attacker.facing)
	var is_final := bool(hit.get("final", true))
	var launch := bool(move_data.get("launch", false)) and is_final
	if hp <= 0.0:
		_go_ko(dir, knock)
		return "hit"
	if launch or not is_on_floor() or state == S.AIR_HITSTUN:
		juggle_count += 1
		var kx := float(knock[0]) if launch else 180.0
		var ky := float(knock[1]) if launch else -420.0
		if juggle_count > 6:
			ky = -150.0 # limite de juggle: cai logo
		velocity = Vector2(dir * kx, ky)
		set_state(S.AIR_HITSTUN)
		play_anim("air_hurt")
		cur_move = ""
	else:
		stun_time = float(move_data.get("hitstun", 0.3))
		velocity.x = dir * float(knock[0])
		set_state(S.HITSTUN)
		play_anim("hurt" if combo_taken % 2 == 1 else "hurt2")
		cur_move = ""
	return "hit"


func _go_ko(dir: float, knock: Array) -> void:
	cur_move = ""
	velocity = Vector2(dir * maxf(420.0, float(knock[0])), -650.0)
	set_state(S.KO)
	play_anim("air_hurt")
	knocked_out.emit(self)


func _land_knockdown() -> void:
	velocity.x *= 0.35
	set_state(S.KNOCKDOWN)
	play_anim("knockdown")
	battle.call("spawn_dust", global_position, facing)
	battle.call("shake", 6.0, 0.15)


func on_ko_landed() -> void:
	play_anim("die")


func on_hit_confirmed(result: String, dmg: float) -> void:
	move_connected = true
	if result == "hit":
		meter = minf(METER_MAX, meter + dmg * 0.55)
	else:
		meter = minf(METER_MAX, meter + dmg * 0.15)


func celebrate() -> void:
	set_state(S.WIN)
	velocity.x = 0.0
	play_anim("win")


func _process(_delta: float) -> void:
	queue_redraw()
	if state == S.KO and is_on_floor() and _anim != "die" and state_time > 0.2:
		on_ko_landed()


func _draw() -> void:
	# sombra no chão/plataforma abaixo do lutador
	if shadow_ray.is_colliding():
		var p := shadow_ray.get_collision_point() - global_position
		var dist := clampf(p.y / 600.0, 0.0, 1.0)
		var w := 62.0 * (1.0 - dist * 0.5)
		draw_set_transform(p + Vector2(0, 2), 0.0, Vector2(1.0, 0.28))
		draw_circle(Vector2.ZERO, w, Color(0, 0, 0, 0.35 * (1.0 - dist * 0.6)))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
