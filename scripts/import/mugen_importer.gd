class_name MugenImporter
extends RefCounted
## Importa um personagem MUGEN (.zip com .def/.sff/.air/.cns/.cmd/.snd) para user://fighters/<id>/
## no mesmo formato dos lutadores do jogo. Roda numa Thread: o progresso chega pelo sinal
## `progress` (emitido com call_deferred).
##
## Mapeamento automático (números padrão do MUGEN):
##  0 parado · 20 andar · 100 correr · 40-47 pulo · 5000+ reações · 5100/5110 queda · 5120 levantar
##  · 180-182 vitória. Golpes: estados acionados por comando no [Statedef -1] do CMD; 200-599 viram
##  o combo de ATAQUE, 600-699 o ataque aéreo, 1000-2999 os jutsus e 3000+ a ougi.

signal progress(pct: float, text: String)

const OUT_ROOT := "user://fighters/"
const VIS := 1.15
const SCREEN_HEIGHT := 175.0
const PAGE := 2048
const PAD := 2
const MASK_COLOR := Color8(40, 12, 52)

var files: MugenFiles
var sff: MugenSFF
var air: Dictionary
var states := {}
var snd := {}
var commands := {}
var entries: Array = [] # [{state, commands}]
var log_lines: PackedStringArray = []
var _sprite_cache := {}
var _pages: Array = [] # [{img, x, y, row_h, used_h}]


func _say(pct: float, text: String) -> void:
	log_lines.append(text)
	call_deferred("emit_signal", "progress", pct, text)


## Devolve {"ok": bool, "id": String, "name": String, "error": String}
func import_zip(path: String) -> Dictionary:
	files = MugenFiles.new()
	_say(0.02, "Abrindo o arquivo…")
	var def_path := files.open_zip(path)
	if def_path == "":
		return _fail("Nenhum .def de personagem MUGEN dentro do .zip.")
	var def := MugenFiles.parse_def(files.read_text("", def_path))
	var fl: Dictionary = def["files"]
	var info: Dictionary = def["info"]
	var name := String(info.get("displayname", info.get("name", def_path.get_file().get_basename())))
	_say(0.05, "Personagem: %s (%s)" % [name, String(info.get("author", "autor desconhecido"))])

	_say(0.08, "Lendo sprites (SFF)…")
	sff = MugenSFF.new(files.read(def_path, String(fl.get("sprite", ""))))
	if not sff.valid():
		return _fail("Não consegui ler o arquivo de sprites (.sff).")
	_say(0.15, "Lendo animações (AIR)…")
	air = MugenFiles.parse_air(files.read_text(def_path, String(fl.get("anim", ""))))
	if not air.has(0):
		return _fail("O arquivo de animações (.air) não tem a animação parada (0).")
	_say(0.2, "Lendo estados e comandos (CNS/CMD)…")
	var cmd_text := files.read_text(def_path, String(fl.get("cmd", "")))
	commands = MugenFiles.parse_commands(cmd_text)
	MugenFiles.parse_cns(cmd_text, states)
	for k in fl:
		var key := String(k)
		if key == "cns" or key.begins_with("st"):
			MugenFiles.parse_cns(files.read_text(def_path, String(fl[k])), states)
	_say(0.25, "Lendo sons (SND)…")
	snd = MugenFiles.parse_snd(files.read(def_path, String(fl.get("sound", ""))))
	files.close()
	_find_entries()
	_say(0.28, "%d golpes acionados por comando encontrados" % entries.size())

	var plan := _plan()
	var id := _make_id(name)
	var out_dir := OUT_ROOT + id + "/"
	DirAccess.make_dir_recursive_absolute(out_dir + "sfx")

	# escala: altura do corpo no idle -> SCREEN_HEIGHT na arena
	var idle_img: Image = _render([{"frame": air[0]["frames"][0], "x": 0.0, "y": 0.0, "add": false, "z": 0}])[0]
	var bh := 50
	if idle_img:
		bh = maxi(10, idle_img.get_used_rect().size.y)
	var up := SCREEN_HEIGHT / VIS / bh
	var scale := 1.0 / up

	var anims := {}
	var used_sounds := {}
	var names: Array = plan.keys()
	for i in names.size():
		var anim_name: String = names[i]
		var a: Dictionary = plan[anim_name]
		_say(0.3 + 0.6 * i / names.size(), "Montando %s…" % _pretty(anim_name))
		var entry := _build_anim(a, up, scale, used_sounds)
		if not entry.is_empty():
			anims[anim_name] = entry
	if not anims.has("idle"):
		return _fail("Falhou ao montar a animação parada.")

	_say(0.92, "Salvando atlas…")
	var pages: Array[String] = []
	for i in _pages.size():
		var p: Dictionary = _pages[i]
		var h := 1
		while h < int(p["used_h"]) + PAD:
			h *= 2
		var img: Image = p["img"]
		var cropped := img.get_region(Rect2i(0, 0, PAGE, mini(PAGE, h)))
		var fn := "atlas_%d.png" % i
		cropped.save_png(out_dir + fn)
		pages.append(fn)

	_say(0.95, "Salvando sons e artes…")
	var sounds := {}
	var vi := 0
	for key in [[180, 0], [181, 0], [182, 0], [190, 0], [191, 0]]:
		var k := "%d,%d" % key
		if snd.has(k):
			used_sounds["yy_%d" % vi] = k
			vi += 1
	for sname in used_sounds:
		var wav: PackedByteArray = snd.get(used_sounds[sname], PackedByteArray())
		if wav.size() > 44:
			var f := FileAccess.open(out_dir + "sfx/" + sname + ".wav", FileAccess.WRITE)
			if f:
				f.store_buffer(wav)
				f.close()
				sounds[sname] = "sfx/" + sname + ".wav"
	var arts := _save_arts(out_dir)

	var labels := {}
	var movelist := []
	for role in ["l1", "l2", "l3", "l4", "air", "heavy", "special", "ultimate"]:
		if plan.has(role) and anims.has(role):
			var st_no: int = plan[role].get("state", -1)
			var cmd := _command_text(st_no)
			movelist.append({"key": role, "state": st_no, "input": cmd})
			if role in ["heavy", "special", "ultimate"]:
				labels[role] = _role_label(role, st_no, cmd)
	var data := {
		"id": id, "name": name, "color": "#c08aff", "imported": true, "source": "mugen", "pixel": true,
		"author": String(info.get("author", "")),
		"stats": {"hp": 1000, "walk": 210, "run": 450, "jump": 800, "weight": 1.0},
		"labels": labels, "movelist": movelist, "pages": pages, "arts": arts, "video": null,
		"sounds": sounds, "anims": anims,
	}
	var jf := FileAccess.open(out_dir + "fighter.json", FileAccess.WRITE)
	jf.store_string(JSON.stringify(data))
	jf.close()
	_register(id, name)
	_say(1.0, "Pronto! %s foi importado." % name)
	return {"ok": true, "id": id, "name": name, "error": ""}


