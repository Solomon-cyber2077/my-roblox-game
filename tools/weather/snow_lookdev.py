# Look-dev for settled stop weather (Scenery/StationSnow): builds a small yard out of the same kinds of
# parts the stations use (paving tiles, a fence, a bench, a crate, a wall with a coping, a pond, a hut
# with a pitched roof and a canopy), lays the snow the old way and the new way at several covers, and
# renders each. Run: blender -b --python snow_lookdev.py -- <out_dir>
import bpy, math, random, sys, os

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "/tmp/snow"
os.makedirs(OUT, exist_ok=True)
TILE = 12.0
THICK, LIFT, DEEP = 0.08, 0.03, 0.42
PATCHES = False  # mirrors StationSnow.PATCHES

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 24
scene.cycles.use_denoising = True
scene.render.resolution_x, scene.render.resolution_y = 640, 360
scene.view_settings.view_transform = "AgX"

mats = {}
def mat(name, color, rough=0.8, alpha=1.0, trans=0.0, sss=0.0, metal=0.0, emit=None):
    key = (name, round(alpha, 2))
    if key in mats:
        return mats[key]
    m = bpy.data.materials.new(f"{name}_{key[1]}")
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Alpha"].default_value = alpha
    b.inputs["Transmission Weight"].default_value = trans
    b.inputs["Subsurface Weight"].default_value = sss
    b.inputs["Metallic"].default_value = metal
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1)
        b.inputs["Emission Strength"].default_value = 8
    mats[key] = m
    return m

base_coll = bpy.data.collections.new("Base"); scene.collection.children.link(base_coll)
snow_coll = bpy.data.collections.new("Snow"); scene.collection.children.link(snow_coll)

def box(size, loc, m, coll=None, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = bpy.context.object
    o.scale = size
    o.data.materials.append(m)
    for c in o.users_collection: c.objects.unlink(o)
    (coll or base_coll).objects.link(o)
    return o

def cyl(length, d, loc, m, axis="X", coll=None, verts=24, extra_rot=(0, 0, 0)):
    rot = {"X": (0, math.pi / 2, 0), "Y": (math.pi / 2, 0, 0), "Z": (0, 0, 0)}[axis]
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=d / 2, depth=length, location=loc, rotation=rot)
    o = bpy.context.object
    if extra_rot != (0, 0, 0):
        o.rotation_euler.rotate(__import__("mathutils").Euler(extra_rot))
    bpy.ops.object.shade_smooth()
    o.data.materials.append(m)
    for c in o.users_collection: c.objects.unlink(o)
    (coll or base_coll).objects.link(o)
    return o

def wedge(size, loc, m, yaw=0.0, coll=None):
    # Roblox WedgePart: X width, Y height, Z depth; low edge at -Z, high at +Z (Blender: Y depth, Z up)
    import bmesh
    sx, sy, sz = size
    me = bpy.data.meshes.new("wedge"); o = bpy.data.objects.new("wedge", me)
    (coll or base_coll).objects.link(o)
    bm = bmesh.new()
    pts = [(-sx/2, -sz/2, -sy/2), (sx/2, -sz/2, -sy/2), (sx/2, sz/2, -sy/2), (-sx/2, sz/2, -sy/2), (-sx/2, sz/2, sy/2), (sx/2, sz/2, sy/2)]
    v = [bm.verts.new(p) for p in pts]
    for f in [(0, 1, 2, 3), (3, 2, 5, 4), (0, 4, 5, 1), (0, 3, 4), (1, 5, 2)]:
        bm.faces.new([v[i] for i in f])
    bm.normal_update(); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(me); bm.free()
    o.location = loc; o.rotation_euler = (0, 0, yaw)
    me.materials.append(m)
    return o

PAVE = mat("pave", (0.22, 0.2, 0.18), 0.9)
STONE = mat("stone", (0.3, 0.28, 0.26), 0.9)
WOOD = mat("wood", (0.2, 0.12, 0.07), 0.8)
IRON = mat("iron", (0.08, 0.08, 0.08), 0.5, metal=0.8)
MUD = mat("mud", (0.12, 0.09, 0.06), 1.0)
WATER = mat("water", (0.02, 0.03, 0.03), 0.03)
BRICK = mat("brick", (0.28, 0.12, 0.08), 0.9)
SLATE = mat("slate", (0.1, 0.11, 0.13), 0.6)
GROUND = mat("ground", (0.1, 0.09, 0.07), 1.0)

