"""
Station kit for Last Train Out (fix pass part 3), built headless:

    blender --background --factory-startup --python tools/stationkit/build_kit.py -- <out_dir> [preview.png] [--only=Name] [--bake=<dir>]

--only=Name exports that one piece to <out_dir>/<Name>.fbx and updates only its entry in
StationKit.json (StationKit.fbx and the .blend are left alone), so one piece can be re-uploaded.
--bake=<dir> bakes the edge's full pieces' SurfaceAppearance maps into <dir> (edge_bake.py) and
exports those pieces with white vertex colours and UVs for the maps.

Modular pieces the stations reuse, one object (one MeshPart) each, sized in studs to stand
exactly where the primitive builders put theirs (StationDressing, StructureKit), origin at the
piece's foot centre (moved to the bounding-box centre on export, like the train's meshes), -Z
toward the train:

  GasLamp      the yard lamp: plinth, fluted post, ladder bar, lantern frame and cap
               (its glass stays a Neon primitive, so it glows and carries the light)
  HazardRail   12 studs of the sinkhole edge's rail: post, top and mid rails, painted
               yellow and black in diagonal bands (collision stays on the primitives)
  FencePicket  12 studs of picket fence laid out like StationDressing's primitives (posts every 3
               studs, two rails, a pointed picket per stud clear of the posts) and nothing you
               cannot see (no bottoms, no rail ends, no 0.1-stud picket edges): 122 tris; the
               primitives average 12.2 blocks (146 tris) a tile once gaps and fallen pickets go
  Crate        4 x 4 x 4 plank crate with battens and corner irons
  SignBoard    an enamel name board, 8 wide, on two posts
  WallBrick    a 12 x 12 brick wall module with a window opening, sill and lintel
  RoofSlate    one 12-wide bay of a pitched slate roof (6 deep each side), ridge and rows
  EdgeLipA-C   one 12-stud tile of the sinkhole edge as torn ground (Tuning.StationLook): a heaved
               crest over the rail's line (torn soil in bands, roots, hard broken stone and paving
               thrown up on it), the ground behind tilting toward the hole to a jagged lip, and the
               torn face going down over the drop. A paved and sheer, B turf crumbling, C paved and
               slumped. The foot is the rail's line on the yard's top; the piece hangs below it.
               Painted maps (edge_bake.py) give the full pieces their close-up surface; the Lite
               versions keep vertex colours.

Colours are vertex colours: give each MeshPart a white Color so they show unchanged.
Units: 1 Blender unit = 1 stud. Export follows tools/trainshell/export.py (turned 180 degrees
about the vertical first, because Studio's importer turns it back).
"""

import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
ONLY = next((a.split("=", 1)[1] for a in args if a.startswith("--only=")), None)
BAKE = next((a.split("=", 1)[1] for a in args if a.startswith("--bake=")), None)
args = [a for a in args if not a.startswith("--only=") and not a.startswith("--bake=")]
OUT_DIR = args[0] if args else "."
PREVIEW = args[1] if len(args) > 1 else None


def rgb(r, g, b):
    return (r / 255, g / 255, b / 255, 1.0)


IRON = rgb(36, 38, 42)
IRON_LIGHT = rgb(58, 60, 66)
HAZARD = rgb(226, 182, 58)
HAZARD_DARK = rgb(26, 24, 22)
RED = rgb(170, 40, 32)
PAINT = rgb(184, 190, 192)
WOOD = rgb(104, 78, 54)
WOOD_DARK = rgb(70, 50, 36)
BRICK = rgb(122, 74, 58)
BRICK_DARK = rgb(92, 56, 44)
STONE = rgb(176, 166, 150)
SLATE = rgb(58, 60, 66)
SLATE_DARK = rgb(44, 46, 52)
ENAMEL = rgb(24, 58, 54)
ENAMEL_EDGE = rgb(204, 222, 234)

bpy.ops.wm.read_factory_settings(use_empty=True)
pieces = {}


