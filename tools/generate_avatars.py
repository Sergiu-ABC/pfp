"""Generate the four player avatars' static shells (legs, caps, tassels, moss) as GLB files.

The glowing cores, eyes and animation are built from Godot primitives in
game/scripts/avatar_view.gd; this script only makes the solid accessories.
Coordinates are Z-up like the other generators and each model touches z = 0.
Output goes to models/ and to game/models/ (the folder Godot imports from).
"""

from __future__ import annotations

import argparse
import shutil
from math import cos, pi, sin
from pathlib import Path

from generate_miniatures import Model, write_glb

ROOT = Path(__file__).resolve().parents[1]


def lamp() -> Model:
    m = Model("avatar_lamp")
    for s in (-1, 1):
        m.tube("leg", [(s * 0.13, 0, 0.50), (s * 0.15, -0.02, 0.28), (s * 0.15, -0.02, 0.07)], [0.045, 0.04, 0.04], "#5a4632", sides=8)
        m.oval("boot", (s * 0.15, -0.07, 0.05), (0.09, 0.15, 0.05), "#3b2f23", sides=10)
    m.oval("base", (0, 0, 0.55), (0.30, 0.30, 0.07), "#8c6a3c", sides=14)
    m.oval("cap", (0, 0, 1.25), (0.32, 0.32, 0.09), "#8c6a3c", sides=14)
    m.tube("chimney", [(0, 0, 1.28), (0, 0, 1.40)], [0.10, 0.06], "#5a4632", sides=10)
    ring = [(0.0 + 0.22 * cos(a), 0, 1.38 + 0.22 * sin(a)) for a in [pi * k / 8 for k in range(0, 9)]]
    m.tube("handle", ring, [0.02] * len(ring), "#5a4632", sides=6)
    for k in range(4):
        a = pi / 2 * k + pi / 4
        m.tube("bar", [(0.27 * cos(a), 0.27 * sin(a), 0.58), (0.27 * cos(a), 0.27 * sin(a), 1.22)], [0.018, 0.018], "#8c6a3c", sides=6)
    return m


def acorn() -> Model:
    m = Model("avatar_acorn")
    for s in (-1, 1):
        m.oval("foot", (s * 0.17, -0.05, 0.07), (0.11, 0.17, 0.07), "#6b4a2b", sides=10)
        m.tube("leg", [(s * 0.15, 0, 0.14), (s * 0.15, 0, 0.30)], [0.05, 0.05], "#6b4a2b", sides=8)
    m.oval("body", (0, 0, 0.66), (0.40, 0.38, 0.40), "#c58b45", sides=14)
    m.oval("belly", (0, -0.20, 0.56), (0.26, 0.20, 0.24), "#e3b671", sides=12)
    m.oval("hood", (0, 0.02, 1.00), (0.46, 0.44, 0.30), "#4f7a3a", sides=14)
    m.tube("hood point", [(0, 0.05, 1.12), (0, 0.18, 1.34), (0, 0.34, 1.40)], [0.17, 0.09, 0.03], "#4f7a3a", sides=10)
    m.oval("hood rim", (0, -0.02, 0.88), (0.47, 0.45, 0.07), "#3c5f2c", sides=14)
    for s in (-1, 1):
        m.oval("arm", (s * 0.40, -0.02, 0.62), (0.09, 0.09, 0.16), "#c58b45", sides=9, axis=(s * 0.5, 0, 1))
    return m


def lantern() -> Model:
    m = Model("avatar_lantern")
    for k in range(3):
        a = 2 * pi * k / 3 + pi / 6
        m.oval("nub", (0.20 * cos(a), 0.20 * sin(a), 0.05), (0.07, 0.07, 0.05), "#2c2230", sides=8)
    m.oval("bottom cap", (0, 0, 0.16), (0.36, 0.36, 0.08), "#2c2230", sides=16)
    m.oval("top cap", (0, 0, 1.18), (0.36, 0.36, 0.08), "#2c2230", sides=16)
    for k in range(6):
        a = 2 * pi * k / 6
        m.tube("rib", [(0.35 * cos(a), 0.35 * sin(a), 0.20), (0.40 * cos(a), 0.40 * sin(a), 0.66), (0.35 * cos(a), 0.35 * sin(a), 1.14)],
               [0.016, 0.016, 0.016], "#c2453a", sides=6)
    m.tube("hook", [(0, 0, 1.24), (0, 0, 1.46)], [0.03, 0.02], "#2c2230", sides=6)
    m.tube("tassel", [(0.0, -0.30, 0.16), (0.0, -0.36, -0.0 + 0.04)], [0.02, 0.035], "#d8a13a", sides=6)
    m.oval("tassel end", (0.0, -0.37, 0.07), (0.05, 0.05, 0.08), "#d8a13a", sides=8)
    return m


def stone() -> Model:
    m = Model("avatar_stone")
    for s in (-1, 1):
        m.oval("foot", (s * 0.20, -0.06, 0.06), (0.13, 0.17, 0.06), "#6d7479", sides=9)
    m.oval("body", (0, 0, 0.62), (0.46, 0.40, 0.52), "#8a9297", sides=9, rings=6)
    m.oval("shoulder", (0.18, 0.05, 0.98), (0.26, 0.24, 0.20), "#7a8287", sides=8, rings=5)
    for x, y, z, r in ((-0.15, 0.0, 1.08, 0.20), (0.12, 0.08, 1.12, 0.16), (0.30, -0.02, 0.92, 0.12), (-0.38, 0.02, 0.78, 0.13), (0.0, 0.30, 0.72, 0.12)):
        m.oval("moss", (x, y, z), (r * 1.2, r, r * 0.55), "#5f9a49", sides=8, rings=5)
    m.tube("sprout", [(-0.15, 0, 1.12), (-0.12, 0, 1.32)], [0.025, 0.015], "#7bbd5a", sides=6)
    m.oval("sprout leaf", (-0.12, 0, 1.34), (0.09, 0.03, 0.05), "#7bbd5a", sides=8, axis=(1, 0, 0.3))
    return m


MODELS = {"avatar_lamp": lamp, "avatar_acorn": acorn, "avatar_lantern": lantern, "avatar_stone": stone}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("names", nargs="*", metavar="avatar")
    selection = parser.parse_args().names or list(MODELS)
    unknown = set(selection) - MODELS.keys()
    if unknown:
        parser.error(f"Unknown avatars: {', '.join(sorted(unknown))}")
    (ROOT / "models").mkdir(exist_ok=True)
    for name in selection:
        model = MODELS[name]()
        out = ROOT / "models" / f"{name}.glb"
        write_glb(model, out)
        shutil.copy(out, ROOT / "game" / "models" / out.name)
        print(f"{name}: {len(model.parts)} parts", flush=True)


if __name__ == "__main__":
    main()
