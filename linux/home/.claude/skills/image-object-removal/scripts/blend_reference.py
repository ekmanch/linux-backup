#!/usr/bin/env python3
"""Fill a masked area of an image from a reference render of the same scene.

The reference (e.g. a ChatGPT re-render without the object) is scaled and placed by landmark
pairs, colour-matched to the original on a ring around the mask, then blended in with a
feathered edge that reaches a little past the mask so no seam shows.

  blend_reference.py --orig O.png --ref R.png --mask M.png --out OUT.png \
      --pairs "rx,ry:ox,oy;rx,ry:ox,oy;..." [--rotate] \
      [--expand 10] [--feather 6] [--ring 25] [--color quantile|gain|none] [--gain-box x0,y0,x1,y1] \
      [--keep KEEP.png]

--pairs   the same feature in the reference (rx,ry) and the original (ox,oy): eye, nose tip, mouth
          corner, the centre of the hidden part (an ear under a headphone cup) ... One pair needs
          --scale. Without --rotate the fit is scale + shift only (safer: re-renders tilt differently).
--expand  how far the blend may reach outside the mask (px). 0 keeps every pixel outside the mask
          identical; 8-15 hides the seam (Codex's result changed a 10-20 px soft band).
--feather Gaussian radius of the blend edge.
--color   quantile: per-channel histogram match fitted on the ring (good for hair/background);
          gain: per-channel ratio measured in --gain-box (good for skin, e.g. a box on the cheek);
          none.
--keep    optional mask of pixels that must never change (they are always restored from the original).
"""
import argparse

import numpy as np
from PIL import Image, ImageFilter