# ground and yard tiles (3 x 3); the far-left tile sits under a canopy
box((80, 80, 1), (0, 0, -1.6), GROUND)
tiles = []
for ix in range(-1, 2):
    for iy in range(-1, 2):
        c = (ix * TILE, iy * TILE)
        box((TILE - 0.12, TILE - 0.12, 1), (c[0], c[1], -0.5), PAVE)
        tiles.append(c)
sheltered = (-TILE, TILE)
for px in (-TILE - 5, -TILE + 5):
    for py in (TILE - 5, TILE + 5):
        box((0.4, 0.4, 8), (px, py, 4), IRON)
box((11.5, 11.5, 0.3), (-TILE, TILE, 8.15), SLATE)  # canopy (flat)
# platform along -y (bare: swept)
box((3 * TILE, 6, 2.5), (0, -1.5 * TILE - 3, -0.25), STONE)
# fence along +x edge: posts + two rails
FX = 1.5 * TILE - 0.6
for k in range(5):
    box((0.4, 0.4, 3.2), (FX, -TILE + k * 6, 1.6), WOOD)
rails = [((0.3, 26, 0.3), (FX, 0, 1.6)), ((0.3, 26, 0.3), (FX, 0, 2.9))]
for s, l in rails:
    box(s, l, WOOD)
# bench
bench_seat = ((4, 1.2, 0.25), (3, -6, 1.5))
box(*bench_seat, WOOD)
for sx in (-1.6, 1.6):
    box((0.2, 1.0, 1.4), (3 + sx, -6, 0.7), IRON)
bench_back = ((4, 0.2, 0.3), (3, -6.6, 2.6))
box(*bench_back, WOOD)
# crate
crate = ((2, 2, 2), (-4, -5, 1))
box(*crate, WOOD)
# wall with coping along -x edge (a building's foundation: drifts against it)
WX = -1.5 * TILE - 0.4
box((0.8, 3 * TILE, 4), (WX, 0, 2), BRICK)
coping = ((1.1, 3 * TILE, 0.3), (WX, 0, 4.15))
box(*coping, STONE)
# pond in the middle-right tile
PC = (TILE * 0.3, TILE * 0.15)
box((9, 7, 0.3), (PC[0], PC[1], 0.15), MUD)
water = ((7, 5, 0.2), (PC[0], PC[1], 0.36))
box(*water, WATER)
# hut with a pitched roof at the back (+y), eaves high enough for icicles
HC = (4, 1.5 * TILE + 5)
box((10, 6, 8), (HC[0], HC[1], 4), BRICK)
roof_w = (10.6, 2.5, 3.6)  # width, rise, run (Roblox X, Y, Z)
wedge(roof_w, (HC[0], HC[1] - 1.8, 8 + 1.25), SLATE, yaw=0)  # low edge toward -y (the yard)
wedge(roof_w, (HC[0], HC[1] + 1.8, 8 + 1.25), SLATE, yaw=math.pi)
# lamp
box((0.3, 0.3, 9), (8, -9, 4.5), IRON)
bpy.ops.object.light_add(type="POINT", location=(8, -9, 9.3)); L = bpy.context.object
L.data.energy = 2500; L.data.color = (1, 0.72, 0.42); L.data.shadow_soft_size = 0.4
bpy.ops.object.light_add(type="SUN", rotation=(math.radians(55), 0, math.radians(35))); S = bpy.context.object
S.data.energy = 0.9; S.data.color = (0.62, 0.72, 1.0)
world = bpy.data.worlds.new("w"); scene.world = world; world.use_nodes = True
world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.035, 0.045, 0.07, 1)
world.node_tree.nodes["Background"].inputs["Strength"].default_value = 1.0
bpy.ops.object.camera_add(location=(30, -34, 19)); cam = bpy.context.object; scene.camera = cam
cam.data.lens = 30
import mathutils
d = mathutils.Vector((0, 2, 1)) - cam.location
cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()

SNOW_C = (0.78, 0.8, 0.85)
FROST_C = (0.62, 0.67, 0.74)
ICE_C = (0.34, 0.42, 0.5)
def snowm(alpha, frost=False):
    return mat("frost" if frost else "snow", FROST_C if frost else SNOW_C, 0.75, alpha, sss=0.25)
def sat(x): return max(0.0, min(1.0, x))

def clear_snow():
    for o in list(snow_coll.objects):
        bpy.data.objects.remove(o, do_unlink=True)

