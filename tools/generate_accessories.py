"""Generate one accessory GLB per creature form (G5): the silhouette sign of each family.

The 29 Quaternius placeholder models are shared between families, so each form gets a small static piece
(pinwheel tail, wicker vault, water ring, clay dome ...) that is attached to a bone (or to the model root) through
the "attachments" field of game/data/models.json. Sheets: docs/creaturi/familii.md.

Conventions: same Model/write_glb helpers and Z-up coordinates as the other generators; the front of a piece is -Y,
which becomes +Z in glTF, i.e. toward the enemy in game. Units are game units (the hexagon radius is 1.1, a
creature is 1.2-1.6 tall). write_glb lowers every file so its lowest point is at z = 0: that lowest point is the
attachment point, and models.json "offset" says where it goes relative to the bone.
Output goes to models/acc/ and to game/models/acc/ (the folder Godot imports from).
"""

from __future__ import annotations

import argparse
import shutil
from math import cos, pi, sin
from pathlib import Path

from generate_miniatures import Model, write_glb

ROOT = Path(__file__).resolve().parents[1]
TAU = 2 * pi


# ---- shape helpers ---------------------------------------------------------------------------------------------

def ring(m, name, center, radius, thick, color, *, plane="xy", sides=7, steps=20, turns=1.0, rise=0.0, grow=1.0):
    """A tube bent into a circle (or a spiral if turns > 1 / rise != 0). plane: xy = horizontal, xz = facing front."""
    pts = []
    radii = []
    n = max(2, int(steps * turns))
    for k in range(n + 1):
        t = turns * TAU * k / n
        r = radius * (1 + (grow - 1) * k / n)
        a, b = r * cos(t), r * sin(t)
        h = rise * k / n
        x, y, z = center
        if plane == "xy":
            pts.append((x + a, y + b, z + h))
        elif plane == "xz":
            pts.append((x + a, y + h, z + b))
        else:  # yz: seen from the side
            pts.append((x + h, y + a, z + b))
        radii.append(thick * (1 + (grow - 1) * k / n * 0.5))
    m.tube(name, pts, radii, color, sides=sides)


def box(m, name, c, size, color):
    x, y, z = c
    sx, sy, sz = (s / 2 for s in size)
    m.plate(name, [(x - sx, y, z - sz), (x + sx, y, z - sz), (x + sx, y, z + sz), (x - sx, y, z + sz)], size[1], color)


def cone(m, name, base, tip, radius, color, sides=7):
    m.tube(name, [base, tip], [radius, radius * 0.08], color, sides=sides)


def blade(m, name, c, angle, length, width, color, *, depth=0.03):
    """A pointed vane in the XZ plane, pointing at `angle`, used for pinwheels, wings and flags."""
    x, y, z = c
    ca, sa = cos(angle), sin(angle)
    px, pz = -sa, ca
    pts = [(x, y, z), (x + ca * length * 0.5 + px * width, y, z + sa * length * 0.5 + pz * width),
           (x + ca * length, y, z + sa * length), (x + ca * length * 0.45 - px * width * 0.4, y, z + sa * length * 0.45 - pz * width * 0.4)]
    m.plate(name, pts, depth, color)


def pinwheel(m, name, c, size, blades, color, hub):
    for k in range(blades):
        blade(m, f"{name} blade", c, TAU * k / blades + 0.4, size, size * 0.45, color)
    m.oval(f"{name} hub", c, (size * 0.14, size * 0.14, size * 0.14), hub, sides=8, rings=5)


def zigzag(m, name, start, step, count, thick, color):
    pts = [start]
    for k in range(count):
        x, y, z = pts[-1]
        pts.append((x + step[0] * (1 if k % 2 == 0 else -0.6), y + step[1], z + step[2]))
    m.tube(name, pts, [thick] * len(pts), color, sides=5)


def spikes(m, name, spots, length, radius, color, tilt=(0, 0, 1)):
    for x, y, z in spots:
        cone(m, name, (x, y, z), (x + tilt[0] * length, y + tilt[1] * length, z + tilt[2] * length), radius, color, sides=5)


def flower(m, name, c, size, petal, heart, *, facing="up"):
    x, y, z = c
    for k in range(6):
        a = TAU * k / 6
        if facing == "up":
            m.oval(f"{name} petal", (x + cos(a) * size * 0.6, y + sin(a) * size * 0.6, z), (size * 0.38, size * 0.2, size * 0.1), petal,
                   axis=(cos(a), sin(a), 0), sides=6, rings=4)
        else:
            m.oval(f"{name} petal", (x + cos(a) * size * 0.6, y, z + sin(a) * size * 0.6), (size * 0.38, size * 0.1, size * 0.2), petal,
                   axis=(cos(a), 0, sin(a)), sides=6, rings=4)
    m.oval(f"{name} heart", c, (size * 0.3, size * 0.3, size * 0.22), heart, sides=8, rings=5)


