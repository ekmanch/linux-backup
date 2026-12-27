#!/usr/bin/env python3
"""Prove what an edit changed, and make before/after images.

  diff_report.py ORIG RESULT [--mask MASK.png] [--out-prefix PREFIX] [--zoom 3] [--pad 30]

Prints how many pixels changed, how many of those lie outside MASK, and how strongly
(> 2, > 8 and > 24 out of 255). Writes PREFIX_diff.png (green = changed inside the mask,
yellow = tiny change outside, red = visible change outside, blue = mask pixels left unchanged,
which usually means part of the object is still there) and PREFIX_zoom.png (before | after).
"""
import argparse

import numpy as np
from PIL import Image, ImageDraw

ap = argparse.ArgumentParser()
ap.add_argument("orig")
ap.add_argument("result")
ap.add_argument("--mask")
ap.add_argument("--out-prefix", default="report")
ap.add_argument("--zoom", type=int, default=3)
ap.add_argument("--pad", type=int, default=30)
a = ap.parse_args()

oi, ri = Image.open(a.orig).convert("RGB"), Image.open(a.result).convert("RGB")
if oi.size != ri.size:
    raise SystemExit(f"size differs: {oi.size} vs {ri.size}")
O, R = np.asarray(oi).astype(int), np.asarray(ri).astype(int)
d = np.abs(O - R).max(2)
ch = d > 0
total = ch.size
print(f"changed: {int(ch.sum())} px ({100 * ch.sum() / total:.3f}% of {total})")
if not ch.any():
    raise SystemExit("images are identical")
ys, xs = np.nonzero(ch)
print(f"changed area bbox: x {xs.min()}-{xs.max()}, y {ys.min()}-{ys.max()}")
m = np.zeros(ch.shape, bool)
if a.mask:
    m = np.asarray(Image.open(a.mask).convert("L")) > 0
    out = ch & ~m
    print(f"mask: {int(m.sum())} px; changed inside: {int((ch & m).sum())}; mask px unchanged: {int((m & ~ch).sum())}")
    print(f"changed OUTSIDE mask: {int(out.sum())} px"
          f" (>2: {int((d[~m] > 2).sum())}, >8: {int((d[~m] > 8).sum())}, >24: {int((d[~m] > 24).sum())})")

H, W = ch.shape
area = ch | m
ys, xs = np.nonzero(area)
box = (max(xs.min() - a.pad, 0), max(ys.min() - a.pad, 0), min(xs.max() + a.pad, W), min(ys.max() + a.pad, H))
s = a.zoom
size = ((box[2] - box[0]) * s, (box[3] - box[1]) * s)

g = np.asarray(oi.convert("L")).astype(float)
v = np.stack([g * 0.45] * 3, -1)
if a.mask:
    v[m & ~ch] = [60, 60, 200]
    v[ch & m] = [40, 200, 40]
    v[ch & ~m & (d <= 8)] = [255, 200, 0]
    v[ch & ~m & (d > 8)] = [255, 40, 40]
else:
    v[ch & (d <= 8)] = [255, 200, 0]
    v[ch & (d > 8)] = [255, 40, 40]
Image.fromarray(v.astype(np.uint8)).crop(box).resize(size, Image.NEAREST).save(f"{a.out_prefix}_diff.png")

tiles = [x.crop(box).resize(size, Image.LANCZOS) for x in (oi, ri)]
img = Image.new("RGB", (size[0] * 2 + 16, size[1] + 30), (30, 30, 30))
dr = ImageDraw.Draw(img)
for i, (t, label) in enumerate(zip(tiles, ["Before", "After"])):
    img.paste(t, (i * (size[0] + 16), 30))
    dr.text((i * (size[0] + 16) + 8, 8), f"{label} ({s}x zoom)", fill="white")
img.save(f"{a.out_prefix}_zoom.png")
print(f"wrote {a.out_prefix}_diff.png and {a.out_prefix}_zoom.png")
