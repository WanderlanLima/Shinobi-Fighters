#!/usr/bin/env python3
"""
Converte a exportação do Shinobi Sprite Studio (pasta <id>/ de um release "ninjas")
para o formato do jogo de luta Godot.

Uso: python3 build_fighters.py <pasta_dos_pacotes_extraidos> <pasta_do_projeto_godot>

Para cada lutador:
  - corta os frames de animacoes/<anim>/frames em golpes de luta (faixas de frames),
  - recorta a transparência, reduz animações grandes e empacota tudo em atlas de até 2048 px
    (os spritesheets originais chegam a 12285 px, acima do limite das GPUs Android),
  - calcula a hitbox de cada golpe a partir dos pixels do frame do hitEvent (ponto de impacto),
  - copia sons, retrato, arte de ultimate, fundo e converte o vídeo da ultimate para .ogv.
"""
import json
import os
import shutil
import subprocess
import sys
from PIL import Image

PAGE = 2048
PAD = 2
AURA_SCALE = 0.6

# ---------------------------------------------------------------------------------------------
# Tabela de golpes. src = animação exportada, a..b = faixa de frames (inclusive), step = pular
# frames, speed = multiplicador de velocidade. dmg = dano total do golpe (dividido pelos hits
# conforme damagePercent do Spine).
# ---------------------------------------------------------------------------------------------
COMMON = {
    "idle": {"src": "idle", "loop": True},
    "walk": {"src": "run", "loop": True, "speed": 0.55},
    "run": {"src": "run", "loop": True, "speed": 0.85},
    "jump": {"src": "shunyi", "loop": True},
    "dash": {"src": "shunyi", "a": 0, "b": 3, "loop": True},
    "jump_squat": {"src": "shunyi", "a": 0, "b": 2},
    "hurt": {"src": "hurt1"},
    "hurt2": {"src": "hurt2"},
    "air_hurt": {"src": "fly", "loop": True},
    "knockdown": {"src": "hurtlong1", "a": 0, "b": 17},
    "getup": {"src": "hurtlong1", "a": 18, "b": 26},
    "guard": {"src": "hurt2", "a": 0, "b": 1},
    "die": {"src": "die"},
    "win": {"src": "cast", "scale": 0.5},
    "charge": {"src": "charge", "loop": True},
}

