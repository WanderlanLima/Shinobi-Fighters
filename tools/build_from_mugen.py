#!/usr/bin/env python3
"""
Converte um personagem MUGEN (.def + .sff + .air + .cns + .snd) para o formato do jogo.

Uso: python3 tools/build_from_mugen.py <pasta_do_personagem> [pasta_do_projeto]

- Animações simples (parado, andar, reações) vêm direto do AIR.
- Golpes são simulados a partir do estado do CNS (mugen_compose.Sim): a animação do personagem
  e os Explod/Helper são compostos em cada quadro, a posição do corpo vira root motion e os
  acertos usam as caixas Clsn1 reais no tick em que o HitDef está ativo.
- Sprites pequenos (estilo "Academy") são ampliados com pixels nítidos (fighter.json "pixel").
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mugen  # noqa: E402
import mugen_compose as mc  # noqa: E402
from build_fighters import Packer, PAGE, PAD  # noqa: E402

VIS = 1.15  # mesma escala visual do Fighter.gd

# ------------------------------------------------------------------ personagens
# acao: animação do AIR; seq: várias animações em sequência; state: simula o estado do CNS.
# step: ticks do MUGEN por quadro exportado (2 = 30 fps, 3 = 20 fps).
CHARACTERS = {
    "abigail": {
        "def": "Abigail.def",
        "name": "Abigail Williams",
        "color": "#e98a3a",
        "screen_height": 175.0,  # altura do corpo na arena (px), igual aos outros lutadores
        "labels": {"heavy": "Investida das Sombras", "special": "Chave de Prata: Disparo", "ultimate": "Qliphoth Awakened"},
        "stats": {"hp": 1000, "walk": 210, "run": 450, "jump": 800, "weight": 1.0},
        "mask_color": (40, 12, 52),  # silhuetas brancas com mistura subtrativa (tentáculos) ficam escuras
        "portrait": (9000, 1),
        "voices": [(180, 0), (181, 0), (182, 0), (190, 0), (191, 0)],
        "anims": {
            "idle": {"action": 0, "loop": True},
            "walk": {"action": 20, "loop": True},
            "run": {"action": 100, "loop": True},
            "jump": {"action": 41, "loop": True},
            "jump_squat": {"action": 40},
            "dash": {"action": 100, "loop": True},
            "hurt": {"seq": [5000, 5005]},
            "hurt2": {"seq": [5010, 5015]},
            "air_hurt": {"seq": [5030, 5035, 5050], "loop": True},
            "knockdown": {"seq": [5100, 5110], "hold": 24},
            "getup": {"action": 5120},
            "guard": {"action": 120},
            "die": {"seq": [5100, 5110], "hold": 40},
            "win": {"action": 181},
            "charge": {"action": 0, "loop": True},
            "l1": {"state": 200, "move": {"dmg": 40, "kind": "light", "hitstun": 0.28, "knock": [140, 0]}},
            "l2": {"state": 201, "move": {"dmg": 45, "kind": "light", "hitstun": 0.30, "knock": [160, 0]}},
            "l3": {"state": 300, "move": {"dmg": 50, "kind": "light", "hitstun": 0.34, "knock": [180, 0]}},
            "l4": {"state": 302, "move": {"dmg": 70, "kind": "light", "hitstun": 0.5, "knock": [520, -380], "launch": True}},
            "air": {"state": 600, "move": {"dmg": 55, "kind": "air", "hitstun": 0.35, "knock": [220, 120]}},
            "heavy": {"state": 1000, "ticks": 45, "step": 3, "speed": 1.1,
                      "move": {"dmg": 110, "kind": "heavy", "hitstun": 0.6, "knock": [300, -700], "launch": True}},
            "special": {"state": 1300, "ticks": 126, "step": 3, "speed": 1.25, "merge": 10,
                        "move": {"dmg": 170, "kind": "special", "cost": 1, "hitstun": 0.5, "knock": [260, -300], "launch": True}},
            "ultimate": {"state": 1500, "ticks": 140, "follow": {120: 1501}, "step": 3, "approach": True, "merge": 12,
                         "move": {"dmg": 380, "kind": "ultimate", "cost": 3, "hitstun": 1.0, "knock": [420, -650],
                                  "launch": True, "unblockable": True}},
        },
    },
}


def _seq_action(air, ids, hold=0):
    frames = []
    for i in ids:
        frames += [dict(f) for f in air.get(i, {"frames": []})["frames"]]
    for f in frames:
        if f["time"] < 0:
            f["time"] = 30
    if hold and frames:
        frames[-1]["time"] = max(frames[-1]["time"], hold)
    return {"frames": frames, "loopstart": 0}


def _mask_white(im, color):
    """Silhueta branca (desenhada no MUGEN com mistura subtrativa) vira cor escura."""
    r, g, b, a = im.split()
    lum_min = min(r.getextrema()[0], g.getextrema()[0], b.getextrema()[0])
    colors = im.getcolors(4096)
    if not colors:
        return im
    solid = [c for n, c in colors if c[3] > 0]
    if solid and all(c[0] > 230 and c[1] > 230 and c[2] > 230 for c in solid) and lum_min >= 0:
        out = Image.new("RGBA", im.size, color + (0,))
        out.putalpha(a.point(lambda v: int(v * 0.92)))
        return out
    return im


def build(char_dir, out_root, fid, cfg):
    def_path = os.path.join(char_dir, cfg["def"])
    files = _read_def(def_path)
    base = os.path.dirname(def_path)
    sff = mugen.SFF(os.path.join(base, files["sprite"]))
    air = mugen.parse_air(open(os.path.join(base, files["anim"]), encoding="latin-1").read())
    states = {}
    for key in ("cns", "st", "stcommon", "cmd"):
        if key in files:
            p = os.path.join(base, files[key])
            if os.path.exists(p):
                for k, v in mugen.parse_cns(open(p, encoding="latin-1").read()).items():
                    states.setdefault(k, v)
    snd = mugen.parse_snd(os.path.join(base, files["sound"])) if "sound" in files else {}

    # escala: altura do corpo no idle -> screen_height na arena
    idle_im, _, _ = mc.render_frame(sff, [(air[0]["frames"][0], 0, 0, False, 0)])
    body_h = idle_im.getchannel("A").getbbox()
    body_h = (body_h[3] - body_h[1]) if body_h else 45
    up = cfg["screen_height"] / VIS / body_h  # px nativos por px MUGEN
    print(f"  altura do corpo {body_h}px MUGEN -> ampliação {up:.2f}x (tela {up * VIS:.2f}x)")
    scale = 1.0 / up  # atlas em px MUGEN

    out = os.path.join(out_root, "assets", "fighters", fid)
    if os.path.isdir(out):
        shutil.rmtree(out)
    os.makedirs(os.path.join(out, "sfx"), exist_ok=True)
    packer = Packer()
    anims = {}
    used_sounds = {}
    mask = tuple(cfg.get("mask_color", (30, 10, 40)))

    for name, a in cfg["anims"].items():
        step = a.get("step", 2)
        sim = mc.Sim(sff, air, states)
        if "state" in a:
            st_anim = None
            ticks = a.get("ticks")
            if ticks is None:
                st = states.get(a["state"], {"params": {}})
                an = st["params"].get("anim", "stateno")
                an_no = a["state"] if an.strip().lower() == "stateno" else int(mc.num(an) or a["state"])
                ticks = mc.AnimPlayer(air[an_no]).total
            sim.run(a["state"], ticks, follow_states=a.get("follow"))
        else:
            act = _seq_action(air, a["seq"], a.get("hold", 0)) if "seq" in a else air[a["action"]]
            air_key = -100000 - len(anims)
            air[air_key] = act
            ticks = mc.AnimPlayer(act).total or 1
            sim.run(-999999, ticks, root_anim=air_key)
        tick_list = list(range(0, max(ticks, 1), step))
        renders = []
        for t in tick_list:
            layers = sim.layers_at(t)
            im, x0, y0 = mc.render_frame(sff, layers, mask_fn=lambda i: _mask_white(i, mask))
            renders.append((im, x0, y0))
        valid = [r for r in renders if r[0] is not None]
        if not valid:
            print(f"  {name}: sem quadros, pulado")
            continue
        X0 = min(r[1] for r in valid)
        Y0 = min(r[2] for r in valid)
        X1 = max(r[1] + r[0].width for r in valid)
        Y1 = max(r[2] + r[0].height for r in valid)
        frames = []
        for im, x0, y0 in renders:
            if im is None:
                frames.append({"p": -1, "r": [0, 0, 0, 0], "o": [0, 0]})
                continue
            bb = im.getchannel("A").getbbox()
            if not bb:
                frames.append({"p": -1, "r": [0, 0, 0, 0], "o": [0, 0]})
                continue
            crop = im.crop(bb)
            page, x, y = packer.add(crop)
            frames.append({"p": page, "r": [x, y, crop.width, crop.height], "o": [x0 - X0 + bb[0], y0 - Y0 + bb[1]]})
        fps = mc.TICKS / step * a.get("speed", 1.0)
        entry = {
            "fps": round(fps, 3),
            "loop": a.get("loop", False),
            "scale": round(scale, 6),
            "pivot": [round(-X0 * up, 2), round(-Y0 * up, 2)],
            "cell": [round((X1 - X0) * up), round((Y1 - Y0) * up)],
            "bounds": [round(X0 * up), round(Y0 * up), round(X1 * up), round(Y1 * up)],
            "frames": frames,
            "sounds": [],
        }
        body = [round(sim.root_x(t) * up, 1) for t in tick_list]
        if max(abs(v) for v in body) > 15:
            entry["body"] = body
        for snd_ev in sim.sounds:
            key = snd_ev["key"]
            if key in snd:
                sname = f"s_{key[0]}_{key[1]}"
                used_sounds[sname] = key
                entry["sounds"].append({"f": min(len(frames) - 1, snd_ev["t"] // step), "n": sname})
        if "move" in a:
            entry["move"] = _move(a, sim, step, up, len(frames))
        anims[name] = entry
        extra = ""
        if "move" in entry:
            extra = " hits " + str([(h["f"], h["dmg"], [round(v) for v in h["box"]]) for h in entry["move"]["hits"]][:4])
        print(f"  {fid}.{name}: {len(frames)}f fps {entry['fps']} cell {entry['cell']} body {'sim' if 'body' in entry else 'não'}{extra}")

    pages = []
    for i, p in enumerate(packer.pages):
        h = 1
        while h < p["used_h"] + PAD:
            h *= 2
        img = p["img"].crop((0, 0, PAGE, min(PAGE, h)))
        fn = f"atlas_{i}.png"
        img.save(os.path.join(out, fn))
        pages.append(fn)
        print(f"  página {fn}: {img.size}")

    # sons (WAV -> OGG) e vozes
    sounds = {}
    voice_keys = [k for k in cfg.get("voices", []) if k in snd]
    for i, key in enumerate(voice_keys):
        used_sounds[f"yy_{i}"] = key
    for sname, key in used_sounds.items():
        dst = os.path.join(out, "sfx", sname + ".ogg")
        if _wav_to_ogg(snd[key], dst):
            sounds[sname] = "sfx/" + sname + ".ogg"

    # artes: retrato do grupo 9000, ampliado com pixels nítidos
    arts = {}
    pk = tuple(cfg.get("portrait", (9000, 1)))
    sp = sff.get(*pk)
    if sp is not None:
        im = sp.image()
        big = im.resize((im.width * 4, im.height * 4), Image.NEAREST)
        for key in ("portrait", "closeup"):
            big.save(os.path.join(out, key + ".png"))
            arts[key] = key + ".png"
    # arte de corpo inteiro (card da seleção e resultado): pose de vitória ampliada, fundo transparente
    full = _pose_art(sff, air, cfg.get("pose", [181, 0]))
    if full is not None:
        full.save(os.path.join(out, "full.png"))
        arts["full"] = "full.png"
    elif "portrait" in arts:
        shutil.copy(os.path.join(out, "portrait.png"), os.path.join(out, "full.png"))
        arts["full"] = "full.png"

    data = {
        "id": fid, "name": cfg["name"], "color": cfg["color"], "stats": cfg["stats"],
        "labels": cfg.get("labels", {}), "pages": pages, "arts": arts, "video": None,
        "sounds": sounds, "anims": anims, "pixel": True, "source": "mugen",
    }
    with open(os.path.join(out, "fighter.json"), "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, separators=(",", ":"))


def _pose_art(sff, air, actions):
    """Último quadro da primeira animação de pose que existir, recortado e ampliado (~420 px)."""
    for act in actions:
        if act not in air or not air[act]["frames"]:
            continue
        fr = air[act]["frames"][-1]
        im, _, _ = mc.render_frame(sff, [(fr, fr["x"], fr["y"], fr["blend"].startswith("A"), 0)])
        if im is None:
            continue
        bb = im.getchannel("A").getbbox()
        if not bb:
            continue
        im = im.crop(bb)
        k = max(1, round(420 / im.height))
        return im.resize((im.width * k, im.height * k), Image.NEAREST)
    return None


def _move(a, sim, step, up, n_frames):
    mv = dict(a["move"])
    # um acerto por trecho contínuo de HitDef ativo com Clsn1, juntando acertos próximos
    events = []
    last_t = {}
    for h in sorted(sim.hits, key=lambda h: h["t"]):
        boxes = sim.hit_boxes(h)
        if not boxes:
            continue
        aid = id(h["actor"])
        cont = last_t.get(aid) == h["t"] - 1
        last_t[aid] = h["t"]
        if cont:
            continue
        events.append({"t": h["t"], "boxes": boxes, "damage": max(h["damage"], 1.0)})
    merge = a.get("merge", 4)
    hits = []
    for e in events:
        if hits and e["t"] - hits[-1]["t"] < merge:
            hits[-1]["boxes"] += e["boxes"]
            hits[-1]["damage"] += e["damage"]
            continue
        hits.append(dict(e))
    if not hits:
        hits = [{"t": (n_frames // 2) * step, "boxes": [[0, -40, 40, 0]], "damage": 1.0}]
    total = sum(h["damage"] for h in hits)
    out = []
    for i, h in enumerate(hits):
        x0 = min(b[0] for b in h["boxes"])
        y0 = min(b[1] for b in h["boxes"])
        x1 = max(b[2] for b in h["boxes"])
        y1 = max(b[3] for b in h["boxes"])
        out.append({
            "f": min(n_frames - 1, h["t"] // step),
            "dmg": round(mv["dmg"] * h["damage"] / total, 1),
            "box": [round(x0 * up, 1), round(y0 * up, 1), round(x1 * up, 1), round(min(y1, 4) * up, 1)],
            "final": i == len(hits) - 1,
        })
    # dois acertos no mesmo quadro exportado: soma
    merged = []
    for h in out:
        if merged and merged[-1]["f"] == h["f"]:
            m = merged[-1]
            m["dmg"] = round(m["dmg"] + h["dmg"], 1)
            m["box"] = [min(m["box"][0], h["box"][0]), min(m["box"][1], h["box"][1]), max(m["box"][2], h["box"][2]), max(m["box"][3], h["box"][3])]
            m["final"] = h["final"]
        else:
            merged.append(h)
    mv["hits"] = merged
    if a.get("approach"):
        b0 = merged[0]["box"]
        mv["approach"] = round(min(max((b0[0] + b0[2]) / 2.0, 60.0), 520.0), 1)
    return mv


def _read_def(path):
    files = {}
    section = ""
    for raw in open(path, encoding="latin-1").read().splitlines():
        line = raw.split(";", 1)[0].strip()
        if line.startswith("["):
            section = line.strip("[]").strip().lower()
            continue
        if section == "files" and "=" in line:
            k, v = line.split("=", 1)
            files[k.strip().lower()] = v.strip().replace("\\", "/")
    return files


def _wav_to_ogg(wav, dst):
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tmp:
        tmp.write(wav)
        src = tmp.name
    r = subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", src, "-c:a", "libvorbis", "-q:a", "4", dst])
    os.unlink(src)
    return r.returncode == 0


def main():
    char_dir = sys.argv[1]
    out_root = sys.argv[2] if len(sys.argv) > 2 else "."
    fid = sys.argv[3] if len(sys.argv) > 3 else next(iter(CHARACTERS))
    print(f"== {fid}")
    build(char_dir, out_root, fid, CHARACTERS[fid])


if __name__ == "__main__":
    main()