class Piece:
    """Collects boxes, cylinders and wedges into one bmesh with vertex colours."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.col = self.bm.loops.layers.color.new("Col")

    def _paint(self, faces, color):
        for face in faces:
            for loop in face.loops:
                loop[self.col] = color

    def box(self, size, at, color, rot=(0, 0, 0)):
        geom = bmesh.ops.create_cube(self.bm, size=1.0)
        verts = geom["verts"]
        m = (
            Matrix.Translation(Vector(at))
            @ Matrix.Rotation(math.radians(rot[2]), 4, "Z")
            @ Matrix.Rotation(math.radians(rot[1]), 4, "Y")
            @ Matrix.Rotation(math.radians(rot[0]), 4, "X")
            @ Matrix.Diagonal(Vector((size[0], size[1], size[2], 1)))
        )
        bmesh.ops.transform(self.bm, matrix=m, verts=verts)
        self._paint({f for v in verts for f in v.link_faces}, color)

    def cyl(self, radius, height, at, color, segments=10, axis="Z"):
        geom = bmesh.ops.create_cone(
            self.bm, cap_ends=True, segments=segments, radius1=radius, radius2=radius, depth=height
        )
        verts = geom["verts"]
        rot = Matrix.Identity(4)
        if axis == "X":
            rot = Matrix.Rotation(math.pi / 2, 4, "Y")
        elif axis == "Y":
            rot = Matrix.Rotation(math.pi / 2, 4, "X")
        bmesh.ops.transform(self.bm, matrix=Matrix.Translation(Vector(at)) @ rot, verts=verts)
        self._paint({f for v in verts for f in v.link_faces}, color)

    def cone(self, r1, r2, height, at, color, segments=10):
        geom = bmesh.ops.create_cone(
            self.bm, cap_ends=True, segments=segments, radius1=r1, radius2=r2, depth=height
        )
        verts = geom["verts"]
        bmesh.ops.transform(self.bm, matrix=Matrix.Translation(Vector(at)), verts=verts)
        self._paint({f for v in verts for f in v.link_faces}, color)

    def faces(self, polys, centre, color):
        """Faces from corner lists, each turned to face away from the (convex) solid's centre."""
        made = []
        for poly in polys:
            face = self.bm.faces.new([self.bm.verts.new(Vector(c)) for c in poly])
            face.normal_update()
            if (face.calc_center_median() - Vector(centre)).dot(face.normal) < 0:
                face.normal_flip()
            made.append(face)
        self._paint(made, color)

    def open_box(self, size, at, color, skip=("bottom",)):
        """A box without the faces in `skip` (bottom, top, left, right, front, back)."""
        hx, hy, hz = size[0] / 2, size[1] / 2, size[2] / 2
        x0, x1 = at[0] - hx, at[0] + hx
        y0, y1 = at[1] - hy, at[1] + hy
        z0, z1 = at[2] - hz, at[2] + hz
        sides = {
            "bottom": [(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0)],
            "top": [(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)],
            "left": [(x0, y0, z0), (x0, y1, z0), (x0, y1, z1), (x0, y0, z1)],
            "right": [(x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)],
            "front": [(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)],
            "back": [(x0, y1, z0), (x1, y1, z0), (x1, y1, z1), (x0, y1, z1)],
        }
        self.faces([c for name, c in sides.items() if name not in skip], at, color)

    def picket(self, x, width, height, point, y, depth, z0, color):
        """A flat picket with a pointed top: faces, back and the two slopes, 10 tris (its edges
        are too thin to see)."""
        w = width / 2
        outline = [(x - w, z0), (x + w, z0), (x + w, z0 + height), (x, z0 + height + point), (x - w, z0 + height)]
        y0, y1 = y - depth / 2, y + depth / 2
        polys = [
            [(px, y0, pz) for px, pz in outline],
            [(px, y1, pz) for px, pz in outline],
        ]
        for a, b in ((2, 3), (3, 4)):  # the two slopes
            (ax, az), (bx, bz) = outline[a], outline[b]
            polys.append([(ax, y0, az), (bx, y0, bz), (bx, y1, bz), (ax, y1, az)])
        self.faces(polys, (x, y, z0 + height / 2), color)

    def finish(self):
        mesh = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(mesh)
        self.bm.free()
        ob = bpy.data.objects.new(self.name, mesh)
        bpy.context.scene.collection.objects.link(ob)
        pieces[self.name] = ob
        return ob


# Blender: X along the piece, Y away from the train (Roblox +Z), Z up (Roblox Y).

def gas_lamp():
    p = Piece("GasLamp")
    p.box((1.1, 1.1, 0.6), (0, 0, 0.3), IRON)
    p.box((0.8, 0.8, 0.3), (0, 0, 0.75), IRON_LIGHT)
    p.cyl(0.18, 9.0, (0, 0, 5.1), IRON, segments=12)
    for k in range(4):  # flutes
        a = k * math.pi / 2 + math.pi / 4
        p.box((0.08, 0.08, 6.0), (0.17 * math.cos(a), 0.17 * math.sin(a), 4.2), IRON_LIGHT)
    p.box((1.6, 0.16, 0.16), (0, 0, 8.6), IRON)  # the lamplighter's ladder bar
    for x in (-0.75, 0.75):
        p.cyl(0.1, 0.25, (x, 0, 8.75), IRON, segments=6)
    p.box((1.25, 1.25, 0.25), (0, 0, 9.82), IRON)  # lantern base
    for x in (-0.5, 0.5):  # frame posts round the glass
        for y in (-0.5, 0.5):
            p.box((0.1, 0.1, 1.2), (x, y, 10.55), IRON)
    p.cone(0.95, 0.15, 0.7, (0, 0, 11.5), IRON, segments=4)  # pyramid cap
    p.cyl(0.12, 0.4, (0, 0, 12.0), IRON, segments=6)
    return p.finish()


