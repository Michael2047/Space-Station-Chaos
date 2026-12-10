# The porthole of the end-of-cycle screen (DaySummaryController; user's pick, 2026-12-10), in place of the
# old day clock (sun and moon). Same parts and the same turn as the clock, so the screen's code stays:
#   ClockBody: a ship's porthole: a bolted flange, a hull plate with a round window in its upper half
#              (the stats panel covers the lower half), a thick window ring, glass glints
#   ClockDisc: space behind the plate, turning about the plate's axis. At the start the window shows a big
#              Earth; the disc turns half a circle and a small, far Earth (and Mars further on) comes into
#              the window: one more cycle further from home. Stars all round, so the turn is seen.
# Axes: Blender X = across the face, Z = up, -Y = the front (the face). The disc turns about Y.
# In Roblox (axis_forward -Z): the face looks to -Z, the disc turns about Z.
# Run:  "C:\Program Files\Blender Foundation\Blender 5.2\blender.exe" --background --python cycle_porthole.py
# Output: CyclePorthole.fbx (ClockBody, ClockBodyOutline, ClockDisc, ClockDiscOutline), cycle_porthole_body.png,
#         cycle_porthole.blend, preview_start.png, preview_end.png, preview_side.png

import bpy, bmesh, math, os, random
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))


def hex_rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))


COLORS = {
    "steel": hex_rgb("#8A94A3"), "graphite": hex_rgb("#4A515C"), "dark": hex_rgb("#3A414C"),
    "space": hex_rgb("#141B33"),  # Reactor Blue taken far down to the dark
    "ocean": hex_rgb("#2F6FBF"), "land": hex_rgb("#5E7F4A"),
    "cream": hex_rgb("#F2E9D0"), "yellow": hex_rgb("#FFC531"), "rust": hex_rgb("#D2732B"),
    "glass": hex_rgb("#9FC4E8"),
    "outline": hex_rgb("#1B1F27"),
}
COLOR_KEYS = ["steel", "graphite", "dark", "space", "ocean", "land", "cream", "yellow", "rust", "glass"]
OUTLINE = 0.035

TEX, CELL = 64, 8
SHADES = {"light": 1.1, "mid": 1.0, "dark": 0.84}
CELLS = {}
for i, key in enumerate(COLOR_KEYS):  # two colours per row, 3 shades each
    row, col0 = i // 2, (i % 2) * 3
    for j, shade in enumerate(["light", "mid", "dark"]):
        CELLS[(key, shade)] = (col0 + j, row)
CELLS[("outline", "mid")] = (6, 0)
KEYS = COLOR_KEYS

