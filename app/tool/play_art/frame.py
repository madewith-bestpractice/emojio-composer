#!/usr/bin/env python3
"""Frames the raw captures into the Google Play set, in the look of the singing-note icon.

    frame.py <raw-dir> <fonts-dir> <out-dir> [--lang en-US ...] [--only phone:play ...]

Reads captions.json and <raw-dir>/{phone,seven,ten}/<frame>.png (see run_test.sh), lays each out
with headless Chrome, and writes exact-size RGB PNGs:
    <out>/<lang>/phoneScreenshots/NN.png       1080x1920
    <out>/<lang>/sevenInchScreenshots/NN.png   1920x1080
    <out>/<lang>/tenInchScreenshots/NN.png     2560x1440
    <out>/<lang>/featureGraphic/01.png         1024x500  (one long staff)
    <out>/options/feature-paper/<lang>.png     1024x500  (the other option)
Nothing is uploaded. Needs Pillow.
"""
import argparse
import base64
import io
import json
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
APP = HERE.parent.parent
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
LANGS = ["en-US", "es-419", "es-US", "pt-BR", "ja-JP", "de-DE", "fr-FR", "ko-KR"]
SETS = {"phone": ("phoneScreenshots", 1080, 1920), "seven": ("sevenInchScreenshots", 1920, 1080),
        "ten": ("tenInchScreenshots", 2560, 1440)}
BANNED = re.compile(
    r"\b(free|new|best|top|sale|download|install|gratis|grátis|gratuit\w*|kostenlos\w*|nuevo|novo|neu|"
    r"mejor|melhor|meilleur|beste\w*|apple|android|google)\b|無料|最高|무료|최고|#1|[$€£¥]", re.I)
C = json.loads((HERE / "captions.json").read_text())
NAVY, YELLOW, PINK = "#0B0F5C", "#FFD91F", "#FF5A6E"
TEAL = "linear-gradient(45deg,#00DFC8,#2FCB98)"


def uri(path, crop=None, width=None):
    im = Image.open(path).convert("RGBA" if crop is None and str(path).endswith("logo.png") else "RGB")
    if crop:
        im = im.crop(crop)
    if width and im.width > width:
        im = im.resize((width, round(im.height * width / im.width)), Image.LANCZOS)
    b = io.BytesIO()
    im.save(b, "PNG")
    return "data:image/png;base64," + base64.b64encode(b.getvalue()).decode()


def sheet_crop(path):
    """The export sheet out of a capture: from its rounded top to the bottom."""
    im = Image.open(path).convert("RGB")
    x = im.width // 2 + im.width // 20
    y = im.height - 5
    while y > 0 and min(im.getpixel((x, y))) > 90 or im.getpixel((x, y - 8))[0] > 200 and y > im.height * .5:
        y -= 1
    row = [i for i in range(im.width) if min(im.getpixel((i, im.height - 40))) > 215]
    return (row[0], y + 1, row[-1] + 1, im.height)


def css(fonts, lang):
    family = {"ja-JP": "Rounded", "ko-KR": "Jua"}.get(lang, "Fredoka")
    return f"""
@font-face{{font-family:Pixel;src:url('file://{APP}/assets/fonts/PressStart2P-Regular.ttf')}}
@font-face{{font-family:Clef;src:url('file://{APP}/assets/fonts/EmojioClef.otf')}}
@font-face{{font-family:Noto;src:url('file://{fonts}/dl/v2.051.ttf')}}
@font-face{{font-family:Fredoka;src:url('file://{fonts}/cap/Fredoka.ttf');font-weight:300 700}}
@font-face{{font-family:Rounded;src:url('file://{fonts}/cap/MPLUSRounded1c-ExtraBold.ttf')}}
@font-face{{font-family:Jua;src:url('file://{fonts}/cap/Jua-Regular.ttf')}}
*{{margin:0;padding:0;box-sizing:border-box}}
html,body{{width:100%;height:100%;overflow:hidden}}
body{{position:relative;font-family:{family},Fredoka,sans-serif;color:{NAVY};
 word-break:{'keep-all' if lang in ('ja-JP', 'ko-KR') else 'normal'};font-synthesis:none}}
.em{{font-family:Noto;position:absolute;line-height:1;font-weight:400}}
h1{{font-weight:700;letter-spacing:-.01em;text-wrap:balance}}
p{{font-weight:500;text-wrap:balance}}
.badge{{display:inline-block;font-family:Pixel;color:#fff;background:{PINK};border:solid {NAVY}}}
.card{{border:solid {NAVY};overflow:hidden;background:#fff}}
.card img{{display:block;width:100%}}
"""


