---
name: dock-icon-svg
description: Make or change a round dock icon SVG in the user's standard 512x512 format, from an app logo, screenshot or generated art, with its icons.json entry. Not for tray icons.
---

# Dock icon SVGs

Every app in the KDE dock gets a round icon in one shared format. The set and its manifest live in
the `linux-backup` repo, in `icons/dock/`: the SVGs plus `icons.json`, which holds the standard and
one entry per app. If this text and `icons.json` disagree, `icons.json` wins. Read it first, and open
two or three finished icons that resemble the new one.

If you can't reach the repo, say so and ask for the current `icons.json`. Don't work from memory.

## The standard

| Part | Rule |
|---|---|
| Canvas | `width="512" height="512" viewBox="0 0 512 512"` |
| Background | `<circle cx="256" cy="256" r="216">`, leaving a 40-unit transparent margin |
| Fill | Solid, or a diagonal `<linearGradient id="bg">` in `<defs>`, usually dark top left to light bottom right |
| Glyph | Centred, roughly within 128-384. In the finished set the longest side is mostly 256-336 |
| Coordinates | Final values, with every move, scale and rotation already worked in. No `transform` |
| Left out | `style=`, `version`, metadata, comments, editor attributes, `clipPath`, masks, filters |
| Size | About 0.3-4 KB when drawn by hand |

```svg
<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512">
  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0%" stop-color="#1c3f7a"/>
      <stop offset="100%" stop-color="#4c9be8"/>
    </linearGradient>
  </defs>
  <circle cx="256" cy="256" r="216" fill="url(#bg)"/>
  <path fill="#ffffff" d="..."/>
</svg>
```

The dock draws icons with Qt's SVG renderer, which is stricter than browsers and librsvg:

- It ignores `clipPath`, so art cropped that way spills out of the circle.
- It cuts off a `<path>` above 32767 elements (a cubic counts as 3), so the linework disappears.

A preview from any other renderer hides both faults. Always check with Qt.

## 1. Pick the method

| Source | Method |
|---|---|
| Flat shapes, bars, letters, simple symbols | Redraw by hand. Measure corners, angles and colours from the source's pixels instead of guessing |
| The app ships an SVG logo | Reuse its path, with the coordinates recalculated |
| One-colour logo with complex curves | `trace_icon.py flat` |
| Engraving or woodcut art in cream and black on one colour | `trace_icon.py engraving` |
| Glossy logo with gradients | Redraw by hand with gradients. A trace flattens it to plain colours |

Don't draw detailed or engraving-style art yourself: it was tried and rejected. When there is no
source art, the user makes it in ChatGPT and you trace it. Offer a prompt that asks for a square
image, a flat solid background in the icon's colour, no text and no border.

Colours come from the logo's own pixels. A dark or coloured logo on transparency usually goes on a
white circle.

## 2. Make the icon

The two scripts at the end of this file need Python with numpy, Pillow and PySide6, plus `potrace`.
Extract them rather than retyping them:

```bash
python3 -I -c '
import re, sys, pathlib
text = pathlib.Path(sys.argv[1]).read_text()
for name, code in re.findall(r"^### (\w+\.py)\n+```python\n(.*?)^```", text, re.M | re.S):
    pathlib.Path(sys.argv[2], name).write_text(code)
' path/to/this/SKILL.md /tmp
```

In a cloud container, install the tools with `apt-get install potrace libegl1` and
`pip install PySide6-Essentials numpy Pillow`. On the user's PC the packages are `potrace`, `pyside6`,
`python-numpy` and `python-pillow`: ask before installing.

Work in a scratch folder. Leave the dock folder and the repo alone until the icon passes step 3.

### Placing an engraving

Engravings (`"style": "traced-engraving"`) may fill the whole circle and be 400-800 KB. Keep the
detail: simplified traces were tried and turned down.

