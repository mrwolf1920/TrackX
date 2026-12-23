#!/usr/bin/env python3
"""Generates a sleek dark frosted-glass TrackX launcher icon PNG using pure stdlib."""

import math
import struct
import zlib
from pathlib import Path


def _chunk(tag: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


def _in_round_rect(x: float, y: float, x0: float, y0: float, x1: float, y1: float, r: float) -> float:
    cx = min(max(x, x0 + r), x1 - r)
    cy = min(max(y, y0 + r), y1 - r)
    return math.hypot(x - cx, y - cy) - r


def export_icon_png(out_path: Path, size: int = 192) -> Path:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    raw = bytearray()
    outer_pad = size * 0.06
    outer_r = size * 0.22
    tp_x, tp_y = size * 0.19, size * 0.25
    tp_r = size * 0.08
    dot_x, dot_y, dot_r = size * 0.56, size * 0.45, size * 0.08

    for y in range(size):
        raw.append(0)  # filter type None
        for x in range(size):
            r, g, b, a = 5, 7, 13, 255
            d_outer = _in_round_rect(x, y, outer_pad, outer_pad, size - outer_pad, size - outer_pad, outer_r)
            if d_outer <= 0:
                t = y / size
                r = int(12 + 10 * t)
                g = int(19 + 14 * t)
                b = int(38 + 20 * t)
            if abs(d_outer) <= max(1.2, size * 0.015):
                r, g, b = 82, 196, 255

            d_tp = _in_round_rect(x, y, tp_x, tp_y, size - tp_x, size - tp_y, tp_r)
            if d_tp <= 0:
                r, g, b = 22, 36, 62
            if abs(d_tp) <= max(1.0, size * 0.014):
                r, g, b = 60, 229, 167

            d_dot = math.hypot(x - dot_x, y - dot_y)
            if d_dot <= dot_r * 2.1:
                glow = max(0.0, 1.0 - d_dot / (dot_r * 2.1)) * 0.45
                r = int(r * (1 - glow) + 82 * glow)
                g = int(g * (1 - glow) + 196 * glow)
                b = int(b * (1 - glow) + 255 * glow)
            if d_dot <= dot_r:
                r, g, b = 120, 220, 255

            raw.extend((r, g, b, a))

    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + _chunk(b"IHDR", ihdr) + _chunk(b"IDAT", zlib.compress(bytes(raw), 6)) + _chunk(b"IEND", b"")
    out_path.write_bytes(png)
    return out_path


if __name__ == "__main__":
    export_icon_png(Path(__file__).resolve().parent.parent / "assets" / "icon.png", 192)
