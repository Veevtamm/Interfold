#!/usr/bin/env python3
"""Interfold DMG background: #eaeaea + subtle → between icon slots."""

from __future__ import annotations

import struct
import sys
import zlib
from pathlib import Path

# Window points × 2 (Retina). Icon slots match make-dmg.sh positions.
WIDTH = 1320
HEIGHT = 840
BG = (0xEA, 0xEA, 0xEA, 0xFF)
ARROW = (0x1A, 0x1A, 0x1A, 0x33)  # #1a1a1a @ ~20%


def _png_chunk(tag: bytes, data: bytes) -> bytes:
    return (
        struct.pack(">I", len(data))
        + tag
        + data
        + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    )


def write_png(path: Path, pixels: bytearray, width: int, height: int) -> None:
    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)
        raw.extend(pixels[y * stride : (y + 1) * stride])

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    png = (
        b"\x89PNG\r\n\x1a\n"
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"IDAT", zlib.compress(bytes(raw), 9))
        + _png_chunk(b"IEND", b"")
    )
    path.write_bytes(png)


def blend(dst: bytearray, i: int, src: tuple[int, int, int, int]) -> None:
    sr, sg, sb, sa = src
    if sa == 0:
        return
    if sa == 255:
        dst[i : i + 4] = bytes((sr, sg, sb, 255))
        return
    inv = 255 - sa
    dst[i] = (sr * sa + dst[i] * inv) // 255
    dst[i + 1] = (sg * sa + dst[i + 1] * inv) // 255
    dst[i + 2] = (sb * sa + dst[i + 2] * inv) // 255
    dst[i + 3] = 255


def fill_rect(
    pixels: bytearray,
    x0: int,
    y0: int,
    x1: int,
    y1: int,
    color: tuple[int, int, int, int],
) -> None:
    x0, x1 = max(0, x0), min(WIDTH, x1)
    y0, y1 = max(0, y0), min(HEIGHT, y1)
    for y in range(y0, y1):
        row = y * WIDTH * 4
        for x in range(x0, x1):
            blend(pixels, row + x * 4, color)


def draw_arrow(pixels: bytearray) -> None:
    # Center between app (360, 400) and Applications (960, 400) in 2× space.
    cx, cy = 660, 400
    # Shaft
    fill_rect(pixels, cx - 48, cy - 5, cx + 28, cy + 5, ARROW)
    # Head (chevron)
    for t in range(36):
        # upper leg
        fill_rect(
            pixels,
            cx + 20 + t,
            cy - 28 + t,
            cx + 28 + t,
            cy - 20 + t,
            ARROW,
        )
        # lower leg
        fill_rect(
            pixels,
            cx + 20 + t,
            cy + 20 - t,
            cx + 28 + t,
            cy + 28 - t,
            ARROW,
        )


def main() -> int:
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("background.png")
    out.parent.mkdir(parents=True, exist_ok=True)

    pixels = bytearray(WIDTH * HEIGHT * 4)
    for i in range(0, len(pixels), 4):
        pixels[i : i + 4] = bytes(BG)

    draw_arrow(pixels)
    write_png(out, pixels, WIDTH, HEIGHT)
    print(f"✓ {out} ({WIDTH}×{HEIGHT})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