def hazard_rail():
    p = Piece("HazardRail")
    p.cyl(0.2, 3.6, (0, 0, 1.8), HAZARD, segments=10)
    p.cyl(0.22, 0.5, (0, 0, 2.4), HAZARD_DARK, segments=10)
    # the top rail painted in bands: yellow and black 1.5 studs each
    n = 8
    for k in range(n):
        x = -6 + (k + 0.5) * 12 / n
        p.box((12 / n - 0.02, 0.28, 0.28), (x, 0, 3.4), HAZARD if k % 2 == 0 else HAZARD_DARK)
    p.box((12, 0.22, 0.22), (0, -0.02, 1.7), RED)
    return p.finish()


def shaded(color, k):
    return (color[0] * k, color[1] * k, color[2] * k, 1.0)


def fence_picket():
    # StationDressing.FencePicket's layout for a 12-stud tile and its colours (C.paint, posts
    # 0.92 of it, rails 0.9): 4 posts (10 tris), 2 rails (6), 7 pickets (10) = 122 tris
    p = Piece("FencePicket")
    posts = [-6 + 0.25 + i * 3 for i in range(4)]
    for x in posts:
        p.open_box((0.32, 0.32, 3.4), (x, 0, 1.7), shaded(PAINT, 0.92))
    for z in (1.0, 2.6):
        p.open_box((12, 0.16, 0.24), (0, 0.25, z), shaded(PAINT, 0.9), skip=("bottom", "left", "right"))
    x = -6 + 0.6
    while x < 6 - 0.4:
        if all(abs(px - x) >= 0.36 for px in posts):
            p.picket(x, 0.42, 2.7, 0.3, 0.38, 0.1, 0.08, PAINT)
        x += 1.0
    return p.finish()


def crate():
    p = Piece("Crate")
    for k in range(4):  # planks, a hair apart
        p.box((4.0, 4.0, 0.96), (0, 0, 0.5 + k * 1.0), WOOD if k % 2 == 0 else WOOD_DARK)
    for x in (-1.9, 1.9):  # battens
        for y in (-2.03, 2.03):
            p.box((0.3, 0.12, 4.0), (x, y, 2.0), WOOD_DARK)
    for y in (-2.03, 2.03):
        p.box((3.4, 0.12, 0.3), (0, y, 2.0), WOOD_DARK, rot=(0, 45, 0))
    for x in (-2.0, 2.0):  # corner irons
        for y in (-2.0, 2.0):
            p.box((0.22, 0.22, 0.6), (x, y, 3.7), IRON)
    return p.finish()


def sign_board():
    p = Piece("SignBoard")
    for x in (-3.4, 3.4):
        p.box((0.3, 0.3, 5.8), (x, 0.2, 2.9), IRON)
    p.box((8.0, 0.2, 1.6), (0, 0, 4.9), ENAMEL_EDGE)
    p.box((7.6, 0.24, 1.2), (0, 0, 4.9), ENAMEL)
    return p.finish()


def wall_brick():
    p = Piece("WallBrick")
    # the wall in courses round a window opening (4 wide, sill 3.4, head 8)
    p.box((12, 1.0, 3.4), (0, 0, 1.7), BRICK)
    p.box((4.0, 1.0, 4.6), (-4.0, 0, 5.7), BRICK)
    p.box((4.0, 1.0, 4.6), (4.0, 0, 5.7), BRICK)
    p.box((12, 1.0, 4.0), (0, 0, 10.0), BRICK)
    p.box((4.8, 1.3, 0.35), (0, -0.15, 3.3), STONE)  # sill
    p.box((5.0, 1.1, 0.6), (0, -0.05, 8.3), STONE)  # lintel
    p.box((12.1, 1.15, 0.5), (0, -0.075, 0.25), BRICK_DARK)  # plinth course
    for z in (2.2, 6.6, 11.0):  # string courses
        p.box((12.04, 1.06, 0.18), (0, 0, z), BRICK_DARK)
    return p.finish()


