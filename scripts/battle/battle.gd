extends Node2D
## Partida estilo Naruto Mobile: dois lutadores num chão com profundidade, câmera dinâmica,
## golpes só acertam na mesma faixa de profundidade (dá para desviar andando para cima/baixo),
## hitstop, tremor, substituição, rounds, timer, ougi com cut-in, pausa e resultado.

const START_X := 300.0
const START_Z := -45.0
## Tolerância de profundidade por tipo de golpe: fora dela o golpe passa "na outra faixa".
const DEPTH_REACH := {"light": 32.0, "air": 36.0, "heavy": 44.0, "special": 60.0, "ultimate": 110.0}
const MAX_SEPARATION := 1150.0

var fighters: Array[Fighter] = []
var stage: Stage
var fx: FX
var camera: Camera2D
var hud: Node
var touch: Node
var overlay: Overlay
var dim: Polygon2D
var actors: Node2D

var wins := [0, 0]
var round_no := 0
var time_left := 99.0
var fighting := false
var cinematic := false
var round_over := false
var _shake := 0.0
var _shake_time := 0.0
var _dim_owner: Fighter
var _colors := [Color(1, 0.6, 0.2), Color(0.55, 0.5, 1.0)]


func _ready() -> void:
	FighterDB.keep_only([Game.p1_id, Game.p2_id])
	stage = Stage.new()
	add_child(stage)

	dim = Polygon2D.new()
	dim.polygon = PackedVector2Array([Vector2(-5000, -5000), Vector2(5000, -5000), Vector2(5000, 5000), Vector2(-5000, 5000)])
	dim.color = Color(0.02, 0.0, 0.05, 0.0)
	dim.z_index = 1
	add_child(dim)

	actors = Node2D.new()
	actors.y_sort_enabled = true # quem está mais à frente é desenhado por cima
	actors.z_index = 2
	add_child(actors)
	var ids := [Game.p1_id, Game.p2_id]
	for i in 2:
		var f := Fighter.new()
		actors.add_child(f)
		var ctrl: Object
		if i == 0 and not Game.autotest:
			ctrl = PlayerController.new()
		else:
			var ai := AIController.new(f, Game.difficulty)
			ai.training_dummy = Game.mode == Game.Mode.TRAINING
			ctrl = ai
		f.setup(ids[i], i, ctrl, self)
		f.hit_frame.connect(_on_hit_frame)
		f.knocked_out.connect(_on_knocked_out)
		f.ultimate_started.connect(_on_ultimate_started)
		f.ultimate_cut.connect(_on_ultimate_cut)
		f.substituted.connect(_on_substituted)
		fighters.append(f)
		var c: String = FighterDB.data(ids[i]).get("color", "")
		if c != "":
			_colors[i] = Color(c)
	fighters[0].opponent = fighters[1]
	fighters[1].opponent = fighters[0]
	if Game.mode == Game.Mode.TRAINING:
		fighters[0].infinite_meter = true

	fx = FX.new()
	fx.z_index = 6
	add_child(fx)

	camera = Camera2D.new()
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 6.0
	camera.limit_left = int(-Stage.HALF_WIDTH - 150)
	camera.limit_right = int(Stage.HALF_WIDTH + 150)
	camera.limit_bottom = 190
	camera.limit_top = -1400
	add_child(camera)
	camera.make_current()

	hud = preload("res://scripts/ui/hud.gd").new()
	add_child(hud)
	hud.call("setup", fighters, self)

	if Game.show_touch_controls():
		touch = preload("res://scripts/ui/touch_controls.gd").new()
		add_child(touch)
		touch.call("setup", fighters[0])

	overlay = Overlay.new()
	add_child(overlay)
	overlay.setup(self)

	Sfx.play_music("battle")
	_start_round()


