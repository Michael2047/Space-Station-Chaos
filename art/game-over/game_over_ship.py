# The stage of the game-over scene (GameOverController): the old ship in space with Earth far behind
# it, whole and broken in two, plus the mission-control tug and the pieces the effects are made of
# (user's picks, 2026-12-10). Style: chunky low-poly, flat shading, a pixel-texture atlas, a dark outline.
# Everything is built in the STAGE's own space (Roblox studs, full size): the break point (between the
# cargo section and the engine section) at the origin, the nose to -X, the engine to +X, up = +Y, the
# side the camera starts on to -Z. Each mesh is turned into Blender's axes at the end (to_blender), and
# the FBX export turns it back (Blender -Y = Roblox -Z, Blender +X = Roblox -X, Blender Z = Roblox Y).
# Objects in GameOverSet.fbx (each a MeshPart in Roblox):
#   Origin               - a 1-stud cube at the break point (the stage is placed and aimed by it)
#   Ship(+Outline)       - the whole ship; GlowWindows1..4 (portholes in groups, 1 = the bridge, 4 = by
#                          the engine: they go dark from 4 to 1), GlowBeacons (red warning lights),
#                          GlowEngine (the engine's blue flame)
#   FrontHalf(+Outline), BackHalf(+Outline) - the ship after the blast, torn at the break point
#   Tug(+Outline), GlowTug (its amber light), Cable - the mission-control tug at its place by the stern
#   Earth                - far behind (Config.GameOver.EarthPosition)
#   Puff, Ring           - templates the effects copy: a low-poly ball (r = 1) and a flat ring (r = 1)
# Glow*, Cable, Puff and Ring have a plain material (the game colours the glows).
# earth.png: Earth as the ship sees it (lit, transparent round it). The game shows that picture on a
# BillboardGui at the Earth mesh's place: far parts (~1000 studs) are not drawn, a BillboardGui is.
# Run:  "C:\Program Files\Blender Foundation\Blender 5.2\blender.exe" --background --python game_over_ship.py
# Output: GameOverSet.fbx, game_over_ship_body.png, game_over_ship.blend, preview_whole.png,
#         preview_broken.png, preview_tug.png, earth.png

import bpy, bmesh, math, os, random
from mathutils import Vector, Matrix, Euler

HERE = os.path.dirname(os.path.abspath(__file__))

# keep in step with Config.GameOver
EARTH_POS = Vector((900, 250, 2400))
EARTH_R = 420
BLAST_POINT = Vector((105, 0, 0))


def hex_rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))


COLORS = {
    "steel": "#8A94A3", "graphite": "#4A515C", "dark": "#3A414C", "soot": "#2A2E36",
    "cream": "#F2E9D0", "concrete": "#C8C2B4", "rust": "#D2732B", "rust_dark": "#9C5524",
    "yellow": "#FFC531", "red": "#E8413C", "blue": "#2F8CFF", "glow": "#6FE6FF",
    "ocean": "#2F6FBF", "ocean_deep": "#24569A", "land": "#5E7F4A", "land_dry": "#B7792F",
}
COLORS = {k: hex_rgb(v) for k, v in COLORS.items()}
OUTLINE_RGB = hex_rgb("#1B1F27")
KEYS = list(COLORS)
TEX, CELL = 128, 8
SHADES = {"light": 1.1, "mid": 1.0, "dark": 0.82}
CELLS = {}
for i, key in enumerate(KEYS):  # five colours per row, three shades each
    row, col0 = i // 5, (i % 5) * 3
    for j, shade in enumerate(["light", "mid", "dark"]):
        CELLS[(key, shade)] = (col0 + j, row)
OUTLINE = 0.8  # studs: the dark shell round the shapes


def clamp(c, k):
    return tuple(max(0.0, min(1.0, v * k)) for v in c)