def roof_slate():
    p = Piece("RoofSlate")
    pitch = math.degrees(math.atan2(4.0, 6.0))
    run = math.hypot(6.0, 4.0)
    for side in (-1, 1):
        for k in range(5):  # rows of slates, each lapping the one below
            t = (k + 0.5) / 5
            y = side * (6.0 - t * 6.0)
            z = t * 4.0
            p.box(
                (12.0, run / 5 + 0.25, 0.22),
                (0, y, z + 0.11),
                SLATE if k % 2 == 0 else SLATE_DARK,
                rot=(-side * pitch, 0, 0),
            )
    p.box((12.1, 0.5, 0.5), (0, 0, 4.15), SLATE_DARK)  # ridge
    return p.finish()


def _noise(v, seed, scale):
    return noise.noise(Vector((v.x * scale + seed * 7.1, v.y * scale - seed * 3.3, v.z * scale + seed * 1.7)))


# The sinkhole edge (Tuning.StationLook): one piece per 12-stud edge tile, the ground itself as the
# barrier. Blender: X along the edge, Y away from the train (the rail's line at Y = 0, the yard's
# straight cut at Y = 4.5), Z up from the yard's top.
SOIL_TOP = rgb(40, 34, 28)  # dark topsoil under the turf or the paving's bed
SOIL = rgb(66, 54, 44)  # subsoil
GRAVEL = rgb(88, 80, 70)  # the old road bed: gravel and sand
CLAY = rgb(92, 86, 80)  # grey-brown clay, wet
ROCK = rgb(70, 70, 68)  # rock low in the torn face
ROOT = rgb(78, 60, 44)
TURF = rgb(74, 80, 50)
TURF_DRY = rgb(102, 94, 62)
PAVE = rgb(96, 92, 86)  # setts and flags, worn
FRESH = rgb(100, 96, 90)  # a fresh break in stone


def _n1(x, seed, scale):
    return noise.noise(Vector((x * scale + seed * 7.1, seed * 3.3 + 0.5, 0.37 + seed * 0.11)))


def _tone(c, k):
    return (min(c[0] * k, 1), min(c[1] * k, 1), min(c[2] * k, 1), 1.0)


# the surface each face of an edge piece gets in its painted maps (edge_bake.py)
PAVING, GRASS, SCARP, TORN, STONE_ZONE, ROOT_ZONE, CAP = 0, 1, 2, 3, 4, 5, 6


def _face(p, cos, colour, zone=None):
    face = p.bm.faces.new([p.bm.verts.new(Vector(c)) for c in cos])
    for loop in face.loops:
        loop[p.col] = colour
    face[p.zone] = p.at if zone is None else zone
    return face


def _rubble(p, rnd, at, size, lean, earth=False):
    """A hard broken stone: the convex hull of a few points on a squashed box, every face flat; the
    top worn grey, sheared faces fresh and pale, the underside dark with earth. `earth`: a clod of
    torn soil instead, in the soil's own colours."""
    pts = []
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                pts.append(Vector((sx * size[0] / 2 * rnd.uniform(0.55, 1.0),
                                   sy * size[1] / 2 * rnd.uniform(0.55, 1.0),
                                   sz * size[2] / 2 * rnd.uniform(0.6, 1.0))))
    pts.append(Vector((rnd.uniform(-0.2, 0.2) * size[0], rnd.uniform(-0.2, 0.2) * size[1], size[2] * 0.62)))
    m = Matrix.Translation(Vector(at)) @ Matrix.Rotation(lean[2], 4, "Z") @ Matrix.Rotation(lean[0], 4, "X") @ Matrix.Rotation(lean[1], 4, "Y")
    verts = [p.bm.verts.new(m @ v) for v in pts]
    hull = bmesh.ops.convex_hull(p.bm, input=verts)
    faces = [f for f in hull["geom"] if isinstance(f, bmesh.types.BMFace)]
    for g in hull.get("geom_interior", []) + hull.get("geom_unused", []):
        if isinstance(g, bmesh.types.BMVert) and not g.link_faces:
            p.bm.verts.remove(g)
    bmesh.ops.triangulate(p.bm, faces=faces)
    p.bm.normal_update()
    rot = m.to_3x3().inverted()
    for f in {f for v in verts if v.is_valid for f in v.link_faces}:
        f[p.zone] = SCARP if earth else STONE_ZONE
        n = (rot @ f.normal).normalized()
        if earth:
            c = _tone(SOIL_TOP if n.z > 0.5 else SOIL, rnd.uniform(0.75, 1.0))
        elif n.z > 0.6:
            c = _tone(PAVE, rnd.uniform(0.82, 1.02))
        elif n.z < -0.4:
            c = _tone(SOIL_TOP, 1.0)
        else:
            c = _tone(FRESH if rnd.random() < 0.4 else PAVE, rnd.uniform(0.72, 0.95))
        for loop in f.loops:
            loop[p.col] = c