func _start_round() -> void:
	round_no += 1
	round_over = false
	fighting = false
	time_left = float(Game.round_time)
	fighters[0].reset_for_round(Vector2(-START_X, START_Z), 1)
	fighters[1].reset_for_round(Vector2(START_X, START_Z), -1)
	if round_no == 1:
		fighters[0].meter = 100.0
		fighters[1].meter = 100.0
	camera.position = Vector2(0, -220)
	camera.reset_smoothing()
	var final_round: bool = wins[0] == Game.rounds_to_win - 1 and wins[1] == Game.rounds_to_win - 1
	var title := "ROUND FINAL" if final_round else "ROUND %d" % round_no
	if Game.mode == Game.Mode.TRAINING:
		title = "TREINO"
	await overlay.announce(title, 0.9)
	await overlay.announce("LUTEM!", 0.6)
	for f in fighters:
		f.unlock()
	fighting = true


func _physics_process(delta: float) -> void:
	if fighters.size() < 2:
		return
	_separate()
	_update_camera(delta)
	_update_dim()
	if fighting and not cinematic and Game.mode != Game.Mode.TRAINING:
		time_left -= delta
		if time_left <= 0.0:
			time_left = 0.0
			_time_over()
	if Game.mode == Game.Mode.TRAINING:
		var dummy := fighters[1]
		if dummy.combo_taken == 0 and dummy.state in [Fighter.S.IDLE, Fighter.S.LOCKED]:
			dummy.hp = minf(dummy.max_hp, dummy.hp + 400.0 * delta)


func _separate() -> void:
	var a := fighters[0]
	var b := fighters[1]
	var dx := b.global_position.x - a.global_position.x
	var dz := absf(b.depth() - a.depth())
	var dh := absf(b.air_y - a.air_y)
	if absf(dx) < 56.0 and dz < 26.0 and dh < 120.0 and not a.is_invulnerable() and not b.is_invulnerable():
		var push := (56.0 - absf(dx)) * 0.5
		var s := signf(dx) if dx != 0.0 else 1.0
		a.global_position.x -= push * s
		b.global_position.x += push * s
	# limite de distância (a câmera precisa mostrar os dois)
	if absf(dx) > MAX_SEPARATION:
		var excess := absf(dx) - MAX_SEPARATION
		var s2 := signf(dx)
		if absf(a.velocity.x) > absf(b.velocity.x):
			a.global_position.x += excess * s2
		else:
			b.global_position.x -= excess * s2
	for f in fighters:
		f.global_position.x = clampf(f.global_position.x, -Stage.HALF_WIDTH + 30.0, Stage.HALF_WIDTH - 30.0)
		f.global_position.y = clampf(f.global_position.y, Stage.Z_FAR, Stage.Z_NEAR)


func _update_camera(delta: float) -> void:
	# retângulo que precisa aparecer: os dois lutadores + a área da habilidade em andamento
	var rect := Rect2()
	for i in 2:
		var f := fighters[i]
		var r := Rect2(f.feet() + Vector2(-70, -200), Vector2(140, 200))
		rect = r if i == 0 else rect.merge(r)
	# o chão inteiro (do fundo à frente) sempre aparece
	rect = rect.merge(Rect2(rect.position.x, Stage.Z_FAR - 190.0, 1.0, Stage.Z_NEAR - Stage.Z_FAR + 190.0))
	for f in fighters:
		var av := f.attack_view_rect()
		if av.size != Vector2.ZERO:
			# a habilidade pode ir além da arena; enquadra só o que está dentro
			av = av.intersection(Rect2(-Stage.HALF_WIDTH - 100, -1500, Stage.HALF_WIDTH * 2 + 200, 1700))
			rect = rect.merge(av)
	var vs := get_viewport_rect().size
	var bottom_margin := 150.0 # espaço para o controle de tela
	var zoom := minf((vs.x - 120.0) / maxf(rect.size.x, 1.0), (vs.y - bottom_margin - 110.0) / maxf(rect.size.y, 1.0))
	zoom = clampf(zoom, 0.42, 1.15)
	var cx := rect.get_center().x
	# base do retângulo (chão) fica a bottom_margin da borda inferior
	var cy := rect.end.y + bottom_margin / zoom - vs.y * 0.5 / zoom
	cy = minf(cy, rect.get_center().y)
	camera.position = Vector2(cx, cy)
	camera.zoom = camera.zoom.lerp(Vector2(zoom, zoom), clampf(delta * 5.0, 0.0, 1.0))
	if _shake_time > 0.0:
		_shake_time -= delta
		camera.offset = Vector2(randf_range(-_shake, _shake), randf_range(-_shake, _shake))
	else:
		camera.offset = Vector2.ZERO


