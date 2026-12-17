"""calibration-frame.py IN OUT: the calibration frame for export_rife422.py.

Scales a 4096x1744 Sintel frame to 2818x1200 (Lanczos) and crops
1920x1200 at the centre: a whole scene at a game's scale, 8-bit RGB.
export_rife422.py reads rows 40..1168 and columns 20..1644 of it.
"""
import sys

from PIL import Image

W, H = 1920, 1200

src, dst = sys.argv[1], sys.argv[2]
im = Image.open(src).convert("RGB")
scaled = im.resize((round(im.width * H / im.height), H), Image.Resampling.LANCZOS)
left = (scaled.width - W) // 2
scaled.crop((left, 0, left + W, H)).save(dst)