- **Show as much of the art as possible.** The circle crops more than the original's rounded square.
- **No straight edges inside the circle.** Source art is often cut off at its own border. Shift or
  scale it until that border falls outside the circle. If that hides too much, use `--mirror`, which
  reflects the art past its edges, with `--trim` for any empty strip at the border. Small amounts of
  mirroring go unnoticed, larger ones show up as doubled legs. Never fade the edge.
- **Cross the circle cleanly.** A limb or tail should leave the frame at an angle, not run along the
  edge as a thin strip.
- **Keep gaps in the background colour**, such as between legs or inside a spiral. Zoom in on them
  and look for cream slivers.

If the source has other colours than the icon will have, pass the source's cream and ink so that
they are recognised. To adjust an engraving, trace it again instead of editing the paths.

## 3. Check it

```bash
python3 -I /tmp/check_icon.py --preview preview.png --source original.png icon.svg
```

Fix every `FAIL`. A `note` needs a look, and is fine for a deliberate exception such as WhatsApp's
speech bubble. Then open `preview.png`, which shows the icon at 512, 96 and 48 px, and compare it
with the original. It should read at 48 px and have the same visual weight as its neighbours.

## 4. Update icons.json

Add or change the app's entry, following the entries already there:

```json
{
  "app": "Example",
  "type": "native",
  "files": [
    {
      "file": "example.svg",
      "background": { "gradient": ["#1c3f7a", "#4c9be8"] },
      "glyph": "#ffffff",
      "note": "only when there is something worth knowing"
    }
  ]
}
```

- `type` is `native`, `pwa` or `null` when unknown.
- `background` is a hex colour or a `gradient` pair. `glyph` is a hex colour or a list.
- Variants of one app are more items in `files`, each with a `note`.
- Name the file after the app's desktop ID when it is a reverse-domain name
  (`ai.storyteller.pdfcraft.svg`), otherwise with a short lowercase name.
- Traced engravings get `"style": "traced-engraving"` and a note with the scale and what was cropped.

Sort by app name, ignoring case. Write the file with `json.dumps(data, indent=2, ensure_ascii=False)`
plus a final newline, which matches the existing file byte for byte, so the diff shows only the new
entry.

## 5. Deliver

- **With access to the repo:** put the SVG and the updated `icons.json` in `icons/dock/`. Don't
  commit. Suggest a message such as `feat(icons): Add dock icon for Example`.
- **Without it:** send one ZIP with the SVG and the complete `icons.json`, never only an entry to
  paste. Loose SVGs can pick up a metadata block in file sharing, which the ZIP prevents.
- Show the preview either way.

The dock uses the copy in `/mnt/media/Pictures/icons/dock/`. `icons.json` is kept only in the repo.
Give the commands that apply, each in its own code block:

- **New icon:** copy the app's `.desktop` file from `/usr/share/applications/` to
  `~/.local/share/applications/` if it isn't there (PWAs already are), set `Icon=` to the SVG's full
  path, run `kbuildsycoca6 --noincremental`, then unpin and re-pin the app. The task manager keeps
  its own icon cache per launcher.
- **Same file name, new content:** copy the file and run
  `systemctl --user restart plasma-plasmashell.service`.

## Scripts

### check_icon.py

