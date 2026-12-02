"""Generate the companion pieces (pasul C1): accessories and the "Ride" pose of the two riders.

Inputs: the CC0 Quaternius models of game/models/insotitori/ (sources: game/LIMITE.md, "Însoțitorii"); the two rider
models are read from models/insotitori/ (unmodified originals) and written to game/models/insotitori/ with a new
clip "Ride": one pose, every joint keyed, legs astride and hands forward. Accessories are small static GLBs written to
game/models/insotitori/acc/ with the helpers of generate_accessories.py; sheets: docs/creaturi/insotitori.md.

Conventions are those of generate_accessories.py: script coordinates are Z-up, the front of a piece is -Y (+Z in glTF, where
the Quaternius companions look), units are world units (a person is 1.8 tall, a fox 1.0). The lowest point of a file is
its origin; game/data/companions.json says which bone it is attached to. Parts named "glow ..." are emissive (the loader
sets the emission), parts named "spin ..." are the ones C2 rotates.
"""

from __future__ import annotations

import argparse
import shutil
import sys
from math import cos, pi, sin
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from generate_accessories import blade, box, cone, frond, pinwheel, ring, zigzag  # noqa: E402
from generate_miniatures import Model, write_glb  # noqa: E402
import glb_rig  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "game" / "models" / "insotitori"
TAU = 2 * pi

LEATHER, LEATHER_DARK, BRASS, BONE, CLOUD = "#9a6b3f", "#5a3b22", "#d9b45a", "#efe3c8", "#f2f0ff"


# ---- accessories -------------------------------------------------------------------------------------------------

def staff_fernwarden() -> Model:
    m = Model("acc_staff_fernwarden")
    m.tube("staff", [(0, 0, 0), (0.02, 0, 0.8), (-0.02, 0, 1.6), (0, 0, 2.25)], [0.04, 0.034, 0.03, 0.034], "#6b4a2e", sides=7)
    for z in (0.5, 1.2):
        m.oval("knot", (0.03, -0.02, z), (0.05, 0.05, 0.04), "#6b4a2e", sides=7, rings=4)
    ring(m, "lantern base", (0, 0, 2.25), 0.1, 0.02, "#4f7a3a", plane="xy", steps=12, sides=5)
    m.oval("glow lantern glass", (0, 0, 2.43), (0.12, 0.12, 0.17), "#e9f59a", sides=10, rings=6)
    ring(m, "lantern rib", (0, 0, 2.43), 0.125, 0.012, "#6b4a2e", plane="xz", steps=12, sides=4)
    ring(m, "lantern rib", (0, 0, 2.43), 0.125, 0.012, "#6b4a2e", plane="yz", steps=12, sides=4)
    m.oval("lantern cap", (0, 0, 2.62), (0.08, 0.08, 0.05), "#4f7a3a", sides=8, rings=4)
    for x, y, z in ((0.05, -0.03, 2.42), (-0.04, 0.03, 2.5), (0.0, -0.06, 2.36)):
        m.oval("glow firefly", (x, y, z), (0.02, 0.02, 0.02), "#fff7a0", sides=5, rings=3)
    frond(m, "leaf", (0.03, -0.02, 2.05), 0.3, "#6fcf7e", lean=(0.6, -0.2))
    frond(m, "leaf", (-0.03, 0.02, 1.95), 0.26, "#4f7a3a", lean=(-0.6, 0.2))
    return m


def fern_belt() -> Model:
    m = Model("acc_fern_belt")
    frond(m, "fern", (0.0, 0, 0.0), 0.34, "#4f7a3a", lean=(0.7, -0.2))
    frond(m, "fern", (0.06, 0, 0.0), 0.3, "#6fcf7e", lean=(0.3, -0.4))
    m.oval("belt knot", (0, 0, 0.0), (0.04, 0.03, 0.03), "#6b4a2e", sides=6, rings=4)
    return m


