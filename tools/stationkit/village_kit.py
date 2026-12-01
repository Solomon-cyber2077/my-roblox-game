"""
Village kit for the station remake (B12), built headless:

    blender -b --factory-startup --python tools/stationkit/village_kit.py -- <atlas.png> <out_dir> [--preview]

Dress pieces for the stops' existing buildings, one object (one MeshPart) each, all sharing one colour atlas
(tools/stationkit/village_atlas.py). They go over what Builders/BuildingBuilder already builds, so the layout,
the walls players bump into and every door and container stay exactly where they are (Builders/VillageDress
places them; Config/VillageKit holds the sizes this script writes to VillageKit.json).

From the references (Tyneham's rows, Hethersett and Pilsley station houses, Maddaford Moor Halt): sash windows
with stone sills and brick or stone heads, plank boarding nailed on crooked, door cases with a hood on brackets
and a worn step, dressed quoins at brick corners, oversailing chimney tops with mismatched pots, cast-iron
gutters that sag, slate roofs with slipped slates and moss toward the eaves, rusted corrugated iron on the goods
shed, and rough grass and dock grown up against the walls. Nothing is mirrored: every left and right differs.

Axes: the pieces are drawn with the wall's outside toward Blender +y, then mirrored so the saved and exported
meshes sit in the proper frame Roblox X, Y, Z = Blender x, z, -y (the preview renderer's mapping; out of the
wall is Roblox +Z). The wall's outer face is y = 0. Export follows build_kit.py (centred on the bounding box,
turned 180 degrees about the vertical for Studio's importer); if Studio shows a piece turned round, flip
Config/VillageKit.ImportTurn rather than the meshes.

  Sash        a 4 x 5 opening (its bottom centre at the origin): 6-over-6 sashes, the lower one left a little
              open, stone sill with a drip, stone head with a chipped end
  SashBrick   the same in a brick-and-slate cottage: a soldier-course brick head, a slate sill
  Boards      four rough boards nailed across a 4 x 5 opening, one gone diagonal, one short
  DoorCase    a 6 x 9 door: stone jambs, a hood on two brackets, a step worn hollow in the middle
  Quoin       a brick corner's dressed stones, 11 high, long and short in turn (corner at the origin)
  ChimneyA/B  the oversailing top of a 2.4 stack (stack top centre at the origin): two pots, or three with
              one broken off short
  Band        12 of stone band along a wall's top, over the ceiling slab's edge (stretches along X)
  Gutter      12 of cast-iron ogee gutter on brackets, sagging between them (stretches along X)
  DownPipe    12 of downpipe with a swan neck and a shoe (stretches along Y)
  RoofSlate   one 12-wide bay of one slope of a slate roof, in the frame of BuildingBuilder's roof wedge
              (12 x 6 rise x 10 deep), a ridge roll along its top and two slipped slates
  RoofIron    the same bay in corrugated iron, rusted, one sheet lifted
  WeedsGrass  a tussock of rough grass, some of it dead and bleached
  WeedsDock   a dock and nettle clump with a rusty seed spike
"""

import json
import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
ATLAS = os.path.abspath(argv[0])
OUT = os.path.abspath(argv[1])
PREVIEW = "--preview" in argv
os.makedirs(OUT, exist_ok=True)
random.seed(1913)

SIZE = 1024
REGIONS = {  # x, y (from the top), w, h in pixels; mirrors village_atlas.py
    "brick": (0, 0, 512, 256),
    "stone": (512, 0, 512, 256),
    "slate": (0, 256, 512, 256),
    "paint": (512, 256, 256, 256),
    "plank": (768, 256, 256, 256),
    "iron": (0, 512, 256, 128),
    "pot": (256, 512, 256, 128),
    "leaf": (512, 512, 256, 256),
    "grass": (768, 512, 256, 256),
    "dark": (0, 640, 256, 128),
    "render": (256, 640, 256, 128),
    "ivy": (0, 768, 512, 256),
    "ivyleaf": (512, 768, 256, 256),
    "glass": (768, 768, 256, 128),
    "cream": (768, 896, 256, 128),
}
PX = 40.0  # atlas pixels a stud

for ob in list(bpy.data.objects):
    bpy.data.objects.remove(ob)


# ------------------------------------------------------------------------------------- mesh builder
class Piece:
    """One mesh being built: boxes, prisms and cards, each face mapped into an atlas region."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.uv = self.bm.loops.layers.uv.new("UVMap")

    def _map_face(self, face, region, density, rot_uv=False, fit=None):
        rx, ry, rw, rh = REGIONS[region]
        n = face.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        a, b = [(1, 2), (0, 2), (0, 1)][ax]
        if rot_uv:
            a, b = b, a
        pts = [(l.vert.co[a], l.vert.co[b]) for l in face.loops]
        u0, v0 = min(p[0] for p in pts), min(p[1] for p in pts)
        u1, v1 = max(p[0] for p in pts), max(p[1] for p in pts)
        d = density
        if (u1 - u0) * d > rw - 4 or (v1 - v0) * d > rh - 4:
            d = min((rw - 4) / max(1e-6, (u1 - u0)), (rh - 4) / max(1e-6, (v1 - v0)))
        fw, fh = (u1 - u0) * d, (v1 - v0) * d
        if fit is not None:
            ox, oy = fit
        else:
            ox = random.uniform(2, max(2, rw - fw - 2))
            oy = random.uniform(2, max(2, rh - fh - 2))
        for l, (pu, pv) in zip(face.loops, pts):
            px = rx + ox + (pu - u0) * d
            py = ry + oy + (v1 - pv) * d  # up in the world is up in the atlas
            l[self.uv].uv = (px / SIZE, 1 - py / SIZE)

    def box(self, lo, hi, region, density=PX, skip=(), rot=None, pivot=None, taper=None):
        """An axis box from lo to hi (Blender coords). skip: faces to leave out ('-y' for the wall side)."""
        bm = self.bm
        x0, y0, z0 = lo
        x1, y1, z1 = hi
        vs = [
            bm.verts.new(c)
            for c in [
                (x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0),
                (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1),
            ]
        ]
        if taper:  # shrink the top face toward its centre (pots, hoods)
            cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
            for v in vs[4:]:
                v.co.x = cx + (v.co.x - cx) * taper
                v.co.y = cy + (v.co.y - cy) * taper
        faces = {
            "-z": (0, 3, 2, 1), "+z": (4, 5, 6, 7), "-y": (0, 1, 5, 4),
            "+y": (2, 3, 7, 6), "-x": (3, 0, 4, 7), "+x": (1, 2, 6, 5),
        }
        made = []
        for key, idx in faces.items():
            if key in skip:
                continue
            f = bm.faces.new([vs[i] for i in idx])
            made.append(f)
        if rot is not None:
            p = Vector(pivot if pivot else ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2))
            m = Matrix.Translation(p) @ rot @ Matrix.Translation(-p)
            for v in vs:
                v.co = m @ v.co
        bm.normal_update()
        for f in made:
            self._map_face(f, region, density)
        return vs, made

    def quad(self, pts, region, uvs=None, density=PX, both=False):
        """A card (leaf, blade, slate). uvs: explicit (u, v) per point in atlas pixels within the region."""
        bm = self.bm
        vs = [bm.verts.new(p) for p in pts]
        f = bm.faces.new(vs)
        bm.normal_update()
        rx, ry, rw, rh = REGIONS[region]
        if uvs:
            for l, (u, v) in zip(f.loops, uvs):
                l[self.uv].uv = ((rx + u) / SIZE, 1 - (ry + v) / SIZE)
        else:
            self._map_face(f, region, density)
        if both:
            vs2 = [bm.verts.new(p) for p in pts]
            f2 = bm.faces.new(list(reversed(vs2)))
            for l, l1 in zip(f2.loops, reversed(list(f.loops))):
                l[self.uv].uv = l1[self.uv].uv
        return f

    def cylinder(self, centre, r, h, region, seg=10, r_top=None, density=PX, cap=True, lean=(0, 0)):
        bm = self.bm
        cx, cy, cz = centre
        rt = r if r_top is None else r_top
        bot, top = [], []
        for i in range(seg):
            a = 2 * math.pi * i / seg
            bot.append(bm.verts.new((cx + r * math.cos(a), cy + r * math.sin(a), cz)))
            top.append(
                bm.verts.new((cx + lean[0] + rt * math.cos(a), cy + lean[1] + rt * math.sin(a), cz + h))
            )
        rx, ry, rw, rh = REGIONS[region]
        circ = 2 * math.pi * max(r, rt)
        d = min(density, (rw - 4) / circ, (rh - 4) / h)
        ox = random.uniform(2, max(2, rw - circ * d - 2))
        oy = random.uniform(2, max(2, rh - h * d - 2))
        for i in range(seg):
            j = (i + 1) % seg
            f = bm.faces.new([bot[i], bot[j], top[j], top[i]])
            u0 = ox + circ * d * i / seg
            u1 = ox + circ * d * (i + 1) / seg
            for l, (u, v) in zip(f.loops, [(u0, h * d), (u1, h * d), (u1, 0), (u0, 0)]):
                l[self.uv].uv = ((rx + u) / SIZE, 1 - (ry + oy + v) / SIZE)
        if cap:
            f = bm.faces.new(top)
            self._map_face(f, "dark", density)
        bm.normal_update()
        return bot, top

    def finish(self):
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)
        return ob


def jitter(a):
    return random.uniform(-a, a)


def rotx(deg):
    return Matrix.Rotation(math.radians(deg), 4, "X")


def roty(deg):
    return Matrix.Rotation(math.radians(deg), 4, "Y")


def rotz(deg):
    return Matrix.Rotation(math.radians(deg), 4, "Z")


# ------------------------------------------------------------------------------------------- pieces
OW, OH = 4.0, 5.0  # the window opening the sash pieces are drawn for


def sash(name, brick_head):
    p = Piece(name)
    hw = OW / 2
    # the box frame in the reveal, set back from the face (the game's glass sits at the wall's middle)
    fy0, fy1 = -0.42, -0.18
    t = 0.32
    p.box((-hw, fy0, 0), (-hw + t, fy1, OH), "paint", skip=("-y",))
    p.box((hw - t, fy0, 0), (hw, fy1, OH), "paint", skip=("-y",))
    p.box((-hw + t, fy0, OH - t), (hw - t, fy1, OH), "paint", skip=("-y",))
    p.box((-hw + t, fy0, 0), (hw - t, fy1, 0.22), "paint", skip=("-y",))
    # two sashes, each 3 panes across and 2 high; the lower sash pushed up a little and not quite level
    inner = hw - t
    mid = OH / 2
    lift = 0.35
    for lower, z0, z1, y in ((True, 0.22 + lift, mid + lift, -0.24), (False, mid, OH - t, -0.36)):
        tilt = rotx(0) if not lower else roty(0.6)
        rail = 0.2
        p.box((-inner, y - 0.08, z0), (inner, y + 0.06, z0 + rail), "paint", skip=("-y",), rot=tilt)
        p.box((-inner, y - 0.08, z1 - rail), (inner, y + 0.06, z1), "paint", skip=("-y",), rot=tilt)
        p.box((-inner, y - 0.08, z0), (-inner + 0.16, y + 0.06, z1), "paint", skip=("-y",), rot=tilt)
        p.box((inner - 0.16, y - 0.08, z0), (inner, y + 0.06, z1), "paint", skip=("-y",), rot=tilt)
        for k in (1, 2):  # glazing bars
            x = -inner + 2 * inner * k / 3
            p.box((x - 0.04, y - 0.05, z0 + rail), (x + 0.04, y + 0.04, z1 - rail), "paint", skip=("-y",), rot=tilt)
        zc = (z0 + z1) / 2
        p.box((-inner + 0.16, y - 0.05, zc - 0.04), (inner - 0.16, y + 0.04, zc + 0.04), "paint", skip=("-y",), rot=tilt)
    if brick_head:
        # soldier course: bricks on end over the opening, one sunk where the arch has dropped
        n = 7
        w = (OW + 0.6) / n
        for i in range(n):
            x0 = -(OW + 0.6) / 2 + i * w
            drop = -0.12 if i == 4 else jitter(0.03)
            p.box((x0 + 0.03, 0, OH + drop), (x0 + w - 0.03, 0.06, OH + 0.82 + drop), "brick", density=11, skip=("-y",))
        # a slate sill, thin, sloping out
        p.box((-hw - 0.35, -0.18, -0.16), (hw + 0.3, 0.32, 0.0), "dark", skip=("-y",), rot=rotx(-6))
    else:
        # a stone head, one end chipped back, and a stone sill with a drip, a crack across it
        p.box((-hw - 0.5, 0, OH), (hw + 0.42, 0.09, OH + 0.72), "stone", skip=("-y",))
        p.box((hw + 0.42, 0, OH + 0.25), (hw + 0.5, 0.06, OH + 0.72), "stone", skip=("-y",))
        p.box((-hw - 0.42, -0.18, -0.36), (-0.3, 0.42, 0.0), "stone", skip=("-y",), rot=rotx(-4))
        p.box((-0.25, -0.18, -0.36), (hw + 0.45, 0.4, -0.02), "stone", skip=("-y",), rot=rotx(-5))
    return p.finish()


def boards(name):
    p = Piece(name)
    specs = [  # z centre, length, angle (deg), x offset
        (0.9, 5.0, 3.0, 0.1),
        (2.1, 5.3, -2.0, -0.2),
        (3.4, 4.6, 5.0, 0.35),
        (4.4, 3.1, -1.0, -0.9),  # a short one, cut from the end of another
    ]
    y = 0.02
    for i, (zc, ln, ang, ox) in enumerate(specs):
        w = 0.72 + jitter(0.08)
        lo = (ox - ln / 2, y + i * 0.015, zc - w / 2)
        hi = (ox + ln / 2, y + i * 0.015 + 0.13, zc + w / 2)
        p.box(lo, hi, "plank", skip=("-y",), rot=roty(ang))
        for sx in (-1, 1):  # nail heads near each end, rust-dark
            nx = ox + sx * (ln / 2 - 0.35)
            nz = zc + math.tan(math.radians(-ang)) * (nx - ox) * 0  # nails follow the board closely enough
            p.box((nx - 0.05, y + 0.14 + i * 0.015, nz - 0.05), (nx + 0.05, y + 0.18 + i * 0.015, nz + 0.05), "iron", skip=("-y",))
    # the one gone diagonal across the lower panes
    p.box((-2.6, 0.2, 1.5), (2.6, 0.33, 2.15), "plank", skip=("-y",), rot=roty(-28))
    return p.finish()


DW, DH = 6.0, 9.0


def door_case(name):
    p = Piece(name)
    hw = DW / 2
    # stone jambs, a little proud, the left one worn back at shoulder height
    p.box((-hw - 0.7, 0, 0.45), (-hw, 0.2, DH), "stone", skip=("-y",))
    p.box((-hw - 0.7, 0.2, 4.0), (-hw - 0.1, 0.24, 5.2), "stone", skip=("-y", "-z", "+z"))
    p.box((hw, 0, 0.45), (hw + 0.66, 0.22, DH), "stone", skip=("-y",))
    # the head and a hood on two brackets, its top weathered and tilted a degree
    p.box((-hw - 0.75, 0, DH), (hw + 0.72, 0.24, DH + 0.7), "stone", skip=("-y",))
    p.box((-hw - 1.0, 0, DH + 0.7), (hw + 1.0, 1.05, DH + 1.05), "stone", skip=("-y",), rot=roty(0.8), taper=0.97)
    for sx in (-1, 1):
        x = sx * (hw + 0.45)
        p.box((x - 0.25, 0, DH - 0.4), (x + 0.25, 0.9, DH + 0.7), "stone", skip=("-y",), taper=0.6)
    # the step: worn hollow in the middle, a corner broken off on the right
    bm = p.bm
    xs = [-hw - 0.6, -1.2, 0.0, 1.0, hw + 0.4]
    dip = [0.0, -0.08, -0.12, -0.07, 0.0]
    front = 1.4
    top = []
    for x, d in zip(xs, dip):
        top.append((bm.verts.new((x, 0.0, 0.45 + d * 0.4)), bm.verts.new((x, front, 0.45 + d))))
    for i in range(len(xs) - 1):
        f = bm.faces.new([top[i][0], top[i][1], top[i + 1][1], top[i + 1][0]])
        p._map_face(f, "stone", PX)
    fr = [(bm.verts.new((x, front, 0.0))) for x in xs]
    for i in range(len(xs) - 1):
        f = bm.faces.new([fr[i], fr[i + 1], top[i + 1][1], top[i][1]])
        p._map_face(f, "stone", PX)
    for k, x in ((0, xs[0]), (-1, xs[-1])):
        a = bm.verts.new((x, 0.0, 0.0))
        quad = [a, fr[k], top[k][1], top[k][0]] if k == 0 else [fr[k], a, top[k][0], top[k][1]]
        f = bm.faces.new(quad)
        p._map_face(f, "stone", PX)
    bm.normal_update()
    return p.finish()


def quoin(name, height=11.0):
    p = Piece(name)
    z = 0.0
    k = 0
    while z < height - 0.05:
        h = min(0.75, height - z)
        long_x = k % 2 == 0
        lx = (1.6 if long_x else 0.95) + jitter(0.06)
        ly = (0.95 if long_x else 1.6) + jitter(0.06)
        e = 0.08 + jitter(0.02)
        # face along x (the wall in the y = 0 plane, toward -x) and face along y (x = 0 plane, toward -y)
        p.box((-lx, 0, z + 0.03), (e, e, z + h - 0.03), "stone", skip=("-y", "-x"))
        p.box((0, -ly, z + 0.03), (e, 0, z + h - 0.03), "stone", skip=("-x", "+y", "-y"))
        z += h
        k += 1
    return p.finish()


def chimney(name, pots):
    p = Piece(name)
    s = 1.2  # half the stack
    # a band of brick over the stack's top (hides the joint), two oversailing courses and a cap of
    # mortar flaunching that slopes up to the pots
    p.box((-s - 0.02, -s - 0.02, -0.9), (s + 0.02, s + 0.02, 0.0), "brick", skip=("-z", "+z"))
    p.box((-s - 0.18, -s - 0.18, 0.0), (s + 0.18, s + 0.18, 0.3), "brick", skip=())
    p.box((-s - 0.32, -s - 0.32, 0.3), (s + 0.32, s + 0.32, 0.6), "brick", skip=("-z",))
    p.box((-s - 0.1, -s - 0.1, 0.6), (s + 0.1, s + 0.1, 0.95), "render", skip=("-z",), taper=0.7)
    for i, (x, y, r, h, rt, lean) in enumerate(pots):
        p.cylinder((x, y, 0.75), r, h, "pot", seg=10, r_top=rt, lean=lean)
        # a rim on each pot
        p.cylinder((x + lean[0], y + lean[1], 0.75 + h - 0.08), rt + 0.06, 0.12, "pot", seg=10)
    return p.finish()


def gutter(name):
    p = Piece(name)
    bm = p.bm
    L = 12.0
    n = 12
    prof = [(0.0, 0.0), (0.08, -0.28), (0.3, -0.36), (0.46, -0.2), (0.5, -0.02)]
    rows = []
    for i in range(n + 1):
        x = -L / 2 + L * i / n
        sag = -0.09 * math.sin(math.pi * ((i % 6) / 6))  # sags between brackets every 6 studs
        rows.append([bm.verts.new((x, y, z + sag)) for (y, z) in prof])
    rx, ry, rw, rh = REGIONS["iron"]
    for i in range(n):
        for j in range(len(prof) - 1):
            f = bm.faces.new([rows[i][j], rows[i + 1][j], rows[i + 1][j + 1], rows[i][j + 1]])
            for l, (a, b) in zip(f.loops, [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]):
                l[p.uv].uv = ((rx + 4 + a * (rw - 8) / n) / SIZE, 1 - (ry + 10 + b * 20) / SIZE)
    bm.normal_update()
    for x in (-L / 2 + 0.3, 0.0 + jitter(0.2)):  # brackets (one missing at the far end)
        p.box((x - 0.06, 0.0, -0.4), (x + 0.06, 0.52, -0.3), "iron", skip=("-y",))
    return p.finish()


def down_pipe(name):
    p = Piece(name)
    L = 12.0
    p.cylinder((0, 0.32, 0.6), 0.17, L - 1.6, "iron", seg=8, cap=False)
    # the shoe kicks out at the foot; the swan neck runs back to the gutter at the top
    p.box((-0.2, 0.15, 0.0), (0.2, 0.9, 0.6), "iron", skip=("-y",), rot=rotx(-20), pivot=(0, 0.3, 0.6))
    p.box((-0.18, 0.15, L - 1.0), (0.18, 0.62, L - 0.6), "iron", skip=("-y",))
    p.box((-0.17, 0.3, L - 1.0), (0.17, 0.62, L), "iron", skip=())
    for z in (2.5, 6.5, 10.0):  # holdfasts
        p.box((-0.26, 0.0, z), (0.26, 0.22, z + 0.14), "iron", skip=("-y",))
    return p.finish()


def band(name):
    """12 of the course along a wall's top that hides the ceiling's edge: a weathered stone band with a
    chamfered drip below, set 0.6 proud; the stones' joints never quite even."""
    p = Piece(name)
    x = -6.0
    while x < 6.0 - 0.05:
        w = min(6.0 - x, random.uniform(1.6, 2.6))
        p.box((x + 0.02, 0, -0.05), (x + w - 0.02, 0.64, 0.95), "stone", skip=("-y",))
        p.box((x + 0.02, 0, -0.32), (x + w - 0.02, 0.4, -0.05), "stone", skip=("-y", "+z"), taper=None)
        x += w
    return p.finish()


RW, RD = 12.0, 10.0  # the roof bay's wedge: width and depth (Builders/VillageDress steepens BuildingBuilder's roof)
P_SLATE, P_IRON = 0.8, 0.5  # rise over run: a 39 degree slate roof, a 27 degree iron one (Config/VillageKit.Pitch)


def roof(name, iron, RR, region=None):
    """One slope, in the wedge's frame: eaves at y = -RD/2, z = -RR/2; ridge at y = +RD/2, z = +RR/2.
    (Wedge-local Roblox axes: Z toward the ridge is Blender +y; the face sits 0.12 proud of the slope.)"""
    p = Piece(name)
    bm = p.bm
    slope = math.hypot(RD, RR)
    nrm = Vector((0, -RR, RD)).normalized()  # out of the slope, up and toward the eaves
    lift = nrm * 0.2

    def at(x, s, up=0.0):  # x along, s 0..1 eaves to ridge, up off the slope
        return Vector((x, -RD / 2 + RD * s, -RR / 2 + RR * s)) + lift + nrm * up

    nx, ns = 6, 8
    grid = []
    for i in range(nx + 1):
        x = -RW / 2 + RW * i / nx
        col = []
        for j in range(ns + 1):
            s = j / ns
            # the roof has settled: a slight dip in the middle of the bay and toward the eaves
            sag = -0.12 * math.sin(math.pi * i / nx) * math.sin(math.pi * s * 0.9)
            col.append(bm.verts.new(at(x, s, sag)))
        grid.append(col)
    region = region or ("iron" if iron else "slate")
    rx, ry, rw, rh = REGIONS[region]
    d = 20.0 if not iron else 18.0
    ox, oy = random.uniform(2, rw - RW * d - 2) if rw > RW * d + 4 else 2, 2
    for i in range(nx):
        for j in range(ns):
            f = bm.faces.new([grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1]])
            for l, (a, b) in zip(f.loops, [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]):
                u = ox + (RW * a / nx) * min(d, (rw - 4) / RW)
                v = oy + (1 - b / ns) * (rh - 6)
                l[p.uv].uv = ((rx + u) / SIZE, 1 - (ry + v) / SIZE)
    # the eaves' edge: a thin fascia of slate ends (or the sheet edge) so the slope has thickness
    for i in range(nx):
        a, b = grid[i][0], grid[i + 1][0]
        c = bm.verts.new(b.co - nrm * 0.25)
        e = bm.verts.new(a.co - nrm * 0.25)
        f = bm.faces.new([e, c, b, a])
        p._map_face(f, "dark", PX)
    if not iron:
        # the ridge roll along the top, half a tile each side, slightly uneven tile to tile
        for i in range(4):
            x0 = -RW / 2 + RW * i / 4
            top = at(0, 1.0).z
            p.box((x0 + 0.02, RD / 2 - 0.45, top - 0.05), (x0 + RW / 4 - 0.02, RD / 2 + 0.05, top + 0.28 + jitter(0.03)), region, density=14, skip=("-z",), taper=0.75)
        # two slipped slates hanging a little below their course
        for sx, ss in ((-3.1, 0.42), (2.4, 0.7)):
            a = at(sx, ss, 0.05)
            pts = [a + Vector((-0.35, 0, 0)), a + Vector((0.35, 0, 0)), at(sx + 0.38, ss + 0.06, 0.06), at(sx - 0.3, ss + 0.06, 0.06)]
            p.quad([tuple(v) for v in pts], region)
    else:
        # one sheet lifted at its lower corner
        a = at(3.0, 0.0, 0.0)
        pts = [a, a + Vector((2.0, 0, 0)), at(5.0, 0.3, 0.0), at(3.0, 0.3, 0.0)]
        pts[1] = pts[1] + nrm * 0.5
        p.quad([tuple(v) for v in pts], "iron", both=True)
    # closed underneath, so a camera that slips under the slope sees dark boarding, not the sky
    lo = [Vector((x, -RD / 2 + RD * s_, -RR / 2 + RR * s_)) - nrm * 0.05 for x, s_ in ((-RW / 2, 0), (RW / 2, 0), (RW / 2, 1), (-RW / 2, 1))]
    vs = [bm.verts.new(v) for v in lo]
    f = bm.faces.new(list(reversed(vs)))
    p._map_face(f, "dark", PX)
    bm.normal_update()
    return p.finish()


