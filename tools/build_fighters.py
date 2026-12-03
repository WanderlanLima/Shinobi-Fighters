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
    "walk": {"src": "run", "loop": True, "speed": 0.45},
    "run": {"src": "run", "loop": True, "speed": 0.8},
    "jump": {"src": "shunyi", "loop": True},
    "dash": {"src": "shunyi", "a": 0, "b": 3, "loop": True},
    "hurt": {"src": "hurt1"},
    "hurt2": {"src": "hurt2"},
    "air_hurt": {"src": "fly", "loop": True},
    "knockdown": {"src": "hurtlong1", "a": 0, "b": 17},
    "getup": {"src": "hurtlong1", "a": 18, "b": 26},
    "guard": {"src": "hurt2", "a": 0, "b": 1},
    "die": {"src": "die"},
    "win": {"src": "cast"},
    "charge": {"src": "charge", "loop": True},
}

FIGHTERS = {
    "naruto": {
        "dir": "naruto/jifengmingren",
        "name": "Naruto Uzumaki",
        "labels": {"heavy": "Clones das Sombras: Paraquedas", "special": "Rasengan Ultra-Gigante", "ultimate": "Estilo Vento: Rasen Shuriken"},
        "color": "#ff8a1f",
        "stats": {"hp": 1000, "walk": 210, "run": 430, "jump": 820, "weight": 1.0},
        "anims": {
            **COMMON,
            "jump_squat": {"src": "out", "a": 0, "b": 3},
            "l1": {"src": "attack", "a": 6, "b": 20, "speed": 1.35, "move": {"dmg": 40, "kind": "light", "hitstun": 0.28, "knock": [140, 0]}},
            "l2": {"src": "attack", "a": 30, "b": 40, "speed": 1.35, "move": {"dmg": 45, "kind": "light", "hitstun": 0.30, "knock": [160, 0]}},
            "l3": {"src": "attack", "a": 41, "b": 48, "speed": 1.1, "move": {"dmg": 70, "kind": "light", "hitstun": 0.5, "knock": [520, -380], "launch": True}},
            "air": {"src": "attack", "a": 34, "b": 40, "speed": 1.4, "move": {"dmg": 55, "kind": "air", "hitstun": 0.35, "knock": [220, 120], "hit_frames": [2]}},
            "heavy": {"src": "chase1", "a": 0, "b": 26, "speed": 1.25, "move": {"dmg": 110, "kind": "heavy", "hitstun": 0.6, "knock": [260, -760], "launch": True}},
            "special": {"src": "skill", "a": 0, "b": 60, "speed": 1.45, "scale": 0.5, "move": {"dmg": 190, "kind": "special", "cost": 1, "hitstun": 0.7, "knock": [700, -420], "launch": True}},
            "ultimate": {"src": "uniqueSkill", "step": 2, "scale": 0.5, "kill_black": True, "move": {"dmg": 380, "kind": "ultimate", "cost": 3, "hitstun": 1.0, "knock": [900, -600], "launch": True, "unblockable": True}},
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
            "jump_squat": {"src": "shunyi", "a": 0, "b": 2},
            "win": {"src": "cast", "scale": 0.5},
            "l1": {"src": "attack", "a": 0, "b": 9, "speed": 1.2, "move": {"dmg": 40, "kind": "light", "hitstun": 0.28, "knock": [140, 0]}},
            "l2": {"src": "attack", "a": 9, "b": 17, "speed": 1.2, "move": {"dmg": 45, "kind": "light", "hitstun": 0.30, "knock": [160, 0]}},
            "l3": {"src": "attack", "a": 18, "b": 30, "speed": 1.15, "move": {"dmg": 70, "kind": "light", "hitstun": 0.5, "knock": [520, -380], "launch": True}},
            "air": {"src": "attack", "a": 36, "b": 43, "speed": 1.3, "move": {"dmg": 55, "kind": "air", "hitstun": 0.35, "knock": [220, 120]}},
            "heavy": {"src": "chase1", "a": 0, "b": 28, "speed": 1.25, "scale": 0.5, "move": {"dmg": 110, "kind": "heavy", "hitstun": 0.6, "knock": [260, -760], "launch": True}},
            "special": {"src": "skill1", "a": 20, "b": 81, "speed": 1.5, "scale": 0.4, "move": {"dmg": 190, "kind": "special", "cost": 1, "hitstun": 0.7, "knock": [700, -420], "launch": True}},
            "ultimate": {"src": "uniqueSkill", "step": 3, "speed": 1.3, "scale": 0.35, "move": {"dmg": 380, "kind": "ultimate", "cost": 3, "hitstun": 1.0, "knock": [900, -600], "launch": True, "unblockable": True}},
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


def kill_black(im):
    """Fundo preto opaco de ultimates (tela escura do jogo original) vira transparente."""
    import numpy as np
    arr = np.array(im)
    m = (arr[..., 3] > 200) & (arr[..., 0] < 12) & (arr[..., 1] < 12) & (arr[..., 2] < 14)
    arr[m] = 0
    return Image.fromarray(arr, "RGBA")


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


def compute_hitbox(images, pivot, cell):
    """Caixa de impacto (coordenadas relativas aos pés, sem escala) dos pixels à frente do ninja."""
    px, py = pivot
    x0 = y0 = 10 ** 9
    x1 = y1 = -(10 ** 9)
    for im in images:
        a = im.getchannel("A").point(lambda v: 255 if v > 70 else 0)
        # só a área à frente do corpo
        front = int(px + 28)
        if front >= im.width:
            continue
        crop = a.crop((front, 0, im.width, im.height))
        bb = crop.getbbox()
        if not bb:
            continue
        x0 = min(x0, bb[0] + front)
        y0 = min(y0, bb[1])
        x1 = max(x1, bb[2] + front)
        y1 = max(y1, bb[3])
    if x1 < 0:
        return [20, -150, 130, -40]
    box = [x0 - px, y0 - py, x1 - px, y1 - py]
    # golpes "colados" precisam de alcance mínimo
    box[0] = min(box[0], 30)
    box[2] = max(box[2], 95)
    box[3] = min(box[3], 20)
    if box[3] - box[1] < 60:
        cy = (box[1] + box[3]) / 2
        box[1], box[3] = cy - 30, cy + 30
    return [round(v, 1) for v in box]


def build(pack_root, out_root, fid, cfg):
    root = os.path.join(pack_root, cfg["dir"])
    out = os.path.join(out_root, "assets", "fighters", fid)
    if os.path.isdir(out):
        shutil.rmtree(out)
    os.makedirs(os.path.join(out, "sfx"), exist_ok=True)

    packer = Packer()
    cache = {}  # (src, idx, scale, kill) -> frame record
    anims = {}
    needed_sounds = set()

    def add_frame(src, idx, scale, kb):
        key = (src, idx, scale, kb)
        if key in cache:
            return cache[key]
        im = Image.open(frame_path(root, src, idx)).convert("RGBA")
        if kb:
            im = kill_black(im)
        if scale != 1.0:
            im = im.resize((max(1, round(im.width * scale)), max(1, round(im.height * scale))), Image.LANCZOS)
        bb = im.getchannel("A").point(lambda v: 255 if v > 3 else 0).getbbox()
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
        start = a.get("a", 0)
        end = min(a.get("b", n - 1), n - 1)
        step = a.get("step", 1)
        cw, ch = meta["grid"]["cellWidth"], meta["grid"]["cellHeight"]
        scale = a.get("scale", auto_scale(cw, ch))
        kb = a.get("kill_black", False)
        pivot = [meta["anchor"]["pivotPxX"], meta["anchor"]["pivotPxY"]]
        idxs = list(range(start, end + 1, step))
        frames = [add_frame(src, i, scale, kb) for i in idxs]
        a_fps = fps / step * a.get("speed", 1.0)

        def to_local(ms):
            f = round(ms / 1000.0 * fps)
            if f < start or f > end:
                return None
            return (f - start) // step

        ev = meta.get("eventsMs", {})
        sounds = []
        for s in ev.get("sounds", []):
            lf = to_local(s["timeMs"])
            if lf is not None:
                sounds.append({"f": lf, "n": s["soundName"]})
                needed_sounds.add(s["soundName"])

        entry = {
            "fps": round(a_fps, 3),
            "loop": a.get("loop", False),
            "scale": scale,
            "pivot": pivot,
            "cell": [cw, ch],
            "frames": frames,
            "sounds": sounds,
        }

        if "move" in a:
            mv = dict(a["move"])
            hits = []
            seen = set()
            raw = []
            if "hit_frames" in mv:
                raw = [{"lf": f, "pct": None, "final": False} for f in mv.pop("hit_frames")]
            else:
                for h in ev.get("hitEvents", []):
                    if h["timeMs"] in seen:
                        continue
                    seen.add(h["timeMs"])
                    lf = to_local(h["timeMs"])
                    if lf is None:
                        continue
                    raw.append({"lf": lf, "pct": h.get("damagePercent"), "final": h.get("final", False)})
            if not raw:
                raw = [{"lf": len(idxs) // 2, "pct": None, "final": True}]
            # porcentagem: os sem valor dividem o que sobrou
            known = sum(r["pct"] for r in raw if r["pct"])
            unknown = [r for r in raw if not r["pct"]]
            rest = max(0, 100 - known) if unknown else 0
            for r in unknown:
                r["pct"] = rest / len(unknown) if rest > 0 else 100 / len(raw)
            total_pct = sum(r["pct"] for r in raw)
            for r in raw:
                src_idx = start + r["lf"] * step
                ims = []
                for k in (-1, 0, 1):
                    j = src_idx + k
                    if start <= j <= end:
                        im = Image.open(frame_path(root, src, j)).convert("RGBA")
                        ims.append(kill_black(im) if kb else im)
                box = compute_hitbox(ims, pivot, (cw, ch))
                hits.append({
                    "f": r["lf"],
                    "dmg": round(mv["dmg"] * r["pct"] / total_pct, 1),
                    "box": box,
                    "final": r["final"] or r is raw[-1],
                })
            mv["hits"] = hits
            mv["reach_px"] = meta.get("impactReachPx")
            mv["impact_center_x"] = meta.get("impactCenterX")
            entry["move"] = mv
        anims[name] = entry
        print(f"  {fid}.{name}: {len(frames)} frames, scale {scale}, fps {entry['fps']}" + (f", hits {[(h['f'], h['dmg']) for h in entry['move']['hits']]}" if 'move' in entry else ""))

    # aura global de charge
    aura_dir = os.path.join(root, cfg["aura"])
    with open(os.path.join(aura_dir, "charge_spritesheet.json"), encoding="utf-8") as f:
        ameta = json.load(f)["meta"]
    aframes = []
    for fn in sorted(os.listdir(os.path.join(aura_dir, "frames"))):
        im = Image.open(os.path.join(aura_dir, "frames", fn)).convert("RGBA")
        bb = im.getchannel("A").getbbox()
        if not bb:
            continue
        im = im.resize((round(im.width * AURA_SCALE), round(im.height * AURA_SCALE)), Image.LANCZOS)
        bb = im.getchannel("A").getbbox()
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

    # sons
    sounds = {}
    sdir = os.path.join(root, "audios", "animacoes")
    for s in sorted(needed_sounds):
        fn = s + ".mp3"
        if os.path.exists(os.path.join(sdir, fn)):
            shutil.copy(os.path.join(sdir, fn), os.path.join(out, "sfx", fn))
            sounds[s] = "sfx/" + fn
    # vozes extras para vitória / derrota
    voices = sorted(f for f in os.listdir(sdir) if f.startswith("yy_"))
    for v in voices:
        if not os.path.exists(os.path.join(out, "sfx", v)):
            shutil.copy(os.path.join(sdir, v), os.path.join(out, "sfx", v))
        sounds.setdefault(v[:-4], "sfx/" + v)

    # artes
    arts = {}
    for key, prefix in (("portrait", "03_retrato_medio"), ("closeup", "09_closeup_ultimate"), ("name", "10_nome_pt"), ("full", "01_arte_completa"), ("bg", "16_fundo")):
        for fn in os.listdir(os.path.join(root, "artes")):
            if fn.startswith(prefix):
                im = Image.open(os.path.join(root, "artes", fn)).convert("RGBA")
                if key == "bg" and im.width > 2048:
                    im = im.resize((2048, round(im.height * 2048 / im.width)), Image.LANCZOS)
                im.save(os.path.join(out, key + ".png"), optimize=True)
                arts[key] = key + ".png"
                break

    # vídeo da ultimate (Godot só reproduz Ogg Theora)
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
        "id": fid,
        "name": cfg["name"],
        "color": cfg["color"],
        "stats": cfg["stats"],
        "labels": cfg.get("labels", {}),
        "pages": pages,
        "arts": arts,
        "video": video,
        "sounds": sounds,
        "anims": anims,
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
