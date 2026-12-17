class_name MugenSFF
extends RefCounted
## Arquivo de sprites MUGEN (SFF v1 com PCX, SFF v2 com PNG/RLE8/RLE5/LZ5).
## Os PNG8 do SFF v2 trazem uma paleta vazia: trocamos o PLTE pela paleta do SFF e
## deixamos o decodificador nativo do Godot fazer o resto (rápido no celular).

var data: PackedByteArray
var ver := 0
var nodes: Array = [] # v2: [g, n, w, h, ax, ay, link, fmt, depth, off, len, pal, flags]
var palettes: Array = [] # cada uma: PackedByteArray com 256*4 bytes RGBA
var sprites := {} # "g,n" -> índice
var ldata := 0
var tdata := 0
var _cache := {}
static var _crc_table: PackedInt64Array


func _init(bytes: PackedByteArray) -> void:
	data = bytes
	if data.size() < 64 or data.slice(0, 11).get_string_from_ascii() != "ElecbyteSpr":
		return
	ver = data[15]
	if ver == 2:
		_load_v2()
	else:
		_load_v1()


func valid() -> bool:
	return not sprites.is_empty()


func has(g: int, n: int) -> bool:
	return sprites.has("%d,%d" % [g, n])


## {"image": Image RGBA, "ax": eixo x, "ay": eixo y} ou {} se não existir.
func sprite(g: int, n: int) -> Dictionary:
	var key := "%d,%d" % [g, n]
	if not sprites.has(key):
		return {}
	if _cache.has(key):
		return _cache[key]
	var k: int = sprites[key]
	var res := _decode_v2(k) if ver == 2 else _decode_v1(k)
	_cache[key] = res
	return res


# ------------------------------------------------------------------ v2
func _load_v2() -> void:
	var spr_off := data.decode_u32(36)
	var n_spr := data.decode_u32(40)
	var pal_off := data.decode_u32(44)
	var n_pal := data.decode_u32(48)
	ldata = data.decode_u32(52)
	tdata = data.decode_u32(60)
	var pal_nodes := []
	for k in n_pal:
		var o := pal_off + k * 16
		pal_nodes.append([data.decode_u16(o + 4), data.decode_u16(o + 6), data.decode_u32(o + 8), data.decode_u32(o + 12)])
	for k in n_pal:
		var pn: Array = pal_nodes[k]
		if pn[3] == 0 and pn[1] < pal_nodes.size():
			pn = pal_nodes[pn[1]]
		var raw := data.slice(ldata + pn[2], ldata + pn[2] + pn[3])
		var pal := PackedByteArray()
		pal.resize(1024)
		for c in mini(pn[0], raw.size() / 4):
			pal[c * 4] = raw[c * 4]
			pal[c * 4 + 1] = raw[c * 4 + 1]
			pal[c * 4 + 2] = raw[c * 4 + 2]
			pal[c * 4 + 3] = 0 if c == 0 else 255
		palettes.append(pal)
	for k in n_spr:
		var o := spr_off + k * 28
		var g := data.decode_u16(o)
		var n := data.decode_u16(o + 2)
		nodes.append([g, n, data.decode_u16(o + 4), data.decode_u16(o + 6), data.decode_s16(o + 8), data.decode_s16(o + 10),
			data.decode_u16(o + 12), data[o + 14], data[o + 15], data.decode_u32(o + 16), data.decode_u32(o + 20),
			data.decode_u16(o + 24), data.decode_u16(o + 26)])
		var key := "%d,%d" % [g, n]
		if not sprites.has(key):
			sprites[key] = k


func _decode_v2(k: int) -> Dictionary:
	var nd: Array = nodes[k]
	var ax: int = nd[4]
	var ay: int = nd[5]
	var guard := 0
	while nd[10] == 0 and nd[6] != k and guard < 16:
		k = nd[6]
		nd = nodes[k]
		guard += 1
	var w: int = nd[2]
	var h: int = nd[3]
	if w == 0 or h == 0 or nd[10] == 0:
		return {"image": Image.create(1, 1, false, Image.FORMAT_RGBA8), "ax": ax, "ay": ay}
	var base := tdata if (nd[12] & 1) else ldata
	var blob := data.slice(base + nd[9], base + nd[9] + nd[10])
	var pal: PackedByteArray = palettes[nd[11]] if nd[11] < palettes.size() else PackedByteArray()
	var fmt: int = nd[7]
	var img: Image
	if fmt >= 10 and fmt <= 12:
		img = _png_with_palette(blob.slice(4), pal)
	else:
		var idx: PackedByteArray
		if fmt == 0:
			idx = blob
		else:
			var size := blob.decode_u32(0)
			var body := blob.slice(4)
			if fmt == 2:
				idx = _rle8(body, size)
			elif fmt == 3:
				idx = _rle5(body, size)
			elif fmt == 4:
				idx = _lz5(body, size)
			else:
				idx = PackedByteArray()
		img = _indexed_to_image(idx, w, h, pal)
	if img == null or img.is_empty():
		img = Image.create(maxi(w, 1), maxi(h, 1), false, Image.FORMAT_RGBA8)
	return {"image": img, "ax": ax, "ay": ay}


