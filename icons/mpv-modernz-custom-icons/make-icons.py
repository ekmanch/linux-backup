"""Thin-outline replacement set for ModernZ's Material icons (viewBox 0 -960 960 960)."""
import sys, os, math
from shapely.geometry import LineString, LinearRing, Point, Polygon
from shapely.ops import unary_union
from shapely.geometry.polygon import orient

OUT = sys.argv[1]; os.makedirs(OUT, exist_ok=True)
W = 56

# ---------- primitives (design space: y-down 0..960) ----------
def stroke(pts, closed=False):
    g = LinearRing(pts) if closed else LineString(pts)
    return g.buffer(W/2, cap_style="round", join_style="round", quad_segs=12)

def fillet(pts, r, closed=False):
    """polyline with rounded corners of radius r"""
    n = len(pts); out = []
    idx = range(n) if closed else range(n)
    for i in idx:
        if not closed and (i == 0 or i == n-1):
            out.append(pts[i]); continue
        p0, p1, p2 = pts[i-1], pts[i], pts[(i+1) % n]
        v1 = (p0[0]-p1[0], p0[1]-p1[1]); v2 = (p2[0]-p1[0], p2[1]-p1[1])
        l1, l2 = math.hypot(*v1), math.hypot(*v2)
        rr = min(r, l1/2, l2/2)
        a = (p1[0]+v1[0]/l1*rr, p1[1]+v1[1]/l1*rr); b = (p1[0]+v2[0]/l2*rr, p1[1]+v2[1]/l2*rr)
        for k in range(9):        # quadratic bezier through the corner
            t = k/8
            out.append(((1-t)**2*a[0]+2*(1-t)*t*p1[0]+t*t*b[0], (1-t)**2*a[1]+2*(1-t)*t*p1[1]+t*t*b[1]))
    return out

def rrect(x0, y0, x1, y1, r):
    return stroke(fillet([(x0,y0),(x1,y0),(x1,y1),(x0,y1)], r, closed=True), closed=True)

def arc(cx, cy, r, a0, a1, n=48):   # degrees, 0 = right, positive = clockwise on screen (y-down)
    return [(cx + r*math.cos(math.radians(a0+(a1-a0)*i/n)), cy + r*math.sin(math.radians(a0+(a1-a0)*i/n))) for i in range(n+1)]

def ring(cx, cy, r):  return stroke(arc(cx, cy, r, 0, 360, 96)[:-1], closed=True)
def dot(cx, cy, r):   return Point(cx, cy).buffer(r, quad_segs=16)
def tri(pts):         return stroke(pts, closed=True)
def mirror(pts):      return [(960-x, y) for x, y in pts]

def move(geom_pts, dx, dy, s=1, cx=480, cy=480):
    return [(cx+(x-cx)*s+dx, cy+(y-cy)*s+dy) for x, y in geom_pts]

# ---------- output ----------
def to_path(geom):
    d = []
    for g in getattr(geom, "geoms", [geom]):
        g = orient(g.simplify(0.4), 1)
        for ring_ in [g.exterior, *g.interiors]:
            c = list(ring_.coords)[:-1]
            d.append("M" + "L".join(f"{x:.1f},{y-960:.1f}" for x, y in c) + "Z")
    return "".join(d)

def save(names, parts):
    svg = ('<svg xmlns="http://www.w3.org/2000/svg" height="24px" viewBox="0 -960 960 960" '
           f'width="24px" fill="#000000"><path fill-rule="evenodd" d="{to_path(unary_union(parts))}"/></svg>\n')
    for n in names.split():
        open(os.path.join(OUT, n + ".svg"), "w").write(svg)

# ---------- media controls ----------
play  = [(335,255),(335,705),(705,480)]
nxt_t = [(250,290),(250,670),(555,480)]; nxt_b = [(705,290),(705,670)]
ff1   = [(170,300),(170,660),(470,480)]; ff2 = [(470,300),(470,660),(770,480)]
chev  = [(570,270),(360,480),(570,690)]
save("play_arrow play_arrow_filled", [tri(play)])
save("pause pause_filled", [stroke([(370,270),(370,690)]), stroke([(590,270),(590,690)])])
save("skip_next skip_next_filled", [tri(nxt_t), stroke(nxt_b)])
save("skip_previous skip_previous_filled", [tri(mirror(nxt_t)), stroke(mirror(nxt_b))])
save("fast_forward fast_forward_filled", [tri(ff1), tri(ff2)])
save("fast_rewind fast_rewind_filled", [tri(mirror(ff1)), tri(mirror(ff2))])
save("replay", [stroke(chev)])
save("forward_media", [stroke(mirror(chev))])

# ---------- window / view ----------
def elbow(c, a, r):
    sx = 1 if a > c else -1; cx = cy = c + sx*r
    return [(c, a)] + [(cx - sx*r*math.cos(math.pi/2*i/12), cy - sx*r*math.sin(math.pi/2*i/12)) for i in range(13)] + [(a, c)]
def corners(c, a, r):
    tl = elbow(c, a, r)
    return [stroke(tl), stroke(mirror(tl)), stroke([(x,960-y) for x,y in tl]), stroke([(960-x,960-y) for x,y in tl])]
