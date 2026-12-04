#!/usr/bin/env python3
"""
Converte um ninja exportado pelo Shinobi-Fighters-Extractor (`naruto-exportar <id>`, pasta
naruto_godot/<id>/) para o formato do jogo de luta (assets/fighters/<fid>/fighter.json + atlas).

Uso: python3 build_from_extrator.py <pasta_naruto_godot/<id>> <pasta_do_projeto_godot> [retrato.png]

Diferenças em relação a build_fighters.py (exportação do Shinobi Sprite Studio):
  - o ator vem como clipes da Unity com várias camadas de sprite (corpo PRS0/PRS1, rastro FX0 e
    nós sem nome); cada quadro é a composição de todas as camadas no tempo amostrado;
  - o pivô de cada sprite já vem em `offset_godot` (px a partir dos pés), então não há célula
    fixa: a célula de cada animação é a união dos quadros;
  - os quadros de impacto e as hitboxes do jogo original ficam no logicdata cifrado, então o
    quadro do acerto é estimado (primeiro quadro do rastro FX0, ou o de maior alcance à frente).
"""
import json
import os
import shutil
import subprocess
import sys

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_fighters import Packer, PAD, PAGE, compute_hitbox, _cap  # noqa: E402

PPU = 100.0          # 1 unidade Unity = 100 px
FPS = 30.0           # os clipes do jogo original são chaveados a 30 fps
SIZE = 0.8           # px do sprite original -> px nativos do jogo (Kakashi ~145 px, Sasuke ~165 px)

