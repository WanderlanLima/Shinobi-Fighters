"""Simula a linha do tempo de um estado MUGEN (animação do personagem + Explod + Helper +
HitDef + PlaySnd) e devolve os quadros compostos e os eventos (acertos com Clsn1, sons).

Não é um interpretador completo de CNS: entende os gatilhos mais comuns
(!time, time = N, time = [a,b], time % N = 0, time >= N, time <= N, animelem = K, 1) e as
expressões numéricas simples (random % N vira N/2). Expressões que dependem da tela
(postype = back/left) são ignoradas, porque o jogo escurece a tela sozinho na ougi.
"""
import re
from PIL import Image

TICKS = 60  # o MUGEN roda a 60 ticks por segundo


# ------------------------------------------------------------------ animação AIR no tempo
class AnimPlayer:
    def __init__(self, action):
        self.frames = action["frames"]
        self.loopstart = action.get("loopstart", 0)
        self.total = sum(max(f["time"], 1) for f in self.frames) if self.frames else 0
        self.infinite = any(f["time"] < 0 for f in self.frames)

    def elem_start(self, t):
        """True se o tick t é o primeiro tick do elemento atual (como o AnimElem do MUGEN)."""
        if t == 0:
            return True
        i0, _ = self.frame_at(t)
        i1, _ = self.frame_at(t - 1)
        return i0 != i1

    def frame_at(self, t):
        """(índice do frame, frame) no tick t; repete a partir de loopstart."""
        if not self.frames:
            return 0, None
        acc = 0
        for i, f in enumerate(self.frames):
            d = f["time"]
            if d < 0:
                return i, f
            d = max(d, 1)
            if t < acc + d:
                return i, f
            acc += d
        # loop
        loop_len = sum(max(f["time"], 1) for f in self.frames[self.loopstart:]) or 1
        t2 = (t - acc) % loop_len
        acc = 0
        for i in range(self.loopstart, len(self.frames)):
            d = max(self.frames[i]["time"], 1)
            if t2 < acc + d:
                return i, self.frames[i]
            acc += d
        return len(self.frames) - 1, self.frames[-1]


