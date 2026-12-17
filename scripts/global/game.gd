extends Node
## Estado global: escolhas do jogador, opções e mapa de entradas (teclado + toque).

const BUILTIN_IDS := ["kakashi", "sasuke", "sasuke_classico", "abigail"]
## Lutadores disponíveis: os do jogo + os importados no celular (user://fighters/index.json).
var FIGHTER_IDS: Array = []

enum Mode { VERSUS_CPU, TRAINING }

var mode: int = Mode.VERSUS_CPU
var p1_id := "kakashi"
var p2_id := "sasuke"
var difficulty := 1 # 0 fácil, 1 normal, 2 difícil
var touch_controls := -1 # -1 automático, 0 desligado, 1 ligado
var rounds_to_win := 2
var round_time := 99
var autotest := false # CPU x CPU com log, para testes: godot -- --autotest

const DIFFICULTY_NAMES := ["Fácil", "Normal", "Difícil"]

## Ações do jogador 1. Teclas para testar no PC; no Android o controle de tela as aciona.
const P1_KEYS := {
	"p1_left": [KEY_A, KEY_LEFT],
	"p1_right": [KEY_D, KEY_RIGHT],
	"p1_up": [KEY_W, KEY_UP],
	"p1_down": [KEY_S, KEY_DOWN],
	"p1_jump": [KEY_SPACE],
	"p1_light": [KEY_J],
	"p1_heavy": [KEY_K],
	"p1_special": [KEY_L],
	"p1_ult": [KEY_I],
	"p1_sub": [KEY_U, KEY_SHIFT],
	"pause": [KEY_ESCAPE, KEY_P],
}

const P1_PAD := {
	"p1_jump": JOY_BUTTON_A,
	"p1_light": JOY_BUTTON_X,
	"p1_heavy": JOY_BUTTON_Y,
	"p1_special": JOY_BUTTON_B,
	"p1_ult": JOY_BUTTON_RIGHT_SHOULDER,
	"p1_sub": JOY_BUTTON_LEFT_SHOULDER,
	"pause": JOY_BUTTON_START,
	"p1_left": JOY_BUTTON_DPAD_LEFT,
	"p1_right": JOY_BUTTON_DPAD_RIGHT,
	"p1_up": JOY_BUTTON_DPAD_UP,
	"p1_down": JOY_BUTTON_DPAD_DOWN,
}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_register_inputs()
	refresh_fighters()
	autotest = OS.get_cmdline_user_args().has("--autotest")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--p1="):
			p1_id = a.substr(5)
		elif a.begins_with("--p2="):
			p2_id = a.substr(5)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shotdir="):
			_shot_dir = a.substr(10)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shotevery="):
			_shot_every = float(a.substr(12))


func _register_inputs() -> void:
	for action in P1_KEYS:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.3)
		for key in P1_KEYS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
		if P1_PAD.has(action):
			var jb := InputEventJoypadButton.new()
			jb.button_index = P1_PAD[action]
			InputMap.action_add_event(action, jb)
	# analógico esquerdo
	for pair in [["p1_left", JOY_AXIS_LEFT_X, -1.0], ["p1_right", JOY_AXIS_LEFT_X, 1.0], ["p1_up", JOY_AXIS_LEFT_Y, -1.0], ["p1_down", JOY_AXIS_LEFT_Y, 1.0]]:
		var jm := InputEventJoypadMotion.new()
		jm.axis = pair[1]
		jm.axis_value = pair[2]
		InputMap.action_add_event(pair[0], jm)


var _shot_dir := ""
var _shot_every := 1.0
var _shot_t := 0.0
var _shot_n := 0


## Capturas de tela automáticas para testes: godot -- --shotdir=/caminho
func _process(delta: float) -> void:
	if _shot_dir == "":
		return
	_shot_t += delta / maxf(Engine.time_scale, 0.01)
	if _shot_t >= _shot_every:
		_shot_t = 0.0
		var img := get_viewport().get_texture().get_image()
		img.save_jpg("%s/shot_%03d.jpg" % [_shot_dir, _shot_n], 0.8)
		_shot_n += 1


func refresh_fighters() -> void:
	FIGHTER_IDS = BUILTIN_IDS.duplicate()
	for e in MugenImporter.imported_list():
		FIGHTER_IDS.append(String(e["id"]))
	if not FIGHTER_IDS.has(p1_id):
		p1_id = FIGHTER_IDS[0]
	if not FIGHTER_IDS.has(p2_id):
		p2_id = FIGHTER_IDS[1]


func show_touch_controls() -> bool:
	if touch_controls == 1 or OS.get_cmdline_user_args().has("--touch"):
		return true
	if touch_controls == 0:
		return false
	return DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")


func goto(scene: String) -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	get_tree().change_scene_to_file(scene)