# approach: antes do golpe o ninja dá um shunshin até a distância em que o efeito acerta o alvo
#           (no jogo original: movementCues "move AT/AA" antes da habilidade).
# root: ao terminar, o corpo fica onde o último frame o desenhou (ex.: estocada que atravessa).
# cut: frames [a, b) da ultimate substituídos pelo cut-in (vídeo MP4 ou arte em close).
FIGHTERS = {
    "kakashi": {
        "dir": "kakashi/vdfno_100364",
        "name": "Kakashi Hatake [Anbu]",
        "labels": {"heavy": "Substituição: Explosão de Fumaça", "special": "Arte da Espada: Estocada", "ultimate": "Estilo Relâmpago: Espada Relâmpago Dupla"},
        "color": "#8fb4ff",
        "stats": {"hp": 1000, "walk": 220, "run": 450, "jump": 820, "weight": 1.0},
        "anims": {
            **COMMON,
            "knockdown": {"src": "fall"},
            "getup": {"src": "D_land_stand"},
            "win": {"src": "win", "scale": 0.6},
            "l1": {"src": "chase1", "a": 9, "b": 19, "speed": 1.25, "move": {"dmg": 45, "kind": "light", "hitstun": 0.3, "knock": [150, 0]}},
            "l2": {"src": "chase1", "a": 20, "b": 34, "speed": 1.2, "move": {"dmg": 75, "kind": "light", "hitstun": 0.5, "knock": [420, -520], "launch": True}},
            "air": {"src": "chase1", "a": 20, "b": 28, "speed": 1.3, "move": {"dmg": 55, "kind": "air", "hitstun": 0.35, "knock": [220, 120]}},
            "heavy": {"src": "gatilho1", "speed": 1.2, "move": {"dmg": 100, "kind": "heavy", "hitstun": 0.6, "knock": [300, -760], "launch": True}},
            "special": {"src": "skill", "speed": 1.1, "approach": True, "move": {"dmg": 190, "kind": "special", "cost": 1, "hitstun": 0.7, "knock": [650, -420], "launch": True}},
            "ultimate": {"src": "uniqueSkill", "step": 2, "scale": 0.5, "approach": True, "cut": [12, 40], "move": {"dmg": 380, "kind": "ultimate", "cost": 3, "hitstun": 1.0, "knock": [900, -600], "launch": True, "unblockable": True}},
        },
        "aura": "particulas/charge",
    },
    "sasuke": {
        "dir": "sasuke/Sasuke",
        "name": "Sasuke Uchiha",
        "labels": {"heavy": "Lâmina Chidori", "special": "Katon: Gōkakyū no Jutsu", "ultimate": "Kirin"},
        "color": "#7b6cff",
        "stats": {"hp": 1000, "walk": 220, "run": 450, "jump": 800, "weight": 1.0},
        "anims": {
            **COMMON,
            "l1": {"src": "attack", "a": 0, "b": 9, "speed": 1.2, "move": {"dmg": 40, "kind": "light", "hitstun": 0.28, "knock": [140, 0]}},
            "l2": {"src": "attack", "a": 9, "b": 17, "speed": 1.2, "move": {"dmg": 45, "kind": "light", "hitstun": 0.30, "knock": [160, 0]}},
            "l3": {"src": "attack", "a": 18, "b": 30, "speed": 1.15, "move": {"dmg": 70, "kind": "light", "hitstun": 0.5, "knock": [520, -380], "launch": True}},
            "air": {"src": "attack", "a": 36, "b": 43, "speed": 1.3, "move": {"dmg": 55, "kind": "air", "hitstun": 0.35, "knock": [220, 120]}},
            "heavy": {"src": "chase1", "a": 0, "b": 28, "speed": 1.25, "scale": 0.5, "reach": 330, "move": {"dmg": 110, "kind": "heavy", "hitstun": 0.6, "knock": [260, -760], "launch": True}},
            "special": {"src": "skill1", "a": 20, "b": 81, "speed": 1.4, "scale": 0.4, "approach": True, "move": {"dmg": 190, "kind": "special", "cost": 1, "hitstun": 0.7, "knock": [700, -420], "launch": True}},
            "ultimate": {"src": "uniqueSkill", "step": 3, "speed": 1.2, "scale": 0.35, "approach": True, "cut": "video", "move": {"dmg": 380, "kind": "ultimate", "cost": 3, "hitstun": 1.0, "knock": [900, -600], "launch": True, "unblockable": True}},
        },
        "aura": "particulas/charge",
    },
}


def auto_scale(cell_w, cell_h):
    m = max(cell_w, cell_h)
    if m <= 320:
        return 1.0
    if m <= 800:
        return 0.75
    return 0.6


def load_sheet_meta(root, src):
    with open(os.path.join(root, "animacoes", src, f"{src}_spritesheet.json"), encoding="utf-8") as f:
        return json.load(f)["meta"]


def frame_path(root, src, idx):
    return os.path.join(root, "animacoes", src, "frames", f"{src}_{idx:03d}.png")


