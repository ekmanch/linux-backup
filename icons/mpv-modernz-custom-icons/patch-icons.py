"""
Swap glyphs in ModernZ's modernz-icons.ttf for the custom SVGs in ./material.

Run from anywhere (FontForge's bundled Python):
  fontforge -lang=py -script modernz-custom-icons/patch-icons.py

Everything is found automatically, relative to the repo this script lives in:
  - the font:  modernz-icons.ttf (anywhere in the repo)
  - the JSON:  modernz-icons.json (name -> codepoint)
  - originals: icons/material/ (size reference)
  - new SVGs:  material/ next to this script
Optional overrides: FONT ORIG_SVG_DIR NEW_SVG_DIR ICONS_JSON (in that order).

The patched font is written next to the original as modernz-icons.patched.ttf,
then installed to mpv's fonts folder as modernz-icons.ttf
($MPV_HOME/fonts, else $XDG_CONFIG_HOME/mpv/fonts, else ~/.config/mpv/fonts).
Pass --no-install to skip that step.
"""
import sys, os, json, shutil, fontforge, psMat

here = os.path.dirname(os.path.abspath(sys.argv[0]))
repo = os.path.dirname(here)

def find_one(filename):
    hits = [os.path.join(d, filename) for d, dirs, files in os.walk(repo)
            if filename in files and ".git" not in d.split(os.sep) and not d.startswith(here)]
    if len(hits) != 1:
        sys.exit(f"error: expected exactly one {filename} in {repo}, found: {hits or 'none'}")
    return hits[0]

no_install = "--no-install" in sys.argv
args = [a for a in sys.argv[1:] if not a.startswith("--")]
font_path = args[0] if len(args) > 0 else find_one("modernz-icons.ttf")
orig_dir  = args[1] if len(args) > 1 else os.path.join(repo, "icons", "material")
new_dir   = args[2] if len(args) > 2 else os.path.join(here, "material")
json_path = args[3] if len(args) > 3 else find_one("modernz-icons.json")
for label, path in (("font", font_path), ("originals", orig_dir), ("new svgs", new_dir), ("json", json_path)):
    if not os.path.exists(path):
        sys.exit(f"error: {label} not found: {path}")
    print(f"{label:10} {os.path.relpath(path, repo)}")

def walk(o):
    if isinstance(o, dict):
        if "name" in o and "codePoint" in o:
            yield o
        for v in o.values():
            yield from walk(v)
    elif isinstance(o, list):
        for v in o:
            yield from walk(v)

codepoints = {g["name"]: g["codePoint"] for g in walk(json.load(open(json_path)))}

font = fontforge.open(font_path)
scratch = fontforge.font()
scratch.em = font.em
tmp = scratch.createChar(-1, "tmp")

def bbox_of(svg):
    tmp.clear()
    tmp.importOutlines(svg)
    return tmp.boundingBox()

for fname in sorted(os.listdir(new_dir)):
    if not fname.endswith(".svg"):
        continue
    name = fname[:-4]
    cp = codepoints.get(name)
    orig_svg = os.path.join(orig_dir, fname)
    if cp is None or cp not in font or not os.path.exists(orig_svg):
        print(f"skip  {name}: no codepoint / glyph / original svg")
        continue

    g = font[cp]
    gx0, gy0, gx1, gy1 = g.boundingBox()       # original glyph in the font
    ox0, oy0, ox1, oy1 = bbox_of(orig_svg)     # original svg as imported
    s = (gx1 - gx0) / (ox1 - ox0)
    m = psMat.compose(psMat.scale(s), psMat.translate(gx0 - ox0 * s, gy0 - oy0 * s))

    tmp.clear()
    tmp.importOutlines(os.path.join(new_dir, fname))
    tmp.transform(m)
    tmp.removeOverlap()
    tmp.correctDirection()
    tmp.round()

    width = g.width
    g.foreground = tmp.foreground
    g.width = width
    print(f"patch {name} (U+{cp:04X})")

out = os.path.splitext(font_path)[0] + ".patched.ttf"   # extension decides the format
font.generate(out)
print("wrote", out)

if no_install:
    sys.exit(0)

mpv_dir = os.environ.get("MPV_HOME") or os.path.join(
    os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "mpv")
fonts_dir = os.path.join(mpv_dir, "fonts")
os.makedirs(fonts_dir, exist_ok=True)
target = os.path.join(fonts_dir, "modernz-icons.ttf")
shutil.copyfile(out, target)
print("installed", target)

# mpv loads EVERY file in its fonts folder, whatever the extension, so a
# leftover copy of the original font there can override the patched one.
others = [f for f in os.listdir(fonts_dir) if "modernz" in f.lower() and f != "modernz-icons.ttf"]
if others:
    print("\nWARNING: other ModernZ font files in", fonts_dir)
    for f in others:
        print("   ", f)
    print("mpv loads every file in that folder and may use these instead. Move them out.")
print("\nRestart mpv to see the new icons.")
