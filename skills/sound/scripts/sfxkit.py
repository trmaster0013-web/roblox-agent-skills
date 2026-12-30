"""sfxkit: small DSP toolkit for making original game sound effects in code (numpy + scipy).

Every function returns a mono float64 numpy array at SR (48 kHz) unless noted. Durations are seconds,
frequencies Hz. Curves (`f`, `fc`, `amp`) may be a number, an array as long as the sound, or a list of
(time_fraction, value) points that is interpolated over the sound's length (see `curve`).

Building blocks, roughly in the order a sound designer uses them:
  time / length      t(dur), silence(dur), curve(points, n, kind)
  sources            osc, sweep, noise, fm, click, modal (bells, knocks, metal), pluck, grains
  shaping            env_exp, env_ar, env_adsr, env_points, fade_in, fade_out
  filters            lowpass, highpass, bandpass, filter_sweep (time-varying), resonate
  colour             drive (tanh saturation), crush (bit/sample-rate reduction), ring
  space              reverb, echo, unison (detuned copies), vibrato, pitch_shift (resample)
  arranging          place, mix, fit (exact length), concat, reverse, stretch
  finishing          normalize, trim
"""
import numpy as np
from scipy import signal

SR = 48000
_rng = np.random.default_rng(1)


def seed(n):
    """Fix the random generator so a variant renders the same way every time."""
    global _rng
    _rng = np.random.default_rng(n)
    return _rng


def rng():
    return _rng


# ------------------------------------------------------------------ time and curves
def n_of(dur):
    return max(1, int(round(dur * SR)))


def t(dur):
    return np.arange(n_of(dur)) / SR


def silence(dur):
    return np.zeros(n_of(dur))


def curve(v, n, kind="lin"):
    """Turn a number, an array or [(frac, value), ...] into an array of length n.
    kind="exp" interpolates in log space (natural for pitch and filter cutoff; values must be > 0)."""
    if np.isscalar(v):
        return np.full(n, float(v))
    v = np.asarray(v, dtype=float)
    if v.ndim == 1 and len(v) == n:
        return v
    if v.ndim == 1:  # evenly spaced values
        xs = np.linspace(0, 1, len(v)); ys = v
    else:
        xs, ys = v[:, 0], v[:, 1]
    x = np.linspace(0, 1, n)
    if kind == "exp":
        return np.exp(np.interp(x, xs, np.log(np.maximum(ys, 1e-6))))
    return np.interp(x, xs, ys)


