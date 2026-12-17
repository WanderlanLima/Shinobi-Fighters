class_name MugenSim
extends RefCounted
## Simula a linha do tempo de um estado MUGEN (animação + Explod + Helper + HitDef + PlaySnd),
## como tools/mugen_compose.py. Entende os gatilhos comuns: !time, time = N, time = [a,b],
## time % N = 0, time >= N, time <= N, animelem = K (só no 1º tick do elemento), 1, !movecontact.

const TICKS := 60.0
const MAX_HELPER_TICKS := 150

var air: Dictionary
var states: Dictionary
var actors: Array = []
var roots: Array = []
var layers: Array = [] # explods: {anim, x, y, start, remove, add, z}
var hits: Array = [] # {t, actor, damage}
var sounds: Array = [] # {t, key}
var _uid := 0

static var _re_rand := RegEx.create_from_string("(?i)random\\s*%\\s*(\\d+)")
static var _re_letters := RegEx.create_from_string("[a-zA-Z_]")
static var _re_snd := RegEx.create_from_string("(?i)^\\s*s?\\s*(\\d+)\\s*,\\s*(\\d+)")
static var _num_cache := {}


func _init(air_actions: Dictionary, cns_states: Dictionary) -> void:
	air = air_actions
	states = cns_states


# ------------------------------------------------------------------ animação
static func anim_total(action: Dictionary) -> int:
	var t := 0
	for f in action.get("frames", []):
		t += maxi(int(f["time"]), 1)
	return t


static func anim_infinite(action: Dictionary) -> bool:
	for f in action.get("frames", []):
		if int(f["time"]) < 0:
			return true
	return false


## [índice, frame] da animação no tick t (repete a partir de loopstart).
static func frame_at(action: Dictionary, t: int) -> Array:
	var frames: Array = action.get("frames", [])
	if frames.is_empty():
		return [0, null]
	var acc := 0
	for i in frames.size():
		var d := int(frames[i]["time"])
		if d < 0:
			return [i, frames[i]]
		d = maxi(d, 1)
		if t < acc + d:
			return [i, frames[i]]
		acc += d
	var ls := int(action.get("loopstart", 0))
	var loop_len := 0
	for i in range(ls, frames.size()):
		loop_len += maxi(int(frames[i]["time"]), 1)
	loop_len = maxi(loop_len, 1)
	var t2 := (t - acc) % loop_len
	acc = 0
	for i in range(ls, frames.size()):
		var d2 := maxi(int(frames[i]["time"]), 1)
		if t2 < acc + d2:
			return [i, frames[i]]
		acc += d2
	return [frames.size() - 1, frames[-1]]


# ------------------------------------------------------------------ expressões
static func num(expr: Variant, fallback: Variant = 0.0) -> Variant:
	if expr == null:
		return fallback
	var e := String(expr).strip_edges()
	if _num_cache.has(e):
		return _num_cache[e]
	var e2 := _re_rand.sub(e, "($1/2)", true)
	e2 = e2.replace("(random)", "500")
	var res: Variant = null
	if not _re_letters.search(e2):
		var ex := Expression.new()
		if ex.parse(e2) == OK:
			var v: Variant = ex.execute()
			if not ex.has_execute_failed() and (v is float or v is int):
				res = float(v)
	_num_cache[e] = res
	return res


static func split_args(s: String) -> Array:
	var out := []
	var depth := 0
	var cur := ""
	for ch in s:
		if ch == "(":
			depth += 1
		elif ch == ")":
			depth -= 1
		if ch == "," and depth == 0:
			out.append(cur.strip_edges())
			cur = ""
		else:
			cur += ch
	out.append(cur.strip_edges())
	return out


static func pair(expr: Variant) -> Variant:
	if expr == null:
		return Vector2.ZERO
	var parts := split_args(String(expr))
	var a: Variant = num(parts[0], null) if parts.size() > 0 else null
	var b: Variant = num(parts[1], null) if parts.size() > 1 else 0.0
	if a == null or b == null:
		return null
	return Vector2(a, b)


