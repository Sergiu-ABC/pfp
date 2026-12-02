#!/usr/bin/env python3
"""Generează iconurile SVG ale interfeței (pasul G6) în game/ui/icons/.

Stil comun: viewBox 48×48, insignă rotunjită întunecată, glif plin într-o singură culoare + o linie de contur
luminoasă. Categorii: el_* (elemente), rol_* (roluri), comp_* (componente), obj_* (obiecte), pact_* (feluri de pact), ui_* (butoanele interfeței, fără insignă).
Rulare: python tools/generate_ui_icons.py
"""
import os

OUT = os.path.join(os.path.dirname(__file__), "..", "game", "ui", "icons")
BG = "#141b26"
LINE = "#3a4a5f"

# glifurile: șiruri SVG în spațiul 48×48, folosind {c} (culoarea) și {d} (culoarea mai închisă)
G = {
    # elemente
    "el_mugur": '<path d="M24 38 C24 28 24 24 24 18" stroke="{c}" stroke-width="3" fill="none" stroke-linecap="round"/>'
                '<path d="M24 22 C14 22 10 14 12 9 C20 8 26 13 24 22Z" fill="{c}"/><path d="M24 28 C33 28 38 21 36 15 C28 15 22 20 24 28Z" fill="{d}"/>',
    "el_venin": '<path d="M24 8 C24 8 12 22 12 30 A12 12 0 0 0 36 30 C36 22 24 8 24 8Z" fill="{c}"/>'
                '<circle cx="20" cy="31" r="3" fill="{d}"/><circle cx="28" cy="26" r="2" fill="{d}"/>',
    "el_jar": '<path d="M24 7 C26 15 36 19 34 30 A10 10 0 0 1 14 30 C14 24 18 22 19 17 C21 20 22 21 24 7Z" fill="{c}"/>'
              '<path d="M24 24 C26 28 29 29 28 33 A4 4 0 0 1 20 33 C20 30 23 29 24 24Z" fill="{d}"/>',
    "el_val": '<path d="M7 28 C12 20 17 20 22 28 S33 36 41 26" stroke="{c}" stroke-width="4" fill="none" stroke-linecap="round"/>'
              '<path d="M7 38 C12 31 17 31 22 38 S33 44 41 36" stroke="{d}" stroke-width="3.5" fill="none" stroke-linecap="round"/>'
              '<path d="M9 18 C14 11 19 11 24 18 S33 24 39 17" stroke="{c}" stroke-width="3" fill="none" stroke-linecap="round"/>',
    "el_fulger": '<path d="M27 6 L11 27 H22 L19 42 L37 19 H26 Z" fill="{c}"/>',
    "el_lut": '<path d="M6 38 L18 18 L26 30 L31 23 L42 38Z" fill="{c}"/><path d="M18 18 L21 23 L16 23Z" fill="{d}"/>'
              '<path d="M6 38 H42" stroke="{d}" stroke-width="3"/>',
    "el_vant": '<path d="M8 17 H28 A5 5 0 1 0 23 12" stroke="{c}" stroke-width="3.5" fill="none" stroke-linecap="round"/>'
               '<path d="M8 26 H34 A5 5 0 1 1 29 31" stroke="{d}" stroke-width="3.5" fill="none" stroke-linecap="round"/>'
               '<path d="M8 35 H22" stroke="{c}" stroke-width="3.5" stroke-linecap="round"/>',
    # roluri
    "rol_guard": '<path d="M24 6 L39 11 V25 C39 34 32 40 24 43 C16 40 9 34 9 25 V11Z" fill="{c}"/>'
                 '<path d="M24 12 L33 15 V25 C33 31 29 35 24 37Z" fill="{d}"/>',
    "rol_striker": '<path d="M36 7 L41 12 L22 33 L17 28Z" fill="{c}"/><path d="M15 30 L18 33 L11 40 L8 37Z" fill="{d}"/>'
                   '<path d="M12 28 L20 36" stroke="{c}" stroke-width="4" stroke-linecap="round"/>',
    "rol_channeler": '<circle cx="24" cy="24" r="8" fill="{c}"/>'
                     '<path d="M24 5 V13 M24 35 V43 M5 24 H13 M35 24 H43 M11 11 L17 17 M31 31 L37 37 M37 11 L31 17 M17 31 L11 37" stroke="{d}" stroke-width="3" stroke-linecap="round"/>',
    # componente
    "comp_ac": '<path d="M24 5 L28 38 L24 43 L20 38Z" fill="{c}"/><path d="M13 20 L24 14 L35 20" stroke="{d}" stroke-width="3" fill="none" stroke-linecap="round"/>',
    "comp_scoica": '<path d="M24 38 C10 38 7 24 9 18 C16 10 32 10 39 18 C41 24 38 38 24 38Z" fill="{c}"/>'
                   '<path d="M24 38 V16 M24 38 L15 17 M24 38 L33 17" stroke="{d}" stroke-width="2.5" fill="none"/>',
    "comp_picatura": '<path d="M24 7 C24 7 14 19 14 27 A10 10 0 0 0 34 27 C34 19 24 7 24 7Z" fill="{c}"/><circle cx="20" cy="26" r="2.5" fill="{d}"/>',
    "comp_cremene": '<path d="M10 32 L16 14 L30 9 L40 20 L35 36 L18 40Z" fill="{c}"/><path d="M16 14 L24 24 L30 9 M24 24 L35 36" stroke="{d}" stroke-width="2.5" fill="none"/>',
    "comp_pana": '<path d="M38 8 C20 9 11 21 10 36 C24 34 36 26 38 8Z" fill="{c}"/><path d="M10 38 L30 18" stroke="{d}" stroke-width="2.5" stroke-linecap="round"/>',
    # obiecte
    "obj_colt": '<path d="M12 40 C12 28 16 14 36 8 C32 20 30 32 12 40Z" fill="{c}"/>',
    "obj_carapace": '<path d="M7 28 A17 17 0 0 1 41 28 C41 36 34 41 24 41 C14 41 7 36 7 28Z" fill="{c}"/><path d="M24 11 V41 M13 18 C16 26 16 34 15 39 M35 18 C32 26 32 34 33 39" stroke="{d}" stroke-width="2.5" fill="none"/>',
    "obj_izvor": '<circle cx="24" cy="24" r="14" fill="none" stroke="{c}" stroke-width="4"/><path d="M24 14 C24 14 17 22 17 26 A7 7 0 0 0 31 26 C31 22 24 14 24 14Z" fill="{d}"/>',
    "obj_cremenevie": '<path d="M24 6 C30 14 38 18 36 29 A12 12 0 0 1 12 29 C12 20 20 16 24 6Z" fill="{c}"/><path d="M18 24 L24 32 L30 22" stroke="{d}" stroke-width="3" fill="none" stroke-linecap="round"/>',
    "obj_scoarta": '<rect x="12" y="8" width="24" height="32" rx="4" fill="{c}"/><path d="M18 8 V40 M25 12 V36 M31 8 V40" stroke="{d}" stroke-width="2.5"/>',
    "obj_dinte": '<path d="M12 10 C20 6 28 6 36 10 C38 20 34 30 30 42 L24 32 L18 42 C14 30 10 20 12 10Z" fill="{c}"/>',
    "obj_lama": '<path d="M24 5 L30 12 V32 H18 V12Z" fill="{c}"/><path d="M13 32 H35" stroke="{d}" stroke-width="4" stroke-linecap="round"/><path d="M24 32 V43" stroke="{d}" stroke-width="4" stroke-linecap="round"/>',
    "obj_mantie": '<path d="M16 8 H32 L40 40 H8Z" fill="{c}"/><path d="M16 8 C20 16 28 16 32 8" stroke="{d}" stroke-width="3" fill="none"/>',
    "obj_floare": '<circle cx="24" cy="24" r="5" fill="{d}"/><g fill="{c}"><circle cx="24" cy="12" r="6"/><circle cx="24" cy="36" r="6"/><circle cx="12" cy="24" r="6"/><circle cx="36" cy="24" r="6"/></g><circle cx="24" cy="24" r="4.5" fill="{d}"/>',
    "obj_ghinda": '<path d="M12 20 H36 C36 30 30 40 24 42 C18 40 12 30 12 20Z" fill="{c}"/><path d="M10 20 C10 12 38 12 38 20Z" fill="{d}"/><path d="M24 10 V5" stroke="{d}" stroke-width="3" stroke-linecap="round"/>',
    # obiectele profilului clasic (L2: și ele au icoană în grila de obiecte și sub bara unității)
    "obj_boaba": '<circle cx="24" cy="27" r="13" fill="{c}"/><path d="M24 14 C24 9 28 6 32 6" stroke="{d}" stroke-width="3" fill="none" stroke-linecap="round"/>'
                 '<path d="M24 21 V33 M18 27 H30" stroke="{d}" stroke-width="3.5" stroke-linecap="round"/>',
    "obj_roua": '<path d="M17 10 C17 10 9 20 9 26 A8 8 0 0 0 25 26 C25 20 17 10 17 10Z" fill="{c}"/>'
                '<path d="M32 20 C32 20 26 28 26 32 A6 6 0 0 0 38 32 C38 28 32 20 32 20Z" fill="{d}"/>',
    "obj_taciune": '<rect x="9" y="30" width="30" height="9" rx="4" fill="{d}"/>'
                   '<path d="M24 6 C27 13 34 16 32 25 A8 8 0 0 1 16 25 C16 19 21 16 24 6Z" fill="{c}"/>',
    "obj_perla": '<path d="M6 30 C10 20 38 20 42 30 C36 38 12 38 6 30Z" fill="{d}"/><circle cx="24" cy="24" r="9" fill="{c}"/>'
                 '<circle cx="21" cy="21" r="2.5" fill="#ffffff" fill-opacity="0.7"/>',
    "obj_gheara": '<path d="M10 40 C14 26 20 14 30 8 C26 18 24 30 16 41Z" fill="{c}"/><path d="M22 41 C26 30 31 22 39 17 C36 26 34 34 28 42Z" fill="{d}"/>',
    # feluri de pact
    "pact_economie": '<circle cx="24" cy="24" r="15" fill="{c}"/><circle cx="24" cy="24" r="10" fill="none" stroke="{d}" stroke-width="3"/><path d="M24 17 V31 M20 21 H28 M20 27 H28" stroke="{d}" stroke-width="2.5" stroke-linecap="round"/>',
    "pact_lupta": '<path d="M36 7 L41 12 L22 31 L17 26Z" fill="{c}"/><path d="M12 7 L7 12 L26 31 L31 26Z" fill="{d}"/><path d="M14 33 L18 37 M34 33 L30 37" stroke="{c}" stroke-width="4" stroke-linecap="round"/>',
    "pact_sinergie": '<circle cx="17" cy="24" r="10" fill="{c}" fill-opacity="0.85"/><circle cx="31" cy="24" r="10" fill="{d}" fill-opacity="0.85"/>',
    # butoanele interfeței (L3): fără insignă, glif simplu pe butonul temei
    "ui_gear": '<circle cx="24" cy="24" r="13" fill="{c}"/>'
               + "".join('<rect x="20.5" y="4" width="7" height="10" rx="1.5" fill="{c}" transform="rotate(%d 24 24)"/>' % (k * 45) for k in range(8))
               + '<circle cx="24" cy="24" r="6" fill="#141b26"/>',
    "ui_reroll": '<path d="M38 20 A15 15 0 1 0 37 31" stroke="{c}" stroke-width="5" fill="none" stroke-linecap="round"/>'
                 '<path d="M42 9 L41 23 L28 19Z" fill="{c}"/>',
    "ui_lock": '<rect x="10" y="21" width="28" height="21" rx="4" fill="{c}"/><path d="M16 21 V15 A8 8 0 0 1 32 15 V21" stroke="{c}" stroke-width="5" fill="none"/>'
               '<circle cx="24" cy="31" r="3" fill="#141b26"/>',
    "ui_unlock": '<rect x="10" y="21" width="28" height="21" rx="4" fill="{c}"/><path d="M16 21 V15 A8 8 0 0 1 31 11" stroke="{c}" stroke-width="5" fill="none" stroke-linecap="round"/>'
                 '<circle cx="24" cy="31" r="3" fill="#141b26"/>',
    "ui_xp": '<path d="M24 6 L41 25 H31 V42 H17 V25 H7Z" fill="{c}"/>',
}