def blade(p, base, ang, lean, h, w, region, u_col):
    """A bent blade or leaf: three segments, both sides, UV running up the region from its base."""
    rx, ry, rw, rh = REGIONS[region]
    dirx, diry = math.cos(ang), math.sin(ang)
    pts = []
    for k in range(4):
        t = k / 3
        out = lean * t * t
        width = w * (1 - t * 0.85) if k < 3 else 0.0
        cx = base[0] + dirx * out
        cy = base[1] + diry * out
        cz = base[2] + h * t - lean * 0.25 * t * t * t
        px, py = -diry * width / 2, dirx * width / 2
        pts.append(((cx - px, cy - py, cz), (cx + px, cy + py, cz), t))
    for k in range(3):
        (a0, a1, t0), (b0, b1, t1) = pts[k], pts[k + 1]
        v0 = rh - 4 - t0 * (rh - 8)
        v1 = rh - 4 - t1 * (rh - 8)
        uvs = [(u_col, v0), (u_col + 6, v0), (u_col + 6, v1), (u_col, v1)]
        p.quad([a0, a1, b1, b0], region, uvs=uvs, both=True)


def weeds_grass(name):
    p = Piece(name)
    for i in range(22):
        r = random.uniform(0, 0.55)
        a = random.uniform(0, 2 * math.pi)
        base = (r * math.cos(a), r * math.sin(a), 0.0)
        h = random.uniform(0.9, 2.3)
        dead = random.random() < 0.4
        u = random.uniform(150, 240) if dead else random.uniform(4, 110)
        blade(p, base, a + jitter(0.6), random.uniform(0.3, 1.1), h, random.uniform(0.12, 0.22), "grass", u)
    for i in range(4):  # seed heads on bare stems
        a = random.uniform(0, 2 * math.pi)
        base = (0.3 * math.cos(a), 0.3 * math.sin(a), 0.0)
        blade(p, base, a, 0.4, random.uniform(2.4, 3.0), 0.05, "grass", 200)
    return p.finish()


def weeds_dock(name):
    p = Piece(name)
    for i in range(7):
        a = 2 * math.pi * i / 7 + jitter(0.3)
        blade(p, (0, 0, 0.05), a, random.uniform(0.8, 1.5), random.uniform(0.9, 1.5), random.uniform(0.55, 0.8), "leaf", random.uniform(4, 200))
    # the dock's seed spike gone rust-brown, and two nettle stems
    blade(p, (0.1, 0.05, 0), 0.4, 0.3, 3.2, 0.16, "leaf", 236)
    for a in (2.0, 4.4):
        base = (0.35 * math.cos(a), 0.35 * math.sin(a), 0)
        blade(p, base, a, 0.2, random.uniform(2.0, 2.6), 0.3, "leaf", random.uniform(20, 80))
    return p.finish()



# ------------------------------------------------------------------------------- massing (step 2)
def strip(p, pts_top, pts_bot, y0, y1, region, length):
    """A board along a polyline: front (+y) and back faces and its lower edge, UVs running along it."""
    bm = p.bm
    rx, ry, rw, rh = REGIONS[region]
    d = min(PX, (rw - 8) / max(1e-6, length))
    ox = random.uniform(2, max(2, rw - length * d - 4))
    acc = [0.0]
    for i in range(1, len(pts_top)):
        acc.append(acc[-1] + math.dist(pts_top[i], pts_top[i - 1]))
    ztop = max(z for _, z in pts_top)

    def uv(i, z):
        return ((rx + ox + acc[i] * d) / SIZE, 1 - (ry + 4 + min(rh - 8, (ztop - z) * 30)) / SIZE)

    for y, flip in ((y1, False), (y0, True)):
        for i in range(len(pts_top) - 1):
            q = [(pts_bot[i], i), (pts_bot[i + 1], i + 1), (pts_top[i + 1], i + 1), (pts_top[i], i)]
            if flip:
                q.reverse()
            vs = [bm.verts.new((x, y, z)) for (x, z), _ in q]
            f = bm.faces.new(vs)
            for l, ((x, z), k) in zip(f.loops, q):
                l[p.uv].uv = uv(k, z)
    for i in range(len(pts_bot) - 1):  # the lower edge
        (xa, za), (xb, zb) = pts_bot[i], pts_bot[i + 1]
        vs = [bm.verts.new(c) for c in ((xa, y0, za), (xb, y0, zb), (xb, y1, zb), (xa, y1, za))]
        f = bm.faces.new(vs)
        for l, k in zip(f.loops, (i, i + 1, i + 1, i)):
            l[p.uv].uv = uv(k, pts_bot[k][1])
    bm.normal_update()


def barge(name, rr, fancy):
    """The bargeboards along a gable's two verges, in the gable wall's frame: the wall face is y = 0, its
    eaves' tips at x = -RD and +RD (z = 0), the apex at z = rr; the boards sit under the roof's overhang.
    Fancy (slate houses): a scalloped lower edge, a finial and pendant at the apex, drops at the feet; one
    scallop broken off. Plain (iron sheds): a straight weathered board."""
    p = Piece(name)
    y0, y1 = 0.76, 0.92
    lift = 0.16  # the roof's face sits above the slope line
    n = 28 if fancy else 1
    for side in (-1, 1):
        top, bot = [], []
        for i in range(n + 1):
            t = i / n
            x = side * RD * (1 - t)
            z = rr * t + lift
            depth = 0.58
            if fancy:
                u = t * math.hypot(RD, rr) / 1.05
                depth = 0.5 + 0.32 * (0.5 - 0.5 * math.cos(2 * math.pi * u)) ** 0.6
                if side > 0 and 0.38 < t < 0.45:
                    depth = 0.45  # a scallop gone
            top.append((x, z + 0.12))
            bot.append((x, z + 0.12 - depth))
        strip(p, top, bot, y0 - (0.0 if side < 0 else 0.02), y1, "paint" if fancy else "plank", math.hypot(RD, rr))
        if fancy:  # the drop at the foot of each verge
            x = side * (RD - 0.2)
            p.box((x - 0.14, y0 - 0.02, lift - 1.1), (x + 0.14, y1 + 0.04, lift + 0.2), "paint", taper=0.5)
    if fancy:
        # finial above the apex, a pendant below it
        p.box((-0.17, y0 - 0.04, rr - 1.4), (0.17, y1 + 0.06, rr + 0.5), "paint")
        p.box((-0.2, y0 - 0.06, rr + 0.5), (0.2, y1 + 0.08, rr + 1.5), "paint", taper=0.15)
        p.box((-0.12, y0 - 0.02, rr - 2.1), (0.12, y1 + 0.02, rr - 1.4), "paint", rot=None)
    return p.finish()


def dormer(name):
    """A gabled dormer on the front slope, its front face at y = 0 and its foot at z = 0: a lead apron,
    a two-light casement gone dark (one light boarded), slate-hung cheeks, a little slate roof with a
    ridge roll, a weatherboarded gable with thin bargeboards. Its back runs 8.5 into the main roof."""
    p = Piece(name)
    hw, eh, rh_, back = 2.3, 4.4, 6.4, -8.5
    p.box((-hw - 0.15, -0.6, 0.0), (hw + 0.15, 0.14, 0.45), "iron", skip=("-y",), rot=rotx(-4))  # the apron
    # frame and window
    p.box((-hw, -0.3, 0.45), (-hw + 0.45, 0.08, eh), "paint", skip=("-y",))
    p.box((hw - 0.45, -0.3, 0.45), (hw, 0.08, eh), "paint", skip=("-y",))
    p.box((-hw + 0.45, -0.3, eh - 0.4), (hw - 0.45, 0.08, eh), "paint", skip=("-y",))
    p.box((-hw + 0.45, -0.3, 0.45), (hw - 0.45, 0.1, 0.7), "paint", skip=("-y",), rot=rotx(-5))  # sill
    p.quad([(-hw + 0.45, -0.55, 0.7), (hw - 0.45, -0.55, 0.7), (hw - 0.45, -0.55, eh - 0.4), (-hw + 0.45, -0.55, eh - 0.4)], "dark")
    p.box((-0.08, -0.5, 0.7), (0.08, -0.2, eh - 0.4), "paint", skip=("-y",))  # the mullion
    for x0, x1 in ((-hw + 0.45, -0.08), (0.08, hw - 0.45)):
        zm = (0.7 + eh - 0.4) / 2
        p.box((x0, -0.45, zm - 0.05), (x1, -0.3, zm + 0.05), "paint", skip=("-y",))  # transoms
    p.box((0.1, -0.2, 1.0), (hw - 0.4, -0.06, 1.65), "plank", skip=("-y",), rot=roty(4))  # one light boarded
    p.box((0.1, -0.19, 2.2), (hw - 0.5, -0.05, 2.85), "plank", skip=("-y",), rot=roty(-3))
    # cheeks, slate-hung
    for sx in (-1, 1):
        a, b = (-hw - 0.15, -hw) if sx < 0 else (hw, hw + 0.15)
        p.box((a, back, 0.2), (b, 0.0, eh), "slate", density=20, skip=("-y",))
    # the gable: rendered triangle and two thin barges
    p.quad([(-hw, 0.02, eh), (hw, 0.02, eh), (0, 0.02, rh_ - 0.1)], "plank")
    ang = math.degrees(math.atan2(rh_ - eh, hw + 0.4))
    for sx in (-1, 1):
        L = math.hypot(hw + 0.45, rh_ - eh) + 0.1
        x0 = sx * (hw + 0.45)
        p.box((min(0, sx * L), 0.06, rh_ - 0.36), (max(0, sx * L), 0.2, rh_ + 0.06), "paint", rot=roty(sx * ang), pivot=(0, 0.13, rh_ + 0.06))
    # the roof: two slopes from the eaves to the ridge, running back into the main roof
    bm = p.bm
    for sx in (-1, 1):
        e = (sx * (hw + 0.45), eh - 0.12)
        r = (0.0, rh_ + 0.1)
        pts = [(e[0], 0.45, e[1]), (e[0], back, e[1]), (r[0], back, r[1]), (r[0], 0.45, r[1])]
        if sx > 0:
            pts = [pts[1], pts[0], pts[3], pts[2]]
        f = bm.faces.new([bm.verts.new(c) for c in pts])
        bm.normal_update()
        p._map_face(f, "slate", 20)
        # the slate edge at the eaves
        p.box((min(e[0], e[0] - sx * 0.4), back, e[1] - 0.18), (max(e[0], e[0] - sx * 0.4), 0.45, e[1]), "dark", skip=("+z",))
    for k in range(4):  # the ridge roll
        y_a = 0.45 - k * 2.2
        p.box((-0.3, y_a - 2.15, rh_ + 0.02), (0.3, y_a, rh_ + 0.32 + jitter(0.03)), "slate", density=14, skip=("-z",), taper=0.7)
    return p.finish()


def porch_hood(name):
    """A gabled timber hood over a front door, its back on the wall face (y = 0), z = 0 at its eaves: a
    slate roof, a plain bargeboard gable, and two bracketed posts against the wall; it sags at the front."""
    p = Piece(name)
    hw, proj, rise = 3.5, 2.9, 2.2
    bm = p.bm
    sag = -0.12
    for sx in (-1, 1):
        e0, e1 = (sx * (hw + 0.2), 0.0, 0.0), (sx * (hw + 0.2), proj, sag)
        r0, r1 = (0.0, 0.0, rise), (0.0, proj, rise + sag * 0.6)
        pts = [e0, e1, r1, r0] if sx < 0 else [e1, e0, r0, r1]
        f = bm.faces.new([bm.verts.new(c) for c in pts])
        bm.normal_update()
        p._map_face(f, "slate", 20)
        under = [(c[0], c[1], c[2] - 0.2) for c in reversed(pts)]
        f = bm.faces.new([bm.verts.new(c) for c in under])
        bm.normal_update()
        p._map_face(f, "plank", PX)
    # the open front gable: a tie beam, a king post and barges
    p.box((-hw, proj - 0.4, -0.45), (hw, proj - 0.1, -0.05), "paint")
    p.box((-0.14, proj - 0.38, -0.1), (0.14, proj - 0.12, rise - 0.3), "paint")
    ang = math.degrees(math.atan2(rise, hw + 0.2))
    for sx in (-1, 1):
        x0 = sx * (hw + 0.3)
        L = math.hypot(hw + 0.3, rise) + 0.1
        p.box((min(0, sx * L), proj - 0.12, rise - 0.45), (max(0, sx * L), proj + 0.04, rise + 0.05), "paint", rot=roty(sx * ang), pivot=(0, proj, rise + 0.05))
    # brackets: a post on the wall, a plate out to the front, a curved brace between (two straight pieces)
    for sx in (-1, 1):
        x = sx * (hw - 0.3)
        p.box((x - 0.2, 0.0, -2.4), (x + 0.2, 0.32, -0.1), "paint", skip=("-y",))
        p.box((x - 0.18, 0.0, -0.45), (x + 0.18, proj, -0.08), "paint", skip=("-y",))
        p.box((x - 0.15, 0.1, -1.9), (x + 0.15, 0.4, -1.0), "paint", rot=rotx(-30), pivot=(x, 0.2, -1.9))
        p.box((x - 0.15, 0.6, -1.45), (x + 0.15, 1.8, -1.15), "paint", rot=rotx(-38), pivot=(x, 0.6, -1.3))
    return p.finish()


def valance(name):
    """12 of the platform canopy's timber valance, its top centre at the origin and its face to +y: dagger
    boards on a rail, the paint flaking; two boards gone, one snapped short, one hanging askew."""
    p = Piece(name)
    w = 0.5
    n = int(12 / w)
    gone = {7, 18}
    p.box((-6, -0.08, -0.32), (6, 0.1, 0.0), "paint")
    for i in range(n):
        if i in gone:
            continue
        x0, x1 = -6 + i * w + 0.02, -6 + (i + 1) * w - 0.02
        xc = (x0 + x1) / 2
        L = 1.6 if i != 12 else 0.9
        tip = L - 0.36
        pts = [(x0, -0.0), (x1, -0.0), (x1, -tip), (xc, -L), (x0, -tip)]
        rot = roty(7 if i == 3 else 0)
        for y, flip in ((0.04, False), (-0.04, True)):
            vs = []
            for x, z in (reversed(pts) if flip else pts):
                v = Vector((x, y, z - 0.25))
                if i == 3:
                    v = (Matrix.Translation(Vector((x0, 0, -0.25))) @ rot @ Matrix.Translation(Vector((-x0, 0, 0.25)))) @ v
                vs.append(p.bm.verts.new(v))
            f = p.bm.faces.new(vs)
            p.bm.normal_update()
            p._map_face(f, "paint", PX)
    return p.finish()




# ---------------------------------------------------------------------------------- ivy (step 3)
def ivy_patch(name, xl, w, h, walkers, seed, climb=0.9):
    """Ivy grown up a wall from a root at the origin (the wall face is y = 0): stems wander up from the
    root and branch, the cells near them fill with a lumpy leaf mass, loose leaves stand off its edges
    and over it, old woody stems show at the root. walkers: (start angle from vertical, budget)."""
    rnd = random.Random(seed)
    p = Piece(name)
    bm = p.bm
    cell = 0.5
    nx, nz = int(round(w / cell)), int(round(h / cell))
    seen = []
    todo = [((rnd.uniform(-0.3, 0.3), 0.2), a, b) for a, b in walkers]
    while todo:
        (x, z), a, budget = todo.pop()
        while budget > 0:
            seen.append((x, z, budget))
            a = max(-1.5, min(1.5, a * climb + rnd.gauss(0, 0.2)))  # ivy climbs: the angle eases up
            nx_ = x + 0.4 * math.sin(a)
            if not (xl + 0.4 < nx_ < xl + w - 0.4):
                a = -a  # turned back by the patch's edge
                nx_ = x + 0.4 * math.sin(a)
            x = nx_
            z += 0.4 * math.cos(a)
            budget -= 0.4
            if not (0 <= z < h - 0.3):
                break
            if rnd.random() < 0.07:
                todo.append(((x, z), a + rnd.choice((-1, 1)) * rnd.uniform(0.5, 0.9), budget * 0.65))
    cov = set()
    for i in range(nx):
        for k in range(nz):
            cx, cz = xl + (i + 0.5) * cell, (k + 0.5) * cell
            for (sx, sz, b) in seen:
                rr = 0.55 + 0.45 * min(1.0, b / 3)  # thicker where the stem is old
                if (cx - sx) ** 2 + (cz - sz) ** 2 < rr * rr:
                    cov.add((i, k))
                    break
    rx, ry, rw, rh = REGIONS["ivy"]
    D = min(20.0, (rw - 8) / w, (rh - 8) / h)
    verts = {}

    def vert(i, k):
        if (i, k) not in verts:
            full = all(c in cov for c in ((i - 1, k - 1), (i, k - 1), (i - 1, k), (i, k)))
            x, z = xl + i * cell, k * cell
            swell = 0.5 + 0.25 * math.sin(x * 1.3 + seed) * math.sin(z * 0.9 + seed * 0.7) + 0.25 * math.sin(x * 0.5 - z * 0.7)
            out = 0.1 + 0.22 * swell + rnd.uniform(0.0, 0.04) if full else 0.05
            verts[(i, k)] = (bm.verts.new((xl + i * cell, out, k * cell)), xl + i * cell, k * cell)
        return verts[(i, k)]

    for (i, k) in cov:
        quad = [vert(i, k), vert(i, k + 1), vert(i + 1, k + 1), vert(i + 1, k)]
        f = bm.faces.new([q[0] for q in quad])
        for l, (_, x, z) in zip(f.loops, quad):
            l[p.uv].uv = ((rx + 4 + (x - xl) * D) / SIZE, 1 - (ry + 4 + (h - z) * D) / SIZE)
    lx, ly, lw, lh = REGIONS["ivyleaf"]

    def leaf(x, z, out, size, ang, tilt):
        """Three pointed lobes from the stalk: the middle one longest, the side ones splayed."""
        up = Vector((math.sin(ang), 0, math.cos(ang)))
        side = Vector((math.cos(ang), 0, -math.sin(ang)))
        n = Vector((0, 1, 0))
        up = (up * math.cos(tilt) + n * math.sin(tilt)).normalized()
        c = Vector((x, out, z)) - up * size * 0.35
        u0, v0 = rnd.uniform(4, lw - 24), rnd.uniform(4, lh - 24)
        for lobe, length, spread in ((0.0, 1.0, 0.34), (1.05, 0.7, 0.3), (-1.05, 0.7, 0.3)):
            d = up * math.cos(lobe) + side * math.sin(lobe)
            q = d.cross(n).normalized() if abs(d.dot(n)) < 0.99 else side
            q = (q - d * q.dot(d)).normalized()
            pts = [c - q * size * spread, c + d * size * length, c + q * size * spread]
            if lobe != 0:
                pts = [c, pts[1], c + q * size * spread * (1 if lobe < 0 else -1)]
            if (pts[1] - pts[0]).cross(pts[2] - pts[1]).y < 0:
                pts.reverse()  # faces out of the wall (the engine draws one side)
            f = bm.faces.new([bm.verts.new(v) for v in pts])
            for l, v in zip(f.loops, pts):
                l[p.uv].uv = ((lx + u0 + 10 + (v - c).dot(side) * 14) / SIZE, 1 - (ly + v0 + 20 - (v - c).dot(up) * 14) / SIZE)

    for (i, k) in sorted(cov):
        cx, cz = xl + (i + 0.5) * cell, (k + 0.5) * cell
        edge = [d for d in ((1, 0), (-1, 0), (0, 1), (0, -1)) if (i + d[0], k + d[1]) not in cov]
        for d in edge[:2]:
            leaf(cx + d[0] * 0.3 + rnd.uniform(-0.1, 0.1), cz + d[1] * 0.3 + rnd.uniform(-0.1, 0.1),
                 0.12 + rnd.uniform(0, 0.15), rnd.uniform(0.38, 0.55), rnd.uniform(-0.6, 0.6) + d[0] * 0.5, rnd.uniform(0.1, 0.6))
        if not edge and rnd.random() < 0.3:
            leaf(cx, cz, 0.38 + rnd.uniform(0, 0.12), rnd.uniform(0.4, 0.55), rnd.uniform(-0.7, 0.7), rnd.uniform(0.4, 1.0))
    for s in range(3):  # old stems at the root, thick as a wrist
        x = rnd.uniform(-0.35, 0.35)
        p.box((x - 0.07, 0.05, 0.0), (x + 0.07, 0.2, 1.4 + rnd.uniform(0, 0.8)), "plank", rot=roty(rnd.uniform(-12, 12)), pivot=(x, 0.1, 0))
    bm.normal_update()
    return p.finish()



pieces = {}
pieces["Sash"] = sash("Sash", brick_head=False)
pieces["SashBrick"] = sash("SashBrick", brick_head=True)
pieces["Boards"] = boards("Boards")
pieces["DoorCase"] = door_case("DoorCase")
pieces["Quoin"] = quoin("Quoin")
pieces["ChimneyA"] = chimney("ChimneyA", [(-0.45, 0.1, 0.4, 1.9, 0.34, (0, 0)), (0.5, -0.05, 0.36, 1.5, 0.36, (0.04, 0))])
pieces["ChimneyB"] = chimney(
    "ChimneyB",
    [(-0.6, 0.2, 0.36, 1.7, 0.3, (0, 0)), (0.05, -0.15, 0.4, 2.3, 0.34, (-0.12, 0.05)), (0.65, 0.25, 0.36, 0.7, 0.36, (0, 0))],
)
pieces["Gutter"] = gutter("Gutter")
pieces["Band"] = band("Band")
pieces["DownPipe"] = down_pipe("DownPipe")
pieces["RoofSlate"] = roof("RoofSlate", iron=False, RR=RD * P_SLATE)
pieces["RoofIron"] = roof("RoofIron", iron=True, RR=RD * P_IRON)
pieces["BargeSlate"] = barge("BargeSlate", RD * P_SLATE, fancy=True)
pieces["BargeIron"] = barge("BargeIron", RD * P_IRON, fancy=False)
pieces["Dormer"] = dormer("Dormer")
pieces["PorchHood"] = porch_hood("PorchHood")
pieces["Valance"] = valance("Valance")
pieces["IvyCorner"] = ivy_patch("IvyCorner", -0.6, 7.0, 10.0, [(0.35, 11), (0.7, 8), (0.05, 9)], 31)
pieces["IvyTall"] = ivy_patch("IvyTall", -3.5, 7.5, 12.0, [(-0.2, 13), (0.25, 12), (0.6, 7), (-0.7, 6)], 47)
pieces["IvyFoot"] = ivy_patch("IvyFoot", -4.5, 9.0, 4.5, [(-1.2, 6), (1.1, 6), (0.3, 4), (-0.4, 3.5)], 59, climb=1.0)
pieces["WeedsGrass"] = weeds_grass("WeedsGrass")
pieces["WeedsDock"] = weeds_dock("WeedsDock")