## Gatilho pré-analisado: [[átomos AND] OR ...]. Átomo: [tipo, a, b]
static func _parse_trigger(v: String) -> Array:
	var groups := []
	var s := v.to_lower().replace(" ", "").replace("\t", "")
	for orpart in s.split("||"):
		var atoms := []
		for andpart in orpart.replace("&&", "&").split("&"):
			var c := andpart.strip_edges()
			while c.begins_with("(") and c.ends_with(")"):
				c = c.substr(1, c.length() - 2)
			if c == "":
				continue
			atoms.append(_atom(c))
		groups.append(atoms)
	return groups


static func _atom(c: String) -> Array:
	if c == "1" or c == "true":
		return ["true"]
	if c == "!time" or c == "time=0":
		return ["eq", 0]
	if c in ["!movecontact", "movecontact=0", "!movehit", "movehit=0"]:
		return ["true"]
	var r := RegEx.create_from_string("^time=\\[(\\d+),(\\d+)\\]$").search(c)
	if r:
		return ["range", int(r.get_string(1)), int(r.get_string(2))]
	r = RegEx.create_from_string("^time%(\\d+)=(\\d+)$").search(c)
	if r:
		return ["mod", int(r.get_string(1)), int(r.get_string(2))]
	r = RegEx.create_from_string("^time(>=|<=|=|>|<)(\\d+)$").search(c)
	if r:
		return ["cmp", r.get_string(1), int(r.get_string(2))]
	r = RegEx.create_from_string("^animelem=(\\d+)$").search(c)
	if r:
		return ["elem", int(r.get_string(1))]
	for p in ["numhelper", "power", "var(", "fvar(", "roundstate", "life", "alive", "ailevel"]:
		if c.begins_with(p):
			return ["true"]
	return ["false"]


static func _eval_atom(a: Array, t: int, elem: int, elem_start: bool) -> bool:
	match a[0]:
		"true":
			return true
		"eq":
			return t == a[1]
		"range":
			return t >= a[1] and t <= a[2]
		"mod":
			return t % int(a[1]) == int(a[2])
		"cmp":
			match a[1]:
				">=":
					return t >= a[2]
				"<=":
					return t <= a[2]
				"=":
					return t == a[2]
				">":
					return t > a[2]
				"<":
					return t < a[2]
		"elem":
			return elem == a[1] and elem_start
	return false


static func _trigger_ok(ctrl: Dictionary, t: int, elem: int, elem_start: bool) -> bool:
	if not ctrl.has("_t"):
		var alls := []
		var groups := {}
		for tr in ctrl["triggers"]:
			var parsed := _parse_trigger(String(tr[1]))
			if tr[0] == "triggerall":
				alls.append(parsed)
			else:
				if not groups.has(tr[0]):
					groups[tr[0]] = []
				(groups[tr[0]] as Array).append(parsed)
		ctrl["_t"] = [alls, groups.values()]
	var alls2: Array = ctrl["_t"][0]
	var groups2: Array = ctrl["_t"][1]
	for e in alls2:
		if not _eval(e, t, elem, elem_start):
			return false
	if groups2.is_empty():
		return not alls2.is_empty()
	for g in groups2:
		var ok := true
		for e in g:
			if not _eval(e, t, elem, elem_start):
				ok = false
				break
		if ok:
			return true
	return false


static func _eval(expr: Array, t: int, elem: int, elem_start: bool) -> bool:
	for group in expr:
		var ok := true
		for a in group:
			if not _eval_atom(a, t, elem, elem_start):
				ok = false
				break
		if ok:
			return true
	return false


