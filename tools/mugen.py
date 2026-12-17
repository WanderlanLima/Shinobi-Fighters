"""Leitura de personagens MUGEN: SFF v1/v2 (sprites), AIR (animações com Clsn), SND (sons) e
CNS/CMD (estados, HitDef, Explod, Helper, Projectile).

Decodificação baseada na especificação pública do formato (Elecbyte) e na implementação do
Ikemen GO. Sem dependências além de Pillow.
"""
import io
import re
import struct
from PIL import Image


# ------------------------------------------------------------------ SFF
def _rle8(src, size):
    out = bytearray(size)
    i = j = 0
    n_src = len(src)
    while j < size and i < n_src:
        d = src[i]
        i += 1
        n = 1
        if d & 0xC0 == 0x40:
            n = d & 0x3F
            d = src[i] if i < n_src else 0
            i += 1
        end = min(size, j + n)
        out[j:end] = bytes([d]) * (end - j)
        j = end
    return bytes(out)


def _rle5(src, size):
    out = bytearray(size)
    i = j = 0
    while j < size and i + 1 < len(src):
        rl = src[i]
        i += 1
        dl = src[i] & 0x7F
        c = 0
        if src[i] >> 7:
            i += 1
            c = src[i]
        i += 1
        while True:
            if j < size:
                out[j] = c
                j += 1
            rl -= 1
            if rl < 0:
                dl -= 1
                if dl < 0:
                    break
                c = src[i] & 0x1F
                rl = src[i] >> 5
                i += 1
    return bytes(out)


def _lz5(src, size):
    out = bytearray(size)
    i = j = 0
    ct = src[i]
    i += 1
    cts = 0
    rb = 0
    rbc = 0
    n_src = len(src)
    while j < size and i < n_src:
        d = src[i]
        i += 1
        if ct & (1 << cts):
            if d & 0x3F == 0:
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
                    rb = rbc = 0
            # cópia com sobreposição (n+1 bytes)
            for _ in range(n + 1):
                if j < size:
                    out[j] = out[j - d]
                    j += 1
        else:
            if d & 0xE0 == 0:
                n = src[i] + 8
                i += 1
            else:
                n = d >> 5
                d &= 0x1F
            end = min(size, j + n)
            out[j:end] = bytes([d]) * (end - j)
            j = end
        cts += 1
        if cts >= 8:
            if i < n_src:
                ct = src[i]
                i += 1
                cts = 0
    return bytes(out)


class Sprite:
    __slots__ = ("group", "number", "w", "h", "ax", "ay", "_sff", "_idx")

    def image(self):
        return self._sff.image(self._idx)