# ----------------------------------------------------------------------------- trees and cover (step 4)
# From the references (stag-headed and dead oaks in fields, an overgrown hawthorn hedge gone to a row of
# leggy stems, bramble thickets, sycamore saplings): trees grown stem by stem, each branch a crooked tube
# that forks, thins and in places snaps off short, leaving pale heartwood; the dead limbs silver where the
# bark has dropped; the living ones carrying sparse withered leaves. Hedges and thickets are a dense,
# irregular leaf mass (never a ball: its outline is ragged and shoots stand out of it) on visible stems.
#
# Each tree, hedge and thicket also has a lighter phone version (Lite: the same skeleton, its finest
# orders and most leaves left off, the same outline), drawn under Performance in its place
# (Config/VillageKit `fallback`). They all share a second atlas, tree_atlas.png (village_atlas.py).
TREE_REGIONS = {  # mirrors village_atlas.py TREE_REGIONS
    "t_bark": (0, 0, 512, 256),
    "t_dead": (512, 0, 512, 256),
    "t_twig": (0, 256, 256, 128),
    "t_stem": (256, 256, 256, 128),
    "t_cane": (0, 384, 256, 128),
    "t_wound": (256, 384, 256, 128),
    "t_hedge": (512, 256, 512, 256),
    "t_bramble": (0, 512, 512, 256),
    "t_oakleaf": (512, 512, 256, 256),
    "t_leaf": (768, 512, 256, 256),
    "t_birch": (0, 768, 256, 128),
    "t_clay": (0, 896, 256, 128),
    "t_pine": (256, 768, 256, 128),
    "t_needle": (256, 896, 256, 128),
    "t_bleaf": (512, 768, 256, 256),
    "t_dark": (768, 768, 256, 256),
}
REGIONS.update(TREE_REGIONS)
TREE_ATLAS = os.path.join(os.path.dirname(ATLAS), "tree_atlas.png")
TREE_PIECES = set()
TREE_INFO = {}  # name: extra fields for VillageKit.json (drawn, cover boxes, flags)
UP = Vector((0, 0, 1))


def perp(v):
    a = Vector((1, 0, 0)) if abs(v.x) < 0.9 else Vector((0, 1, 0))
    return v.cross(a).normalized()


def tube(p, pts, radii, region, sides, rnd, tip=False, cap=None, rough=0.06, density=PX):
    """A tube through pts (parallel-transported rings, a little uneven like bark). tip: the last ring closes
    to a point; cap: a region for a flat end (a snapped limb's heartwood)."""
    bm = p.bm
    n = len(pts)
    tans = []
    for i in range(n):
        a = pts[max(0, i - 1)]
        b = pts[min(n - 1, i + 1)]
        tans.append((b - a).normalized())
    norm = perp(tans[0])
    rings = []
    for i in range(n):
        if i > 0:
            axis = tans[i - 1].cross(tans[i])
            if axis.length > 1e-6:
                ang = tans[i - 1].angle(tans[i])
                norm = (Matrix.Rotation(ang, 3, axis.normalized()) @ norm).normalized()
        bi = tans[i].cross(norm)
        if tip and i == n - 1:
            rings.append([bm.verts.new(pts[i])])
            continue
        ring = []
        for k in range(sides):
            a = 2 * math.pi * k / sides
            r = radii[i] * (1 + rnd.uniform(-rough, rough))
            ring.append(bm.verts.new(pts[i] + (norm * math.cos(a) + bi * math.sin(a)) * r))
        rings.append(ring)
    rx, ry, rw, rh = REGIONS[region]
    for i in range(n - 1):
        r0, r1 = rings[i], rings[i + 1]
        seg = (pts[i + 1] - pts[i]).length
        circ = 2 * math.pi * max(radii[i], 0.02)
        d = min(density, (rw - 4) / circ, (rh - 4) / max(seg, 1e-3))
        ox = random.uniform(2, max(2, rw - circ * d - 2))
        oy = random.uniform(2, max(2, rh - seg * d - 2))
        for k in range(sides):
            j = (k + 1) % sides
            u0 = ox + circ * d * k / sides
            u1 = ox + circ * d * (k + 1) / sides
            if len(r1) == 1:
                f = bm.faces.new([r0[k], r0[j], r1[0]])
                uvs = [(u0, seg * d), (u1, seg * d), ((u0 + u1) / 2, 0)]
            else:
                f = bm.faces.new([r0[k], r0[j], r1[j], r1[k]])
                uvs = [(u0, seg * d), (u1, seg * d), (u1, 0), (u0, 0)]
            for l, (u, v) in zip(f.loops, uvs):
                l[p.uv].uv = ((rx + u) / SIZE, 1 - (ry + oy + v) / SIZE)
    if cap and len(rings[-1]) > 1:
        f = bm.faces.new(rings[-1])
        bm.normal_update()
        p._map_face(f, cap, density)


LEAF_SHAPES = {
    # outlines in leaf units (x across, y along from the stalk); both sides are drawn
    "oak": [(0, 0), (0.2, 0.22), (0.3, 0.5), (0.22, 0.78), (0, 1), (-0.24, 0.74), (-0.3, 0.46), (-0.18, 0.2)],
    "palm": [(0, 0), (0.18, 0.14), (0.5, 0.28), (0.3, 0.42), (0.36, 0.74), (0.12, 0.6), (0, 1), (-0.12, 0.6),
             (-0.36, 0.74), (-0.3, 0.42), (-0.5, 0.28), (-0.18, 0.14)],
    "small": [(0, 0), (0.3, 0.3), (0.24, 0.7), (0, 1), (-0.26, 0.66), (-0.28, 0.28)],
    "oval": [(0, 0), (0.28, 0.25), (0.3, 0.6), (0, 1), (-0.3, 0.6), (-0.28, 0.25)],
}



def leaf(p, at, along, face, size, region, shape="oval", both=True):
    """One leaf at `at`, pointing `along`, its face toward `face`; both sides, or (both=False, on the outside of
    a mass, where its back is never seen) the front only."""
    along = along.normalized()
    side = along.cross(face).normalized()
    if side.length < 1e-6:
        side = perp(along)
    pts = [at + side * (x * size) + along * (y * size) for x, y in LEAF_SHAPES[shape]]
    p.quad(pts, region, both=both)


def on_face(rnd, face):
    """A random point on a mass's face (a quad: two triangles), and its normal."""
    vs, nrm = face
    a, b, c = (vs[0], vs[1], vs[2]) if rnd.random() < 0.5 or len(vs) < 4 else (vs[0], vs[2], vs[3])
    u, v = rnd.random(), rnd.random()
    if u + v > 1:
        u, v = 1 - u, 1 - v
    return a + (b - a) * u + (c - a) * v, nrm


def cards(p, rnd, surface, count, size, region):
    """Leaf-spray cards laid over a mass, overlapping, each standing a little off the surface and tipped
    at its own angle, front only (their backs face the core). Each has its own ragged outline (the atlas
    paints the leaves on it), and those outlines make the mass's edge."""
    for _ in range(count):
        at, nrm = on_face(rnd, surface[rnd.randrange(len(surface))])
        face = (nrm + Vector((rnd.gauss(0, 0.55), rnd.gauss(0, 0.55), rnd.gauss(0, 0.55)))).normalized()
        if face.dot(nrm) < 0.25:
            face = nrm
        along = (Matrix.Rotation(rnd.uniform(0, 6.28), 3, face) @ perp(face)).normalized()
        side = along.cross(face).normalized()
        s = size * rnd.uniform(0.75, 1.3)
        centre = at + nrm * rnd.uniform(0.05, 0.35)
        pts = []
        for k in range(8):
            ang = 2 * math.pi * k / 8 + rnd.uniform(-0.25, 0.25)
            rr = s * 0.5 * (rnd.uniform(0.75, 1.0) if k % 2 == 0 else rnd.uniform(0.45, 0.7))
            pts.append(centre + side * math.cos(ang) * rr + along * math.sin(ang) * rr)
        p.quad(pts, region)


def bend(rnd, d, crook, rise):
    v = (d + Vector((rnd.gauss(0, crook), rnd.gauss(0, crook), rnd.gauss(0, crook))) + UP * rise).normalized()
    if v.z < -0.3:  # limbs may sag, never dive into the ground
        v.z = -0.3
        v.normalize()
    return v


def turn_from(d, angle, azimuth):
    """d turned `angle` away from itself, round its own axis by `azimuth`."""
    n = perp(d)
    n = Matrix.Rotation(azimuth, 3, d) @ n
    return (Matrix.Rotation(angle, 3, d.cross(n).normalized()) @ d).normalized()


def grow(rnd, spec, start, d, length, radius, order, out, dead=False):
    """One branch and what grows from it: at its end it forks into `fork` children of nearly its own
    size (an oak's crooked net), and along it puts out `lat` thinner side branches. spec[order]: segs,
    crook, rise, taper, fork, lat, its own angle, length and radius (shares of the parent's), and the
    chances it has snapped off or is dead. Each branch is recorded as (points, radii, order, dead,
    snapped)."""
    s = spec[order]
    snapped = rnd.random() < s.get("broken", 0)
    if snapped:
        length *= rnd.uniform(0.35, 0.65)
    dead = dead or rnd.random() < s.get("dead", 0)
    segs = max(1, s["segs"])
    pts, radii = [start], [radius]
    for k in range(segs):
        d = bend(rnd, d, s["crook"], s["rise"])
        pts.append(pts[-1] + d * (length / segs))
        radii.append(radius * (1 - (k + 1) / segs * s["taper"]))
    n = s.get("fork", 0) if order + 1 < len(spec) and not snapped else 0
    n = n if isinstance(n, int) else rnd.randint(*n)
    # snapped: True (a snapped end), None (it forks: its end is hidden in its children) or False (a free tip)
    out.append((pts, radii, order, dead, True if snapped else (None if n > 0 else False)))
    if order + 1 >= len(spec) or snapped:
        return
    c = spec[order + 1]
    az0 = rnd.uniform(0, 6.28)
    for k in range(n):
        cd = turn_from(d, math.radians(rnd.uniform(*c["angle"])), az0 + 2 * math.pi * k / max(1, n) + rnd.uniform(-0.5, 0.5))
        grow(rnd, spec, pts[-1] - d * 0.05, cd, length * rnd.uniform(*c["len"]), radii[-1] * rnd.uniform(*c["rad"]),
             order + 1, out, dead)
    for k in range(s.get("lat", 0)):
        t = rnd.uniform(*s.get("lat_at", (0.3, 0.8)))
        f = t * segs
        i = min(segs - 1, int(f))
        at = pts[i].lerp(pts[i + 1], f - i)
        r_at = radii[i] + (radii[i + 1] - radii[i]) * (f - i)
        pd = (pts[i + 1] - pts[i]).normalized()
        cd = turn_from(pd, math.radians(rnd.uniform(*s.get("lat_angle", (40, 70)))), rnd.uniform(0, 6.28))
        grow(rnd, spec, at, cd, length * rnd.uniform(*c["len"]) * 0.7, r_at * rnd.uniform(*c["rad"]) * 0.7,
             order + 1, out, dead)


def tree_skeleton(seed, trunk_h, R, lean, limbs, spec, top_leader=False):
    """A trunk to the fork at trunk_h, then `limbs` main limbs from its top (or, top_leader, one leader
    carrying on up). Returns the branch list and the roots."""
    rnd = random.Random(seed)
    out = []
    base_dir = Vector((math.sin(lean[0]), math.sin(lean[1]), 1)).normalized()
    # the trunk: four crooked segments, flared at the foot
    pts, radii = [Vector((0, 0, -0.4))], [R * 1.5]
    d = base_dir
    for k, z in enumerate((0.0, 0.9, trunk_h * 0.45, trunk_h * 0.8, trunk_h)):
        if k == 0:
            pts.append(Vector((0, 0, 0)))
            radii.append(R * 1.32)
            continue
        d = bend(rnd, d, 0.04, 0.02)
        pts.append(pts[-1] + d * (z - pts[-1].z) / max(0.2, d.z))
        radii.append(R * (1.12 if k == 1 else 1.02 - 0.16 * k / 4))
    out.append((pts, radii, 0, False, False))
    top, rtop = pts[-1], radii[-1]
    for c in range(limbs):
        az = 2 * math.pi * c / limbs + rnd.uniform(-0.5, 0.5)
        ang = math.radians(rnd.uniform(*spec[1]["angle"]))
        cd = turn_from(d, ang, az)
        ln = rnd.uniform(*spec[1]["len"])
        # the main limbs leave the trunk's top third, staggered, the lowest above any head
        grow(rnd, spec, top - d * rnd.uniform(0, trunk_h * 0.3), cd, ln, rtop * rnd.uniform(*spec[1]["rad"]), 1, out)
    roots = []
    for c in range(5):
        az = 2 * math.pi * c / 5 + rnd.uniform(-0.4, 0.4)
        o = Vector((math.cos(az), math.sin(az), 0))
        roots.append(([o * R * 0.5 + UP * 1.1, o * R * 1.35 + UP * 0.3, o * R * 2.2 + UP * -0.35],
                      [R * 0.42, R * 0.3, R * 0.12]))
    return out, roots, rnd


def perches(branches, n=4, gap=2.5):
    """A few high branch tips a bird could sit on (crows: StationLife), in the piece's Roblox frame from
    its anchor (x, up, out = Blender x, z, y before the export's mirror)."""
    tips = [b[0][-1] for b in branches]  # every end, snapped stubs and the broken tops too
    tips.sort(key=lambda v: -v.z)
    out = []
    for v in tips:
        if all((v - o).length >= gap for o in out):
            out.append(v)
        if len(out) == n:
            break
    return [[round(v.x, 2), round(v.z, 2), round(v.y, 2)] for v in out]


def build_tree(name, seed, branches, roots, lite, leaves=None, live_region="t_bark", limb_region=None, extra=None):
    """Meshes a skeleton. lite: orders past 2 left off, 2 drawn plain, leaves only one in four (bigger)."""
    rnd = random.Random(seed + 7)
    p = Piece(name)
    for pts, radii, order, dead, snapped in branches:
        if lite and order > 2:
            continue
        sides = [10, 7, 5, 4, 3][order] if not lite else [8, 5, 3, 3, 3][order]
        if order == 0:
            region = live_region
        elif order >= 4 or radii[0] < 0.12:
            region = "t_twig" if not dead else "t_dead"
        else:
            region = "t_dead" if dead else (limb_region or live_region)
        tip = snapped is False or order == 0  # the trunk closes in a short cone among its limbs
        cap = "t_wound" if snapped else None
        if lite and order == 2:
            pts, radii = [pts[0], pts[-1]], [radii[0], radii[-1]]
        tube(p, pts, radii, region, sides, rnd, tip=tip, cap=cap)
    for pts, radii in roots:
        tube(p, [Vector(v) for v in pts], radii, live_region, 5 if lite else 6, rnd, tip=True)
    if extra:
        extra(p, lite)
    if leaves:
        for k, (at, along, face, size, region, shape) in enumerate(leaves):
            if lite:
                if k % 6:
                    continue
                size *= 1.8
            leaf(p, at, along, face, size, region, shape)
    ob = p.finish()
    TREE_PIECES.add(name)
    return ob


def sprays(rnd, branches, pick, per, size, region, shape, droop=0.3):
    """Leaves along the outer part of the chosen branches (pick(branch) -> bool)."""
    out = []
    for br in branches:
        pts, radii, order, dead, snapped = br
        if not pick(br):
            continue
        for _ in range(per):
            t = rnd.uniform(0.7, 1.0)
            f = t * (len(pts) - 1)
            i = min(len(pts) - 2, int(f))
            at = pts[i].lerp(pts[i + 1], f - i)
            d = (pts[i + 1] - pts[i]).normalized()
            along = (turn_from(d, math.radians(rnd.uniform(30, 80)), rnd.uniform(0, 6.28)) - UP * droop).normalized()
            face = (UP + Vector((rnd.gauss(0, 0.5), rnd.gauss(0, 0.5), 0))).normalized()
            out.append((at + along * 0.05, along, face, size * rnd.uniform(0.8, 1.2), region, shape))
    return out


# per order: segs, crook, rise (toward the sky), taper, kids it carries (from `from` along it), and its own
# angle off its parent, length (main limbs: studs; the rest: a share of the parent) and radius (a share of
# the parent's where it leaves), the chance it has snapped off and the chance it is dead
OAK_SPEC = [
    {},
    {"segs": 6, "crook": 0.1, "rise": 0.02, "taper": 0.3, "fork": (2, 3), "lat": 1, "angle": (48, 75),
     "len": (6.0, 8.0), "rad": (0.6, 0.72), "broken": 0.12, "dead": 0.35},
    {"segs": 4, "crook": 0.15, "rise": 0.03, "taper": 0.3, "fork": 2, "lat": 1, "angle": (20, 40),
     "len": (0.65, 0.85), "rad": (0.68, 0.8), "broken": 0.18, "dead": 0.15},
    {"segs": 3, "crook": 0.2, "rise": 0.05, "taper": 0.35, "fork": 2, "lat": 1, "angle": (25, 45),
     "len": (0.6, 0.8), "rad": (0.65, 0.78), "broken": 0.12},
    {"segs": 2, "crook": 0.25, "rise": 0.08, "taper": 0.8, "fork": 0, "angle": (25, 50), "len": (0.7, 1.0),
     "rad": (0.4, 0.55)},
]


def oak(name_q, name_l, seed, trunk_h=11.0, R=1.0, lean=(0.05, -0.03), limbs=4, stag=False, spec=OAK_SPEC):
    branches, roots, rnd = tree_skeleton(seed, trunk_h, R, lean, limbs, spec)
    leaves = None
    if stag:
        # stag-headed: the high crown dead and silver, the lower limbs and the trunk carrying leaves still
        top = max(max(v.z for v in pts) for pts, *_ in branches)
        marked = []
        for pts, radii, order, dead, snapped in branches:
            high = max(v.z for v in pts) > top - 6.5 and order >= 1
            marked.append((pts, radii, order, high or dead, snapped))
        branches = marked
        leaves = sprays(rnd, branches, lambda b: b[2] == 4 and not b[3] and rnd.random() < 0.2, 6, 0.6,
                        "t_oakleaf", "oak")
        # epicormic shoots: leafy tufts sprouting straight from the trunk and the limbs' bases
        for _ in range(6):
            z = rnd.uniform(3.0, trunk_h * 0.9)
            az = rnd.uniform(0, 6.28)
            o = Vector((math.cos(az), math.sin(az), 0))
            at = Vector((0, 0, z)) + o * R * 0.95
            for _ in range(6):
                along = (o + UP * rnd.uniform(-0.2, 0.6) + Vector((rnd.gauss(0, 0.4), rnd.gauss(0, 0.4), 0))).normalized()
                leaves.append((at + along * rnd.uniform(0.1, 0.6), along, o, rnd.uniform(0.45, 0.65), "t_oakleaf", "oak"))
    q = build_tree(name_q, seed, branches, roots, lite=False, leaves=leaves)
    l = build_tree(name_l, seed, branches, roots, lite=True, leaves=leaves)
    for n in (name_q, name_l):
        TREE_INFO[n] = {"drawn": [2 * R, trunk_h, 2 * R], "atlas": "Trees"}
    TREE_INFO[name_q]["detail"] = True
    TREE_INFO[name_q]["perch"] = perches(branches)
    TREE_INFO[name_l]["fallback"] = True
    return q, l


POPLAR_SPEC = [
    {},
    {"segs": 6, "crook": 0.04, "rise": 0.3, "taper": 0.85, "fork": 0, "lat": 12, "lat_angle": (22, 40), "lat_at": (0.1, 0.95), "angle": (0, 4),
     "len": (19.0, 19.0), "rad": (0.85, 0.92)},
    {"segs": 3, "crook": 0.12, "rise": 0.12, "taper": 0.5, "fork": 2, "lat": 0, "angle": (26, 44),
     "len": (0.26, 0.42), "rad": (0.3, 0.42), "broken": 0.3, "dead": 0.3},
    {"segs": 1, "crook": 0.2, "rise": 0.3, "taper": 0.8, "fork": 0, "angle": (15, 35), "len": (0.45, 0.6),
     "rad": (0.55, 0.7)},
]


def poplar(name_q, name_l, seed, trunk_h=9.0, R=0.8):
    """A dead Lombardy poplar: the leader carries on far above the trunk, upswept limbs all the way up,
    the top snapped off."""
    branches, roots, rnd = tree_skeleton(seed, trunk_h, R, (0.02, 0.03), 1, POPLAR_SPEC)
    fixed = []
    for k, (pts, radii, order, dead, snapped) in enumerate(branches):
        if order == 1 and k == 1:  # the leader: straight on up, snapped at the top
            snapped = True
        fixed.append((pts, radii, order, dead or order >= 2, snapped))
    q = build_tree(name_q, seed, fixed, roots, lite=False, live_region="t_bark")
    l = build_tree(name_l, seed, fixed, roots, lite=True, live_region="t_bark")
    for n in (name_q, name_l):
        TREE_INFO[n] = {"drawn": [2 * R, trunk_h, 2 * R], "atlas": "Trees"}
    TREE_INFO[name_q]["detail"] = True
    TREE_INFO[name_q]["perch"] = perches(fixed)
    TREE_INFO[name_l]["fallback"] = True
    return q, l


def sapling(name, seed, height, R, shoots, leaves_n, shape, top_dead):
    """A self-seeded sapling come up through the yard: a thin whip, a few side shoots, its last leaves."""
    rnd = random.Random(seed)
    p = Piece(name)
    d = Vector((rnd.gauss(0, 0.08), rnd.gauss(0, 0.08), 1)).normalized()
    pts, radii = [Vector((0, 0, -0.2))], [R * 1.2]
    for k in range(5):
        d = bend(rnd, d, 0.07, 0.08)
        pts.append(pts[-1] + d * height / 5)
        radii.append(R * (1 - (k + 1) / 5 * 0.8))
    tube(p, pts, radii, "t_stem", 4, rnd, tip=True)
    tips = [(pts[-1], d, not top_dead)]
    for c in range(shoots):
        t = rnd.uniform(0.35, 0.9)
        f = t * 5
        i = min(4, int(f))
        at = pts[i].lerp(pts[i + 1], f - i)
        sd = turn_from((pts[i + 1] - pts[i]).normalized(), math.radians(rnd.uniform(30, 55)), rnd.uniform(0, 6.28))
        ln = height * rnd.uniform(0.18, 0.32)
        sp = [at, at + sd * ln * 0.5, at + bend(rnd, sd, 0.15, 0.2) * ln]
        tube(p, sp, [R * 0.35, R * 0.25, R * 0.1], "t_stem", 3, rnd, tip=True)
        tips.append((sp[-1], sd, True))
    k = 0
    while k < leaves_n:
        for at, sd, live in tips:
            if k >= leaves_n:
                break
            if not live:
                continue
            for side in (-1, 1):  # opposite pairs, as sycamore and ash carry them
                n = perp(sd) * side
                along = (n * 0.8 + UP * 0.3 - sd * 0.1 + Vector((rnd.gauss(0, 0.2), rnd.gauss(0, 0.2), 0))).normalized()
                base = at - sd * rnd.uniform(0, 0.8)
                leaf(p, base + along * 0.15, along, (UP + n * 0.3).normalized(), rnd.uniform(0.6, 0.95), "t_leaf", shape)
                k += 1
    ob = p.finish()
    TREE_PIECES.add(name)
    TREE_INFO[name] = {"drawn": [1, 1, 1], "atlas": "Trees", "detail": True}
    return ob


