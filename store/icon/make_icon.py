#!/usr/bin/env python3
"""Draws every Emojio icon source from one set of shapes: the big singing note.

    python3 -I store/icon/make_icon.py      # needs Google Chrome, used as the SVG renderer

Writes the SVGs here (icon.svg, plus layer-*.svg for Apple's Icon Composer) and the PNGs
flutter_launcher_icons and flutter_native_splash read from app/assets/branding. Then, in app/:
    dart run flutter_launcher_icons && dart run flutter_native_splash:create
"""
import subprocess, tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
OUT = ROOT / "app/assets/branding"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
NAVY, YELLOW, TEAL, TONGUE = "#0B0F5C", "#FFD91F", "#1BD8B0", "#FF5A6E"

BG = ('<defs><linearGradient id="bg" x1="0" y1="1" x2="1" y2="0"><stop offset="0" stop-color="#00DFC8"/>'
      '<stop offset="1" stop-color="#2FCB98"/></linearGradient></defs><rect width="1024" height="1024" fill="url(#bg)"/>')


def note(c):
    """Stem and flag. The stem's right edge sits on the head's right edge, like a real note."""
    return (f'<path d="M664 610 V146 Q664 112 698 112 Q730 112 736 146 C756 262 900 312 900 478 '
            f'C900 546 878 592 850 628 Q836 644 826 634 Q820 628 826 612 C858 500 806 424 744 398 V610Z" fill="{c}"/>')


def face(fill, line, ink, tongue, width=44):
    cx, cy = 442, 610
    ring = f' stroke="{line}" stroke-width="{width}"' if line else ""
    return (f'<circle cx="{cx}" cy="{cy}" r="{280 if line else 302}" fill="{fill}"{ring}/>'
            f'<ellipse cx="{cx-98}" cy="{cy-64}" rx="37" ry="54" fill="{ink}"/><ellipse cx="{cx+98}" cy="{cy-64}" rx="37" ry="54" fill="{ink}"/>'
            f'<clipPath id="m"><path d="M{cx-164} {cy+38} H{cx+164} A164 164 0 0 1 {cx-164} {cy+38}Z"/></clipPath>'
            f'<path d="M{cx-164} {cy+38} H{cx+164} A164 164 0 0 1 {cx-164} {cy+38}Z" fill="{ink}" stroke="{ink}" stroke-width="16" stroke-linejoin="round"/>'
            f'<ellipse cx="{cx}" cy="{cy+212}" rx="112" ry="82" fill="{tongue}" clip-path="url(#m)"/>')


def doc(body, box="0 0 1024 1024"):
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{box}" width="1024" height="1024">{body}</svg>\n'


ART = note(NAVY) + face(YELLOW, NAVY, NAVY, TONGUE)
# Android masks an adaptive icon to its middle 66%, so the logo carries padding.
PAD = "-170 -165 1364 1364"
SVG = {
    "icon": doc(BG + ART),
    "layer-1-background": doc(BG),
    "layer-2-note": doc(note(NAVY)),
    "layer-3-face": doc(face(YELLOW, NAVY, NAVY, TONGUE)),
    "icon-dark": doc(note(TEAL) + face(YELLOW, None, NAVY, TONGUE)),       # iOS supplies the dark ground
    "icon-tinted": doc(note("#9A9A9A") + face("#FFFFFF", None, "#1C1C1C", "#8A8A8A")),
    "logo": doc(ART, PAD),
    # Android themed icons use only the alpha, so the eyes and mouth are holes.
    "icon-mono": doc('<mask id="k"><rect x="-200" y="-200" width="1500" height="1500" fill="#fff"/>'
                     '<g transform="translate(442 610)"><ellipse cx="-98" cy="-64" rx="37" ry="54"/><ellipse cx="98" cy="-64" rx="37" ry="54"/>'
                     '<path d="M-164 38 H164 A164 164 0 0 1 -164 38Z"/></g></mask>'
                     '<g mask="url(#k)"><circle cx="442" cy="610" r="302" fill="#fff"/>' + note("#fff") + '</g>', PAD),
}
PNG = {"icon": "app_icon", "layer-1-background": "icon_bg", "logo": "logo"}
# Only the generator reads these, so they stay out of the app bundle.
PNG_HERE = ("icon-dark", "icon-tinted", "icon-mono")


def png(item):
    name, target = item
    with tempfile.TemporaryDirectory() as profile:
        page = Path(profile) / "p.html"
        page.write_text(f'<body style="margin:0">{SVG[name]}')
        subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", f"--user-data-dir={profile}/u",
                        "--default-background-color=00000000", "--window-size=1024,1024",
                        f"--screenshot={target}", page.as_uri()], check=True, capture_output=True, timeout=50)


for name, text in SVG.items():
    (HERE / f"{name}.svg").write_text(text)
with ThreadPoolExecutor(3) as pool:
    list(pool.map(png, [(k, OUT / f"{v}.png") for k, v in PNG.items()] + [(k, HERE / f"{k}.png") for k in PNG_HERE]))
print("wrote", ", ".join([*PNG.values(), *PNG_HERE]))