func _png_with_palette(png: PackedByteArray, pal: PackedByteArray) -> Image:
	if png.size() < 33:
		return null
	var color_type := png[25]
	if color_type != 3 or pal.is_empty():
		var im := Image.new()
		if im.load_png_from_buffer(png) != OK:
			return null
		im.convert(Image.FORMAT_RGBA8)
		return im
	# reconstrói o PNG: IHDR + PLTE/tRNS da paleta do SFF + IDATs originais
	var out := PackedByteArray()
	out.append_array(png.slice(0, 8))
	var p := 8
	var plte := PackedByteArray()
	var trns := PackedByteArray()
	for c in 256:
		plte.append(pal[c * 4])
		plte.append(pal[c * 4 + 1])
		plte.append(pal[c * 4 + 2])
		trns.append(pal[c * 4 + 3])
	while p + 8 <= png.size():
		var ln := (png[p] << 24) | (png[p + 1] << 16) | (png[p + 2] << 8) | png[p + 3]
		var typ := png.slice(p + 4, p + 8).get_string_from_ascii()
		var chunk := png.slice(p, p + 12 + ln)
		p += 12 + ln
		if typ == "PLTE" or typ == "tRNS":
			continue
		out.append_array(chunk)
		if typ == "IHDR":
			out.append_array(_chunk("PLTE", plte))
			out.append_array(_chunk("tRNS", trns))
		if typ == "IEND":
			break
	var im2 := Image.new()
	if im2.load_png_from_buffer(out) != OK:
		return null
	im2.convert(Image.FORMAT_RGBA8)
	return im2


static func _chunk(typ: String, body: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray()
	var n := body.size()
	out.append_array(PackedByteArray([(n >> 24) & 255, (n >> 16) & 255, (n >> 8) & 255, n & 255]))
	var tb := typ.to_ascii_buffer()
	tb.append_array(body)
	out.append_array(tb)
	var c := _crc32(tb)
	out.append_array(PackedByteArray([(c >> 24) & 255, (c >> 16) & 255, (c >> 8) & 255, c & 255]))
	return out


static func _crc32(b: PackedByteArray) -> int:
	if _crc_table.is_empty():
		_crc_table.resize(256)
		for i in 256:
			var c := i
			for _j in 8:
				c = (0xEDB88320 ^ (c >> 1)) if (c & 1) else (c >> 1)
			_crc_table[i] = c
	var crc := 0xFFFFFFFF
	for x in b:
		crc = _crc_table[(crc ^ x) & 0xFF] ^ (crc >> 8)
	return crc ^ 0xFFFFFFFF


static func _indexed_to_image(idx: PackedByteArray, w: int, h: int, pal: PackedByteArray) -> Image:
	var n := w * h
	var px := PackedByteArray()
	px.resize(n * 4)
	if pal.size() < 1024:
		pal = PackedByteArray()
		pal.resize(1024)
	var m := mini(n, idx.size())
	for i in m:
		var c := idx[i] * 4
		var o := i * 4
		px[o] = pal[c]
		px[o + 1] = pal[c + 1]
		px[o + 2] = pal[c + 2]
		px[o + 3] = pal[c + 3]
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, px)