def mass(p, centre, half, cuts, region, seed, e=4.0, amp=0.55, ragged=0.8, taper=0.25):
    """A leaf mass: a subdivided cube pulled onto a rounded box (a superellipsoid of exponent e: higher is
    squarer), narrowed toward the top, then pushed in and out by smooth noise with a ragged crown. One
    irregular mass, never a ball or a crisp box. The underside goes dark."""
    from mathutils import noise
    bm = p.bm
    made = bmesh.ops.create_cube(bm, size=2.0)
    bmesh.ops.subdivide_edges(bm, edges=list({ed for v in made["verts"] for ed in v.link_edges}), cuts=cuts,
                              use_grid_fill=True)
    cx, cy, cz = centre
    hx, hy, hz = half
    off = Vector((seed * 1.37, seed * 0.71, seed * 0.29))
    for v in [v for v in bm.verts if v.tag is False and max(abs(v.co.x), abs(v.co.y), abs(v.co.z)) > 0.999]:
        q = v.co.copy()
        ln = (abs(q.x) ** e + abs(q.y) ** e + abs(q.z) ** e) ** (1 / e)
        q /= ln
        narrow = 1 - taper * max(0.0, q.z)
        pos = Vector((cx + q.x * hx, cy + q.y * hy * narrow, cz + q.z * hz))
        out = Vector((q.x * hy / hx, q.y, q.z * 0.6)).normalized()
        w = pos * 0.28 + off
        n = noise.noise(w) * 0.7 + noise.noise(w * 2.6) * 0.3
        pos += out * max(-0.2, amp * (n + 0.35))
        if q.z > 0.5:
            pos.z += ragged * max(0.0, noise.noise(w * 1.9 + Vector((4, 4, 4))) + 0.3) * (q.z - 0.5) * 2
        v.co = pos
        v.tag = True
    bm.normal_update()
    surface = []
    for f in bm.faces:
        if all(v.tag for v in f.verts) and not f.tag:
            f.tag = True
            p._map_face(f, "t_dark" if f.normal.z < -0.8 else region, PX * 0.6)
            if f.normal.z > -0.4:
                surface.append(([v.co.copy() for v in f.verts], f.normal.copy()))
    return surface


def hedge(name_q, name_l, seed, length=12.0, depth=3.2, base=0.8, height=6.6):
    """An overgrown hawthorn hedge, long uncut: a row of leaning grey stems at the foot, the mass above,
    shoots standing up out of its top and loose leaves off its sides."""
    out = {}
    for lite in (False, True):
        rnd = random.Random(seed)
        p = Piece(name_l if lite else name_q)
        half = length / 2
        surface = mass(p, (0, 0, 3.55), (half, depth / 2, 3.15), 3 if lite else 7, "t_dark", seed, amp=0.9,
                       ragged=1.2)
        cards(p, rnd, surface, 90 if lite else 620, 2.0 if lite else 1.1, "t_hedge")
        stems = 6 if lite else 11
        for k in range(stems):
            x = -half + (k + rnd.uniform(0.2, 0.8)) * length / stems
            y = rnd.uniform(-0.7, 0.7)
            d = Vector((rnd.gauss(0, 0.3), rnd.gauss(0, 0.25), 1)).normalized()
            pts = [Vector((x, y, -0.2))]
            for _ in range(4):
                d = bend(rnd, d, 0.18, 0.03)
                pts.append(pts[-1] + d * 0.95)
            r = rnd.uniform(0.12, 0.24)
            tube(p, pts, [r * 1.25, r, r * 0.9, r * 0.8, r * 0.7], "t_stem", 4 if lite else 5, rnd, cap="t_dark")
            if not lite and rnd.random() < 0.5:  # a fork off the stem into the mass
                sd = turn_from(d, math.radians(rnd.uniform(25, 45)), rnd.uniform(0, 6.28))
                tube(p, [pts[2], pts[2] + sd * 1.6], [r * 0.6, r * 0.35], "t_stem", 4, rnd, cap="t_dark")
        if not lite:
            for _ in range(34):  # shoots out of the top, the hedge's ragged outline
                at = Vector((rnd.uniform(-half + 0.3, half - 0.3), rnd.uniform(-depth / 3, depth / 3), height - 0.2))
                d = Vector((rnd.gauss(0, 0.35), rnd.gauss(0, 0.35), 1)).normalized()
                ln = rnd.uniform(0.8, 2.4)
                sp = [at, at + d * ln * 0.5, at + bend(rnd, d, 0.2, 0.1) * ln]
                tube(p, sp, [0.06, 0.045, 0.02], "t_twig", 3, rnd, tip=True)
                for _ in range(2):
                    along = (d + Vector((rnd.gauss(0, 0.6), rnd.gauss(0, 0.6), 0))).normalized()
                    leaf(p, sp[rnd.randint(1, 2)], along, perp(along), rnd.uniform(0.3, 0.45), "t_leaf", "small")
            for _ in range(14):  # shoots out of the sides
                sgn = rnd.choice((-1, 1))
                at = Vector((rnd.uniform(-half, half), sgn * depth / 2, rnd.uniform(base + 0.6, height - 0.6)))
                d = Vector((rnd.gauss(0, 0.3), sgn, rnd.uniform(0.1, 0.6))).normalized()
                ln = rnd.uniform(0.6, 1.4)
                tube(p, [at - d * 0.3, at + d * ln], [0.05, 0.02], "t_twig", 3, rnd, tip=True)
        out[lite] = p.finish()
        TREE_PIECES.add(p.name)
    # Hollow sight stops at this box (Builders/VillageDress): the core of the mass, 1.6 to 5.8 up
    box = [[0, 3.7, 0, length - 1.6, 4.2, 2.0]]
    TREE_INFO[name_q] = {"drawn": [length, 1, depth], "atlas": "Trees", "detail": True, "cover": box}
    TREE_INFO[name_l] = {"drawn": [length, 1, depth], "atlas": "Trees", "fallback": True}
    return out[False], out[True]


def thicket(name_q, name_l, seed, a=4.2, b=3.2, height=7.0, n_cards=(380, 70), n_canes=(22, 10)):
    """A bramble thicket over an old garden: a mound with a flat-ish top, arching purple canes that root
    again beyond it, leaves along them, and two dead elder stems standing out of it."""
    from mathutils import noise
    out = {}
    for lite in (False, True):
        rnd = random.Random(seed)
        p = Piece(name_l if lite else name_q)
        bm = p.bm
        surface = mass(p, (0, 0, 3.1), (a, b, 3.4), 3 if lite else 7, "t_dark", seed, e=2.6, amp=1.0,
                       ragged=1.0, taper=0.15)
        cards(p, rnd, surface, n_cards[1] if lite else n_cards[0], 2.4 if lite else 1.35, "t_bramble")
        canes = n_canes[1] if lite else n_canes[0]
        tops = [sv for sv in surface if sv[1].z > 0.2]
        for _ in range(canes):
            start, nrm = on_face(rnd, tops[rnd.randrange(len(tops))])
            o = Vector((start.x, start.y, 0))
            o = o.normalized() if o.length > 0.3 else Vector((math.cos(rnd.uniform(0, 6.28)), math.sin(rnd.uniform(0, 6.28)), 0))
            o = (o + Vector((rnd.gauss(0, 0.3), rnd.gauss(0, 0.3), 0))).normalized()
            end = Vector((o.x * (a + rnd.uniform(1.0, 3.0)), o.y * (b + rnd.uniform(1.0, 3.0)), -0.1))
            peak = start.lerp(end, 0.3) + UP * rnd.uniform(1.4, 2.6)
            start = start - nrm * 0.3
            n = 3 if lite else 7
            pts = []
            for k in range(n):  # a quadratic arch: up off the mass, over and down to root again beyond it
                t = k / (n - 1)
                pts.append(start * (1 - t) ** 2 + peak * 2 * t * (1 - t) + end * t * t)
            r = rnd.uniform(0.1, 0.15)
            tube(p, pts, [r * (1 - 0.6 * k / (n - 1)) for k in range(n)], "t_cane", 3 if lite else 4, rnd, tip=True)
            if not lite:
                for k in range(1, n - 1, 2):
                    d = (pts[k + 1] - pts[k - 1]).normalized()
                    for side in (-1, 1):
                        along = (perp(d) * side + UP * 0.3).normalized()
                        leaf(p, pts[k], along, (UP + along * 0.2).normalized(), rnd.uniform(0.5, 0.7), "t_bleaf", "oval")
        for _ in range(2):  # dead elder stems
            at = Vector((rnd.uniform(-a, a) * 0.4, rnd.uniform(-b, b) * 0.4, 0))
            d = Vector((rnd.gauss(0, 0.15), rnd.gauss(0, 0.15), 1)).normalized()
            sp = [at, at + d * (height + 1.2), at + bend(rnd, d, 0.2, 0.0) * (height + 2.4)]
            tube(p, sp, [0.16, 0.1, 0.04], "t_twig", 3 if lite else 5, rnd, tip=True)
            if not lite:
                for _ in range(3):
                    sd = turn_from(d, math.radians(rnd.uniform(25, 50)), rnd.uniform(0, 6.28))
                    b0 = sp[1]
                    tube(p, [b0, b0 + sd * rnd.uniform(0.8, 1.6)], [0.05, 0.02], "t_twig", 3, rnd, tip=True)
        out[lite] = p.finish()
        TREE_PIECES.add(p.name)
    # Hollow sight stops at this box, inside the mound up to 5.6 (a standing player is hidden behind it)
    box = [[0, 2.85, 0, 5.2, 5.1, 4.0]]
    if name_q != "Thicket":  # a smaller clump: the same box in proportion
        box = [[0, round(height * 0.41, 2), 0, round(a * 1.24, 2), round(height * 0.73, 2), round(b * 1.25, 2)]]
    TREE_INFO[name_q] = {"drawn": [1, 1, 1], "atlas": "Trees", "detail": True, "cover": box}
    TREE_INFO[name_l] = {"drawn": [1, 1, 1], "atlas": "Trees", "fallback": True}
    return out[False], out[True]


def bracket(p, at, out, r, lite):
    """A bracket fungus: a half-round shelf standing out of the trunk, its top ringed tan, its lip
    drooping a little."""
    out = Vector((out.x, out.y, 0)).normalized()
    side = UP.cross(out).normalized()
    n = 4 if lite else 7
    top, bot = [at + UP * 0.05], [at - UP * 0.12]
    for k in range(n + 1):
        a = -math.pi / 2 + math.pi * k / n
        rim = at + (out * math.cos(a) + side * math.sin(a)) * r
        top.append(rim - UP * 0.06 * math.cos(a))
        bot.append(rim - UP * (0.14 + 0.06 * math.cos(a)))
    p.quad(top, "t_wound")
    p.quad(list(reversed(bot)), "t_dead")
    for k in range(1, n + 1):
        p.quad([top[k], bot[k], bot[k + 1], top[k + 1]], "t_wound")


def tufts(rnd, branches, pick, per, size):
    """A dying pine's last needles: tufts at the ends of the chosen twigs (cards both sides)."""
    out = []
    for pts, radii, order, dead, snapped in branches:
        if not pick(pts, order, dead):
            continue
        for _ in range(per):
            at = pts[-1].lerp(pts[-2], rnd.uniform(0, 0.6))
            face = (UP + Vector((rnd.gauss(0, 0.5), rnd.gauss(0, 0.5), 0))).normalized()
            along = (Matrix.Rotation(rnd.uniform(0, 6.28), 3, face) @ perp(face)).normalized()
            out.append((at - along * size * 0.5, along, face, size * rnd.uniform(0.8, 1.2), "t_needle", "palm"))
    return out


PINE_SPEC = [
    {},
    {"segs": 7, "crook": 0.04, "rise": 0.12, "taper": 0.8, "fork": 0, "lat": 14, "lat_angle": (62, 100),
     "lat_at": (0.12, 0.95), "angle": (0, 3), "len": (17.0, 17.0), "rad": (0.85, 0.9)},
    {"segs": 4, "crook": 0.2, "rise": 0.02, "taper": 0.55, "fork": 2, "lat": 1, "angle": (22, 42),
     "len": (0.42, 0.62), "rad": (0.5, 0.65), "broken": 0.3, "dead": 0.5},
    {"segs": 2, "crook": 0.3, "rise": 0.04, "taper": 0.8, "fork": 0, "angle": (25, 50), "len": (0.5, 0.75),
     "rad": (0.5, 0.65)},
]


def pine(name_q, name_l, seed, dying, trunk_h=10.5, R=0.8):
    """A Scots pine, dead or dying: a tall straight stem, grey plated bark low and orange flaking bark
    above, short crooked branches mostly in its upper half, many of the lower ones snapped to stubs.
    Dead: its top snapped off, every branch silver. Dying: its last needles in tufts up top."""
    branches, roots, rnd = tree_skeleton(seed, trunk_h, R, (0.03, -0.02), 1, PINE_SPEC)
    fixed = []
    top = max(max(v.z for v in pts) for pts, *_ in branches)
    for k, (pts, radii, order, dead, snapped) in enumerate(branches):
        if order == 1 and k == 1:
            snapped = True if not dying else snapped
        # no living branch low down: a pine shades out its own lower crown
        low = order >= 2 and pts[0].z < top * 0.5
        fixed.append((pts, radii, order, dead or low or (not dying and order >= 2), snapped))
    leaves = None
    if dying:
        leaves = tufts(rnd, fixed, lambda pts, order, dead: order == 3 and not dead and pts[-1].z > top * 0.6, 2, 1.1)
    out = []
    for n, lite in ((name_q, False), (name_l, True)):
        out.append(build_tree(n, seed, fixed, roots, lite=lite, leaves=leaves, live_region="t_bark", limb_region="t_pine"))
        TREE_INFO[n] = {"drawn": [2 * R, trunk_h, 2 * R], "atlas": "Trees"}
    TREE_INFO[name_q]["detail"] = True
    TREE_INFO[name_l]["fallback"] = True
    TREE_INFO[name_q]["perch"] = perches(fixed)
    return out[0], out[1]


BIRCH_SPEC = [
    {},
    {"segs": 4, "crook": 0.06, "rise": 0.1, "taper": 0.4, "fork": 0, "lat": 5, "lat_angle": (32, 58),
     "lat_at": (0.0, 0.85), "angle": (0, 4), "len": (6.0, 6.0), "rad": (0.8, 0.85)},
    {"segs": 3, "crook": 0.15, "rise": 0.12, "taper": 0.6, "fork": 2, "lat": 0, "angle": (20, 40),
     "len": (0.9, 1.3), "rad": (0.55, 0.7), "broken": 0.3, "dead": 0.3},
    {"segs": 2, "crook": 0.25, "rise": 0.1, "taper": 0.8, "fork": 0, "angle": (20, 45), "len": (0.5, 0.7),
     "rad": (0.45, 0.6)},
]


def birch(name_q, name_l, seed, trunk_h=13.0, R=0.45):
    """A dead silver birch: a slim pale stem snapped off near its top, a few thin upswept branches left,
    bracket fungi stepping up the trunk."""
    branches, roots, rnd = tree_skeleton(seed, trunk_h, R, (0.04, 0.02), 1, BIRCH_SPEC)
    fixed = []
    for k, (pts, radii, order, dead, snapped) in enumerate(branches):
        fixed.append((pts, radii, order, dead, True if (order == 1 and k == 1) else snapped))
    shelves = [(rnd.uniform(2.5, trunk_h * 0.8), rnd.uniform(0, 6.28), rnd.uniform(0.55, 0.85)) for _ in range(4)]

    def fungi(p, lite):
        for z, az, r in shelves:
            o = Vector((math.cos(az), math.sin(az), 0))
            bracket(p, Vector((0, 0, z)) + o * R * 0.9, o, r, lite)

    out = []
    for n, lite in ((name_q, False), (name_l, True)):
        out.append(build_tree(n, seed, fixed, roots, lite=lite, live_region="t_birch", extra=fungi))
        TREE_INFO[n] = {"drawn": [2 * R, trunk_h, 2 * R], "atlas": "Trees"}
    TREE_INFO[name_q]["detail"] = True
    TREE_INFO[name_l]["fallback"] = True
    TREE_INFO[name_q]["perch"] = perches(fixed)
    return out[0], out[1]


SNAG_SPEC = [
    {},
    {"segs": 4, "crook": 0.2, "rise": 0.05, "taper": 0.45, "fork": 2, "lat": 0, "angle": (35, 70),
     "len": (3.5, 6.5), "rad": (0.4, 0.55), "broken": 0.45, "dead": 1.0},
    {"segs": 3, "crook": 0.25, "rise": 0.05, "taper": 0.7, "fork": 0, "angle": (25, 50), "len": (0.5, 0.75),
     "rad": (0.5, 0.65), "broken": 0.3},
]


def snag(name_q, name_l, seed, trunk_h=20.0, R=0.85):
    """A dead tree standing on as a snag: a tall stem gone silver, its top broken off, a few crooked
    limbs and stubs high up, bracket fungi low on the trunk."""
    branches, roots, rnd = tree_skeleton(seed, trunk_h, R, (0.06, -0.04), 3, SNAG_SPEC)
    shelves = [(rnd.uniform(1.5, 6.0), rnd.uniform(0, 6.28), rnd.uniform(0.6, 0.95)) for _ in range(3)]

    def fungi(p, lite):
        for z, az, r in shelves:
            o = Vector((math.cos(az), math.sin(az), 0))
            bracket(p, Vector((0, 0, z)) + o * R * 0.95, o, r, lite)

    out = []
    for n, lite in ((name_q, False), (name_l, True)):
        out.append(build_tree(n, seed, branches, roots, lite=lite, live_region="t_dead", extra=fungi))
        TREE_INFO[n] = {"drawn": [2 * R, trunk_h, 2 * R], "atlas": "Trees"}
    TREE_INFO[name_q]["detail"] = True
    TREE_INFO[name_l]["fallback"] = True
    TREE_INFO[name_q]["perch"] = perches(branches)
    return out[0], out[1]


pieces["OakDeadA"], pieces["OakDeadALite"] = oak("OakDeadA", "OakDeadALite", 4101)
pieces["OakDeadB"], pieces["OakDeadBLite"] = oak("OakDeadB", "OakDeadBLite", 4207, trunk_h=12.0, lean=(0.12, 0.04), limbs=3)
pieces["OakStag"], pieces["OakStagLite"] = oak("OakStag", "OakStagLite", 4309, trunk_h=10.5, limbs=5, stag=True)
pieces["PoplarDead"], pieces["PoplarDeadLite"] = poplar("PoplarDead", "PoplarDeadLite", 4411)
pieces["SaplingA"] = sapling("SaplingA", 4513, 6.0, 0.13, 3, 16, "palm", False)
pieces["SaplingB"] = sapling("SaplingB", 4617, 8.5, 0.15, 4, 8, "oval", True)
pieces["Hedge"], pieces["HedgeLite"] = hedge("Hedge", "HedgeLite", 4719)
pieces["Thicket"], pieces["ThicketLite"] = thicket("Thicket", "ThicketLite", 4821)
# the other stop types (step 5): dead and dying pines, dead birches, snags, clay pantile roofs
pieces["PineDead"], pieces["PineDeadLite"] = pine("PineDead", "PineDeadLite", 4923, dying=False)
pieces["PineDying"], pieces["PineDyingLite"] = pine("PineDying", "PineDyingLite", 5027, dying=True)
pieces["BirchDead"], pieces["BirchDeadLite"] = birch("BirchDead", "BirchDeadLite", 5131)
pieces["Snag"], pieces["SnagLite"] = snag("Snag", "SnagLite", 5233)
P_CLAY = 0.7  # rise over run: a 35 degree pantile roof (Config/VillageKit.Pitch)
pieces["RoofClay"] = roof("RoofClay", iron=False, RR=RD * P_CLAY, region="t_clay")
TREE_PIECES.add("RoofClay")
TREE_INFO["RoofClay"] = {"atlas": "Trees"}
pieces["BargeClay"] = barge("BargeClay", RD * P_CLAY, fancy=False)

# ---------------------------------------------------------------- architecture and landmarks (step 6)
# The owner's note (11-17): deeper, more mature architecture, only where it lifts the look and the mood.
# From the references (a stone bank front, two chapels, a village shop gone empty, two derelict signal
# boxes, a boiler house and its stack, a stone smithy): what makes a building read as an architect's work
# is depth and proportion in a few places, not detail everywhere. A plinth the walls stand on, a moulded
# cornice that throws a shadow under the eaves, a parapet that hides a flat roof, windows set deep in
# dressed surrounds with a hood over them, quoins cut with chamfered joints, a door case with pilasters and
# a hood on consoles. The landmarks get pieces of their own: lancets, buttresses and a bellcote for the
# chapel, a shop front, a signal cabin's glazed operating floor, timber shed doors hanging open, a boiler
# stack. Everything is drawn in the wall's frame (wall face y = 0, outward +y, x along the wall, z up).


def _dedupe(pts, eps=1e-6):
    out = []
    for c in pts:
        if not any(math.dist(c, o) < eps for o in out):
            out.append(c)
    return out


def merge(p, sub, m=None):
    """Copies a helper piece's faces into p through the matrix m (its winding turned when m mirrors)."""
    m = m or Matrix.Identity(4)
    flip = m.to_3x3().determinant() < 0
    for f in list(sub.bm.faces):
        loops = list(f.loops)
        if flip:
            loops.reverse()
        nf = p.bm.faces.new([p.bm.verts.new(m @ l.vert.co) for l in loops])
        for l, src in zip(nf.loops, loops):
            l[p.uv].uv = src[sub.uv].uv.copy()
    sub.bm.free()
    p.bm.normal_update()


def mat(rows, t=(0, 0, 0)):
    m = Matrix(((*rows[0], t[0]), (*rows[1], t[1]), (*rows[2], t[2]), (0, 0, 0, 1)))
    return m


SWAP_XY = mat(((0, 1, 0), (1, 0, 0), (0, 0, 1)))  # into the other wall's frame at a corner (a mirror)


def extrude(p, prof, x0, x1, region, caps=(True, True), blocks=None, density=PX, back=False):
    """A moulding: the profile [(y, z), ...] (from its foot on the wall out and up to its top) run along x
    from x0 to x1. blocks=(a, b): cut into stones a to b long, each face mapped on its own, so the joints
    show. caps: close the ends with the profile. back: close the wall side too."""
    bm = p.bm
    prof = [prof[0]] + [b for a, b in zip(prof, prof[1:]) if math.dist(a, b) > 1e-6]
    xs = [x0]
    if blocks:
        x = x0
        while x1 - x > blocks[1] * 1.3:
            x += random.uniform(*blocks)
            xs.append(x)
    xs.append(x1)
    ring = prof + ([prof[0]] if back else [])
    for xa, xb in zip(xs, xs[1:]):
        for (ya, za), (yb, zb) in zip(ring, ring[1:]):
            f = bm.faces.new([bm.verts.new(c) for c in ((xa, ya, za), (xa, yb, zb), (xb, yb, zb), (xb, ya, za))])
            f.normal_update()
            p._map_face(f, region, density)
    for x, on in ((x0, caps[0]), (x1, caps[1])):
        if on and len(prof) >= 3:
            pts = [(x, y, z) for (y, z) in prof]
            if x == x0:
                pts.reverse()
            f = bm.faces.new([bm.verts.new(c) for c in pts])
            f.normal_update()
            p._map_face(f, region, density)


def mitre(p, prof, region, density=PX):
    """An outside corner of a moulding, in the quoin's frame (Builders/VillageDress): one wall runs off
    toward -x with its face at y = 0, the other toward -y with its face at x = 0. The profile turns the
    corner on a mitre, so the runs either side meet it without an end showing."""
    bm = p.bm
    for (ya, za), (yb, zb) in zip(prof, prof[1:]):
        a = [(0.0, ya, za), (0.0, yb, zb), (yb, yb, zb), (ya, ya, za)]
        b = [(c[1], c[0], c[2]) for c in reversed(a)]
        for q in (a, b):
            q = _dedupe(q)
            if len(q) >= 3:
                f = bm.faces.new([bm.verts.new(c) for c in q])
                f.normal_update()
                p._map_face(f, region, density)


def cbox(p, x0, x1, z0, z1, d, ch, region, y0=0.0, density=PX):
    """A block on the wall face with its front edges chamfered back (a V-jointed, rusticated stone)."""
    bm = p.bm
    yf = y0 + d
    vb = [bm.verts.new(c) for c in ((x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1))]
    vf = [bm.verts.new(c) for c in ((x0 + ch, yf, z0 + ch), (x1 - ch, yf, z0 + ch), (x1 - ch, yf, z1 - ch), (x0 + ch, yf, z1 - ch))]
    faces = [bm.faces.new(vf)]
    for i in range(4):
        j = (i + 1) % 4
        faces.append(bm.faces.new([vb[i], vb[j], vf[j], vf[i]]))
    for f in faces:
        f.normal_update()
        p._map_face(f, region, density)


def poly(p, pts, region, toward=(0, 1, 0), density=PX):
    """One flat face from its corner points, turned to face `toward` (the wall's outward by default)."""
    n = [0.0, 0.0, 0.0]
    for a, b in zip(pts, pts[1:] + pts[:1]):
        n[0] += (a[1] - b[1]) * (a[2] + b[2])
        n[1] += (a[2] - b[2]) * (a[0] + b[0])
        n[2] += (a[0] - b[0]) * (a[1] + b[1])
    if n[0] * toward[0] + n[1] * toward[1] + n[2] * toward[2] < 0:
        pts = list(reversed(pts))
    f = p.bm.faces.new([p.bm.verts.new(c) for c in pts])
    f.normal_update()
    p._map_face(f, region, density)
    return f


