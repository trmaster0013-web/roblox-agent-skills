"""sfxtool: render, measure, audition and prepare sound-effect recipes made with sfxkit.

  sfx render RECIPE.py --out DIR [--open]   render every variant -> WAVs, analysis PNGs, sheet.png, audition.html, JSON
  sfx prepare IN.wav --name NAME --out DIR [--rms -16] [--volume-note]   trim, fade, loudness-match for Roblox
  sfx analyze FILE.wav [...]                 measurements only
  sfx play FILE.wav [...]                    play on this Mac's speakers (afplay), one after another
  sfx overlay BASE.wav OTHER.wav --at S [--gain G] [--base-gain G] --out PREFIX   preview two sounds mixed (wav + png)

A recipe is a Python file:
    from sfxkit import *
    SOUND = {"name": "Coin_Pickup", "brief": "what the user asked for, in their words", "use": "where it plays"}
    def variant_a(): ...return a numpy array
    VARIANTS = {"A_bright": variant_a, "B_softer": variant_b, "C_chunky": variant_c}
"""
import sys, os, json, wave, argparse, importlib.util, subprocess, html, zlib
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import sfxkit as K  # noqa: E402

SR = K.SR


def write_wav(path, x, sr=SR):
    y = np.clip(x, -1, 1)
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr)
        w.writeframes((y * 32767).astype(np.int16).tobytes())


def read_wav(path):
    with wave.open(path) as w:
        sr, ch, sw = w.getframerate(), w.getnchannels(), w.getsampwidth()
        raw = w.readframes(w.getnframes())
    if sw != 2:
        raise SystemExit(f"{path}: only 16-bit WAV is supported (convert with ffmpeg first)")
    x = np.frombuffer(raw, dtype=np.int16).astype(np.float64) / 32768
    if ch > 1:
        x = x.reshape(-1, ch).mean(axis=1)
    return x, sr


def db(v):
    return float(20 * np.log10(max(v, 1e-9)))