def open_tiles():
    return [t for t in tiles if t != sheltered]

def lay_old(a, frost):
    # the system before this pass: transparent sheets on every yard tile, lips, wall drifts, roof sheets
    t = sat(1 - 1.8 * a) if frost else sat(0.8 - 1.4 * a)
    t = max(t, 0.35) if frost else t
    th = THICK * 0.5 if frost else THICK + (DEEP - THICK) * a
    m = snowm(1 - t, frost)
    if t >= 0.999: return
    for c in tiles:  # the old way laid the sheltered tile too
        box((TILE + 0.1, TILE + 0.1, th), (c[0], c[1], LIFT + THICK / 2), m, snow_coll)
    for c in tiles:  # lips toward the platform (-y), drifts against the wall (-x)
        if c[1] == -TILE:
            cyl(TILE, th * 1.6, (c[0], c[1] - TILE / 2, LIFT + THICK / 2), m, "X", snow_coll)
        if c[0] == -TILE:
            rise = 0.05 if frost else 0.5 + 2.3 * a
            box((2.2, TILE, rise / 2), (c[0] - TILE / 2 + 1.1, c[1], rise / 4), m, snow_coll)
    for side in (-1, 1):  # roof sheets
        run = math.hypot(roof_w[1], roof_w[2])
        o = box((roof_w[0] - 0.3, run - 0.4, THICK), (HC[0], HC[1] + side * 1.8, 8 + 1.25 + 0.1), m, snow_coll)
        o.rotation_euler = (side * -math.atan2(roof_w[1], roof_w[2]), 0, 0)