def mushroom(m, name, c, size, cap, stem="#efe3c8"):
    x, y, z = c
    m.tube(f"{name} stem", [(x, y, z), (x, y, z + size * 0.7)], [size * 0.16, size * 0.12], stem, sides=7)
    m.oval(f"{name} cap", (x, y, z + size * 0.8), (size * 0.45, size * 0.45, size * 0.28), cap, sides=9, rings=5)


def frond(m, name, c, length, color, lean=(0, 0)):
    x, y, z = c
    pts = [(x + lean[0] * t * length, y + lean[1] * t * length, z + length * t - 0.25 * length * t * t * 0) for t in (0, 0.35, 0.7, 1.0)]
    pts[2] = (pts[2][0] + lean[0] * 0.2 * length, pts[2][1] + lean[1] * 0.2 * length, pts[2][2])
    pts[3] = (pts[3][0] + lean[0] * 0.5 * length, pts[3][1] + lean[1] * 0.5 * length, pts[3][2] - 0.18 * length)
    m.tube(name, pts, [0.03 * length * 4, 0.03 * length * 3.2, 0.03 * length * 2.2, 0.008], color, sides=5)


# ---- families --------------------------------------------------------------------------------------------------

MOSS, SHELL, PURPLE, CREAM = "#6f9a4a", "#9a7650", "#8a4fbf", "#efe3c8"


def musciel() -> Model:
    m = Model("acc_musciel")
    ring(m, "shell", (0, 0.0, 0.45), 0.26, 0.11, SHELL, plane="yz", turns=1.8, steps=14, grow=0.35, rise=0.0)
    m.oval("moss", (0, 0.04, 0.78), (0.20, 0.24, 0.1), MOSS, sides=8, rings=5)
    m.tube("stalk", [(0, -0.08, 0.5), (0, -0.14, 0.95)], [0.03, 0.025], MOSS, sides=5)
    m.oval("umbrella leaf", (0, -0.14, 1.0), (0.36, 0.3, 0.05), "#59a84a", sides=10, rings=4)
    return m


def ferigel() -> Model:
    m = Model("acc_ferigel")
    ring(m, "shell", (0, 0.1, 0.52), 0.32, 0.12, SHELL, plane="yz", turns=1.8, steps=14, grow=0.35)
    for k in range(3):
        a = 0.9 * (k - 1)
        frond(m, "fern", (0.1 * sin(a) * 2, 0.1, 0.8), 0.55, MOSS, lean=(sin(a), 0.2))
    mushroom(m, "mushroom", (0.28, 0.1, 0.65), 0.35, PURPLE)
    mushroom(m, "mushroom", (-0.26, 0.2, 0.6), 0.28, PURPLE)
    m.tube("stalk", [(0, -0.12, 0.5), (0, -0.18, 1.0)], [0.03, 0.025], MOSS, sides=5)
    m.oval("umbrella leaf", (0, -0.18, 1.04), (0.34, 0.28, 0.05), "#59a84a", sides=10, rings=4)
    return m


def codrumel() -> Model:
    m = Model("acc_codrumel")
    ring(m, "shell", (0, 0.2, 0.6), 0.5, 0.17, SHELL, plane="yz", turns=1.8, steps=14, grow=0.35)
    for k in range(5):
        a = 0.7 * (k - 2)
        frond(m, "fern", (0.2 * a, 0.25, 1.0), 0.8, MOSS, lean=(sin(a) * 1.2, 0.2))
    for x, y, z, s in ((0.45, 0.2, 0.9, 0.5), (-0.45, 0.3, 0.85, 0.45), (0.0, 0.5, 0.8, 0.4)):
        mushroom(m, "glow mushroom", (x, y, z), s, "#c58bff", stem="#e6d8ff")
    return m


def jaralus() -> Model:
    m = Model("acc_jaralus")
    for s in (-1, 1):
        m.tube("antenna", [(s * 0.08, 0, 0), (s * 0.14, -0.05, 0.18), (s * 0.2, -0.12, 0.3)], [0.018, 0.015, 0.012], "#2c2230", sides=5)
        m.oval("ember", (s * 0.2, -0.12, 0.32), (0.05, 0.05, 0.05), "#ff9a3c", sides=7, rings=4)
    return m


def jarcorn() -> Model:
    m = Model("acc_jarcorn")
    m.tube("horn", [(0, 0, 0), (0, -0.14, 0.12), (0, -0.28, 0.32), (0, -0.2, 0.5)], [0.1, 0.08, 0.05, 0.012], "#4a3a34", sides=8)
    m.oval("horn tip", (0, -0.2, 0.46), (0.04, 0.04, 0.06), "#ff5a2a", sides=6, rings=4)
    for x in (-0.12, 0.12):
        m.oval("magma crack", (x, 0.16, -0.0), (0.03, 0.12, 0.05), "#ff7a2a", sides=6, rings=4)
    return m