# Shrinks text until it fits its box; a red page means it never did.
FIT = """<script>document.fonts.ready.then(()=>{for(const b of document.querySelectorAll('[data-fit]')){
let n=0;const h=()=>b.scrollHeight>b.clientHeight+1||b.scrollWidth>b.clientWidth+1||
 [...b.querySelectorAll('[data-lines]')].some(e=>e.offsetHeight>parseFloat(getComputedStyle(e).lineHeight)*(+e.dataset.lines+.4));
while(h()&&n++<40)for(const e of b.querySelectorAll('h1,p'))e.style.fontSize=parseFloat(getComputedStyle(e).fontSize)*.98+'px';
if(h())document.body.style.background='red'}})</script>"""


def page(style, body):
    return f"<!doctype html><meta charset=utf-8><style>{style}</style><body>{body}{FIT}"


def stickers(items, u):
    return "".join(f"<span class=em style='left:{x * u}px;top:{y * u}px;font-size:{s * u}px;"
                   f"transform:rotate({r}deg);filter:drop-shadow({.35 * u}px {.35 * u}px 0 {NAVY}40)'>{e}</span>"
                   for e, x, y, s, r in items)


PHONE_STICKERS = {  # in 1/100 of the width, around the card, never over a control
    "play": [("🎵", 1, 45, 11, -14), ("🥳", 88, 62, 11, 12), ("🎸", 1, 118, 11, -10), ("🐧", 88, 146, 11, 8)],
}


def shot(raw, fonts, lang, dev, i, frame):
    _, w, h = SETS[dev]
    head, sub = C[lang][frame]
    bg = TEAL if i % 2 == 0 else YELLOW
    premium = frame in C["premium"]
    u = w / 100 if dev == "phone" else h / 100
    st = css(fonts, lang) + f"body{{background:{bg}}}"
    badge = (f"<div class=badge style='font-size:{2.3 * u}px;padding:{1.3 * u}px {2 * u}px;border-width:{.5 * u}px;"
             f"border-radius:{1.6 * u}px;margin-top:{2 * u}px'>★ {C[lang]['badge']}</div>") if premium else ""
    src = raw / dev / f"{frame}.png"
    card = lambda img, wd, extra="": (
        f"<div class=card style='width:{wd}px;border-width:{.9 * u}px;border-radius:{3.6 * u}px;"
        f"box-shadow:{1.4 * u}px {1.4 * u}px 0 {NAVY};{extra}'><img src='{img}'></div>")
    if dev == "phone":
        cap_h = 37 * u
        cap = (f"<div data-fit style='position:absolute;left:{5 * u}px;right:{5 * u}px;top:{4 * u}px;height:{cap_h - 5 * u}px;"
               f"display:flex;flex-direction:column;align-items:center;justify-content:center;text-align:center'>"
               f"<h1 data-lines=2 style='font-size:{10 * u}px;line-height:1.08'>{head}</h1>"
               f"<p data-lines=2 style='font-size:{4.5 * u}px;line-height:1.25;margin-top:{1.8 * u}px'>{sub}</p>{badge}</div>")
        room = h - cap_h - 6 * u
        if frame == "export":
            crop = sheet_crop(src)
            vw = 90 * u
            sw = min(80 * u, (room - vw * 9 / 16 - 5 * u) * (crop[2] - crop[0]) / (crop[3] - crop[1]))
            body = cap + (f"<div style='position:absolute;top:{cap_h + 1 * u}px;left:0;right:0;display:flex;flex-direction:column;"
                          f"align-items:center;gap:{5 * u}px'>{card(uri(raw / 'video-frame.png', width=1400), vw)}"
                          f"{card(uri(src, crop, 1400), sw)}</div>")
        else:
            im = Image.open(src)
            cw = min(86 * u, (room - 1.8 * u) * im.width / im.height)
            body = cap + (stickers(PHONE_STICKERS.get(frame, []), u) +
                          f"<div style='position:absolute;top:{cap_h}px;left:{(w - cw) / 2 - .5 * u}px'>{card(uri(src), cw)}</div>")
    else:
        # A column of caption, then the whole landscape screen beside it.
        colw = 43 * u
        cw = w - colw - 9 * u
        im = Image.open(src)
        ch = cw * im.height / im.width
        if ch > 90 * u:
            ch, cw = 90 * u, 90 * u * im.width / im.height
        left = w - cw - 5 * u
        cap = (f"<div data-fit style='position:absolute;left:{4.5 * u}px;width:{left - 9 * u}px;top:{8 * u}px;height:{84 * u}px;"
               f"display:flex;flex-direction:column;align-items:flex-start;justify-content:center'>"
               f"<img src='{uri(APP / 'assets/branding/app_icon.png', width=400)}' style='width:{13 * u}px;border-radius:{3 * u}px;"
               f"border:{.6 * u}px solid {NAVY};margin-bottom:{4 * u}px'>"
               f"<h1 style='font-size:{8.6 * u}px;line-height:1.06;text-wrap:wrap'>{head}</h1>"
               f"<p style='font-size:{3.7 * u}px;line-height:1.28;margin-top:{2.6 * u}px'>{sub}</p>{badge}</div>")
        if frame == "export":
            crop = sheet_crop(src)
            vw = cw
            vh = vw * 9 / 16
            sw = 52 * u
            sh = sw * (crop[3] - crop[1]) / (crop[2] - crop[0])
            vw = min(vw, (96 * u - sh * .62) * 16 / 9)
            vh = vw * 9 / 16
            top = (h - (vh + sh * .55)) / 2
            body = cap + (f"<div style='position:absolute;left:{left}px;top:{top}px'>{card(uri(raw / 'video-frame.png'), vw)}</div>"
                          f"<div style='position:absolute;right:{5 * u}px;top:{top + vh - sh * .45}px'>{card(uri(src, crop), sw)}</div>")
        else:
            body = cap + f"<div style='position:absolute;left:{left}px;top:{(h - ch) / 2 - .7 * u}px'>{card(uri(src), cw)}</div>"
    return page(st, body)