# ------------------------------------------------------------------ simulação
func _new_actor(state_no: int, x: float, y: float, start: int, depth: int, anim_no: int = -1) -> Dictionary:
	var st: Dictionary = states.get(state_no, {"params": {}, "controllers": []})
	var a := anim_no
	if a < 0:
		var prm := String(st["params"].get("anim", "stateno")).strip_edges().to_lower()
		var v: Variant = num(prm, null)
		a = state_no if (prm == "stateno" or v == null) else int(v)
	var action: Dictionary = air.get(a, {"frames": []})
	var alive := start + (MAX_HELPER_TICKS if depth > 0 else 1000000000)
	if depth > 0 and not anim_infinite(action) and anim_total(action) > 0 and int(action.get("loopstart", 0)) == 0 and (action["frames"] as Array).size() > 1:
		alive = mini(alive, start + anim_total(action) + 60)
	_uid += 1
	return {"state": state_no, "st": st, "anim": a, "action": action, "x": x, "y": y, "vx": 0.0, "vy": 0.0,
		"start": start, "depth": depth, "alive_until": alive, "trail": {}, "uid": _uid, "proj": false}


func run(state_no: int, duration: int, follow: Dictionary = {}, root_anim: int = -1) -> void:
	layers.clear()
	hits.clear()
	sounds.clear()
	var root := _new_actor(state_no, 0.0, 0.0, 0, 0, root_anim)
	roots = [root]
	actors = [root]
	for t in duration:
		if follow.has(t):
			root["alive_until"] = t - 1
			root = _new_actor(int(follow[t]), root["x"], root["y"], t, 0)
			roots.append(root)
			actors.append(root)
		for a in actors.duplicate():
			var lt: int = t - int(a["start"])
			if lt < 0 or t > int(a["alive_until"]):
				continue
			var fa := frame_at(a["action"], lt)
			var elem: int = fa[0] + 1
			var es: bool = lt == 0 or frame_at(a["action"], lt - 1)[0] != fa[0]
			for c in a["st"]["controllers"]:
				if _trigger_ok(c, lt, elem, es):
					_apply(c, a, t)
			a["x"] += a["vx"]
			if int(a["depth"]) > 0:
				a["y"] += a["vy"]
			(a["trail"] as Dictionary)[t] = Vector2(a["x"], a["y"])