def vulcorn() -> Model:
    m = Model("acc_vulcorn")
    for s in (-1, 1):
        m.tube("horn", [(s * 0.08, 0, 0), (s * 0.12, -0.14, 0.14), (s * 0.1, -0.26, 0.36), (s * 0.05, -0.16, 0.54)], [0.09, 0.07, 0.045, 0.01], "#3b2f2c", sides=8)
        for k in range(3):
            blade(m, "flame wing", (s * 0.18, 0.28, 0.45), (pi * 0.5 - s * (0.55 + 0.35 * k)), 0.95 - 0.1 * k, 0.17, ("#ff5a1f", "#ff8a2a", "#ffc23c")[k], depth=0.05)
    return m


def coralici() -> Model:
    m = Model("acc_coralici")
    for k, (x, y, z, c) in enumerate(((0.0, 0.12, 0.0, "#ff8fb0"), (0.16, 0.08, 0.04, "#4fd8c8"), (-0.16, 0.08, 0.04, "#ff8fb0"), (0.08, 0.2, 0.0, "#4fd8c8"), (-0.08, 0.2, 0.0, "#4fd8c8"))):
        m.tube("coral", [(x, y, z), (x * 1.3, y + 0.02, z + 0.18), (x * 1.6, y, z + 0.3)], [0.05, 0.035, 0.014], c, sides=6)
    return m


def recifon() -> Model:
    m = Model("acc_recifon")
    for k in range(5):
        x = -0.4 + 0.2 * k
        c = "#ff8fb0" if k % 2 == 0 else "#4fd8c8"
        m.tube("coral branch", [(x, 0.15, 0.0), (x * 1.3, 0.15, 0.3), (x * 1.5 - 0.05, 0.12, 0.55), (x * 1.7, 0.1, 0.74)], [0.07, 0.055, 0.035, 0.014], c, sides=6)
        m.oval("coral tip", (x * 1.7, 0.1, 0.75), (0.05, 0.05, 0.05), "#ffd0e0", sides=6, rings=4)
    for k in range(3):
        m.oval("shell plate", (0, 0.3 + 0.05 * k, 0.1 + 0.2 * k), (0.34 - 0.04 * k, 0.05, 0.12), "#f3e6d4", sides=9, rings=4, axis=(0, 0.3, 1))
    return m


def atolarh() -> Model:
    m = Model("acc_atolarh")
    m.oval("reef", (0, 0.1, 0.18), (0.5, 0.45, 0.24), "#e86b94", sides=11, rings=6)
    for x, y, h, c in ((-0.34, 0.05, 0.9, "#4fd8c8"), (0.3, 0.12, 1.15, "#f3e6d4"), (0.0, -0.12, 0.7, "#ff8fb0")):
        m.tube("tower", [(x, y, 0.25), (x, y, 0.25 + h * 0.5), (x, y, 0.25 + h)], [0.14, 0.11, 0.06], c, sides=8)
        m.oval("tower tip", (x, y, 0.27 + h), (0.08, 0.08, 0.1), "#fff2c8", sides=7, rings=4)
    for k in range(4):
        m.tube("coral branch", [(-0.4 + 0.27 * k, 0.1, 0.35), (-0.45 + 0.3 * k, 0.1, 0.62)], [0.06, 0.02], "#ff8fb0" if k % 2 else "#4fd8c8", sides=5)
    for x, z in ((-0.5, 0.5), (0.45, 0.8), (0.1, 1.05)):
        m.oval("small fish", (x, -0.4, z), (0.07, 0.04, 0.04), "#ffd23c", sides=7, rings=4)
    return m


def strigafulg() -> Model:
    m = Model("acc_strigafulg")
    for s in (-1, 1):
        m.oval("lantern eye", (s * 0.2, -0.26, 0.16), (0.17, 0.05, 0.17), "#ffe34a", sides=12, rings=5, axis=(0, -1, 0))
        m.oval("pupil", (s * 0.2, -0.3, 0.16), (0.07, 0.03, 0.07), "#3a2f1a", sides=8, rings=4, axis=(0, -1, 0))
        zigzag(m, "static tuft", (s * 0.12, 0.0, 0.34), (s * 0.06, 0.0, 0.09), 4, 0.018, "#fff08a")
    return m


def tunestrig() -> Model:
    m = Model("acc_tunestrig")
    ring(m, "storm ring", (0, 0.0, 0.34), 0.5, 0.025, "#ffe34a", plane="xy", steps=18, sides=5)
    for k in range(6):
        a = TAU * k / 6
        zigzag(m, "bolt", (0.5 * cos(a), 0.5 * sin(a), 0.34), (0.0, 0.0, 0.1), 3, 0.02, "#fff08a")
    for s in (-1, 1):
        m.oval("lantern eye", (s * 0.21, -0.34, 0.16), (0.18, 0.05, 0.18), "#ffe34a", sides=12, rings=5, axis=(0, -1, 0))
        m.oval("cloud tuft", (s * 0.34, 0.0, 0.0), (0.22, 0.2, 0.14), "#9aa4b8", sides=9, rings=5)
    return m