def door_step(p, hw):
    """The worn stone step at a door's threshold (as DoorCase's): a hollow in the middle, a corner gone."""
    bm = p.bm
    xs = [-hw - 0.6, -hw * 0.4, 0.0, hw * 0.33, hw + 0.4]
    dip = [0.0, -0.08, -0.12, -0.07, 0.0]
    front = 1.4
    top = []
    for x, d in zip(xs, dip):
        top.append((bm.verts.new((x, 0.0, 0.45 + d * 0.4)), bm.verts.new((x, front, 0.45 + d))))
    fr = [bm.verts.new((x, front, 0.0)) for x in xs]
    quads = []
    for i in range(len(xs) - 1):
        quads.append([top[i][0], top[i][1], top[i + 1][1], top[i + 1][0]])
        quads.append([fr[i], fr[i + 1], top[i + 1][1], top[i][1]])
    for k in (0, -1):
        a = bm.verts.new((xs[k], 0.0, 0.0))
        quads.append([a, fr[k], top[k][1], top[k][0]] if k == 0 else [fr[k], a, top[k][0], top[k][1]])
    for q in quads:
        f = bm.faces.new(q)
        f.normal_update()
        p._map_face(f, "stone", PX)


def away(a, b, centre, sign=1):
    """The direction from an arch's centre (x, z) to the middle of an edge a-b, or toward it (sign -1)."""
    mx, mz = (a[0] + b[0]) / 2 - centre[0], (a[1] + b[1]) / 2 - centre[1]
    return (sign * mx, 0.0, sign * mz)


def arch_edges(p, pts, y0, y1, region, centre, sign):
    """The faces along an arch's edge from y0 to y1, facing away from its centre (sign 1) or toward it."""
    for a, b in zip(pts, pts[1:]):
        poly(p, [(a[0], y0, a[1]), (b[0], y0, b[1]), (b[0], y1, b[1]), (a[0], y1, a[1])], region, away(a, b, centre, sign))


def arch_pts(hw, spring, R, n):
    """A two-centred pointed arch over a span of 2 hw springing at z = spring: n points up each side, from
    the left springer over the apex to the right one. R: the radius (R = 2 hw is equilateral)."""
    cx = R - hw  # each side's centre sits at -(cx) and +(cx) from the middle, on the springing line
    top = math.acos(cx / R)  # where the two arcs meet over the middle
    left = [(cx - R * math.cos(t), spring + R * math.sin(t)) for t in (top * i / n for i in range(n + 1))]
    right = [(-x, z) for (x, z) in reversed(left[:-1])]
    return left + right


# The cornice, anchored 0.85 below the wall's top (BuildingBuilder's ceiling slab, 0.5 proud of the wall,
# sits inside it): an architrave fascia, a plain frieze, an ovolo bed mould, a row of dentils, the corona
# with a drip under its soffit, a cyma and a weathered top falling back to the wall. 1.36 out, so it stays
# under a pitched roof's eaves (1.2 out, a stud above the wall's top).
CORNICE = [
    (0.0, 0.0), (0.18, 0.0), (0.18, 0.28), (0.12, 0.34), (0.12, 0.9),
    (0.2, 0.92), (0.28, 0.98), (0.33, 1.06), (0.35, 1.14), (0.35, 1.38),
    (0.62, 1.38), (1.12, 1.42), (1.14, 1.36), (1.2, 1.36), (1.2, 1.68),
    (1.27, 1.72), (1.33, 1.8), (1.36, 1.88), (1.36, 1.93), (0.0, 2.12),
]
CORNICE_LITE = [(0.0, 0.0), (0.16, 0.0), (0.16, 0.9), (0.35, 1.12), (1.2, 1.38), (1.2, 1.75), (1.36, 1.93), (0.0, 2.12)]
CL = 24.0  # a cornice run is drawn 24 long (VillageDress cuts each wall into runs of about that)


def cornice(name, lite):
    p = Piece(name)
    if lite:
        extrude(p, CORNICE_LITE, -CL / 2, CL / 2, "stone", caps=(False, False))
        return p.finish()
    extrude(p, CORNICE, -CL / 2, CL / 2, "stone", caps=(False, False), blocks=(2.2, 3.4))
    # dentils under the corona, two gone and one hanging askew
    x, k = -CL / 2 + 0.2, 0
    while x < CL / 2 - 0.3:
        k += 1
        if k not in (17, 18, 41):
            rot = roty(14) if k == 29 else None
            p.box((x, 0.35, 1.15), (x + 0.22, 0.6, 1.37), "stone", skip=("-y", "+z"), rot=rot, pivot=(x, 0.4, 1.37))
        x += 0.42
    # a length of the corona broken away: a dark scar where the stone has fallen
    p.box((5.6, 1.0, 1.4), (6.9, 1.25, 1.95), "dark", skip=("-y",))
    return p.finish()


def cornice_corner(name, lite):
    p = Piece(name)
    mitre(p, CORNICE_LITE if lite else CORNICE, "stone")
    return p.finish()


def plinth(name):
    """12 of the plinth the walls stand on: a stone course 0.42 proud with a chamfered top, a little buried."""
    p = Piece(name)
    extrude(p, [(0.0, -0.3), (0.42, -0.3), (0.42, 1.3), (0.0, 1.62)], -6.0, 6.0, "stone", blocks=(1.7, 2.8))
    return p.finish()


def quoin_rustic(name, height=11.0):
    """Rusticated quoins (stone and rendered walls): long and short blocks a course of 1.0, every face
    chamfered back so the joints read as deep Vs, in the quoin's corner frame."""
    p = Piece(name)
    z, k = 0.0, 0
    while z < height - 0.05:
        h = min(1.0, height - z)
        long_x = k % 2 == 0
        lx = (2.1 if long_x else 1.25) + jitter(0.05)
        ly = (1.25 if long_x else 2.1) + jitter(0.05)
        d = 0.2 + jitter(0.02)
        cbox(p, -lx, d, z + 0.03, z + h - 0.03, d, 0.11, "stone")
        sub = Piece("_q")
        cbox(sub, -ly, 0.0, z + 0.03, z + h - 0.03, d, 0.11, "stone")
        merge(p, sub, SWAP_XY)
        z += h
        k += 1
    return p.finish()


def sash_frame(p, hw):
    """The sash window in its reveal (as Sash): box frame, two sashes of 3 x 2 panes, the lower pushed up."""
    fy0, fy1, t = -0.42, -0.18, 0.32
    p.box((-hw, fy0, 0), (-hw + t, fy1, OH), "paint", skip=("-y",))
    p.box((hw - t, fy0, 0), (hw, fy1, OH), "paint", skip=("-y",))
    p.box((-hw + t, fy0, OH - t), (hw - t, fy1, OH), "paint", skip=("-y",))
    p.box((-hw + t, fy0, 0), (hw - t, fy1, 0.22), "paint", skip=("-y",))
    inner, mid = hw - t, OH / 2
    for lower, z0, z1, y in ((True, 0.57, mid + 0.35, -0.24), (False, mid, OH - t, -0.36)):
        tilt = roty(0.6) if lower else None
        rail = 0.2
        p.box((-inner, y - 0.08, z0), (inner, y + 0.06, z0 + rail), "paint", skip=("-y",), rot=tilt)
        p.box((-inner, y - 0.08, z1 - rail), (inner, y + 0.06, z1), "paint", skip=("-y",), rot=tilt)
        p.box((-inner, y - 0.08, z0), (-inner + 0.16, y + 0.06, z1), "paint", skip=("-y",), rot=tilt)
        p.box((inner - 0.16, y - 0.08, z0), (inner, y + 0.06, z1), "paint", skip=("-y",), rot=tilt)
        for k in (1, 2):
            x = -inner + 2 * inner * k / 3
            p.box((x - 0.04, y - 0.05, z0 + rail), (x + 0.04, y + 0.04, z1 - rail), "paint", skip=("-y",), rot=tilt)
        zc = (z0 + z1) / 2
        p.box((-inner + 0.16, y - 0.05, zc - 0.04), (inner - 0.16, y + 0.04, zc + 0.04), "paint", skip=("-y",), rot=tilt)


ARCHITRAVE = [(0.0, 0.0), (0.1, 0.0), (0.16, 0.07), (0.16, 0.36), (0.21, 0.42), (0.21, 0.5), (0.0, 0.5)]


def sash_dressed(name):
    """A sash set deep in a dressed stone surround (public buildings): stone-lined reveals, a moulded
    architrave with lugs at its head, a frieze and a cornice hood, a sill on two consoles."""
    p = Piece(name)
    hw, a = OW / 2, 0.5
    sash_frame(p, hw)
    for sx in (-1, 1):  # the reveals, lined in stone back to the frame
        p.box((sx * hw - 0.03, -0.42, 0.0), (sx * hw + 0.03, 0.0, OH), "stone", skip=("-y", "+y", "-z", "+z"))
    p.box((-hw, -0.42, OH - 0.03), (hw, 0.0, OH + 0.03), "stone", skip=("-y", "+y", "-x", "+x"))
    # the jambs: the architrave run up each side (drawn along x, stood up: x -> z, its width out from the opening)
    for sx in (-1, 1):
        sub = Piece("_j")
        extrude(sub, ARCHITRAVE, 0.0, OH, "stone", caps=(False, False))
        # (x, y, z) -> (sx * (hw + z), y, x)
        merge(p, sub, mat(((0, 0, sx), (0, 1, 0), (1, 0, 0)), (sx * hw, 0, 0)))
    # the head, its ends standing out past the jambs as lugs and dropping below the head
    prof_h = [(0.0, 0.0), (0.21, 0.0), (0.21, 0.08), (0.16, 0.14), (0.16, 0.43), (0.1, 0.5), (0.0, 0.5)]
    sub = Piece("_h")
    extrude(sub, prof_h, -hw - a - 0.22, hw + a + 0.22, "stone")
    merge(p, sub, mat(((1, 0, 0), (0, 1, 0), (0, 0, 1)), (0, 0, OH)))
    for sx in (-1, 1):
        x0, x1 = sorted((sx * (hw + a), sx * (hw + a + 0.22)))
        p.box((x0, 0.0, OH - 0.45), (x1, 0.21, OH), "stone", skip=("-y", "+z"))
    # the frieze and a cornice hood over it, its top weathered back to the wall
    p.box((-hw - a, 0.0, OH + a), (hw + a, 0.1, OH + a + 0.55), "stone", skip=("-y",))
    sub = Piece("_c")
    extrude(sub, [(0.0, 0.0), (0.18, 0.02), (0.3, 0.1), (0.5, 0.14), (0.54, 0.2), (0.54, 0.34), (0.0, 0.5)],
            -hw - a - 0.4, hw + a + 0.4, "stone")
    merge(p, sub, mat(((1, 0, 0), (0, 1, 0), (0, 0, 1)), (0, 0, OH + a + 0.55)))
    # the sill, deep and sloped, on two consoles; one console's end broken off
    p.box((-hw - 0.55, -0.2, -0.38), (hw + 0.55, 0.5, 0.0), "stone", skip=("-y",), rot=rotx(-4))
    for sx in (-1, 1):
        x = sx * (hw - 0.3)
        hgt = 0.85 if sx < 0 else 0.6
        p.box((x - 0.2, 0.0, -0.38 - hgt), (x + 0.2, 0.4, -0.38), "stone", skip=("-y",), taper=None)
    return p.finish()


def door_grand(name):
    """A door case for the public buildings: pilasters on plinth blocks with fluted shafts and capitals,
    an architrave with a keystone, and the worn step. It stops under BuildingBuilder's name board, which
    reads as the case's frieze (the board's lettering is the building's name for players)."""
    p = Piece(name)
    hw = DW / 2
    door_step(p, hw)
    for sx in (-1, 1):
        x0, x1 = sorted((sx * (hw + 0.1), sx * (hw + 0.85)))
        p.box((x0 - 0.06, 0.0, 0.0), (x1 + 0.06, 0.38, 1.0), "stone", skip=("-y",))
        p.box((x0, 0.0, 1.0), (x1, 0.26, 8.3), "stone", skip=("-y",))
        for k in (0.22, 0.55):
            fx = x0 + (x1 - x0) * k
            p.box((fx, 0.26, 1.4), (fx + 0.07, 0.27, 7.9), "dark", skip=("-y", "-x", "+x", "-z", "+z"))
        p.box((x0 - 0.08, 0.0, 8.3), (x1 + 0.08, 0.36, 8.7), "stone", skip=("-y",))
        p.box((x0 - 0.12, 0.0, 8.7), (x1 + 0.12, 0.42, 8.95), "stone", skip=("-y",))
    p.box((-hw - 0.97, 0.0, 9.0), (hw + 0.97, 0.26, 9.25), "stone", skip=("-y",))
    p.box((-hw - 0.97, 0.0, 9.25), (hw + 0.97, 0.2, 9.55), "stone", skip=("-y",))
    p.box((-0.32, 0.0, 8.7), (0.32, 0.3, 9.55), "stone", skip=("-y",), taper=None)
    return p.finish()


def lancet(name):
    """A chapel lancet (from the references: pointed windows in chamfered stone under a hood mould): the
    lights deep in the reveal below the springing, the head on the wall face, a stone transom at the
    springing hiding the step between them, Y-tracery, leaded diamond quarries with two gone. Drawn over a
    4 x 5 opening; the arch springs inside it (stone spandrels fill the opening's top corners) so the head
    and hood stay under the name board BuildingBuilder hangs over a front door."""
    p = Piece(name)
    hw, R, S = OW / 2, 3.4, 2.9
    head = arch_pts(hw, S, R, 7)
    apex = head[7][1]
    poly(p, [(-hw, -0.32, 0.0), (hw, -0.32, 0.0), (hw, -0.32, S), (-hw, -0.32, S)], "glass")
    for sx in (-1, 1):  # the reveal's sides, stone, chamfered out to the face
        poly(p, [(sx * hw, -0.32, 0.0), (sx * (hw + 0.28), 0.0, 0.0), (sx * (hw + 0.28), 0.0, S), (sx * hw, -0.32, S)], "stone", (-sx, 1, 0))
    poly(p, [(x, 0.03, z) for (x, z) in head], "glass")
    # spandrels: the opening's top corners above the arch, filled in stone (a fan from each corner)
    for sx in (-1, 1):
        side = [pt for pt in head if pt[0] * sx >= -1e-6]
        corner = (sx * hw, 0.08, OH)
        for a, b in zip(side, side[1:]):
            if min(a[1], b[1]) < OH:
                poly(p, [corner, (a[0], 0.08, min(a[1], OH)), (b[0], 0.08, min(b[1], OH))], "stone")
    w = 0.55
    for sx in (-1, 1):
        x0, x1 = sorted((sx * hw, sx * (hw + w)))
        p.box((x0, 0.0, 0.0), (x1, 0.12, S), "stone", skip=("-y",))
    outer = arch_pts(hw + w, S, R + w, 7)
    for (xa, za), (xb, zb), (xc, zc), (xd, zd) in zip(head, head[1:], outer[1:], outer):
        poly(p, [(xa, 0.12, za), (xd, 0.12, zd), (xc, 0.12, zc), (xb, 0.12, zb)], "stone")
    arch_edges(p, outer, 0.0, 0.12, "stone", (0, S), 1)
    hood = arch_pts(hw + w + 0.15, S, R + w + 0.15, 7)
    hood2 = arch_pts(hw + w + 0.4, S, R + w + 0.4, 7)
    for (xa, za), (xb, zb), (xc, zc), (xd, zd) in zip(hood, hood[1:], hood2[1:], hood2):
        poly(p, [(xa, 0.26, za), (xd, 0.18, zd), (xc, 0.18, zc), (xb, 0.26, zb)], "stone")
    arch_edges(p, hood, 0.0, 0.26, "stone", (0, S), -1)
    arch_edges(p, hood2, 0.0, 0.18, "stone", (0, S), 1)
    for sx in (-1, 1):
        x = sx * (hw + w + 0.28)
        p.box((x - 0.22, 0.0, S - 0.55), (x + 0.22, 0.3, S + 0.05), "stone", skip=("-y",), taper=0.8)
    # transom at the springing, mullion below it, Y-tracery in the head
    p.box((-hw, -0.4, S - 0.15), (hw, 0.06, S + 0.13), "stone", skip=("-y",))
    p.box((-0.13, -0.4, 0.0), (0.13, -0.18, S - 0.15), "stone", skip=("-y",))
    for sx in (-1, 1):
        L = math.hypot(hw * 0.72, apex - S - 0.35)
        ang = math.degrees(math.atan2(hw * 0.72, apex - S - 0.35))
        p.box((-0.09, 0.03, S + 0.1), (0.09, 0.15, S + 0.1 + L), "stone", rot=roty(sx * ang), pivot=(0, 0.1, S + 0.1))
    p.box((-0.09, 0.03, S + 0.1), (0.09, 0.15, S + 0.8), "stone")
    # leaded quarries: cames at +-60 degrees across the lower lights, clipped to each light
    top_q = S - 0.2
    for sx in (-1, 1):
        lx0, lx1 = sorted((sx * 0.13, sx * hw))
        for direction in (-1, 1):
            t = math.tan(math.radians(60)) * direction
            k = -8.0
            while k < 9.0:
                pts = []
                for x in (lx0, lx1):
                    z = k + t * (x - lx0)
                    if 0.22 <= z <= top_q:
                        pts.append((x, z))
                for z in (0.22, top_q):
                    x = lx0 + (z - k) / t
                    if lx0 <= x <= lx1:
                        pts.append((x, z))
                if len(pts) >= 2:
                    pts.sort()
                    (xa, za), (xb, zb) = pts[0], pts[-1]
                    L = math.hypot(xb - xa, zb - za)
                    if L > 0.05:
                        nx, nz = -(zb - za) / L * 0.025, (xb - xa) / L * 0.025
                        poly(p, [(xa - nx, -0.3, za - nz), (xb - nx, -0.3, zb - nz), (xb + nx, -0.3, zb + nz), (xa + nx, -0.3, za + nz)], "iron")
                k += 0.95
    for (cx, cz) in ((1.1, 1.3), (1.5, 2.0)):  # two quarries gone
        d = 0.38
        poly(p, [(cx, -0.29, cz - d), (cx + d * 0.6, -0.29, cz), (cx, -0.29, cz + d), (cx - d * 0.6, -0.29, cz)], "dark")
    p.box((-hw - w - 0.1, -0.32, -0.45), (hw + w + 0.1, 0.38, 0.0), "stone", skip=("-y",), rot=rotx(-6))
    return p.finish()


def buttress(name):
    """A chapel buttress, 12 high as drawn (scaled to the wall): a plinth, two stages each set back under a
    sloped weathering, the top dying into the wall; its stones course with the wall's."""
    p = Piece(name)
    prof = [(0.0, -0.2), (1.25, -0.2), (1.25, 1.1), (1.05, 1.35), (1.05, 6.4), (0.7, 7.1), (0.7, 10.6), (0.0, 12.0)]
    extrude(p, prof, -0.8, 0.8, "stone")
    return p.finish()


def bellcote(name):
    """A stone bellcote astride a gable's apex (z = 0 at the apex, the gable wall's face at y = 0): a base
    that sits down over the verges, two piers, a pointed opening with the bell still hanging from an iron
    bar, a coped gable and a small cross."""
    p = Piece(name)
    y0, y1 = -1.0, 0.35
    # base, sunk over the roof's ridge
    p.box((-1.7, y0, -1.6), (1.7, y1, 0.7), "stone")
    p.box((-1.85, y0 - 0.1, 0.55), (1.85, y1 + 0.12, 0.85), "stone")  # a string course
    for sx in (-1, 1):  # the piers
        x0, x1 = sorted((sx * 0.75, sx * 1.6))
        p.box((x0, y0, 0.85), (x1, y1, 3.6), "stone", skip=("-z",))
    # the pointed head over the opening, as a solid with the arch cut from below (a fan of quads)
    ap = arch_pts(0.75, 2.6, 1.5, 5)
    for yy, flip in ((y1, False), (y0, True)):
        for (xa, za), (xb, zb) in zip(ap, ap[1:]):
            q = [(xa, yy, za), (xb, yy, zb), (xb, yy, 3.6), (xa, yy, 3.6)]
            poly(p, q, "stone", (0, -1 if flip else 1, 0))
    arch_edges(p, ap, y0, y1, "stone", (0, 2.6), -1)  # the soffit of the arch
    # the coped gable over it, and the cross
    bm = p.bm
    for yy, flip in ((y1 + 0.1, False), (y0 - 0.1, True)):
        q = [(-1.9, yy, 3.6), (1.9, yy, 3.6), (0.0, yy, 5.0)]
        poly(p, q, "stone", (0, -1 if flip else 1, 0))
    for sx in (-1, 1):
        q = [(sx * 1.9, y0 - 0.1, 3.6), (sx * 1.9, y1 + 0.1, 3.6), (0.0, y1 + 0.1, 5.0), (0.0, y0 - 0.1, 5.0)]
        poly(p, q, "stone", (sx, 0, 1))
    p.box((-0.12, -0.45, 4.8), (0.12, -0.2, 6.3), "stone")
    p.box((-0.5, -0.45, 5.6), (0.5, -0.2, 5.84), "stone")
    # the bell, its bar and its wheel gone
    p.box((-0.75, -0.42, 2.45), (0.75, -0.24, 2.6), "iron")
    p.cylinder((0.0, -0.33, 1.25), 0.55, 1.0, "iron", seg=10, r_top=0.32)
    p.cylinder((0.0, -0.33, 2.25), 0.32, 0.22, "iron", seg=8, r_top=0.12)
    return p.finish()


def gable_cross(name):
    """A stone cross on a gable's apex (z = 0), on a small saddle block that sits over the coping."""
    p = Piece(name)
    p.box((-0.55, -0.9, -0.5), (0.55, 0.3, 0.45), "stone")
    p.box((-0.17, -0.47, 0.45), (0.17, -0.13, 3.0), "stone")
    p.box((-0.72, -0.47, 1.95), (0.72, -0.13, 2.3), "stone")
    return p.finish()


def door_gothic(name):
    """The chapel door: chamfered stone jambs and a pointed arch whose apex is the opening's head, its
    spandrels filled in stone inside the opening (a stud and more above a player's head), so the name
    board over the door stays clear; the worn step."""
    p = Piece(name)
    hw = DW / 2
    door_step(p, hw)
    R, w = 1.5 * hw, 0.6
    Sd = DH - math.sqrt(R * R - (R - hw) ** 2)
    head = arch_pts(hw, Sd, R, 8)
    outer = arch_pts(hw + w, Sd, R + w, 8)
    for sx in (-1, 1):
        x0, x1 = sorted((sx * hw, sx * (hw + w)))
        p.box((x0, 0.0, 0.45), (x1, 0.22, Sd), "stone", skip=("-y",))
        poly(p, [(sx * hw, -0.3, 0.45), (sx * hw, 0.0, 0.45), (sx * hw, 0.0, Sd), (sx * hw, -0.3, Sd)], "stone", (-sx, 0, 0))
    for (xa, za), (xb, zb), (xc, zc), (xd, zd) in zip(head, head[1:], outer[1:], outer):
        poly(p, [(xa, 0.22, za), (xd, 0.22, zd), (xc, 0.22, zc), (xb, 0.22, zb)], "stone")
    arch_edges(p, outer, 0.0, 0.22, "stone", (0, Sd), 1)
    arch_edges(p, head, -0.3, 0.22, "stone", (0, Sd), -1)  # the arch's soffit
    for sx in (-1, 1):  # spandrels inside the opening, set back to the soffit's depth
        side = [pt for pt in head if pt[0] * sx >= -1e-6]
        corner = (sx * hw, -0.3, DH)
        for a, b in zip(side, side[1:]):
            poly(p, [corner, (a[0], -0.3, a[1]), (b[0], -0.3, b[1])], "stone")
    return p.finish()


