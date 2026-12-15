#!/usr/bin/env python3
"""Draws the app icon: the red comic glove on a halftone burst. Needs pillow and numpy."""
import math
import os
import subprocess
import tempfile

from PIL import Image, ImageDraw

ASSETS = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets")
N = 2048


def star(cx, cy, points, outer, inner):
    out = []
    for i in range(points * 2):
        r = (outer if i % 2 == 0 else inner) * (1 + 0.09 * math.sin(i * 2.7))
        a = i / (points * 2) * 2 * math.pi
        out.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return out


art = Image.new("RGBA", (N, N), (58, 27, 130, 255))
d = ImageDraw.Draw(art)
for j in range(-2, 40):
    for i in range(-2, 40):
        x, y = i * 64 + (j % 2) * 32, j * 56
        r = 25 * max(0, (x + y) / (2 * N) - 0.15)
        d.ellipse((x - r, y - r, x + r, y + r), fill=(255, 31, 143, 255))
c = N // 2
for dx, fill in [(-34, (0, 229, 255)), (34, (255, 31, 143)), (0, (18, 14, 28))]:
    d.polygon(star(c + dx, c, 13, 880, 560), fill=fill)
d.polygon(star(c, c, 13, 815, 525), fill=(255, 225, 26))
hand = Image.open(os.path.join(ASSETS, "hand_comicred.png"))
box = hand.getbbox()
hand = hand.crop((box[0], box[1], box[2], box[1] + 760))
hand = hand.resize((int(hand.width * 2.0), int(hand.height * 2.0)), Image.LANCZOS).rotate(24, expand=True, resample=Image.BICUBIC)
art.alpha_composite(hand, (c - hand.width // 2 + 60, c - hand.height // 2 + 90))
mask = Image.new("L", (N, N), 0)
ImageDraw.Draw(mask).rounded_rectangle((200, 200, N - 200, N - 200), 370, fill=255)
art = art.resize((N - 400, N - 400), Image.LANCZOS)
icon = Image.new("RGBA", (N, N))
icon.paste(art, (200, 200))
icon.putalpha(mask)
with tempfile.TemporaryDirectory() as tmp:
    folder = os.path.join(tmp, "AppIcon.iconset")
    os.mkdir(folder)
    for size in (16, 32, 128, 256, 512):
        for k in (1, 2):
            name = f"icon_{size}x{size}{'@2x' if k == 2 else ''}.png"
            icon.resize((size * k, size * k), Image.LANCZOS).save(os.path.join(folder, name))
    subprocess.run(["iconutil", "-c", "icns", folder, "-o", os.path.join(ASSETS, "AppIcon.icns")], check=True)
icon.resize((512, 512), Image.LANCZOS).save(os.path.join(ASSETS, "icon.png"))