def whistle() -> Model:
    m = Model("acc_whistle")
    # origin = bottom of the whistle; the cord ring sits 0.2 above it (models.json offset puts the ring on the neck)
    ring(m, "cord", (0, 0, 0.2), 0.14, 0.008, LEATHER, plane="xy", steps=16, sides=4)
    m.tube("cord front", [(0.08, -0.1, 0.2), (0, -0.14, 0.09), (-0.08, -0.1, 0.2)], [0.008, 0.008, 0.008], LEATHER, sides=4)
    m.tube("bone whistle", [(0, -0.14, 0.0), (0, -0.14, 0.1)], [0.022, 0.016], BONE, sides=7)
    m.oval("whistle mouth", (0, -0.15, 0.1), (0.014, 0.01, 0.014), "#2c2230", sides=5, rings=3)
    return m


def glove_feather() -> Model:
    m = Model("acc_glove_feather")
    m.oval("falconer glove", (0, 0, 0.0), (0.085, 0.095, 0.1), LEATHER, sides=9, rings=5)
    m.tube("cuff", [(0, 0, 0.08), (0, 0, 0.26)], [0.07, 0.085], LEATHER_DARK, sides=8)
    m.tube("feather shaft", [(0.06, 0.02, 0.2), (0.14, 0.04, 0.3), (0.22, 0.06, 0.36)], [0.008, 0.007, 0.005], "#e8eef7", sides=4)
    zigzag(m, "glow lightning feather", (0.16, 0.04, 0.3), (0.045, 0.0, 0.07), 5, 0.012, "#f6d84a")
    return m


def hat_stormwhistler() -> Model:
    m = Model("acc_hat_stormwhistler")
    m.oval("brim", (0, 0, 0.0), (0.34, 0.34, 0.035), "#2c3e66", sides=14, rings=4)
    m.oval("crown", (0, 0, 0.1), (0.19, 0.19, 0.17), "#2c3e66", sides=12, rings=5)
    ring(m, "band", (0, 0, 0.05), 0.19, 0.016, "#e8eef7", plane="xy", steps=16, sides=4)
    m.tube("feather shaft", [(0.12, 0.05, 0.1), (0.22, 0.14, 0.3), (0.28, 0.2, 0.55)], [0.012, 0.01, 0.006], "#e8eef7", sides=4)
    zigzag(m, "glow lightning tip", (0.2, 0.12, 0.28), (0.045, 0.045, 0.08), 6, 0.016, "#f6d84a")
    return m


def fox_collar() -> Model:
    m = Model("acc_fox_collar")
    # origin = bottom of the coal; the collar ring sits 0.1 above it
    ring(m, "collar", (0, 0, 0.1), 0.1, 0.018, LEATHER_DARK, plane="xy", steps=14, sides=5)
    m.oval("bell", (0, -0.1, 0.065), (0.032, 0.032, 0.032), BRASS, sides=8, rings=5)
    m.tube("thread", [(0.035, -0.1, 0.09), (0.05, -0.105, 0.05)], [0.004, 0.004], LEATHER, sides=4)
    m.oval("glow coal", (0.05, -0.105, 0.03), (0.028, 0.028, 0.03), "#f27a50", sides=6, rings=4)
    return m


def fox_ember() -> Model:
    m = Model("acc_fox_ember")
    m.oval("glow ember", (0, 0, 0.0), (0.075, 0.075, 0.085), "#ffb14a", sides=8, rings=5)
    for k in range(3):
        a = TAU * k / 3
        m.oval("glow spark", (0.06 * cos(a), 0.06 * sin(a), 0.1 + 0.03 * k), (0.015, 0.015, 0.02), "#f27a50", sides=5, rings=3)
    return m


def alpaca_scarf() -> Model:
    m = Model("acc_alpaca_scarf")
    for k, z in enumerate((0.0, 0.07, 0.14)):
        ring(m, "scarf wrap", (0, 0, z), 0.13, 0.036, "#a9c3f7" if k % 2 == 0 else CLOUD, plane="xy", steps=14, sides=6)
    pts = [(0.1, -0.1, 0.12), (0.14, 0.05, 0.1), (0.16, 0.3, 0.06), (0.15, 0.55, 0.03), (0.14, 0.75, 0.0)]
    for k in range(4):
        m.tube("scarf tail", pts[k:k + 2], [0.045, 0.045], "#a9c3f7" if k % 2 == 0 else CLOUD, sides=5)
    return m


def windmill() -> Model:
    m = Model("acc_windmill")
    m.tube("pole", [(0, 0, 0), (0, 0, 0.45)], [0.014, 0.012], LEATHER_DARK, sides=5)
    pinwheel(m, "spin pinwheel", (0, -0.03, 0.47), 0.3, 4, "#a9c3f7", "#ffffff")
    return m