func _update_dim() -> void:
	if _dim_owner == null:
		return
	var f := _dim_owner
	if not (f.state == Fighter.S.ATTACK and f.cur_move == "ultimate"):
		_dim_owner = null
		var tw := create_tween()
		tw.tween_property(dim, "color:a", 0.0, 0.35)


func shake(strength: float, time: float) -> void:
	_shake = maxf(_shake if _shake_time > 0.0 else 0.0, strength)
	_shake_time = maxf(_shake_time, time)


# ---------------------------------------------------------------- golpes

func _on_hit_frame(att: Fighter, move_name: String, hit: Dictionary) -> void:
	var def := att.opponent
	if def == null or def.is_invulnerable() or round_over and def.hp <= 0.0:
		return
	var mv := att.cur_move_data
	var kind0 := String(mv.get("kind", "light"))
	if absf(att.depth() - def.depth()) > float(DEPTH_REACH.get(kind0, 40.0)):
		return # o alvo está em outra faixa de profundidade
	var box := att.hitbox_world(hit["box"])
	var hurt := def.hurtbox_world()
	if not box.intersects(hurt):
		return
	var point := box.intersection(hurt).get_center()
	var combo_scale := maxf(0.35, 1.0 - 0.07 * def.combo_taken)
	var dmg := float(hit["dmg"]) * combo_scale
	var res := def.receive_hit(att, mv, hit, dmg)
	att.on_hit_confirmed(res, dmg)
	var kind := String(mv.get("kind", "light"))
	var is_final := bool(hit.get("final", false))
	var stop := 0.055
	var strength := 1.0
	match kind:
		"heavy":
			stop = 0.09
			strength = 1.3
		"special":
			stop = 0.08
			strength = 1.5
		"ultimate":
			stop = 0.07
			strength = 1.8
		"air":
			stop = 0.07
			strength = 1.1
	if is_final and kind != "light":
		stop *= 1.6
		strength *= 1.25
	if res == "hit":
		fx.hit(point, _colors[att.player_index], strength, att.facing)
		shake(4.0 * strength, 0.12 + 0.05 * strength)
		Sfx.play_path("res://assets/sfx/hit_heavy.mp3" if strength > 1.2 else "res://assets/sfx/hit_light.mp3", -6.0, randf_range(0.92, 1.1))
		hud.call("show_combo", att.player_index, def.combo_taken)
		if Game.autotest:
			print("HIT %s %s dmg=%.1f hp=%.0f combo=%d" % [att.id, move_name, dmg, def.hp, def.combo_taken])
	else:
		if Game.autotest:
			print("BLOCK %s %s" % [att.id, move_name])
		fx.block(point, att.facing)
		Sfx.play_path("res://assets/sfx/guard.mp3", -6.0, randf_range(1.0, 1.2))
		stop *= 0.7
	att.hitstop = stop
	def.hitstop = stop


func _on_knocked_out(f: Fighter) -> void:
	if round_over:
		return
	if Game.mode == Game.Mode.TRAINING:
		await get_tree().create_timer(1.2).timeout
		f.hp = f.max_hp
		f.set_state(Fighter.S.IDLE)
		f.play_anim("idle")
		return
	round_over = true
	fighting = false
	var winner := 1 - f.player_index
	fx.ko_burst(f.global_position + Vector2(0, -100))
	shake(14.0, 0.5)
	Engine.time_scale = 0.3
	await get_tree().create_timer(1.3, true, false, true).timeout
	Engine.time_scale = 1.0
	fighters[winner].lock()
	overlay.announce("K.O.", 1.0)
	await get_tree().create_timer(1.3).timeout
	_finish_round(winner)