def bursucel() -> Model:
    m = Model("acc_bursucel")
    box(m, "stripe", (0, -0.1, 0.3), (0.1, 0.03, 0.34), "#fffaf0")
    for s in (-1, 1):
        m.oval("stone claw", (s * 0.4, -0.12, 0.0), (0.18, 0.2, 0.17), "#7d868d", sides=8, rings=5)
        for k in range(3):
            cone(m, "claw", (s * (0.34 + 0.07 * k), -0.28, -0.0), (s * (0.34 + 0.07 * k), -0.44, -0.0), 0.04, "#e8e2d2", sides=5)
    return m


def bursolit() -> Model:
    m = Model("acc_bursolit")
    box(m, "stripe", (0, -0.12, 0.42), (0.14, 0.03, 0.44), "#fffaf0")
    for s in (-1, 1):
        m.oval("rock shoulder", (s * 0.5, 0.0, 0.1), (0.3, 0.26, 0.24), "#6f777e", sides=8, rings=5)
        m.plate("granite shield", [(s * 0.54, -0.1, -0.35), (s * 0.82, -0.1, -0.05), (s * 0.74, -0.1, 0.35), (s * 0.46, -0.1, 0.4), (s * 0.4, -0.1, -0.1)], 0.12, "#8a949b")
        m.plate("shield rim", [(s * 0.58, -0.17, -0.2), (s * 0.74, -0.17, -0.02), (s * 0.68, -0.17, 0.24), (s * 0.5, -0.17, 0.26)], 0.03, "#c4ccd0")
    return m


def zbarnel() -> Model:
    m = Model("acc_zbarnel")
    m.tube("needle beak", [(0, -0.12, 0.0), (0, -0.5, 0.0)], [0.035, 0.006], "#d98a4a", sides=5)
    zigzag(m, "spark trail", (0, 0.2, 0.0), (0.0, 0.1, 0.0), 5, 0.02, "#fff08a")
    return m


def fulgerzbor() -> Model:
    m = Model("acc_fulgerzbor")
    m.tube("needle beak", [(0, -0.16, 0.0), (0, -0.6, 0.0)], [0.04, 0.006], "#d98a4a", sides=5)
    for s in (-1, 1):
        for k in range(3):
            blade(m, "lightning blade", (s * 0.15, 0.05, 0.05), pi / 2 - s * (0.9 + 0.3 * k), 0.8 - 0.1 * k, 0.1, ("#ffe34a", "#fff7a8", "#ffd23c")[k], depth=0.03)
    zigzag(m, "zigzag tail", (0, 0.25, 0.0), (0.0, 0.14, 0.0), 6, 0.025, "#ffe34a")
    zigzag(m, "zigzag tail", (0, 0.25, 0.0), (0.22, 0.1, 0.0), 4, 0.025, "#ffe34a")
    return m


def starcel() -> Model:
    m = Model("acc_starcel")
    for s in (-1, 1):
        m.tube("long leg", [(s * 0.26, 0, 0.0), (s * 0.24, 0.02, 0.45), (s * 0.2, 0, 0.8)], [0.04, 0.04, 0.05], "#7a8fa6", sides=6)
        m.oval("foot", (s * 0.26, -0.1, 0.0), (0.07, 0.17, 0.025), "#5b6e84", sides=8, rings=4)
    m.oval("water drop", (0, -0.5, 1.45), (0.07, 0.07, 0.1), "#6fd0ff", sides=8, rings=5)
    return m


def marestarc() -> Model:
    m = Model("acc_marestarc")
    for s in (-1, 1):
        m.tube("long leg", [(s * 0.24, 0, 0.0), (s * 0.22, 0.02, 0.55), (s * 0.18, 0, 0.95)], [0.04, 0.04, 0.05], "#6b829c", sides=6)
        m.oval("foot", (s * 0.26, -0.1, 0.0), (0.07, 0.17, 0.025), "#4f627a", sides=8, rings=4)
    for k, x in enumerate((-0.12, 0.0, 0.12)):
        m.tube("water ribbon", [(x, 0.45, 1.2), (x * 2, 0.7, 1.05), (x * 3, 0.9, 0.8), (x * 3.5, 1.0, 0.55)], [0.05, 0.045, 0.035, 0.012], "#6fd0ff", sides=5)
    m.oval("rain cloud", (0, -0.1, 2.0), (0.34, 0.26, 0.14), "#9fb0c8", sides=10, rings=5)
    m.oval("rain cloud", (0.2, -0.1, 1.9), (0.2, 0.2, 0.1), "#b6c4d8", sides=9, rings=4)
    for x in (-0.14, 0.02, 0.18):
        m.tube("raindrop", [(x, -0.1, 1.8), (x, -0.1, 1.6)], [0.016, 0.016], "#6fd0ff", sides=4)
    return m


