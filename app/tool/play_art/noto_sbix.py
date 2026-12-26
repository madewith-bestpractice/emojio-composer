#!/usr/bin/env python3
"""Repackages Android's Noto Color Emoji (CBDT bitmaps) as an sbix font.

    noto_sbix.py <NotoColorEmoji.ttf> <out.ttf>

flutter_tester on a Mac draws through CoreText, which shows sbix bitmaps but not CBDT. Same
pictures, metrics, ligatures and advances; only the bitmap container changes. The font is a
work file for renders: don't ship it. Needs fonttools.
"""
import sys

from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont, newTable
from fontTools.ttLib.tables._g_l_y_f import Glyph
from fontTools.ttLib.tables.sbixGlyph import Glyph as SbixGlyph
from fontTools.ttLib.tables.sbixStrike import Strike

src, out = sys.argv[1:]
f = TTFont(src)
upm = f["head"].unitsPerEm
ppem = f["CBLC"].strikes[0].bitmapSizeTable.ppemY
bitmaps = f["CBDT"].strikeData[0]
order = f.getGlyphOrder()

sbix = newTable("sbix")
sbix.version, sbix.flags, sbix.numStrikes = 1, 1, 1
strike = Strike(ppem=ppem, resolution=72)
glyf = newTable("glyf")
glyf.glyphs, glyf.glyphOrder = {}, order
scale = upm / ppem
for name in order:
    glyf.glyphs[name] = Glyph()
    b = bitmaps.get(name)
    if b is None:
        strike.glyphs[name] = SbixGlyph(glyphName=name)
        continue
    m = b.metrics
    left, bottom = m.BearingX, m.BearingY - m.height
    # CoreText skips a glyph with an empty outline, and hangs the bitmap from the outline's
    # lower left corner: give each one a box the bitmap's size, in its place.
    x0, y0 = round(left * scale), round(bottom * scale)
    x1, y1 = round((left + m.width) * scale), round((bottom + m.height) * scale)
    pen = TTGlyphPen(None)
    pen.moveTo((x0, y0)); pen.lineTo((x0, y1)); pen.lineTo((x1, y1)); pen.lineTo((x1, y0)); pen.closePath()
    glyf.glyphs[name] = pen.glyph()
    f["hmtx"][name] = (f["hmtx"][name][0], x0)
    strike.glyphs[name] = SbixGlyph(glyphName=name, graphicType="png ", imageData=b.imageData,
                                    originOffsetX=0, originOffsetY=0)
sbix.strikes = {ppem: strike}
f["sbix"] = sbix
f["glyf"] = glyf
f["loca"] = newTable("loca")
mx = f["maxp"]
mx.tableVersion = 0x00010000
for k in ("maxZones", "maxTwilightPoints", "maxStorage", "maxFunctionDefs", "maxInstructionDefs",
          "maxStackElements", "maxSizeOfInstructions", "maxComponentElements", "maxPoints",
          "maxContours", "maxCompositePoints", "maxCompositeContours", "maxComponentDepth"):
    setattr(mx, k, {"maxZones": 1, "maxPoints": 4, "maxContours": 1}.get(k, 0))
del f["CBDT"], f["CBLC"]
f.save(out)
print(out, len(bitmaps), "emoji")