# ------------------------------------------------------------------ expressões e gatilhos
def num(expr, default=0.0):
    """Valor numérico de uma expressão simples do CNS."""
    if expr is None:
        return default
    e = str(expr).strip()
    e = re.sub(r"random\s*%\s*(\d+)", lambda m: str(int(m.group(1)) // 2), e, flags=re.I)
    e = re.sub(r"\(\s*random\s*\)", "500", e, flags=re.I)
    if re.search(r"[a-z_]", e, re.I):
        return None
    try:
        return float(eval(e, {"__builtins__": {}}, {}))
    except Exception:
        return default


def pair(expr, default=(0.0, 0.0)):
    if expr is None:
        return default
    parts = _split_args(expr)
    a = num(parts[0]) if parts else None
    b = num(parts[1]) if len(parts) > 1 else 0.0
    if a is None or b is None:
        return None
    return (a, b)


def _split_args(s):
    out, depth, cur = [], 0, ""
    for ch in s:
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        if ch == "," and depth == 0:
            out.append(cur)
            cur = ""
        else:
            cur += ch
    out.append(cur)
    return [p.strip() for p in out]


def _atom(cond, t, elem):
    c = cond.strip().lower().replace(" ", "")
    if c in ("1", "true"):
        return True
    if c == "!time":
        return t == 0
    if c in ("!animtime", "animtime=0"):
        return None
    m = re.fullmatch(r"time=\[(\d+),(\d+)\]", c)
    if m:
        return int(m.group(1)) <= t <= int(m.group(2))
    m = re.fullmatch(r"time%(\d+)=(\d+)", c)
    if m:
        return t % int(m.group(1)) == int(m.group(2))
    m = re.fullmatch(r"time(>=|<=|=|>|<)(\d+)", c)
    if m:
        op, v = m.group(1), int(m.group(2))
        return {">=": t >= v, "<=": t <= v, "=": t == v, ">": t > v, "<": t < v}[op]
    m = re.fullmatch(r"animelem=(\d+)", c)
    if m:
        return elem[0] == int(m.group(1)) and elem[1]
    if c in ("!movecontact", "movecontact=0", "!movehit", "movehit=0"):
        return True
    if c.startswith("numhelper") or c.startswith("power") or c.startswith("var(") or c.startswith("roundstate"):
        return True
    if "movecontact" in c or "p2movetype" in c or "movehit" in c or "pos" in c or c.startswith("root") or "stateno" in c:
        return False
    return False


def trigger_ok(triggers, t, elem):
    """triggerall/trigger1..N. Cada gatilho pode ter & / && / ||."""
    alls = [v for k, v in triggers if k == "triggerall"]
    groups = {}
    for k, v in triggers:
        if k != "triggerall":
            groups.setdefault(k, []).append(v)
    for v in alls:
        if not _expr(v, t, elem):
            return False
    if not groups:
        return bool(alls)
    return any(all(_expr(v, t, elem) for v in vs) for vs in groups.values())


def _expr(v, t, elem):
    s = re.sub(r"\s+", " ", v)
    for orpart in re.split(r"\|\|", s):
        ok = True
        for andpart in re.split(r"&&|&(?!&)", orpart):
            a = andpart.strip().strip("()")
            if not a:
                continue
            r = _atom(a, t, elem)
            if not r:
                ok = False
                break
        if ok:
            return True
    return False


# ------------------------------------------------------------------ simulação
class Layer:
    """Explod: animação presa à posição em que nasceu."""

    def __init__(self, anim, x, y, start, remove, additive, z=0):
        self.anim, self.x, self.y, self.start, self.remove = anim, x, y, start, remove
        self.additive, self.z = additive, z


class Actor:
    """Personagem (depth 0) ou helper: estado, animação, posição por tick."""

    def __init__(self, sim, state_no, x, y, start, depth=0, anim_no=None):
        self.sim, self.state_no, self.x, self.y, self.start, self.depth = sim, state_no, x, y, start, depth
        self.st = sim.states.get(state_no, {"params": {}, "controllers": []})
        a = anim_no
        if a is None:
            prm = self.st["params"].get("anim", "stateno")
            a = state_no if prm.strip().lower() == "stateno" else num(prm)
            if a is None:
                a = state_no
        self.anim_no = int(a)
        self.player = AnimPlayer(sim.air.get(self.anim_no, {"frames": []}))
        self.vx = self.vy = 0.0
        self.alive_until = start + (sim.max_helper_ticks if depth > 0 else 10 ** 9)
        if depth > 0 and not self.player.infinite and self.player.total and not self._loops():
            self.alive_until = min(self.alive_until, start + self.player.total + 60)
        self.trail = {}

    def _loops(self):
        return self.player.loopstart > 0 or len(self.player.frames) == 1

    def elem(self, lt):
        i, _ = self.player.frame_at(lt)
        return (i + 1, self.player.elem_start(lt))


class Sim:
    def __init__(self, sff, air, states, max_helper_ticks=150):
        self.sff, self.air, self.states = sff, air, states
        self.max_helper_ticks = max_helper_ticks

    def run(self, state_no, duration, follow_states=None, root_anim=None):
        """Simula `duration` ticks. follow_states {tick: estado} troca o estado do personagem
        (ex.: 1500 -> 1501). Preenche self.layers, self.actors, self.hits, self.sounds."""
        self.layers, self.hits, self.sounds = [], [], []
        root = Actor(self, state_no, 0.0, 0.0, 0, anim_no=root_anim)
        self.roots = [root]
        self.actors = [root]
        follow = dict(follow_states or {})
        for t in range(duration):
            if t in follow:
                root.alive_until = t - 1
                root = Actor(self, follow[t], root.x, root.y, t)
                self.roots.append(root)
                self.actors.append(root)
            for a in list(self.actors):
                lt = t - a.start
                if lt < 0 or t > a.alive_until:
                    continue
                elem = a.elem(lt)
                for c in a.st["controllers"]:
                    if trigger_ok(c["triggers"], lt, elem):
                        self._apply(c, a, t, lt)
                a.x += a.vx
                a.y += a.vy if a.depth > 0 else 0.0
                a.trail[t] = (a.x, a.y)
        self.duration = duration

    def _apply(self, c, a, t, lt):
        typ, p = c["type"], c["params"]
        if typ == "velset":
            x = num(p.get("x"))
            if x is not None:
                a.vx = x
            y = num(p.get("y"))
            if y is not None:
                a.vy = y
        elif typ == "posadd":
            x = num(p.get("x"))
            if x is not None:
                a.x += x
        elif typ == "explod":
            if str(p.get("postype", "p1")).lower() not in ("p1", "front"):
                return
            an = num(str(p.get("anim", "")).lstrip("Ff"))
            pos = pair(p.get("pos", "0,0"))
            if an is None or pos is None or int(an) not in self.air:
                return
            if len(self.layers) > 4000:
                return
            rem = num(p.get("removetime", "-2"))
            pl = AnimPlayer(self.air[int(an)])
            if rem is None or rem < 0:
                rem = pl.total if (not pl.infinite and pl.total) else 60
            additive = "add" in str(p.get("trans", "")).lower()
            self.layers.append(Layer(int(an), a.x + pos[0], a.y + pos[1], t, t + int(rem), additive,
                                     z=num(p.get("sprpriority", "0")) or 0))
        elif typ == "helper":
            sn = num(p.get("stateno"))
            pos = pair(p.get("pos", "0,0"))
            if sn is None or pos is None or str(p.get("postype", "p1")).lower() != "p1":
                return
            sn = int(sn)
            if a.depth >= 2 or sn not in self.states or sn >= 30000:
                return
            self.actors.append(Actor(self, sn, a.x + pos[0], a.y + pos[1], t + 1, a.depth + 1))
        elif typ == "hitdef":
            dmg = num(_split_args(p.get("damage", "0"))[0]) or 0
            self.hits.append({"t": t, "actor": a, "lt": lt, "damage": dmg})
        elif typ == "playsnd":
            m = re.match(r"\s*s?\s*(\d+)\s*,\s*(\d+)", p.get("value", ""), re.I)
            if m:
                self.sounds.append({"t": t, "key": (int(m.group(1)), int(m.group(2)))})
        elif typ == "destroyself":
            a.alive_until = t
        elif typ == "changestate" and a.depth > 0:
            a.alive_until = t

    # -------------------------------------------------------------- consulta
    def actor_frame(self, a, t):
        if t < a.start or t > a.alive_until or t not in a.trail:
            return None
        _, fr = a.player.frame_at(t - a.start)
        return fr

    def layers_at(self, t):
        """[(frame_air, x, y, aditivo)] no tick t (x, y a partir da origem do personagem em t=0)."""
        out = []
        for a in self.actors:
            fr = self.actor_frame(a, t)
            if fr is not None:
                x, y = a.trail[t]
                out.append((fr, x + fr["x"], y + fr["y"], fr["blend"].startswith("A"), 1 if a.depth == 0 else 2))
        for L in self.layers:
            if L.start <= t < L.remove:
                _, fr = AnimPlayer(self.air[L.anim]).frame_at(t - L.start)
                if fr is not None:
                    out.append((fr, L.x + fr["x"], L.y + fr["y"], L.additive or fr["blend"].startswith("A"), 3 + L.z))
        out.sort(key=lambda o: o[4])
        return out

    def hit_boxes(self, hit):
        """Caixas Clsn1 (ou Clsn2/sprite se não houver) do ator no tick do HitDef."""
        a, t = hit["actor"], hit["t"]
        fr = self.actor_frame(a, t)
        if fr is None:
            return []
        x, y = a.trail.get(t, (a.x, a.y))
        boxes = fr.get("clsn1") or []
        if not boxes and a.depth > 0:
            boxes = fr.get("clsn2") or []
        return [[b[0] + x, b[1] + y, b[2] + x, b[3] + y] for b in boxes]

    def root_x(self, t):
        for r in reversed(self.roots):
            if t in r.trail:
                return r.trail[t][0]
        return 0.0


def render_frame(sff, layers, mask_fn=None):
    """Compõe as camadas num canvas. Devolve (imagem, x0, y0) com x0/y0 = canto superior
    esquerdo em coordenadas do personagem."""
    items = []
    for fr, x, y, additive, _z in layers:
        if fr["group"] < 0:
            continue
        s = sff.get(fr["group"], fr["number"])
        if s is None:
            continue
        im = s.image()
        ax, ay = s.ax, s.ay
        if "H" in fr["flip"]:
            im = im.transpose(Image.FLIP_LEFT_RIGHT)
            ax = im.width - ax
        if "V" in fr["flip"]:
            im = im.transpose(Image.FLIP_TOP_BOTTOM)
            ay = im.height - ay
        if additive:
            im = _add_to_alpha(im)
        elif mask_fn is not None:
            im = mask_fn(im)
        items.append((im, round(x - ax), round(y - ay)))
    if not items:
        return None, 0, 0
    x0 = min(i[1] for i in items)
    y0 = min(i[2] for i in items)
    x1 = max(i[1] + i[0].width for i in items)
    y1 = max(i[2] + i[0].height for i in items)
    canvas = Image.new("RGBA", (x1 - x0, y1 - y0), (0, 0, 0, 0))
    for im, x, y in items:
        canvas.alpha_composite(im, (x - x0, y - y0))
    return canvas, x0, y0


def _add_to_alpha(im):
    """Brilho aditivo vira transparência pela luminância (fica bom sobre qualquer fundo)."""
    r, g, b, a = im.split()
    from PIL import ImageChops
    lum = ImageChops.lighter(ImageChops.lighter(r, g), b)
    a2 = ImageChops.multiply(a, lum)
    return Image.merge("RGBA", (r, g, b, a2))