func _fail(msg: String) -> Dictionary:
	_say(1.0, "Erro: " + msg)
	if files:
		files.close()
	return {"ok": false, "id": "", "name": "", "error": msg}


# ------------------------------------------------------------------ golpes acionados por comando
func _find_entries() -> void:
	var st: Dictionary = states.get(-1, {})
	var seen := {}
	for c in st.get("controllers", []):
		if String(c["type"]) != "changestate":
			continue
		var v: Variant = MugenSim.num(c["params"].get("value"), null)
		if v == null:
			continue
		var sn := int(v)
		var cmds := []
		var re := RegEx.create_from_string("(?i)command\\s*=\\s*\"([^\"]+)\"")
		for tr in c["triggers"]:
			for m in re.search_all(String(tr[1])):
				if not cmds.has(m.get_string(1)):
					cmds.append(m.get_string(1))
		if not states.has(sn) or seen.has(sn):
			continue
		seen[sn] = true
		entries.append({"state": sn, "commands": cmds})
	# Muitos personagens escolhem o golpe por variáveis (ex.: um helper guarda o golpe de cada
	# botão), então o [Statedef -1] não lista tudo. Completa com os estados "de raiz" das faixas
	# padrão (200-699 normais, 1000-4999 especiais/supers) que têm animação e algum ataque.
	var conts := _continuations()
	entries = entries.filter(func(e: Dictionary) -> bool: return not conts.has(int(e["state"])))
	var attack_entries := entries.filter(func(e: Dictionary) -> bool: return _has_attack(int(e["state"]), 0))
	if attack_entries.size() < 6:
		var keys := states.keys()
		keys.sort()
		for sn in keys:
			var n := int(sn)
			if seen.has(n) or conts.has(n) or not ((n >= 200 and n < 700) or (n >= 1000 and n < 5000)):
				continue
			var prm: Dictionary = states[n]["params"]
			if String(prm.get("type", "s")).strip_edges().to_lower() == "u":
				continue
			var an := String(prm.get("anim", "")).strip_edges().to_lower()
			var av: Variant = MugenSim.num(an, null)
			var anim_no := n if an == "stateno" else (int(av) if av != null else -1)
			if not air.has(anim_no):
				continue
			if _has_attack(n, 0):
				seen[n] = true
				entries.append({"state": n, "commands": []})