def _root(p, rnd, base, direction, length, radius, fork=False):
    """A root: a three-sided spike tapering to a point, bending down as it goes; `fork` adds a thinner
    one splitting off halfway."""
    d = Vector(direction).normalized()
    side = d.cross(Vector((0, 0, 1)))
    if side.length < 0.01:
        side = Vector((1, 0, 0))
    side.normalize()
    up = side.cross(d).normalized()
    ring = [Vector(base) + (side * math.cos(a) + up * math.sin(a)) * radius for a in (0, 2.1, 4.2)]
    mid = Vector(base) + d * length * 0.55 + Vector((0, 0, -length * 0.12))
    ring2 = [mid + (r - Vector(base)) * 0.45 for r in ring]
    tip = Vector(base) + d * length + Vector((0, 0, -length * 0.35)) + side * rnd.uniform(-0.2, 0.2)
    c = _tone(ROOT, rnd.uniform(0.8, 1.15))
    for i in range(3):
        j = (i + 1) % 3
        _face(p, [ring[i], ring[j], ring2[j], ring2[i]], c, ROOT_ZONE)
        _face(p, [ring2[i], ring2[j], tip], c, ROOT_ZONE)
    if fork:
        off = side * rnd.choice((-1, 1)) * rnd.uniform(0.5, 0.9)
        _root(p, rnd, mid, d + off + Vector((0, 0, -0.3)), length * rnd.uniform(0.4, 0.6), radius * 0.5)