def spinoc() -> Model:
    m = Model("acc_spinoc")
    spots = [(-0.3 + 0.12 * k, 0.15 - 0.05 * abs(k - 2.5), 0.0 + 0.04 * (k % 2)) for k in range(6)]
    for x, y, z in spots:
        cone(m, "spike", (x, y, z), (x * 1.1, y + 0.18, z + 0.5), 0.07, "#6b4bb0", sides=6)
        m.oval("spike tip", (x * 1.1, y + 0.18, z + 0.5), (0.035, 0.035, 0.05), "#c8a2ff", sides=6, rings=4)
    return m


def toxispin() -> Model:
    m = Model("acc_toxispin")
    for k in range(8):
        a = -0.7 + 0.2 * k
        base = (0.55 * sin(a), 0.12 + 0.1 * abs(a), 0.0)
        tip = (base[0] * 1.5, base[1] + 0.35, 0.8 + 0.1 * cos(a * 3))
        cone(m, "long spike", base, tip, 0.085, "#5a3d96", sides=6)
        m.oval("venom drop", (tip[0], tip[1], tip[2] - 0.08), (0.045, 0.045, 0.07), "#6bff4a", sides=6, rings=4)
    for k in range(3):
        m.oval("belly scale", (0, -0.35, -0.0 + 0.18 * k), (0.3 - 0.05 * k, 0.06, 0.1), "#7d8c4a", sides=9, rings=4)
    return m


def wicker(m, base_z, width, height, tines, color="#b78a52", leaf="#6ea845"):
    """Wicker antlers: two woven branches with rings across them, like the rim of a basket."""
    for s in (-1, 1):
        pts = [(s * width * 0.2, 0, base_z), (s * width * 0.45, -0.02, base_z + height * 0.4), (s * width * 0.55, -0.04, base_z + height * 0.75),
               (s * width * 0.4, -0.06, base_z + height)]
        m.tube("wicker branch", pts, [0.05, 0.045, 0.04, 0.02], color, sides=6)
        for k in range(tines):
            t = (k + 1) / (tines + 1)
            bx = s * width * (0.2 + 0.35 * t)
            m.tube("wicker tine", [(bx, 0, base_z + height * t * 0.9), (bx + s * 0.14, -0.04, base_z + height * (t * 0.9 + 0.2))], [0.03, 0.01], color, sides=5)
        m.oval("narrow leaf", (s * width * 0.5, -0.04, base_z + height * 0.55), (0.04, 0.012, 0.11), leaf, sides=6, rings=4, axis=(s * 0.4, 0, 1))


def cerbunar() -> Model:
    m = Model("acc_cerbunar")
    wicker(m, 0.0, 0.9, 0.7, 2)
    return m


def carpazoar() -> Model:
    m = Model("acc_carpazoar")
    ring(m, "wicker vault", (0, 0.0, 0.0), 0.8, 0.06, "#b78a52", plane="xz", steps=18, turns=0.5, sides=6)
    for dy in (-0.35, 0.35):
        ring(m, "vault arch", (0, dy, 0.0), 0.78, 0.045, "#a07a46", plane="xz", steps=16, turns=0.5, sides=6)
    for k in range(7):
        a = pi * (k + 0.5) / 7
        m.tube("vault slat", [(0.78 * cos(a), -0.35, 0.78 * sin(a)), (0.78 * cos(a), 0.35, 0.78 * sin(a))], [0.03, 0.03], "#c99a60", sides=5)
        m.oval("narrow leaf", (0.78 * cos(a), 0.0, 0.78 * sin(a) + 0.04), (0.035, 0.012, 0.1), "#6ea845", sides=6, rings=4, axis=(cos(a), 0, sin(a)))
    return m


def leviaval() -> Model:
    m = Model("acc_leviaval")
    ring(m, "tide ring", (0, 0, 0.0), 0.8, 0.07, "#6fe0e8", plane="xy", steps=24, sides=6)
    ring(m, "foam", (0, 0, 0.0), 0.8, 0.035, "#e8ffff", plane="xy", steps=24, sides=5)
    return m


def thalazur() -> Model:
    m = Model("acc_thalazur")
    ring(m, "tide spiral", (0, 0, 0.0), 0.8, 0.085, "#52b8ff", plane="xy", steps=18, turns=3, rise=1.1, sides=6, grow=0.8)
    for k, (x, y, z) in enumerate(((0.55, 0.0, 1.0), (-0.5, 0.3, 1.05), (0.0, -0.55, 1.1), (0.3, 0.45, 0.9))):
        m.oval("plankton", (x, y, z), (0.05, 0.05, 0.05), "#fff7a8", sides=6, rings=4)
    return m


def morisca() -> Model:
    m = Model("acc_morisca")
    m.tube("tail", [(0, 0, 0.0), (0, 0.3, 0.2), (0, 0.5, 0.5), (0, 0.5, 0.78)], [0.05, 0.045, 0.04, 0.035], "#e4f0ff", sides=6)
    pinwheel(m, "pinwheel", (0, 0.5, 0.88), 0.34, 4, "#8fd0ff", "#ffffff")
    return m


