"""Render synthetic phone screens (1216x2688) full of UI-like text, for
quantisation calibration: no personal screenshots in a public build.

usage: synth.py FONT_DIR OUT_DIR COUNT

Deterministic: a fixed seed per screen. Light and dark themes, list rows,
chat bubbles, small status text and big titles, in the DejaVu fonts.
"""
import os
import random
import sys

from PIL import Image, ImageDraw, ImageFont

W, H = 1216, 2688
WORDS = ("the of and to in is you that it for on are with as at be this have from or "
         "one had by word but not what all were we when your can said there use an each "
         "which she do how their if will up other about out many then them these so some "
         "her would make like him into time has look two more write go see number no way "
         "could people my than first water been call who oil its now find long down day "
         "did get come made may part Settings Wi-Fi Bluetooth Battery Display Sound Storage "
         "Privacy Network Messages Photos Camera Files Music Calendar Clock Notes Weather "
         "Update Install Cancel Share Delete Search Download Open Reply Send Edit Done Today "
         "Yesterday Monday Tuesday 9:41 12:30 100% 5G LTE 42 2026 #3 v1.2.3 OK https://example.org "
         "user@example.com +1-555-0100 €19.99 $4.50 (beta) [draft] Ä Ö Ü ß é ñ").split()
FONTS = ["DejaVuSans.ttf", "DejaVuSans-Bold.ttf", "DejaVuSerif.ttf", "DejaVuSansMono.ttf",
         "DejaVuSansCondensed.ttf"]


def sentence(r, lo, hi):
    return " ".join(r.choice(WORDS) for _ in range(r.randint(lo, hi)))


def screen(font_dir, seed):
    r = random.Random(seed)
    dark = r.random() < 0.5
    bg = (r.randint(0, 30),) * 3 if dark else (r.randint(235, 255),) * 3
    fg = (r.randint(215, 245),) * 3 if dark else (r.randint(10, 50),) * 3
    accent = (r.randint(40, 230), r.randint(40, 230), r.randint(40, 230))
    img = Image.new("RGB", (W, H), bg)
    d = ImageDraw.Draw(img)

    def font(size):
        return ImageFont.truetype(os.path.join(font_dir, r.choice(FONTS)), size)

    d.text((40, 24), f"{r.randint(1, 12)}:{r.randint(0, 59):02d}", font=font(30), fill=fg)
    d.text((W - 220, 24), f"{r.randint(5, 100)}% 5G", font=font(28), fill=fg)
    d.text((40, 120), sentence(r, 1, 3).title(), font=font(r.randint(52, 72)), fill=fg)
    y = 260
    while y < H - 120:
        kind = r.random()
        if kind < 0.45:  # list row: title and subtitle
            d.text((60, y), sentence(r, 2, 6), font=font(r.randint(34, 44)), fill=fg)
            d.text((60, y + 56), sentence(r, 3, 9), font=font(r.randint(24, 30)),
                   fill=tuple(int(c * 0.7 + b * 0.3) for c, b in zip(fg, bg)))
            y += 140
        elif kind < 0.75:  # bubble with wrapped text
            bub = tuple(min(255, c + 25) for c in bg) if dark else tuple(max(0, c - 20) for c in bg)
            if r.random() < 0.3:
                bub = accent
            n = r.randint(1, 3)
            d.rounded_rectangle((40, y, W - 40, y + 70 * n + 50), 28, fill=bub)
            for k in range(n):
                d.text((70, y + 30 + 70 * k), sentence(r, 4, 8), font=font(r.randint(30, 38)), fill=fg)
            y += 70 * n + 90
        elif kind < 0.9:  # button row
            x = 40
            for _ in range(r.randint(1, 3)):
                label = r.choice(WORDS)
                d.rounded_rectangle((x, y, x + 320, y + 100), 50, fill=accent)
                d.text((x + 40, y + 28), label, font=font(36), fill=(255, 255, 255))
                x += 360
            y += 140
        else:  # dense small text
            for k in range(r.randint(3, 8)):
                d.text((40, y + 34 * k), sentence(r, 8, 14), font=font(r.randint(20, 24)), fill=fg)
            y += 34 * 8 + 40
    return img


def main():
    font_dir, out, count = sys.argv[1], sys.argv[2], int(sys.argv[3])
    os.makedirs(out, exist_ok=True)
    for i in range(count):
        screen(font_dir, 1000 + i).save(os.path.join(out, f"synth-{i:02d}.png"))


if __name__ == "__main__":
    main()