def parapet_stone(name):
    """12 of a stone parapet over a cornice (flat roofs of the public buildings), its foot on the wall's
    top: a base course, a die of sunk panels between pedestals, a coping that overhangs both sides. Its
    back shows from the roof, so it is closed."""
    p = Piece(name)
    extrude(p, [(-0.95, 0.0), (0.1, 0.0), (0.1, 0.35), (-0.95, 0.35)], -6.0, 6.0, "stone", caps=(True, True), blocks=(2.0, 3.0), back=False)
    # the die's back and front
    p.box((-6.0, -0.95, 0.35), (6.0, -0.9, 2.0), "stone", skip=("+y", "-z", "+z", "-x", "+x"))
    for i in range(4):
        x0 = -6.0 + i * 3.0
        p.box((x0, -0.9, 0.35), (x0 + 0.7, 0.06, 2.0), "stone", skip=("-y", "-z", "+z"))  # pedestal
        p.box((x0 + 0.7, -0.9, 0.35), (x0 + 3.0, -0.06, 0.6), "stone", skip=("-y", "-z"))  # panel frame below
        p.box((x0 + 0.7, -0.9, 1.75), (x0 + 3.0, -0.06, 2.0), "stone", skip=("-y", "+z"))  # and above
        p.box((x0 + 0.7, -0.9, 0.6), (x0 + 3.0, -0.14, 1.75), "stone", skip=("-y", "-z", "+z", "-x", "+x"))  # the sunk panel
    extrude(p, [(-1.05, 1.9), (0.28, 1.9), (0.28, 2.15), (0.0, 2.38), (-0.6, 2.42), (-1.05, 2.2), (-1.05, 1.9)], -6.0, 6.0, "stone",
            caps=(True, True), blocks=(1.8, 2.6))
    return p.finish()


def corbel(name):
    """12 of a brick eaves course for the works buildings, anchored a stud under the wall's top: three
    oversailing courses with a row of headers set out as dentils between them, then a brick fascia over
    the ceiling slab's edge."""
    p = Piece(name)
    p.box((-6, 0.0, 0.0), (6, 0.12, 0.25), "brick", skip=("-y",))
    x = -6.0 + 0.1
    while x < 6.0 - 0.2:
        p.box((x, 0.0, 0.25), (x + 0.24, 0.3, 0.5), "brick", skip=("-y",))
        x += 0.5
    p.box((-6, 0.0, 0.5), (6, 0.42, 0.75), "brick", skip=("-y",))
    p.box((-6, 0.0, 0.75), (6, 0.6, 2.05), "brick", skip=("-y",))
    return p.finish()


def parapet_brick(name):
    """12 of a brick parapet round a works building's flat roof, its foot on the roof (z = 0): a wall a
    brick and a half thick, its face 0.5 proud of the wall below, under a saddleback stone coping."""
    p = Piece(name)
    p.box((-6, -0.95, 0.0), (6, 0.5, 2.15), "brick", skip=("-z",))
    extrude(p, [(-1.1, 2.15), (0.65, 2.15), (0.65, 2.35), (-0.22, 2.8), (-1.1, 2.35), (-1.1, 2.15)], -6.0, 6.0, "stone",
            blocks=(1.8, 2.6))
    return p.finish()


def mill_chimney(name):
    """A boiler house stack (the reference: a tall brick shaft over a works), drawn 44 high from the roof:
    a square shaft that tapers, built in lifts so the brick keeps its size, iron bands round it, a
    corbelled cap blackened with soot, the flue a black hole."""
    p = Piece(name)
    base, topw, H = 2.2, 1.55, 40.0
    lifts = 8
    for i in range(lifts):
        z0, z1 = H * i / lifts, H * (i + 1) / lifts
        w0 = base + (topw - base) * i / lifts
        w1 = base + (topw - base) * (i + 1) / lifts
        p.box((-w0, -w0, z0), (w0, w0, z1), "brick", skip=("-z", "+z"), taper=w1 / w0)
    for z in (9.0, 17.0, 25.0, 31.0, 36.0):  # iron bands
        w = base + (topw - base) * z / H + 0.06
        p.box((-w, -w, z), (w, w, z + 0.25), "iron", skip=("-z",))
    p.box((-base - 0.25, -base - 0.25, -1.0), (base + 0.25, base + 0.25, 1.6), "brick", skip=("-z",))  # the foot
    # the cap: four oversailing courses, the top course sooted
    for k, (dz, out) in enumerate(((0.0, 0.2), (0.35, 0.42), (0.7, 0.62), (1.05, 0.62))):
        w = topw + out
        p.box((-w, -w, H + dz), (w, w, H + dz + 0.35), "brick" if k < 3 else "dark", skip=("-z",) if k else ())
    p.box((-topw - 0.4, -topw - 0.4, H + 1.4), (topw + 0.4, topw + 0.4, H + 1.6), "dark", skip=("-z",))
    p.box((-1.0, -1.0, H + 1.6), (1.0, 1.0, H + 1.62), "dark")
    return p.finish()


def shed_door(name):
    """A works door (smithy, sheds): a heavy timber frame and lintel, the left leaf of the ledged and braced
    doors hanging open flat against the wall, the right one gone but for its strap hinges on the post."""
    p = Piece(name)
    hw = DW / 2
    for sx in (-1, 1):
        x0, x1 = sorted((sx * hw, sx * (hw + 0.55)))
        p.box((x0, -0.1, 0.0), (x1, 0.32, DH), "plank", skip=("-y",))
    p.box((-hw - 0.8, -0.1, DH), (hw + 0.8, 0.28, DH + 0.55), "plank", skip=("-y",))  # under the name board
    # the left leaf, open flat on the wall beside the frame
    x0, x1 = -hw - 0.6 - 3.0, -hw - 0.6
    y = 0.5
    bx = x0
    for k in range(6):  # boards, a gap between, one split short at the foot
        w = 3.0 / 6
        zb = 0.15 if k != 2 else 1.1
        p.box((bx + 0.02, y, zb), (bx + w - 0.02, y + 0.16, DH - 0.25), "plank", skip=("-y",))
        bx += w
    for z in (0.9, 4.3, 7.7):  # ledges
        p.box((x0 + 0.1, y + 0.16, z), (x1 - 0.1, y + 0.32, z + 0.5), "plank", skip=("-y",))
    for z0 in (1.4, 4.8):  # braces between them
        L = math.hypot(2.7, 2.9)
        ang = math.degrees(math.atan2(2.9, 2.7))
        p.box((x0 + 0.2, y + 0.16, z0), (x0 + 0.2 + L, y + 0.3, z0 + 0.42), "plank", skip=("-y",), rot=roty(-ang), pivot=(x0 + 0.2, y, z0))
    for z in (1.0, 7.8):  # its strap hinges, back to the frame
        p.box((x1 - 2.2, y + 0.32, z + 0.1), (x1 + 0.4, y + 0.38, z + 0.32), "iron", skip=("-y",))
    for z in (1.0, 7.8):  # the right leaf's hinges, torn
        p.box((hw + 0.1, 0.32, z + 0.1), (hw + 0.95, 0.38, z + 0.32), "iron", skip=("-y",), rot=roty(-12), pivot=(hw + 0.1, 0.35, z + 0.2))
    return p.finish()


def door_timber(name):
    """A shop's door frame: painted posts and a threshold, no stone (the front's fascia runs over it)."""
    p = Piece(name)
    hw = DW / 2
    for sx in (-1, 1):
        x0, x1 = sorted((sx * hw, sx * (hw + 0.45)))
        p.box((x0, -0.1, 0.0), (x1, 0.3, DH), "cream", skip=("-y",))
        p.box((x0 - 0.05, 0.0, 0.0), (x1 + 0.05, 0.42, 0.6), "cream", skip=("-y",))  # plinth block
    p.box((-hw - 0.5, -0.1, DH), (hw + 0.5, 0.3, DH + 0.5), "cream", skip=("-y",))
    p.box((-hw, 0.0, 0.0), (hw, 0.9, 0.3), "stone", skip=("-y",))
    return p.finish()


def display_window(name):
    """A shop's display window over one of the front's openings (the reference: a village shop gone
    empty): a panelled stall riser to the ground, a sill board, slim pilasters, big panes with a transom
    and top lights, cream paint flaking along the grain (as the reference), the glass proud of the wall so it covers the frame; the middle pane smashed (shards
    left in its corners, the dark shop behind)."""
    p = Piece(name)
    X, gy = 2.95, 0.1
    zt = OH + 0.4
    # stall riser and its two raised panels, the sill board over it
    p.box((-X, 0.0, -3.75), (X, 0.3, -0.55), "cream", skip=("-y",))
    for sx in (-1, 1):
        x0, x1 = sorted((sx * 0.25, sx * (X - 0.35)))
        p.box((x0, 0.3, -3.2), (x1, 0.38, -1.0), "cream", skip=("-y",))
    p.box((-X - 0.1, -0.05, -0.55), (X + 0.1, 0.58, -0.3), "cream", skip=("-y",), rot=rotx(-5))
    # pilasters at the sides, the head rail
    for sx in (-1, 1):
        x0, x1 = sorted((sx * (X - 0.38), sx * X))
        p.box((x0, 0.0, -0.3), (x1, 0.36, zt), "cream", skip=("-y",))
    p.box((-X, 0.0, zt - 0.3), (X, 0.34, zt), "cream", skip=("-y",))
    # glass: the side panes whole, the top lights whole, the middle pane gone
    xi = X - 0.38
    bar = 0.87
    poly(p, [(-xi, gy, -0.3), (-bar, gy, -0.3), (-bar, gy, 4.0), (-xi, gy, 4.0)][::-1], "glass")
    poly(p, [(bar, gy, -0.3), (xi, gy, -0.3), (xi, gy, 4.0), (bar, gy, 4.0)][::-1], "glass")
    poly(p, [(-xi, gy, 4.2), (xi, gy, 4.2), (xi, gy, zt - 0.3), (-xi, gy, zt - 0.3)][::-1], "glass")
    for tri in (
        [(-bar, gy, 4.0), (-bar, gy, 2.6), (0.1, gy, 4.0)],
        [(bar, gy, -0.3), (bar, gy, 0.7), (0.3, gy, -0.3)],
        [(-bar, gy, -0.3), (-0.2, gy, -0.3), (-bar, gy, 0.35)],
    ):
        poly(p, tri, "glass")
    for sx in (-1, 1):  # glazing bars and the transom
        x = sx * bar
        p.box((x - 0.07, gy, -0.3), (x + 0.07, gy + 0.14, zt - 0.3), "paint", skip=("-y",))
    p.box((-xi, gy, 4.0), (xi, gy + 0.16, 4.2), "paint", skip=("-y",))
    for k in range(1, 4):  # top lights split in four
        x = -xi + 2 * xi * k / 4
        p.box((x - 0.04, gy, 4.2), (x + 0.04, gy + 0.1, zt - 0.3), "paint", skip=("-y",))
    return p.finish()


def shop_console(name):
    """The end of a shop front: a pilaster from the ground, a capital, and a scrolled console beside the end
    of the name board, which is the shop's fascia (z = 0 a little under the board's foot)."""
    p = Piece(name)
    p.box((-0.32, 0.0, -9.2), (0.32, 0.3, -0.55), "cream", skip=("-y",))
    p.box((-0.42, 0.0, -9.2), (0.42, 0.42, -8.5), "cream", skip=("-y",))
    p.box((-0.4, 0.0, -0.55), (0.4, 0.42, -0.2), "cream", skip=("-y",))
    p.box((-0.3, 0.0, -0.2), (0.3, 0.72, 1.62), "cream", skip=("-y",), taper=None)
    p.box((-0.28, 0.0, -1.1), (0.28, 0.5, -0.2), "cream", skip=("-y", "+z"))
    p.box((-0.36, 0.0, 1.62), (0.36, 0.78, 1.82), "cream", skip=("-y",))
    return p.finish()


def cabin_screen(name, lite):
    """12 of a signal cabin's operating floor (the references: derelict boxes with a band of small-paned
    windows over boarded waists), from the floor (z = 0) up: weathered boarding, a sill rail, posts every 3 with
    two-sash windows between (four panes across, three up), a head rail and frieze board. A few panes
    gone dark, one sash dropped. Lite: the same frame with one pane of glass a bay."""
    p = Piece(name)
    p.box((-6, 0.0, 0.0), (6, 0.18, 2.9), "plank", skip=("-y",))
    if not lite:
        x = -6.0 + 0.5
        while x < 6.0:  # the boards' joints
            p.box((x - 0.03, 0.18, 0.05), (x + 0.03, 0.2, 2.85), "dark", skip=("-y",))
            x += 0.5
    p.box((-6, 0.0, 2.9), (6, 0.42, 3.2), "cream", skip=("-y",), rot=rotx(-4))
    p.box((-6, 0.0, 8.2), (6, 0.3, 8.6), "cream", skip=("-y",))
    p.box((-6, 0.0, 8.6), (6, 0.2, 9.7), "plank", skip=("-y",))
    for k in range(5):
        x = -6.0 + 3.0 * k
        x0, x1 = (x, x + 0.3) if k == 0 else ((x - 0.3, x) if k == 4 else (x - 0.15, x + 0.15))
        p.box((x0, 0.0, 3.2), (x1, 0.32, 8.2), "cream", skip=("-y",))
    dark_panes = {(0, 1, 2), (2, 3, 0), (3, 0, 1)}
    for b in range(4):
        bx0, bx1 = -6.0 + 3.0 * b + 0.15, -6.0 + 3.0 * (b + 1) - 0.15
        if b == 0:
            bx0 = -6.0 + 0.3
        if b == 3:
            bx1 = 6.0 - 0.3
        if lite:
            poly(p, [(bx0, 0.06, 3.2), (bx1, 0.06, 3.2), (bx1, 0.06, 8.2), (bx0, 0.06, 8.2)][::-1], "glass")
            p.box((bx0, 0.06, 5.6), (bx1, 0.18, 5.8), "cream", skip=("-y",))
            continue
        drop = -0.5 if b == 1 else 0.0  # the dropped sash
        for s, (z0, z1, y) in enumerate(((3.2, 5.8, 0.1), (5.6 + max(drop, -0.3), 8.2 + drop * 0, 0.04))):
            z0 += drop if s == 0 else 0.0
            z0 = max(3.2, z0)
            p.box((bx0, y, z0), (bx1, y + 0.12, z0 + 0.16), "cream", skip=("-y",))
            p.box((bx0, y, z1 - 0.16), (bx1, y + 0.12, z1), "cream", skip=("-y",))
            for i in range(4):
                for j in range(3 if s == 0 else 2):
                    px0 = bx0 + (bx1 - bx0) * i / 4 + 0.04
                    px1 = bx0 + (bx1 - bx0) * (i + 1) / 4 - 0.04
                    pz0 = z0 + 0.16 + (z1 - z0 - 0.32) * j / (3 if s == 0 else 2) + 0.03
                    pz1 = z0 + 0.16 + (z1 - z0 - 0.32) * (j + 1) / (3 if s == 0 else 2) - 0.03
                    region = "dark" if (b, i, j) in dark_panes and s == 0 else "glass"
                    poly(p, [(px0, y + 0.02, pz0), (px1, y + 0.02, pz0), (px1, y + 0.02, pz1), (px0, y + 0.02, pz1)][::-1], region)
            for i in range(1, 4):
                bxm = bx0 + (bx1 - bx0) * i / 4
                p.box((bxm - 0.04, y, z0), (bxm + 0.04, y + 0.1, z1), "cream", skip=("-y",))
    return p.finish()


pieces["Plinth"] = plinth("Plinth")
pieces["Cornice"] = cornice("Cornice", lite=False)
pieces["CorniceLite"] = cornice("CorniceLite", lite=True)
pieces["CorniceCorner"] = cornice_corner("CorniceCorner", lite=False)
pieces["CorniceCornerLite"] = cornice_corner("CorniceCornerLite", lite=True)
pieces["QuoinRustic"] = quoin_rustic("QuoinRustic")
pieces["SashDressed"] = sash_dressed("SashDressed")
pieces["DoorGrand"] = door_grand("DoorGrand")
pieces["ParapetStone"] = parapet_stone("ParapetStone")
pieces["Corbel"] = corbel("Corbel")
pieces["ParapetBrick"] = parapet_brick("ParapetBrick")
pieces["Lancet"] = lancet("Lancet")
pieces["Buttress"] = buttress("Buttress")
pieces["Bellcote"] = bellcote("Bellcote")
pieces["GableCross"] = gable_cross("GableCross")
pieces["DoorGothic"] = door_gothic("DoorGothic")
pieces["MillChimney"] = mill_chimney("MillChimney")
pieces["ShedDoor"] = shed_door("ShedDoor")
pieces["DoorTimber"] = door_timber("DoorTimber")
pieces["DisplayWindow"] = display_window("DisplayWindow")
pieces["ShopConsole"] = shop_console("ShopConsole")
pieces["CabinScreen"] = cabin_screen("CabinScreen", lite=False)
pieces["CabinScreenLite"] = cabin_screen("CabinScreenLite", lite=True)

# ------------------------------------------------------------------ the grounds (B12 stalking grounds)
# The owner (11-18): more trees, things and buildings scattered round the station, so a stop reads as a place
# in the wild and the Stalker can wait out there. What a village leaves on its grounds when it is simply gone,
# nothing that shows a hurry: an earth privy, an open field shelter, a dry well under its windlass, a farm cart
# broken down on its shafts, a woodpile, a dry-stone field wall half fallen, a post-and-rail fence gone over,
# and the chimney gable of a cottage that has fallen in round it. From the references: privies of weathered
# boards under a lean iron roof, door off its top hinge (geograph 2104361, 4474976, 6714085, 2514282); farm
# carts left in meadows until a wheel goes and the shafts sink (671452, 5101261, 5589088); field walls coming
# down course by course into a spill of stones (6680622, 8022685, 5254132); village well heads with their
# windlass and a little roof (2149687, 7156750); log piles (5619243, 6748002); the Tyneham cottages for the
# lone gable and its stack (step 1). Each stands on the ground at its anchor (x along, y back, z up). The Lite
# is the same mass in a few boxes. `cover` boxes (Roblox frame: x, up, back) stop a Hollow's eyes, on both.


def beam(p, a, b, w, t, region, up=None, density=PX):
    """A squared timber (or stone, or rail) from a to b, w across and t deep."""
    a, b = Vector(a), Vector(b)
    d = b - a
    d.normalize()
    side = d.cross(up or UP)
    if side.length < 1e-4:
        side = d.cross(Vector((1, 0, 0)))
    side.normalize()
    nv = side.cross(d).normalized()
    hs, ht = side * (w / 2), nv * (t / 2)
    c = [a - hs - ht, a + hs - ht, a + hs + ht, a - hs + ht, b - hs - ht, b + hs - ht, b + hs + ht, b - hs + ht]
    bm = p.bm
    vs = [bm.verts.new(x) for x in c]
    made = [bm.faces.new([vs[i] for i in idx]) for idx in
            ((3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7))]
    bmesh.ops.recalc_face_normals(bm, faces=made)
    bm.normal_update()
    for f in made:
        p._map_face(f, region, density)
    return made


def moved(p, start, m):
    """Moves every vertex made since `start` (a count of p.bm.verts) by the matrix m."""
    p.bm.verts.ensure_lookup_table()
    for v in list(p.bm.verts)[start:]:
        v.co = m @ v.co
    p.bm.normal_update()


_CLEAN = {}


def _clean_table(region):
    """A summed table of the region's joints (pixels darker than the stones' faces), so a stone can be
    mapped onto one painted block of the atlas and never shows a mortar line across its face."""
    if region not in _CLEAN:
        import numpy as np
        img = bpy.data.images.load(ATLAS, check_existing=True)
        px = np.empty(SIZE * SIZE * 4, np.float32)
        img.pixels.foreach_get(px)
        px = px.reshape(SIZE, SIZE, 4)[::-1]  # rows from the top
        rx, ry, rw, rh = REGIONS[region]
        lum = px[ry:ry + rh, rx:rx + rw, :3].mean(axis=2)
        joint = (lum < 0.5).astype(np.int32)
        table = np.zeros((rh + 1, rw + 1), np.int32)
        table[1:, 1:] = joint.cumsum(0).cumsum(1)
        _CLEAN[region] = table
    return _CLEAN[region]


def _map_clean(p, f, region, rnd, density=PX):
    """Maps one face into a joint-free patch of the region (see _clean_table), shrinking the scale if needed."""
    table = _clean_table(region)
    rh, rw = table.shape[0] - 1, table.shape[1] - 1
    n = f.normal
    ax = max(range(3), key=lambda i: abs(n[i]))
    a, b = [(1, 2), (0, 2), (0, 1)][ax]
    us = [l.vert.co[a] for l in f.loops]
    vs = [l.vert.co[b] for l in f.loops]
    du, dv = max(us) - min(us), max(vs) - min(vs)
    d = density
    for _ in range(4):
        fw, fh = int(du * d) + 2, int(dv * d) + 2
        for _ in range(40):
            ox = rnd.randint(1, max(1, rw - fw - 1))
            oy = rnd.randint(1, max(1, rh - fh - 1))
            x1, y1 = min(rw, ox + fw), min(rh, oy + fh)
            if table[y1, x1] - table[oy, x1] - table[y1, ox] + table[oy, ox] == 0:
                p._map_face(f, region, d, fit=(ox, oy))
                return
        d *= 0.75
    p._map_face(f, region, d)


def stone(p, rnd, lo, hi, region="stone", tilt=4.0):
    """One rough stone: a box turned and tipped a little off true, no underside, each face on one painted
    block of the atlas (no joint lines across it)."""
    rot = rotz(rnd.uniform(-tilt, tilt)) @ rotx(rnd.uniform(-tilt, tilt) * 0.6) @ roty(rnd.uniform(-tilt, tilt) * 0.6)
    _, made = p.box(lo, hi, region, skip=("-z",), rot=rot)
    for f in made:
        _map_clean(p, f, region, rnd)


def corrugated(p, xa, xb, ya, yb, m, region="iron", pitch=0.42, depth=0.07):
    """A corrugated iron sheet, flat from xa to xb and ya to yb at z 0, put in place by m; both sides."""
    n = max(2, int(round((xb - xa) / (pitch / 2))))
    xs = [xa + (xb - xa) * k / n for k in range(n + 1)]
    zs = [depth if k % 2 else 0.0 for k in range(n + 1)]
    for k in range(n):
        pts = [m @ Vector((xs[k], ya, zs[k])), m @ Vector((xs[k + 1], ya, zs[k + 1])),
               m @ Vector((xs[k + 1], yb, zs[k + 1])), m @ Vector((xs[k], yb, zs[k]))]
        p.quad(pts, region, both=True)


def boarded(p, rnd, along, a0, a1, at, z0, top, region="plank", missing=0.1, width=0.55, t=0.12):
    """Upright boards side by side from a0 to a1 along x (along="x", the wall at y = at) or along y, each
    board's top at top(position); now and then one gone or rotted short at the foot."""
    n = max(1, int(round((a1 - a0) / width)))
    w = (a1 - a0) / n
    for k in range(n):
        if rnd.random() < missing:
            continue
        a = a0 + k * w + 0.02
        b = a + w - 0.06
        h = top((a + b) / 2) - (rnd.uniform(0.2, 0.9) if rnd.random() < 0.15 else 0.0)
        foot = z0 + (rnd.uniform(0.15, 0.6) if rnd.random() < 0.25 else 0.0)
        tip = rnd.uniform(-1.2, 1.2)
        if along == "x":
            p.box((a, at - t / 2, foot), (b, at + t / 2, h), region, rot=roty(tip), pivot=((a + b) / 2, at, foot))
        else:
            p.box((at - t / 2, a, foot), (at + t / 2, b, h), region, rot=rotx(tip), pivot=(at, (a + b) / 2, foot))


GROUNDS_INFO = {}