def vartejor() -> Model:
    m = Model("acc_vartejor")
    m.tube("tail", [(0, 0, 0.0), (0, 0.3, 0.2), (0, 0.55, 0.5), (0, 0.55, 0.75), (0, 0.55, 1.15)], [0.05, 0.045, 0.04, 0.035, 0.03], "#e4f0ff", sides=6)
    pinwheel(m, "pinwheel", (0, 0.55, 0.82), 0.3, 4, "#8fd0ff", "#ffffff")
    pinwheel(m, "pinwheel", (0, 0.55, 1.25), 0.3, 4, "#c4eaff", "#ffffff")
    for s in (-1, 1):
        m.plate("ear sail", [(s * 0.2, -0.05, 0.1), (s * 0.7, -0.05, 0.3), (s * 0.62, -0.05, 0.7), (s * 0.24, -0.05, 0.52)], 0.04, "#d6f0ff")
    ring(m, "air ribbon", (0, 0, 0.5), 0.8, 0.02, "#cfeeff", plane="xy", steps=18, turns=1.2, rise=0.3, sides=4)
    return m


def musetel() -> Model:
    m = Model("acc_musetel")
    for k in range(5):
        a = TAU * k / 5
        flower(m, "crown daisy", (0.2 * cos(a), 0.2 * sin(a), 0.0 + 0.0), 0.2, "#ffffff", "#ffd23c")
    m.oval("grass", (0, 0.45, -0.1), (0.4, 0.3, 0.1), "#69b04a", sides=9, rings=5)
    for x, y in ((-0.15, 0.4), (0.12, 0.5), (0.0, 0.3)):
        flower(m, "daisy", (x, y, 0.05), 0.2, "#ffffff", "#ffd23c")
    return m


def tamaduar() -> Model:
    m = Model("acc_tamaduar")
    m.oval("garden bed", (0, 0.5, 0.1), (0.62, 0.45, 0.14), "#69b04a", sides=10, rings=5)
    for x, y, c, h in ((-0.35, 0.45, "#ffffff", "#ffd23c"), (0.0, 0.6, "#ffd23c", "#e8a020"), (0.32, 0.4, "#ffffff", "#ffd23c"), (-0.1, 0.3, "#ffffff", "#ffd23c")):
        m.tube("stem", [(x, y, 0.15), (x, y, 0.4)], [0.02, 0.02], "#4f9a3a", sides=5)
        flower(m, "flower", (x, y, 0.4), 0.28, c, h)
    m.tube("stake", [(0.4, 0.55, 0.15), (0.4, 0.55, 1.1)], [0.03, 0.025], "#8c6a3c", sides=5)
    m.tube("crossbar", [(0.15, 0.55, 1.0), (0.65, 0.55, 1.0)], [0.02, 0.02], "#8c6a3c", sides=5)
    for x in (0.2, 0.4, 0.6):
        m.tube("herb bundle", [(x, 0.55, 1.0), (x, 0.55, 0.72)], [0.012, 0.07], "#9c8a4a", sides=6)
    return m


def iacel() -> Model:
    m = Model("acc_iacel")
    m.oval("clay cap", (0, -0.05, 0.0), (0.2, 0.18, 0.12), "#b87a4a", sides=10, rings=5)
    for s in (-1, 1):
        m.tube("wide horn", [(s * 0.2, 0, 0.0), (s * 0.38, 0, 0.04), (s * 0.5, 0, 0.22)], [0.07, 0.06, 0.03], "#e8dcc0", sides=6)
    return m


def muntiac() -> Model:
    m = Model("acc_muntiac")
    for k, (rx, ry, z, c) in enumerate(((0.75, 0.6, 0.0, "#b8814f"), (0.58, 0.46, 0.2, "#c48d58"), (0.4, 0.32, 0.4, "#d09a62"))):
        m.oval("terrace", (0, 0.2, z + 0.1), (rx, ry, 0.12), c, sides=12, rings=4)
    for x, y, z in ((-0.35, 0.3, 0.2), (0.3, 0.1, 0.22), (0.0, 0.25, 0.5)):
        box(m, "adobe house", (x, y, z + 0.12), (0.2, 0.2, 0.2), "#e8d6b0")
        m.plate("roof", [(x - 0.13, y, z + 0.22), (x + 0.13, y, z + 0.22), (x, y, z + 0.38)], 0.22, "#a0522d")
    m.tube("flag pole", [(0.0, 0.25, 0.6), (0.0, 0.25, 1.1)], [0.015, 0.012], "#8c6a3c", sides=4)
    for k, c in enumerate(("#d9392b", "#f2c230", "#3b7bd9", "#ffffff")):
        blade(m, "prayer flag", (0.0, 0.25, 1.05 - 0.1 * k), 0.0, 0.3, 0.05, c, depth=0.01)
    for s in (-1, 1):
        m.tube("console horn", [(s * 0.3, -0.5, 0.2), (s * 0.7, -0.5, 0.25), (s * 0.9, -0.5, 0.45)], [0.1, 0.09, 0.05], "#7d6a52", sides=6)
    return m


