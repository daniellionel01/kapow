#!/usr/bin/env python3
"""Prints the plain glove as comic-book gloves: halftone shading, ink lines and off-register colour.

Needs pillow, numpy and scipy.
"""
import os

import numpy as np
from PIL import Image
from scipy import ndimage as nd

ASSETS = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets")
INK = (0x12, 0x0E, 0x1C)
CYAN = (0x00, 0xE5, 0xFF)
MAGENTA = (0xFF, 0x1F, 0x8F)

# name: base, highlight, shade (the halftone dots), cuff
HANDS = {
    "comicred": (0xF0233C, 0xFF7A6B, 0x4A1370, 0x19D3F3),
    "comicink": (0x221C33, 0x5B4B8A, 0xFF2D55, 0xFF2D55),
    "comicpunk": (0xFFF6FB, 0xFFFFFF, 0xFF4FA3, 0x27D9E8),
    "comicglitch": (0x7A3BFF, 0xC08BFF, 0x12E0D0, 0xFFB319),
    "comicnoir": (0x17171B, 0x4A4A52, 0xF4F1E8, 0xF4F1E8),
}
# Dark gloves get a white edge and creases, so they stand out on a dark screen.
DARK = {"comicink", "comicnoir"}


def rgb(v):
    return np.array([(v >> 16) & 255, (v >> 8) & 255, v & 255], float)


def dots(shape, amount, pitch, degrees):
    """A mask of halftone dots that grow with `amount` (0 to 1)."""
    h, w = shape
    y, x = np.mgrid[0:h, 0:w].astype(float)
    a = np.radians(degrees)
    u = (x * np.cos(a) + y * np.sin(a)) / pitch
    v = (-x * np.sin(a) + y * np.cos(a)) / pitch
    d = np.hypot(u - np.round(u), v - np.round(v))
    return np.clip((np.sqrt(np.clip(amount, 0, 1)) * 0.74 - d) * pitch / 1.5 + 0.5, 0, 1)


def over(canvas, colour, mask):
    """Paints `colour` through `mask` onto a straight-alpha RGBA canvas."""
    a = mask[..., None]
    out_a = a + canvas[..., 3:] * (1 - a)
    rgb_out = (np.asarray(colour, float) * a + canvas[..., :3] * canvas[..., 3:] * (1 - a)) / np.maximum(out_a, 1e-6)
    return np.concatenate([rgb_out, out_a], axis=2)


def smooth(mask, sigma=1.2):
    return np.clip((nd.gaussian_filter(mask.astype(float), sigma) - 0.5) * 2 + 0.5, 0, 1)


def grow(mask, px):
    return nd.distance_transform_edt(~mask) <= px


