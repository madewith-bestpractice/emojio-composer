#!/usr/bin/env python3
"""Review sheets for the framed set: sheets.py <out-dir> <live-dir> <sheets-dir>. Needs Pillow.

english.jpg, all-<type>.jpg (one row per language), before-after.jpg; no side over 7600 px.
<live-dir> is what bp-tools/store-api/shots_download.py saved, as <live-dir>/en-US/<type>/NN.png.
Also writes <out-dir>/play-icon-512.png from store/icon.
"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

out, live, dest = map(Path, sys.argv[1:4])
LANGS = ["en-US", "es-419", "es-US", "pt-BR", "ja-JP", "de-DE", "fr-FR", "ko-KR"]
TYPES = {"featureGraphic": 1, "phoneScreenshots": .45, "sevenInchScreenshots": .45, "tenInchScreenshots": .34}
FONT = ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", 30)
dest.mkdir(parents=True, exist_ok=True)


def rows(name, items, gap=18, label=44):
    """items: [(label, [files], width of one picture)]"""
    strips = []
    for text, files, w in items:
        ims = []
        for f in files:
            im = Image.open(f)
            if im.mode == "RGBA":
                im = Image.alpha_composite(Image.new("RGBA", im.size, "white"), im)
            im = im.convert("RGB")
            ims.append(im.resize((w, round(im.height * w / im.width)), Image.LANCZOS))
        h = max((i.height for i in ims), default=60)
        s = Image.new("RGB", (gap + sum(i.width + gap for i in ims), h + label + gap), "#6b6f76")
        ImageDraw.Draw(s).text((gap, 6), text, fill="white", font=FONT)
        x = gap
        for i in ims:
            s.paste(i, (x, label))
            x += i.width + gap
        strips.append(s)
    sheet = Image.new("RGB", (max(s.width for s in strips), sum(s.height for s in strips)), "#6b6f76")
    y = 0
    for s in strips:
        sheet.paste(s, (0, y))
        y += s.height
    sheet.thumbnail((7600, 7600), Image.LANCZOS)
    sheet.save(dest / f"{name}.jpg", quality=88)
    print(dest / f"{name}.jpg", sheet.size)


def files(root, lang, kind):
    return sorted((root / lang / kind).glob("*.png"))


other = out / "options" / "feature-paper"
Image.open(Path(__file__).resolve().parents[3] / "store/icon/play-icon-512.png").convert("RGB").save(out / "play-icon-512.png")
rows("english", [("Feature graphic: in the set, and the other option",
                  [*files(out, "en-US", "featureGraphic"), other / "en-US.png"], 1024),
                 ("Phone", files(out, "en-US", "phoneScreenshots"), 540),
                 ("7-inch tablet", files(out, "en-US", "sevenInchScreenshots")[:3], 1100),
                 ("", files(out, "en-US", "sevenInchScreenshots")[3:], 1100),
                 ("10-inch tablet", files(out, "en-US", "tenInchScreenshots")[:3], 1100),
                 ("", files(out, "en-US", "tenInchScreenshots")[3:], 1100)])
rows("all-featureGraphic", [(l, [*files(out, l, "featureGraphic"), other / f"{l}.png"], 900) for l in LANGS])
rows("all-phoneScreenshots", [(l, files(out, l, "phoneScreenshots"), 500) for l in LANGS])
for k in ("sevenInchScreenshots", "tenInchScreenshots"):
    rows(f"all-{k}", [(l, files(out, l, k), 1000) for l in LANGS])
pairs = []
for k, w in (("featureGraphic", 1024), ("phoneScreenshots", 480), ("sevenInchScreenshots", 480), ("tenInchScreenshots", 480)):
    pairs += [(f"LIVE {k}", files(live, "en-US", k), w),
              (f"PROPOSED {k}", files(out, "en-US", k), w if "Inch" not in k else 860)]
rows("before-after", pairs)