class SFF:
    """Arquivo de sprites (v1 ou v2). sprites[(grupo, número)] -> Sprite."""

    def __init__(self, path):
        with open(path, "rb") as f:
            self.data = f.read()
        if not self.data.startswith(b"ElecbyteSpr\0"):
            raise ValueError("não é um SFF")
        self.ver = self.data[15]
        self.sprites = {}
        self._cache = {}
        if self.ver == 2:
            self._load_v2()
        else:
            self._load_v1()

    # --- v2
    def _load_v2(self):
        d = self.data
        (spr_off, n_spr, pal_off, n_pal, ldata_off, _ldata_len, tdata_off, _tdata_len) = struct.unpack_from("<8I", d, 36)
        self.ldata, self.tdata = ldata_off, tdata_off
        self.palettes = []
        pal_nodes = []
        for k in range(n_pal):
            g, n, ncol, link, off, ln = struct.unpack_from("<4H2I", d, pal_off + k * 16)
            pal_nodes.append((ncol, link, off, ln))
        for k, (ncol, link, off, ln) in enumerate(pal_nodes):
            if ln == 0 and link < len(pal_nodes):
                ncol, _, off, ln = pal_nodes[link]
            raw = d[ldata_off + off: ldata_off + off + ln]
            pal = []
            for c in range(min(ncol, len(raw) // 4)):
                r, g_, b, _a = raw[c * 4: c * 4 + 4]
                pal.append((r, g_, b, 0 if c == 0 else 255))
            while len(pal) < 256:
                pal.append((0, 0, 0, 0))
            self.palettes.append(pal)
        self.nodes = []
        for k in range(n_spr):
            (g, n, w, h, ax, ay, link, fmt, depth, off, ln, pal, flags) = struct.unpack_from("<4H2hH2B2I2H", d, spr_off + k * 28)
            self.nodes.append((g, n, w, h, ax, ay, link, fmt, depth, off, ln, pal, flags))
            s = Sprite()
            s.group, s.number, s.w, s.h, s.ax, s.ay = g, n, w, h, ax, ay
            s._sff, s._idx = self, k
            self.sprites.setdefault((g, n), s)

    def _decode_v2(self, k):
        g, n, w, h, ax, ay, link, fmt, depth, off, ln, pal, flags = self.nodes[k]
        seen = 0
        while ln == 0 and link != k and seen < 16:
            k = link
            _, _, w, h, _, _, link, fmt, depth, off, ln, pal, flags = self.nodes[k]
            seen += 1
        if w == 0 or h == 0 or ln == 0:
            return Image.new("RGBA", (max(w, 1), max(h, 1)), (0, 0, 0, 0))
        base = self.tdata if flags & 1 else self.ldata
        blob = self.data[base + off: base + off + ln]
        palette = self.palettes[pal] if pal < len(self.palettes) else [(0, 0, 0, 0)] * 256
        if fmt in (10, 11, 12):
            im = Image.open(io.BytesIO(blob[4:]))
            if im.mode == "P":
                idx = im.tobytes()
                return _indexed(idx, im.width, im.height, palette)
            return im.convert("RGBA")
        if fmt == 0:
            raw = blob
        else:
            size = struct.unpack_from("<I", blob, 0)[0]
            body = blob[4:]
            if fmt == 2:
                raw = _rle8(body, size)
            elif fmt == 3:
                raw = _rle5(body, size)
            elif fmt == 4:
                raw = _lz5(body, size)
            else:
                raise ValueError(f"formato SFF desconhecido {fmt}")
        return _indexed(raw[: w * h].ljust(w * h, b"\0"), w, h, palette)

    # --- v1 (PCX)
    def _load_v1(self):
        d = self.data
        n_spr, _, first = struct.unpack_from("<3I", d, 20)
        off = first
        self.nodes = []
        prev_pal = None
        for k in range(n_spr):
            nxt, ln, ax, ay, g, n, link, same_pal = struct.unpack_from("<2I2h3HB", d, off)
            self.nodes.append((off + 32, ln, ax, ay, g, n, link, same_pal))
            s = Sprite()
            s.group, s.number, s.ax, s.ay = g, n, ax, ay
            s.w = s.h = 0
            s._sff, s._idx = self, k
            self.sprites.setdefault((g, n), s)
            if nxt == 0:
                break
            off = nxt

    def _decode_v1(self, k):
        off, ln, _, _, _, _, link, same = self.nodes[k]
        while ln == 0 and link < len(self.nodes) and link != k:
            k = link
            off, ln, _, _, _, _, link, same = self.nodes[k]
        im = Image.open(io.BytesIO(self.data[off: off + ln]))
        im = im.convert("P")
        return _indexed(im.tobytes(), im.width, im.height, [tuple(im.getpalette()[i * 3: i * 3 + 3]) + ((0 if i == 0 else 255),) for i in range(256)])

    def image(self, k):
        if k not in self._cache:
            self._cache[k] = self._decode_v2(k) if self.ver == 2 else self._decode_v1(k)
        return self._cache[k]

    def get(self, group, number):
        return self.sprites.get((group, number))


def _indexed(idx, w, h, palette):
    im = Image.frombytes("P", (w, h), idx)
    flat = []
    alpha = []
    for c in palette[:256]:
        flat += c[:3]
        alpha.append(c[3] if len(c) > 3 else 255)
    im.putpalette(flat)
    im.info["transparency"] = bytes(alpha)
    return im.convert("RGBA")


# ------------------------------------------------------------------ AIR
RE_ACTION = re.compile(r"^\[\s*begin\s+action\s+(-?\d+)\s*\]", re.I)
RE_CLSN_HDR = re.compile(r"^clsn([12])(default)?\s*:\s*(\d+)", re.I)
RE_CLSN_BOX = re.compile(r"^clsn([12])\s*\[\s*\d+\s*\]\s*=\s*(.+)$", re.I)


def parse_air(text):
    """Devolve {acao: {"frames": [...], "loopstart": i}}. Cada frame:
    {group, number, x, y, time, flip, blend, clsn1: [[x0,y0,x1,y1]...], clsn2: [...]}"""
    actions = {}
    cur = None
    default = {"1": None, "2": None}
    pending = {"1": None, "2": None}
    pend_default = {"1": False, "2": False}
    for raw in text.splitlines():
        line = raw.split(";", 1)[0].strip()
        if not line:
            continue
        m = RE_ACTION.match(line)
        if m:
            cur = {"frames": [], "loopstart": 0}
            actions[int(m.group(1))] = cur
            default = {"1": None, "2": None}
            pending = {"1": None, "2": None}
            continue
        if cur is None:
            continue
        m = RE_CLSN_HDR.match(line)
        if m:
            kind, is_def = m.group(1), bool(m.group(2))
            pending[kind] = []
            pend_default[kind] = is_def
            if is_def:
                default[kind] = pending[kind]
            continue
        m = RE_CLSN_BOX.match(line)
        if m:
            kind = m.group(1)
            vals = [int(float(v)) for v in m.group(2).split(",")[:4]]
            x0, y0, x1, y1 = vals
            box = [min(x0, x1), min(y0, y1), max(x0, x1), max(y0, y1)]
            if pending[kind] is not None:
                pending[kind].append(box)
            continue
        if line.lower().startswith("loopstart"):
            cur["loopstart"] = len(cur["frames"])
            continue
        if line.lower().startswith("interpolate"):
            continue
        parts = [p.strip() for p in line.split(",")]
        if len(parts) >= 5 and re.match(r"^-?\d+$", parts[0]):
            try:
                fr = {
                    "group": int(parts[0]), "number": int(parts[1]),
                    "x": int(float(parts[2])), "y": int(float(parts[3])), "time": int(float(parts[4])),
                    "flip": parts[5].upper() if len(parts) > 5 else "",
                    "blend": parts[6].upper() if len(parts) > 6 else "",
                }
            except ValueError:
                continue
            for kind in ("1", "2"):
                if pending[kind] is not None and not pend_default[kind]:
                    fr["clsn" + kind] = pending[kind]
                else:
                    fr["clsn" + kind] = default[kind] or []
                if not pend_default[kind]:
                    pending[kind] = None
                pend_default[kind] = False
            cur["frames"].append(fr)
    return actions


# ------------------------------------------------------------------ SND
def parse_snd(path):
    """{(grupo, número): bytes_wav}"""
    with open(path, "rb") as f:
        d = f.read()
    if not d.startswith(b"ElecbyteSnd\0"):
        raise ValueError("não é um SND")
    n, first = struct.unpack_from("<2I", d, 16)
    out = {}
    off = first
    for _ in range(n):
        nxt, ln, g, num = struct.unpack_from("<4I", d, off)
        out.setdefault((g, num), d[off + 16: off + 16 + ln])
        if nxt == 0 or nxt <= off:
            break
        off = nxt
    return out


# ------------------------------------------------------------------ CNS
RE_STATEDEF = re.compile(r"^\[\s*statedef\s+(-?\d+)", re.I)
RE_STATE = re.compile(r"^\[\s*state\s+(-?\d+)\s*,?(.*)\]", re.I)


def parse_cns(text):
    """{estado: {"params": {...}, "controllers": [{"type":..., "triggers":[...], "params":{...}}]}}"""
    states = {}
    cur = None
    ctrl = None
    for raw in text.splitlines():
        line = raw.split(";", 1)[0].strip()
        if not line:
            continue
        m = RE_STATEDEF.match(line)
        if m:
            cur = {"params": {}, "controllers": []}
            states[int(m.group(1))] = cur
            ctrl = None
            continue
        m = RE_STATE.match(line)
        if m and cur is None:
            # blocos [State N, ...] sem [Statedef] antes (comum no CMD) pertencem ao estado N
            cur = states.setdefault(int(m.group(1)), {"params": {}, "controllers": []})
        if m and cur is not None:
            ctrl = {"type": "", "triggers": [], "params": {}}
            cur["controllers"].append(ctrl)
            continue
        if line.startswith("["):
            cur = None
            ctrl = None
            continue
        if cur is None or "=" not in line:
            continue
        k, v = line.split("=", 1)
        k = k.strip().lower()
        v = v.strip()
        if ctrl is None:
            cur["params"][k] = v
        elif k == "type":
            ctrl["type"] = v.lower()
        elif k.startswith("trigger"):
            ctrl["triggers"].append((k, v))
        else:
            ctrl["params"][k] = v
    return states