def edge_lip(name, seed, cover, drop, scarp, lip, flags, lite=False):
    """One tile of torn edge. `cover` "paved" or "turf"; `drop` "sheer", "crumble" or "slump";
    `scarp` the heaved crest's height range over the rail; `lip` the top's height at the far lip.
    `lite`: the phones' version (Performance): the same ground on a coarser grid, without the loose
    stones, flags, roots or curling turf."""
    import random

    rnd = random.Random(seed)
    p = Piece(name)
    p.zone = p.bm.faces.layers.int.new("zone")
    cols = 6 if lite else 12
    xs = [-6.3 + 12.6 * i / cols for i in range(cols + 1)]
    turf = cover == "turf"
    # per column: the scarp's foot and crest, the far lip's reach and height
    foot = [0.1 + 0.45 * _n1(x, seed, 1.1) + rnd.uniform(-0.15, 0.15) for x in xs]
    crest = [scarp[0] + (scarp[1] - scarp[0]) * min(1.0, max(0.0, 0.5 + 1.2 * _n1(x, seed + 1, 0.7))) + rnd.uniform(-0.1, 0.1) for x in xs]
    notch = rnd.randint(2, cols - 2) if cols > 4 else 2  # one place where the crest has broken down
    crest = [max(0.6, c * (0.5 if i == notch else 0.75 if abs(i - notch) == 1 else 1.0)) for i, c in enumerate(crest)]
    # soil bands per column, never level: the bed and the subsoil wander up and down the face
    split = [(0.3 + 0.24 * _n1(x, seed + 4, 1.9) + rnd.uniform(-0.05, 0.05), 0.66 + 0.2 * _n1(x, seed + 5, 1.7) + rnd.uniform(-0.05, 0.05)) for x in xs]
    reach = [max(4.85, 5.4 + 0.9 * _n1(x, seed + 2, 0.5) + rnd.uniform(-0.35, 0.35)) for x in xs]
    edge = [lip + 0.25 * _n1(x, seed + 3, 0.8) for x in xs]
    rows = 3 if lite else 6

    def top_z(i, t):
        # the heaved block tilting toward the hole: high at the crest, down to the lip
        if drop == "crumble":
            s = t ** 0.75
        elif drop == "slump":
            s = min(1.0, t * 1.5) ** 0.9
        else:
            s = t
        return crest[i] + (edge[i] - crest[i]) * s

    def top_y(i, t):
        return foot[i] + 0.18 + (reach[i] - foot[i] - 0.18) * t

    grid = []
    for i, x in enumerate(xs):
        col = []
        for r in range(rows + 1):
            t = r / rows
            y = top_y(i, t)
            z = top_z(i, t)
            if 0 < r < rows:
                z += rnd.uniform(-0.07, 0.07)
            if y < 4.65:
                z = max(z, 0.14)  # never under the yard's own top (it ends straight at 4.5)
            col.append((x, y, z))
        grid.append(col)
    # the top: paving facets each their own tone, or turf with dry and bare patches
    p.at = GRASS if turf else PAVING
    for i in range(cols):
        for r in range(rows):
            quad = [grid[i][r], grid[i + 1][r], grid[i + 1][r + 1], grid[i][r + 1]]
            if turf:
                k = rnd.uniform(0.78, 1.08)
                base = TURF_DRY if _n1(xs[i] + r * 1.7, seed + 9, 0.7) > 0.15 else TURF
                if rnd.random() < 0.1:
                    base = SOIL_TOP
                c = _tone(base, k)
            else:
                c = _tone(PAVE, rnd.uniform(0.7, 1.05))
                if rnd.random() < 0.12:  # a stone gone, earth in the hole
                    c = _tone(SOIL_TOP, 1.1)
            _face(p, [quad[0], quad[3], quad[2]], c)
            _face(p, [quad[0], quad[2], quad[1]], c)
    # the scarp facing the train: torn soil in bands (bed, subsoil, topsoil), leaning back a little
    bands = [GRAVEL if not turf else CLAY, SOIL, SOIL_TOP]
    p.at = SCARP
    bulge = [(rnd.uniform(-0.16, 0.12), rnd.uniform(-0.16, 0.12)) for _ in xs]  # clods pushed out or fallen away
    if not lite:
        # the full piece: a finer face that bulges and slumps, the bands running into each other
        n_rows = 5

        def strata(k, h):
            w = 0.09  # how far one band bleeds into the next
            lo, hi = split[k]
            a = min(1.0, max(0.0, (h - lo + w) / (2 * w)))
            b = min(1.0, max(0.0, (h - hi + w) / (2 * w)))
            c0, c1, c2 = bands
            mixed = [c0[j] * (1 - a) + c1[j] * a for j in range(3)]
            mixed = [mixed[j] * (1 - b) + c2[j] * b for j in range(3)]
            return _tone((*mixed, 1.0), 0.86 + 0.24 * (0.5 + _n1(xs[k] * 1.7 + h * 5, seed + 8, 1.0)))

        face_pts = []
        for k in range(cols + 1):
            col = []
            for j in range(n_rows + 1):
                h = j / n_rows
                z = -0.12 if j == 0 else crest[k] * h
                push = 0.0 if j in (0, n_rows) else rnd.uniform(-0.2, 0.16) + bulge[k][0 if h < 0.5 else 1]
                if j == n_rows - 1:
                    push += 0.32 + rnd.uniform(0, 0.12)  # undercut: the topsoil and its roots overhang the face
                if 0 < j < n_rows:
                    z += rnd.uniform(-0.08, 0.08)
                y = foot[k] + 0.18 * h + push - (0.12 if turf and j == n_rows else 0)
                col.append(((xs[k], y, z), strata(k, h)))
            face_pts.append(col)
        for i in range(cols):
            for j in range(n_rows):
                quad = [face_pts[i][j], face_pts[i + 1][j], face_pts[i + 1][j + 1], face_pts[i][j + 1]]
                face = _face(p, [q[0] for q in quad], (1, 1, 1, 1))
                for loop, q in zip(face.loops, quad):
                    loop[p.col] = q[1]
    for i in range(0 if not lite else cols):
        for b, colour in enumerate(bands):

            def at(k, band):
                h = (0.0, split[k][0], split[k][1], 1.0)[band]
                z = -0.12 if h == 0 else crest[k] * h
                lean = 0.18 * h + (bulge[k][band - 1] if 0 < h < 1 else 0)
                return (xs[k], foot[k] + lean - (0.12 if turf and h == 1.0 else 0), z)

            c = _tone(colour, rnd.uniform(0.85, 1.1))
            _face(p, [at(i, b), at(i + 1, b), at(i + 1, b + 1), at(i, b + 1)], c)
    # the far side: the lip and the torn face under it, down into the dark
    if drop == "crumble":
        profile = [(0.35, -0.5, TURF if turf else SOIL_TOP), (0.45, -1.4, SOIL), (0.1, -3.2, SOIL), (-0.7, -6.0, CLAY), (-1.8, -11.0, ROCK)]
    elif drop == "slump":
        profile = [(0.15, -0.3, SOIL_TOP), (-0.05, -1.8, SOIL), (0.5, -2.2, GRAVEL), (0.2, -3.6, CLAY), (-0.9, -6.2, ROCK), (-1.8, -11.0, ROCK)]
    else:
        profile = [(-0.05, -0.35, SOIL_TOP), (-0.25, -1.6, SOIL), (-0.45, -3.4, CLAY), (-1.1, -6.2, ROCK), (-1.8, -11.0, ROCK)]
    prev = [grid[i][rows] for i in range(cols + 1)]
    for dy, dz, colour in profile:
        p.at = GRASS if colour == TURF else TORN
        cur = [(xs[i], reach[i] + dy + rnd.uniform(-0.12, 0.12), edge[i] + dz + rnd.uniform(-0.15, 0.15)) for i in range(cols + 1)]
        for i in range(cols):
            c = _tone(colour, rnd.uniform(0.8, 1.1))
            _face(p, [prev[i], cur[i], cur[i + 1]], c)
            _face(p, [prev[i], cur[i + 1], prev[i + 1]], c)
        prev = cur
    if turf and not lite:  # the turf mat curling over the lip, its roots holding it
        for i in range(cols):
            if rnd.random() < 0.6:
                a, b = grid[i][rows], grid[i + 1][rows]
                out = rnd.uniform(0.3, 0.6)
                droop = rnd.uniform(0.3, 0.8)
                a2 = (a[0], a[1] + out, a[2] - droop)
                b2 = (b[0], b[1] + out * rnd.uniform(0.6, 1.0), b[2] - droop * rnd.uniform(0.6, 1.2))
                _face(p, [a, a2, b2, b], _tone(TURF_DRY, rnd.uniform(0.75, 1.0)), GRASS)
    # end caps, so a short tile or a corner never shows the piece hollow
    for i in (0, cols):
        ring = [(xs[i], foot[i], -0.12)] + [grid[i][r] for r in range(rows + 1)]
        for dy, dz, _ in profile:
            ring.append((xs[i], reach[i] + dy, edge[i] + dz))
        ring.append((xs[i], foot[i] + 0.5, -6.0))
        face = _face(p, ring, _tone(SOIL, 0.8), CAP)
        face.normal_update()
        if (face.normal.x > 0) != (i == cols):
            face.normal_flip()
    # hard rubble heaped on the crest, and broken paving thrown up on end
    for _ in range(0 if lite else rnd.randint(5, 7)):
        i = rnd.randint(0, cols - 1)
        t = rnd.uniform(0.0, 0.35)
        x = xs[i] + rnd.uniform(0.1, 0.9) * (xs[i + 1] - xs[i])
        s = rnd.uniform(0.3, 0.7)
        z = top_z(i, t)
        _rubble(p, rnd, (x, top_y(i, t) + 0.1, z + s * 0.12), (s * rnd.uniform(1.0, 1.6), s, s * rnd.uniform(0.45, 0.7)),
                (rnd.uniform(-0.5, 0.5), rnd.uniform(-0.4, 0.4), rnd.uniform(0, math.pi)))
    for _ in range(0 if lite else rnd.randint(3, 4)):  # clods fallen off the scarp onto the yard
        i = rnd.randint(0, cols - 1)
        s = rnd.uniform(0.25, 0.5)
        _rubble(p, rnd, (xs[i] + rnd.uniform(0, 1), foot[i] - rnd.uniform(0.0, 0.3), s * 0.15), (s * 1.3, s, s * 0.6),
                (rnd.uniform(-0.3, 0.3), rnd.uniform(-0.3, 0.3), rnd.uniform(0, math.pi)), earth=True)
    for _ in range(0 if lite else flags):
        i = rnd.randint(1, cols - 2)
        x = xs[i]
        w, h = rnd.uniform(0.9, 1.4), rnd.uniform(0.7, 1.1)
        tilt = rnd.uniform(0.75, 1.25)  # radians off flat: thrown up on end, leaning away from the train
        _rubble(p, rnd, (x, foot[i] + 0.55, crest[i] + 0.1), (w, h, 0.18), (tilt, rnd.uniform(-0.2, 0.2), rnd.uniform(-0.25, 0.25)))
    # roots: hanging out of the torn face, a few poking out of the scarp
    for _ in range(0 if lite else rnd.randint(6, 8)):
        i = rnd.randint(0, cols - 1)
        x = xs[i] + rnd.uniform(0, 1) * (xs[i + 1] - xs[i])
        _root(p, rnd, (x, reach[i] - 0.1, edge[i] - rnd.uniform(0.3, 1.8)), (rnd.uniform(-0.3, 0.3), 1.0, -0.5), rnd.uniform(0.8, 2.6), rnd.uniform(0.05, 0.13), rnd.random() < 0.5)
    for _ in range(0 if lite else rnd.randint(3, 5)):
        i = rnd.randint(0, cols - 1)
        _root(p, rnd, (xs[i] + 0.5, foot[i] + 0.12, crest[i] * rnd.uniform(0.35, 0.85)), (rnd.uniform(-0.4, 0.4), -1.0, -0.2), rnd.uniform(0.35, 0.8), rnd.uniform(0.04, 0.08), rnd.random() < 0.3)
    for v in p.bm.verts:  # nothing past the tile's ends (a root or stone would poke into the next tile)
        v.co.x = min(6.3, max(-6.3, v.co.x))
    bmesh.ops.remove_doubles(p.bm, verts=p.bm.verts[:], dist=0.0005)
    bmesh.ops.triangulate(p.bm, faces=p.bm.faces[:])
    # the ground shades smooth (no low-poly facets), creased only where it really breaks (the
    # crest, the lip, a step); stones and roots stay hard, every break and facet keeping its edge
    for f in p.bm.faces:
        f.smooth = f[p.zone] in (PAVING, GRASS, SCARP, TORN, CAP)
    for e in p.bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(50):
            e.smooth = False
    return p.finish()