def staff(x0, x1, y0, gap, color, wd):
    return "".join(f"<div style='position:absolute;left:{x0}px;width:{x1 - x0}px;top:{y0 + k * gap - wd / 2}px;"
                   f"height:{wd}px;background:{color};border-radius:9px'></div>" for k in range(5))


def note(e, cx, cy, s, r=0):  # centred on (cx, cy); Noto is 1.245 em wide, 1.17 em tall
    return (f"<span class=em style='width:{s * 1.4}px;text-align:center;left:{cx - s * .7}px;top:{cy - s * .5}px;font-size:{s}px;"
            f"line-height:{s}px;transform:rotate({r}deg);filter:drop-shadow(3px 4px 0 {NAVY}38)'>{e}</span>")


def wordmark(size, left, top, center=False):
    return (f"<div style=\"position:absolute;left:{left}px;top:{top}px;{'transform:translateX(-50%);' if center else ''}"
            f"font-family:Pixel;font-size:{size}px;line-height:1;color:#fff;white-space:nowrap;"
            f"text-shadow:{size * .09}px {size * .09}px 0 {NAVY}\">Emojio</div>")


def feature_paper(fonts, lang):
    """The note and wordmark on teal; the app's staff, mid-song, on a sheet of paper."""
    b = f"<img src='{uri(APP / 'assets/branding/logo.png', width=700)}' style='position:absolute;left:4px;top:6px;width:290px'>"
    b += wordmark(45, 230, 152)
    b += (f"<div data-fit style='position:absolute;left:66px;top:262px;width:430px;height:176px'>"
          f"<h1 data-lines=3 style='font-size:52px;line-height:1.08'>{C[lang]['banner']}</h1></div>")
    x, y, gap = 530, 52, 52
    b += (f"<div style='position:absolute;left:{x}px;top:{y}px;width:436px;height:388px;background:#fff;border:7px solid {NAVY};"
          f"border-radius:30px;box-shadow:10px 10px 0 {NAVY};overflow:hidden'>"
          f"<div style='position:absolute;left:226px;width:70px;top:0;bottom:0;background:#FF40811F'></div>"
          f"<div style='position:absolute;left:259px;width:4px;top:0;bottom:0;background:#FF4081'></div></div>")
    top = y + 7 + 187 - 2 * gap
    b += staff(x + 7, x + 429, top, gap, "#90A4AE", 4)
    b += (f"<svg width=1024 height=500 style='position:absolute;left:0;top:0'><text x={x + 20} y={top + 3 * gap} fill='{NAVY}' "
          f"style='font-family:Clef;font-size:{gap * 3.6}px'>\uE050</text></svg>")
    for e, nx, row, s, r in [("🐸", 178, 2, 66, -4), ("🥁", 178, 5, 62, 0), ("🦄", 261, 0, 74, 5), ("😎", 261, 3, 70, -5),
                             ("🐶", 348, 1, 66, 6), ("👏", 348, 4, 60, -4)]:
        b += note(e, x + 7 + nx, top + row * gap - gap / 2, s, r)
    return page(css(fonts, lang) + f"body{{background:{TEAL}}}", b)


