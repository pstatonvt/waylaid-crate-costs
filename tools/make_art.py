"""Draw Waylaid Crate Costs' logo, banner and in-game icon.

Emblem: a dark crate with orange braces (the Waylaid Crate) and a gold coin
in front of it (what it costs to fill).

Needs Pillow and the wow-addon skill's make_brand_assets.py.
Run: python tools/make_art.py
"""
import os
import sys

sys.path.insert(0, os.path.expanduser("~/.claude/skills/wow-addon/scripts"))
import make_brand_assets as mba  # noqa: E402
from PIL import Image, ImageChops, ImageDraw, ImageFilter  # noqa: E402

REPO = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")


def mask(size, draw):
    m = Image.new("L", size, 0)
    draw(ImageDraw.Draw(m))
    return m


def paint(img, m, color):
    layer = Image.new("RGBA", img.size, color)
    layer.putalpha(m)
    img.alpha_composite(layer)


def emblem(img, title):
    W = img.size[0]
    x0, y0, x1, y1 = W * 0.14, W * 0.16, W * 0.74, W * 0.76
    crate = mask(img.size, lambda d: d.rounded_rectangle((x0, y0, x1, y1), radius=W * 0.05, fill=255))
    # orange glow behind the crate
    glow = crate.filter(ImageFilter.GaussianBlur(W * 0.035))
    paint(img, glow.point(lambda v: int(v * 0.5)), (255, 140, 30, 255))
    # light rim, dark body
    paint(img, crate, (232, 235, 242, 255))
    inner = crate.filter(ImageFilter.MinFilter(int(W * 0.025) | 1))
    img.paste(mba.vgradient(img.size, (44, 46, 58), (20, 22, 30)), (0, 0), inner)
    # braces: a frame of planks and a diagonal, in the accent gradient
    t = W * 0.055
    m = W * 0.035

    def braces(d):
        d.rectangle((x0 + m, y0 + m, x1 - m, y0 + m + t), fill=255)
        d.rectangle((x0 + m, y1 - m - t, x1 - m, y1 - m), fill=255)
        d.rectangle((x0 + m, y0 + m, x0 + m + t, y1 - m), fill=255)
        d.rectangle((x1 - m - t, y0 + m, x1 - m, y1 - m), fill=255)
    def diagonal(d):
        # top left to bottom right, cut to the inside of the frame so its ends meet the planks squarely
        d.line((x0 + m, y0 + m, x1 - m, y1 - m), fill=255, width=int(t * 1.25))

    def frame_inside(d):
        d.rectangle((x0 + m, y0 + m, x1 - m, y1 - m), fill=255)

    diag = ImageChops.multiply(mask(img.size, diagonal), mask(img.size, frame_inside))
    planks = ImageChops.multiply(ImageChops.lighter(mask(img.size, braces), diag), inner)
    img.paste(mba.vgradient(img.size, mba.ACCENT_TOP, mba.ACCENT_BOTTOM), (0, 0), planks)
    # gold coin, bottom right, with a dark outline so it reads on the crate
    cx, cy, r = W * 0.70, W * 0.70, W * 0.19
    outline = mask(img.size, lambda d: d.ellipse((cx - r - W * 0.025, cy - r - W * 0.025,
                                                  cx + r + W * 0.025, cy + r + W * 0.025), fill=255))
    paint(img, outline, (14, 15, 20, 255))
    coin = mask(img.size, lambda d: d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=255))
    img.paste(mba.vgradient(img.size, (255, 226, 120), (196, 132, 20)), (0, 0), coin)
    ring = mask(img.size, lambda d: d.ellipse((cx - r * 0.72, cy - r * 0.72, cx + r * 0.72, cy + r * 0.72),
                                              outline=255, width=max(2, int(W * 0.018))))
    paint(img, ring, (150, 96, 10, 255))
    shine = mask(img.size, lambda d: d.ellipse((cx - r * 0.55, cy - r * 0.8, cx + r * 0.1, cy - r * 0.35), fill=90))
    paint(img, ImageChops.multiply(shine, coin), (255, 255, 255, 255))


mba.draw_emblem = emblem

os.makedirs(os.path.join(REPO, "media"), exist_ok=True)
os.makedirs(os.path.join(REPO, "assets"), exist_ok=True)
logo = mba.make_logo("Waylaid Crate Costs")
logo.save(os.path.join(REPO, "assets", "logo.png"))
logo.resize((64, 64), Image.LANCZOS).save(os.path.join(REPO, "media", "icon.tga"))
mba.make_banner(logo, "Waylaid Crate Costs", "The cheapest way to fill every crate.", "Auctionator").save(
    os.path.join(REPO, "assets", "banner.png"))
logo.resize((64, 64), Image.LANCZOS).resize((256, 256), Image.NEAREST).save(
    os.path.join(os.environ.get("ART_PREVIEW", REPO), "icon_preview.png"))
print("ok")