COLORS = {
    "el_mugur": "#6fcf7e", "el_venin": "#b87be0", "el_jar": "#f27a50", "el_val": "#5eb0f2", "el_fulger": "#f6d84a",
    "el_lut": "#cf9a5a", "el_vant": "#a9c3f7",
    "rol_guard": "#7fb0e8", "rol_striker": "#e8826f", "rol_channeler": "#c79bf0",
    "obj_boaba": "#7ac7f8", "obj_roua": "#9bd285", "obj_taciune": "#ef8f60", "obj_perla": "#68b4f7", "obj_gheara": "#efd078",
    "pact_economie": "#e0b84a", "pact_lupta": "#e0674f", "pact_sinergie": "#6fb7e8",
    "ui_gear": "#c9d3e0", "ui_reroll": "#c9d3e0", "ui_lock": "#ffcf5c", "ui_unlock": "#c9d3e0", "ui_xp": "#9fd0ff",
}
DEFAULT = {"comp_": "#8ed1b0", "obj_": "#e6c27a"}


def shade(hex_color: str, k: float) -> str:
    r, g, b = (int(hex_color[i:i + 2], 16) for i in (1, 3, 5))
    return "#%02x%02x%02x" % tuple(max(0, min(255, int(v * k))) for v in (r, g, b))


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    for name, body in G.items():
        c = COLORS.get(name) or next(v for p, v in DEFAULT.items() if name.startswith(p))
        d = shade(c, 0.62)
        svg = ('<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48">'
               f'<rect x="1.5" y="1.5" width="45" height="45" rx="10" fill="{BG}" stroke="{LINE}" stroke-width="2"/>'
               f'<g>{body.format(c=c, d=d)}</g></svg>\n')
        with open(os.path.join(OUT, name + ".svg"), "w", encoding="utf8", newline="\n") as f:
            f.write(svg)
    print("scrise %d icoane în %s" % (len(G), os.path.normpath(OUT)))


if __name__ == "__main__":
    main()