def main():
    src = np.asarray(Image.open(os.path.join(ASSETS, "hand_glove.png")).convert("RGBA")).astype(float)
    solid = src[..., 3] > 128
    h, w = solid.shape
    rows = solid.sum(1)
    top = int(np.argmax(rows > 0))
    widest = rows[top:top + int(0.45 * h)].max()
    fist = next(y for y in range(top, h) if rows[y] > 0.6 * widest)
    wrist = next(y for y in range(fist, h) if rows[y] < 0.35 * widest)
    hand = solid.copy()
    hand[wrist:] = False
    rod = solid & ~hand

    lum = src[..., :3].mean(2)
    lo, hi = np.percentile(lum[hand], [3, 97])
    lum = np.clip((lum - lo) / (hi - lo), 0, 1)
    lum[~hand] = 0.5
    ys, xs = np.nonzero(hand)
    y, x = np.mgrid[0:h, 0:w]
    across = np.clip((x - xs.min()) / (xs.max() - xs.min()), 0, 1)
    down = np.clip((y - top) / (wrist - top), 0, 1)
    # Round the shape off: the edge away from the light is the darkest.
    inside = nd.distance_transform_edt(hand)
    rim = np.clip(1 - inside / 70, 0, 1) * np.clip((across - 0.25) * 1.6, 0, 1)
    tone = nd.gaussian_filter(lum, 5)
    shade = np.clip(0.75 * (1 - tone) + 0.35 * across * down + 0.45 * rim - 0.12, 0, 1)

    # Creases between the fingers and around the cuff, found where the art dips darker than its surroundings.
    dip = nd.gaussian_filter(lum, 14) - nd.gaussian_filter(lum, 3)
    knuckles = (across > 0.45) & (y < fist + (wrist - fist) * 0.45)
    crease = ((dip > 0.085) | (dip > 0.035) & knuckles) & (inside > 8)
    labels, n = nd.label(crease)
    sizes = nd.sum(crease, labels, range(1, n + 1))
    crease = np.isin(labels, 1 + np.nonzero(sizes > 220)[0])
    crease = smooth(grow(crease, 3), 2)

    # The cuff starts at the narrowest row in the lower part of the glove.
    span = range(fist + (wrist - fist) // 2, wrist - 20)
    cuff_y = min(span, key=lambda r: hand[r].sum())
    cuff = hand & (y > cuff_y)

    outline = grow(hand, 11)
    for name, (base, light, dot, cuff_colour) in HANDS.items():
        c = np.zeros((h, w, 4))
        sticker = grow(hand, 19)
        # Noir is a black and white print, so its misprint is grey.
        left, right = ((150, 150, 155), (95, 95, 100)) if name == "comicnoir" else (CYAN, MAGENTA)
        c = over(c, right, smooth(np.roll(outline, 22, 1)))
        c = over(c, left, smooth(np.roll(outline, -22, 1)))
        c = over(c, (255, 255, 255), smooth(sticker)) if name in DARK else c
        c = over(c, INK, smooth(outline))
        m = smooth(hand)
        c = over(c, rgb(base), m)
        c = over(c, rgb(light), m * smooth((shade < 0.10) & (inside > 16), 3))
        c = over(c, rgb(cuff_colour), smooth(cuff))
        c = over(c, rgb(dot), m * dots((h, w), np.clip(shade * 1.35 - 0.12, 0, 0.85), 23, 28) * ~cuff)
        c = over(c, INK, smooth(cuff) * dots((h, w), np.clip(across * 1.1 - 0.35, 0, 0.6), 23, 28))
        c = over(c, (255, 255, 255) if name in DARK else INK, crease * m)
        # A clean comic glint down the finger.
        gx = xs[ys == top + 60].min() + 26
        glint = (np.abs(x - gx - 4) < 7) & (y > top + 60) & (y < top + 210) | (np.abs(x - gx - 4) < 7) & (y > top + 235) & (y < top + 262)
        c = over(c, (255, 255, 255), smooth(grow(glint, 3), 2) * m)
        # The stick stretches with the reach, so it only has stripes along its length.
        r = smooth(rod)
        r[:wrist] = 0
        stick = np.zeros((h, w, 4))
        rx = np.nonzero(rod[wrist + h // 20])[0]
        a, b = rx.min(), rx.max()
        column = (x >= a - 8) & (x <= b + 8) & (y >= wrist - 4)
        stick = over(stick, INK, column.astype(float))
        stick = over(stick, rgb(cuff_colour), ((x >= a) & (x <= a + (b - a) * 0.62) & column).astype(float))
        stick = over(stick, (255, 255, 255), ((x >= a + 5) & (x <= a + 11) & column).astype(float))
        sa, ca = stick[..., 3:], c[..., 3:]
        oa = ca + sa * (1 - ca)
        c = np.concatenate([(c[..., :3] * ca + stick[..., :3] * sa * (1 - ca)) / np.maximum(oa, 1e-6), oa], 2)
        c[..., 3] *= 255
        Image.fromarray(np.clip(c, 0, 255).astype(np.uint8)).quantize(256, method=Image.Quantize.FASTOCTREE).convert("RGBA") \
            .save(os.path.join(ASSETS, f"hand_{name}.png"), optimize=True)
        print(name, "wrist", wrist, "cuff", cuff_y)
    watercolor(hand, rod, inside, shade, crease, cuff, wrist)


def watercolor(hand, rod, inside, shade, crease, cuff, wrist):
    """The glove as a loose watercolor: washes that bleed into each other and dry darker at the edges."""
    h, w = hand.shape
    rng = np.random.default_rng(7)

    def blotches(sigma):
        n = nd.gaussian_filter(rng.standard_normal((h, w)), sigma)
        return (n - n.min()) / (n.max() - n.min())

    y, x = np.mgrid[0:h, 0:w].astype(float)
    # Ragged edges: the outline is pushed around by slow noise.
    push = (blotches(14) - 0.5) * 26
    shape = np.clip((nd.map_coordinates(nd.gaussian_filter(hand.astype(float), 3), [y + push, x + push], order=1) - 0.5) * 3 + 0.5, 0, 1)
    big, small = blotches(60), blotches(9)
    mix = np.clip(big * 1.5 - 0.3 + shade * 0.35, 0, 1)[..., None]
    wash = np.array([0xFF, 0x8F, 0xC4], float) * (1 - mix) + np.array([0x5A, 0xA9, 0xF2], float) * mix
    warm = nd.gaussian_filter(cuff.astype(float), 16)[..., None]
    wash = wash * (1 - warm) + np.array([0xFF, 0xC2, 0x66], float) * warm
    edge = np.exp(-np.clip(inside, 0, None) / 9)
    dark = 0.42 * edge + 0.26 * shade + 0.5 * nd.gaussian_filter(crease, 3) + 0.16 * (small - 0.5)
    # Pigment pools into a deeper version of its own colour, not black.
    wash = 255 * (wash / 255) ** (1 + 3.4 * np.clip(dark, 0, 0.8))[..., None] * (1 - 0.18 * np.clip(dark, 0, 0.8))[..., None] + 255 * np.clip(0.3 - shade, 0, 0.3)[..., None] * (1 - edge[..., None])
    out = np.zeros((h, w, 4))
    # A paper-white rim keeps it readable on any background.
    out = over(out, (255, 252, 245), smooth(grow(shape > 0.5, 9), 2))
    out = over(out, np.clip(wash, 0, 255), shape)
    rx = np.nonzero(rod[wrist + h // 20])[0]
    a, b = rx.min(), rx.max()
    across = np.clip((x - a) / (b - a), 0, 1)[..., None]
    stick = np.array([0x9C, 0x6B, 0x4A], float) * (1 - across) + np.array([0x5E, 0x3B, 0x2C], float) * across
    column = ((x >= a) & (x <= b) & (y >= wrist - 4)).astype(float)
    under = np.concatenate([stick, column[..., None]], 2)
    oa, ua = out[..., 3:], under[..., 3:]
    alpha = oa + ua * (1 - oa)
    out = np.concatenate([(out[..., :3] * oa + under[..., :3] * ua * (1 - oa)) / np.maximum(alpha, 1e-6), alpha * 255], 2)
    Image.fromarray(np.clip(out, 0, 255).astype(np.uint8)).save(os.path.join(ASSETS, "hand_comicwater.png"), optimize=True)
    print("comicwater")


if __name__ == "__main__":
    main()