def privy(name, lite):
    """An earth privy of weathered boards under a lean iron roof, its door hanging open off one hinge."""
    rnd = random.Random(6101)
    p = Piece(name)
    W, D, zf, zb = 4.4, 4.8, 7.6, 6.6  # the door faces -y; the roof falls to the back

    def top(y):
        return zf + (zb - zf) * (y + D / 2) / D
    slope = math.atan((zf - zb) / D)
    if lite:
        p.box((-W / 2, -D / 2, 0), (W / 2, D / 2, zb), "plank")
        p.box((-W / 2, -D / 2, zb), (W / 2, -D / 2 + 0.2, zf), "plank")
        s = len(p.bm.verts)
        p.box((-W / 2 - 0.3, -D / 2 - 0.4, 0), (W / 2 + 0.3, D / 2 + 0.4, 0.12), "iron")
        moved(p, s, Matrix.Translation((0, 0, (zf + zb) / 2)) @ rotx(-math.degrees(slope)))
        p.quad([(-0.95, -D / 2 - 0.02, 0.2), (0.95, -D / 2 - 0.02, 0.2), (0.95, -D / 2 - 0.02, 6.2),
                (-0.95, -D / 2 - 0.02, 6.2)], "dark")
        p.box((-1.0, -D / 2 - 0.08, 0.2), (1.0, -D / 2, 6.2), "plank", rot=rotz(-38), pivot=(-1.0, -D / 2, 0))
    else:
        start = len(p.bm.verts)
        for y in (-D / 2 + 0.15, D / 2 - 0.15):  # sole plates
            p.box((-W / 2, y - 0.15, 0), (W / 2, y + 0.15, 0.3), "plank", skip=("-z",))
        for x in (-W / 2 + 0.15, W / 2 - 0.15):
            p.box((x - 0.15, -D / 2, 0), (x + 0.15, D / 2, 0.3), "plank", skip=("-z",))
        for x in (-W / 2 + 0.15, W / 2 - 0.15):  # corner posts
            for y in (-D / 2 + 0.15, D / 2 - 0.15):
                p.box((x - 0.15, y - 0.15, 0.3), (x + 0.15, y + 0.15, top(y) - 0.05), "plank")
        p.box((-W / 2 + 0.25, -D / 2 + 0.25, 0.05), (W / 2 - 0.25, D / 2 - 0.25, zb - 0.4), "dark")  # dark inside
        boarded(p, rnd, "x", -W / 2, -1.0, -D / 2, 0.0, lambda x: zf, missing=0.05)
        boarded(p, rnd, "x", 1.0, W / 2, -D / 2, 0.0, lambda x: zf, missing=0.05)
        p.box((-1.0, -D / 2 - 0.06, 6.3), (1.0, -D / 2 + 0.06, zf), "plank")  # over the door
        boarded(p, rnd, "x", -W / 2, W / 2, D / 2, 0.0, lambda x: zb, missing=0.12)
        boarded(p, rnd, "y", -D / 2, D / 2, -W / 2, 0.0, top, missing=0.1)
        boarded(p, rnd, "y", -D / 2, D / 2, W / 2, 0.0, top, missing=0.18)
        p.box((-1.1, -D / 2 - 0.9, 0), (1.1, -D / 2 - 0.02, 0.32), "stone", skip=("-z",))  # the worn step
        # the door: four boards on three ledges and a brace, swung out and dropped off its top hinge
        door = len(p.bm.verts)
        for k in range(4):
            x0 = -1.0 + k * 0.5
            p.box((x0 + 0.02, -0.06, 0.25 + (rnd.uniform(0, 0.4) if k == 3 else 0)), (x0 + 0.47, 0.06, 6.15), "plank")
        for z in (0.9, 3.2, 5.5):
            p.box((-0.9, -0.2, z), (0.9, -0.06, z + 0.4), "plank")
        beam(p, (-0.75, -0.13, 1.2), (0.75, -0.13, 5.4), 0.4, 0.14, "plank", up=Vector((0, 1, 0)))
        p.box((-0.95, -0.24, 3.0), (-0.55, -0.18, 3.3), "iron")  # a strap hinge
        moved(p, door, Matrix.Translation((-1.0, -D / 2 - 0.1, 0)) @ rotz(-38) @ roty(-3)
              @ Matrix.Translation((1.0, 0, 0)))
        # the roof: two iron sheets on the slope, the left one slipped and its corner lifted
        m = Matrix.Translation((0, 0, (zf + zb) / 2 + 0.06)) @ rotx(-math.degrees(slope))
        corrugated(p, -W / 2 - 0.3, 0.15, -D / 2 - 0.45, D / 2 + 0.45,
                   m @ Matrix.Translation((0, 0.35, 0.02)) @ rotz(2.5) @ roty(-3))
        corrugated(p, -0.15, W / 2 + 0.3, -D / 2 - 0.45, D / 2 + 0.45, m)
        moved(p, start, roty(2.2))  # the whole privy has settled a little to one side
    GROUNDS_INFO[name] = {"cover": None if lite else [[0, 3.6, 0, W - 0.6, 6.4, D - 0.6]]}
    return p.finish()


def shelter(name, lite):
    """An open-fronted field shelter: boarded back and ends under an iron lean roof on three posts, one end
    half stripped, a sheet gone and another slid down off the front."""
    rnd = random.Random(6203)
    p = Piece(name)
    W, D, zf, zb = 10.0, 5.0, 7.8, 6.4  # open to -y, the roof falls to the back

    def top(y):
        return zf + (zb - zf) * (y + D / 2) / D
    slope = math.atan((zf - zb) / D)
    if lite:
        p.box((-W / 2, D / 2 - 0.3, 0), (W / 2, D / 2, zb), "plank")
        p.box((-W / 2, -D / 2, 0), (-W / 2 + 0.3, D / 2, zb), "plank")
        p.box((W / 2 - 0.3, 0, 0), (W / 2, D / 2, 3.0), "plank")
        for x in (-W / 2 + 0.2, 0.0, W / 2 - 0.2):
            p.box((x - 0.2, -D / 2, 0), (x + 0.2, -D / 2 + 0.4, zf), "plank")
        s = len(p.bm.verts)
        p.box((-W / 2 - 0.3, -D / 2 - 0.5, 0), (W / 2 + 0.3, D / 2 + 0.4, 0.1), "iron")
        moved(p, s, Matrix.Translation((0, 0, (zf + zb) / 2 + 0.6)) @ rotx(-math.degrees(slope)))
    else:
        for i, x in enumerate((-W / 2 + 0.2, 0.0, W / 2 - 0.2)):  # front posts, the right one leaning
            lean = Vector((0.9, -0.3, 0)) if i == 2 else Vector((rnd.uniform(-0.15, 0.15), 0, 0))
            beam(p, (x, -D / 2 + 0.2, 0), Vector((x, -D / 2 + 0.2, zf)) + lean, 0.42, 0.42, "plank")
        for x in (-W / 2 + 0.2, W / 2 - 0.2):
            p.box((x - 0.2, D / 2 - 0.4, 0), (x + 0.2, D / 2, zb), "plank")
        beam(p, (-W / 2, -D / 2 + 0.2, zf + 0.2), (W / 2 + 0.6, -D / 2 - 0.1, zf - 0.1), 0.35, 0.5, "plank")
        beam(p, (-W / 2, D / 2 - 0.2, zb + 0.2), (W / 2, D / 2 - 0.2, zb + 0.2), 0.35, 0.45, "plank")
        for k in range(5):  # rafters
            x = -W / 2 + 0.3 + k * (W - 0.6) / 4
            beam(p, (x, -D / 2 - 0.3, zf + 0.5), (x, D / 2 + 0.2, zb + 0.4), 0.25, 0.4, "plank")
        boarded(p, rnd, "x", -W / 2, W / 2, D / 2 - 0.05, 0.0, lambda x: zb + 0.4, missing=0.1)
        boarded(p, rnd, "y", -D / 2 + 0.4, D / 2, -W / 2 + 0.05, 0.0, top, missing=0.1)
        boarded(p, rnd, "y", 0.0, D / 2, W / 2 - 0.05, 0.0, lambda y: rnd.uniform(1.6, 3.4), missing=0.35)
        p.box((-W / 2 + 0.4, D / 2 - 1.2, 2.4), (-W / 2 + 3.4, D / 2 - 0.2, 2.6), "plank")  # a hay rack rail
        m = Matrix.Translation((0, 0, (zf + zb) / 2 + 0.75)) @ rotx(-math.degrees(slope))
        for k in range(4):
            x0 = -W / 2 - 0.3 + k * 2.6
            if k == 2:
                continue  # gone
            sheet = m if k != 3 else (m @ Matrix.Translation((0, -1.6, -0.2)) @ rotx(14) @ rotz(-4))
            corrugated(p, x0, x0 + 2.75, -D / 2 - 0.5, D / 2 + 0.4, sheet)
    GROUNDS_INFO[name] = {"cover": None if lite else [[0, 3.2, D / 2 - 0.2, W - 0.8, 5.6, 0.5],
                                                      [-W / 2 + 0.2, 3.2, 0.2, 0.5, 5.6, D - 0.8]]}
    return p.finish()


def ring(p, r_out, r_in, z0, z1, seg, region_out, region_in, region_top):
    """A round well head: the outer wall, the inner wall facing in, the coping ring between."""
    def at(r, k, z):
        a = 2 * math.pi * k / seg
        return Vector((r * math.cos(a), r * math.sin(a), z))
    for k in range(seg):
        j = k + 1
        p.quad([at(r_out, k, z0), at(r_out, j, z0), at(r_out, j, z1), at(r_out, k, z1)], region_out)
        p.quad([at(r_in, j, z0), at(r_in, k, z0), at(r_in, k, z1), at(r_in, j, z1)], region_in)
        p.quad([at(r_out, k, z1), at(r_out, j, z1), at(r_in, j, z1), at(r_in, k, z1)], region_top)


def well(name, lite):
    """A dry well: a round stone head, its cope stones loose and one fallen, a black shaft, rotten planks
    half across it, and the windlass on two posts under a little board roof that has lost a side."""
    rnd = random.Random(6307)
    p = Piece(name)
    R, H = 2.0, 2.6
    if lite:
        ring(p, R, 1.45, 0, H, 8, "stone", "dark", "stone")
        p.quad([(-1.45, -1.45, 0.4), (1.45, -1.45, 0.4), (1.45, 1.45, 0.4), (-1.45, 1.45, 0.4)], "dark")
        for x in (-2.35, 2.35):
            p.box((x - 0.2, -0.2, 0), (x + 0.2, 0.2, 5.6), "plank")
        p.box((-2.6, -0.2, 5.4), (2.6, 0.2, 5.8), "plank")
        p.box((-2.6, -1.5, 5.8), (2.6, 0.0, 5.95), "plank", rot=rotx(-28), pivot=(0, 0, 6.6))
    else:
        ring(p, R, 1.45, 0, H, 16, "stone", "dark", "stone")
        p.quad([(-1.5, -1.5, 0.35), (1.5, -1.5, 0.35), (1.5, 1.5, 0.35), (-1.5, 1.5, 0.35)], "dark")
        for k in range(9):  # cope stones round the top, loose; two gone, one in the grass
            if k in (3, 7):
                continue
            a = 2 * math.pi * (k + rnd.uniform(-0.1, 0.1)) / 9
            c = Vector((math.cos(a), math.sin(a), 0)) * 1.72
            m = Matrix.Translation((c.x, c.y, H)) @ rotz(math.degrees(a) + rnd.uniform(-6, 6)) @ rotx(rnd.uniform(-3, 3))
            s = len(p.bm.verts)
            p.box((-0.32, -0.62, 0), (0.32, 0.62, rnd.uniform(0.28, 0.36)), "stone", skip=("-z",))
            moved(p, s, m)
        s = len(p.bm.verts)
        p.box((-0.32, -0.62, 0), (0.32, 0.62, 0.32), "stone")
        moved(p, s, Matrix.Translation((2.9, -1.6, 0.22)) @ rotz(35) @ roty(-22))
        for x in (-2.35, 2.35):  # the windlass posts, braced into the ground
            beam(p, (x, 0, 0), (x + rnd.uniform(-0.08, 0.08), 0, 5.7), 0.42, 0.42, "plank")
            beam(p, (x * 1.32, 0, 0), (x, 0, 2.2), 0.24, 0.24, "plank")
        beam(p, (-2.6, 0, 5.6), (2.6, 0, 5.6), 0.36, 0.4, "plank")  # the head beam
        s = len(p.bm.verts)
        p.cylinder((0, 0, 0), 0.32, 4.4, "plank", seg=8)  # the roller on its axle, along x
        moved(p, s, Matrix.Translation((-2.2, 0, 4.3)) @ roty(90))
        beam(p, (2.6, 0, 4.3), (2.95, 0, 4.3), 0.1, 0.1, "iron")  # the crank
        beam(p, (2.95, 0, 4.3), (2.95, 0, 3.4), 0.1, 0.1, "iron")
        beam(p, (2.95, 0, 3.4), (3.3, 0, 3.4), 0.1, 0.1, "iron")
        for k in range(5):  # the chain hanging from the roller into the shaft
            z = 3.95 - k * 0.42
            beam(p, (0.4, 0, z), (0.4 + rnd.uniform(-0.03, 0.03), 0.02 * (k % 2), z - 0.38), 0.08, 0.08, "iron")
        # the roof: one side's boards on the ridge, the other side gone but for a board hanging off a rafter
        for sgn in (-1, 1):
            beam(p, (-2.5, 0, 6.6), (-2.5, sgn * 1.5, 5.75), 0.18, 0.25, "plank")
            beam(p, (2.5, 0, 6.6), (2.5, sgn * 1.5, 5.75), 0.18, 0.25, "plank")
        beam(p, (-2.7, 0, 6.65), (2.7, 0, 6.65), 0.22, 0.22, "plank")
        for k in range(4):
            if k == 2:
                continue
            y0 = -0.05 - k * 0.36
            z = 6.6 - (k * 0.36 + 0.18) * 0.57
            beam(p, (-2.9, y0 - 0.16, z + 0.12), (2.9 - rnd.uniform(0, 0.5), y0 - 0.16, z + 0.12), 0.34, 0.07,
                 "plank", up=Vector((0, 0.5, 0.86)))
        beam(p, (2.5, 1.4, 5.8), (2.7, 1.9, 4.2), 0.34, 0.07, "plank")
        # the lid: two rotten planks across the back of the shaft, a third slid down inside it
        for y in (0.55, 1.0):
            p.box((-1.7, y - 0.2, H + 0.3), (1.6 - rnd.uniform(0, 0.4), y + 0.2, H + 0.42), "plank",
                  rot=rotz(rnd.uniform(-4, 4)))
        beam(p, (-1.2, -0.3, H + 0.3), (0.9, -0.5, 1.2), 0.38, 0.12, "plank")
    GROUNDS_INFO[name] = {"cover": None if lite else [[0, 1.3, 0, 3.2, 2.6, 3.2]]}
    return p.finish()


def wheel(p, rnd, r, broken=()):
    """A cart wheel in the x-z plane at the origin, its axis along y: iron tyre, twelve spokes, the hub."""
    seg = 18
    pts = [Vector((r * math.cos(2 * math.pi * k / seg), 0, r * math.sin(2 * math.pi * k / seg))) for k in range(seg + 1)]
    tube(p, pts, [0.2] * (seg + 1), "iron", 4, rnd)
    s = len(p.bm.verts)
    p.cylinder((0, 0, -0.45), 0.42, 0.9, "plank", seg=8)
    moved(p, s, rotx(90))
    for k in range(12):
        if k in broken:
            continue
        a = 2 * math.pi * (k + 0.5) / 12
        d = Vector((math.cos(a), 0, math.sin(a)))
        beam(p, d * 0.4, d * (r - 0.12), 0.16, 0.1, "plank", up=Vector((0, 1, 0)))


def cart(name, lite):
    """A two-wheeled farm cart broken down in the grass: one wheel gone, so it lies over on its axle end
    and its shafts, a side board gone, the left shaft snapped, the lost wheel flat in the grass beside it."""
    rnd = random.Random(6409)
    p = Piece(name)
    Rw = 2.1
    pose = Matrix.Translation((0, 0.4, 1.25)) @ roty(18) @ rotx(9)  # lies over to the right, nose down
    start = len(p.bm.verts)
    if lite:
        p.box((-1.9, -3.2, 0), (1.9, 2.8, 1.5), "plank")
        beam(p, (-1.5, -3.2, 0.1), (-1.4, -9.0, -0.2), 0.3, 0.3, "plank")
        beam(p, (1.5, -3.2, 0.1), (1.4, -9.0, -0.2), 0.3, 0.3, "plank")
        s = len(p.bm.verts)
        p.cylinder((0, 0, -0.15), Rw, 0.3, "plank", seg=8)
        moved(p, s, Matrix.Translation((-2.45, 0.6, -0.3)) @ rotx(90))
        moved(p, start, pose)
        s = len(p.bm.verts)
        p.cylinder((0, 0, 0), Rw, 0.3, "plank", seg=8)
        moved(p, s, Matrix.Translation((4.4, 1.2, 0.05)) @ roty(6))
    else:
        for k in range(7):  # the floor boards
            x0 = -1.9 + k * 3.8 / 7
            p.box((x0 + 0.02, -3.2 + rnd.uniform(0, 0.15), 0), (x0 + 3.8 / 7 - 0.03, 2.8, 0.14), "plank")
        for x in (-1.5, 1.5):  # under-frame
            p.box((x - 0.2, -3.4, -0.35), (x + 0.2, 3.0, 0.0), "plank")
        for sgn in (-1, 1):  # side boards and their standards
            for k, z in enumerate((0.15, 0.62, 1.09)):
                if sgn == 1 and k == 1:
                    continue  # gone
                y_end = 1.2 if (sgn == 1 and k == 2) else 2.8
                p.box((sgn * 1.9 - 0.07, -3.2, z), (sgn * 1.9 + 0.07, y_end, z + 0.42), "plank")
            for y in (-2.9, -0.4, 2.2):
                p.box((sgn * 2.02 - 0.08, y - 0.12, -0.3), (sgn * 2.02 + 0.08, y + 0.12, 1.6), "plank")
        p.box((-1.95, -3.35, 0), (1.95, -3.2, 1.9), "plank")  # the headboard
        beam(p, (-1.5, -3.3, 0.0), (-1.45, -6.2, -0.1), 0.3, 0.32, "plank")  # the left shaft, snapped
        beam(p, (1.5, -3.3, 0.0), (1.4, -9.0, -0.25), 0.3, 0.32, "plank")
        beam(p, (-2.45, 0.6, -0.3), (2.3, 0.6, -0.3), 0.32, 0.32, "plank")  # the axle
        s = len(p.bm.verts)
        wheel(p, rnd, Rw)
        moved(p, s, Matrix.Translation((-2.45, 0.6, -0.3)))
        moved(p, start, pose)
        beam(p, (-2.0, -7.6, 0.2), (-1.3, -10.6, 0.15), 0.3, 0.32, "plank")  # the snapped shaft's end
        s = len(p.bm.verts)
        wheel(p, rnd, Rw, broken=(2, 3, 8))  # the lost wheel, lying in the grass
        moved(p, s, Matrix.Translation((4.4, 1.2, 0.22)) @ roty(6) @ rotx(90))
    GROUNDS_INFO[name] = {"cover": None if lite else [[0, 1.4, -0.2, 4.0, 2.2, 6.0]]}
    return p.finish()


def log(p, a, b, r, sides):
    """A cut log from a to b: bark round it, pale end grain at both ends."""
    a, b = Vector(a), Vector(b)
    tube(p, [a, b], [r, r * 0.97], "t_bark", sides, random.Random(int(r * 1000)), cap="t_dead")
    d = (b - a).normalized()
    n = perp(d)
    bi = d.cross(n)
    bm = p.bm
    ring_ = [bm.verts.new(a + (n * math.cos(2 * math.pi * k / sides) + bi * math.sin(2 * math.pi * k / sides)) * r * 0.99)
             for k in range(sides)]
    f = bm.faces.new(ring_)
    bm.normal_update()
    if f.normal.dot(d) > 0:
        f.normal_flip()
    p._map_face(f, "t_dead", PX)


def woodpile(name, lite):
    """A woodpile: logs stacked between stakes, green with moss on top, the end of it slumped and tumbled."""
    rnd = random.Random(6511)
    p = Piece(name)
    L, D = 8.0, 1.8
    if lite:
        for row in range(3):
            for k in range(4):
                x = -L / 2 + 1.0 + k * 2.0 + (row % 2) * 0.6
                log(p, (x, -D / 2, 0.55 + row * 1.0), (x, D / 2, 0.55 + row * 1.0), 0.55, 5)
    else:
        for x in (-L / 2 - 0.2, L / 2 + 0.2):  # stakes
            tube(p, [Vector((x, 0, 0)), Vector((x + rnd.uniform(-0.2, 0.2), 0, 4.4))], [0.16, 0.12], "t_bark", 5, rnd,
                 tip=True)
        for y in (-0.5, 0.5):  # bearers
            log(p, (-L / 2, y, 0.18), (L / 2, y, 0.18), 0.18, 5)
        z = 0.36
        rows = 7
        for row in range(rows):
            x = -L / 2 + 0.25
            while x < L / 2 - 0.25:
                r = rnd.uniform(0.2, 0.34)
                if x + 2 * r > L / 2 - 0.2:
                    break
                skip = (row == rows - 1 and rnd.random() < 0.45) or (row >= rows - 2 and x > L / 2 - 1.6)
                if not skip:
                    yo = rnd.uniform(-0.12, 0.12)
                    zo = rnd.uniform(-0.06, 0.06)
                    log(p, (x + r, -D / 2 + yo + rnd.uniform(-0.2, 0.1), z + r + zo),
                        (x + r + rnd.uniform(-0.12, 0.12), D / 2 + yo + rnd.uniform(-0.1, 0.25), z + r - zo), r, 8)
                x += 2 * r + 0.02
            z += 0.52
        for k in range(6):  # tumbled off the slumped end into the grass
            r = rnd.uniform(0.2, 0.32)
            a = Vector((L / 2 - 0.6 + rnd.uniform(0, 1.6), rnd.uniform(-1.6, 0.6), r))
            ang = rnd.uniform(0, 6.28)
            d = Vector((math.cos(ang), math.sin(ang), 0.15 * rnd.random())).normalized()
            log(p, a, a + d * D, r, 7)
        for k in range(10):  # moss on the top logs
            at = Vector((rnd.uniform(-L / 2 + 0.4, L / 2 - 2.0), rnd.uniform(-D / 2, D / 2), z + 0.02))
            leaf(p, at, Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), 0.01)), UP, rnd.uniform(0.5, 0.9), "t_bleaf", "oval")
    GROUNDS_INFO[name] = {"cover": None if lite else [[0, 2.0, 0, L - 0.6, 3.8, D - 0.2]], "atlas": "Trees"}
    return p.finish()


def field_wall(name, lite):
    """A dry-stone field wall gone over in the middle: two standing lengths, battered, a few cope stones left
    on edge, and between them a breach of stones spilled out across the grass."""
    rnd = random.Random(6613)
    p = Piece(name)
    runs = [(-9.0, -2.2, 4.2), (3.4, 9.0, 3.4)]
    if lite:
        for x0, x1, h in runs:
            p.box((x0, -1.0, 0), (x1, 1.0, h), "stone")
        for k in range(8):
            x = rnd.uniform(-2.4, 3.6)
            y = rnd.uniform(-2.0, 2.0)
            p.box((x - 0.6, y - 0.4, 0), (x + 0.6, y + 0.4, 0.5), "stone", skip=("-z",))
    else:
        for x0, x1, h in runs:
            p.box((x0 + 0.3, -0.55, 0), (x1 - 0.3, 0.55, h - 0.6), "dark")  # the hearting, dark between stones
            z = 0.0
            course = 0
            while z < h - 0.6:
                ch = rnd.uniform(0.3, 0.6)
                half = 1.0 - 0.4 * z / h  # the batter
                x = x0 + (rnd.uniform(0, 0.5) if course % 2 else 0.0)
                # the inner ends are ragged where the wall has come down
                end0 = x0 if x0 < -8 else x0 + (z / h) * rnd.uniform(0.6, 2.2)
                end1 = x1 if x1 > 8 else x1 - (z / h) * rnd.uniform(0.6, 2.2)
                x = max(x, end0)
                while x < end1 - 0.3:
                    ln = min(rnd.uniform(0.45, 1.7), end1 - x)
                    for sgn in (-1, 1):  # two faces, each stone set in or out a little and its own height
                        y_out = sgn * (half + rnd.uniform(-0.12, 0.08))
                        y_in = sgn * (half - 0.55)
                        top = z + ch * rnd.uniform(0.7, 1.0) - 0.03
                        stone(p, rnd, (x + 0.04, min(y_in, y_out), z), (x + ln - 0.04, max(y_in, y_out), top), tilt=7)
                    x += ln
                z += ch
                course += 1
            x = x0 + 0.2
            while x < x1 - 0.4:  # cope stones on edge, a good few gone, none near the breach
                w = rnd.uniform(0.25, 0.4)
                keep = (x < x1 - 2.5) if x0 < -8 else (x > x0 + 2.5)
                if keep and rnd.random() < 0.6:
                    stone(p, rnd, (x, -0.6, z), (x + w, 0.6, z + rnd.uniform(0.6, 0.9)), tilt=9)
                x += w + 0.04
        for k in range(26):  # the breach: stones spilled both ways, thinning out
            x = rnd.uniform(-3.4, 4.6)
            y = rnd.gauss(0, 1.1)
            ln = rnd.uniform(0.6, 1.3)
            stone(p, rnd, (x, y - 0.3, 0), (x + ln, y + 0.3, rnd.uniform(0.35, 0.55)), tilt=18)
        for k in range(4):  # the breach's bottom course still in place
            x = -2.2 + k * 1.4
            stone(p, rnd, (x, -0.9, 0), (x + 1.3, 0.9, 0.5))
    GROUNDS_INFO[name] = {"cover": None if lite else [[-5.6, 1.9, 0, 6.2, 3.8, 1.6], [6.2, 1.5, 0, 4.6, 3.0, 1.4]]}
    return p.finish()


