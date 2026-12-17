class_name MugenFiles
extends RefCounted
## Leitura de personagens MUGEN dentro do jogo: ZIP, DEF, AIR (com Clsn), CNS/CMD, SND e
## SFF v1 (PCX) / v2 (PNG, RLE8, RLE5, LZ5). Mesmo formato do tools/mugen.py.

var _zip: ZIPReader
var _paths := {} # caminho em minúsculas -> caminho real no ZIP


## Abre o ZIP e devolve o caminho do .def principal (ou "" se não achar).
func open_zip(path: String) -> String:
	_zip = ZIPReader.new()
	if _zip.open(path) != OK:
		return ""
	var defs: Array[String] = []
	for f in _zip.get_files():
		_paths[f.to_lower()] = f
		if f.to_lower().ends_with(".def") and not f.get_file().to_lower().begins_with("ending") and not f.get_file().to_lower().begins_with("intro"):
			defs.append(f)
	if defs.is_empty():
		return ""
	# o .def mais raso e com mais arquivos ao lado é o do personagem
	defs.sort_custom(func(a: String, b: String) -> bool: return a.count("/") < b.count("/"))
	return defs[0]


func close() -> void:
	if _zip:
		_zip.close()
		_zip = null


func read(rel_from: String, rel: String) -> PackedByteArray:
	var base := rel_from.get_base_dir()
	var p := (base + "/" + rel.replace("\\", "/")).simplify_path() if base != "" else rel.replace("\\", "/").simplify_path()
	var real: String = _paths.get(p.to_lower(), "")
	if real == "":
		# alguns pacotes trazem caminhos relativos à raiz
		real = _paths.get(rel.replace("\\", "/").to_lower(), "")
	if real == "":
		return PackedByteArray()
	return _zip.read_file(real)


func read_text(rel_from: String, rel: String) -> String:
	var b := read(rel_from, rel)
	return _latin1(b)


static func _latin1(b: PackedByteArray) -> String:
	var s := b.get_string_from_utf8()
	if s.length() == 0 and b.size() > 0:
		s = b.get_string_from_ascii()
	return s


# ------------------------------------------------------------------ DEF
static func parse_def(text: String) -> Dictionary:
	var out := {"info": {}, "files": {}}
	var section := ""
	for raw in text.split("\n"):
		var line := raw.split(";")[0].strip_edges()
		if line.begins_with("["):
			section = line.trim_prefix("[").trim_suffix("]").strip_edges().to_lower()
			continue
		var eq := line.find("=")
		if eq < 0:
			continue
		var k := line.substr(0, eq).strip_edges().to_lower()
		var v := line.substr(eq + 1).strip_edges().trim_prefix("\"").trim_suffix("\"")
		if section == "files":
			out["files"][k] = v.replace("\\", "/")
		elif section == "info":
			out["info"][k] = v
	return out


# ------------------------------------------------------------------ AIR
static func parse_air(text: String) -> Dictionary:
	var actions := {}
	var cur: Dictionary = {}
	var defaults := {"1": [], "2": []}
	var pending := {"1": null, "2": null}
	var pend_def := {"1": false, "2": false}
	var re_action := RegEx.create_from_string("(?i)^\\[\\s*begin\\s+action\\s+(-?\\d+)\\s*\\]")
	var re_hdr := RegEx.create_from_string("(?i)^clsn([12])(default)?\\s*:\\s*(\\d+)")
	var re_box := RegEx.create_from_string("(?i)^clsn([12])\\s*\\[\\s*\\d+\\s*\\]\\s*=\\s*(.+)$")
	for raw in text.split("\n"):
		var line := raw.split(";")[0].strip_edges()
		if line == "":
			continue
		var m := re_action.search(line)
		if m:
			cur = {"frames": [], "loopstart": 0}
			actions[int(m.get_string(1))] = cur
			defaults = {"1": [], "2": []}
			pending = {"1": null, "2": null}
			continue
		if cur.is_empty():
			continue
		m = re_hdr.search(line)
		if m:
			var kind := m.get_string(1)
			pending[kind] = []
			pend_def[kind] = m.get_string(2) != ""
			if pend_def[kind]:
				defaults[kind] = pending[kind]
			continue
		m = re_box.search(line)
		if m:
			var kind2 := m.get_string(1)
			var v := m.get_string(2).split(",")
			if v.size() >= 4 and pending[kind2] != null:
				var x0 := v[0].to_float()
				var y0 := v[1].to_float()
				var x1 := v[2].to_float()
				var y1 := v[3].to_float()
				(pending[kind2] as Array).append([minf(x0, x1), minf(y0, y1), maxf(x0, x1), maxf(y0, y1)])
			continue
		var low := line.to_lower()
		if low.begins_with("loopstart"):
			cur["loopstart"] = (cur["frames"] as Array).size()
			continue
		if low.begins_with("interpolate"):
			continue
		var parts := line.split(",")
		if parts.size() >= 5 and parts[0].strip_edges().is_valid_int():
			var fr := {
				"group": parts[0].strip_edges().to_int(), "number": parts[1].strip_edges().to_int(),
				"x": parts[2].strip_edges().to_float(), "y": parts[3].strip_edges().to_float(),
				"time": parts[4].strip_edges().to_int(),
				"flip": parts[5].strip_edges().to_upper() if parts.size() > 5 else "",
				"blend": parts[6].strip_edges().to_upper() if parts.size() > 6 else "",
			}
			for kind in ["1", "2"]:
				if pending[kind] != null and not pend_def[kind]:
					fr["clsn" + kind] = pending[kind]
				else:
					fr["clsn" + kind] = defaults[kind]
				if not pend_def[kind]:
					pending[kind] = null
				pend_def[kind] = false
			(cur["frames"] as Array).append(fr)
	return actions