def saddle(m: Model, blanket: str, trim: str) -> None:
    m.oval("blanket", (0, 0.0, 0.0), (0.4, 0.3, 0.02), blanket, sides=12, rings=3)
    for s in (-1, 1):
        m.plate("blanket hang", [(s * 0.34, -0.2, 0.0), (s * 0.4, 0.0, 0.0), (s * 0.34, 0.2, 0.0), (s * 0.4, 0.2, -0.28), (s * 0.5, 0.0, -0.3), (s * 0.4, -0.2, -0.28)], 0.02, blanket)
        m.tube("trim", [(s * 0.46, -0.2, -0.28), (s * 0.5, 0.0, -0.3), (s * 0.46, 0.2, -0.28)], [0.012, 0.012, 0.012], trim, sides=4)
    m.oval("saddle seat", (0, 0.05, 0.05), (0.24, 0.22, 0.045), LEATHER_DARK, sides=10, rings=4)
    m.oval("saddle pommel", (0, -0.17, 0.1), (0.07, 0.05, 0.06), LEATHER_DARK, sides=8, rings=4)
    m.oval("saddle cantle", (0, 0.25, 0.1), (0.15, 0.05, 0.07), LEATHER_DARK, sides=8, rings=4)
    for s in (-1, 1):
        m.tube("stirrup leather", [(s * 0.24, 0.0, 0.0), (s * 0.28, 0.0, -0.3)], [0.012, 0.012], LEATHER, sides=4)
        ring(m, "stirrup", (s * 0.28, 0.0, -0.33), 0.04, 0.008, BRASS, plane="yz", steps=8, sides=4)


def saddle_claystrider() -> Model:
    m = Model("acc_saddle_claystrider")
    saddle(m, "#cf9a5a", "#6f7a46")
    return m


def saddle_tideherald() -> Model:
    m = Model("acc_saddle_tideherald")
    saddle(m, "#2f6fae", BRASS)
    return m


def saddlebags() -> Model:
    m = Model("acc_saddlebags")
    for s in (-1, 1):
        m.oval("bag", (s * 0.46, 0.0, 0.0), (0.12, 0.2, 0.18), "#7a4f2c", sides=10, rings=5)
        m.oval("bag flap", (s * 0.46, 0.0, 0.12), (0.125, 0.205, 0.07), LEATHER_DARK, sides=10, rings=4)
        for k, y in enumerate((-0.07, 0.0, 0.07)):
            m.tube("map scroll", [(s * (0.45 - 0.01 * k), y, 0.1), (s * (0.4 - 0.02 * k), y * 1.2, 0.5 + 0.03 * k)], [0.032, 0.032], "#e8d8b0", sides=7)
            m.oval("scroll end", (s * (0.4 - 0.02 * k), y * 1.2, 0.5 + 0.03 * k), (0.034, 0.034, 0.012), "#cf9a5a", sides=7, rings=3)
    m.tube("strap", [(-0.46, 0.0, 0.1), (-0.2, 0.0, 0.2), (0.2, 0.0, 0.2), (0.46, 0.0, 0.1)], [0.014] * 4, LEATHER, sides=4)
    return m


def compass() -> Model:
    m = Model("acc_compass")
    m.oval("compass case", (0, 0, 0.0), (0.05, 0.05, 0.018), BRASS, sides=10, rings=4)
    m.oval("glow compass glass", (0, 0, 0.012), (0.036, 0.036, 0.008), "#bfe3ff", sides=9, rings=3)
    m.tube("compass needle", [(-0.025, 0, 0.022), (0.025, 0, 0.022)], [0.004, 0.004], "#d9392b", sides=4)
    m.tube("chain", [(0, 0, 0.0), (0.0, 0.0, 0.1)], [0.004, 0.004], BRASS, sides=4)
    return m