def cuptoras() -> Model:
    m = Model("acc_cuptoras")
    m.oval("clay oven", (0, 0.1, 0.28), (0.4, 0.4, 0.34), "#b0562d", sides=12, rings=6)
    m.oval("oven mouth", (0, -0.2, 0.3), (0.16, 0.08, 0.14), "#2a1810", sides=9, rings=5, axis=(0, -1, 0))
    m.oval("embers", (0, -0.26, 0.28), (0.1, 0.04, 0.08), "#ff8a2a", sides=8, rings=4, axis=(0, -1, 0))
    return m


def furnalis() -> Model:
    m = Model("acc_furnalis")
    m.oval("furnace", (0, 0.1, 0.34), (0.55, 0.5, 0.42), "#9c4526", sides=12, rings=6)
    for s in (-1, 1):
        m.oval("furnace mouth", (s * 0.2, -0.32, 0.3), (0.15, 0.08, 0.13), "#2a1810", sides=9, rings=5, axis=(0, -1, 0))
        m.oval("embers", (s * 0.2, -0.38, 0.28), (0.1, 0.04, 0.08), "#ff8a2a", sides=8, rings=4, axis=(0, -1, 0))
    m.tube("chimney", [(0.12, 0.2, 0.7), (0.12, 0.2, 1.1)], [0.1, 0.075], "#6e3a22", sides=8)
    for k, (x, z) in enumerate(((0.14, 1.2), (0.06, 1.34), (0.2, 1.42))):
        m.oval("spark", (x, 0.2, z), (0.035, 0.035, 0.035), "#ffb23c", sides=5, rings=4)
    return m


# ---- T8: the five v1 families (sheets: familii.md, "Familii noi (pasul T8)") ---------------------------------------

CLAY, CLAY_DARK, BRICK = "#b8743f", "#8f5a30", "#a24a2a"


def clay_helm(m, size, color=CLAY):
    """An upturned clay pot on the forehead, with a rim."""
    m.oval("clay helm", (0, 0, size * 0.5), (size, size * 0.95, size * 0.6), color, sides=10, rings=5)
    ring(m, "helm rim", (0, 0, size * 0.2), size * 0.98, size * 0.12, CLAY_DARK, plane="xy", steps=16)


def coifel() -> Model:
    m = Model("acc_coifel")
    clay_helm(m, 0.22)
    return m


def glodar() -> Model:
    m = Model("acc_glodar")
    clay_helm(m, 0.3)
    m.tube("helm neck guard", [(0, 0.15, 0.3), (0, 0.4, 0.2)], [0.22, 0.16], CLAY, sides=8)
    for k in range(3):
        box(m, "rump tile", (0, 0.55 + 0.17 * k, 0.28 - 0.03 * k), (0.42 - 0.05 * k, 0.12, 0.05), BRICK)
    return m


def navalut() -> Model:
    m = Model("acc_navalut")
    clay_helm(m, 0.36, CLAY_DARK)
    blade(m, "ram crest", (0, -0.05, 0.55), 0.35, 0.55, 0.16, BRICK, depth=0.08)
    for k in range(4):
        for s in (-1, 1):
            box(m, "brick plate", (s * 0.16, 0.5 + 0.18 * k, 0.32 - 0.03 * k), (0.28, 0.14, 0.07), BRICK if k % 2 else CLAY)
    for x, y in ((-0.3, 1.1), (0.25, 1.2), (0.0, 1.3)):
        m.oval("clod", (x, y, 0.06), (0.08, 0.08, 0.06), CLAY_DARK, sides=6, rings=4)
    return m


SAND, WHITE, GALE = "#d9c08a", "#ffffff", "#bcd6ff"


def rosette(m, size, open_part):
    """The white display ruff of the bustard: feathers fanned around the chest, `open_part` of a full circle."""
    n = max(3, int(12 * open_part))
    for k in range(n):
        a = pi / 2 + (k - (n - 1) / 2) * (TAU * open_part / n)
        blade(m, "white feather", (0, -0.05, size * 0.2), a, size, size * 0.28, WHITE, depth=0.03)


def dropita() -> Model:
    m = Model("acc_dropita")
    for k, a in enumerate((1.25, pi / 2, 1.9)):
        blade(m, "chest feather", (0, -0.02, 0.0), a, 0.24, 0.08, WHITE, depth=0.02)
    return m


def zburlan() -> Model:
    m = Model("acc_zburlan")
    rosette(m, 0.42, 0.5)
    ring(m, "breeze", (0, 0, 0.25), 0.55, 0.018, GALE, plane="xy", steps=18, turns=1.1, rise=0.2, sides=4)
    return m