FIGHTERS = {
    "90003": {
        "fid": "sasuke_classico",
        "prefab": "90003_p",
        "name": "Sasuke Uchiha [Clássico]",
        "color": "#4f7dff",
        "labels": {"heavy": "Shishi Rendan", "special": "Katon: Gōkakyū no Jutsu", "ultimate": "Chidori"},
        "stats": {"hp": 1000, "walk": 220, "run": 460, "jump": 820, "weight": 1.0},
        # seg = lista de (clipe, t0, t1) em segundos; t1=None vai até o fim do clipe.
        # hits = tempos (s, na animação montada) dos acertos; sem hits = estimado.
        "anims": {
            "idle": {"seg": [("idle", 0, None)], "loop": True},
            "walk": {"seg": [("zz_move", 0, None)], "loop": True, "speed": 0.6},
            "run": {"seg": [("zz_move", 0, None)], "loop": True},
            "dash": {"seg": [("zz_move", 0, None)], "loop": True, "speed": 1.2},
            "jump_squat": {"seg": [("zz_Jump_out", 0.1, 0.2)]},
            "jump": {"seg": [("zz_Jump_in", 0, None)], "loop": True},
            "hurt": {"seg": [("get_hit_1", 0, None), ("reel", 0.0, 0.2)]},
            "hurt2": {"seg": [("get_hit_2", 0, None), ("reel", 0.0, 0.2)]},
            "air_hurt": {"seg": [("Float", 0.0, 0.27)]},
            "knockdown": {"seg": [("Float", 0.27, None), ("lie_down", 0, None)]},
            "getup": {"seg": [("lie_got_up", 0, None), ("reel", 0.2, None)]},
            "guard": {"seg": [("get_hit", 0, None)]},
            "die": {"seg": [("Float", 0.0, None), ("lie_down", 0, None)]},
            "win": {"seg": [("zz_Jump_in_1", 0, None), ("idle", 0, None)]},
            "charge": {"seg": [("Ultra_kill", 0.1, 0.9)], "loop": True},
            "l1": {"seg": [("attack_1", 0, None)], "speed": 1.15,
                   "move": {"dmg": 40, "kind": "light", "hitstun": 0.28, "knock": [140, 0]}},
            "l2": {"seg": [("attack_2", 0, None)], "speed": 1.15,
                   "move": {"dmg": 45, "kind": "light", "hitstun": 0.30, "knock": [160, 0]}},
            "l3": {"seg": [("attack_3", 0, None)], "speed": 1.1,
                   "move": {"dmg": 50, "kind": "light", "hitstun": 0.34, "knock": [180, 0]}},
            "l4": {"seg": [("attack_4", 0, None)], "speed": 1.1,
                   "move": {"dmg": 70, "kind": "light", "hitstun": 0.5, "knock": [520, -380], "launch": True}},
            "air": {"seg": [("attack_2", 0, 0.4)], "speed": 1.3,
                    "move": {"dmg": 55, "kind": "air", "hitstun": 0.35, "knock": [220, 120]}},
            "heavy": {"seg": [("skill_A_1", 0, None), ("skill_A_2", 0, None), ("skill_A_3", 0, None)], "speed": 1.15,
                      "move": {"dmg": 110, "kind": "heavy", "hitstun": 0.6, "knock": [260, -760], "launch": True}},
            "special": {"seg": [("skill_B", 0, None)], "speed": 1.1, "approach": True, "reach": 360,
                        "hits": [0.75, 0.95, 1.15, 1.4],
                        "move": {"dmg": 190, "kind": "special", "cost": 1, "hitstun": 0.7, "knock": [300, -460], "launch": True}},
            "ultimate": {"seg": [("Ultra_kill", 0, None), ("Ultra_kill_2", 0, None), ("Ultra_kill_3", 0, None)],
                         "approach": True, "cut": 0.5, "hits": [1.45, 1.7, 1.95, 2.3],
                         "move": {"dmg": 380, "kind": "ultimate", "cost": 3, "hitstun": 1.0, "knock": [280, -650],
                                  "launch": True, "unblockable": True}},
        },
        # efeitos desenhados por cima dos quadros (aproximação: no jogo original são cenas de
        # partículas/malhas, ver naruto_godot/<id>/efeitos/). Texturas em efeitos/texturas.
        "efeitos": {
            "skill_B": [{"tipo": "bola", "tex": "fir_cp_ps_0007.png", "grade": [4, 4], "t0": 0.35, "t1": 2.0,
                         "de": [60, -150], "ate": [230, -130], "tam": [70, 280], "cresce": 0.75}],
            "Ultra_kill": [{"tipo": "mao", "tex": "lig_seq_charles_0003.png", "grade": [2, 2], "t0": 0.25, "t1": 0.85,
                            "tam": 90, "faixa_y": [-90, -5]}],
            "Ultra_kill_2": [{"tipo": "mao", "tex": "lig_seq_charles_0003.png", "grade": [2, 2], "t0": 0, "t1": None,
                              "tam": 120, "faixa_y": [-160, -60]}],
            "Ultra_kill_3": [{"tipo": "mao", "tex": "lig_seq_charles_0003.png", "grade": [2, 2], "t0": 0, "t1": 0.7,
                              "tam": 120, "faixa_y": [-160, -60]}],
        },
        # som tocado no primeiro quadro: anim -> (banco, arquivo)
        "sons": {"l1": ("nj_sasuke", "attm_4.ogg"), "l3": ("nj_sasuke", "attm_5.ogg"),
                 "ultimate": ("nj_sasuke", "1ssk_ougi_ex_001.ogg")},
    },
}