def edge_lips():
    # A: paved, a sheer drop; B: turf, crumbling; C: paved, slumped in steps with flags thrown up.
    # Each with its phones' version (<name>Lite).
    for lite in (False, True):
        tag = "Lite" if lite else ""
        edge_lip("EdgeLipA" + tag, 11, "paved", "sheer", (1.3, 2.0), 0.55, 1, lite)
        edge_lip("EdgeLipB" + tag, 23, "turf", "crumble", (0.9, 1.4), 0.2, 0, lite)
        edge_lip("EdgeLipC" + tag, 37, "paved", "slump", (1.5, 2.3), 0.35, 2, lite)


for build in (gas_lamp, hazard_rail, fence_picket, crate, sign_board, wall_brick, roof_slate, edge_lips):
    build()
if ONLY:
    for name in list(pieces):
        if name != ONLY:
            bpy.data.objects.remove(pieces.pop(name))

if BAKE:
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import edge_bake

    for name in ("EdgeLipA", "EdgeLipB", "EdgeLipC"):
        if name in pieces:
            edge_bake.bake(pieces[name], BAKE)

# lay them out for the preview; origins back to each piece's own bounding-box centre on export
tris = {}
for i, (name, ob) in enumerate(pieces.items()):
    ob.data.calc_loop_triangles()
    tris[name] = len(ob.data.loop_triangles)
    ob.location = Vector(((i - 3) * 16, 0, 0))