def grow(mask, px):
    if px <= 0:
        return mask
    return np.asarray(Image.fromarray((mask * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(2 * px + 1))) > 0


def fit(pairs, rotate, scale):
    R = np.array([p[0] for p in pairs], float)
    O = np.array([p[1] for p in pairs], float)
    if len(pairs) == 1:
        if not scale:
            raise SystemExit("one pair needs --scale")
        s = scale
        t = O[0] - s * R[0]
        return np.array([[s, 0], [0, s]]), t
    if rotate:
        A, B = [], []
        for (x, y), (u, v) in zip(R, O):
            A += [[x, -y, 1, 0], [y, x, 0, 1]]
            B += [u, v]
        a, b, tx, ty = np.linalg.lstsq(np.array(A), np.array(B), rcond=None)[0]
        return np.array([[a, -b], [b, a]]), np.array([tx, ty])
    A, B = [], []
    for (x, y), (u, v) in zip(R, O):
        A += [[x, 1, 0], [y, 0, 1]]
        B += [u, v]
    s, tx, ty = np.linalg.lstsq(np.array(A), np.array(B), rcond=None)[0]
    if scale:
        s = scale
        tx, ty = (O - s * R).mean(0)
    return np.array([[s, 0], [0, s]]), np.array([tx, ty])


def place(ref, size, M, t):
    s = float(np.hypot(M[0, 0], M[1, 0]))
    if abs(M[1, 0]) < 1e-9:  # no rotation: resize with Lanczos (antialiased), then paste
        rs = ref.resize((round(ref.width * s), round(ref.height * s)), Image.LANCZOS)
        out = Image.new("RGB", size)
        out.paste(rs, (round(t[0]), round(t[1])))
        valid = Image.new("L", size, 0)
        valid.paste(255, (round(t[0]), round(t[1]), round(t[0]) + rs.width, round(t[1]) + rs.height))
        return out, np.asarray(valid) > 0
    Mi = np.linalg.inv(M)
    c = -Mi @ t
    coeffs = (Mi[0, 0], Mi[0, 1], c[0], Mi[1, 0], Mi[1, 1], c[1])
    # downscale first so the affine resample does not alias
    out = ref.transform(size, Image.AFFINE, coeffs, resample=Image.BICUBIC)
    valid = Image.new("L", ref.size, 255).transform(size, Image.AFFINE, coeffs, resample=Image.NEAREST)
    return out, np.asarray(valid) > 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--orig", required=True)
    ap.add_argument("--ref", required=True)
    ap.add_argument("--mask", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--pairs", required=True)
    ap.add_argument("--rotate", action="store_true")
    ap.add_argument("--scale", type=float)
    ap.add_argument("--expand", type=int, default=10)
    ap.add_argument("--feather", type=float, default=6)
    ap.add_argument("--ring", type=int, default=25)
    ap.add_argument("--color", default="quantile", choices=["quantile", "gain", "none"])
    ap.add_argument("--gain-box")
    ap.add_argument("--keep")
    ap.add_argument("--colour-from", help="untouched original used for colour matching (default: --orig)")
    a = ap.parse_args()

    orig = Image.open(a.orig).convert("RGB")
    ref = Image.open(a.ref).convert("RGB")
    W, H = orig.size
    pairs = [tuple(tuple(map(float, q.split(","))) for q in p.split(":")) for p in a.pairs.split(";")]
    M, t = fit(pairs, a.rotate, a.scale)
    print(f"scale {np.hypot(M[0, 0], M[1, 0]):.4f}, rotation {np.degrees(np.arctan2(M[1, 0], M[0, 0])):.2f} deg")
    for (r, o) in pairs:
        print(f"  pair {r} -> {o}: placed at {np.round(M @ np.array(r) + t, 1)}")
    placed, valid = place(ref, (W, H), M, t)

    O = np.asarray(orig).astype(float)
    Oc = np.asarray(Image.open(a.colour_from).convert("RGB")).astype(float) if a.colour_from else O
    P = np.asarray(placed).astype(float)
    mask = np.asarray(Image.open(a.mask).convert("L")) > 0
    region = grow(mask, a.expand)
    if (region & ~valid).any():
        print(f"warning: {(region & ~valid).sum()} px of the blend area fall outside the reference")

    if a.color == "quantile":
        ring = grow(mask, a.expand + a.ring) & ~region & valid
        q = np.linspace(0, 1, 256)
        for ch in range(3):
            sv = np.quantile(P[..., ch][ring], q)
            dv = np.quantile(Oc[..., ch][ring], q)
            P[..., ch] = np.interp(P[..., ch], sv, dv)
    elif a.color == "gain":
        x0, y0, x1, y1 = map(int, a.gain_box.split(","))
        g = Oc[y0:y1, x0:x1].reshape(-1, 3).mean(0) / np.maximum(P[y0:y1, x0:x1].reshape(-1, 3).mean(0), 1)
        print("gain", np.round(g, 3))
        P = P * g

    # alpha: 1 on the mask, falling to 0 across the expanded band
    alpha = Image.fromarray((region * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(a.feather))
    alpha = np.asarray(alpha).astype(float) / 255
    alpha = np.where(mask, 1.0, alpha)
    alpha = np.where(valid, alpha, 0.0)
    uncovered = mask & ~valid
    if uncovered.any():
        print(f"warning: {int(uncovered.sum())} mask px are not covered by the reference and keep the INPUT"
              " pixels: pre-fill them (e.g. PhotoCraft Content-Aware Fill) and pass that file as --orig,"
              " with the untouched original as --colour-from")
    res = O * (1 - alpha[..., None]) + P * alpha[..., None]
    if a.keep:
        keep = np.asarray(Image.open(a.keep).convert("L")) > 0
        res[keep] = O[keep]
    res = np.clip(res, 0, 255).round().astype(np.uint8)
    Image.fromarray(res).save(a.out)
    changed = np.abs(res.astype(int) - O.astype(int)).max(2) > 0
    print(f"changed {int(changed.sum())} px; outside mask {int((changed & ~mask).sum())}")


if __name__ == "__main__":
    main()
