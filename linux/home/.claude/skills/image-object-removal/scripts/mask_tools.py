#!/usr/bin/env python3
"""Mask helpers for removing an object from an image.

  grid    IMG x0 y0 x1 y1 SCALE OUT        zoomed crop with a coordinate grid (labels every 50 px)
  build   IMG SPEC.json OUT_MASK [OVERLAY]  rasterise a mask from shapes, write an outline overlay
  polygon MASK OUT.json                     trace each mask component to a polygon (PhotoCraft select.lasso)
  split   MASK OUT_A OUT_B --above x,y;x,y;...   split a mask by a polyline (part above it -> A)

SPEC.json:
{
  "polygons":  [[[x,y], ...], ...],
  "ellipses":  [[cx, cy, rx, ry], ...],
  "lines":     [{"points": [[x,y], ...], "width": 5}, ...],
  "dilate": 3,                      # grow the shapes by N px (covers anti-aliased edges)
  "dark_lines": [{"points": [[x,y],...], "width": 9, "threshold": 8, "grow": 2}]
                                    # thin dark strokes (cables, wires): keep only pixels darker than
                                    # their 9x9 median inside a corridor along the points
}
"""
import json
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter


def grid(img, x0, y0, x1, y1, s, out):
    x0, y0, x1, y1, s = map(int, (x0, y0, x1, y1, s))
    im = Image.open(img).convert("RGB").crop((x0, y0, x1, y1))
    im = im.resize(((x1 - x0) * s, (y1 - y0) * s), Image.NEAREST)
    d = ImageDraw.Draw(im)
    for x in range(x0 - x0 % 10 + 10, x1, 10):
        major = x % 50 == 0
        d.line([((x - x0) * s, 0), ((x - x0) * s, im.height)], fill=(255, 255, 0) if major else (0, 200, 200))
        if major:
            d.text(((x - x0) * s + 2, 2), str(x), fill=(255, 255, 0))
    for y in range(y0 - y0 % 10 + 10, y1, 10):
        major = y % 50 == 0
        d.line([(0, (y - y0) * s), (im.width, (y - y0) * s)], fill=(255, 255, 0) if major else (0, 200, 200))
        if major:
            d.text((2, (y - y0) * s + 2), str(y), fill=(255, 255, 0))
    im.save(out)


def grow(mask, px):
    if px <= 0:
        return mask
    return np.asarray(Image.fromarray((mask * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(2 * px + 1))) > 0


def build(img, spec_path, out, overlay=None):
    im = Image.open(img).convert("RGB")
    W, H = im.size
    spec = json.load(open(spec_path))
    m = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(m)
    for p in spec.get("polygons", []):
        d.polygon([tuple(q) for q in p], fill=255)
    for cx, cy, rx, ry in spec.get("ellipses", []):
        d.ellipse((cx - rx, cy - ry, cx + rx, cy + ry), fill=255)
    for ln in spec.get("lines", []):
        d.line([tuple(q) for q in ln["points"]], fill=255, width=int(ln.get("width", 5)))
    mask = grow(np.asarray(m) > 0, int(spec.get("dilate", 0)))
    if spec.get("dark_lines"):
        L = np.asarray(im.convert("L")).astype(float)
        med = np.asarray(im.convert("L").filter(ImageFilter.MedianFilter(9))).astype(float)
        for dl in spec["dark_lines"]:
            c = Image.new("L", (W, H), 0)
            ImageDraw.Draw(c).line([tuple(q) for q in dl["points"]], fill=255, width=int(dl.get("width", 9)))
            corridor = np.asarray(c) > 0
            dark = (med - L > float(dl.get("threshold", 8))) & corridor
            mask |= grow(dark, int(dl.get("grow", 2))) & corridor
    Image.fromarray((mask * 255).astype(np.uint8)).save(out)
    print(f"mask pixels: {int(mask.sum())} ({100 * mask.mean():.2f}% of image)")
    if overlay:
        edge = grow(mask, 1) & ~mask
        ov = np.asarray(im).copy()
        ov[edge] = [0, 255, 0]
        ys, xs = np.nonzero(mask)
        pad = 20
        box = (max(xs.min() - pad, 0), max(ys.min() - pad, 0), min(xs.max() + pad, W), min(ys.max() + pad, H))
        c = Image.fromarray(ov).crop(box)
        c.resize((c.width * 3, c.height * 3), Image.NEAREST).save(overlay)


def components(M):
    H, W = M.shape
    lab = np.zeros(M.shape, int)
    n = 0
    for y, x in zip(*np.nonzero(M)):
        if lab[y, x]:
            continue
        n += 1
        st = [(y, x)]
        lab[y, x] = n
        while st:
            cy, cx = st.pop()
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    ny, nx = cy + dy, cx + dx
                    if 0 <= ny < H and 0 <= nx < W and M[ny, nx] and not lab[ny, nx]:
                        lab[ny, nx] = n
                        st.append((ny, nx))
    return lab, n


def trace(C):
    H, W = C.shape
    ys, xs = np.nonzero(C)
    i = np.lexsort((xs, ys))[0]
    start = (ys[i], xs[i])
    dirs = [(0, 1), (1, 1), (1, 0), (1, -1), (0, -1), (-1, -1), (-1, 0), (-1, 1)]
    pts, cur, d = [start], start, 6
    while True:
        for k in range(8):
            nd = (d + 6 + k) % 8
            ny, nx = cur[0] + dirs[nd][0], cur[1] + dirs[nd][1]
            if 0 <= ny < H and 0 <= nx < W and C[ny, nx]:
                cur, d = (ny, nx), nd
                break
        if cur == start or len(pts) > 200000:
            break
        pts.append(cur)
    return [[int(x) + 0.5, int(y) + 0.5] for y, x in pts]


def polygon(mask_path, out):
    # grow 1 px so the traced outline (through pixel centres) still covers every mask pixel
    M = grow(np.asarray(Image.open(mask_path).convert("L")) > 0, 1)
    lab, n = components(M)
    polys = [trace(lab == k)[::2] for k in range(1, n + 1)]
    json.dump(polys, open(out, "w"))
    print(f"{n} polygon(s), points: {[len(p) for p in polys]}")


def split(mask_path, out_a, out_b, above):
    M = np.asarray(Image.open(mask_path).convert("L")) > 0
    H, W = M.shape
    pts = [tuple(map(float, p.split(","))) for p in above.split(";")]
    poly = [(pts[0][0], 0)] + pts + [(pts[-1][0], 0)]
    a = Image.new("L", (W, H), 0)
    ImageDraw.Draw(a).polygon(poly, fill=255)
    A = M & (np.asarray(a) > 0)
    Image.fromarray((A * 255).astype(np.uint8)).save(out_a)
    Image.fromarray(((M & ~A) * 255).astype(np.uint8)).save(out_b)
    print(f"A: {int(A.sum())} px, B: {int((M & ~A).sum())} px")


if __name__ == "__main__":
    cmd, args = sys.argv[1], sys.argv[2:]
    if cmd == "grid":
        grid(*args)
    elif cmd == "build":
        build(*args)
    elif cmd == "polygon":
        polygon(*args)
    elif cmd == "split":
        split(args[0], args[1], args[2], args[args.index("--above") + 1])
    else:
        sys.exit(__doc__)