func _apply(c: Dictionary, a: Dictionary, t: int) -> void:
	var p: Dictionary = c["params"]
	match String(c["type"]):
		"velset":
			var x: Variant = num(p.get("x"), null)
			if x != null:
				a["vx"] = x
			var y: Variant = num(p.get("y"), null)
			if y != null:
				a["vy"] = y
		"posadd":
			var x2: Variant = num(p.get("x"), null)
			if x2 != null:
				a["x"] += x2
		"explod":
			if not String(p.get("postype", "p1")).to_lower() in ["p1", "front"] or layers.size() > 3000:
				return
			var an: Variant = num(String(p.get("anim", "")).lstrip("Ff"), null)
			var pos: Variant = pair(p.get("pos", "0,0"))
			if an == null or pos == null or not air.has(int(an)):
				return
			var act: Dictionary = air[int(an)]
			var rem: Variant = num(p.get("removetime", "-2"), null)
			if rem == null or rem < 0:
				rem = anim_total(act) if (not anim_infinite(act) and anim_total(act) > 0) else 60
			layers.append({"anim": int(an), "x": a["x"] + pos.x, "y": a["y"] + pos.y, "start": t, "remove": t + int(rem),
				"add": String(p.get("trans", "")).to_lower().contains("add"), "z": num(p.get("sprpriority", "0"), 0.0)})
		"helper":
			var sn: Variant = num(p.get("stateno"), null)
			var hpos: Variant = pair(p.get("pos", "0,0"))
			if sn == null or hpos == null or String(p.get("postype", "p1")).to_lower() != "p1":
				return
			if int(a["depth"]) >= 2 or not states.has(int(sn)) or int(sn) >= 30000:
				return
			actors.append(_new_actor(int(sn), a["x"] + hpos.x, a["y"] + hpos.y, t + 1, int(a["depth"]) + 1))
		"projectile":
			# projétil: anda em linha reta com a animação projanim; acerta uma vez (projhits = 1)
			var pa: Variant = num(p.get("projanim"), null)
			var off: Variant = pair(p.get("offset", "0,0"))
			var vel: Variant = pair(p.get("velocity", "0,0"))
			if pa == null or off == null or not air.has(int(pa)) or int(a["depth"]) >= 2:
				return
			var pr := _new_actor(-1, a["x"] + off.x, a["y"] + off.y, t + 1, int(a["depth"]) + 1, int(pa))
			pr["vx"] = vel.x if vel != null else 3.0
			pr["vy"] = vel.y if vel != null else 0.0
			var rt: Variant = num(p.get("projremovetime", "-1"), -1.0)
			pr["alive_until"] = t + 1 + (int(rt) if rt != null and rt > 0 else 90)
			pr["proj"] = true
			actors.append(pr)
			var pdmg: Variant = num(split_args(String(p.get("damage", "0")))[0], 0.0)
			for k in range(4, int(pr["alive_until"]) - t, 6):
				hits.append({"t": t + k, "actor": pr, "damage": float(pdmg) if pdmg != null else 0.0})
		"hitdef":
			var dmg: Variant = num(split_args(String(p.get("damage", "0")))[0], 0.0)
			hits.append({"t": t, "actor": a, "damage": float(dmg) if dmg != null else 0.0})
		"playsnd":
			var m := _re_snd.search(String(p.get("value", "")))
			if m:
				sounds.append({"t": t, "key": "%s,%s" % [m.get_string(1), m.get_string(2)]})
		"destroyself":
			a["alive_until"] = t
		"changestate":
			if int(a["depth"]) > 0:
				a["alive_until"] = t


# ------------------------------------------------------------------ consulta
func actor_frame(a: Dictionary, t: int) -> Variant:
	if t < int(a["start"]) or t > int(a["alive_until"]) or not (a["trail"] as Dictionary).has(t):
		return null
	return frame_at(a["action"], t - int(a["start"]))[1]


## [{frame, x, y, add, z}] no tick t, em coordenadas do personagem no início do golpe.
func layers_at(t: int) -> Array:
	var out := []
	for a in actors:
		var fr: Variant = actor_frame(a, t)
		if fr != null:
			var p: Vector2 = a["trail"][t]
			out.append({"frame": fr, "x": p.x + fr["x"], "y": p.y + fr["y"], "add": String(fr["blend"]).begins_with("A"), "z": 1 if int(a["depth"]) == 0 else 2})
	for L in layers:
		if t >= int(L["start"]) and t < int(L["remove"]):
			var fr2: Variant = frame_at(air[L["anim"]], t - int(L["start"]))[1]
			if fr2 != null:
				out.append({"frame": fr2, "x": L["x"] + fr2["x"], "y": L["y"] + fr2["y"], "add": L["add"] or String(fr2["blend"]).begins_with("A"), "z": 3 + float(L["z"])})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["z"] < b["z"])
	return out


func hit_boxes(h: Dictionary) -> Array:
	var a: Dictionary = h["actor"]
	var t: int = h["t"]
	var fr: Variant = actor_frame(a, t)
	if fr == null:
		return []
	var p: Vector2 = a["trail"].get(t, Vector2(a["x"], a["y"]))
	var boxes: Array = fr.get("clsn1", [])
	if boxes.is_empty() and int(a["depth"]) > 0:
		boxes = fr.get("clsn2", [])
	var out := []
	for b in boxes:
		out.append([b[0] + p.x, b[1] + p.y, b[2] + p.x, b[3] + p.y])
	return out


func root_x(t: int) -> float:
	for i in range(roots.size() - 1, -1, -1):
		var tr: Dictionary = roots[i]["trail"]
		if tr.has(t):
			return tr[t].x
	return 0.0
