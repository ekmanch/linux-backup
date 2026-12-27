#!/usr/bin/env python3
"""Small retouches after the main fill.

  cleanup.py specks IN OUT --zone ZONE.png [--dark 10] [--light 25]
        replace isolated pixels darker (or lighter) than their 9x9 median, only inside ZONE
        (leftover cable bits, stray dots carried over from a reference)
  cleanup.py spot IN OUT x0,y0,x1,y1
        repaint a small box by interpolating its border (a 2x3 px speck in hair, say)
  cleanup.py find IN --zone ZONE.png [--thresh 25]
        list pixels that stand out from their surroundings inside ZONE, to locate specks
  cleanup.py seam IN MASK OUT [--falloff 10]
        remove a visible ring at the edge of MASK: spread the colour step between the pixels just
        inside and just outside it inward over FALLOFF px (pixels outside MASK stay as they are).
        MASK must be the edge of the area that was filled: after blend_reference with --expand, pass
        the expanded area, or skip this step (the feather already hides the edge).
"""
import argparse

import numpy as np
from PIL import Image, ImageFilter


def load(p):
    return np.asarray(Image.open(p).convert("RGB")).astype(float)


def zone_mask(p, grow=0):
    z = Image.open(p).convert("L")
    if grow:
        z = z.filter(ImageFilter.MaxFilter(2 * grow + 1))
    return np.asarray(z) > 0


def specks(a):
    im = Image.open(a.inp).convert("RGB")
    r = np.asarray(im).astype(float)
    Z = zone_mask(a.zone)
    L = np.asarray(im.convert("L")).astype(float)
    med_im = im.filter(ImageFilter.MedianFilter(9))
    med = np.asarray(med_im).astype(float)
    Lm = np.asarray(med_im.convert("L")).astype(float)
    s = np.zeros(Z.shape, bool)
    if a.dark is not None:
        s |= (Lm - L) > a.dark
    if a.light is not None:
        s |= (L - Lm) > a.light
    s = np.asarray(Image.fromarray((s * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(3))) > 0
    s &= Z
    r[s] = med[s]
    Image.fromarray(r.round().astype(np.uint8)).save(a.out)
    print(f"replaced {int(s.sum())} px")


def spot(a):
    r = load(a.inp)
    x0, y0, x1, y1 = map(int, a.box.split(","))
    for y in range(y0, y1):
        for x in range(x0, x1):
            tx = (x - (x0 - 1)) / (x1 - (x0 - 1))
            ty = (y - (y0 - 1)) / (y1 - (y0 - 1))
            h = r[y, x0 - 1] * (1 - tx) + r[y, x1] * tx
            v = r[y0 - 1, x] * (1 - ty) + r[y1, x] * ty
            r[y, x] = (h + v) / 2
    Image.fromarray(r.round().astype(np.uint8)).save(a.out)


def find(a):
    im = Image.open(a.inp).convert("RGB")
    L = np.asarray(im.convert("L")).astype(float)
    Lm = np.asarray(im.convert("L").filter(ImageFilter.MedianFilter(7))).astype(float)
    Z = zone_mask(a.zone)
    rgb = np.asarray(im)
    ys, xs = np.nonzero(Z & (np.abs(L - Lm) > a.thresh))
    for y, x in zip(ys, xs):
        print(x, y, int(L[y, x] - Lm[y, x]), rgb[y, x].tolist())


def seam(a):
    f = load(a.inp)
    o = f
    M = zone_mask(a.mask)
    ys, xs = np.nonzero(M)
    pad = 30
    y0, y1 = max(ys.min() - pad, 0), min(ys.max() + pad, M.shape[0])
    x0, x1 = max(xs.min() - pad, 0), min(xs.max() + pad, M.shape[1])
    m, O, F = M[y0:y1, x0:x1], o[y0:y1, x0:x1], f[y0:y1, x0:x1]
    u8 = lambda b: Image.fromarray((b * 255).astype(np.uint8))
    inner = m & ~(np.asarray(u8(m).filter(ImageFilter.MinFilter(3))) > 0)
    outer = (np.asarray(u8(m).filter(ImageFilter.MaxFilter(3))) > 0) & ~m
    Fb = np.asarray(Image.fromarray(F.astype(np.uint8)).filter(ImageFilter.BoxBlur(1))).astype(float)
    Om = np.where(outer[..., None], O, 0)
    cnt = outer.astype(float)
    S = sum(np.roll(np.roll(Om, dy, 0), dx, 1) for dy in (-1, 0, 1) for dx in (-1, 0, 1))
    N = sum(np.roll(np.roll(cnt, dy, 0), dx, 1) for dy in (-1, 0, 1) for dx in (-1, 0, 1))
    c = np.zeros_like(F)
    c[inner] = S[inner] / np.maximum(N[inner], 1)[:, None] - Fb[inner]
    inside = m & ~inner
    for _ in range(4000):
        avg = (np.roll(c, 1, 0) + np.roll(c, -1, 0) + np.roll(c, 1, 1) + np.roll(c, -1, 1)) / 4
        c = np.where(inside[..., None], avg, c)
        c = np.where(m[..., None], c, 0)
    dist = np.zeros(m.shape)
    cur, k = m.copy(), 0
    while cur.any() and k < 80:
        k += 1
        dist[cur] = k
        cur = np.asarray(u8(cur).filter(ImageFilter.MinFilter(3))) > 0
    w = np.clip(1 - (dist - 1) / a.falloff, 0, 1)[..., None]
    res = f.copy()
    res[y0:y1, x0:x1] = np.where(m[..., None], F + c * w, F)
    Image.fromarray(np.clip(res, 0, 255).round().astype(np.uint8)).save(a.out)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    sp = ap.add_subparsers(dest="cmd", required=True)
    p = sp.add_parser("specks"); p.add_argument("inp"); p.add_argument("out"); p.add_argument("--zone", required=True)
    p.add_argument("--dark", type=float, default=10); p.add_argument("--light", type=float)
    p = sp.add_parser("spot"); p.add_argument("inp"); p.add_argument("out"); p.add_argument("box")
    p = sp.add_parser("find"); p.add_argument("inp"); p.add_argument("--zone", required=True); p.add_argument("--thresh", type=float, default=25)
    p = sp.add_parser("seam"); p.add_argument("inp"); p.add_argument("mask"); p.add_argument("out")
    p.add_argument("--falloff", type=float, default=10)
    a = ap.parse_args()
    {"specks": specks, "spot": spot, "find": find, "seam": seam}[a.cmd](a)