```python
"""usage: check_icon.py [--preview out.png] [--source original.png] icon.svg [...]"""
import argparse, os, re, sys
import xml.etree.ElementTree as ET
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
from PySide6.QtCore import QRectF, Qt, qInstallMessageHandler
from PySide6.QtGui import QColor, QGuiApplication, QImage, QPainter
from PySide6.QtSvg import QSvgRenderer

app = QGuiApplication([])
qt_messages = []
qInstallMessageHandler(lambda kind, ctx, text: qt_messages.append(text))
ap = argparse.ArgumentParser()
ap.add_argument("--preview")
ap.add_argument("--source")
ap.add_argument("svgs", nargs="+")
args = ap.parse_args()

def render(svg, size):
    img = QImage(size, size, QImage.Format_ARGB32)
    img.fill(Qt.transparent)
    p = QPainter(img)
    p.setRenderHint(QPainter.Antialiasing)
    svg.render(p, QRectF(0, 0, size, size))
    p.end()
    return img

def path_elements(d):  # what Qt counts: a cubic is 3, an arc up to 12
    cost = dict(M=(2, 1), L=(2, 1), H=(1, 1), V=(1, 1), T=(2, 3), Q=(4, 3), S=(4, 3), C=(6, 3), A=(7, 12))
    n = 0
    for cmd, body in re.findall(r"([A-Za-z])([^A-Za-z]*)", re.sub(r"[eE]([-+]?\d)", r"\1", d)):
        if cmd.upper() in cost:
            size, each = cost[cmd.upper()]
            n += max(1, len(re.findall(r"[-+]?(?:\d+\.?\d*|\.\d+)", body)) // size) * each
        else:
            n += 1
    return n

failed, rows = False, []
for f in args.svgs:
    raw = open(f, encoding="utf-8").read()
    root = ET.fromstring(raw)
    tag = lambda e: e.tag.split("}")[-1]
    errors, notes = [], []
    if root.get("viewBox") != "0 0 512 512" or root.get("width") != "512" or root.get("height") != "512":
        errors.append("canvas is not 512x512 with viewBox 0 0 512 512")
    for e in root.iter():
        if tag(e) in ("metadata", "clipPath", "mask", "filter", "image", "style", "text", "use"):
            errors.append(f"<{tag(e)}> is not allowed")
        bad = {"style", "transform", "version", "clip-path", "mask", "filter"} & set(e.attrib)
        if bad:
            errors.append(f"<{tag(e)}> has {', '.join(sorted(bad))}")
        n = path_elements(e.get("d", "")) if tag(e) == "path" else 0
        if n > 30000:
            (errors if n > 32767 else notes).append(f"a <path> has {n} elements, Qt truncates above 32767")
    if not any(tag(e) == "circle" and (e.get("cx"), e.get("cy"), e.get("r")) == ("256", "256", "216") for e in root):
        notes.append("no background circle (256, 256, r 216)")
    qt_messages.clear()
    svg = QSvgRenderer(f)
    img = render(svg, 512)
    if not svg.isValid() or qt_messages:
        errors.append(f"Qt: {'; '.join(sorted(set(qt_messages))) or 'invalid SVG'}")
    p = QPainter(img)  # erase the circle, then see what is left
    p.setCompositionMode(QPainter.CompositionMode_DestinationOut)
    p.setBrush(QColor("black"))
    p.drawEllipse(QRectF(38, 38, 436, 436))
    p.end()
    spill = sum(alpha > 8 for alpha in bytes(img.constBits())[3::4])
    if spill:
        notes.append(f"{spill} px drawn outside the circle")
    failed |= bool(errors)
    print(f"{'FAIL' if errors else 'ok  '} {os.path.basename(f)}  {len(raw.encode())} bytes")
    for m in errors + ["note: " + n for n in notes]:
        print("     " + m)
    rows.append([render(svg, s) for s in (512, 96, 48)])

if args.preview:
    if args.source:
        src = QImage(args.source).scaled(512, 512, Qt.KeepAspectRatio, Qt.SmoothTransformation)
        rows.insert(0, [src])
    sheet = QImage(760, 532 * len(rows) + 20, QImage.Format_RGB32)
    sheet.fill(QColor("#3a3d4a"))
    p = QPainter(sheet)
    for i, row in enumerate(rows):
        for img, x in zip(row, (20, 552, 668)):
            p.drawImage(x, 20 + 532 * i, img)
    p.end()
    sheet.save(args.preview)
sys.exit(failed)
```

### trace_icon.py