func _time_over() -> void:
	if round_over:
		return
	round_over = true
	fighting = false
	for f in fighters:
		if f.state != Fighter.S.KO:
			f.lock()
	await overlay.announce("TEMPO!", 1.0)
	var r0 := fighters[0].hp / fighters[0].max_hp
	var r1 := fighters[1].hp / fighters[1].max_hp
	var winner := -1
	if absf(r0 - r1) > 0.001:
		winner = 0 if r0 > r1 else 1
	_finish_round(winner)


func _finish_round(winner: int) -> void:
	if winner >= 0:
		wins[winner] += 1
		var w := fighters[winner]
		w.celebrate()
		var voice := _random_voice(w.id)
		Sfx.play(voice, -2.0)
		hud.call("update_wins", wins)
		await overlay.announce("%s VENCE!" % String(w.data.get("name", "")).to_upper(), 1.6)
	else:
		await overlay.announce("EMPATE", 1.4)
	if Game.autotest:
		print("ROUND END winner=%d wins=%s" % [winner, str(wins)])
	if wins[0] >= Game.rounds_to_win or wins[1] >= Game.rounds_to_win:
		overlay.show_result(0 if wins[0] > wins[1] else 1)
		if Game.autotest:
			print("MATCH END")
			get_tree().quit()
	else:
		_start_round()


func _random_voice(fid: String) -> AudioStream:
	var sounds: Dictionary = FighterDB.data(fid).get("sounds", {})
	var voices: Array = []
	for k in sounds.keys():
		if String(k).begins_with("yy_"):
			voices.append(k)
	if voices.is_empty():
		return null
	return FighterDB.sound(fid, voices[randi() % voices.size()])


# ---------------------------------------------------------------- ultimate

func _on_ultimate_started(f: Fighter) -> void:
	if Game.autotest:
		print("ULTIMATE ", f.id)
	cinematic = true
	for x in fighters:
		x.frozen = true
	_dim_owner = f
	var tw := create_tween()
	tw.tween_property(dim, "color:a", 0.82, 0.25)
	fx.special_flash(f, _colors[f.player_index])
	shake(6.0, 0.3)
	hud.call("show_move_name", f.player_index, String(f.data.get("labels", {}).get("ultimate", "Ultimate")))
	if FighterDB.anim(f.id, "ultimate").has("cut_frame"):
		# o cut-in entra no ponto da animação em que o jogo original mostrava o vídeo/retrato
		await get_tree().create_timer(0.35).timeout
		for x in fighters:
			x.frozen = false
		cinematic = false
		return
	await overlay.ultimate_cutin(f)
	for x in fighters:
		x.frozen = false
	cinematic = false


func _on_ultimate_cut(f: Fighter) -> void:
	cinematic = true
	for x in fighters:
		x.frozen = true
	await overlay.ultimate_cutin(f)
	for x in fighters:
		x.frozen = false
	cinematic = false


func _on_substituted(f: Fighter, from: Vector2) -> void:
	fx.substitution(from, f.facing)
	Sfx.play_path("res://assets/sfx/guard.mp3", -4.0, 0.8)
	if f.player_index == 0:
		hud.call("toast", "Substituição!")


func special_flash(f: Fighter) -> void:
	if Game.autotest:
		print("SPECIAL ", f.id)
	fx.special_flash(f, _colors[f.player_index])
	hud.call("show_move_name", f.player_index, String(f.data.get("labels", {}).get("special", "Especial")))


# ---------------------------------------------------------------- chamadas dos lutadores

func spawn_dust(pos: Vector2, dir: int) -> void:
	fx.dust(pos, dir)


func spawn_ring(pos: Vector2, color: Color, size: float) -> void:
	fx.ring(pos, color, size)


func spawn_afterimage(f: Fighter) -> void:
	fx.afterimage(f, _colors[f.player_index])


func spawn_chakra_spark(f: Fighter) -> void:
	fx.chakra_spark(f, _colors[f.player_index].lightened(0.3))


func notify(f: Fighter, text: String) -> void:
	if f.player_index == 0:
		hud.call("toast", text)


func restart_match() -> void:
	Game.goto("res://scenes/battle.tscn")


func to_menu() -> void:
	Game.goto("res://scenes/title.tscn")