def lay_new(a, frost):
    rnd = random.Random(7)
    if frost:
        t = max(sat(1 - 1.8 * a), 0.35)
    elif PATCHES:
        t = 1 - sat((a - 0.22) / 0.26)
    else:
        t = 1 - sat((a - 0.22) / 0.18)  # bare yard until the snow builds
    th = THICK * 0.5 if frost else THICK + (DEEP - THICK) * a
    m = snowm(1 - t, frost)
    tiles_open = open_tiles()
    over = LIFT + THICK / 2
    def ellipsoid(cx, cy, cz, L, D, H, yaw, mm):
        bpy.ops.mesh.primitive_uv_sphere_add(radius=0.5, segments=32, ring_count=16, location=(cx, cy, cz))
        o = bpy.context.object; o.scale = (L, D, H); o.rotation_euler = (0, 0, yaw)
        bpy.ops.object.shade_smooth(); o.data.materials.append(mm)
        for c in o.users_collection: c.objects.unlink(o)
        snow_coll.objects.link(o)
    if True:
        if t < 0.999:
            for c in tiles_open:  # one white blanket
                box((TILE + 0.1, TILE + 0.1, th), (c[0], c[1], over), m, snow_coll)
        er = random.Random(41)
        for c in tiles_open:
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nb = (c[0] + dx * TILE, c[1] + dy * TILE)
                if nb in tiles_open:
                    continue
                wall = dx == -1  # the brick wall runs along the -x edge
                ax, ay = dy, -dx  # along the edge
                ex, ey = c[0] + dx * TILE / 2, c[1] + dy * TILE / 2
                n = 3
                for k in range(n):
                    tt = ((k + 0.5) / n - 0.5) * TILE + (er.random() - 0.5) * TILE / n * 0.6
                    L = 7 + er.random() * 5 if wall else TILE / n * (1.8 + er.random() * 1.0)
                    L = min(L, 2 * (TILE / 2 + 1 - abs(tt)))
                    D = 3 + er.random() * 3 if wall else 1.6 + er.random() * 1.8
                    inset = 0 if wall else 0.2 + er.random() * 0.4
                    share = 0.45 + er.random() * 0.8
                    heap = (0.05 if frost else (0.25 + 1.15 * a) * share) if wall else th * (1.2 if frost else 1.3 * share)
                    yaw = math.atan2(ay, ax)
                    ellipsoid(ex + ax * tt - dx * inset, ey + ay * tt - dy * inset, over, L, D, max(2 * heap, 0.04), yaw, m if frost else snowm(1.0))
        if not frost:
            mr = random.Random(13)
            lean = 0.6
            for c in tiles_open:
                for _ in range(4):
                    L, W = 8 + mr.random() * 8, 5 + mr.random() * 4
                    turn = lean + (mr.random() - 0.5) * 0.7
                    x, y = (mr.random() - 0.5) * TILE, (mr.random() - 0.5) * TILE
                    reach = max(abs(math.cos(turn)) * L, abs(math.sin(turn)) * W) / 2
                    fits = all(not (v + reach > TILE / 2 - 0.3 and (c[0] + ddx * TILE, c[1] + ddy * TILE) not in tiles_open)
                               for ddx, ddy, v in ((1, 0, x), (-1, 0, -x), (0, 1, y), (0, -1, -y)))
                    share = 0.1 + mr.random() * 0.22
                    if fits and share * a >= 0.02:
                        ellipsoid(c[0] + x, c[1] + y, over + th / 2 - 0.03, L, W, 2 * share * a, turn, m)
    # patches: the first snow (snow only, until they have met)
    if PATCHES and not frost and a < 0.55:
        pm = snowm(1 - (0.5 - 0.4 * sat(a / 0.4)))
        for c in tiles_open:
            for i in range(3):
                x, y = (rnd.random() - 0.5) * TILE * 0.55, (rnd.random() - 0.5) * TILE * 0.55
                room = 2 * (TILE / 2 - max(abs(x), abs(y))) + 0.6
                dmax = min(TILE * (0.3 + rnd.random() * 0.3), room)
                for k in range(3):
                    size, ox, oy = dmax, 0.0, 0.0
                    if k > 0:
                        turn = rnd.random() * math.pi * 2
                        size = dmax * (0.4 + rnd.random() * 0.3)
                        ox, oy = math.cos(turn) * dmax * 0.42, math.sin(turn) * dmax * 0.42
                    n = i * 3 + k + 1
                    d = size * (0.25 + 0.85 * sat(a / 0.45))
                    top = LIFT + THICK / 2 + th / 2 - 0.004 - n * 0.002
                    cyl(top + 0.02, d, (c[0] + x + ox, c[1] + y + oy, (top - 0.02) / 2), pm, "Z", snow_coll, verts=32)
    # ledges: beads on narrow, caps on wide
    rise = 0.03 if frost else 0.55 * sat(a / 0.85) ** 0.8
    lm = snowm(0.65 if frost else (1.0 if a >= 0.02 else 0.0), frost)
    def bead(size, loc):
        w, l, hp = min(size[0], size[1]), max(size[0], size[1]), size[2]
        h = min(0.55, 0.8 * w); r = min(rise, h)
        dd = min(w * 1.06, r + 0.92 * hp)
        top = loc[2] + hp / 2
        cyl(l - 0.04, dd, (loc[0], loc[1], top + r - dd / 2 + 0.01), lm, "Y" if size[1] > size[0] else "X", snow_coll)
    def cap(size, loc, rolls=True):
        w, l = min(size[0], size[1]), max(size[0], size[1])
        h = min(0.55, 0.6 * w + 0.1); r = max(min(rise, h), 0.02)
        top = loc[2] + size[2] / 2
        along_y = size[1] > size[0]
        box(((w - 0.1) if along_y else (l - 0.1), (l - 0.1) if along_y else (w - 0.1), r), (loc[0], loc[1], top + r / 2 + 0.01), lm, snow_coll)
        if rolls and l >= 2 and r >= 0.06:
            for side in (-1, 1):
                off = side * (w / 2 - 0.09)
                p = (loc[0] + (off if along_y else 0), loc[1] + (0 if along_y else off), top + r / 2 + 0.01)
                cyl(l - 0.16, r, p, lm, "Y" if along_y else "X", snow_coll)
    if a > 0.01:
        for s, l in rails: bead(s, l)
        bead(bench_back[0], bench_back[1])
        cap(*bench_seat)
        cap(*crate)
        cap(*coping)
    # roofs: sheets, eave cornice, icicles
    run = math.hypot(roof_w[1], roof_w[2]); tilt = math.atan2(roof_w[1], roof_w[2])
    for side in (-1, 1):
        o = box((roof_w[0] - 0.3, run - 0.4, th), (HC[0], HC[1] + side * 1.8, 8 + 1.25 + LIFT + th / 2), m if t < 0.999 else snowm(0), snow_coll)
        o.rotation_euler = (side * -tilt, 0, 0)
    eave_y = HC[1] - 3.6 + 0.2
    d = 0.12 if frost else 0.22 + 0.63 * a
    if frost or a >= 0.05:
        cyl(roof_w[0] - 0.3, d, (HC[0], eave_y, 8 + 0.1 + d * 0.15), snowm(0.65 if frost else 1, frost), "X", snow_coll)
    grow = 0.35 * sat(a / 0.6) if frost else sat((a - 0.35) / 0.5)
    if grow > 0:
        im = mat("ice", ICE_C, 0.05, 0.85, trans=0.7)
        n = 4
        for i in range(1, n + 1):
            if rnd.random() < 0.3: continue
            x = (i - (n + 1) / 2) * (roof_w[0] - 1) / n + rnd.random() * 0.6 - 0.3
            thick = 0.14 + rnd.random() * 0.14
            ln = (0.5 + 1.9 * grow) * (0.35 + rnd.random() * 0.65)
            bpy.ops.mesh.primitive_uv_sphere_add(radius=0.5, location=(HC[0] + x, eave_y, 8.0 - ln / 2 + 0.1))
            o = bpy.context.object; o.scale = (thick, thick, ln); bpy.ops.object.shade_smooth()
            o.data.materials.append(im)
            for c in o.users_collection: c.objects.unlink(o)
            snow_coll.objects.link(o)
    # the pond: ice skin, rim, blown snow, cracks
    ws, wl = water
    top = wl[2] + ws[2] / 2
    ice_t = 1 - 0.55 * sat(a / 0.3) if frost else 1 - 0.8 * sat(a / 0.2)
    if ice_t < 0.999:
        box((ws[0] - 0.04, ws[1] - 0.04, 0.06), (wl[0], wl[1], top + 0.042), mat("ice", ICE_C, 0.06, 1 - ice_t, trans=0.5), snow_coll)
        rd = 0.12 + 0.18 * a if frost else 0.3 + 0.7 * a
        rm = snowm(0.75 if frost else 1, frost)
        cyl(ws[0] + 0.3, rd, (wl[0], wl[1] + ws[1] / 2, top), rm, "X", snow_coll)
        cyl(ws[0] + 0.3, rd, (wl[0], wl[1] - ws[1] / 2, top), rm, "X", snow_coll)
        cyl(ws[1] + 0.3, rd, (wl[0] + ws[0] / 2, wl[1], top), rm, "Y", snow_coll)
        cyl(ws[1] + 0.3, rd, (wl[0] - ws[0] / 2, wl[1], top), rm, "Y", snow_coll)
        pr = random.Random(11)
        lean = pr.random() * math.pi * 2
        short = min(ws[0], ws[1])
        if not frost:
            for i in range(5):
                dd = short * (0.22 + pr.random() * 0.26) * sat((a - 0.15) / 0.6)
                x = max(-ws[0] / 2 + dd / 2, min(ws[0] / 2 - dd / 2, math.cos(lean) * ws[0] * 0.22 + (pr.random() - 0.5) * ws[0] * 0.6))
                y = max(-ws[1] / 2 + dd / 2, min(ws[1] / 2 - dd / 2, math.sin(lean) * ws[1] * 0.22 + (pr.random() - 0.5) * ws[1] * 0.6))
                if dd >= 0.2:
                    cyl(0.04, dd, (wl[0] + x, wl[1] + y, top + 0.09 + i * 0.004), snowm(1), "Z", snow_coll, verts=32)
        cm = mat("crack", (0.85, 0.89, 0.92), 0.5, 1 - max(ice_t, 0.3))
        for _ in range(pr.randint(4, 7)):
            ln = min(1 + pr.random() * 4, short * 0.8)
            reach = max(short / 2 - ln / 2, 0)
            o = box((ln, 0.06, 0.03), (wl[0] + (pr.random() * 2 - 1) * reach, wl[1] + (pr.random() * 2 - 1) * reach, top + 0.074), cm, snow_coll)
            o.rotation_euler = (0, 0, pr.random() * math.pi)

states = [("dusting", 0.15, False), ("half", 0.5, False), ("deep", 1.0, False), ("frost", 0.3, True)]
which = sys.argv[sys.argv.index("--") + 2:] if "--" in sys.argv else []
for name, a, frost in states:
    for mode, fn in (("before", lay_old), ("after", lay_new)):
        tag = f"{mode}-{name}"
        if which and tag not in which: continue
        clear_snow(); fn(a, frost)
        scene.render.filepath = os.path.join(OUT, f"{tag}.png")
        bpy.ops.render.render(write_still=True)
        print("RENDERED", tag)
