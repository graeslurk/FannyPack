#!/usr/bin/env python3
"""Generates Fanny Pack's button textures (white shapes, tinted in-game).

    mask-round.tga, mask-rounded.tga   64x64 masks that cut the icons, the
                                       cooldown sweep and the button's border
                                       to shape
    glow-square.tga, glow-rounded.tga,
    glow-round.tga                     128x128 soft glows around a button of
                                       each shape; the button covers the
                                       middle 64x64
    icon-look.tga, icon-clock.tga,
    icon-check.tga                     32x32 checkmark, for bought items at the auction house
    pointer.tga                        32x32 triangle pointing down, for
                                       the tour's speech bubble
    icon-items.tga, icon-plus.tga,
    icon-bag.tga                       32x32 sidebar icons for the Look, Reminders,
                                       Items, Custom and Restock pages, in the style of
                                       Pocket Goblin's (icon-list, icon-sort
                                       and icon-profile come from there)

Shapes are drawn as signed distance fields with 1px anti-aliasing and saved
as 32-bit TGA, which WoW loads directly. The other textures in Media come
from Soul Warden and Pocket Goblin, and the logo from tools/make_emblem.js.
Run from anywhere:

    python3 tools/make_media.py
"""

import math
import os
import struct

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Media")

ROUNDED_RADIUS = 0.22  # corner radius of the rounded shape, as a fraction of its width
GLOW_SPREAD = 12  # how far the glow reaches, in pixels of the 64px button


def box(px, py, half, radius):
    """Distance to a centred rounded box (negative inside)."""
    qx = abs(px) - half + radius
    qy = abs(py) - half + radius
    outside = math.hypot(max(qx, 0), max(qy, 0))
    return outside + min(max(qx, qy), 0) - radius


SHAPES = {
    "square": lambda x, y, half: box(x, y, half, 0),
    "rounded": lambda x, y, half: box(x, y, half, half * 2 * ROUNDED_RADIUS),
    "round": lambda x, y, half: math.hypot(x, y) - half,
}


def save(name, size, alpha):
    """Writes a white texture whose alpha comes from alpha(x, y), with x and
    y measured from the centre in pixels."""
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 0x28)
    pixels = bytearray()
    for row in range(size):
        for column in range(size):
            x, y = column + 0.5 - size / 2, row + 0.5 - size / 2
            a = max(0.0, min(1.0, alpha(x, y)))
            pixels += bytes((255, 255, 255, round(a * 255)))
    with open(os.path.join(OUT, name + ".tga"), "wb") as f:
        f.write(header + pixels)


def ring(x, y, cx, cy, r, width):
    return abs(math.hypot(x - cx, y - cy) - r) - width / 2


def capsule(x, y, ax, ay, bx, by, r):
    pax, pay, bax, bay = x - ax, y - ay, bx - ax, by - ay
    h = max(0, min(1, (pax * bax + pay * bay) / (bax * bax + bay * bay)))
    return math.hypot(pax - bax * h, pay - bay * h) - r


def eye(x, y):
    """An eye: an almond outline (two overlapping circles) and a pupil."""
    almond = max(math.hypot(x, y - 9) - 14.5, math.hypot(x, y + 9) - 14.5)
    outline = abs(almond) - 1.25
    pupil = math.hypot(x, y) - 4
    return min(outline, pupil)


def clock(x, y):
    """A clock face with its hands at ten past twelve."""
    face = ring(x, y, 0, 0, 11, 2.5)
    hour = capsule(x, y, 0, 0, 0, -6.5, 1.25)
    minute = capsule(x, y, 0, 0, 5.5, 0, 1.25)
    return min(face, hour, minute)


def rect(x, y, cx, cy, half_width, half_height, radius):
    """Distance to a rounded rectangle centred on (cx, cy) (negative inside)."""
    qx = abs(x - cx) - half_width + radius
    qy = abs(y - cy) - half_height + radius
    return math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - radius


def flask(x, y):
    """A round potion flask with a neck and a liquid line (y grows downward)."""
    body = math.hypot(x, y - 4) - 8.5
    outline = abs(body) - 1.25
    # Open the top of the body where the neck joins it.
    opening = max(abs(x) - 2, y + 2)
    outline = max(outline, -opening)
    neck = abs(rect(x, y, 0, -8, 3.25, 4.5, 1)) - 1.25
    neck = max(neck, y + 4.5)  # only above the body: the neck stays open into it
    liquid = capsule(x, y, -5.5, 6, 5.5, 6, 1.25)
    return min(outline, neck, liquid)


def plus(x, y):
    """A rounded square outline with a plus inside: a button you add."""
    frame = abs(rect(x, y, 0, 0, 12, 12, 4)) - 1.25
    across = capsule(x, y, -5.5, 0, 5.5, 0, 1.25)
    down = capsule(x, y, 0, -5.5, 0, 5.5, 1.25)
    return min(frame, across, down)


def bag(x, y):
    """A shopping bag: a rounded outline with its handle hanging inside."""
    body = abs(rect(x, y, 0, 2.5, 11, 10, 3)) - 1.25
    # An arch that rises over the top edge, its ends inside the bag.
    arch = max(ring(x, y, 0, -7.5, 5, 2.5), y + 7.5)
    ends = min(capsule(x, y, -5, -7.5, -5, -2.5, 1.25), capsule(x, y, 5, -7.5, 5, -2.5, 1.25))
    return min(body, arch, ends)


def check(x, y):
    """A checkmark."""
    return min(capsule(x, y, -9, 1, -3, 7.5, 2), capsule(x, y, -3, 7.5, 9.5, -7, 2))


def half_plane(x, y, ax, ay, bx, by):
    """Signed distance to the line through a and b; negative on its left
    (seen walking from a to b)."""
    dx, dy = bx - ax, by - ay
    length = math.hypot(dx, dy)
    return ((x - ax) * dy - (y - ay) * dx) / length


def pointer(x, y):
    """A triangle pointing down, its flat side along the top edge (y grows
    downward), so it joins the bubble above it."""
    top = -16 - y  # the flat side: the texture's top edge
    left = half_plane(x, y, 0, 6, -14, -16)
    right = half_plane(x, y, 14, -16, 0, 6)
    return max(top, left, right)


def main():
    for shape in ("rounded", "round"):
        distance = SHAPES[shape]
        save("mask-" + shape, 64, lambda x, y, d=distance: 0.5 - d(x, y, 32))

    for shape, distance in SHAPES.items():
        def glow(x, y, d=distance):
            outside = max(0.0, d(x, y, 32))
            return math.exp(-((outside / GLOW_SPREAD) ** 2))
        save("glow-" + shape, 128, glow)

    for name, shape in (("icon-look", eye), ("icon-clock", clock), ("icon-items", flask), ("icon-plus", plus),
                        ("icon-bag", bag), ("icon-check", check)):
        save(name, 32, lambda x, y, d=shape: 0.5 - d(x, y))
    save("pointer", 32, lambda x, y: 0.5 - pointer(x, y))


if __name__ == "__main__":
    main()