## Estados que só existem como continuação de outro golpe (ex.: 1000 -> 1001 ao acertar).
func _continuations() -> Dictionary:
	var out := {}
	for sn in states:
		var n := int(sn)
		if n < 0:
			continue
		for c in states[sn]["controllers"]:
			if String(c["type"]) != "changestate":
				continue
			var v: Variant = MugenSim.num(c["params"].get("value"), null)
			if v != null and int(v) > n and int(v) < n + 50:
				out[int(v)] = true
	return out


## Especial que lança algo para a frente (helper com VelSet x > 0 ou Projectile).
func _projectile_like(sn: int) -> bool:
	for c in states.get(sn, {}).get("controllers", []):
		var t := String(c["type"])
		if t == "projectile":
			return true
		if t == "helper":
			var h: Variant = MugenSim.num(c["params"].get("stateno"), null)
			if h == null or int(h) >= 30000:
				continue
			for c2 in states.get(int(h), {}).get("controllers", []):
				if String(c2["type"]) == "velset":
					var vx: Variant = MugenSim.num(c2["params"].get("x"), null)
					if vx != null and float(vx) > 0.5:
						return true
	return false


func _has_attack(sn: int, depth: int) -> bool:
	if depth > 2 or not states.has(sn):
		return false
	for c in states[sn]["controllers"]:
		var t := String(c["type"])
		if t == "hitdef" or t == "projectile":
			return true
		if t == "helper":
			var h: Variant = MugenSim.num(c["params"].get("stateno"), null)
			# helpers >= 30000 costumam ser efeitos genéricos (o simulador também os ignora)
			if h != null and int(h) != sn and int(h) < 30000 and _has_attack(int(h), depth + 1):
				return true
		if t == "changestate" and depth == 0:
			var v: Variant = MugenSim.num(c["params"].get("value"), null)
			if v != null and int(v) > sn and int(v) < sn + 50 and _has_attack(int(v), depth + 1):
				return true
	return false


## Duração (ticks) e estados seguintes (ex.: 1500 -> 1501 em t=120).
func _timeline(sn: int, cap: int) -> Dictionary:
	var follow := {}
	var t0 := 0
	var cur := sn
	for _step in 3:
		var st: Dictionary = states.get(cur, {})
		var prm := String(st.get("params", {}).get("anim", "stateno")).strip_edges().to_lower()
		var av: Variant = MugenSim.num(prm, null)
		var an := cur if (prm == "stateno" or av == null) else int(av)
		var action: Dictionary = air.get(an, {})
		var total := MugenSim.anim_total(action)
		var loops := MugenSim.anim_infinite(action) or int(action.get("loopstart", 0)) > 0
		var end_t := -1
		var nxt := -1
		for c in st.get("controllers", []):
			if String(c["type"]) != "changestate":
				continue
			var v: Variant = MugenSim.num(c["params"].get("value"), null)
			for tr in c["triggers"]:
				# só trocas que dependem apenas do tempo (ignora encadeamentos por acerto/comando)
				var s := String(tr[1]).to_lower().replace(" ", "").replace("(", "").replace(")", "")
				var m := RegEx.create_from_string("^time(>=|=)(\\d+)$").search(s)
				var at := -1
				if m:
					at = int(m.get_string(2))
				elif s == "!animtime" or s == "animtime=0":
					at = total
				if at > 0 and (end_t < 0 or at < end_t):
					end_t = at
					nxt = int(v) if v != null else -1
		if end_t < 0:
			end_t = total if (total > 0 and not loops) else 90
		if nxt < 0 or nxt in [0, 11, 20, 50, 51, 52] or nxt == cur or not states.has(nxt):
			t0 += end_t
			break
		t0 += end_t
		follow[t0] = nxt
		cur = nxt
		if t0 >= cap:
			break
	return {"ticks": mini(maxi(t0, 6), cap), "follow": follow}