os.makedirs(OUT_DIR, exist_ok=True)
if not ONLY:
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT_DIR, "StationKit.blend"))

if PREVIEW:
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE_NEXT" if "BLENDER_EEVEE_NEXT" in [
        e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items
    ] else "BLENDER_EEVEE"
    scene.render.resolution_x, scene.render.resolution_y = 1600, 560
    mat = bpy.data.materials.new("VertexColour")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    attr = nodes.new("ShaderNodeVertexColor")
    attr.layer_name = "Col"
    mat.node_tree.links.new(attr.outputs["Color"], nodes["Principled BSDF"].inputs["Base Color"])
    for ob in pieces.values():
        ob.data.materials.append(mat)
    world = bpy.data.worlds.new("W")
    world.color = (0.2, 0.21, 0.24)
    scene.world = world
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    scene.collection.objects.link(cam)
    cam.location = (0, -150, 34)
    cam.rotation_euler = (math.radians(80), 0, 0)
    cam.data.lens = 50
    scene.camera = cam
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3.5
    sun.rotation_euler = (math.radians(50), math.radians(15), math.radians(-30))
    scene.collection.objects.link(sun)
    scene.render.filepath = PREVIEW
    bpy.ops.render.render(write_still=True)

# export: each piece at the origin, centred on its bounding box, turned for the importer
turn = Matrix.Rotation(math.pi, 4, "Z")
info = {}
for name, ob in pieces.items():
    ob.location = Vector((0, 0, 0))
    corners = [Vector(c) for c in ob.bound_box]
    centre = sum(corners, Vector()) / 8
    lo = Vector((min(c.x for c in corners), min(c.y for c in corners), min(c.z for c in corners)))
    hi = Vector((max(c.x for c in corners), max(c.y for c in corners), max(c.z for c in corners)))
    # Roblox axes: X along, Y up, Z away from the train
    info[name] = {
        "size": [round(hi.x - lo.x, 3), round(hi.z - lo.z, 3), round(hi.y - lo.y, 3)],
        "centre": [round(centre.x, 3), round(centre.z, 3), round(centre.y, 3)],
        "tris": tris[name],
    }
    ob.data.transform(Matrix.Translation(-centre))
    ob.data.transform(turn)
    ob.select_set(True)
fbx = os.path.join(OUT_DIR, f"{ONLY}.fbx" if ONLY else "StationKit.fbx")
bpy.ops.export_scene.fbx(
    filepath=fbx,
    use_selection=True,
    apply_unit_scale=True,
    apply_scale_options="FBX_SCALE_UNITS",
    axis_forward="-Z",
    axis_up="Y",
    mesh_smooth_type="OFF",  # the normals as shaded: smooth ground, hard creases and stones
    use_triangles=True,
    path_mode="STRIP",
    embed_textures=False,
)
import json

path = os.path.join(OUT_DIR, "StationKit.json")
if ONLY and os.path.exists(path):
    with open(path) as f:
        info = {**json.load(f), **info}
with open(path, "w") as f:
    json.dump(info, f, indent=1)
print("STATIONKIT", fbx, tris)