```python
"""Trace a raster logo into the dock icon format. Needs potrace, numpy, Pillow.

Flat glyph, one colour, fitted and centred in the glyph area:
  trace_icon.py flat logo.png out.svg --bg '#ffffff' --glyph '#000000'
Engraving, cream and ink on a solid background, cropped by the circle:
  trace_icon.py engraving art.png out.svg --bg '#4e7bfb' --scale 0.33 --dx 60 --dy 64
"""
import argparse, re, subprocess, tempfile
from pathlib import Path
import numpy as np
from PIL import Image, ImageColor

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument("mode", choices=["flat", "engraving"])
ap.add_argument("src")
ap.add_argument("out")
ap.add_argument("--bg", required=True, help="background colour of the icon")
ap.add_argument("--glyph", default="#000000", help="flat: glyph colour in the icon")
ap.add_argument("--cream", default="#efe9dc")
ap.add_argument("--ink", default="#0b0b0b")
ap.add_argument("--src-bg", help="background colour in the source, if not --bg")
ap.add_argument("--src-glyph", help="flat: glyph colour in the source, if not --glyph")
ap.add_argument("--fit", type=float, default=256, help="flat: longest glyph side")
ap.add_argument("--scale", type=float, default=1, help="engraving: icon units per source px")
ap.add_argument("--dx", type=float, default=0, help="engraving: icon x of the source's left edge")
ap.add_argument("--dy", type=float, default=0, help="engraving: icon y of the source's top edge")
ap.add_argument("--mirror", action="store_true", help="engraving: mirror the art past the source's edges")
ap.add_argument("--trim", type=int, default=0, help="with --mirror: empty px between the art and the source's edge")
ap.add_argument("--ss", type=int, help="supersampling (flat 8, engraving 2)")
a = ap.parse_args()
S = a.ss or (8 if a.mode == "flat" else 2)
N = 512 * S
rgb = lambda c: np.array(ImageColor.getrgb(c)[:3], float)

src = Image.open(a.src).convert("RGBA")
if a.mirror:  # a margin around the art would show up as a gap before the mirrored part
    box = src.getchannel("A").point(lambda v: 255 * (v > 250)).getbbox()
    box = (box[0] + a.trim, box[1] + a.trim, box[2] - a.trim, box[3] - a.trim)
    src = src.crop(box)
    a.dx, a.dy = a.dx + box[0] * a.scale, a.dy + box[1] * a.scale
src_bg = a.src_bg or a.bg
flat_src = Image.new("RGBA", src.size, src_bg)
flat_src.alpha_composite(src)
src = flat_src.convert("RGB")

TOLERANCE = "1" if a.mode == "flat" else "0.4"

def trace(mask, turd):
    """Boolean mask in supersampled px -> list of absolute subpaths in icon units."""
    with tempfile.TemporaryDirectory() as t:
        Image.fromarray(np.where(mask, 0, 255).astype("uint8")).convert("1").save(f"{t}/m.pbm")
        subprocess.run(["potrace", "-b", "svg", "-t", str(turd), "-O", TOLERANCE, "-o", f"{t}/m.svg", f"{t}/m.pbm"], check=True)
        svg = Path(f"{t}/m.svg").read_text()
    h, out = mask.shape[0], []
    f = lambda x, y: f"{round(x / 10 / S, 1):g} {round((h - y / 10) / S, 1):g}"
    for d in re.findall(r'<path d="([^"]+)"', svg):
        x = y = sx = sy = 0
        for cmd, body in re.findall(r"([MmLlCcz])([^MmLlCcz]*)", d):
            v = [float(n) for n in re.findall(r"-?\d+\.?\d*", body)]
            if cmd == "z":
                out[-1].append("Z")
                x, y = sx, sy
                continue
            step = 6 if cmd in "Cc" else 2
            for i in range(0, len(v), step):
                ox, oy = (x, y) if cmd.islower() else (0, 0)
                pts = [(ox + v[j], oy + v[j + 1]) for j in range(i, i + step, 2)]
                x, y = pts[-1]
                if cmd in "Mm" and i == 0:
                    out.append([])
                    sx, sy = x, y
                out[-1].append(("C" if step == 6 else "M" if cmd in "Mm" and i == 0 else "L") + " ".join(f(*p) for p in pts))
    return ["".join(s) for s in out]

def layer(mask, colour, turd, bands):
    """Trace in horizontal bands, 1 px overlap, so that no <path> passes Qt's limit."""
    paths, step = [], N // bands
    for i in range(bands):
        part = np.zeros_like(mask)
        lo, hi = i * step, N if i == bands - 1 else (i + 1) * step + S
        part[lo:hi] = mask[lo:hi]
        if part.any():
            subs = trace(part, turd)
            size = lambda s: s.count("C") * 3 + s.count("L") + s.count("M") + s.count("Z")
            if sum(map(size, subs)) > 28000:
                return layer(mask, colour, turd, bands * 2)
            # one <path> per band: holes need their outline in the same path
            if subs:
                paths.append(f'<path fill="{colour}" d="{"".join(subs)}"/>')
    return paths

if a.mode == "flat":
    src_glyph = a.src_glyph or a.glyph
    px = np.asarray(src, float)
    axis = rgb(src_glyph) - rgb(src_bg)
    cover = np.clip((px - rgb(src_bg)) @ axis / (axis @ axis), 0, 1)
    ys, xs = np.nonzero(cover > 0.5)
    if not len(xs):
        raise SystemExit("no glyph found: check --src-bg and --src-glyph")
    box = (xs.min(), ys.min(), xs.max() + 1, ys.max() + 1)
    k = a.fit / max(box[2] - box[0], box[3] - box[1])
    x0 = (box[0] + box[2]) / 2 - 256 / k
    y0 = (box[1] + box[3]) / 2 - 256 / k
    # AFFINE maps each icon px back to a source px; areas outside the source are background
    big = Image.fromarray((cover * 255).astype("uint8")).transform(
        (N, N), Image.AFFINE, (1 / k / S, 0, x0, 0, 1 / k / S, y0), Image.BICUBIC, fillcolor=0)
    body = layer(np.asarray(big) > 127, a.glyph, S * S, 1)
else:
    w, h = src.size
    pad = 0
    if a.mirror:
        pad = min(w, h) // 2
        src = Image.fromarray(np.pad(np.asarray(src), ((pad, pad), (pad, pad), (0, 0)), "reflect"))
    k = a.scale * S
    big = src.resize((max(1, round(src.width * k)), max(1, round(src.height * k))), Image.LANCZOS)
    art = Image.new("RGB", (N, N), src_bg)
    art.paste(big, (round((a.dx - pad * a.scale) * S), round((a.dy - pad * a.scale) * S)))
    px = np.asarray(art, float)
    # Share of background, cream and ink in each px. "Mostly background" means
    # background, so soft edges next to it do not turn into cream slivers.
    basis = np.stack([rgb(src_bg), rgb(a.cream), rgb(a.ink)])
    m = np.vstack([basis.T, np.full(3, 255.0)])
    share = np.concatenate([px, np.full((N, N, 1), 255.0)], 2) @ np.linalg.pinv(m).T
    is_bg = share[..., 0] > 0.5
    is_ink = ~is_bg & (share[..., 2] > share[..., 1])
    # let ink reach half a unit into the background, which hides hairline seams
    grown = is_ink.copy()
    grown[1:] |= is_ink[:-1]; grown[:-1] |= is_ink[1:]
    grown[:, 1:] |= is_ink[:, :-1]; grown[:, :-1] |= is_ink[:, 1:]
    is_ink |= grown & is_bg
    yy, xx = np.mgrid[:N, :N] + 0.5
    disc = (xx - N / 2) ** 2 + (yy - N / 2) ** 2 <= (216 * S) ** 2
    body = layer(~is_bg & disc, a.cream, 2 * S * S, 1) + layer(is_ink & disc, a.ink, S, 8)

svg = "\n".join(['<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512">',
                 f'<circle cx="256" cy="256" r="216" fill="{a.bg}"/>', *body, "</svg>", ""])
Path(a.out).write_text(svg)
print(f"{a.out}: {len(svg)} bytes, {len(body)} paths")
```