def analyze(x, sr=SR):
    a = np.abs(x); pk = a.max() + 1e-12
    on = np.where(a > pk * 10 ** (-40 / 20))[0]
    start = on[0] / sr if len(on) else 0.0
    end = on[-1] / sr if len(on) else 0.0
    core = x[on[0]:on[-1] + 1] if len(on) else x
    win = max(1, int(0.01 * sr))
    env = np.sqrt(np.convolve(x ** 2, np.ones(win) / win, mode="same"))
    ipk = int(np.argmax(env))
    above = np.where(env[:ipk + 1] >= env[ipk] * 0.9)[0]
    attack = (above[0] / sr - start) if len(above) else 0.0
    loud50 = db(np.sqrt(np.max(np.convolve(x ** 2, np.ones(int(0.05 * sr)) / int(0.05 * sr), mode="valid")))) if len(x) > 0.05 * sr else db(np.sqrt(np.mean(x ** 2)))
    F = np.abs(np.fft.rfft(core * np.hanning(len(core)))) ** 2 if len(core) > 16 else np.ones(2)
    fr = np.fft.rfftfreq(len(core), 1 / sr) if len(core) > 16 else np.array([0, 1])
    tot = F.sum() + 1e-12
    cent = float((F * fr).sum() / tot)
    # centroid at start vs end (does it brighten or darken?)
    def seg_cent(s):
        if len(s) < 64: return 0.0
        G = np.abs(np.fft.rfft(s * np.hanning(len(s)))) ** 2; f = np.fft.rfftfreq(len(s), 1 / sr)
        return float((G * f).sum() / (G.sum() + 1e-12))
    q = max(64, len(core) // 5)
    return {
        "length_s": round(len(x) / sr, 3),
        "sounding_s": round(end - start, 3),
        "silence_at_start_ms": round(start * 1000, 1),
        "attack_ms": round(attack * 1000, 1),
        "peak_db": round(db(pk), 1),
        "rms_db": round(db(np.sqrt(np.mean(core ** 2))), 1),
        "loudest_50ms_db": round(loud50, 1),
        "centroid_hz": round(cent),
        "centroid_start_hz": round(seg_cent(core[:q])),
        "centroid_end_hz": round(seg_cent(core[-q:])),
        "low_below_120hz_pct": round(100 * F[fr < 120].sum() / tot, 1),
        "high_above_8k_pct": round(100 * F[fr > 8000].sum() / tot, 1),
        "clipped_samples": int((a >= 0.999).sum()),
        "dc_offset": round(float(np.mean(x)), 4),
    }


def warnings_for(st):
    w = []
    if st["silence_at_start_ms"] > 5: w.append("silence at start: it will feel late (prepare trims it)")
    if st["clipped_samples"] > 0: w.append("clipping")
    if abs(st["dc_offset"]) > 0.01: w.append("DC offset (add a highpass at 20-30 Hz)")
    if st["low_below_120hz_pct"] > 45: w.append("mostly sub-bass: phone and laptop speakers will barely play it")
    if st["high_above_8k_pct"] > 40: w.append("very hissy/bright: may sound harsh, consider a lowpass")
    if st["sounding_s"] < 0.015: w.append("extremely short: may be inaudible")
    return w


def plot(x, path, title):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    fig, ax = plt.subplots(2, 1, figsize=(9, 4.2), gridspec_kw={"height_ratios": [1, 2]})
    tt = np.arange(len(x)) / SR
    ax[0].plot(tt, x, lw=0.5, color="#3b6"); ax[0].set_xlim(0, tt[-1] if len(tt) else 1); ax[0].set_ylim(-1, 1)
    ax[0].set_title(title, fontsize=10); ax[0].set_xticks([])
    nfft = 1024 if len(x) > 12000 else 256   # sharp enough to see pitch lines in short sounds
    ax[1].specgram(x + 1e-9, NFFT=nfft, Fs=SR, noverlap=nfft * 3 // 4, cmap="magma", vmin=-120)
    ax[1].set_yscale("symlog", linthresh=200); ax[1].set_ylim(30, SR / 2); ax[1].set_ylabel("Hz"); ax[1].set_xlabel("s")
    fig.tight_layout(); fig.savefig(path, dpi=90); plt.close(fig)


def sheet(pngs, path):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    import matplotlib.image as mpimg
    imgs = [mpimg.imread(p) for p in pngs]
    fig, axs = plt.subplots(len(imgs), 1, figsize=(9, 4.2 * len(imgs)))
    axs = np.atleast_1d(axs)
    for a, im in zip(axs, imgs):
        a.imshow(im); a.axis("off")
    fig.tight_layout(); fig.savefig(path, dpi=80); plt.close(fig)


def load_recipe(path):
    spec = importlib.util.spec_from_file_location("recipe", path)
    m = importlib.util.module_from_spec(spec)
    sys.path.insert(0, os.path.dirname(os.path.abspath(path)))
    spec.loader.exec_module(m)
    variants = getattr(m, "VARIANTS", None) or (m.variants() if hasattr(m, "variants") else None)
    if not variants:
        raise SystemExit("recipe needs VARIANTS = {'A_name': fn, ...}")
    return getattr(m, "SOUND", {}), variants


def cmd_render(a):
    meta, variants = load_recipe(a.recipe)
    name = meta.get("name") or os.path.splitext(os.path.basename(a.recipe))[0]
    os.makedirs(a.out, exist_ok=True)
    rows, pngs = [], []
    for vname, fn in variants.items():
        K.seed(zlib.crc32((name + vname).encode()))
        x = np.asarray(fn(), dtype=np.float64).ravel()
        if not np.all(np.isfinite(x)) or np.max(np.abs(x)) < 1e-6:
            raise SystemExit(f"variant {vname}: silent or NaN")
        x = K.highpass(x, 25, 2)       # no DC / inaudible rumble
        x = K.normalize(x, -1.0)
        wav = os.path.join(a.out, f"{name}__{vname}.wav")
        write_wav(wav, x)
        st = analyze(x)
        png = os.path.join(a.out, f"{name}__{vname}.png"); plot(x, png, f"{name} / {vname}")
        pngs.append(png)
        rows.append({"variant": vname, "wav": wav, "png": png, "stats": st, "warnings": warnings_for(st),
                     "about": (fn.__doc__ or "").strip()})
    sh = os.path.join(a.out, "sheet.png"); sheet(pngs, sh)
    page = os.path.join(a.out, "audition.html"); write_page(page, name, meta, rows)
    if a.open:
        subprocess.run(["open", "-g", page])
    print(json.dumps({"name": name, "sheet": sh, "audition": page, "variants": rows}, indent=1))


def write_page(path, name, meta, rows):
    e = html.escape
    cards = []
    for r in rows:
        st = r["stats"]
        warn = "".join(f"<li>{e(w)}</li>" for w in r["warnings"]) or "<li>none</li>"
        cards.append(f"""<section><h2>{e(r['variant'])}</h2><p>{e(r['about'])}</p>
<audio controls preload="auto" src="{e(os.path.basename(r['wav']))}"></audio>
<button onclick="this.previousElementSibling.currentTime=0;this.previousElementSibling.play()">Play</button>
<p class=s>{st['sounding_s']} s · attack {st['attack_ms']} ms · brightness {st['centroid_start_hz']}→{st['centroid_end_hz']} Hz · loudness {st['rms_db']} dB</p>
<details><summary>checks</summary><ul>{warn}</ul></details>
<img src="{e(os.path.basename(r['png']))}"></section>""")
    doc = f"""<!DOCTYPE html><html><head><meta charset=utf-8><title>{e(name)} – audition</title>
<style>body{{font:15px system-ui;background:#16131f;color:#eee;max-width:980px;margin:24px auto;padding:0 16px}}
section{{background:#221d30;border-radius:12px;padding:12px 16px;margin:14px 0}}h1{{margin:0}}h2{{margin:4px 0;color:#9fe}}
img{{width:100%;border-radius:6px;margin-top:8px}}.s{{color:#aaa;font-size:13px}}button{{margin-left:8px;padding:6px 14px;border-radius:8px;border:0;background:#7b5cff;color:#fff;font-weight:700}}</style>
</head><body><h1>{e(name)}</h1><p><b>Asked for:</b> {e(meta.get('brief', ''))}</p><p class=s>{e(meta.get('use', ''))}</p>
<p class=s>Pick one by name (for example "B"), or say what to change ("deeper", "shorter", "less hiss", "more sparkle").</p>
{''.join(cards)}</body></html>"""
    open(path, "w").write(doc)


def cmd_prepare(a):
    x, sr = read_wav(a.input)
    if sr != SR:
        x = np.interp(np.linspace(0, len(x) - 1, int(len(x) * SR / sr)), np.arange(len(x)), x); sr = SR
    ab = np.abs(x); pk = ab.max() + 1e-12
    on = np.where(ab > pk * 10 ** (-40 / 20))[0]
    s = max(0, on[0] - int(0.003 * sr)); e = min(len(x), on[-1] + int(0.03 * sr))
    y = x[s:e].copy()
    f = min(len(y) // 4, int(0.03 * sr))
    if f > 1: y[-f:] *= np.linspace(1, 0, f)
    sound = y[np.abs(y) > pk * 10 ** (-40 / 20)]
    rms = np.sqrt(np.mean(sound ** 2)) if len(sound) else np.sqrt(np.mean(y ** 2))
    g = min(10 ** (a.rms / 20) / rms, 10 ** (-1 / 20) / (np.abs(y).max() + 1e-12))
    y *= g
    os.makedirs(a.out, exist_ok=True)
    out = os.path.join(a.out, a.name + ".wav"); write_wav(out, y)
    print(json.dumps({"file": out, "trimmed_start_ms": round(s / sr * 1000, 1), "gain_db": round(db(g), 1),
                      "stats": analyze(y)}, indent=1))


def cmd_analyze(a):
    res = {}
    for p in a.files:
        x, sr = read_wav(p); st = analyze(x, sr); res[p] = {"stats": st, "warnings": warnings_for(st)}
    print(json.dumps(res, indent=1))


def cmd_overlay(a):
    """Preview how two game sounds mix: BASE at full level times --base-gain, OTHER starting at --at seconds times --gain."""
    def rd(p):
        x, sr = read_wav(p)
        return x if sr == SR else np.interp(np.linspace(0, len(x) - 1, int(len(x) * SR / sr)), np.arange(len(x)), x)
    b = rd(a.base) * a.base_gain; o = rd(a.other) * a.gain
    k = int(a.at * SR); n = max(len(b), k + len(o)); m = np.zeros(n); m[:len(b)] += b; m[k:k + len(o)] += o
    m = m / max(1.0, np.abs(m).max())
    write_wav(a.out + ".wav", m); plot(m, a.out + ".png", f"{os.path.basename(a.base)} + {os.path.basename(a.other)} at {a.at} s")
    print(json.dumps({"wav": a.out + ".wav", "png": a.out + ".png"}))


def cmd_play(a):
    for p in a.files:
        print("playing", p, flush=True)
        subprocess.run(["afplay", p])
        subprocess.run(["sleep", "0.6"])


def main():
    ap = argparse.ArgumentParser(); sub = ap.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("render"); r.add_argument("recipe"); r.add_argument("--out", required=True); r.add_argument("--open", action="store_true")
    p = sub.add_parser("prepare"); p.add_argument("input"); p.add_argument("--name", required=True); p.add_argument("--out", required=True); p.add_argument("--rms", type=float, default=-16.0)
    n = sub.add_parser("analyze"); n.add_argument("files", nargs="+")
    y = sub.add_parser("play"); y.add_argument("files", nargs="+")
    o = sub.add_parser("overlay"); o.add_argument("base"); o.add_argument("other"); o.add_argument("--at", type=float, required=True)
    o.add_argument("--gain", type=float, default=1.0); o.add_argument("--base-gain", type=float, default=1.0); o.add_argument("--out", required=True)
    a = ap.parse_args()
    {"render": cmd_render, "prepare": cmd_prepare, "analyze": cmd_analyze, "play": cmd_play, "overlay": cmd_overlay}[a.cmd](a)


if __name__ == "__main__":
    main()