def feature_staff(fonts, lang):
    """One staff across the whole banner: the singing note leads, the emoji follow."""
    b = f"<div style='position:absolute;inset:0;background:{TEAL}'></div>"
    b += f"<div style='position:absolute;left:0;right:0;top:0;height:318px;background:#fff;border-bottom:8px solid {NAVY}'></div>"
    b += staff(0, 1024, 68, 45, "#90A4AE", 4)
    b += f"<img src='{uri(APP / 'assets/branding/logo.png', width=800)}' style='position:absolute;left:44px;top:-42px;width:372px'>"
    for e, x, y, s, r in [("🐸", 440, 203, 76, -5), ("🦄", 540, 113, 76, 5), ("🥁", 640, 203, 74, 0), ("🐶", 738, 90, 76, -6),
                          ("😎", 836, 158, 74, 6), ("👏", 932, 226, 70, -4)]:
        b += note(e, x, y, s, r)
    b += wordmark(54, 70, 384)
    b += (f"<div data-fit style='position:absolute;left:440px;top:340px;width:520px;height:142px;display:flex;align-items:center'>"
          f"<h1 data-lines=2 style='font-size:50px;line-height:1.08;text-wrap:balance'>{C[lang]['banner']}</h1></div>")
    return page(css(fonts, lang), b)


def render(job):
    html, w, h, dest = job
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as t:
        p = Path(t) / "p.html"
        p.write_text(html)
        subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--allow-file-access-from-files",
                        f"--user-data-dir={t}/profile", "--force-device-scale-factor=1", f"--window-size={w},{h}",
                        "--virtual-time-budget=4000", f"--screenshot={dest}", f"file://{p}"],
                       check=True, capture_output=True, timeout=120)
    im = Image.open(dest).convert("RGB")
    if im.size != (w, h):
        sys.exit(f"{dest}: {im.size}, wanted {(w, h)}")
    if im.getpixel((2, h - 3)) == (255, 0, 0):
        print(f"TEXT DOES NOT FIT: {dest}")
    im.save(dest, "PNG", optimize=True)
    print("  ", dest)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("raw", type=Path)
    p.add_argument("fonts", type=Path)
    p.add_argument("out", type=Path)
    p.add_argument("--lang", nargs="+", default=LANGS)
    p.add_argument("--only", nargs="+", help="phone:play, seven:midi, feature")
    a = p.parse_args()
    C["es-US"] = C["es-419"]
    jobs = []
    for lang in a.lang:
        for frame in C["order"]:
            hit = BANNED.search(" ".join(C[lang][frame]) + " " + C[lang]["banner"])
            if hit:
                sys.exit(f"{lang} {frame}: '{hit.group(0)}' can't go in a Play picture")
        for dev, (folder, w, h) in SETS.items():
            for i, frame in enumerate(C["order"]):
                if a.only and f"{dev}:{frame}" not in a.only:
                    continue
                jobs.append((shot(a.raw, a.fonts, lang, dev, i, frame), w, h, a.out / lang / folder / f"{i + 1:02d}.png"))
        if not a.only or "feature" in a.only:
            jobs.append((feature_staff(a.fonts, lang), 1024, 500, a.out / lang / "featureGraphic" / "01.png"))
            jobs.append((feature_paper(a.fonts, lang), 1024, 500, a.out / "options" / "feature-paper" / f"{lang}.png"))
    with ThreadPoolExecutor(3) as ex:
        list(ex.map(render, jobs))


if __name__ == "__main__":
    main()