save("fullscreen", corners(140, 345, 100))          # ~680 units, matches the other side icons
save("fullscreen_exit", corners(373, 140, 100))     # same outer size, gap ~= arm length

def arrow(p0, p1, head=110):
    ang = math.atan2(p1[1]-p0[1], p1[0]-p0[0])
    h1 = (p1[0]-head*math.cos(ang-math.pi/4), p1[1]-head*math.sin(ang-math.pi/4))
    h2 = (p1[0]-head*math.cos(ang+math.pi/4), p1[1]-head*math.sin(ang+math.pi/4))
    return [stroke([p0, p1]), stroke([h1, p1, h2])]
frame = rrect(140, 210, 820, 750, 80)
save("pip", [frame, rrect(500, 490, 700, 640, 40)] + arrow((280, 330), (420, 450)))
save("pip_exit pip_exit_filled", [frame, rrect(260, 320, 460, 470, 40)] + arrow((660, 620), (520, 500)))

save("info info_filled", [ring(480,480,320), stroke([(480,450),(480,640)]), dot(480,335,40)])
save("more_vert", [dot(480,250,52), dot(480,480,52), dot(480,710,52)])

# ---------- tracks / playlist ----------
save("subtitles subtitles_filled", [frame,
     stroke([(270,430),(520,430)]), stroke([(610,430),(690,430)]),
     stroke([(270,560),(370,560)]), stroke([(460,560),(690,560)])])
save("surround_sound surround_sound_filled", [frame, ring(480,480,85),
     stroke(arc(480,480,200,140,220)), stroke(arc(480,480,200,-40,40))])
save("playlist_play", [stroke([(160,280),(640,280)]), stroke([(160,420),(640,420)]), stroke([(160,560),(420,560)]),
     stroke(fillet([(560,510),(560,750),(790,630)], 45, closed=True), closed=True)])   # rounded corners

# ---------- repeat / shuffle ----------
def repeat_parts(s=1.0):
    top = fillet([(220,540),(220,310),(740,310)], 90); bot = fillet([(740,420),(740,650),(220,650)], 90)
    hd1 = [(650,220),(740,310),(650,400)]; hd2 = [(310,560),(220,650),(310,740)]
    return [stroke(move(p,0,0,s)) for p in (top, bot, hd1, hd2)]
save("repeat", repeat_parts())
save("repeat_one", repeat_parts() + [stroke([(440,435),(490,400),(490,560)])])
box = rrect(110, 110, 850, 850, 120)
save("repeat_on", [box] + repeat_parts(0.78))

def shuffle_parts(s=1.0):
    ps = [[(210,740),(740,220)], [(210,220),(420,430)], [(540,550),(740,740)],
          [(580,220),(740,220),(740,380)], [(580,740),(740,740),(740,580)]]
    return [stroke(move(p,0,0,s)) for p in ps]
save("shuffle", shuffle_parts())
save("shuffle_on", [box] + shuffle_parts(0.74))

# ---------- audio ----------
spk = [(150,385),(275,385),(440,250),(440,710),(275,575),(150,575)]
def speaker(dx=0): return stroke(fillet(move(spk, dx, 0), 30, closed=True), closed=True)
save("volume_mute volume_mute_filled", [speaker(90)])
save("volume_down volume_downfilled", [speaker(40), stroke(arc(520,480,120,-50,50))])
save("volume_up volume_up_filled", [speaker(), stroke(arc(480,480,130,-50,50)), stroke(arc(480,480,270,-50,50))])
slash = [(170,170),(790,790)]
body = unary_union([speaker(), stroke(arc(480,480,130,-50,50)), stroke(arc(480,480,270,-50,50))])
body = body.difference(LineString(slash).buffer(W/2 + 45, cap_style="round"))   # gap around the slash
save("volume_off volume_off_filled", [body, stroke(slash)])
save("no_sound no_sound_filled", [speaker(), stroke([(590,400),(750,560)]), stroke([(750,400),(590,560)])])

# ---------- misc ----------
save("photo_camera photo_camera_filled", [stroke(fillet([(140,310),(330,310),(385,220),(575,220),(630,310),(820,310),(820,760),(140,760)], 60, closed=True), closed=True),
     ring(480,525,130)])
save("speed speed_filled", [stroke(arc(480,560,320,150,390)), stroke([(480,560),(640,400)]), dot(480,560,55)])
save("download", [stroke([(480,180),(480,560)]), stroke([(330,420),(480,570),(630,420)]),
     stroke(fillet([(200,620),(200,760),(760,760),(760,620)], 60))])
save("downloading", [stroke(arc(480,480,330,a,a+60)) for a in (-75,15,105,195)] +
     [stroke([(480,300),(480,600)]), stroke([(370,500),(480,610),(590,500)])])
mag = lambda: [ring(420,420,230), stroke([(590,590),(790,790)])]
save("zoom_in", mag() + [stroke([(320,420),(520,420)]), stroke([(420,320),(420,520)])])
save("zoom_out", mag() + [stroke([(320,420),(520,420)])])
print("done", len(os.listdir(OUT)))