# sizes (studs), like the old clock: the screen's camera stands off by the body's radius
R_FLANGE = 2.15  # the bolted ring round the plate
R_PLATE = 1.9  # the hull plate (under the flange)
R_DISC = 1.84
WIN = (0.0, 0.95)  # the window's centre (x, z): in the upper half
WIN_R = 0.72  # the hole
WIN_RING = 0.9  # the thick ring round it
PLATE_Y = (-0.16, -0.05)  # the plate: front, back
DISC_Y = (0.0, 0.12)  # the disc: front, back (in front of it: Earth, stars)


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
                if key not in ("outline", "space", "ocean", "glass"):
                    if r < 0.05:
                        c = clamp(base, 0.86)  # grime
                    elif r < 0.08:
                        c = clamp(base, 1.12)  # scuff
                px[cy * CELL + (CELL - 1 - y)][cx * CELL + x] = c
    scale = 8
    big = TEX * scale
    img = bpy.data.images.new("CyclePortholeBody", big, big, alpha=False)
    flat = []
    for y in range(big):
        row = px[y // scale]
        for x in range(big):
            flat.extend((*row[x // scale], 1.0))
    img.pixels = flat
    img.filepath_raw = os.path.join(HERE, "cycle_porthole_body.png")
    img.file_format = "PNG"
    img.save()
    return img


def area_uv(key, shade):
    inset = 1.0 / TEX
    cx, cy = CELLS[(key, shade)]
    return cx * CELL / TEX + inset, cy * CELL / TEX + inset, CELL / TEX - 2 * inset, CELL / TEX - 2 * inset


def shade_of(n):
    # the face looks to -Y: front faces are "mid", rims lit from the upper left
    if n.y < -0.5:
        return "mid"
    if n.z > 0.3 or n.x < -0.3:
        return "light"
    return "dark"


# ---------- shape helpers (points in the face plane: (x, z)) ----------
def polar(r, a, centre=(0.0, 0.0)):
    """Point at radius r, angle a from straight up, clockwise as seen from the front."""
    return (centre[0] + r * math.sin(a), centre[1] + r * math.cos(a))


def prism(bm, pts, y0, y1):
    """A convex polygon (x, z) extruded from y0 (front) to y1 (back)."""
    front = [bm.verts.new((x, y0, z)) for x, z in pts]
    back = [bm.verts.new((x, y1, z)) for x, z in pts]
    faces = [bm.faces.new(front), bm.faces.new(list(reversed(back)))]
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        faces.append(bm.faces.new((front[j], front[i], back[i], back[j])))
    centre = Vector((sum(p[0] for p in pts) / n, (y0 + y1) / 2, sum(p[1] for p in pts) / n))
    bm.normal_update()
    for f in faces:
        if (f.calc_center_median() - centre).dot(f.normal) < 0:
            f.normal_flip()
    return faces


def ring(bm, r0, r1, segs, y0, y1, centre=(0.0, 0.0)):
    """A full ring from radius r0 to r1 round `centre`, one block per segment."""
    faces = []
    for i in range(segs):
        b0, b1 = 2 * math.pi * i / segs, 2 * math.pi * (i + 1) / segs
        faces += prism(bm, [polar(r0, b0, centre), polar(r1, b0, centre), polar(r1, b1, centre), polar(r0, b1, centre)], y0, y1)
    return faces


def ngon(r, sides, centre=(0, 0), rot=0.0):
    return [(centre[0] + r * math.sin(rot + 2 * math.pi * i / sides), centre[1] + r * math.cos(rot + 2 * math.pi * i / sides)) for i in range(sides)]


def circle_z(r, cx, cz, x):
    """The circle's (top, bottom) z at x, or None outside it."""
    d = r * r - (x - cx) ** 2
    if d < 0:
        return None
    h = math.sqrt(d)
    return cz + h, cz - h


# ---------- the body: flange, hull plate with the window, window ring, glints ----------
def porthole_body(bm, tag):
    tag(ring(bm, R_PLATE - 0.02, R_FLANGE, 24, -0.27, 0.3), "graphite")  # the flange
    # the hull plate with a round hole: vertical strips (each a convex trapezoid), split round the hole
    n = 24
    plate = []
    for i in range(n):
        x0 = -R_PLATE + 2 * R_PLATE * i / n
        x1 = x0 + 2 * R_PLATE / n
        o0, o1 = circle_z(R_PLATE, 0, 0, x0), circle_z(R_PLATE, 0, 0, x1)
        if o0 is None:
            o0 = (0.0, 0.0)
        if o1 is None:
            o1 = (0.0, 0.0)
        h0, h1 = circle_z(WIN_R, WIN[0], WIN[1], x0), circle_z(WIN_R, WIN[0], WIN[1], x1)
        if h0 is None and h1 is None:
            plate += prism(bm, [(x0, o0[1]), (x1, o1[1]), (x1, o1[0]), (x0, o0[0])], PLATE_Y[0], PLATE_Y[1])
            continue
        # the strip crosses the hole: an edge outside it uses the hole's centre height (a sliver)
        h0 = h0 or (WIN[1], WIN[1])
        h1 = h1 or (WIN[1], WIN[1])
        plate += prism(bm, [(x0, o0[1]), (x1, o1[1]), (x1, h1[1]), (x0, h0[1])], PLATE_Y[0], PLATE_Y[1])  # below
        plate += prism(bm, [(x0, h0[0]), (x1, h1[0]), (x1, o1[0]), (x0, o0[0])], PLATE_Y[0], PLATE_Y[1])  # above
    tag(plate, "steel")
    tag(prism(bm, ngon(R_PLATE, 24), 0.2, 0.3), "dark")  # back plate behind the disc
    tag(ring(bm, WIN_R - 0.02, WIN_RING, 20, -0.34, PLATE_Y[0] + 0.01, WIN), "graphite")  # the window ring
    for k in range(6):  # bolts on the window ring
        x, z = polar((WIN_R + WIN_RING) / 2, math.pi / 6 + k * math.pi / 3, WIN)
        tag(prism(bm, ngon(0.055, 6, (x, z)), -0.39, -0.34), "steel")
    for k in range(8):  # bolts on the flange
        x, z = polar((R_PLATE + R_FLANGE) / 2, math.pi / 8 + k * math.pi / 4)
        tag(prism(bm, ngon(0.07, 6, (x, z)), -0.32, -0.27), "steel")
    # plate seams and rivets under the window (the panel covers most of it)
    for x in (-1.1, 1.1):
        tag(prism(bm, [(x - 0.03, -1.5), (x + 0.03, -1.5), (x + 0.03, 0.2), (x - 0.03, 0.2)], -0.19, PLATE_Y[0]), "graphite")
    for x, z in [(-1.35, 0.55), (1.35, 0.55), (-1.5, -0.2), (1.5, -0.2)]:
        tag(prism(bm, ngon(0.045, 6, (x, z)), -0.2, PLATE_Y[0]), "dark")
    # the yellow marker on the flange top, pointing down at the window
    tag(prism(bm, [(-0.16, R_FLANGE - 0.02), (0.16, R_FLANGE - 0.02), (0, R_PLATE - 0.12)], -0.34, -0.2), "yellow")
    # glass glints: two thin streaks across the window's upper left
    for off, w in ((0.0, 0.05), (0.14, 0.03)):
        a = (WIN[0] - 0.5 + off, WIN[1] + 0.12 + off)
        b = (WIN[0] - 0.12 + off, WIN[1] + 0.5 + off)
        d = (w * 0.7, -w * 0.7)
        tag(prism(bm, [(a[0] - d[0], a[1] - d[1]), (a[0] + d[0], a[1] + d[1]), (b[0] + d[0], b[1] + d[1]), (b[0] - d[0], b[1] - d[1])], -0.12, -0.1), "glass")


# ---------- the disc: space, a big Earth on top, a small far one (and Mars) below, stars ----------
def earth(bm, tag, c, r, sides, z0):
    """A flat low-poly Earth: ocean, two continents, an ice cap, a cloud streak (made up, not a real map)."""
    tag(prism(bm, ngon(r, sides, c, math.pi / sides), z0, DISC_Y[0]), "ocean")
    if r < 0.3:  # a far Earth: one patch of land is enough
        tag(prism(bm, [(c[0] - 0.4 * r, c[1] + 0.3 * r), (c[0] + 0.1 * r, c[1] + 0.5 * r), (c[0] + 0.2 * r, c[1] - 0.2 * r), (c[0] - 0.3 * r, c[1] - 0.1 * r)], z0 - 0.02, z0), "land")
        return
    def p(x, z):
        return (c[0] + x * r, c[1] + z * r)
    tag(prism(bm, [p(-0.62, 0.35), p(-0.2, 0.62), p(0.12, 0.42), p(0.05, -0.05), p(-0.45, -0.25)], z0 - 0.02, z0), "land")
    tag(prism(bm, [p(0.3, -0.05), p(0.62, 0.1), p(0.55, -0.45), p(0.2, -0.6)], z0 - 0.02, z0), "land")
    tag(prism(bm, [p(-0.3, 0.88), p(0.3, 0.88), p(0.22, 0.95), p(-0.22, 0.95)], z0 - 0.02, z0), "cream")  # ice
    tag(prism(bm, [p(-0.75, -0.42), p(-0.1, -0.55), p(-0.12, -0.63), p(-0.7, -0.52)], z0 - 0.05, z0 - 0.035), "cream")  # cloud


def porthole_disc(bm, tag):
    tag(prism(bm, ngon(R_DISC, 16, rot=math.pi / 16), DISC_Y[0], DISC_Y[1]), "space")
    earth(bm, tag, WIN, 0.6, 16, -0.05)  # at the start: big and near
    far = (-WIN[0], -WIN[1])  # drawn upside down: the disc turns 180 degrees to show it
    earth(bm, tag, (far[0] + 0.12, far[1] + 0.1), 0.13, 10, -0.05)  # after the turn: small and far
    tag(prism(bm, ngon(0.07, 8, (far[0] - 0.33, far[1] - 0.3)), -0.05, DISC_Y[0]), "rust")  # Mars, ahead
    # stars: little diamonds everywhere except on the Earths
    rnd = random.Random(5)
    spots = []
    tries = 0
    while len(spots) < 46 and tries < 5000:
        tries += 1
        x, z = rnd.uniform(-1.75, 1.75), rnd.uniform(-1.75, 1.75)
        if math.hypot(x, z) > R_DISC - 0.12:
            continue
        if math.hypot(x - WIN[0], z - WIN[1]) < 0.7 or math.hypot(x - far[0] - 0.12, z - far[1] - 0.1) < 0.25:
            continue
        if math.hypot(x - far[0] + 0.33, z - far[1] + 0.3) < 0.15:
            continue
        if any(math.hypot(x - sx, z - sz) < 0.24 for sx, sz, _ in spots):
            continue
        spots.append((x, z, rnd.uniform(0.035, 0.07)))
    stars = []
    for x, z, s in spots:
        stars += prism(bm, [(x, z + s), (x + s * 0.75, z), (x, z - s), (x - s * 0.75, z)], -0.04, DISC_Y[0])
    tag(stars, "cream")


MODELS = [("ClockBody", porthole_body), ("ClockDisc", porthole_disc)]


def weld(bm):
    """Blocks built side by side become one solid: shared corners merged, the walls between two blocks
    (the same face twice) removed (found by their corners BEFORE merging), so no inner outlines and seams."""
    def spot(v):
        return tuple(round(c, 4) for c in v.co)

    seen = {}
    for f in bm.faces:
        seen.setdefault(frozenset(spot(v) for v in f.verts), []).append(f)
    inner = [f for group in seen.values() if len(group) > 1 for f in group]
    bmesh.ops.delete(bm, geom=inner, context="FACES_ONLY")
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-4)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")


def build(name, fn):
    bm = bmesh.new()
    key = bm.faces.layers.int.new("key")

    def tag(faces, k):
        for f in faces:
            f[key] = KEYS.index(k)
    fn(bm, tag)
    weld(bm)
    bm.normal_update()

    ob = bm.copy()  # the outline: an inflated copy turned inside out
    ob.normal_update()
    normals = {v: v.normal.copy() for v in ob.verts}
    for v in ob.verts:
        v.co += normals[v] * OUTLINE
    bmesh.ops.reverse_faces(ob, faces=ob.faces[:])
    ob.loops.layers.uv.new("UVMap")
    outline_me = bpy.data.meshes.new(name + "Outline")
    ob.to_mesh(outline_me)
    ob.free()

    uv = bm.loops.layers.uv.new("UVMap")
    for f in bm.faces:
        u0, v0, du, dv = area_uv(KEYS[f[key]], shade_of(f.normal))
        for l in f.loops:
            l[uv].uv = (u0 + du / 2, v0 + dv / 2)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    tris = sum(len(p.vertices) - 2 for m in (me, outline_me) for p in m.polygons)
    return me, outline_me, tris


def plain_mat(name, rgb):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = 1.0
    m.use_backface_culling = True
    return m


def make_obj(name, me, mat):
    for p in me.polygons:
        p.use_smooth = False
    if not me.materials:
        me.materials.append(mat)
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    img = build_texture()
    body_mat = bpy.data.materials.new("CyclePorthole")
    body_mat.use_nodes = True
    nt = body_mat.node_tree
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    tex.interpolation = "Closest"
    nt.links.new(tex.outputs["Color"], nt.nodes["Principled BSDF"].inputs["Base Color"])
    nt.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1.0
    body_mat.use_backface_culling = True
    outline_mat = plain_mat("Outline", COLORS["outline"])

    objs, report = {}, {}
    for name, fn in MODELS:
        me, ome, tris = build(name, fn)
        report[name] = tris
        objs[name] = make_obj(name, me, body_mat)
        o = make_obj(name + "Outline", ome, outline_mat)
        o.visible_shadow = False
        objs[name + "Outline"] = o

    bpy.ops.object.select_all(action="DESELECT")
    for o in objs.values():
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs["ClockBody"]
    bpy.ops.export_scene.fbx(
        filepath=os.path.join(HERE, "CyclePorthole.fbx"), use_selection=True, object_types={"MESH"},
        mesh_smooth_type="FACE", path_mode="COPY", embed_textures=True, axis_forward="-Z", axis_up="Y",
    )

    # previews: the face at the start, after the turn, and from the side
    sun = bpy.data.lights.new("Key", "SUN"); sun.energy = 3.5; sun.use_shadow = False  # ViewportFrames have no shadows
    so = bpy.data.objects.new("Key", sun); so.rotation_euler = (math.radians(70), math.radians(-25), math.radians(-20))
    scene.collection.objects.link(so)
    world = bpy.data.worlds.new("World"); scene.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.05, 0.06, 0.08, 1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 3.0
    cam = bpy.data.cameras.new("Cam"); cam.lens = 50
    co = bpy.data.objects.new("Cam", cam)
    scene.collection.objects.link(co)
    scene.camera = co
    for engine in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            scene.render.engine = engine
            break
        except Exception:
            pass
    scene.view_settings.view_transform = "Standard"

    def shoot(loc, fname):
        co.location = loc
        co.rotation_euler = (Vector((0, 0, 0)) - co.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.resolution_x, scene.render.resolution_y = 700, 700
        scene.render.filepath = os.path.join(HERE, fname)
        bpy.ops.render.render(write_still=True)

    shoot((0.9, -11, 0.9), "preview_start.png")
    for name in ("ClockDisc", "ClockDiscOutline"):
        objs[name].rotation_euler = (0, math.pi, 0)  # the turn: about the face's axis
    shoot((0.9, -11, 0.9), "preview_end.png")
    shoot((7.5, -7.5, 2.5), "preview_side.png")
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "cycle_porthole.blend"))
    print("CYCLE PORTHOLE DONE", report)


main()
