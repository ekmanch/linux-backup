---
name: image-object-removal
description: Remove an object from an illustration or photo (headphones, a cable, a logo, a stray item) while keeping every other pixel identical, and rebuild what was behind it in the same style. Use when asked to remove, erase or retouch something out of an image or wallpaper, especially when a reference render of the same scene without the object is available (e.g. a ChatGPT re-render).
---

# Removing an object from an image

Goal: the object disappears, what was behind it looks painted that way, and nothing else changes.
Prove the last part with a pixel diff every time.

Scripts are in `scripts/` next to this file (numpy + Pillow only; run with `python3 -I`).
Work in the session scratchpad. Never write into the user's wallpaper folder or repo before they approve.

## 1. Look and map

- Read the image, then zoom: `mask_tools.py grid IMG x0 y0 x1 y1 SCALE out.png` (grid every 10 px,
  labels every 50) to read exact coordinates. Zoom 5-8x on edges.
- Note every part of the object: for headphones that is band, both cups, the cable all the way to
  where it ends (follow it at high zoom with autocontrast; it is easy to stop too early).

## 2. Build the mask

Write a spec JSON (polygons / ellipses / lines, `dilate` 2-3 px for anti-aliased edges, and
`dark_lines` for thin strokes such as cables) and run:

    mask_tools.py build IMG spec.json mask.png overlay.png

Check `overlay.png` (green outline). The mask must cover the whole object and as little else as
possible. Split it when parts need different fills, e.g. the cable on a scarf vs the head:
`mask_tools.py split mask.png a.png b.png --above "x,y;x,y;..."`.

## 3. Fill

Pick per region:

| What is behind the object | Best fill |
|---|---|
| Thin object on texture (cable on fabric, wire across sky) | PhotoCraft Content-Aware Fill |
| Large area with structure (hair, an ear, a face) and a reference render exists | `blend_reference.py` |
| Large structured area, no reference | AI inpainting (SDXL), see below; ask before installing |

**PhotoCraft Content-Aware Fill** (headless, no window needed; the MCP bridge only works when
ArtCraft Launcher › Settings › AI agents is on and the app is open, the CLI always works):

    mask_tools.py polygon mask_part.png polys.json
    photocraft-cli run in.png --cmd select.lasso --params '{"points": <poly>, "polygonal": true, "antiAlias": false}' \
        --cmd edit.contentAwareFill --params '{"sampling":"auto","colorAdaptation":"none","rotationAdaptation":"medium","output":"current","seed":1}' \
        --out out.png

A selection must exist first ("make a selection around what to remove" error otherwise). Try a few
seeds; `colorAdaptation: none` keeps texture better than `high` (which smears into a flat blob).
It copies texture, it cannot draw new structure: on hair it leaves a ghost of the object's outline.

**Reference blend** (what produced the cleanest result, in seconds):

    blend_reference.py --orig prefilled.png --colour-from original.png --ref reference.png \
        --mask mask_head.png --out blended.png \
        --pairs "rx,ry:ox,oy;rx,ry:ox,oy;rx,ry:ox,oy" --expand 12 --feather 6

- `--pairs`: the same feature in reference and original. Use the centre of the hidden part (the ear
  sits where the cup was) plus two face features (pupil, nose tip). Default fit is scale + shift;
  add `--rotate` only if the scene is really tilted (a re-render's face proportions differ, so a
  rotation fit can drift).
- Pre-fill the mask with Content-Aware Fill first and pass that as `--orig`, with the untouched
  original as `--colour-from`: mask pixels the reference does not cover then keep a sane fill.
  Make sure the reference crop covers mask + expand (a warning says how many pixels it misses).
- Colour: `quantile` (default) for hair and background; `gain --gain-box x0,y0,x1,y1` (a box on the
  cheek) for skin. Quantile-matching skin turned an ear yellow.
- `--expand`: 0 keeps every pixel outside the mask identical but leaves a seam; 10-15 hides it.
  This changes a soft band outside the object (mostly by under 8/255). Say so in the report and
  let the user choose; they preferred the seamless version.
- Use `--keep keep.png` for pixels that must never change (a neighbouring face, the scarf edge).

**AI inpainting** without a reference: SDXL inpainting via diffusers in a temporary venv
(`~/.cache/claude-inpaint-temp`, ~10 GB; IOPaint does not install on Python 3.14). Crop around the
area, upscale the crop to 1024, inpaint with `enable_model_cpu_offload()` and `vae.enable_tiling()`
(12 GB GPU is shared with the desktop), downscale, paste inside the mask only. Prompt the style and
what belongs there; negative-prompt the object. Do not put jewellery words in the prompt (asking for
an "earring" gave a row of piercings). Strength 0.99 for a fresh fill, 0.35-0.5 to blend seams
around something you want to keep. Generate 3-4 seeds and compare at zoom. /home is a 100 GB
partition: delete the venv and the pip cache it left (`~/.cache/pip`) as soon as the job is done.

## 4. Clean up

- Seam ring at the edge of a hard (non-feathered) fill: `cleanup.py seam in.png filled_area.png out.png --falloff 10`.
  Not needed after `blend_reference.py` with `--expand`; running it with the un-expanded mask there
  brings the object's outline back.
- Locate specks: `cleanup.py find in.png --zone mask.png`; a speck can come from the reference
  (a snowflake, a dust dot) and look orange or grey in dark hair.
- Remove them: `cleanup.py spot in.png out.png x0,y0,x1,y1` for one speck, or
  `cleanup.py specks in.png out.png --zone zone.png --dark 10` for leftover cable bits.
- Check the cable end again: the last few pixels where it meets a fold are the usual miss.

## 5. Verify and show

    diff_report.py original.png result.png --mask mask.png --out-prefix report

Report honestly: pixels changed, how many outside the mask and by how much, and any mask pixels left
unchanged (blue in the diff image means part of the object may still be there). Send the user
`report_zoom.png` (3x before/after) and the full image, and say plainly what is still imperfect.
Only after they approve: upscale and file it (see the wallpaper workflow memory).