class Ator:
    """Lê um ator exportado e compõe as camadas de sprite de um clipe num tempo t."""

    def __init__(self, raiz, prefab):
        self.raiz = raiz
        with open(os.path.join(raiz, "sprites.json"), encoding="utf-8") as f:
            self.sprites = json.load(f)
        with open(os.path.join(raiz, "ator", prefab + ".json"), encoding="utf-8") as f:
            d = json.load(f)
        self.clips = {c["nome"]: c for c in d["animators"][0]["clips"]}
        self._img = {}

    def img(self, nome):
        if nome not in self._img:
            info = self.sprites[nome]
            self._img[nome] = Image.open(os.path.join(self.raiz, info["arquivo"])).convert("RGBA")
        return self._img[nome]

    @staticmethod
    def _valor(chaves, t, campo, degrau):
        antes = [k for k in chaves if k["t"] <= t + 1e-6]
        if not antes:
            return chaves[0].get(campo)
        k0 = antes[-1]
        if degrau:
            return k0.get(campo)
        depois = [k for k in chaves if k["t"] > t + 1e-6]
        if not depois or k0.get(campo) is None:
            return k0.get(campo)
        k1 = depois[0]
        a = (t - k0["t"]) / (k1["t"] - k0["t"])
        return k0[campo] + (k1[campo] - k0[campo]) * a

    def camadas(self, clip, t):
        """[(no, sprite, x, y, alfa)], x/y = canto do sprite em px a partir dos pés."""
        nos = {}
        for tr in self.clips[clip]["trilhas"]:
            n = nos.setdefault(tr["no"], {"sprite": None, "x": 0.0, "y": 0.0, "a": 1.0})
            at = tr["atributo"]
            if at == "m_Sprite":
                n["sprite"] = self._valor(tr["chaves"], t, "sprite", True)
            elif at in ("posicao[x]", "posicao[y]"):
                n[at[8]] = float(self._valor(tr["chaves"], t, "valor", False) or 0.0)
            elif at == "m_Color.a":
                n["a"] = float(self._valor(tr["chaves"], t, "valor", False) or 0.0)
        out = []
        for no, n in sorted(nos.items(), key=lambda kv: (kv[0].endswith("FX0"), kv[0])):
            if not n["sprite"] or n["a"] <= 0.01:
                continue
            ox, oy = self.sprites[n["sprite"]]["offset_godot"]
            out.append((no, n["sprite"], round(ox + n["x"] * PPU), round(oy - n["y"] * PPU), round(n["a"], 2)))
        return out

    def compor(self, cam, so_corpo=False, extras=()):
        """Imagem composta e canto (x0, y0) a partir dos pés. extras = [(imagem, x, y)] por cima."""
        if so_corpo:
            cam = [c for c in cam if "MainTexture" in c[0]]
            extras = ()
        if not cam and not extras:
            return None, (0, 0)
        boxes = [(x, y, x + self.img(s).width, y + self.img(s).height) for _, s, x, y, _ in cam]
        boxes += [(x, y, x + im.width, y + im.height) for im, x, y in extras]
        x0, y0 = min(b[0] for b in boxes), min(b[1] for b in boxes)
        x1, y1 = max(b[2] for b in boxes), max(b[3] for b in boxes)
        tela = Image.new("RGBA", (x1 - x0, y1 - y0), (0, 0, 0, 0))
        for (_, s, x, y, a), b in zip(cam, boxes):
            im = self.img(s)
            if a < 1.0:
                im = im.copy()
                im.putalpha(im.getchannel("A").point(lambda v, a=a: int(v * a)))
            tela.alpha_composite(im, (b[0] - x0, b[1] - y0))
        for im, x, y in extras:
            tela.alpha_composite(im, (x - x0, y - y0))
        return tela, (x0, y0)


