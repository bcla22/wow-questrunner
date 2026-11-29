#!/usr/bin/env python3
"""Draws QuestRunner's textures (white shapes with a dark outline, tinted in game).

  Media/pin.png    32x32 filled circle, used for numbered stop pins
  Media/arrow.png  64x64 arrow pointing up, used by the built-in navigation arrow
  Media/ring.png   64x64 ring, used to mark the destination on the flight master's map
  Media/area.png   64x64 soft disc with a rim, used for objective areas on the world map

Standard library only. Run: python3 tools/make_textures.py
"""
import math
import pathlib
import struct
import zlib

MEDIA = pathlib.Path(__file__).resolve().parent.parent / "QuestRunner" / "Media"
SS = 4  # supersampling per axis


def write_png(path, size, pixel):
    rows = []
    for y in range(size):
        row = bytearray([0])
        for x in range(size):
            acc = [0.0, 0.0, 0.0, 0.0]
            for sy in range(SS):
                for sx in range(SS):
                    r, g, b, a = pixel((x + (sx + 0.5) / SS) / size, (y + (sy + 0.5) / SS) / size)
                    acc[0] += r * a; acc[1] += g * a; acc[2] += b * a; acc[3] += a
            n = SS * SS
            a = acc[3] / n
            if a > 0:
                r, g, b = acc[0] / acc[3], acc[1] / acc[3], acc[2] / acc[3]
            else:
                r = g = b = 0
            row += bytes(int(round(v * 255)) for v in (r, g, b, a))
        rows.append(bytes(row))

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(b"".join(rows), 9)) + chunk(b"IEND", b"")
    path.write_bytes(png)


WHITE = (1, 1, 1, 1)
DARK = (0.05, 0.05, 0.05, 1)
NONE = (0, 0, 0, 0)


def pin(u, v):
    d = math.hypot(u - 0.5, v - 0.5)
    if d <= 0.36:
        return WHITE
    if d <= 0.47:
        return DARK
    return NONE


def ring(u, v):
    d = math.hypot(u - 0.5, v - 0.5)
    if 0.36 <= d <= 0.44:
        return WHITE
    if 0.33 <= d <= 0.47:
        return DARK
    return NONE


def area(u, v):
    d = math.hypot(u - 0.5, v - 0.5)
    if d > 0.49:
        return NONE
    if d >= 0.44:
        return (1.0, 1.0, 1.0, 0.85)
    return (1.0, 1.0, 1.0, 0.22 + 0.18 * (d / 0.44) ** 2)


# Arrow polygon in unit coordinates (pointing up).
ARROW = [(0.5, 0.06), (0.88, 0.62), (0.62, 0.62), (0.62, 0.94), (0.38, 0.94), (0.38, 0.62), (0.12, 0.62)]


def inside(poly, x, y):
    c = False
    j = len(poly) - 1
    for i in range(len(poly)):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
            c = not c
        j = i
    return c


def seg_dist(px, py, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)))
    return math.hypot(px - (ax + t * dx), py - (ay + t * dy))


def arrow(u, v):
    edge = min(seg_dist(u, v, *ARROW[i], *ARROW[(i + 1) % len(ARROW)]) for i in range(len(ARROW)))
    if inside(ARROW, u, v):
        return DARK if edge < 0.045 else WHITE
    return DARK if edge < 0.045 else NONE


if __name__ == "__main__":
    MEDIA.mkdir(exist_ok=True)
    write_png(MEDIA / "pin.png", 32, pin)
    write_png(MEDIA / "arrow.png", 64, arrow)
    write_png(MEDIA / "ring.png", 64, ring)
    write_png(MEDIA / "area.png", 64, area)
    print("wrote", MEDIA / "pin.png", MEDIA / "arrow.png", MEDIA / "ring.png", MEDIA / "area.png")