func _plan() -> Dictionary:
	var p := {}
	p["idle"] = {"action": 0, "loop": true}
	p["walk"] = {"action": _first([20, 21, 0]), "loop": true}
	p["run"] = {"action": _first([100, 20, 0]), "loop": true}
	p["dash"] = {"action": _first([100, 105, 20, 0]), "loop": true}
	p["jump"] = {"action": _first([41, 42, 40, 44, 0]), "loop": true}
	p["jump_squat"] = {"action": _first([40, 41, 0])}
	p["hurt"] = {"seq": _existing([5000, 5005]), "fallback": 0}
	p["hurt2"] = {"seq": _existing([5010, 5015]), "fallback": 0}
	p["air_hurt"] = {"seq": _existing([5030, 5035, 5050]), "loop": true, "fallback": 0}
	p["knockdown"] = {"seq": _existing([5100, 5110]), "hold": 24, "fallback": 0}
	p["getup"] = {"action": _first([5120, 0])}
	p["guard"] = {"action": _first([120, 130, 0])}
	p["die"] = {"seq": _existing([5100, 5110]), "hold": 40, "fallback": 0}
	p["win"] = {"action": _first([181, 180, 182, 0])}
	p["charge"] = {"action": 0, "loop": true}

	var normals := []
	var airs := []
	var specials := []
	var supers := []
	for e in entries:
		var sn: int = e["state"]
		if not _has_attack(sn, 0):
			continue
		if sn >= 200 and sn < 600:
			normals.append(sn)
		elif sn >= 600 and sn < 700:
			airs.append(sn)
		elif sn >= 1000 and sn < 3000:
			specials.append(sn)
		elif sn >= 3000 and sn < 10000:
			supers.append(sn)
	normals.sort()
	specials.sort()
	supers.sort()
	# combo: golpes em pé (200-399) primeiro, depois agachados
	var standing := normals.filter(func(s: int) -> bool: return s < 400)
	var chain: Array = standing if standing.size() >= 2 else normals
	var light := [
		{"dmg": 40, "kind": "light", "hitstun": 0.28, "knock": [140, 0]},
		{"dmg": 45, "kind": "light", "hitstun": 0.30, "knock": [160, 0]},
		{"dmg": 50, "kind": "light", "hitstun": 0.34, "knock": [180, 0]},
		{"dmg": 70, "kind": "light", "hitstun": 0.5, "knock": [520, -380], "launch": true},
	]
	var n_chain := mini(chain.size(), 4)
	for i in n_chain:
		var mv: Dictionary = light[i].duplicate(true)
		if i == n_chain - 1:
			mv = light[3].duplicate(true)
		p["l%d" % (i + 1)] = {"state": chain[i], "move": mv}
	if n_chain == 0:
		p["l1"] = {"action": 0, "move": light[0]}
	if not airs.is_empty():
		p["air"] = {"state": airs[0], "move": {"dmg": 55, "kind": "air", "hitstun": 0.35, "knock": [220, 120]}}
	var pool := specials.duplicate()
	if pool.is_empty():
		pool = supers.duplicate()
	if pool.size() > 0:
		var tl := _timeline(pool[0], 90)
		p["heavy"] = {"state": pool[0], "ticks": tl["ticks"], "follow": tl["follow"], "step": 3,
			"move": {"dmg": 110, "kind": "heavy", "hitstun": 0.6, "knock": [300, -700], "launch": true}}
	if pool.size() > 1:
		# prefere um especial com projétil/helper para o Jutsu 2
		var pick: int = pool[1]
		for s in pool.slice(1):
			if _projectile_like(s):
				pick = s
				break
		var tl2 := _timeline(pick, 150)
		p["special"] = {"state": pick, "ticks": tl2["ticks"], "follow": tl2["follow"], "step": 3, "merge": 10,
			"move": {"dmg": 170, "kind": "special", "cost": 1, "hitstun": 0.5, "knock": [260, -300], "launch": true}}
	var ult := -1
	for s in supers:
		if _timeline(s, 400)["ticks"] <= 260:
			ult = s
			break
	if ult < 0 and pool.size() > 2:
		ult = pool[-1]
	if ult < 0 and supers.size() > 0:
		ult = supers[0]
	if ult >= 0:
		var tl3 := _timeline(ult, 200)
		p["ultimate"] = {"state": ult, "ticks": tl3["ticks"], "follow": tl3["follow"], "step": 3, "approach": true, "merge": 12,
			"move": {"dmg": 380, "kind": "ultimate", "cost": 3, "hitstun": 1.0, "knock": [420, -650], "launch": true, "unblockable": true}}
	return p