def flag_tideherald() -> Model:
    m = Model("acc_flag_tideherald")
    m.tube("pole", [(0, 0, 0), (0, 0, 2.3)], [0.03, 0.026], "#6b4a2e", sides=7)
    m.oval("finial", (0, 0, 2.34), (0.05, 0.05, 0.07), BRASS, sides=8, rings=4)
    colors = ("#2f6fae", "#5eb0f2", "#f4f7fb", "#5eb0f2", "#2f6fae")
    for i in range(8):
        x0 = 0.04 + 0.1 * i
        wave = 0.05 * sin(i * 0.9)
        band = colors[min(4, i * 5 // 8)]
        for j, z in enumerate((2.1, 1.93, 1.76)):
            c = ("#2f6fae", "#5eb0f2", "#f4f7fb")[(j + (i // 2)) % 3] if j != 1 else ("#f4f7fb" if i % 2 else "#5eb0f2")
            m.plate("flag wave", [(x0, 0.0 + wave, z), (x0 + 0.1, 0.0 + wave + 0.02, z), (x0 + 0.1, 0.0 + wave + 0.02, z - 0.17), (x0, 0.0 + wave, z - 0.17)], 0.012, c if j != 0 else band)
    return m


def conch_horn() -> Model:
    m = Model("acc_conch_horn")
    m.tube("conch", [(0, 0, 0), (0, -0.04, 0.08), (0, -0.1, 0.17), (0, -0.2, 0.22)], [0.02, 0.05, 0.07, 0.09], "#f4f7fb", sides=9)
    m.oval("conch spiral", (0, -0.08, 0.15), (0.06, 0.05, 0.05), "#e8d8b0", sides=8, rings=5)
    ring(m, "conch rim", (0, -0.2, 0.22), 0.09, 0.012, BRASS, plane="xz", steps=12, sides=4)
    m.tube("cord", [(0, 0.0, 0.0), (0.0, 0.1, 0.2), (0.0, 0.08, 0.4)], [0.006] * 3, LEATHER, sides=4)
    return m


ACCESSORIES = {name: fn for name, fn in list(globals().items()) if name in (
    "staff_fernwarden fern_belt whistle glove_feather hat_stormwhistler fox_collar fox_ember alpaca_scarf windmill "
    "saddle_claystrider saddle_tideherald saddlebags compass flag_tideherald conch_horn").split()}


# ---- the "Ride" pose ---------------------------------------------------------------------------------------------

RIDE_POSE = {
    # bone: (child, direction in model space for the left side; x is mirrored for the right side)
    "UpperLeg": ("LowerLeg", (0.5, -0.3, 0.8)),
    "LowerLeg": ("Foot", (0.25, -0.8, -0.5)),
    "UpperArm": ("LowerArm", (0.2, -0.82, 0.5)),
    "LowerArm": ("Wrist", (0.1, -0.3, 0.95)),
}
RIDE_SOURCES = {"woman_adventurer": "woman_adventurer", "man_adventurer": "man_adventurer"}


def add_ride(name: str) -> None:
    src = ROOT / "models" / "insotitori" / f"{name}.glb"
    doc, binary = glb_rig.read_glb(src)
    rig = glb_rig.Rig(doc)
    overrides: dict = {}
    for bone, (child, direction) in RIDE_POSE.items():
        for side, sign in (("L", 1), ("R", -1)):
            d = (direction[0] * sign, direction[1], direction[2])
            glb_rig.aim(rig, f"{bone}.{side}", f"{child}.{side}", d, overrides)
    glb_rig.add_pose_animation(doc, binary, "CharacterArmature|Ride", overrides, rig)
    glb_rig.write_glb(OUT / f"{name}_ride.glb", doc, binary)
    print(f"{name}_ride: {len(overrides)} bones aimed", flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("what", nargs="*", choices=["acc", "ride"], help="default: both")
    what = parser.parse_args().what or ["acc", "ride"]
    OUT.mkdir(parents=True, exist_ok=True)
    if "acc" in what:
        (OUT / "acc").mkdir(exist_ok=True)
        (ROOT / "models" / "insotitori" / "acc").mkdir(parents=True, exist_ok=True)
        for name, fn in ACCESSORIES.items():
            model = fn()
            out = ROOT / "models" / "insotitori" / "acc" / f"{name}.glb"
            write_glb(model, out)
            shutil.copy(out, OUT / "acc" / out.name)
            print(f"{name}: {len(model.parts)} parts", flush=True)
    if "ride" in what:
        for name in RIDE_SOURCES:
            add_ride(name)


if __name__ == "__main__":
    main()
