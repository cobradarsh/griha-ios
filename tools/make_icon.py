"""Draws Griha's app icon: a gold four-storey house glyph on true black, 1024 px (drawn at 4x, then reduced).

    python tools/make_icon.py App/Assets.xcassets/AppIcon.appiconset/icon_1024.png [preview.png]
"""
import sys
from PIL import Image, ImageDraw, ImageFilter

S = 4                      # supersampling
N = 1024 * S


def px(v):
    return int(round(v * S))


def glyph_mask():
    m = Image.new("L", (N, N), 0)
    d = ImageDraw.Draw(m)
    gold_w = px(44)
    # roof
    d.line([(px(196), px(440)), (px(512), px(196)), (px(828), px(440))], fill=255, width=gold_w, joint="curve")
    for x, y in [(196, 440), (828, 440), (512, 196)]:
        r = gold_w / 2
        d.ellipse([px(x) - r, px(y) - r, px(x) + r, px(y) + r], fill=255)
    # body (PIL draws the outline inwards: inner area x 326..698, y 438..834)
    d.rounded_rectangle([px(294), px(406), px(730), px(866)], radius=px(28), outline=255, width=px(32))
    top, bottom, sep = 438, 834, 14
    band = (bottom - top) / 4
    for k in (1, 2, 3):
        y = top + band * k
        d.line([(px(326), px(y)), (px(698), px(y))], fill=255, width=px(sep))
    # windows on the three upper floors, centred in each band
    for k in range(3):
        cy = top + band * k + band / 2
        for cx in (418, 606):
            d.rounded_rectangle([px(cx - 38), px(cy - 21), px(cx + 38), px(cy + 21)], radius=px(10), fill=255)
    # ground floor: a door standing on the base and two windows
    gtop = top + band * 3
    d.rounded_rectangle([px(474), px(gtop + 22), px(550), px(bottom + 4)], radius=px(12), fill=255)
    for cx in (390, 634):
        cy = gtop + band / 2 + 4
        d.rounded_rectangle([px(cx - 32), px(cy - 19), px(cx + 32), px(cy + 19)], radius=px(10), fill=255)
    # ground line
    d.line([(px(150), px(878)), (px(874), px(878))], fill=255, width=px(26))
    for x in (150, 874):
        r = px(13)
        d.ellipse([px(x) - r, px(878) - r, px(x) + r, px(878) + r], fill=255)
    return m


def gradient(top, bottom):
    g = Image.new("RGB", (1, 256))
    for i in range(256):
        t = i / 255
        g.putpixel((0, i), tuple(int(top[k] + (bottom[k] - top[k]) * t) for k in range(3)))
    return g.resize((N, N), Image.BILINEAR)


def main(out, preview=None):
    bg = Image.new("RGB", (N, N), (0, 0, 0))
    # a faint warm glow behind the house
    glow = Image.new("L", (N, N), 0)
    ImageDraw.Draw(glow).ellipse([px(180), px(200), px(844), px(900)], fill=60)
    glow = glow.filter(ImageFilter.GaussianBlur(px(120)))
    bg.paste(Image.new("RGB", (N, N), (70, 50, 18)), (0, 0), glow)

    mask = glyph_mask()
    gold = gradient((250, 232, 180), (184, 135, 59))
    bg.paste(gold, (0, 0), mask)
    # a thin bright edge on the top of the strokes
    hi = mask.filter(ImageFilter.GaussianBlur(px(3)))
    edge = Image.eval(Image.eval(mask, lambda v: 255 - v), lambda v: v)
    _ = (hi, edge)

    icon = bg.resize((1024, 1024), Image.LANCZOS)
    icon.save(out, "PNG")
    if preview:
        icon.resize((360, 360), Image.LANCZOS).save(preview, "PNG")
    print("wrote", out)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None)