# ------------------------------------------------------------------ CNS / CMD
static func parse_cns(text: String, into: Dictionary) -> void:
	var cur: Dictionary = {}
	var ctrl: Dictionary = {}
	var re_def := RegEx.create_from_string("(?i)^\\[\\s*statedef\\s+(-?\\d+)")
	var re_state := RegEx.create_from_string("(?i)^\\[\\s*state\\s+(-?\\d+)")
	for raw in text.split("\n"):
		var line := raw.split(";")[0].strip_edges()
		if line == "":
			continue
		var m := re_def.search(line)
		if m:
			var sn := int(m.get_string(1))
			if into.has(sn) and sn >= 0:
				cur = {}
				ctrl = {}
				continue
			if not into.has(sn):
				into[sn] = {"params": {}, "controllers": []}
			cur = into[sn]
			ctrl = {}
			continue
		var ms := re_state.search(line)
		if ms:
			# blocos [State N, ...] sem [Statedef] antes (comum no CMD) pertencem ao estado N
			if cur.is_empty():
				var n2 := int(ms.get_string(1))
				if not into.has(n2):
					into[n2] = {"params": {}, "controllers": []}
				cur = into[n2]
			if not cur.is_empty():
				ctrl = {"type": "", "triggers": [], "params": {}}
				(cur["controllers"] as Array).append(ctrl)
			continue
		if line.begins_with("["):
			cur = {}
			ctrl = {}
			continue
		if cur.is_empty():
			continue
		var eq := line.find("=")
		if eq < 0:
			continue
		var k := line.substr(0, eq).strip_edges().to_lower()
		var v := line.substr(eq + 1).strip_edges()
		if ctrl.is_empty():
			cur["params"][k] = v
		elif k == "type":
			ctrl["type"] = v.to_lower()
		elif k.begins_with("trigger"):
			(ctrl["triggers"] as Array).append([k, v])
		else:
			ctrl["params"][k] = v


## [Command] do CMD: nome -> sequência (ex.: "~D, DF, F, a").
static func parse_commands(text: String) -> Dictionary:
	var out := {}
	var in_cmd := false
	var name := ""
	for raw in text.split("\n"):
		var line := raw.split(";")[0].strip_edges()
		if line.begins_with("["):
			in_cmd = line.to_lower().begins_with("[command")
			name = ""
			continue
		if not in_cmd:
			continue
		var eq := line.find("=")
		if eq < 0:
			continue
		var k := line.substr(0, eq).strip_edges().to_lower()
		var v := line.substr(eq + 1).strip_edges()
		if k == "name":
			name = v.trim_prefix("\"").trim_suffix("\"")
		elif k == "command" and name != "" and not out.has(name):
			out[name] = v
	return out


# ------------------------------------------------------------------ SND
static func parse_snd(b: PackedByteArray) -> Dictionary:
	var out := {}
	if b.size() < 24 or b.slice(0, 11).get_string_from_ascii() != "ElecbyteSnd":
		return out
	var n := b.decode_u32(16)
	var off := b.decode_u32(20)
	for i in n:
		if off + 16 > b.size():
			break
		var nxt := b.decode_u32(off)
		var ln := b.decode_u32(off + 4)
		var key := "%d,%d" % [b.decode_u32(off + 8), b.decode_u32(off + 12)]
		if not out.has(key):
			out[key] = b.slice(off + 16, off + 16 + ln)
		if nxt == 0 or nxt <= off:
			break
		off = nxt
	return out