def vijelar() -> Model:
    m = Model("acc_vijelar")
    rosette(m, 0.55, 0.9)
    ring(m, "squall ring", (0, 0, 0.3), 0.95, 0.03, GALE, plane="xy", steps=24, turns=1.0, sides=5)
    ring(m, "squall swirl", (0, 0, 0.2), 0.8, 0.015, "#e4f0ff", plane="xy", steps=20, turns=1.4, rise=0.4, sides=4)
    return m


EMBER, EMBER_HOT, FUR_SAND = "#ff6a2a", "#ffb23c", "#e8b070"


def jerboa_ears(m, length, glow):
    for s in (-1, 1):
        a = pi / 2 - s * 0.35
        blade(m, "big ear", (s * 0.08, 0, 0.0), a, length, length * 0.32, FUR_SAND, depth=0.03)
        blade(m, "ember rim", (s * 0.08, -0.02, 0.02), a, length * 0.92, length * 0.2, glow, depth=0.035)


def saltarel() -> Model:
    m = Model("acc_saltarel")
    jerboa_ears(m, 0.45, EMBER)
    return m


def arsitar() -> Model:
    m = Model("acc_arsitar")
    jerboa_ears(m, 0.62, EMBER_HOT)
    for x, z in ((-0.12, 0.66), (0.14, 0.72)):
        m.oval("ember", (x, -0.05, z), (0.04, 0.04, 0.04), EMBER, sides=5, rings=4)
    return m


MASK, VENOM, MIST = "#3a2848", "#9a5ad0", "#c9a8ee"


def loris_mask(m, radius, thick):
    for s in (-1, 1):
        ring(m, "eye mask", (s * radius * 1.15, -0.02, radius), radius, thick, MASK, plane="xz", steps=16)


def lorel() -> Model:
    m = Model("acc_lorel")
    loris_mask(m, 0.12, 0.035)
    return m


def amurglor() -> Model:
    m = Model("acc_amurglor")
    loris_mask(m, 0.16, 0.045)
    ring(m, "venom mist", (0, 0.1, 0.05), 0.6, 0.03, MIST, plane="xy", steps=20, turns=1.3, rise=0.25, sides=4)
    blade(m, "dusk moon", (0, 0.15, 0.55), pi / 2 + 0.6, 0.3, 0.12, "#e8d8ff", depth=0.02)
    for x, z in ((-0.35, 0.2), (0.4, 0.3)):
        m.oval("venom drop", (x, 0.1, z), (0.04, 0.04, 0.06), VENOM, sides=5, rings=4)
    return m


FIN, FOAM, SILVER = "#9fd6ff", "#f4fbff", "#cfe3f5"


def wing_fins(m, length, pairs):
    for p in range(pairs):
        for s in (-1, 1):
            a = pi / 2 - s * (1.25 - 0.25 * p)
            blade(m, "wing fin", (s * 0.06, 0.08 + 0.2 * p, 0.0), a, length * (1 - 0.25 * p), length * 0.3, FIN, depth=0.02)


def spumel() -> Model:
    m = Model("acc_spumel")
    wing_fins(m, 0.55, 1)
    ring(m, "foam trail", (0, 0.45, 0.05), 0.12, 0.04, FOAM, plane="yz", steps=12, turns=1.5, rise=0.3, grow=1.6, sides=5)
    return m


def sageval() -> Model:
    m = Model("acc_sageval")
    wing_fins(m, 0.7, 2)
    cone(m, "lance snout", (0, -0.25, 0.12), (0, -0.85, 0.12), 0.08, SILVER)
    ring(m, "spray swirl", (0, 0, 0.1), 0.65, 0.02, FOAM, plane="xy", steps=20, turns=1.4, rise=0.35, sides=4)
    return m


MODELS = {name: fn for name, fn in globals().items() if name in (
    "musciel ferigel codrumel jaralus jarcorn vulcorn coralici recifon atolarh strigafulg tunestrig bursucel bursolit zbarnel fulgerzbor "
    "starcel marestarc spinoc toxispin cerbunar carpazoar leviaval thalazur morisca vartejor musetel tamaduar iacel muntiac cuptoras furnalis "
    "coifel glodar navalut dropita zburlan vijelar saltarel arsitar lorel amurglor spumel sageval").split()}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("names", nargs="*", metavar="form")
    selection = parser.parse_args().names or list(MODELS)
    unknown = set(selection) - MODELS.keys()
    if unknown:
        parser.error(f"Unknown forms: {', '.join(sorted(unknown))}")
    (ROOT / "models" / "acc").mkdir(parents=True, exist_ok=True)
    (ROOT / "game" / "models" / "acc").mkdir(parents=True, exist_ok=True)
    for name in selection:
        model = MODELS[name]()
        out = ROOT / "models" / "acc" / f"{name}.glb"
        write_glb(model, out)
        shutil.copy(out, ROOT / "game" / "models" / "acc" / out.name)
        print(f"{name}: {len(model.parts)} parts", flush=True)


if __name__ == "__main__":
    main()