func _spawns(sn: int) -> bool:
	for c in states.get(sn, {}).get("controllers", []):
		if String(c["type"]) in ["helper", "projectile"]:
			return true
	return false


func _first(ids: Array) -> int:
	for i in ids:
		if air.has(i) and not (air[i]["frames"] as Array).is_empty():
			return i
	return 0


func _existing(ids: Array) -> Array:
	return ids.filter(func(i: int) -> bool: return air.has(i) and not (air[i]["frames"] as Array).is_empty())


# ------------------------------------------------------------------ montagem de uma animação
func _build_anim(a: Dictionary, up: float, scale: float, used_sounds: Dictionary) -> Dictionary:
	var step: int = a.get("step", 2)
	var sim := MugenSim.new(air, states)
	var ticks := 0
	if a.has("state"):
		ticks = a.get("ticks", 0)
		if ticks <= 0:
			ticks = _timeline(a["state"], 120)["ticks"]
		sim.run(a["state"], ticks, a.get("follow", {}))
	else:
		var act: Dictionary
		if a.has("seq"):
			var seq: Array = a["seq"]
			if seq.is_empty():
				seq = [int(a.get("fallback", 0))]
			act = {"frames": [], "loopstart": 0}
			for s in seq:
				for f in air[s]["frames"]:
					var f2: Dictionary = f.duplicate()
					if int(f2["time"]) < 0:
						f2["time"] = 30
					act["frames"].append(f2)
			if int(a.get("hold", 0)) > 0 and not (act["frames"] as Array).is_empty():
				act["frames"][-1]["time"] = maxi(int(act["frames"][-1]["time"]), int(a["hold"]))
		else:
			act = air.get(int(a["action"]), air[0])
		var key := 50000000 + air.size()
		air[key] = act
		ticks = maxi(MugenSim.anim_total(act), 1)
		if MugenSim.anim_infinite(act):
			ticks = 60
		sim.run(-999999, ticks, {}, key)
	var renders := []
	for t in range(0, ticks, step):
		renders.append(_render(sim.layers_at(t)))
	var x0 := 1e9
	var y0 := 1e9
	var x1 := -1e9
	var y1 := -1e9
	for r in renders:
		if r[0] == null:
			continue
		x0 = minf(x0, r[1])
		y0 = minf(y0, r[2])
		x1 = maxf(x1, r[1] + (r[0] as Image).get_width())
		y1 = maxf(y1, r[2] + (r[0] as Image).get_height())
	if x0 > x1:
		return {}
	var frames := []
	for r in renders:
		var img: Image = r[0]
		if img == null:
			frames.append({"p": -1, "r": [0, 0, 0, 0], "o": [0, 0]})
			continue
		var used := img.get_used_rect()
		if used.size.x <= 0 or used.size.y <= 0:
			frames.append({"p": -1, "r": [0, 0, 0, 0], "o": [0, 0]})
			continue
		var crop := img.get_region(used)
		var placed := _pack(crop)
		frames.append({"p": placed[0], "r": [placed[1], placed[2], crop.get_width(), crop.get_height()],
			"o": [int(r[1] - x0) + used.position.x, int(r[2] - y0) + used.position.y]})
	var entry := {
		"fps": snappedf(MugenSim.TICKS / step * float(a.get("speed", 1.0)), 0.001),
		"loop": bool(a.get("loop", false)),
		"scale": scale,
		"pivot": [-x0 * up, -y0 * up],
		"cell": [roundi((x1 - x0) * up), roundi((y1 - y0) * up)],
		"bounds": [roundi(x0 * up), roundi(y0 * up), roundi(x1 * up), roundi(y1 * up)],
		"frames": frames,
		"sounds": [],
	}
	var body := []
	var moves := false
	for t in range(0, ticks, step):
		var bx := snappedf(sim.root_x(t) * up, 0.1)
		body.append(bx)
		if absf(bx) > 15.0:
			moves = true
	if moves:
		entry["body"] = body
	for ev in sim.sounds:
		var k: String = ev["key"]
		if snd.has(k):
			var sname := "s_" + k.replace(",", "_")
			used_sounds[sname] = k
			(entry["sounds"] as Array).append({"f": mini(frames.size() - 1, int(ev["t"]) / step), "n": sname})
	if a.has("move"):
		entry["move"] = _move(a, sim, step, up, frames.size())
	return entry


