# The background of the end-of-cycle screen (DaySummaryController; user's pick, 2026-12-10): our old ship
# (the same model as the game-over scene, art/game-over/game_over_ship.py) flying away from Earth among
# the stars. Two pictures: "dark" (the crew asleep: windows dark, the engine on low) while the porthole
# still shows the near Earth, and "lit" (a new cycle: windows lit, the engine bright) that fades in while
# the porthole's disc turns.
# Earth sits in the left third and the ship in the right third: the middle is covered by the porthole
# and the stats panel. The ship flies to the right and up, its flame pointing back at Earth.
# Style: chunky low-poly, flat shading, the ship's pixel atlas, the ship's dark outline shell.
# Run:  "C:\Program Files\Blender Foundation\Blender 5.2\blender.exe" --background --python cycle_backdrop.py [-- --small]
#       (--small: half size, for quick looks)
# Output (darker edges baked in): backdrop_dark.png, backdrop_lit.png (2048 x 1152) and, for Roblox (which may
# shrink big images), each cut into 2 x 2 tiles of 1024 x 576: backdrop_dark_1..4.png, backdrop_lit_1..4.png
# (1 top left, 2 top right, 3 bottom left, 4 bottom right). Upload them and put the ids in Config.DaySummary
# (NightImages = dark, MorningImages = lit).

import bpy, bmesh, math, os, random, sys
import numpy as np
from mathutils import Vector, Matrix, Quaternion

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "game-over"))
import game_over_ship as G  # noqa: E402  (its main() only runs as a script)

SMALL = "--small" in sys.argv
W, H = (1024, 576) if SMALL else (2048, 1152)
VIGNETTE = 0.7  # how dark the corners get (0 = none)
VIGNETTE_FROM = 0.45  # share of the way from the centre to a corner where the darkening starts
LENS = 40  # mm on Blender's 36 mm sensor: tan(half the width's angle) = 18 / LENS

# the shot, in the stage's space (see game_over_ship.py: nose to -X, up +Y, the camera's side -Z)
SHIP_TILT = math.radians(-48)  # about the stage's Z: the nose up
SHIP_YAW = math.radians(-30)  # about the stage's Y: the nose a little away from us
CAMERA = Vector((-10, -20, -870))
LOOK = Vector((-10, 0, 0))  # the ship's middle (nose -196 .. flame tip 176)
SHIP_AT = 0.31  # the camera turns left until the ship's middle shows this share of the width right of
# the picture's middle (turned, not a shifted frame: Earth at the other edge would stretch)
EARTH_AT = (-0.34, -0.22)  # Earth's centre on screen: x share of the width from the middle, y of the height
EARTH_SIZE = 0.62  # its diameter as a share of the screen's height
EARTH_DEPTH = 5000  # studs from the camera (behind the ship, in front of the stars)
STAR_DEPTH = 12000
STARS = 260


def lin(c):  # sRGB -> linear for material colours
    return tuple(((v + 0.055) / 1.055) ** 2.4 if v > 0.04045 else v / 12.92 for v in c)


def glow_mat(name, rgb, strength):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = 1.0
    b.inputs["Emission Color"].default_value = (*rgb, 1)
    b.inputs["Emission Strength"].default_value = strength
    return m


def set_glow(m, rgb, strength):
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Emission Color"].default_value = (*rgb, 1)
    b.inputs["Emission Strength"].default_value = strength


def place(ob, pos, rot):
    """Puts a mesh built in the stage's space (and turned into Blender's) at a stage point, turned by a
    stage rotation (3 x 3)."""
    T = G.TO_BLENDER.to_3x3()
    ob.matrix_world = Matrix.Translation(T @ Vector(pos)) @ (T @ rot @ T.inverted()).to_4x4()