class Packer:
    """Empacotador em prateleiras, várias páginas."""

    def __init__(self):
        self.pages = []  # list of (Image, shelves)

    def _new_page(self):
        self.pages.append({"img": Image.new("RGBA", (PAGE, PAGE), (0, 0, 0, 0)), "x": 0, "y": 0, "row_h": 0, "used_h": 0})
        return len(self.pages) - 1

    def add(self, im):
        w, h = im.size
        if w + PAD > PAGE or h + PAD > PAGE:
            sc = (PAGE - PAD * 2) / max(w, h)
            im = im.resize((int(w * sc), int(h * sc)), Image.LANCZOS)
            w, h = im.size
        for i, p in enumerate(self.pages):
            pos = self._fit(p, w, h)
            if pos:
                p["img"].paste(im, pos)
                return i, pos[0], pos[1]
        i = self._new_page()
        pos = self._fit(self.pages[i], w, h)
        self.pages[i]["img"].paste(im, pos)
        return i, pos[0], pos[1]

    @staticmethod
    def _fit(p, w, h):
        if p["x"] + w + PAD > PAGE:
            p["x"] = 0
            p["y"] += p["row_h"] + PAD
            p["row_h"] = 0
        if p["y"] + h + PAD > PAGE:
            return None
        pos = (p["x"], p["y"])
        p["x"] += w + PAD
        p["row_h"] = max(p["row_h"], h)
        p["used_h"] = max(p["used_h"], p["y"] + h)
        return pos


def alpha_bbox(im, thr):
    return im.getchannel("A").point(lambda v: 255 if v > thr else 0).getbbox()


def compute_hitbox(im, pivot, body=0.0):
    """Caixa de impacto do frame do hit (px nativos a partir dos pés): pixels fortes à frente do corpo."""
    px, py = pivot
    front = int(px + body + 22)
    if front >= im.width:
        return [20, -150, 130, -40]
    crop = im.crop((front, 0, im.width, im.height))
    bb = alpha_bbox(crop, 110)
    if not bb:
        return [20, -150, 130, -40]
    box = [bb[0] + front - px, bb[1] - py, bb[2] + front - px, bb[3] - py]
    box[0] = min(box[0], body + 30)
    box[2] = max(box[2], body + 95)
    box[3] = min(box[3], 20)
    if box[3] - box[1] < 70:
        cy = (box[1] + box[3]) / 2
        box[1], box[3] = cy - 35, cy + 35
    return [round(v, 1) for v in box]


def _cap(box, reach):
    if reach:
        box[2] = min(box[2], reach)
        box[1] = max(box[1], -reach * 1.2)
    return box


def impact_distance(im, pivot):
    """Distância (px nativos) dos pés até o centro do efeito à frente: onde o alvo deveria estar."""
    import numpy as np
    px = pivot[0]
    a = np.array(im.getchannel("A"))
    a[:, : int(px + 40)] = 0
    ys, xs = np.nonzero(a > 110)
    if len(xs) < 50:
        return None
    return float(np.median(xs) - px)


def body_center_x(im, pivot):
    """Centro do corpo no frame (só vale para frames sem efeitos grandes)."""
    bb = alpha_bbox(im, 110)
    if not bb or bb[2] - bb[0] > 260:
        return None
    return (bb[0] + bb[2]) / 2 - pivot[0]


def _sample(keys, t, comp):
    """Valor de translate (x ou y) no tempo t; 'stepped' segura, o resto interpola linear."""
    if not keys:
        return 0.0
    if t <= keys[0].get("time", 0):
        return float(keys[0].get(comp, 0) or 0)
    for i in range(len(keys) - 1):
        k0, k1 = keys[i], keys[i + 1]
        t0, t1 = k0.get("time", 0), k1.get("time", 0)
        if t0 <= t < t1:
            v0 = float(k0.get(comp, 0) or 0)
            if k0.get("curve") == "stepped" or t1 <= t0:
                return v0
            v1 = float(k1.get(comp, 0) or 0)
            return v0 + (v1 - v0) * (t - t0) / (t1 - t0)
    return float(keys[-1].get(comp, 0) or 0)