func _move(a: Dictionary, sim: MugenSim, step: int, up: float, n_frames: int) -> Dictionary:
	var mv: Dictionary = (a["move"] as Dictionary).duplicate(true)
	var events := []
	var last_t := {}
	var only_proj := true
	var hits_sorted: Array = sim.hits.duplicate()
	hits_sorted.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x["t"] < y["t"])
	for h in hits_sorted:
		var boxes := sim.hit_boxes(h)
		if boxes.is_empty():
			continue
		var aid: int = h["actor"]["uid"]
		var cont: bool = last_t.get(aid, -10) == int(h["t"]) - 1
		if bool(h["actor"]["proj"]):
			only_proj = only_proj and true
		else:
			only_proj = false
		last_t[aid] = int(h["t"])
		if cont:
			continue
		events.append({"t": int(h["t"]), "boxes": boxes, "damage": maxf(float(h["damage"]), 1.0)})
	var merge: int = a.get("merge", 4)
	var hits := []
	for e in events:
		if not hits.is_empty() and int(e["t"]) - int(hits[-1]["t"]) < merge:
			(hits[-1]["boxes"] as Array).append_array(e["boxes"])
			hits[-1]["damage"] += e["damage"]
			continue
		hits.append(e.duplicate(true))
	if hits.is_empty():
		hits = [{"t": (n_frames / 2) * step, "boxes": [[0, -40, 40, 0]], "damage": 1.0}]
	var total := 0.0
	for h in hits:
		total += float(h["damage"])
	var out := []
	for i in hits.size():
		var h: Dictionary = hits[i]
		var bx0 := 1e9
		var by0 := 1e9
		var bx1 := -1e9
		var by1 := -1e9
		for b in h["boxes"]:
			bx0 = minf(bx0, b[0])
			by0 = minf(by0, b[1])
			bx1 = maxf(bx1, b[2])
			by1 = maxf(by1, b[3])
		var f := mini(n_frames - 1, int(h["t"]) / step)
		var item := {"f": f, "dmg": snappedf(float(mv["dmg"]) * float(h["damage"]) / total, 0.1),
			"box": [bx0 * up, by0 * up, bx1 * up, minf(by1, 4.0) * up], "final": i == hits.size() - 1}
		if not out.is_empty() and int(out[-1]["f"]) == f:
			var m: Dictionary = out[-1]
			m["dmg"] = snappedf(float(m["dmg"]) + float(item["dmg"]), 0.1)
			m["box"] = [minf(m["box"][0], item["box"][0]), minf(m["box"][1], item["box"][1]), maxf(m["box"][2], item["box"][2]), maxf(m["box"][3], item["box"][3])]
			m["final"] = item["final"]
		else:
			out.append(item)
	mv["hits"] = out
	if only_proj and not events.is_empty() and out.size() > 1:
		# projétil que acerta uma vez: cada janela leva o dano inteiro, mas só a primeira conta
		mv["single"] = true
		for o in out:
			o["dmg"] = float(mv["dmg"])
	if a.get("approach", false):
		var b0: Array = out[0]["box"]
		mv["approach"] = clampf((float(b0[0]) + float(b0[2])) / 2.0, 60.0, 520.0)
	return mv


# ------------------------------------------------------------------ desenho
## [Image|null, x0, y0]: camadas compostas; x0/y0 = canto superior esquerdo nas coordenadas do personagem.
func _render(items: Array) -> Array:
	var parts := []
	for it in items:
		var fr: Dictionary = it["frame"]
		if int(fr["group"]) < 0:
			continue
		var sp := _sprite(int(fr["group"]), int(fr["number"]), String(fr["flip"]), bool(it["add"]))
		if sp.is_empty():
			continue
		parts.append([sp["image"], roundi(float(it["x"]) - float(sp["ax"])), roundi(float(it["y"]) - float(sp["ay"]))])
	if parts.is_empty():
		return [null, 0, 0]
	var x0 := 1 << 30
	var y0 := 1 << 30
	var x1 := -(1 << 30)
	var y1 := -(1 << 30)
	for p in parts:
		x0 = mini(x0, p[1])
		y0 = mini(y0, p[2])
		x1 = maxi(x1, p[1] + (p[0] as Image).get_width())
		y1 = maxi(y1, p[2] + (p[0] as Image).get_height())
	if x1 - x0 > 4096 or y1 - y0 > 4096:
		return [null, 0, 0]
	var canvas := Image.create(maxi(1, x1 - x0), maxi(1, y1 - y0), false, Image.FORMAT_RGBA8)
	for p in parts:
		var im: Image = p[0]
		canvas.blend_rect(im, Rect2i(Vector2i.ZERO, im.get_size()), Vector2i(p[1] - x0, p[2] - y0))
	return [canvas, x0, y0]