def fence_down(name, lite):
    """A post-and-rail fence gone over: posts leaning every way, one snapped, one flat, rails hanging from
    the ones still up and lying in the grass."""
    rnd = random.Random(6717)
    p = Piece(name)
    xs = (-7.0, -3.5, 0.0, 3.5, 7.0)
    leans = (Vector((0.05, 0.0, 1)), Vector((0.1, 0.27, 1)), Vector((0, 0, 1)), Vector((-0.2, -0.6, 1)),
             Vector((1, 0.15, 0.08)))
    hs = (4.2, 4.2, 1.4, 4.2, 4.2)
    tops = []
    w = 0.28 if lite else 0.34
    for x, d, h in zip(xs, leans, hs):
        d = d.normalized()
        base = Vector((x, 0, -0.3 if d.z > 0.5 else 0.15))
        beam(p, base, base + d * h, w, w, "plank")
        tops.append((base, d, h))
    if not lite:
        beam(p, (0.4, 0.6, 0.18), (1.2, 3.2, 0.12), w, w, "plank")  # the snapped post's top in the grass
    for i in range(4):
        (b0, d0, h0), (b1, d1, h1) = tops[i], tops[i + 1]
        for k, rh in enumerate((1.7, 3.4)):
            if lite and k == 0:
                continue
            a = b0 + d0 * rh if h0 > rh and d0.z > 0.5 else None
            c = b1 + d1 * rh if h1 > rh and d1.z > 0.5 else None
            if a is None and c is None:
                if not lite:  # both ends down: the rail lies in the grass
                    y = rnd.uniform(-1.4, 1.4)
                    beam(p, (b0.x + 0.4, y, 0.12), (b1.x - 0.3, y + rnd.uniform(-0.8, 0.8), 0.1), 0.45, 0.15, "plank")
                continue
            if a is None:
                a = Vector((b0.x + 0.6, rnd.uniform(-0.8, 0.8), 0.1))
            if c is None:
                c = Vector((b1.x - 0.6, rnd.uniform(-0.8, 0.8), 0.1))
            if not lite and rnd.random() < 0.25:  # snapped: one half hangs to the grass, the other is gone
                m = a.lerp(c, rnd.uniform(0.4, 0.6))
                beam(p, a, Vector((m.x, m.y, 0.1)), 0.45, 0.15, "plank")
                continue
            beam(p, a, c, 0.45, 0.15, "plank")
    GROUNDS_INFO[name] = {"cover": None}
    return p.finish()


def chimney_gable(name, lite):
    """All that stands of a cottage: its chimney gable, the breast and the stack still up, the fireplace
    open to the weather, the side walls down to a few courses, rubble over the floor (Tyneham)."""
    rnd = random.Random(6819)
    p = Piece(name)
    if lite:
        p.box((-4.0, -0.8, 0), (-1.8, 0.8, 6.4), "stone")
        p.box((1.8, -0.8, 0), (4.0, 0.8, 3.6), "stone")
        p.box((-1.8, -0.8, 0), (1.8, 1.8, 11.0), "stone")
        p.box((-1.3, -0.4, 11.0), (1.3, 1.6, 15.6), "brick")
        p.cylinder((0.4, 0.6, 15.6), 0.35, 1.2, "pot", seg=6)
        p.quad([(-1.2, 1.82, 0.0), (1.2, 1.82, 0.0), (1.2, 1.82, 2.8), (-1.2, 1.82, 2.8)], "dark")
        p.box((-4.0, 0.8, 0), (-2.6, 5.0, 2.2), "stone")
        p.box((2.6, 0.8, 0), (4.0, 4.0, 1.0), "stone")
    else:
        p.box((-3.6, -0.5, 0), (3.6, 0.5, 2.8), "dark")  # the core, dark between stones
        p.box((-3.4, -0.5, 2.8), (-1.0, 0.5, 6.2), "dark")
        p.box((-1.5, -0.5, 2.8), (1.5, 1.4, 10.4), "dark")
        p.box((-1.2, 0.3, 0), (1.2, 1.6, 2.8), "dark")  # the fireplace's back

        def course_row(x0, x1, y0, y1, z, ch, gap=None):
            x = x0
            while x < x1 - 0.2:
                ln = min(rnd.uniform(0.6, 1.6), x1 - x)
                top = z + ch * rnd.uniform(0.75, 1.0) - 0.03
                out = rnd.uniform(-0.1, 0.06)
                if gap and x + ln > gap[0] and x < gap[1]:
                    if x < gap[0] - 0.2:
                        stone(p, rnd, (x + 0.04, y0 - out, z), (gap[0] - 0.04, y1 + out, top), tilt=4)
                    x = gap[1]
                    continue
                stone(p, rnd, (x + 0.04, y0 - out, z), (x + ln - 0.04, y1 + out, top), tilt=4)
                x += ln
        z = 0.0
        while z < 11.0:
            # the gable: its left half still climbs the old roof line toward the stack; the right half has
            # come down to a ragged edge a little over head height
            ch = rnd.uniform(0.45, 0.8)
            left = -4.0 + max(0.0, z - 4.8) * 0.62 + rnd.uniform(0.0, 0.35)
            right = 4.0 - (0.0 if z < 3.0 else (z - 3.0) * 1.1 + rnd.uniform(0.0, 0.6))
            if left < -1.8:
                course_row(left, -1.8, -0.8, 0.8, z, ch)
            if right > 1.8:
                course_row(1.8, right, -0.8, 0.8, z, ch)
            course_row(-1.8, 1.8, -0.8, 0.8, z, ch)
            # the breast on the inner face, with the fireplace through it
            course_row(-1.8, 1.8, 0.8, 1.8, z, ch, gap=(-1.2, 1.2) if z < 2.8 else None)
            z += ch
        beam(p, (-1.5, 1.3, 3.0), (1.5, 1.3, 3.0), 1.0, 0.45, "stone")  # the lintel
        p.box((-1.3, -0.4, z), (1.3, 1.6, z + 4.0), "brick")  # the brick stack
        p.box((-1.5, -0.6, z + 4.0), (1.5, 1.8, z + 4.4), "brick")  # its oversailing course
        p.box((-1.3, -0.4, z + 4.4), (1.3, 1.6, z + 4.7), "brick")
        p.cylinder((0.5, 0.6, z + 4.7), 0.38, 1.6, "pot", seg=10, r_top=0.3)
        p.cylinder((-0.5, 0.6, z + 4.7), 0.36, 0.5, "pot", seg=10)  # its neighbour, broken off short
        for x0, x1, h in ((-4.0, -2.6, 2.4), (2.6, 4.0, 1.1)):  # the side walls, down to a few courses
            zz = 0.0
            while zz < h:
                ch = rnd.uniform(0.55, 0.75)
                yy = 0.8
                end = (5.0 - zz * 0.9 + rnd.uniform(-0.5, 0.5)) if x0 < 0 else (4.0 - zz * 1.5)
                while yy < end:
                    ln = min(rnd.uniform(0.9, 1.6), end - yy)
                    stone(p, rnd, (x0 + 0.03, yy + 0.03, zz), (x1 - 0.03, yy + ln - 0.03, zz + ch - 0.03))
                    yy += ln
                zz += ch
        for k in range(18):  # rubble over the floor, under the grass
            x = rnd.uniform(-2.4, 2.4)
            y = rnd.uniform(2.0, 5.0)
            ln = rnd.uniform(0.6, 1.3)
            stone(p, rnd, (x, y - 0.3, 0), (x + ln, y + 0.3, rnd.uniform(0.3, 0.6)), tilt=20)
    GROUNDS_INFO[name] = {"cover": None if lite else [[-0.9, 3.2, 0.3, 5.4, 6.4, 1.4], [2.6, 1.6, 0, 2.2, 3.2, 1.4],
                                                      [-3.3, 1.1, 2.9, 1.2, 2.2, 3.6]]}
    return p.finish()


def brash(name, lite):
    """A brash heap: lopped limbs and twigs thrown in a pile under the dead trees, bleached and grey, bramble
    coming up through it."""
    rnd = random.Random(6923)
    p = Piece(name)
    surface = mass(p, (0, 0, 0.55), (1.9, 1.2, 0.6), 1 if lite else 3, "t_dark", 6923, e=2.4, amp=0.35, ragged=0.2,
                   taper=0.2)
    cards(p, rnd, [sv for sv in surface if sv[1].z > 0.3][::2], 5 if lite else 30, 1.6 if lite else 1.0, "t_bramble")
    for k in range(4 if lite else 44):
        a = rnd.uniform(0, 2 * math.pi)
        r0 = rnd.uniform(0.0, 1.6)
        start = Vector((math.cos(a) * r0 * 1.4, math.sin(a) * r0, rnd.uniform(0.1, 1.5)))
        b_ = a + math.pi / 2 + rnd.uniform(-0.6, 0.6)  # thrown across the heap, not out of it
        d = Vector((math.cos(b_), math.sin(b_), rnd.uniform(-0.12, 0.12)))
        d.normalize()
        ln = rnd.uniform(1.6, 3.6)
        mid = start + bend(rnd, d, 0.2, 0.0) * ln * 0.5
        end = mid + bend(rnd, d, 0.25, -0.05) * ln * 0.5
        end.z = max(0.05, end.z)
        r = rnd.uniform(0.06, 0.14)
        tube(p, [start, mid, end], [r, r * 0.7, r * 0.3], "t_dead" if rnd.random() < 0.7 else "t_twig",
             3 if lite else 4, rnd, tip=True)
        if not lite and rnd.random() < 0.6:
            sd = turn_from(d, math.radians(rnd.uniform(25, 50)), rnd.uniform(0, 6.28))
            tube(p, [mid, mid + sd * rnd.uniform(0.6, 1.4)], [r * 0.5, r * 0.2], "t_twig", 3, rnd, tip=True)
    # too low to hide anyone standing: dressing, no sight box
    GROUNDS_INFO[name] = {"cover": None, "atlas": "Trees"}
    return p.finish()


for fn, q in ((privy, "Privy"), (shelter, "FieldShelter"), (well, "Well"), (cart, "Cart"), (woodpile, "Woodpile"),
              (field_wall, "FieldWall"), (fence_down, "FenceDown"), (chimney_gable, "ChimneyGable"),
              (brash, "Brash")):
    pieces[q] = fn(q, lite=False)
    pieces[q + "Lite"] = fn(q + "Lite", lite=True)
    TREE_INFO[q] = {"drawn": [1, 1, 1], "detail": True}
    TREE_INFO[q + "Lite"] = {"drawn": [1, 1, 1], "fallback": True}
    if GROUNDS_INFO[q]["cover"]:
        TREE_INFO[q]["cover"] = [[round(v, 3) for v in b] for b in GROUNDS_INFO[q]["cover"]]
    if GROUNDS_INFO[q + "Lite"].get("atlas"):
        TREE_INFO[q]["atlas"] = TREE_INFO[q + "Lite"]["atlas"] = "Trees"
        TREE_PIECES.add(q)
        TREE_PIECES.add(q + "Lite")
# the stalking grounds' bramble clumps (11-21): the thicket's build, smaller and lighter, repeated round the grounds
pieces["Bramble"], pieces["BrambleLite"] = thicket("Bramble", "BrambleLite", 5321, a=3.2, b=2.6, height=5.6,
                                                   n_cards=(170, 14), n_canes=(12, 4))
# the dead trees that stand in clumps out on the grounds: a Hollow cannot see through their trunks
for n, R, lx, ly in (("Snag", 0.85, 0, 0), ("BirchDead", 0.45, 0, 0), ("PoplarDead", 0.8, 0, 0),
                     ("OakDeadB", 1.0, 0.12, 0.04)):
    TREE_INFO[n]["cover"] = [[round(lx * 3.8, 2), 3.8, round(ly * 3.8, 2), round(1.5 * R, 2), 6.4, round(1.5 * R, 2)]]
TREE_INFO.update({
    "Plinth": {"detail": True}, "Cornice": {"detail": True}, "CorniceCorner": {"detail": True},
    "CorniceLite": {"fallback": True}, "CorniceCornerLite": {"fallback": True}, "QuoinRustic": {"detail": True},
    "Corbel": {"detail": True}, "CabinScreen": {"detail": True}, "CabinScreenLite": {"fallback": True},
})

# Drawn with the wall's outside toward +y; turned into the proper Roblox frame (X along, Y up, Z out of the
# wall = Blender x, z, -y, the preview renderer's mapping) by mirroring y. The mapping is then a rotation, so
# a wrong guess about the importer can only turn a piece round, never mirror it (Config/VillageKit.ImportTurn).
for ob in pieces.values():
    ob.data.transform(Matrix.Scale(-1, 4, Vector((0, 1, 0))))
    ob.data.flip_normals()

tris = {}
for name, ob in pieces.items():
    tris[name] = sum(len(poly.vertices) - 2 for poly in ob.data.polygons)

# one material for everything: the atlas
mat = bpy.data.materials.new("VillageAtlas")
mat.use_nodes = True
nt = mat.node_tree
bsdf = nt.nodes["Principled BSDF"]
tex = nt.nodes.new("ShaderNodeTexImage")
tex.image = bpy.data.images.load(ATLAS)
tex.interpolation = "Closest" if False else "Linear"
nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
bsdf.inputs["Roughness"].default_value = 0.85
tmat = bpy.data.materials.new("TreeAtlas")  # the trees, hedges and thickets: their own atlas
tmat.use_nodes = True
ttex = tmat.node_tree.nodes.new("ShaderNodeTexImage")
ttex.image = bpy.data.images.load(TREE_ATLAS)
tmat.node_tree.links.new(ttex.outputs["Color"], tmat.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
tmat.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.9
tmat.node_tree.nodes["Principled BSDF"].inputs["Specular IOR Level"].default_value = 0.15  # leaves and bark: matte
for name, ob in pieces.items():
    ob.data.materials.append(tmat if name in TREE_PIECES else mat)

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "VillageKit.blend"))

if PREVIEW:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 24
    scene.cycles.device = "CPU"
    scene.render.resolution_x, scene.render.resolution_y = 1600, 900
    scene.render.resolution_percentage = 50
    layout = {  # name: (location, turn about the vertical in degrees)
        "Sash": ((15, 0, 3.4), 0), "SashBrick": ((9, 0, 3.4), 0), "Boards": ((3, 0, 3.4), 0),
        "DoorCase": ((-5, 0, 0), 0), "Quoin": ((-20, 0, 0), -90), "DownPipe": ((-12, 0, 0), 0),
        "Gutter": ((12, 0, 12), 0), "ChimneyA": ((3, 0.5, 12), 0), "ChimneyB": ((-9, 0.5, 12), 0),
        "RoofSlate": ((30, -2, 5), 180), "RoofIron": ((-31, -2, 5), 180),
        "WeedsGrass": ((6, -1.2, 0), 0), "WeedsDock": ((-1.5, -1.4, 0), 0),
        "PorchHood": ((-5, 0, 9.6), 0), "Dormer": ((22, -2, 13), 0), "BargeSlate": ((-28, -1, 13), 0),
        "BargeIron": ((38, -1, 14), 0), "Valance": ((12, -3, 20), 0),
        "IvyCorner": ((-19.4, 0, 0), 0), "IvyTall": ((10, 0, 0), 0), "IvyFoot": ((-12, 0, 0), 0),
    }
    for name in TREE_PIECES:
        pieces[name].hide_render = True
    for name, (loc, turn_deg) in layout.items():
        ob = pieces[name]
        ob.location = loc
        ob.rotation_euler = (0, 0, math.radians(turn_deg))
    ground = Piece("Ground")
    ground.box((-45, -20, -0.5), (45, 10, 0), "grass", skip=())
    gob = ground.finish()
    gob.data.materials.append(mat)
    # a brick backing wall with the openings cut, so the wall-mounted pieces read as they will; its
    # own tiled brick material (the atlas region repeated at 40 px a stud), dark rooms behind
    holes = [(13, 17, 3.4, 8.4), (7, 11, 3.4, 8.4), (1, 5, 3.4, 8.4), (-8, -2, 0, 9)]
    wall = Piece("Backing")
    xs = sorted({-20, 20} | {h[0] for h in holes} | {h[1] for h in holes})
    for x0, x1 in zip(xs, xs[1:]):
        hole = next((h for h in holes if h[0] == x0 and h[1] == x1), None)
        spans = [(0, 12)] if hole is None else [(0, hole[2]), (hole[3], 12)]
        for z0, z1 in spans:
            if z1 > z0:
                wall.box((x0, 0.0, z0), (x1, 1.0, z1), "brick", skip=("+y",))
    wall.box((-20, 5.5, 0), (20, 6, 12), "dark", skip=())
    wob = wall.finish()
    wm = bpy.data.materials.new("Backing")
    wm.use_nodes = True
    wn = wm.node_tree
    wt = wn.nodes.new("ShaderNodeTexImage")
    wt.image = tex.image
    tc = wn.nodes.new("ShaderNodeTexCoord")
    mp = wn.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (1 / 12.8, 1, 1 / 6.4)
    wn.links.new(tc.outputs["Object"], mp.inputs["Vector"])
    sep = wn.nodes.new("ShaderNodeSeparateXYZ")
    wn.links.new(mp.outputs["Vector"], sep.inputs["Vector"])
    # x, z of the wall into the brick region (0..0.5 across, 0.75..1 up), repeated
    fx = wn.nodes.new("ShaderNodeMath"); fx.operation = "FRACT"
    fz = wn.nodes.new("ShaderNodeMath"); fz.operation = "FRACT"
    wn.links.new(sep.outputs["X"], fx.inputs[0])
    zs = wn.nodes.new("ShaderNodeMath"); zs.operation = "MULTIPLY"; zs.inputs[1].default_value = 1.0
    wn.links.new(sep.outputs["Z"], zs.inputs[0])
    wn.links.new(zs.outputs[0], fz.inputs[0])
    ux = wn.nodes.new("ShaderNodeMath"); ux.operation = "MULTIPLY"; ux.inputs[1].default_value = 0.5
    wn.links.new(fx.outputs[0], ux.inputs[0])
    vz = wn.nodes.new("ShaderNodeMath"); vz.operation = "MULTIPLY_ADD"; vz.inputs[1].default_value = 0.25; vz.inputs[2].default_value = 0.75
    wn.links.new(fz.outputs[0], vz.inputs[0])
    cmb = wn.nodes.new("ShaderNodeCombineXYZ")
    wn.links.new(ux.outputs[0], cmb.inputs["X"])
    wn.links.new(vz.outputs[0], cmb.inputs["Y"])
    wn.links.new(cmb.outputs["Vector"], wt.inputs["Vector"])
    wn.links.new(wt.outputs["Color"], wn.nodes["Principled BSDF"].inputs["Base Color"])
    wob.data.materials.append(wm)
    world = bpy.data.worlds.new("W")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.5, 0.55, 0.62, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.6
    scene.world = world
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    scene.collection.objects.link(cam)
    cam.location = (0, -62, 13)
    cam.rotation_euler = (math.radians(86), 0, 0)
    cam.data.lens = 32
    scene.camera = cam
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3.0
    sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(-30))
    scene.collection.objects.link(sun)
    scene.render.filepath = os.path.join(OUT, "kit-sheet.png")
    bpy.ops.render.render(write_still=True)
    cam.location = (8, -17, 6.5)
    cam.rotation_euler = (math.radians(88), 0, 0)
    cam.data.lens = 30
    scene.render.filepath = os.path.join(OUT, "kit-close.png")
    bpy.ops.render.render(write_still=True)
    # the trees, hedges and thickets in a row, Quality in front and the phone version behind
    for name in pieces:
        pieces[name].hide_render = name not in TREE_PIECES
    wob.hide_render = True
    row = ["OakDeadA", "OakDeadB", "OakStag", "PoplarDead", "PineDead", "PineDying", "BirchDead", "Snag", "SaplingA",
           "SaplingB", "Hedge", "Thicket"]
    x = -100.0
    for name in row:
        span = {"Hedge": 13, "Thicket": 10, "SaplingA": 5, "SaplingB": 5, "BirchDead": 9, "Snag": 11, "PineDead": 11,
                "PineDying": 11}.get(name, 17)
        x += span / 2
        pieces[name].location = (x, -6, 0)
        lite = name + "Lite"
        if lite in pieces:
            pieces[lite].location = (x, 34, 0)
        x += span / 2 + 1.5
    for name in TREE_PIECES:
        if pieces[name].location.length == 0:
            pieces[name].hide_render = True
    gob.scale = (1.6, 3.0, 1)
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.62, 0.66, 0.72, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.9
    cam.location = (-18, -150, 18)
    cam.rotation_euler = (math.radians(84), 0, 0)
    cam.data.lens = 30
    scene.render.filepath = os.path.join(OUT, "tree-sheet.png")
    bpy.ops.render.render(write_still=True)
    cam.location = (-38, -40, 7)
    cam.rotation_euler = (math.radians(82), 0, math.radians(-8))
    cam.data.lens = 28
    scene.render.filepath = os.path.join(OUT, "tree-close.png")
    bpy.ops.render.render(write_still=True)
    cam.location = (21, -44, 8)
    cam.rotation_euler = (math.radians(80), 0, 0)
    cam.data.lens = 28
    scene.render.filepath = os.path.join(OUT, "tree-close2.png")
    bpy.ops.render.render(write_still=True)
    cam.location = (72, -27, 5.5)
    cam.rotation_euler = (math.radians(84), 0, 0)
    cam.data.lens = 30
    scene.render.filepath = os.path.join(OUT, "cover-close.png")
    bpy.ops.render.render(write_still=True)
    for name in pieces:
        pieces[name].hide_render = False
    bpy.data.objects.remove(wob)
    bpy.data.objects.remove(gob)
    for ob in pieces.values():
        ob.rotation_euler = (0, 0, 0)
    bpy.data.objects.remove(cam)
    bpy.data.objects.remove(sun)

# export: each piece at the origin, centred on its bounding box, turned for the importer
for ob in bpy.data.objects:
    ob.select_set(False)
turn = Matrix.Rotation(math.pi, 4, "Z")
info = {}
for name, ob in pieces.items():
    ob.location = Vector((0, 0, 0))
    corners = [Vector(c) for c in ob.bound_box]
    centre = sum(corners, Vector()) / 8
    lo = Vector((min(c.x for c in corners), min(c.y for c in corners), min(c.z for c in corners)))
    hi = Vector((max(c.x for c in corners), max(c.y for c in corners), max(c.z for c in corners)))
    info[name] = {
        "size": [round(hi.x - lo.x, 3), round(hi.z - lo.z, 3), round(hi.y - lo.y, 3)],
        "centre": [round(centre.x, 3), round(centre.z, 3), round(-centre.y, 3)],
        "tris": tris[name],
    }
    info[name].update(TREE_INFO.get(name, {}))
    ob.data.transform(Matrix.Translation(-centre))
    ob.data.transform(turn)
    ob.select_set(True)
bpy.ops.export_scene.fbx(
    filepath=os.path.join(OUT, "VillageKit.fbx"),
    use_selection=True,
    apply_unit_scale=True,
    apply_scale_options="FBX_SCALE_UNITS",
    axis_forward="-Z",
    axis_up="Y",
    mesh_smooth_type="FACE",
    use_triangles=True,
    path_mode="STRIP",
    embed_textures=False,
)
with open(os.path.join(OUT, "VillageKit.json"), "w") as f:
    json.dump(info, f, indent=1)
print("VILLAGEKIT", sum(tris.values()), tris)