def body_track(skel, src, meta, idxs, fps):
    """Deslocamento horizontal do corpo (slot L0 = no_corpo + L0) em cada frame, px nativos."""
    anims = skel.get("animations", {})
    name = src
    if not anims.get(name, {}).get("bones"):
        for mc in meta.get("eventsMs", {}).get("movementCues", []):
            if mc.get("type") == "play" and anims.get(mc.get("animName"), {}).get("bones"):
                name = mc["animName"]
        alt = src[0].upper() + src[1:]
        if not anims.get(name, {}).get("bones") and anims.get(alt, {}).get("bones"):
            name = alt
    bones = anims.get(name, {}).get("bones", {})
    body = bones.get("L0", {}).get("translate", [])
    holder = bones.get("no_corpo", {}).get("translate", [])
    base = _sample(body, 0, "x") + _sample(holder, 0, "x")
    return [round(_sample(body, i / fps, "x") + _sample(holder, i / fps, "x") - base, 1) for i in idxs]


def build(pack_root, out_root, fid, cfg):
    root = os.path.join(pack_root, cfg["dir"])
    out = os.path.join(out_root, "assets", "fighters", fid)
    if os.path.isdir(out):
        shutil.rmtree(out)
    os.makedirs(os.path.join(out, "sfx"), exist_ok=True)

    skel_file = next((f for f in os.listdir(root) if f.endswith(".json") and f not in ("animacoes_instrucoes.json", "combate_e_habilidades.json")), None)
    skel = {}
    if skel_file:
        with open(os.path.join(root, skel_file), encoding="utf-8") as f:
            skel = json.load(f)
    packer = Packer()
    cache = {}
    anims = {}
    needed_sounds = set()

    def add_frame(src, idx, scale):
        key = (src, idx, scale)
        if key in cache:
            return cache[key]
        im = Image.open(frame_path(root, src, idx)).convert("RGBA")
        if scale != 1.0:
            im = im.resize((max(1, round(im.width * scale)), max(1, round(im.height * scale))), Image.LANCZOS)
        bb = alpha_bbox(im, 3)
        if not bb:
            rec = {"p": -1, "r": [0, 0, 0, 0], "o": [0, 0]}
        else:
            trimmed = im.crop(bb)
            page, x, y = packer.add(trimmed)
            rec = {"p": page, "r": [x, y, trimmed.width, trimmed.height], "o": [bb[0], bb[1]]}
        cache[key] = rec
        return rec

    for name, a in cfg["anims"].items():
        src = a["src"]
        meta = load_sheet_meta(root, src)
        n = meta["frameCount"]
        fps = meta.get("fps", 24)
        # os PNGs individuais de animações grandes vêm maiores que a célula do spritesheet:
        # o pivô do JSON vale para a célula, então é convertido para o tamanho real do frame.
        fw, fh = Image.open(frame_path(root, src, 0)).size
        cw0, ch0 = meta["grid"]["cellWidth"], meta["grid"]["cellHeight"]
        ratio = fw / cw0
        pivot = [meta["anchor"]["pivotPxX"] * ratio, meta["anchor"]["pivotPxY"] * (fh / ch0)]
        start = a.get("a", 0)
        end = min(a.get("b", n - 1), n - 1)
        step = a.get("step", 1)
        scale = a.get("scale", auto_scale(fw, fh))
        ev = meta.get("eventsMs", {})

        cut = a.get("cut")
        cut_range = None
        video_info = None
        if cut == "video" and ev.get("videos"):
            v = ev["videos"][0]
            cut_range = [round(v["timeMs"] / 1000 * fps), round(v["resumeAfterMs"] / 1000 * fps)]
            video_info = v
        elif isinstance(cut, list):
            cut_range = cut
        idxs = [i for i in range(start, end + 1, step) if not (cut_range and cut_range[0] <= i < cut_range[1])]
        frames = [add_frame(src, i, scale) for i in idxs]
        a_fps = fps / step * a.get("speed", 1.0)

        def to_local(ms):
            f = round(ms / 1000.0 * fps)
            if f < start or f > end:
                return None
            if cut_range and cut_range[0] <= f < cut_range[1]:
                f = cut_range[1]
            best = 0
            for k, i in enumerate(idxs):
                if i <= f:
                    best = k
            return best

        sounds = []
        for snd in ev.get("sounds", []):
            lf = to_local(snd["timeMs"])
            if lf is not None:
                sounds.append({"f": lf, "n": snd["soundName"]})
                needed_sounds.add(snd["soundName"])

        # limites visuais (para a câmera enquadrar a habilidade inteira)
        ux0 = uy0 = 10 ** 9
        ux1 = uy1 = -(10 ** 9)
        for rec in frames:
            if rec["p"] < 0:
                continue
            x0 = rec["o"][0] / scale - pivot[0]
            y0 = rec["o"][1] / scale - pivot[1]
            ux0, uy0 = min(ux0, x0), min(uy0, y0)
            ux1, uy1 = max(ux1, x0 + rec["r"][2] / scale), max(uy1, y0 + rec["r"][3] / scale)

        entry = {
            "fps": round(a_fps, 3),
            "loop": a.get("loop", False),
            "scale": scale,
            "pivot": [round(pivot[0], 2), round(pivot[1], 2)],
            "cell": [fw, fh],
            "bounds": [round(ux0), round(uy0), round(ux1), round(uy1)],
            "frames": frames,
            "sounds": sounds,
        }
        if cut_range:
            entry["cut_frame"] = next((k for k, i in enumerate(idxs) if i >= cut_range[1]), len(idxs) - 1)
            entry["cut_video"] = video_info is not None
        track = body_track(skel, src, meta, idxs, fps)
        if max(abs(v) for v in track) > 15:
            entry["body"] = track

        if "move" in a:
            mv = dict(a["move"])
            raw = []
            seen = set()
            for h in ev.get("hitEvents", []):
                lf = to_local(h["timeMs"])
                if lf is None or lf in seen:
                    continue
                seen.add(lf)
                raw.append({"lf": lf, "pct": h.get("damagePercent"), "final": h.get("final", False)})
            if not raw:
                raw = [{"lf": len(idxs) // 2, "pct": None, "final": True}]
            known = sum(r["pct"] for r in raw if r["pct"])
            unknown = [r for r in raw if not r["pct"]]
            rest = max(0, 100 - known) if unknown else 0
            for r in unknown:
                r["pct"] = rest / len(unknown) if rest > 0 else 100 / len(raw)
            total_pct = sum(r["pct"] for r in raw)
            hits = []
            for r in raw:
                im = Image.open(frame_path(root, src, idxs[r["lf"]])).convert("RGBA")
                hits.append({
                    "f": r["lf"],
                    "dmg": round(mv["dmg"] * r["pct"] / total_pct, 1),
                    "box": _cap(compute_hitbox(im, pivot, track[r["lf"]]), a.get("reach")),
                    "final": r["final"] or r is raw[-1],
                })
            mv["hits"] = hits
            if a.get("approach"):
                # distância em que o alvo fica no centro da caixa do primeiro impacto
                b0 = hits[0]["box"]
                d = (b0[0] + b0[2]) / 2.0
                mv["approach"] = round(min(max(d, 60.0), 520.0), 1)
            entry["move"] = mv
        anims[name] = entry
        extra = ""
        if "move" in entry:
            extra = f" hits {[(h['f'], h['dmg'], h['box']) for h in entry['move']['hits']][:3]} approach {entry['move'].get('approach')}"
        print(f"  {fid}.{name}: {len(frames)}f x{scale} ratio {ratio:.2f} bounds {entry['bounds']} body {(entry['body'][0], entry['body'][-1]) if 'body' in entry else None} cut {entry.get('cut_frame')}{extra}")

    # aura global de charge
    aura_dir = os.path.join(root, cfg["aura"])
    with open(os.path.join(aura_dir, "charge_spritesheet.json"), encoding="utf-8") as f:
        ameta = json.load(f)["meta"]
    aframes = []
    for fn in sorted(os.listdir(os.path.join(aura_dir, "frames"))):
        im = Image.open(os.path.join(aura_dir, "frames", fn)).convert("RGBA")
        im = im.resize((round(im.width * AURA_SCALE), round(im.height * AURA_SCALE)), Image.LANCZOS)
        bb = im.getchannel("A").getbbox()
        if not bb:
            continue
        t = im.crop(bb)
        page, x, y = packer.add(t)
        aframes.append({"p": page, "r": [x, y, t.width, t.height], "o": [bb[0], bb[1]]})
    anims["aura"] = {
        "fps": ameta.get("fps", 24), "loop": True, "scale": AURA_SCALE,
        "pivot": [ameta["anchor"]["pivotPxX"], ameta["anchor"]["pivotPxY"]],
        "cell": [ameta["grid"]["cellWidth"], ameta["grid"]["cellHeight"]],
        "frames": aframes, "sounds": [], "additive": True,
    }

    pages = []
    for i, p in enumerate(packer.pages):
        h = 1
        while h < p["used_h"] + PAD:
            h *= 2
        img = p["img"].crop((0, 0, PAGE, min(PAGE, h)))
        fn = f"atlas_{i}.png"
        img.save(os.path.join(out, fn), optimize=True)
        pages.append(fn)
        print(f"  página {fn}: {img.size}")

    sounds = {}
    sdir = os.path.join(root, "audios", "animacoes")
    for snd in sorted(needed_sounds):
        fn = snd + ".mp3"
        if os.path.exists(os.path.join(sdir, fn)):
            shutil.copy(os.path.join(sdir, fn), os.path.join(out, "sfx", fn))
            sounds[snd] = "sfx/" + fn
    if os.path.isdir(sdir):
        for v in sorted(f for f in os.listdir(sdir) if f.startswith("yy_")):
            if not os.path.exists(os.path.join(out, "sfx", v)):
                shutil.copy(os.path.join(sdir, v), os.path.join(out, "sfx", v))
            sounds.setdefault(v[:-4], "sfx/" + v)

    arts = {}
    for key, prefixes in (("portrait", ["03_retrato_medio"]), ("closeup", ["09_closeup_ultimate", "02_meio_corpo"]),
                          ("name", ["10_nome_pt"]), ("full", ["01_arte_completa"]), ("bg", ["16_fundo"])):
        files = os.listdir(os.path.join(root, "artes"))
        for prefix in prefixes:
            hit = next((fn for fn in files if fn.startswith(prefix)), None)
            if hit:
                im = Image.open(os.path.join(root, "artes", hit)).convert("RGBA")
                if max(im.size) > 1400:
                    sc = 1400 / max(im.size)
                    im = im.resize((round(im.width * sc), round(im.height * sc)), Image.LANCZOS)
                im.save(os.path.join(out, key + ".png"), optimize=True)
                arts[key] = key + ".png"
                break

    video = None
    vdir = os.path.join(root, "videos")
    if os.path.isdir(vdir):
        for fn in os.listdir(vdir):
            if fn.endswith(".mp4"):
                dst = os.path.join(out, "ultimate.ogv")
                r = subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", os.path.join(vdir, fn), "-an", "-vf", "scale=854:-2",
                                    "-c:v", "libtheora", "-q:v", "7", dst])
                if r.returncode == 0:
                    video = "ultimate.ogv"
                break

    data = {
        "id": fid, "name": cfg["name"], "color": cfg["color"], "stats": cfg["stats"],
        "labels": cfg.get("labels", {}), "pages": pages, "arts": arts, "video": video,
        "sounds": sounds, "anims": anims,
    }
    with open(os.path.join(out, "fighter.json"), "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, separators=(",", ":"))


def main():
    pack_root, out_root = sys.argv[1], sys.argv[2]
    only = sys.argv[3:] or list(FIGHTERS)
    for fid in only:
        print(f"== {fid}")
        build(pack_root, out_root, fid, FIGHTERS[fid])


if __name__ == "__main__":
    main()