class Efeitos:
    """Efeitos aproximados (bola de fogo, raio na mão) a partir das texturas dos efeitos."""

    def __init__(self, ator, specs):
        self.ator = ator
        self.specs = specs
        self._cel = {}

    def celulas(self, tex, grade):
        if tex not in self._cel:
            im = Image.open(os.path.join(self.ator.raiz, "efeitos", "texturas", tex)).convert("RGBA")
            gx, gy = grade
            w, h = im.width // gx, im.height // gy
            cels = []
            for j in range(gy):
                for i in range(gx):
                    c = im.crop((i * w, j * h, (i + 1) * w, (j + 1) * h))
                    if c.getchannel("A").getbbox():
                        cels.append(c)
            self._cel[tex] = cels
        return self._cel[tex]

    def mao(self, cam, faixa):
        """Ponto mais à frente do corpo dentro da faixa de altura (a mão estendida)."""
        im, (x0, y0) = self.ator.compor(cam, so_corpo=True)
        if im is None:
            return None
        a = im.getchannel("A")
        ya, yb = max(0, faixa[0] - y0), min(im.height, faixa[1] - y0)
        if yb <= ya:
            return None
        bb = a.crop((0, ya, im.width, yb)).point(lambda v: 255 if v > 110 else 0).getbbox()
        if not bb:
            return None
        sub = a.crop((bb[2] - 1, ya, bb[2], yb))
        col = sub.point(lambda v: 255 if v > 110 else 0).getbbox()
        y = ya + ((col[1] + col[3]) // 2 if col else (bb[1] + bb[3]) // 2)
        return x0 + bb[2] - 6, y0 + y

    def extras(self, clip, t, cam):
        """[(chave, imagem, x, y)] para o quadro."""
        out = []
        for k, sp in enumerate(self.specs.get(clip, [])):
            dur = self.ator.clips[clip]["duracao"]
            t1 = dur if sp["t1"] is None else sp["t1"]
            if not (sp["t0"] <= t + 1e-6 < t1):
                continue
            u = t - sp["t0"]
            cels = self.celulas(sp["tex"], sp["grade"])
            fade = min(1.0, (t1 - t) / 0.2)
            if sp["tipo"] == "bola":
                p = min(1.0, u / sp["cresce"])
                e = 1 - (1 - p) ** 2
                cx = sp["de"][0] + (sp["ate"][0] - sp["de"][0]) * e
                cy = sp["de"][1] + (sp["ate"][1] - sp["de"][1]) * e
                tam = sp["tam"][0] + (sp["tam"][1] - sp["tam"][0]) * e
                n = int(u * 20)
                # três labaredas sobrepostas, girando pelos quadros da textura
                for j, (dx, dy, f) in enumerate(((0, 0, 1.0), (-0.22, 0.12, 0.8), (0.2, -0.1, 0.75))):
                    s = max(8, int(tam * f))
                    im = cels[(n + j * 5) % len(cels)].resize((s, s), Image.LANCZOS)
                    if fade < 1.0:
                        im.putalpha(im.getchannel("A").point(lambda v, f=fade: int(v * f)))
                    x = int(cx + dx * tam - s / 2)
                    y = int(cy + dy * tam - s / 2)
                    out.append((("bola", k, j, n % len(cels), s, x, y, round(fade, 2)), im, x, y))
            elif sp["tipo"] == "mao":
                pos = self.mao(cam, sp["faixa_y"])
                if pos is None:
                    continue
                n = int(u * 15) % len(cels)
                s = sp["tam"]
                im = cels[n].resize((s, s), Image.LANCZOS)
                if fade < 1.0:
                    im.putalpha(im.getchannel("A").point(lambda v, f=fade: int(v * f)))
                x, y = int(pos[0] - s * 0.35), int(pos[1] - s / 2)
                out.append((("mao", k, n, s, x, y, round(fade, 2)), im, x, y))
        return out


def amostras(ator, seg):
    """Lista de (clipe, t, inicio_do_segmento) amostrada a FPS."""
    out = []
    for clip, t0, t1 in seg:
        dur = ator.clips[clip]["duracao"]
        t1 = dur if t1 is None else min(t1, dur)
        n = max(1, int(round((t1 - t0) * FPS)))
        for i in range(n):
            out.append((clip, t0 + i / FPS, i == 0))
    return out


def body_x(im, x0):
    """Centro horizontal do corpo (px originais a partir dos pés)."""
    bb = im.getchannel("A").point(lambda v: 255 if v > 110 else 0).getbbox()
    if not bb:
        return 0.0
    return (bb[0] + bb[2]) / 2 + x0


def build(src, out_root, cfg, retrato=None):
    fid = cfg["fid"]
    ator = Ator(src, cfg["prefab"])
    out = os.path.join(out_root, "assets", "fighters", fid)
    if os.path.isdir(out):
        shutil.rmtree(out)
    os.makedirs(os.path.join(out, "sfx"), exist_ok=True)

    packer = Packer()
    cache = {}
    anims = {}
    s = 1.0 / SIZE  # os PNGs ficam na resolução original; o jogo reduz pelo campo "scale"

    efx = Efeitos(ator, cfg.get("efeitos", {}))
    for name, a in cfg["anims"].items():
        smp = amostras(ator, a["seg"])
        cams = [ator.camadas(c, t) for c, t, _ in smp]
        exs = [efx.extras(c, t, cam) for (c, t, _), cam in zip(smp, cams)]
        comps = []
        for cam, ex in zip(cams, exs):
            key = tuple(cam) + tuple(e[0] for e in ex)
            if key not in cache:
                im, (x0, y0) = ator.compor(cam, extras=[e[1:] for e in ex])
                if im is None:
                    cache[key] = (None, 0, 0)
                else:
                    bb = im.getchannel("A").point(lambda v: 255 if v > 3 else 0).getbbox()
                    if not bb:
                        cache[key] = (None, 0, 0)
                    else:
                        t = im.crop(bb)
                        page, x, y = packer.add(t)
                        cache[key] = ({"p": page, "r": [x, y, t.width, t.height]}, x0 + bb[0], y0 + bb[1])
            comps.append(cache[key])

        # célula = união dos quadros (px originais); pivô = pés dentro da célula
        vis = [c for c in comps if c[0]]
        ux0 = min(c[1] for c in vis)
        uy0 = min(c[2] for c in vis)
        ux1 = max(c[1] + c[0]["r"][2] for c in vis)
        uy1 = max(max(c[2] + c[0]["r"][3] for c in vis), 0)
        frames = []
        for rec, x, y in comps:
            if rec is None:
                frames.append({"p": -1, "r": [0, 0, 0, 0], "o": [0, 0]})
            else:
                frames.append({"p": rec["p"], "r": rec["r"], "o": [x - ux0, y - uy0]})

        entry = {
            "fps": round(FPS * a.get("speed", 1.0), 3),
            "loop": a.get("loop", False),
            "scale": round(s, 4),
            "pivot": [round(-ux0 * SIZE, 2), round(-uy0 * SIZE, 2)],
            "cell": [round((ux1 - ux0) * SIZE), round((uy1 - uy0) * SIZE)],
            "bounds": [round(ux0 * SIZE), round(uy0 * SIZE), round(ux1 * SIZE), round(uy1 * SIZE)],
            "frames": frames,
            "sounds": [],
        }

        # deslocamento do corpo (para o nó acompanhar golpes que avançam)
        corpo = []
        for cam in cams:
            im, (x0, _) = ator.compor(cam, so_corpo=True)
            corpo.append(body_x(im, x0) * SIZE if im is not None else 0.0)
        track = [round(v - corpo[0], 1) for v in corpo]
        if name not in ("idle", "walk", "run", "dash") and max(abs(v) for v in track) > 15:
            entry["body"] = track
        else:
            track = [0.0] * len(frames)

        if "cut" in a:
            entry["cut_frame"] = min(len(frames) - 1, int(round(a["cut"] * FPS)))
            entry["cut_video"] = False

        if "move" in a:
            mv = dict(a["move"])
            if "hits" in a:
                hf = [min(len(frames) - 1, int(round(t * FPS))) for t in a["hits"]]
            else:
                # primeiro quadro de cada trecho com rastro FX0 (o golpe visível)
                hf = []
                ant = False
                for i, cam in enumerate(cams):
                    fx = any(c[0].endswith("FX0") for c in cam)
                    if fx and not ant:
                        hf.append(i)
                    ant = fx
                if not hf:
                    # sem rastro: quadro de maior alcance à frente do corpo
                    alc = []
                    for i, cam in enumerate(cams):
                        im, (x0, _) = ator.compor(cam, extras=[e[1:] for e in exs[i]])
                        alc.append((x0 + im.width) * SIZE - track[i] if im is not None else -1e9)
                    hf = [max(range(len(alc)), key=lambda i: alc[i])]
            hits = []
            for k, f in enumerate(hf):
                im, (x0, y0) = ator.compor(cams[f], extras=[e[1:] for e in exs[f]])
                im = im.resize((max(1, round(im.width * SIZE)), max(1, round(im.height * SIZE))), Image.LANCZOS)
                pivot = [-x0 * SIZE, -y0 * SIZE]
                hits.append({
                    "f": f,
                    "dmg": round(mv["dmg"] / len(hf), 1),
                    "box": _cap(compute_hitbox(im, pivot, track[f]), a.get("reach")),
                    "final": k == len(hf) - 1,
                })
            mv["hits"] = hits
            if a.get("approach"):
                b0 = hits[0]["box"]
                mv["approach"] = round(min(max((b0[0] + b0[2]) / 2.0, 60.0), 520.0), 1)
            entry["move"] = mv
        anims[name] = entry
        extra = ""
        if "move" in entry:
            extra = f" hits {[(h['f'], h['dmg'], h['box']) for h in entry['move']['hits']]} approach {entry['move'].get('approach')}"
        print(f"  {fid}.{name}: {len(frames)}f cell {entry['cell']} bounds {entry['bounds']} body {'sim' if 'body' in entry else 'não'}{extra}")

    # aura de charge: a mesma dos outros lutadores (recortada do atlas do Kakashi)
    kk = os.path.join(out_root, "assets", "fighters", "kakashi")
    with open(os.path.join(kk, "fighter.json"), encoding="utf-8") as f:
        kdata = json.load(f)
    ka = dict(kdata["anims"]["aura"])
    kpages = [Image.open(os.path.join(kk, p)).convert("RGBA") for p in kdata["pages"]]
    afr = []
    for fr in ka["frames"]:
        if fr["p"] < 0:
            afr.append(fr)
            continue
        x, y, w, h = fr["r"]
        page, nx, ny = packer.add(kpages[fr["p"]].crop((x, y, x + w, y + h)))
        afr.append({"p": page, "r": [nx, ny, w, h], "o": fr["o"]})
    ka["frames"] = afr
    anims["aura"] = ka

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

    # sons dos golpes: vozes/efeitos do banco do personagem, tocados no primeiro quadro
    sounds = {}
    adir = os.path.join(src, "audio")
    cat = {}
    if os.path.exists(os.path.join(adir, "catalogo.json")):
        with open(os.path.join(adir, "catalogo.json"), encoding="utf-8") as f:
            cat = json.load(f)
    voz = cfg.get("sons", {})
    for anim_name, (pasta, arq) in voz.items():
        p = os.path.join(adir, pasta, arq)
        if os.path.exists(p) and anim_name in anims:
            shutil.copy(p, os.path.join(out, "sfx", arq))
            sounds[arq[:-4]] = "sfx/" + arq
            anims[anim_name]["sounds"].append({"f": 0, "n": arq[:-4]})

    arts = {}
    if retrato and os.path.exists(retrato):
        im = Image.open(retrato).convert("RGBA")
        bb = im.getchannel("A").getbbox()
        if bb:
            im = im.crop(bb)
        for key in ("portrait", "closeup", "full"):
            im.save(os.path.join(out, key + ".png"), optimize=True)
            arts[key] = key + ".png"

    video = None
    vdir = os.path.join(src, "video")
    mp4 = [f for f in os.listdir(vdir) if f.endswith(".mp4")] if os.path.isdir(vdir) else []
    if mp4 and shutil.which("ffmpeg"):
        dst = os.path.join(out, "ultimate.ogv")
        r = subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", os.path.join(vdir, mp4[0]), "-an",
                            "-vf", "scale=854:-2", "-c:v", "libtheora", "-q:v", "7", dst])
        if r.returncode == 0:
            video = "ultimate.ogv"
            anims["ultimate"]["cut_video"] = True

    data = {
        "id": fid, "name": cfg["name"], "color": cfg["color"], "stats": cfg["stats"],
        "labels": cfg.get("labels", {}), "pages": pages, "arts": arts, "video": video,
        "sounds": sounds, "anims": anims,
    }
    with open(os.path.join(out, "fighter.json"), "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
    print(f"  ok: {out} (vídeo: {video}, artes: {list(arts)})")


def main():
    src, out_root = sys.argv[1], sys.argv[2]
    retrato = sys.argv[3] if len(sys.argv) > 3 else None
    rid = os.path.basename(os.path.normpath(src))
    print(f"== {rid}")
    build(src, out_root, FIGHTERS[rid], retrato)


if __name__ == "__main__":
    main()
