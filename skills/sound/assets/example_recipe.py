"""Example recipe: a collect sparkle (a small magical pickup). Copy this file and edit it.
Render:  sh ~/.claude/skills/sound/scripts/sfx render THIS_FILE.py --out OUT_DIR"""
from sfxkit import *

SOUND = {
    "name": "Example_Collect",
    "brief": "a light, satisfying magical pickup sparkle",
    "use": "plays at the player when a small item is collected; pitched up per combo at runtime",
}

BASE = 1046.5  # C6: change it to match the key of your game's other sounds


def _sparkle(i):
    f = BASE * 2 * rng().choice([1, 1.25, 1.5, 2])
    return modal([(f, 0.05, 1), (f * 2.01, 0.03, 0.4)], 0.12) * 0.3


def variant_a():
    """Rising swoop into a two-note bell (root then fifth), with a few sparkles."""
    d = 0.42
    swoop = sweep(BASE * 0.6, BASE * 1.5, 0.07, "tri") * env_ar(0.07, 0.01, 0.06)
    bell1 = modal([(BASE, 0.18, 1), (BASE * 2, 0.10, 0.4), (BASE * 3.01, 0.05, 0.2)], 0.35)
    bell2 = modal([(BASE * 1.5, 0.22, 1), (BASE * 3, 0.12, 0.35)], 0.38)
    sp = grains(0.3, 26, _sparkle)
    return reverb(place([(0, swoop * 0.5), (0.05, bell1), (0.11, bell2 * 0.8), (0.06, sp)], total=d), 0.25, 0.18)


def variant_b():
    """Softer and rounder: sine tones only, no swoop, lower sparkle level."""
    tone = osc(BASE, 0.3) * env_exp(0.3, 0.09, 0.004) + 0.5 * osc(BASE * 1.5, 0.3) * env_exp(0.3, 0.07, 0.01)
    sp = grains(0.25, 18, _sparkle) * 0.5
    return reverb(place([(0, tone), (0.04, sp)]), 0.3, 0.2)


def variant_c():
    """Brighter and snappier: a click transient, an octave higher, shorter tail."""
    c = click(0.003) * 0.6
    bell = modal([(BASE * 2, 0.08, 1), (BASE * 4.02, 0.04, 0.35)], 0.2)
    sp = grains(0.15, 40, _sparkle)
    return place([(0, c), (0.002, bell), (0.02, sp * 0.7)])


VARIANTS = {"A_swoop_bell": variant_a, "B_soft": variant_b, "C_snappy": variant_c}