def _end_clean(x, dur=0.006):
    """Fade the last few ms so a sound that is cut off never ends in a click."""
    k = min(len(x) // 2, n_of(dur))
    if k > 1:
        x = x.copy(); x[-k:] *= np.linspace(1, 0, k)
    return x


def _last_sound(x, thresh=1e-4):
    nz = np.where(np.abs(x) > thresh)[0]
    return int(nz[-1]) + 1 if len(nz) else 1


# ------------------------------------------------------------------ sources
def osc(f, dur, shape="sine", phase=None):
    """Oscillator. f may be a curve (pitch sweeps stay click-free: phase is accumulated).
    shape: sine | tri | saw | square | pulse25"""
    n = n_of(dur)
    fr = curve(f, n, "exp" if not np.isscalar(f) else "lin")
    ph = (phase if phase is not None else _rng.uniform(0, 1)) + np.cumsum(fr) / SR
    p = ph % 1.0
    if shape == "sine":
        return np.sin(2 * np.pi * p)
    if shape == "tri":
        return 4 * np.abs(p - 0.5) - 1
    if shape == "saw":   # naive saw softened against aliasing
        return lowpass(2 * p - 1, min(SR * 0.45, 16000), 2)
    if shape == "square":
        return lowpass(np.sign(np.sin(2 * np.pi * p)), min(SR * 0.45, 16000), 2)
    if shape == "pulse25":
        return lowpass(np.where(p < 0.25, 1.0, -1.0), 16000, 2)
    raise ValueError(shape)


def sweep(f0, f1, dur, shape="sine", kind="exp"):
    """Pitch glide from f0 to f1 (exp = musical, even in octaves)."""
    return osc(curve([f0, f1], n_of(dur), kind), dur, shape)


def noise(dur, color="white"):
    """white (hiss), pink (natural, wind, fire), brown (rumble, distant thunder), blue (sparkle, sizzle)."""
    n = n_of(dur)
    w = _rng.standard_normal(n)
    if color == "white":
        return w
    F = np.fft.rfft(w); fr = np.fft.rfftfreq(n, 1 / SR); fr[0] = fr[1] if n > 1 else 1
    tilt = {"pink": fr ** -0.5, "brown": fr ** -1.0, "blue": fr ** 0.5}[color]
    x = np.fft.irfft(F * tilt, n)
    return x / (np.std(x) + 1e-12)


def fm(fc, ratio, index, dur, index_env=None):
    """FM tone: bright metallic/bell/laser timbres. index_env (curve) makes the brightness move."""
    n = n_of(dur)
    fcar = curve(fc, n, "exp" if not np.isscalar(fc) else "lin")
    idx = curve(index if index_env is None else index_env, n)
    pm = np.cumsum(fcar * ratio) / SR
    pc = np.cumsum(fcar) / SR
    return np.sin(2 * np.pi * pc + idx * np.sin(2 * np.pi * pm))


def click(dur=0.004, tone=None, bright=1.0):
    """A contact transient: noise burst (tone=None) or a tiny sine ping. bright 0..1 darkens it."""
    x = noise(dur) if tone is None else np.sin(2 * np.pi * tone * t(dur))
    x = x * np.exp(-t(dur) / (dur / 4))
    if bright < 1:
        x = lowpass(x, 800 + 15000 * bright, 2)
    return x


def modal(modes, dur, strike=0.002, detune=0.0):
    """Sum of damped resonances: [(freq, decay_seconds, gain), ...]. Bells, glass, metal, wood, plastic.
    Inharmonic ratios (1, 2.76, 5.4, 8.9) = bell/metal; harmonic (1, 2, 3) = tonal/glassy; low decays = wood."""
    tt = t(dur); out = np.zeros_like(tt)
    for f, d, g in modes:
        f = f * (1 + _rng.uniform(-detune, detune))
        out += g * np.sin(2 * np.pi * f * tt + _rng.uniform(0, 6.28)) * np.exp(-tt / d)
    return _end_clean(out * np.minimum(1, tt / max(strike, 1e-5)))


def pluck(f, dur, damp=0.996, bright=0.5):
    """Karplus-Strong plucked string / harp-like ping."""
    n = n_of(dur); p = max(2, int(SR / f))
    buf = _rng.uniform(-1, 1, p)
    if bright < 1:
        buf = lowpass(buf, 500 + 12000 * bright, 1)
    out = np.empty(n)
    for i in range(n):
        out[i] = buf[i % p]
        buf[i % p] = damp * 0.5 * (buf[i % p] + buf[(i + 1) % p])
    return out


def grains(dur, rate, make, jitter=1.0, gain_curve=None):
    """Scatter short sounds over time: sparkles, crackle, debris, coins.
    rate = grains per second (number or curve); make(i) returns one grain array."""
    n = n_of(dur); out = np.zeros(n + n_of(2.0))   # grains that start late may ring past dur
    rc = curve(rate, n)
    pos = 0.0; i = 0
    while True:
        r = max(rc[min(int(pos * SR), n - 1)], 0.1)
        pos += (1.0 / r) * (1 + jitter * _rng.uniform(-0.5, 0.5))
        k = int(pos * SR)
        if k >= n:
            break
        g = make(i); i += 1
        if gain_curve is not None:
            g = g * curve(gain_curve, n)[k]
        m = min(len(g), len(out) - k); out[k:k + m] += g[:m]
    return _end_clean(out[:max(n, _last_sound(out))])


# ------------------------------------------------------------------ envelopes
def env_exp(dur, decay, attack=0.001):
    """Instant-ish attack, exponential decay (time constant `decay` s). Hits, plucks, pings."""
    tt = t(dur)
    return _end_clean(np.minimum(1, tt / max(attack, 1e-5)) * np.exp(-tt / decay))


def env_ar(dur, attack, release, curve_pow=1.0):
    """Rise for `attack` s, fall over `release` s (the rest is silence). Whooshes, swells."""
    tt = t(dur)
    up = np.clip(tt / max(attack, 1e-5), 0, 1)
    down = np.clip(1 - (tt - attack) / max(release, 1e-5), 0, 1)
    return (np.where(tt < attack, up, down)) ** curve_pow


def env_adsr(dur, a, d, s, r):
    tt = t(dur); n = len(tt); out = np.zeros(n)
    rel_start = max(dur - r, a + d)
    out = np.interp(tt, [0, a, a + d, rel_start, dur], [0, 1, s, s, 0])
    return out


def env_points(dur, points):
    """[(time_fraction, level), ...] -> envelope."""
    return curve(points, n_of(dur))


def fade_in(x, dur):
    k = min(len(x), n_of(dur)); x = x.copy(); x[:k] *= np.linspace(0, 1, k); return x


def fade_out(x, dur):
    k = min(len(x), n_of(dur)); x = x.copy(); x[-k:] *= np.linspace(1, 0, k); return x


# ------------------------------------------------------------------ filters
def _sos(kind, fc, order):
    ny = SR / 2
    if kind == "band":
        lo, hi = fc
        return signal.butter(order, [max(lo, 10) / ny, min(hi, ny * 0.98) / ny], "bandpass", output="sos")
    return signal.butter(order, min(max(fc, 10), ny * 0.98) / ny, {"low": "lowpass", "high": "highpass"}[kind], output="sos")


def lowpass(x, fc, order=4):
    return signal.sosfilt(_sos("low", fc, order), x)


def highpass(x, fc, order=4):
    return signal.sosfilt(_sos("high", fc, order), x)


def bandpass(x, lo, hi, order=3):
    return signal.sosfilt(_sos("band", (lo, hi), order), x)


def filter_sweep(x, kind, fc, q_width=0.6, order=2, block=128):
    """Time-varying filter (the core of whooshes, risers, wah, 'opening' sounds).
    kind: low | high | band. fc: cutoff curve (exp-interpolated). For band, width is fc*q_width each side."""
    n = len(x); fcs = curve(fc, n, "exp"); out = np.zeros(n); zi = None
    for s in range(0, n, block):
        f = fcs[s]
        if kind == "band":
            sos = _sos("band", (f * (1 - q_width / 2), f * (1 + q_width / 2)), order)
        else:
            sos = _sos(kind, f, order)
        if zi is None or zi.shape[0] != sos.shape[0]:
            zi = signal.sosfilt_zi(sos) * 0
        out[s:s + block], zi = signal.sosfilt(sos, x[s:s + block], zi=zi)
    return out


def resonate(x, freqs, decay=0.05, mix=0.5):
    """Ring x through tuned resonators (gives noise a pitch: magic shimmer, metallic scrape)."""
    out = np.zeros_like(x)
    for f in np.atleast_1d(freqs):
        r = np.exp(-1 / (decay * SR)); w = 2 * np.pi * f / SR
        b, a = [1 - r], [1, -2 * r * np.cos(w), r * r]
        out += signal.lfilter(b, a, x)
    out /= (np.max(np.abs(out)) + 1e-12)
    return (1 - mix) * x / (np.max(np.abs(x)) + 1e-12) + mix * out


# ------------------------------------------------------------------ colour
def drive(x, amount=2.0):
    """Soft saturation: thicker, louder, grittier. 1 = gentle, 5+ = crunchy."""
    return np.tanh(x * amount) / np.tanh(amount)


def crush(x, bits=8, rate=11025):
    """Retro / 8-bit / digital texture."""
    hold = max(1, int(SR / rate))
    y = np.repeat(x[::hold], hold)[:len(x)]
    q = 2 ** (bits - 1)
    return np.round(y * q) / q


def ring(x, f):
    """Ring modulation: robotic, alien, 'magical metal'."""
    return x * np.sin(2 * np.pi * f * np.arange(len(x)) / SR)


# ------------------------------------------------------------------ space and pitch
def reverb(x, size=0.6, wet=0.25, bright=0.5, tail=None):
    """Small-to-large space from a decaying noise impulse response. size 0..1 (room..hall)."""
    rt = 0.15 + 2.5 * size
    L = n_of(rt)
    ir = _rng.standard_normal(L) * np.exp(-np.arange(L) / (rt * SR / 6.9))
    ir = lowpass(ir, 1500 + 12000 * bright, 2)
    ir /= np.sqrt(np.sum(ir ** 2)) + 1e-12
    pad = np.concatenate([x, np.zeros(L if tail is None else n_of(tail))])
    w = signal.fftconvolve(pad, ir)[:len(pad)]
    dry = pad
    return (1 - wet) * dry + wet * w * (np.max(np.abs(dry)) / (np.max(np.abs(w)) + 1e-12))


def echo(x, delay=0.12, feedback=0.4, repeats=4, darken=0.7):
    out = np.concatenate([x, np.zeros(n_of(delay * repeats))]); d = n_of(delay)
    tap = x.copy()
    for k in range(1, repeats + 1):
        tap = lowpass(tap, 2000 + 14000 * darken ** k, 1) * feedback
        out[k * d:k * d + len(tap)] += tap
    return out


def unison(make, voices=3, spread=0.012):
    """Thicken by layering detuned copies. make(ratio) must return an array (ratio ~ 1 +- spread)."""
    ratios = np.linspace(1 - spread, 1 + spread, voices)
    parts = [make(r) for r in ratios]
    n = min(len(p) for p in parts)
    return sum(p[:n] for p in parts) / voices


def vibrato_curve(f, dur, rate=6.0, depth=0.02):
    """A pitch curve with vibrato around f (use as osc's f)."""
    tt = t(dur)
    return f * (1 + depth * np.sin(2 * np.pi * rate * tt))


def pitch_shift(x, ratio):
    """Resample: ratio 2 = an octave up (and half as long)."""
    n = max(2, int(len(x) / ratio))
    return np.interp(np.linspace(0, len(x) - 1, n), np.arange(len(x)), x)


def stretch(x, ratio):
    return pitch_shift(x, 1 / ratio)


# ------------------------------------------------------------------ arranging
def place(parts, total=None):
    """Mix layers at start times: place([(0.0, hit), (0.05, tail * 0.5)]) -> one array."""
    end = max(int(round(t0 * SR)) + len(p) for t0, p in parts)
    n = n_of(total) if total else end
    out = np.zeros(max(n, 1))
    for t0, p in parts:
        k = int(round(t0 * SR)); m = min(len(p), n - k)
        if m > 0:
            out[k:k + m] += p[:m] if m == len(p) else _end_clean(p[:m])   # a cut layer fades, never clicks
    return out


def fit(x, dur):
    """Pad or cut x to exactly dur seconds (a cut end fades, never clicks). Use before multiplying by an envelope."""
    n = n_of(dur)
    if len(x) >= n:
        return _end_clean(x[:n]) if len(x) > n else x
    return np.concatenate([x, np.zeros(n - len(x))])


def mix(*layers):
    return place([(0.0, l) for l in layers])


def concat(*parts):
    return np.concatenate(parts)


def reverse(x):
    return x[::-1].copy()


# ------------------------------------------------------------------ finishing
def normalize(x, peak_db=-1.0):
    return x / (np.max(np.abs(x)) + 1e-12) * 10 ** (peak_db / 20)


def trim(x, thresh_db=-50, pad=0.002, tail_pad=0.03):
    a = np.abs(x); pk = a.max() + 1e-12
    on = np.where(a > pk * 10 ** (thresh_db / 20))[0]
    if len(on) == 0:
        return x
    return x[max(0, on[0] - n_of(pad)):min(len(x), on[-1] + n_of(tail_pad))]
