#!/usr/bin/env python3
"""Classify a CI screenshot PNG.

Prints:  <class> <WxH> <bytes>
  black  — solid (or near-solid) black framebuffer; inner display while folded
  empty  — almost no UI (e.g. status bar only on a white/black field)
  ok     — real app UI
  missing / not-png — unusable

Exit: 0 = black or missing, 1 = empty, 2 = ok.
A sparse monochrome screen (white list + empty-detail) is "ok": those compress
well and have few mid-tones, so a mid-tone ratio must not be used as the test.
"""
from __future__ import annotations

import os
import struct
import sys
import zlib


def _paeth(a, b, c):
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def decode_png(path):
    with open(path, "rb") as f:
        if f.read(8) != b"\x89PNG\r\n\x1a\n":
            return None
        idat = b""
        w = h = bit = ctype = 0
        while True:
            hdr = f.read(8)
            if len(hdr) < 8:
                break
            n, t = struct.unpack(">I4s", hdr)
            d = f.read(n)
            f.read(4)
            if t == b"IHDR":
                w, h, bit, ctype = struct.unpack(">IIBB", d[:10])
            elif t == b"IDAT":
                idat += d
            elif t == b"IEND":
                break
    if w == 0 or not idat:
        return None
    if bit != 8 or ctype not in (2, 6):
        # Unexpected format: fall back to size-only classification later.
        return ("raw", w, h, zlib.decompress(idat))
    bpp = 3 if ctype == 2 else 4
    raw = zlib.decompress(idat)
    stride = w * bpp
    prev = bytearray(stride)
    out = bytearray()
    i = 0
    for _row in range(h):
        if i >= len(raw):
            break
        filt = raw[i]
        i += 1
        row = bytearray(raw[i : i + stride])
        i += stride
        if filt == 1:  # Sub
            for x in range(stride):
                left = row[x - bpp] if x >= bpp else 0
                row[x] = (row[x] + left) & 255
        elif filt == 2:  # Up
            for x in range(stride):
                row[x] = (row[x] + prev[x]) & 255
        elif filt == 3:  # Average
            for x in range(stride):
                left = row[x - bpp] if x >= bpp else 0
                row[x] = (row[x] + ((left + prev[x]) // 2)) & 255
        elif filt == 4:  # Paeth
            for x in range(stride):
                left = row[x - bpp] if x >= bpp else 0
                up_left = prev[x - bpp] if x >= bpp else 0
                row[x] = (row[x] + _paeth(left, prev[x], up_left)) & 255
        elif filt != 0:
            pass
        out.extend(row)
        prev = row
    return ("rgba", w, h, bpp, bytes(out))


def classify(path):
    if not os.path.isfile(path) or os.path.getsize(path) < 200:
        return "missing", "?", os.path.getsize(path) if os.path.isfile(path) else 0
    size = os.path.getsize(path)
    decoded = decode_png(path)
    if decoded is None:
        return "missing", "?", size
    kind = decoded[0]
    if kind == "rgba":
        _, w, h, bpp, pix = decoded
        n = w * h
        if n == 0:
            return "missing", f"{w}x{h}", size
        # Mean luminance (BT.601) from the first three channels.
        total = 0
        # Sample every pixel; 2007x2853 * 4 is ~23MB, fine.
        for i in range(0, len(pix), bpp):
            r, g, b = pix[i], pix[i + 1], pix[i + 2]
            total += 0.299 * r + 0.587 * g + 0.114 * b
        mean = total / n
        # Unique 4-bit-quantized colors — a status-bar-only frame has very few.
        uniq = set()
        step = bpp * max(1, n // 20000)  # subsample for speed, still representative
        for i in range(0, len(pix) - bpp + 1, step):
            uniq.add((pix[i] >> 4, pix[i + 1] >> 4, pix[i + 2] >> 4))
        dims = f"{w}x{h}"
        if mean < 5:
            return "black", dims, size
        # Status-bar-only (white or near-white field, ~109 KB in practice) vs a
        # sparse but real UI (empty-detail pane is ~145–152 KB with gray text).
        if size < 125000 and len(uniq) < 20 and mean > 200:
            return "empty", dims, size
        return "ok", dims, size
    # Unexpected PNG type: use compressed size only.
    _, w, h, _raw = decoded
    dims = f"{w}x{h}"
    if size < 110000:
        return "black", dims, size
    return "ok", dims, size


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else ""
    klass, dims, size = classify(path)
    print(f"{klass} {dims} {size}B")
    sys.exit({"black": 0, "missing": 0, "empty": 1, "ok": 2}.get(klass, 0))


if __name__ == "__main__":
    main()