def build_scene(scene):
    atlas = bpy.data.images.load(os.path.join(G.HERE, "game_over_ship_body.png"))
    body = bpy.data.materials.new("Ship")
    body.use_nodes = True
    nt = body.node_tree
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = atlas
    tex.interpolation = "Closest"
    nt.links.new(tex.outputs["Color"], nt.nodes["Principled BSDF"].inputs["Base Color"])
    nt.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1.0
    body.use_backface_culling = True
    outline = G.plain_mat("Outline", G.OUTLINE_RGB)
    glows = {
        "windows": glow_mat("Windows", G.COLORS["yellow"], 0.0),
        "beacons": glow_mat("Beacons", G.COLORS["red"], 0.0),
        "engine": glow_mat("Engine", G.COLORS["glow"], 0.0),
    }

    ship_rot = Matrix.Rotation(SHIP_YAW, 3, "Y") @ Matrix.Rotation(SHIP_TILT, 3, "Z")
    parts = [("Ship", G.build_ship, G.OUTLINE, body)]
    parts += [("GlowWindows%d" % i, G.windows(i), 0, glows["windows"]) for i in range(1, 5)]
    parts += [("GlowBeacons", G.build_beacons, 0, glows["beacons"]), ("GlowEngine", G.build_engine_glow, 0, glows["engine"])]
    for name, fn, thick, mat in parts:
        me, ome = G.build(name, fn, thick)
        place(G.make_obj(name, me, mat), (0, 0, 0), ship_rot)
        if ome:
            o = G.make_obj(name + "Outline", ome, outline)
            o.visible_shadow = False
            place(o, (0, 0, 0), ship_rot)

    def earth(bm, tag):
        for f in G.ball(bm, (0, 0, 0), 1.0, 4):
            tag([f], G.earth_key(f.calc_center_median().normalized()))
    me, _ = G.build("Earth", earth, 0)
    return G.make_obj("Earth", me, body), glows


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    for engine in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            scene.render.engine = engine
            break
        except Exception:
            pass
    scene.view_settings.view_transform = "Standard"
    scene.render.resolution_x, scene.render.resolution_y = W, H
    scene.render.resolution_percentage = 100

    earth, glows = build_scene(scene)

    cam = bpy.data.cameras.new("Cam")
    cam.lens = LENS
    cam.clip_end = STAR_DEPTH * 1.5
    co = bpy.data.objects.new("Cam", cam)
    scene.collection.objects.link(co)
    scene.camera = co
    T = G.TO_BLENDER.to_3x3()
    co.location = T @ CAMERA
    turn = math.atan(2 * SHIP_AT * 18 / LENS)
    co.rotation_euler = (Matrix.Rotation(turn, 3, "Z") @ (T @ LOOK - co.location)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.view_layer.update()
    m = co.matrix_world.to_3x3()
    right, up, forward = m.col[0].normalized(), m.col[1].normalized(), -m.col[2].normalized()
    tan_w = 18 / LENS  # half the width
    tan_h = tan_w * H / W

    def towards(sx, sy, depth):
        """A point `depth` studs ahead that shows at (sx, sy): shares of the width / height from the middle."""
        return co.location + (forward + right * (2 * sx * tan_w) + up * (2 * sy * tan_h)) * depth

    # Earth: at its spot, its lands (the side game_over_ship.py turns to the ship) turned to the camera
    pos = towards(EARTH_AT[0], EARTH_AT[1], EARTH_DEPTH)
    radius = EARTH_DEPTH * EARTH_SIZE * tan_h  # half the diameter: share of the height * the height's half-width
    earth.location = pos
    earth.rotation_mode = "QUATERNION"
    facing = T @ G.FACING
    earth.rotation_quaternion = facing.rotation_difference((co.location - pos).normalized())
    earth.scale = (radius, radius, radius)

    # stars: little glowing balls far behind, all over the picture
    rnd = random.Random(7)
    star_mats = [glow_mat("Star%d" % i, lin(G.hex_rgb(h)), s) for i, (h, s) in enumerate([("#F2E9D0", 5.0), ("#F2E9D0", 3.0), ("#9FC4E8", 4.0), ("#FFC531", 3.0)])]
    px = 2 * tan_w / W * STAR_DEPTH  # studs per pixel that far away
    for i in range(STARS):
        sx, sy = rnd.uniform(-0.52, 0.52), rnd.uniform(-0.52, 0.52)
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=1, radius=px * rnd.choice((0.9, 1.1, 1.3, 1.6, 2.2)) * (W / 2048))
        me = bpy.data.meshes.new("Star")
        bm.to_mesh(me)
        bm.free()
        me.materials.append(star_mats[0 if i % 7 else rnd.randrange(1, 4)])
        o = bpy.data.objects.new("Star", me)
        o.location = towards(sx, sy, STAR_DEPTH)
        scene.collection.objects.link(o)

    # light: a sun from the upper left (Earth's day side faces us), space round it nearly black
    sun = bpy.data.lights.new("Sun", "SUN")
    sun.energy = 3.0
    sun.color = lin(G.hex_rgb("#FFF1DC"))
    so = bpy.data.objects.new("Sun", sun)
    so.rotation_euler = (m @ Vector((0.55, -0.5, 1)).normalized()).to_track_quat("Z", "Y").to_euler()
    scene.collection.objects.link(so)
    world = bpy.data.worlds.new("World")
    scene.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (*lin(G.hex_rgb("#0B1020")), 1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 1.6

    def shot(name, windows, beacons, engine):
        set_glow(glows["windows"], *windows)
        set_glow(glows["beacons"], G.COLORS["red"], beacons)
        set_glow(glows["engine"], G.COLORS["glow"], engine)
        render(name)

    shot("backdrop_dark", (lin(G.hex_rgb("#2A2E36")), 0.0), 1.5, 0.5)  # asleep: dark glass, the engine low
    shot("backdrop_lit", (G.COLORS["yellow"], 5.0), 6.0, 1.4)  # a new cycle
    if not SMALL:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "cycle_backdrop.blend"))
    print("CYCLE BACKDROP DONE")


def render(name):
    scene = bpy.context.scene
    path = os.path.join(HERE, name + ("_small" if SMALL else "") + ".png")
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    img = bpy.data.images.load(path, check_existing=False)
    px = np.empty(W * H * 4, dtype=np.float32)
    img.pixels.foreach_get(px)
    px = px.reshape(H, W, 4)  # rows bottom-up
    # darker edges baked in (a UI vignette over the screen stopped the clock's ViewportFrame drawing)
    yy, xx = np.mgrid[0:H, 0:W]
    d = np.hypot((xx + 0.5) / W - 0.5, ((yy + 0.5) / H - 0.5) * H / W) / math.hypot(0.5, 0.5 * H / W)
    k = np.clip((d - VIGNETTE_FROM) / (1 - VIGNETTE_FROM), 0, 1)
    px[..., :3] *= (1 - VIGNETTE * k * k)[..., None]
    img.pixels.foreach_set(px.ravel())
    img.filepath_raw = path
    img.save()
    if SMALL:
        return
    tw, th = W // 2, H // 2
    n = 1
    for row in (1, 0):  # top half first (bottom-up storage)
        for col in (0, 1):
            tile = px[row * th:(row + 1) * th, col * tw:(col + 1) * tw].copy()
            t = bpy.data.images.new(f"{name}_{n}", tw, th, alpha=False)
            t.pixels.foreach_set(tile.ravel())
            t.filepath_raw = os.path.join(HERE, f"{name}_{n}.png")
            t.file_format = "PNG"
            t.save()
            n += 1
    print("rendered", name)


main()