func _sprite(g: int, n: int, flip: String, additive: bool) -> Dictionary:
	var key := "%d,%d,%s,%s" % [g, n, flip, additive]
	if _sprite_cache.has(key):
		return _sprite_cache[key]
	var base := sff.sprite(g, n)
	if base.is_empty():
		_sprite_cache[key] = {}
		return {}
	var im: Image = (base["image"] as Image).duplicate()
	var ax: int = base["ax"]
	var ay: int = base["ay"]
	if flip.contains("H"):
		im.flip_x()
		ax = im.get_width() - ax
	if flip.contains("V"):
		im.flip_y()
		ay = im.get_height() - ay
	if additive:
		_add_to_alpha(im)
	else:
		_mask_white(im)
	var res := {"image": im, "ax": ax, "ay": ay}
	_sprite_cache[key] = res
	return res


## Brilho aditivo vira transparência pela luminância.
static func _add_to_alpha(im: Image) -> void:
	var d := im.get_data()
	for i in range(0, d.size(), 4):
		var lum := maxi(d[i], maxi(d[i + 1], d[i + 2]))
		d[i + 3] = d[i + 3] * lum / 255
	im.set_data(im.get_width(), im.get_height(), false, Image.FORMAT_RGBA8, d)


## Silhueta branca (mistura subtrativa no MUGEN) vira cor escura.
static func _mask_white(im: Image) -> void:
	var d := im.get_data()
	var any := false
	for i in range(0, d.size(), 4):
		if d[i + 3] > 0:
			any = true
			if d[i] < 231 or d[i + 1] < 231 or d[i + 2] < 231:
				return
	if not any:
		return
	for i in range(0, d.size(), 4):
		if d[i + 3] > 0:
			d[i] = MASK_COLOR.r8
			d[i + 1] = MASK_COLOR.g8
			d[i + 2] = MASK_COLOR.b8
			d[i + 3] = int(d[i + 3] * 0.92)
	im.set_data(im.get_width(), im.get_height(), false, Image.FORMAT_RGBA8, d)


func _pack(im: Image) -> Array:
	var w := im.get_width()
	var h := im.get_height()
	if w + PAD > PAGE or h + PAD > PAGE:
		var k := float(PAGE - PAD * 2) / maxf(w, h)
		im.resize(maxi(1, int(w * k)), maxi(1, int(h * k)), Image.INTERPOLATE_NEAREST)
		w = im.get_width()
		h = im.get_height()
	for i in _pages.size():
		var pos: Variant = _fit(_pages[i], w, h)
		if pos != null:
			(_pages[i]["img"] as Image).blit_rect(im, Rect2i(0, 0, w, h), pos)
			return [i, pos.x, pos.y]
	_pages.append({"img": Image.create(PAGE, PAGE, false, Image.FORMAT_RGBA8), "x": 0, "y": 0, "row_h": 0, "used_h": 0})
	var i2 := _pages.size() - 1
	var pos2: Vector2i = _fit(_pages[i2], w, h)
	(_pages[i2]["img"] as Image).blit_rect(im, Rect2i(0, 0, w, h), pos2)
	return [i2, pos2.x, pos2.y]


static func _fit(p: Dictionary, w: int, h: int) -> Variant:
	if int(p["x"]) + w + PAD > PAGE:
		p["x"] = 0
		p["y"] = int(p["y"]) + int(p["row_h"]) + PAD
		p["row_h"] = 0
	if int(p["y"]) + h + PAD > PAGE:
		return null
	var pos := Vector2i(p["x"], p["y"])
	p["x"] = int(p["x"]) + w + PAD
	p["row_h"] = maxi(int(p["row_h"]), h)
	p["used_h"] = maxi(int(p["used_h"]), int(p["y"]) + h)
	return pos