def build_texture():
    rnd = random.Random(8)
    px = [[(0, 0, 0)] * TEX for _ in range(TEX)]
    for (key, shade), (cx, cy) in CELLS.items():
        base = clamp(COLORS[key], SHADES[shade])
        for y in range(CELL):
            for x in range(CELL):
                c = base
                r = rnd.random()
                if key not in ("glow", "ocean", "ocean_deep"):
                    if r < 0.05:
                        c = clamp(base, 0.88)
                    elif r < 0.08:
                        c = clamp(base, 1.1)
                px[cy * CELL + (CELL - 1 - y)][cx * CELL + x] = c
    scale = 4
    big = TEX * scale
    img = bpy.data.images.new("GameOverShipBody", big, big, alpha=False)
    flat = []
    for y in range(big):
        row = px[y // scale]
        for x in range(big):
            flat.extend((*row[x // scale], 1.0))
    img.pixels = flat
    img.filepath_raw = os.path.join(HERE, "game_over_ship_body.png")
    img.file_format = "PNG"
    img.save()
    return img


def area_uv(key, shade):
    inset = 1.0 / TEX
    cx, cy = CELLS[(key, shade)]
    return cx * CELL / TEX + inset, cy * CELL / TEX + inset, CELL / TEX - 2 * inset, CELL / TEX - 2 * inset


def shade_of(n):
    """n: a normal in the stage's axes (Y up, the camera's side -Z). Lit from above and the camera's side."""
    if n.y > 0.5:
        return "light"
    if n.y < -0.5:
        return "dark"
    return "mid" if (n.z * -0.8 + n.x * 0.3) > 0 else "dark"


# ---------- shape helpers (stage studs) ----------
def frame(a, b, roll=0.0):
    """A matrix whose local Z runs from a toward b (for round bodies along any axis)."""
    a, b = Vector(a), Vector(b)
    q = (b - a).to_track_quat("Z", "Y")
    return Matrix.Translation(a) @ q.to_matrix().to_4x4() @ Matrix.Rotation(roll, 4, "Z")


def box(bm, center, size, rot=(0, 0, 0)):
    m = Matrix.Translation(Vector(center)) @ Euler(rot).to_matrix().to_4x4()
    sx, sy, sz = (s / 2 for s in size)
    pts = [(-sx, -sy, -sz), (sx, -sy, -sz), (sx, sy, -sz), (-sx, sy, -sz),
           (-sx, -sy, sz), (sx, -sy, sz), (sx, sy, sz), (-sx, sy, sz)]
    v = [bm.verts.new(m @ Vector(p)) for p in pts]
    idx = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
    return [bm.faces.new([v[i] for i in f]) for f in idx]


def tube(bm, a, b, profile, sides, roll=None, cap_a=True, cap_b=True, jag=None):
    """A round body along a -> b from (k, radius) points, k = 0 at a .. 1 at b. Returns rings of faces
    (one list per band) and the caps. jag(i) -> (dk, dr) bends the LAST ring (a torn end)."""
    a, b = Vector(a), Vector(b)
    length = (b - a).length
    m = frame(a, b, roll if roll is not None else math.pi / sides)
    rings = []
    for n, (k, r) in enumerate(profile):
        ring = []
        for i in range(sides):
            ang = 2 * math.pi * i / sides
            kk, rr = k, r
            if jag and n == len(profile) - 1:
                dk, dr = jag(i)
                kk, rr = k + dk / length, r * dr
            ring.append(bm.verts.new(m @ Vector((rr * math.cos(ang), rr * math.sin(ang), kk * length))))
        rings.append(ring)
    bands = []
    for ra, rb in zip(rings, rings[1:]):
        band = []
        for i in range(sides):
            j = (i + 1) % sides
            band.append(bm.faces.new((ra[i], ra[j], rb[j], rb[i])))
        bands.append(band)
    caps = []
    if cap_a:
        caps.append(bm.faces.new(list(reversed(rings[0]))))
    if cap_b:
        caps.append(bm.faces.new(rings[-1]))
    return bands, caps


def rod(bm, a, b, radius, sides=4):
    bands, caps = tube(bm, a, b, [(0, radius), (1, radius)], sides)
    return bands[0] + caps


def cone(bm, base, tip, radius, sides):
    base, tip = Vector(base), Vector(tip)
    m = frame(base, tip, math.pi / sides)
    ring = [bm.verts.new(m @ Vector((radius * math.cos(2 * math.pi * i / sides), radius * math.sin(2 * math.pi * i / sides), 0))) for i in range(sides)]
    t = bm.verts.new(tip)
    faces = [bm.faces.new(list(reversed(ring)))]
    for i in range(sides):
        faces.append(bm.faces.new((ring[i], ring[(i + 1) % sides], t)))
    return faces


def ball(bm, center, radius, subdiv=1):
    r = bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=radius, matrix=Matrix.Translation(Vector(center)))
    return list({f for v in r["verts"] for f in v.link_faces})


# ---------- the ship (stage X along it: nose -195 .. nozzle +128) ----------
SIDES = 8
NOSE = (-196, -138)
HAB = (-138, -62, 26)  # the crew drum: from, to, radius
SPINE = (-62, 56, 22)  # the cargo + fuel spine, broken at x = 0
ENGINE = (56, 98, 25)
NOZZLE = (98, 128)


def ring_band(bm, tag, x, r, width, key="graphite"):
    bands, caps = tube(bm, (x - width / 2, 0, 0), (x + width / 2, 0, 0), [(0, r), (1, r)], SIDES)
    tag(bands[0] + caps, key)


def rusty(tag, faces, rnd, base, chance=0.12):
    for f in faces:
        tag([f], "rust" if rnd.random() < chance else base)


def apothem(r):
    return r * math.cos(math.pi / SIDES)


TOW_EYE = Vector((96, 10, apothem(ENGINE[2]) + 1.5))  # where the cable hooks on (the Earth side)


# portholes: (group, centre, size) - a group is one GlowWindows mesh; the halves get dark ones there
def portholes():
    out = []
    a_hab = apothem(HAB[2])
    for g, (x0, x1) in ((2, (-132, -102)), (3, (-96, -66))):
        for x in range(x0, x1 + 1, 6):
            for zs in (-1, 1):  # both sides
                for y in (5.5, -5.5):
                    out.append((g, (x, y, zs * (a_hab + 0.1)), (3.2, 3.2, 1.0)))
    a_nose = apothem(21)
    for x in (-160, -153, -146):  # the bridge: wide panes round the front
        for zs in (-1, 1):
            out.append((1, (x, 4, zs * (a_nose + 0.1)), (5, 4, 1.0)))
    out.append((1, (-150, a_nose + 0.1, 0), (14, 1.0, 8)))  # the roof pane
    a_eng = apothem(ENGINE[2])
    for x in (66, 74, 82):  # the engine room
        for zs in (-1, 1):
            out.append((4, (x, 5, zs * (a_eng + 0.1)), (3.2, 3.2, 1.0)))
    return out


PORTHOLES = portholes()


def build_front(bm, tag, broken):
    rnd = random.Random(21)
    # the nose: the bridge with a pointed tip
    bands, caps = tube(bm, (NOSE[0], 0, 0), (NOSE[1], 0, 0),
                       [(0, 4), (0.08, 12), (0.25, 18), (0.42, 21), (1, 21)], SIDES)
    for band in bands:
        rusty(tag, band, rnd, "steel", 0.08)
    tag(caps, "graphite")
    # the crew drum, collars over its joints
    x0, x1, r = HAB
    prof = [(k / 6, r) for k in range(7)]
    bands, caps = tube(bm, (x0, 0, 0), (x1, 0, 0), prof, SIDES)
    for band in bands:
        rusty(tag, band, rnd, "concrete", 0.14)
    tag(caps, "graphite")
    for x in (x0 + 3, (x0 + x1) / 2, x1 - 3):
        ring_band(bm, tag, x, r + 1.5, 3)
    ring_band(bm, tag, x0, 24, 5)
    ring_band(bm, tag, x1, 24, 5)
    # an antenna mast and a dish on the bridge
    tag(rod(bm, (-170, 18, 0), (-170, 46, 0), 0.9), "graphite")
    tag(cone(bm, (-182, 30, 0), (-190, 30, 0), 9, 6), "steel")
    tag(rod(bm, (-178, 22, 0), (-182, 30, 0), 0.8), "graphite")
    # the spine's front half, torn at x = 0 when broken
    sx0, _, sr = SPINE
    nb = 6
    prof = [(k / nb, sr) for k in range(nb + 1)]
    jag = None
    if broken:
        jr = random.Random(5)
        cuts = [(jr.uniform(-1, 7), jr.uniform(0.82, 1.06)) for _ in range(SIDES)]
        jag = lambda i: cuts[i]
    bands, caps = tube(bm, (sx0, 0, 0), (0, 0, 0), prof, SIDES, jag=jag)
    for band in bands:
        rusty(tag, band, rnd, "steel", 0.12)
    tag(caps[:1], "graphite")
    tag(caps[1:], "soot" if broken else "graphite")  # the torn end: a burnt, jagged face
    for x in (-43.5, -30.5, -16):
        ring_band(bm, tag, x, sr + 1.5, 2.5)
    # cargo containers strapped on the spine
    colors = ["rust", "blue", "yellow", "graphite", "rust", "blue"]
    a = apothem(sr) + 3.7
    n = 0
    for x in (-50, -37, -24):
        for (cy, cz, sz) in ((a, 0, (10, 8, 16)), (0, -a, (10, 16, 8)), (0, a, (10, 16, 8))):
            tag(box(bm, (x, cy, cz), sz), colors[n % len(colors)])
            n += 1
    if broken:
        # out of the tear: bent girders and loose cables
        torn(bm, tag, -1, random.Random(31))
        for g, c, s in PORTHOLES:
            if c[0] < 0:
                tag(box(bm, c, s), "soot")


def torn(bm, tag, side, rr):
    """Bent girders and loose cables sticking out of a torn end (side -1: toward +X from the front half)."""
    for _ in range(7):
        ang = rr.uniform(0, 2 * math.pi)
        r = rr.uniform(8, 18)
        a = Vector((-side * -2, r * math.cos(ang), r * math.sin(ang)))
        b = a + Vector((-side * rr.uniform(6, 14), rr.uniform(-6, 6), rr.uniform(-6, 6)))
        tag(rod(bm, a, b, rr.uniform(0.8, 1.4)), rr.choice(["graphite", "dark", "rust_dark"]))
    for _ in range(4):
        ang = rr.uniform(0, 2 * math.pi)
        a = Vector((side * 2, 12 * math.cos(ang), 12 * math.sin(ang)))
        b = a + Vector((-side * rr.uniform(10, 18), rr.uniform(-8, 2), rr.uniform(-4, 4)))
        tag(rod(bm, a, b, 0.5), rr.choice(["red", "yellow"]))


def build_back(bm, tag, broken):
    rnd = random.Random(22)
    _, sx1, sr = SPINE
    nb = 6
    prof = [(k / nb, sr) for k in range(nb + 1)]
    jag = None
    if broken:
        jr = random.Random(6)
        cuts = [(jr.uniform(-1, 7), jr.uniform(0.82, 1.06)) for _ in range(SIDES)]
        jag = lambda i: cuts[i]
    # built from the far end toward the break, so the torn ring is the last one
    bands, caps = tube(bm, (sx1, 0, 0), (0, 0, 0), prof, SIDES, jag=jag)
    for band in bands:
        rusty(tag, band, rnd, "steel", 0.12)
    tag(caps[:1], "graphite")
    tag(caps[1:], "soot" if broken else "graphite")
    for x in (14, 50):
        ring_band(bm, tag, x, sr + 1.5, 2.5)
    # the radiators: big ribbed fins up and down
    a = apothem(sr)
    for ys in (1, -1):
        tag(box(bm, (32, ys * (a + 22.5), 0), (40, 40, 1.4)), "graphite")
        for k in range(5):
            tag(box(bm, (32, ys * (a + 5 + k * 8), 0), (38, 4, 2.2)), "cream" if k % 2 == 0 else "steel")
        tag(box(bm, (32, ys * (a + 1.5), 0), (10, 4, 6)), "dark")  # the fin's root
    # the engine room
    ex0, ex1, er = ENGINE
    bands, caps = tube(bm, (ex0, 0, 0), (ex1, 0, 0), [(k / 4, er) for k in range(5)], SIDES)
    for band in bands:
        rusty(tag, band, rnd, "graphite", 0.1)
    tag(caps, "dark")
    ring_band(bm, tag, ex0 + 3, er + 1.5, 3, "yellow")
    ring_band(bm, tag, ex1 - 2, er + 1.5, 3, "dark")
    # the tow eye (where the cable hooks on)
    tag(box(bm, TOW_EYE, (4, 4, 4)), "yellow")
    # the nozzle: a bell open at the back, walls inside and out
    nx0, nx1 = NOZZLE
    outer = [(0, 11), (0.2, 12), (0.6, 17), (1, 22)]
    inner = [(0, 9), (0.2, 10), (0.6, 15), (1, 20.5)]
    bands, _ = tube(bm, (nx0, 0, 0), (nx1, 0, 0), outer, SIDES, cap_a=False, cap_b=False)
    for band in bands:
        tag(band, "dark")
    bands, _ = tube(bm, (nx1, 0, 0), (nx0, 0, 0), [(1 - k, r) for k, r in reversed(inner)], SIDES, cap_a=False, cap_b=False)
    for band in bands:
        tag(band, "soot")
    rim, _ = tube(bm, (nx1, 0, 0), (nx1 + 0.01, 0, 0), [(0, 22), (1, 20.5)], SIDES, cap_a=False, cap_b=False)
    tag(rim[0], "graphite")
    tag(tube(bm, (nx0 + 4, 0, 0), (nx0 + 5, 0, 0), [(0, 10), (1, 10)], SIDES)[1], "soot")  # the throat
    if broken:
        torn(bm, tag, 1, random.Random(32))
        for g, c, s in PORTHOLES:
            if c[0] > 0:
                tag(box(bm, c, s), "soot")


def build_ship(bm, tag):
    build_front(bm, tag, False)
    build_back(bm, tag, False)


def build_front_half(bm, tag):
    build_front(bm, tag, True)


def build_back_half(bm, tag):
    build_back(bm, tag, True)


def windows(group):
    def fn(bm, tag):
        for g, c, s in PORTHOLES:
            if g == group:
                tag(box(bm, c, s), "yellow")
    return fn


def build_beacons(bm, tag):
    ae, asp, ah = apothem(ENGINE[2]), apothem(SPINE[2]), apothem(HAB[2])
    for c in [(-170, 47.5, 0), (-196.5, 0, 0), (80, ae + 1.2, 0), (80, -ae - 1.2, 0),
              (32, asp + 44, 0), (32, -asp - 44, 0), (-100, ah + 1.2, 0)]:
        tag(box(bm, c, (3, 3, 3)), "red")


def build_engine_glow(bm, tag):
    nx0, nx1 = NOZZLE
    tag(tube(bm, (nx0 + 5.5, 0, 0), (nx0 + 6, 0, 0), [(0, 9.5), (1, 9.5)], SIDES)[1], "glow")  # the hot throat
    bands, caps = tube(bm, (nx0 + 6, 0, 0), (nx1 + 48, 0, 0), [(0, 9), (0.3, 17), (0.55, 13), (1, 0.6)], SIDES)
    for band in bands:  # the flame: filling the bell, then a long point
        tag(band, "glow")
    tag(caps, "glow")


# ---------- the tug: a stubby yellow tow ship at its place off the stern, nose toward Earth ----------
TUG_AT = Vector((168, 12, 60))
TUG_DIR = (EARTH_POS - TUG_AT).normalized()
TUG_SCALE = 1.5


def tug_frame():
    """The tug's own axes: Z forward (toward Earth), Y up."""
    return frame(TUG_AT, TUG_AT + TUG_DIR, 0)


def build_tug(bm, tag):
    m = tug_frame()

    def at(x, y, z):
        return m @ Vector((x, y, z))

    def tbox(c, s, key):
        k = TUG_SCALE
        faces = box(bm, (0, 0, 0), [x * k for x in s])
        verts = {v for f in faces for v in f.verts}
        for v in verts:
            v.co = at(v.co.x + c[0] * k, v.co.y + c[1] * k, v.co.z + c[2] * k)
        tag(faces, key)

    tbox((0, 0, 0), (14, 12, 26), "yellow")  # the body
    tbox((0, 0, 0), (14.6, 3, 26.6), "dark")  # a dark belt round it
    tbox((0, 5, 10), (10, 5, 8), "yellow")  # the cabin
    tbox((0, 5.6, 14.2), (8, 3, 0.8), "soot")  # the windscreen
    for sx in (-1, 1):  # thruster pods
        tbox((sx * 10, -1, -4), (6, 6, 18), "graphite")
        tbox((sx * 10, -1, -13.5), (4, 4, 1.5), "soot")
    tbox((0, -4, -14), (4, 4, 4), "dark")  # the hook at the back
    tbox((0, 9, -6), (1, 8, 1), "graphite")  # a short mast for the amber light


def build_tug_glow(bm, tag):
    m = tug_frame()
    faces = box(bm, (0, 0, 0), (2.6 * TUG_SCALE,) * 3)
    verts = {v for f in faces for v in f.verts}
    for v in verts:
        v.co = m @ (v.co + Vector((0, 14, -6)) * TUG_SCALE)
    tag(faces, "yellow")


def tug_hook():
    return tug_frame() @ (Vector((0, -4, -16)) * TUG_SCALE)


def build_cable(bm, tag):
    a, b = TOW_EYE + Vector((0, 0, 2)), tug_hook()
    mid = (a + b) / 2 + Vector((0, -6, 0))  # a little slack
    tag(rod(bm, a, mid, 0.6, 6), "graphite")
    tag(rod(bm, mid, b, 0.6, 6), "graphite")


# ---------- Earth, far behind ----------
# made-up continents (not any real map): (centre, angular radius); two face the ship, one is round the back
FACING = -EARTH_POS.normalized()
CONTINENTS = [
    ((FACING + Vector((0.35, 0.4, 0))).normalized(), 0.5),
    ((FACING + Vector((-0.5, -0.35, 0.1))).normalized(), 0.36),
    ((-FACING + Vector((0.2, 0.3, 0))).normalized(), 0.6),
]


def earth_key(p):
    """The colour of Earth at a unit-sphere point."""
    if abs(p.y) > 0.88:
        return "cream"  # the ice caps
    if math.sin(p.x * 9 + p.y * 4) * math.sin(p.z * 8 - p.y * 5) > 0.72:
        return "cream"  # cloud streaks
    for centre, radius in CONTINENTS:
        wobble = 0.09 * math.sin(p.x * 11 + 1) + 0.07 * math.sin(p.z * 13 + p.y * 7)
        ang = p.angle(centre)
        if ang < radius + wobble:
            return "land_dry" if ang < radius * 0.4 else "land"
    return "ocean_deep" if math.sin(p.x * 5 - p.z * 3) > 0.6 else "ocean"


def build_earth(bm, tag):
    for f in ball(bm, EARTH_POS, EARTH_R, 4):
        tag([f], earth_key(((f.calc_center_median() - EARTH_POS)).normalized()))


def build_puff(bm, tag):
    tag(ball(bm, (0, 0, 0), 1.0, 1), "cream")


def build_ring(bm, tag):
    faces = []
    n = 32
    for i in range(n):  # flat in the stage's XZ plane
        a0, a1 = 2 * math.pi * i / n, 2 * math.pi * (i + 1) / n
        quad = [(0.82 * math.cos(a0), 0.82 * math.sin(a0)), (math.cos(a0), math.sin(a0)), (math.cos(a1), math.sin(a1)), (0.82 * math.cos(a1), 0.82 * math.sin(a1))]
        top = [bm.verts.new((x, 0.03, z)) for x, z in reversed(quad)]
        bot = [bm.verts.new((x, -0.03, z)) for x, z in quad]
        faces += [bm.faces.new(top), bm.faces.new(bot)]
    tag(faces, "cream")


# (name, builder, outline thickness or 0, plain material?)
PARTS = [
    ("Ship", build_ship, OUTLINE, False),
    ("GlowWindows1", windows(1), 0, True),
    ("GlowWindows2", windows(2), 0, True),
    ("GlowWindows3", windows(3), 0, True),
    ("GlowWindows4", windows(4), 0, True),
    ("GlowBeacons", build_beacons, 0, True),
    ("GlowEngine", build_engine_glow, 0, True),
    ("FrontHalf", build_front_half, OUTLINE, False),
    ("BackHalf", build_back_half, OUTLINE, False),
    ("Tug", build_tug, OUTLINE * 0.6, False),
    ("GlowTug", build_tug_glow, 0, True),
    ("Cable", build_cable, 0, True),
    ("Earth", build_earth, 0, False),
    ("Puff", build_puff, 0, True),
    ("Ring", build_ring, 0, True),
]

# stage (X, Y up, Z) -> Blender (-X, Z, Y): a turn, not a mirror (det = +1)
TO_BLENDER = Matrix(((-1, 0, 0, 0), (0, 0, 1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))


def build(name, fn, outline):
    bm = bmesh.new()
    key = bm.faces.layers.int.new("key")

    def tag(faces, k):
        for f in faces:
            f[key] = KEYS.index(k)
    fn(bm, tag)
    bm.normal_update()
    shade_layer = bm.faces.layers.int.new("shade")
    for f in bm.faces:
        f[shade_layer] = ["light", "mid", "dark"].index(shade_of(f.normal))
    bmesh.ops.transform(bm, matrix=TO_BLENDER, verts=bm.verts[:])
    bm.normal_update()
    outline_me = None
    if outline:
        ob = bm.copy()
        ob.normal_update()
        normals = {v: v.normal.copy() for v in ob.verts}
        for v in ob.verts:
            v.co += normals[v] * outline
        bmesh.ops.reverse_faces(ob, faces=ob.faces[:])
        ob.loops.layers.uv.new("UVMap")
        outline_me = bpy.data.meshes.new(name + "Outline")
        ob.to_mesh(outline_me)
        ob.free()
    uv = bm.loops.layers.uv.new("UVMap")
    for f in bm.faces:
        u0, v0, du, dv = area_uv(KEYS[f[key]], ["light", "mid", "dark"][f[shade_layer]])
        for l in f.loops:
            l[uv].uv = (u0 + du / 2, v0 + dv / 2)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    return me, outline_me


def plain_mat(name, rgb):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = 1.0
    m.use_backface_culling = True  # like Roblox: the outline shell shows only round the edges
    return m


def make_obj(name, me, mat):
    for p in me.polygons:
        p.use_smooth = False
    me.materials.append(mat)
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def blender_point(p):
    return TO_BLENDER @ Vector(p)


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    img = build_texture()
    body = bpy.data.materials.new("GameOverShip")
    body.use_nodes = True
    nt = body.node_tree
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    tex.interpolation = "Closest"
    nt.links.new(tex.outputs["Color"], nt.nodes["Principled BSDF"].inputs["Base Color"])
    nt.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1.0
    body.use_backface_culling = True
    outline_mat = plain_mat("Outline", OUTLINE_RGB)
    plain = plain_mat("Plain", COLORS["cream"])
    plain_mats = {"GlowBeacons": plain_mat("BeaconPlain", COLORS["red"]), "GlowEngine": plain_mat("EnginePlain", COLORS["glow"]),
                  "GlowTug": plain_mat("TugPlain", COLORS["yellow"]), "Cable": plain_mat("CablePlain", COLORS["graphite"])}
    window_mat = plain_mat("WindowPlain", COLORS["yellow"])
    for i in range(1, 5):
        plain_mats["GlowWindows%d" % i] = window_mat

    objs = {}
    report = {}
    for name, fn, outline, is_plain in PARTS:
        me, ome = build(name, fn, outline)
        objs[name] = make_obj(name, me, (plain_mats.get(name) or plain) if is_plain else body)
        report[name] = len(me.polygons)
        if ome:
            o = make_obj(name + "Outline", ome, outline_mat)
            o.visible_shadow = False
            objs[name + "Outline"] = o
            report[name + "Outline"] = len(ome.polygons)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    me = bpy.data.meshes.new("Origin")
    bm.to_mesh(me)
    bm.free()
    objs["Origin"] = make_obj("Origin", me, plain)

    bpy.ops.object.select_all(action="DESELECT")
    for o in objs.values():
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs["Ship"]
    bpy.ops.export_scene.fbx(
        filepath=os.path.join(HERE, "GameOverSet.fbx"), use_selection=True, object_types={"MESH"},
        mesh_smooth_type="FACE", path_mode="COPY", embed_textures=True, axis_forward="-Z", axis_up="Y",
    )

    # previews: the whole ship with Earth, the broken ship, the tug at the stern
    for n in ("Puff", "Ring", "Origin"):
        objs[n].hide_render = True
    sun = bpy.data.lights.new("Sun", "SUN"); sun.energy = 3.0
    so = bpy.data.objects.new("Sun", sun); so.rotation_euler = (math.radians(50), 0, math.radians(-30))
    scene.collection.objects.link(so)
    world = bpy.data.worlds.new("World"); scene.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.01, 0.01, 0.02, 1)
    cam = bpy.data.cameras.new("Cam"); cam.lens = 17.5; cam.clip_end = 8000  # ~ Roblox FieldOfView 60
    co = bpy.data.objects.new("Cam", cam); scene.collection.objects.link(co); scene.camera = co
    for engine in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            scene.render.engine = engine
            break
        except Exception:
            pass
    scene.view_settings.view_transform = "Standard"
    scene.render.resolution_x, scene.render.resolution_y = 1280, 720

    def shoot(fname, pos, look):
        co.location = blender_point(pos)
        co.rotation_euler = (blender_point(look) - co.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = os.path.join(HERE, fname)
        bpy.ops.render.render(write_still=True)

    broken = ["FrontHalf", "FrontHalfOutline", "BackHalf", "BackHalfOutline"]
    whole = ["Ship", "ShipOutline", "GlowBeacons", "GlowEngine"] + ["GlowWindows%d" % i for i in range(1, 5)]
    tug = ["Tug", "TugOutline", "GlowTug", "Cable"]
    for n in broken + tug:
        objs[n].hide_render = True
    shoot("preview_whole.png", (54, 40, -203), (0, 0, 0))  # the close shot (Config.GameOver, yaw 15)
    for n in whole:
        objs[n].hide_render = True
    for n in broken:
        objs[n].hide_render = False
    # pull the halves apart a little like the scene does (about the origin, along the ship)
    for n, side in (("FrontHalf", -1), ("FrontHalfOutline", -1), ("BackHalf", 1), ("BackHalfOutline", 1)):
        objs[n].location = blender_point((side * 45, 0, 0))
        objs[n].rotation_euler = (0, side * math.radians(14), 0)  # a stage Z turn = a Blender Y turn
    shoot("preview_broken.png", (120, 120, -420), (0, 0, 0))
    for n in broken:
        objs[n].hide_render = True
        objs[n].location = (0, 0, 0)
        objs[n].rotation_euler = (0, 0, 0)
    for n in whole + tug:
        objs[n].hide_render = False
    objs["GlowEngine"].hide_render = True
    shoot("preview_tug.png", (120, 35, -230), (60, 0, 0))  # Config.GameOver.Closing's close shot
    # Earth's picture: seen from the ship, square, transparent round it
    for o in objs.values():
        o.hide_render = o.name != "Earth"
    view = EARTH_POS.normalized()
    co.location = blender_point(EARTH_POS - view * 3000)
    co.rotation_euler = (blender_point(EARTH_POS) - co.location).to_track_quat("-Z", "Y").to_euler()
    cam.type = "ORTHO"
    cam.ortho_scale = EARTH_R * 2 * 1.01
    scene.render.film_transparent = True
    scene.render.resolution_x = scene.render.resolution_y = 512
    # lit from over the viewer's left shoulder: most of it day, the night side thin on the right
    light = co.rotation_euler.to_matrix() @ Vector((-0.55, 0.5, 1)).normalized()
    so.rotation_euler = light.to_track_quat("Z", "Y").to_euler()
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.06, 0.06, 0.08, 1)
    scene.render.filepath = os.path.join(HERE, "earth.png")
    bpy.ops.render.render(write_still=True)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "game_over_ship.blend"))
    print("GAME OVER SHIP DONE", report)


if __name__ == "__main__":  # imported by art/cycle-screen/cycle_backdrop.py for the ship's shapes
    main()