static func _rle8(src: PackedByteArray, size: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(size)
	var i := 0
	var j := 0
	var ns := src.size()
	while j < size and i < ns:
		var d := src[i]
		i += 1
		var n := 1
		if (d & 0xC0) == 0x40:
			n = d & 0x3F
			d = src[i] if i < ns else 0
			i += 1
		for _k in n:
			if j >= size:
				break
			out[j] = d
			j += 1
	return out


static func _rle5(src: PackedByteArray, size: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(size)
	var i := 0
	var j := 0
	while j < size and i + 1 < src.size():
		var rl := src[i]
		i += 1
		var dl := src[i] & 0x7F
		var c := 0
		if src[i] >> 7:
			i += 1
			c = src[i]
		i += 1
		while true:
			if j < size:
				out[j] = c
				j += 1
			rl -= 1
			if rl < 0:
				dl -= 1
				if dl < 0 or i >= src.size():
					break
				c = src[i] & 0x1F
				rl = src[i] >> 5
				i += 1
	return out


static func _lz5(src: PackedByteArray, size: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(size)
	if src.is_empty():
		return out
	var i := 0
	var j := 0
	var ct := src[i]
	i += 1
	var cts := 0
	var rb := 0
	var rbc := 0
	var ns := src.size()
	while j < size and i < ns:
		var d := src[i]
		i += 1
		if ct & (1 << cts):
			var n := 0
			if (d & 0x3F) == 0:
				d = ((d << 2) | src[i]) + 1
				i += 1
				n = src[i] + 2
				i += 1
			else:
				rb |= (d & 0xC0) >> rbc
				rbc += 2
				n = d & 0x3F
				if rbc < 8:
					d = src[i] + 1
					i += 1
				else:
					d = rb + 1
					rb = 0
					rbc = 0
			for _k in n + 1:
				if j < size and j - d >= 0:
					out[j] = out[j - d]
				j += 1
		else:
			var n2 := 0
			if (d & 0xE0) == 0:
				n2 = src[i] + 8
				i += 1
			else:
				n2 = d >> 5
				d &= 0x1F
			for _k in n2:
				if j >= size:
					break
				out[j] = d
				j += 1
		cts += 1
		if cts >= 8 and i < ns:
			ct = src[i]
			i += 1
			cts = 0
	return out


# ------------------------------------------------------------------ v1 (PCX)
func _load_v1() -> void:
	var n_spr := data.decode_u32(20)
	var off := data.decode_u32(28)
	var prev_pal := PackedByteArray()
	for k in n_spr:
		if off + 32 > data.size():
			break
		var nxt := data.decode_u32(off)
		var ln := data.decode_u32(off + 4)
		var ax := data.decode_s16(off + 8)
		var ay := data.decode_s16(off + 10)
		var g := data.decode_u16(off + 12)
		var n := data.decode_u16(off + 14)
		var link := data.decode_u16(off + 16)
		var same := data[off + 18]
		nodes.append([off + 32, ln, ax, ay, g, n, link, same])
		var key := "%d,%d" % [g, n]
		if not sprites.has(key):
			sprites[key] = k
		if nxt == 0:
			break
		off = nxt


func _decode_v1(k: int) -> Dictionary:
	var nd: Array = nodes[k]
	var ax: int = nd[2]
	var ay: int = nd[3]
	var guard := 0
	while nd[1] == 0 and nd[6] < nodes.size() and nd[6] != k and guard < 16:
		k = nd[6]
		nd = nodes[k]
		guard += 1
	var pcx := data.slice(nd[0], nd[0] + nd[1])
	var img := _pcx(pcx, _v1_palette(k))
	return {"image": img, "ax": ax, "ay": ay}


## Paleta de um sprite v1: a do próprio PCX, ou a do sprite anterior se "same palette".
func _v1_palette(k: int) -> PackedByteArray:
	var i := k
	while i >= 0:
		var nd: Array = nodes[i]
		if nd[7] == 0 or i == 0:
			var pcx := data.slice(nd[0], nd[0] + nd[1])
			if pcx.size() > 769 and pcx[pcx.size() - 769] == 12:
				var raw := pcx.slice(pcx.size() - 768)
				var pal := PackedByteArray()
				pal.resize(1024)
				for c in 256:
					pal[c * 4] = raw[c * 3]
					pal[c * 4 + 1] = raw[c * 3 + 1]
					pal[c * 4 + 2] = raw[c * 3 + 2]
					pal[c * 4 + 3] = 0 if c == 0 else 255
				return pal
		i -= 1
	return PackedByteArray()


static func _pcx(b: PackedByteArray, pal: PackedByteArray) -> Image:
	if b.size() < 128:
		return Image.create(1, 1, false, Image.FORMAT_RGBA8)
	var w := b.decode_u16(8) - b.decode_u16(4) + 1
	var h := b.decode_u16(10) - b.decode_u16(6) + 1
	var bpl := b.decode_u16(66)
	var idx := PackedByteArray()
	idx.resize(w * h)
	var i := 128
	for y in h:
		var x := 0
		while x < bpl and i < b.size():
			var c := b[i]
			i += 1
			var n := 1
			if (c & 0xC0) == 0xC0:
				n = c & 0x3F
				c = b[i] if i < b.size() else 0
				i += 1
			for _k in n:
				if x < w:
					idx[y * w + x] = c
				x += 1
	return _indexed_to_image(idx, w, h, pal)