func _save_arts(out_dir: String) -> Dictionary:
	var arts := {}
	var port := sff.sprite(9000, 1)
	if port.is_empty():
		port = sff.sprite(9000, 0)
	if not port.is_empty():
		var im: Image = (port["image"] as Image).duplicate()
		var k := maxi(1, roundi(480.0 / maxf(im.get_width(), im.get_height())))
		im.resize(im.get_width() * k, im.get_height() * k, Image.INTERPOLATE_NEAREST)
		for key in ["portrait", "closeup"]:
			im.save_png(out_dir + key + ".png")
			arts[key] = key + ".png"
	# corpo inteiro: último quadro da pose de vitória (ou parado), ampliado
	for act in [181, 180, 182, 0]:
		if not air.has(act) or (air[act]["frames"] as Array).is_empty():
			continue
		var fr: Dictionary = air[act]["frames"][-1]
		var r := _render([{"frame": fr, "x": fr["x"], "y": fr["y"], "add": false, "z": 0}])
		if r[0] == null:
			continue
		var img: Image = r[0]
		var used := img.get_used_rect()
		if used.size.y <= 0:
			continue
		img = img.get_region(used)
		var k2 := maxi(1, roundi(420.0 / img.get_height()))
		img.resize(img.get_width() * k2, img.get_height() * k2, Image.INTERPOLATE_NEAREST)
		img.save_png(out_dir + "full.png")
		arts["full"] = "full.png"
		break
	if not arts.has("portrait") and arts.has("full"):
		for key in ["portrait", "closeup"]:
			DirAccess.copy_absolute(out_dir + "full.png", out_dir + key + ".png")
			arts[key] = key + ".png"
	return arts


# ------------------------------------------------------------------ nomes e registro
func _command_text(sn: int) -> String:
	for e in entries:
		if int(e["state"]) == sn:
			var out := []
			for c in e["commands"]:
				var seq: String = commands.get(c, "")
				out.append(_pretty_cmd(seq) if seq != "" else String(c))
			return " / ".join(out.slice(0, 2))
	return ""


static func _pretty_cmd(seq: String) -> String:
	var s := seq.replace("~", "").replace("$", "").replace("/", "").replace(" ", "")
	var map := {"DF": "↘", "DB": "↙", "UF": "↗", "UB": "↖", "D": "↓", "F": "→", "B": "←", "U": "↑"}
	var out := []
	for tok in s.split(","):
		var t := tok.strip_edges()
		var plus := t.split("+")
		var parts := []
		for q in plus:
			parts.append(map.get(q, q.to_upper()))
		out.append("+".join(parts))
	return " ".join(out)


func _role_label(role: String, sn: int, cmd: String) -> String:
	var base: String = {"heavy": "Especial", "special": "Especial", "ultimate": "Super"}[role]
	return "%s %d" % [base, sn] + ("  (%s)" % cmd if cmd != "" else "")


static func _pretty(anim_name: String) -> String:
	return {"l1": "ataque 1", "l2": "ataque 2", "l3": "ataque 3", "l4": "ataque 4", "air": "ataque aéreo",
		"heavy": "jutsu 1", "special": "jutsu 2", "ultimate": "ougi"}.get(anim_name, anim_name)


static func _make_id(name: String) -> String:
	var slug := ""
	for ch in name.to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			slug += ch
		elif slug != "" and not slug.ends_with("_"):
			slug += "_"
	slug = slug.trim_suffix("_")
	if slug == "":
		slug = "personagem"
	var id := "m_" + slug
	var n := 2
	while DirAccess.dir_exists_absolute(OUT_ROOT + id) or FileAccess.file_exists("res://assets/fighters/%s/fighter.json" % id):
		id = "m_%s_%d" % [slug, n]
		n += 1
	return id


static func _register(id: String, name: String) -> void:
	var list := imported_list()
	list.append({"id": id, "name": name})
	var f := FileAccess.open(OUT_ROOT + "index.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(list))
	f.close()


static func imported_list() -> Array:
	var path := OUT_ROOT + "index.json"
	if not FileAccess.file_exists(path):
		return []
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var out := []
	if v is Array:
		for e in v:
			if e is Dictionary and FileAccess.file_exists(OUT_ROOT + String(e.get("id", "")) + "/fighter.json"):
				out.append(e)
	return out


static func remove_imported(id: String) -> void:
	var dir := OUT_ROOT + id
	_rm_rf(dir)
	var list := imported_list().filter(func(e: Dictionary) -> bool: return String(e["id"]) != id)
	var f := FileAccess.open(OUT_ROOT + "index.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(list))
	f.close()


static func _rm_rf(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_rm_rf(path + "/" + sub)
	DirAccess.remove_absolute(path)
