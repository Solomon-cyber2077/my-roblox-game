"""
Life kit for the remade stops (B15), built headless:

    blender -b --factory-startup --python tools/stationlife/life_kit.py -- <out_dir> [--preview]

Crows and the things the wind moves, one object (one MeshPart) each, placed and animated by
Controllers/StationLifeController at the markers Builders/StationLife leaves (Config/StationLife holds the sizes
this script writes to LifeKit.json). No textures: each piece is one colour and a Roblox material.

Crow, from photographs of carrion crows and rooks (perched on a roof ridge, a branch and a rail; in flight;
taking off): a heavy beak with a curved culmen and bristles over the nostrils, a flat crown, a full throat, wings
folded to near the tail's end with the primaries crossing, a square-ended tail, long scaled legs with feathered
thighs, the toes round the perch. In flight: broad wings, five primaries spread like fingers, the tail fanned a
little, the feet tucked. One wing has a gap where a feather has moulted, so left and right differ.

  CrowPerch   body, folded wings, tail and legs, standing (origin: between the feet on the perch)
  CrowHead    head and beak (origin: the neck joint), turned by the controller
  CrowFly     body in flight, feet tucked, tail fanned (origin: the shoulders' midpoint)
  CrowArmL/R  inner wing, shoulder to wrist (origin: the shoulder), along -X / +X
  CrowHandL/R outer wing, the primaries (origin: the wrist), along -X / +X
  Shutter     one leaf of a ledged board shutter with strap hinges, warped, a board split (origin: the hinge
              line's foot, the leaf along +X)
  SignArm     a wrought-iron sign bracket with a scroll stay (origin: its root on the wall, out along +Z)
  SignBoard   a hanging board in a moulded frame, a corner split off (origin: between its hanging eyes)
  Gate        an iron garden gate, one dog bar bent, the top rail sagging (origin: the hinge foot, along +X)
  TarpA/B/C   strips of torn canvas hanging from their top edge, ragged at the foot (origin: top centre)
  TarpBatten  the lath the canvas is nailed under, its fold over the top (origin: centre)

Axes as tools/stationkit/village_kit.py: Roblox X, Y, Z = Blender x, z, -y. Forward (a crow's beak, Roblox -Z)
is Blender +y. Export centres each piece on its bounding box and turns it 180 degrees about the vertical for
Studio's importer (Config/StationLife.ImportTurn flips it if Studio shows it turned).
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
OUT = argv[0] if argv else "/tmp/lifekit"
PREVIEW = "--preview" in argv
os.makedirs(OUT, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
R = random.Random(1507)


# ---------------------------------------------------------------- helpers
def loft(bm, rings, n=12, close_start=True, close_end=True):
    """rings: list of (centre Vector, x radius, z radius, axis Vector, up Vector, roundness)"""
    loops = []
    for c, rx, rz, axis, up, sq in rings:
        axis = axis.normalized()
        side = axis.cross(up).normalized()
        upv = side.cross(axis).normalized()
        ring = []
        for i in range(n):
            a = 2 * math.pi * i / n
            ca, sa = math.cos(a), math.sin(a)
            # superellipse-ish: sq > 1 squares it off a little
            px = math.copysign(abs(ca) ** (1 / sq), ca)
            pz = math.copysign(abs(sa) ** (1 / sq), sa)
            ring.append(bm.verts.new(c + side * (px * rx) + upv * (pz * rz)))
        loops.append(ring)
    for a, b in zip(loops, loops[1:]):
        for i in range(n):
            bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    if close_start and len(loops[0]) > 2:
        cap = bm.verts.new(sum((v.co for v in loops[0]), Vector()) / n)
        for i in range(n):
            bm.faces.new((loops[0][(i + 1) % n], loops[0][i], cap))
    if close_end:
        cap = bm.verts.new(sum((v.co for v in loops[-1]), Vector()) / n)
        for i in range(n):
            bm.faces.new((loops[-1][i], loops[-1][(i + 1) % n], cap))
    return loops


def spine(bm, pts, radii, n=8, up=Vector((0, 0, 1)), sq=1.0, flat=1.0):
    """a tube along points with per-point radius (flat < 1 flattens it vertically)"""
    rings = []
    for i, p in enumerate(pts):
        a = pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]
        u = up if abs(a.normalized().dot(up)) < 0.95 else Vector((1, 0, 0))
        rings.append((p, radii[i], radii[i] * flat, a, u, sq))
    return loft(bm, rings, n=n)


def blade(bm, root, direction, normal, length, width, thick, taper=0.35, curl=0.0, notch=0.0, segs=5):
    """a feather or board: a thin tapered plate from root along direction; curl bends it toward -normal"""
    d = direction.normalized()
    nrm = normal.normalized()
    s = d.cross(nrm).normalized()
    top, bot = [], []
    for i in range(segs + 1):
        t = i / segs
        w = width * (1 - (1 - taper) * t ** 1.4)
        if notch and t > 0.85:
            w *= 1 - notch * (t - 0.85) / 0.15
        bend = -nrm * curl * t * t * length
        c = root + d * (length * t) + bend
        for sign, lst in ((1, top), (-1, bot)):
            lst.append(
                (
                    bm.verts.new(c - s * w / 2 + nrm * sign * thick / 2),
                    bm.verts.new(c + s * w / 2 + nrm * sign * thick / 2),
                )
            )
    for i in range(segs):
        a0, a1 = top[i]
        b0, b1 = top[i + 1]
        bm.faces.new((a0, a1, b1, b0))
        c0, c1 = bot[i]
        d0, d1 = bot[i + 1]
        bm.faces.new((c1, c0, d0, d1))
        bm.faces.new((a0, b0, d0, c0))
        bm.faces.new((a1, c1, d1, b1))
    bm.faces.new((top[0][0], bot[0][0], bot[0][1], top[0][1]))
    bm.faces.new((top[-1][0], top[-1][1], bot[-1][1], bot[-1][0]))


def vane(bm, lead, chord, back, up, notches, thick):
    """one feathered surface: a leading edge (points) with a chord behind each point along `back`, the trailing
    edge serrated into `notches` rounded feather tips, given a little thickness"""
    n = len(lead)
    rows = []
    for i in range(n):
        t = i / (n - 1)
        serr = 0.5 + 0.5 * math.cos(t * notches * 2 * math.pi)
        c = chord[i] * (1 - 0.1 * serr)
        row = []
        for j, v in enumerate((0.0, 0.35, 0.7, 1.0)):
            p = lead[i] + back * c * v - up * 0.04 * c * math.sin(v * math.pi)  # cambered
            row.append((bm.verts.new(p + up * thick / 2), bm.verts.new(p - up * thick / 2)))
        rows.append(row)
    for i in range(n - 1):
        for j in range(3):
            a, b, c2, d = rows[i][j], rows[i][j + 1], rows[i + 1][j + 1], rows[i + 1][j]
            bm.faces.new((a[0], b[0], c2[0], d[0]))
            bm.faces.new((d[1], c2[1], b[1], a[1]))
        for j in (0, 3):
            a, d = rows[i][j], rows[i + 1][j]
            bm.faces.new((a[0], d[0], d[1], a[1]) if j == 0 else (a[1], d[1], d[0], a[0]))
    for i, row in ((0, rows[0]), (n - 1, rows[-1])):
        for j in range(3):
            a, b = row[j], row[j + 1]
            bm.faces.new((a[0], a[1], b[1], b[0]) if i == 0 else (b[0], b[1], a[1], a[0]))


def box(bm, centre, size, rot=Matrix.Identity(3)):
    m = Matrix.Translation(centre) @ rot.to_4x4() @ Matrix.Diagonal((size[0], size[1], size[2], 1))
    bmesh.ops.create_cube(bm, size=1.0, matrix=m)


def cyl(bm, a, b, r, n=8):
    d = b - a
    rot = d.to_track_quat("Z", "Y").to_matrix().to_4x4()
    m = Matrix.Translation((a + b) / 2) @ rot @ Matrix.Diagonal((r * 2, r * 2, d.length, 1))
    bmesh.ops.create_cone(bm, cap_ends=True, segments=n, radius1=0.5, radius2=0.5, depth=1.0, matrix=m)


def finish(name, bm, smooth=True, jitter=0.0):
    if jitter:
        for v in bm.verts:
            v.co += Vector((R.uniform(-1, 1), R.uniform(-1, 1), R.uniform(-1, 1))) * jitter
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = smooth
    ob = bpy.data.objects.new(name, me)
    scene.collection.objects.link(ob)
    return ob


Y = Vector((0, 1, 0))
Z = Vector((0, 0, 1))
X = Vector((1, 0, 0))


# ---------------------------------------------------------------- crow
L = 1.0  # scale: the crow is about 1.6 studs beak to tail


def crow_body(bm, tilt, fly=False):
    """body from the neck base (origin side) back to the tail base; tilt: body axis below level (radians)"""
    rot = Matrix.Rotation(tilt, 3, "X")
    back = rot @ Vector((0, -1, 0))  # toward the tail (down for a positive tilt)
    up = rot @ Z
    # sections: distance back from the neck base, half width, half height, height offset
    secs = [
        (0.00, 0.085, 0.095, 0.0),
        (0.08, 0.15, 0.16, -0.02),
        (0.20, 0.19, 0.20, -0.04),  # the chest
        (0.36, 0.185, 0.18, -0.03),
        (0.52, 0.15, 0.135, 0.0),
        (0.64, 0.10, 0.085, 0.02),
        (0.72, 0.06, 0.045, 0.03),  # the tail base
    ]
    # three rings per section, eased between, so the body is smooth rather than faceted
    fine = []
    for (d0, x0, z0, h0), (d1, x1, z1, h1) in zip(secs, secs[1:]):
        for k in range(3):
            t = k / 3
            e = t * t * (3 - 2 * t) * 0.5 + t * 0.5
            fine.append((d0 + (d1 - d0) * t, x0 + (x1 - x0) * e, z0 + (z1 - z0) * e, h0 + (h1 - h0) * t))
    fine.append(secs[-1])
    rings = []
    for d, rx, rz, dz in fine:
        rings.append((back * d * L + up * dz * L, rx * L, rz * L, -back, up, 1.0))
    loft(bm, rings, n=16)
    return rot, back, up


def crow_tail(bm, rot, base, fan, length=0.58):
    """six tail feathers from the base, fanned by `fan` radians in all"""
    back = rot @ Vector((0, -1, 0))
    up = rot @ Z
    for i in range(6):
        a = (i - 2.5) / 2.5 * fan / 2
        d = Matrix.Rotation(a, 3, up) @ back
        root = base + up * (0.012 * (abs(i - 2.5))) * L
        ln = length * L * (1 - 0.04 * abs(i - 2.5)) * R.uniform(0.97, 1.02)
        blade(bm, root, d, up, ln, 0.125 * L, 0.012 * L, taper=0.92, curl=0.04)


def folded_wing(bm, rot, side, gap):
    """a folded wing along the body's side: coverts, then the primaries crossing over the tail"""
    back = rot @ Vector((0, -1, 0))
    up = rot @ Z
    out = Vector((side, 0, 0))
    shoulder = back * 0.12 * L + up * 0.07 * L + out * 0.16 * L
    # the covert shield: a broad, slightly domed plate
    blade(bm, shoulder - out * 0.03 * L, back + out * 0.02, out + up * 0.8, 0.46 * L, 0.22 * L, 0.02 * L, taper=0.55, curl=0.06)
    # secondaries and primaries, long, overlapping, their tips toward the tail's end
    for i in range(6):
        if gap and i == 3:
            continue
        root = shoulder + back * (0.14 + 0.035 * i) * L - up * (0.02 + 0.012 * i) * L - out * 0.02 * L
        d = back - out * (0.035 * i + 0.02) + up * 0.02
        ln = (0.40 + 0.025 * i) * L
        blade(bm, root, d, out + up * 0.5, ln, 0.1 * L, 0.01 * L, taper=0.45, curl=0.025)


def legs(bm, hip_y, hip_z, perch_up=True):
    for side in (-1, 1):
        hip = Vector((side * 0.075 * L, hip_y, hip_z))
        knee = Vector((side * 0.08 * L, hip_y + 0.02 * L, hip_z - 0.11 * L))
        foot = Vector((side * (0.085 + 0.01 * side) * L, hip_y + 0.04 * L, 0.012 * L))
        # feathered thigh ("trousers")
        loft(
            bm,
            [
                (hip, 0.06 * L, 0.05 * L, knee - hip, Y, 1),
                ((hip + knee) / 2, 0.055 * L, 0.05 * L, knee - hip, Y, 1),
                (knee, 0.03 * L, 0.03 * L, knee - hip, Y, 1),
            ],
            n=8,
        )
        cyl(bm, knee, foot, 0.016 * L, n=6)  # the scaled tarsus
        # three toes forward, curled over the perch, one back
        for k, a in enumerate((-0.35, 0.0, 0.32)):
            d = Matrix.Rotation(a + side * 0.05, 3, "Z") @ Y
            p1 = foot + d * 0.09 * L
            p2 = p1 + d * 0.05 * L - Z * 0.035 * L
            spine(bm, [foot, p1, p2], [0.013 * L, 0.011 * L, 0.005 * L], n=5)
        spine(bm, [foot, foot - Y * 0.08 * L, foot - Y * 0.11 * L - Z * 0.03 * L], [0.013 * L, 0.01 * L, 0.004 * L], n=5)


def build_perch():
    bm = bmesh.new()
    tilt = math.radians(40)
    neck = Vector((0, 0.15 * L, 0.58 * L))
    sub = bmesh.new()
    rot, back, up = crow_body(sub, tilt)
    for side in (-1, 1):
        folded_wing(sub, rot, side, gap=(side == 1))
    crow_tail(sub, rot, back * 0.69 * L + up * 0.02 * L, math.radians(9), length=0.44)
    bmesh.ops.translate(sub, verts=sub.verts, vec=neck)
    me = bpy.data.meshes.new("tmp")
    sub.to_mesh(me)
    sub.free()
    bm.from_mesh(me)
    bpy.data.meshes.remove(me)
    legs(bm, hip_y=-0.02 * L, hip_z=0.30 * L)
    return finish("CrowPerch", bm, jitter=0.002)


def build_head():
    bm = bmesh.new()
    # origin: the neck joint; the head forward (+y) and up
    f = Vector((0, 1, 0.08)).normalized()
    secs = [
        (-0.09, 0.08, 0.09, -0.02),
        (-0.02, 0.09, 0.095, 0.0),
        (0.04, 0.097, 0.10, 0.03),
        (0.11, 0.105, 0.105, 0.06),  # the crown, flat on top
        (0.18, 0.09, 0.085, 0.065),
        (0.23, 0.06, 0.06, 0.05),  # the beak's base
    ]
    rings = [(f * d * L + Z * dz * L, rx * L, rz * L, f, Z, 1.15 if d > 0.08 else 1.0) for d, rx, rz, dz in secs]
    loft(bm, rings, n=12, close_end=False)
    # the beak: deep at the base, the culmen curving down to the tip
    base = f * 0.23 * L + Z * 0.05 * L
    pts, rx, rz = [], [], []
    for i in range(7):
        t = i / 6
        pts.append(base + Y * 0.24 * L * t - Z * (0.06 * t * t) * L)
        rx.append((0.05 * (1 - t) + 0.006) * L)
        rz.append((0.055 * (1 - t) ** 0.8 + 0.006) * L)
    loft(bm, [(p, rx[i], rz[i], Y - Z * 0.3 * (i / 6), Z, 1.0) for i, p in enumerate(pts)], n=10, close_start=False)
    # the bristles lying forward over the nostrils
    for side in (-1, 1):
        for k in range(4):
            root = base + Vector((side * 0.035, -0.02 + 0.012 * k, 0.03 - 0.004 * k)) * L
            blade(bm, root, Vector((side * 0.15, 1, -0.25)), Vector((side, 0, 1)), 0.08 * L, 0.02 * L, 0.004 * L, 0.2)
    # the eyes, a little proud
    for side in (-1, 1):
        c = f * 0.15 * L + Vector((side * 0.085, 0, 0.085)) * L
        bmesh.ops.create_uvsphere(bm, u_segments=8, v_segments=6, radius=0.022 * L, matrix=Matrix.Translation(c))
    return finish("CrowHead", bm, jitter=0.001)


def build_fly():
    bm = bmesh.new()
    sub = bmesh.new()
    rot, back, up = crow_body(sub, math.radians(4), fly=True)
    crow_tail(sub, rot, back * 0.69 * L + up * 0.02 * L, math.radians(34), length=0.56)
    # the feet tucked back under the tail coverts
    for side in (-1, 1):
        a = back * 0.5 * L + Vector((side * 0.05 * L, 0, -0.14 * L))
        spine(sub, [a, a + back * 0.18 * L, a + back * 0.26 * L - Z * 0.01 * L], [0.016 * L, 0.012 * L, 0.006 * L], n=5)
    me = bpy.data.meshes.new("tmp")
    sub.to_mesh(me)
    sub.free()
    bm.from_mesh(me)
    bpy.data.meshes.remove(me)
    return finish("CrowFly", bm, jitter=0.002)


def build_arm(side):
    """inner wing: the secondaries' trailing edge and the coverts over them, shoulder to wrist (+x * side)"""
    bm = bmesh.new()
    out = Vector((side, 0, 0))
    span = 0.62 * L
    # the leading edge: a rounded bone-and-covert tube
    spine(bm, [Vector(), out * span * 0.5 + Y * 0.02 * L, out * span + Y * 0.0], [0.05 * L, 0.04 * L, 0.03 * L], n=8, flat=0.5)
    # coverts: a broad plate behind the leading edge
    blade(bm, Y * 0.0 + out * 0.02 * L, out, Z, span, 0.18 * L, 0.03 * L, taper=0.85)
    # the secondaries, straight back, the trailing edge a little ragged
    lead = [out * span * (k / 16) + Y * 0.03 * L * math.sin(k / 16 * math.pi) for k in range(17)]
    chord = [(0.40 - 0.06 * (k / 16)) * L * R.uniform(0.97, 1.02) for k in range(17)]
    vane(bm, lead, chord, -Y + out * 0.05, Z, 8.5, 0.012 * L)
    return finish(f"CrowArm{'R' if side > 0 else 'L'}", bm, jitter=0.0015)


def build_hand(side, gap):
    """outer wing: primaries spread like fingers from the wrist, a moult gap on one side"""
    bm = bmesh.new()
    out = Vector((side, 0, 0))
    span = 0.18 * L
    spine(bm, [Vector(), out * span], [0.03 * L, 0.02 * L], n=6, flat=0.5)
    blade(bm, Vector(), out, Z, span + 0.05 * L, 0.16 * L, 0.025 * L, taper=0.6)
    for i in range(10):
        if gap and i == 6:
            continue
        a = math.radians(-62 + i * 7.0 if i < 5 else -27 + (i - 5) * 6.5)  # inner ones back, five fingers out
        d = Matrix.Rotation(a * side, 3, "Z") @ out  # swept back from the wrist
        root = out * span * (0.3 + 0.07 * i) - Y * 0.02 * L
        ln = (0.42 + 0.04 * min(i, 6) - 0.02 * max(0, i - 7)) * L
        finger = i >= 5
        blade(
            bm,
            root,
            d,
            Z + d * 0.0,
            ln,
            (0.075 if finger else 0.12) * L,
            0.01 * L,
            taper=0.3 if finger else 0.6,
            curl=0.06 if finger else 0.02,
            notch=0.5 if finger else 0.0,
        )
    return finish(f"CrowHand{'R' if side > 0 else 'L'}", bm, jitter=0.0015)


# ---------------------------------------------------------------- props
def build_shutter():
    """one leaf for half a 4-wide window: three boards with gaps, two ledges and a brace behind (+y is the
    wall side when shut), strap hinges at the hinge edge (x = 0); 2.0 x 5.0"""
    bm = bmesh.new()
    w, h, t = 2.0, 5.0, 0.12
    for i in range(3):
        bw = w / 3 - 0.04
        x = (i + 0.5) * w / 3
        hh = h - (0.35 if i == 2 else 0) - R.uniform(0, 0.06)
        box(bm, Vector((x, 0, hh / 2)), (bw, t, hh), Matrix.Rotation(R.uniform(-0.01, 0.01), 3, "Y"))
    # the split in the outer board: a sliver hanging away at its foot
    box(bm, Vector((w - 0.12, -0.01, 0.6)), (0.18, t, 1.1), Matrix.Rotation(0.06, 3, "Y"))
    for z in (0.8, h - 0.8):
        box(bm, Vector((w / 2, 0.11, z)), (w - 0.1, 0.1, 0.35))
    br = Vector((w - 0.2, 0.11, h - 0.95)) - Vector((0.2, 0.11, 0.95))
    box(bm, Vector((w / 2, 0.11, h / 2)), (0.3, 0.09, br.length), Matrix.Rotation(math.atan2(br.x, br.z), 3, "Y"))
    # strap hinges: iron straps across the front, a knuckle on the pintle at the hinge edge
    for z in (0.8, h - 0.8):
        box(bm, Vector((0.55, -0.075, z)), (1.15, 0.03, 0.14))
        cyl(bm, Vector((0.0, 0, z - 0.15)), Vector((0.0, 0, z + 0.15)), 0.07, n=8)
    return finish("Shutter", bm, smooth=False, jitter=0.004)


def build_sign_arm():
    """a wrought-iron bracket: a bar out from the wall (+y out of the wall here is Blender -y), a curved stay
    under it with a scroll, two eyes the board hangs from; 3.2 out"""
    bm = bmesh.new()
    out = -Y
    reach = 3.2
    cyl(bm, Vector((0, 0, 0)), out * reach, 0.07, n=6)
    box(bm, Vector((0, 0.02, -0.4)), (0.5, 0.06, 1.2))  # the wall plate
    pts = []
    for i in range(9):
        t = i / 8
        pts.append(out * (reach * 0.85 * t) + Z * (-1.0 * (1 - t) ** 1.6))
    spine(bm, pts, [0.05] * len(pts), n=6)
    # the scroll in the angle
    c = out * 0.9 + Z * -0.3
    sc = [c + Vector((0, -math.cos(a) * r, math.sin(a) * r)) for a, r in ((k * 0.7, 0.32 * (1 - k / 12)) for k in range(12))]
    spine(bm, sc, [0.03] * len(sc), n=5)
    for d in (2.0, 3.0):
        e = out * d
        bmesh.ops.create_cone(bm, cap_ends=True, segments=8, radius1=0.09, radius2=0.09, depth=0.05,
                              matrix=Matrix.Translation(e - Z * 0.12) @ Matrix.Rotation(math.pi / 2, 4, "Y"))
    finial = out * reach
    bmesh.ops.create_uvsphere(bm, u_segments=8, v_segments=6, radius=0.11, matrix=Matrix.Translation(finial))
    return finish("SignArm", bm, smooth=False, jitter=0.003)


def build_sign_board():
    """a hanging board 1.6 wide (across the bracket) by 1.9 tall, in a moulded frame, a corner gone; hangs below
    its eyes; origin between the eyes. The board faces Blender x (it hangs along the bracket, seen side on)."""
    bm = bmesh.new()
    w, h, t = 1.0, 1.9, 0.1  # w along the bracket (Blender -y), the board's face toward +-x
    top = -0.35
    # the panel, its lower corner split off: a full upper part and a lower part short on one side
    box(bm, Vector((0, 0, top - h * 0.4)), (t, w * 1.6, h * 0.8))
    box(bm, Vector((0, -0.12, top - h * 0.9)), (t, w * 1.6 - 0.24, h * 0.2))
    box(bm, Vector((0, 0, top - 0.05)), (t + 0.06, w * 1.6 + 0.06, 0.1))
    box(bm, Vector((0, -0.14, top - h + 0.05)), (t + 0.06, w * 1.6 - 0.22, 0.1))
    box(bm, Vector((0, -w * 0.8, top - h / 2)), (t + 0.06, 0.1, h))
    box(bm, Vector((0, w * 0.8, top - h * 0.4)), (t + 0.06, 0.1, h * 0.8))  # the frame broken with the corner
    for y in (-0.5, 0.5):
        cyl(bm, Vector((0, y, -0.35)), Vector((0, y, 0)), 0.03, n=5)
        bmesh.ops.create_cone(bm, cap_ends=True, segments=8, radius1=0.07, radius2=0.07, depth=0.04,
                              matrix=Matrix.Translation(Vector((0, y, 0))) @ Matrix.Rotation(math.pi / 2, 4, "Y"))
    return finish("SignBoard", bm, smooth=False, jitter=0.004)


def build_gate():
    """an iron garden gate 4.0 long by 4.0 high: hinge stile, latch stile, top and bottom rails, the top rail
    sagging to the latch end, bars between with spear tops, dog bars at the foot, one bent"""
    bm = bmesh.new()
    lng, h = 4.0, 4.0
    sag = 0.12
    cyl(bm, Vector((0, 0, 0.1)), Vector((0, 0, h + 0.2)), 0.08, n=8)
    cyl(bm, Vector((lng, 0, 0.1 - sag)), Vector((lng, 0, h - sag)), 0.06, n=8)
    for z in (0.45, h - 0.35):
        cyl(bm, Vector((0, 0, z)), Vector((lng, 0, z - sag * (1.3 if z > 1 else 1))), 0.05, n=6)
    cyl(bm, Vector((0, 0, h * 0.62)), Vector((lng, 0, h * 0.62 - sag * 1.15)), 0.035, n=6)
    for i in range(1, 12):
        x = i * lng / 12
        s = sag * x / lng
        topz = h - 0.35 - s * 1.3 + 0.35
        cyl(bm, Vector((x, 0, 0.45 - s)), Vector((x, 0, topz)), 0.03, n=5)
        bmesh.ops.create_cone(bm, cap_ends=True, segments=5, radius1=0.07, radius2=0.0, depth=0.22,
                              matrix=Matrix.Translation(Vector((x, 0, topz + 0.11))))
    for i in range(12):
        x = (i + 0.5) * lng / 12
        s = sag * x / lng
        bend = 0.18 if i == 7 else 0.0
        a = Vector((x, 0, 0.12 - s))
        b = Vector((x, bend, 0.45 - s))
        spine(bm, [a, (a + b) / 2 + Vector((0, bend * 0.6, 0)), b], [0.022] * 3, n=5)
    # the diagonal stay and the latch
    cyl(bm, Vector((0.1, 0, 0.5)), Vector((lng * 0.55, 0, h - 0.4 - sag * 0.7)), 0.035, n=6)
    box(bm, Vector((lng + 0.15, 0, h * 0.62 - sag)), (0.3, 0.05, 0.08))
    for z in (0.7, h - 0.6):
        box(bm, Vector((-0.08, 0, z)), (0.16, 0.14, 0.18))
    return finish("Gate", bm, smooth=False, jitter=0.003)


def build_tarp(name, width, length, seed):
    """canvas hanging from its top edge (z = 0) down: wrinkled across, the foot torn ragged"""
    r = random.Random(seed)
    bm = bmesh.new()
    nx, nz = 6, 10
    grid = []
    for j in range(nz + 1):
        row = []
        for i in range(nx + 1):
            u = i / nx
            v = j / nz
            tear = 0.0
            if j == nz:
                tear = r.uniform(0.0, 0.55) * length * 0.25
            z = -length * v + tear
            y = 0.05 * math.sin(u * 9 + seed) * v + 0.04 * math.sin(v * 7 + u * 3 + seed) + 0.08 * v * v
            x = (u - 0.5) * width * (1 - 0.08 * v)
            row.append(bm.verts.new(Vector((x, y, z))))
        grid.append(row)
    for j in range(nz):
        for i in range(nx):
            bm.faces.new((grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]))
    # thickness, so it reads from behind
    bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.03)
    return finish(name, bm, jitter=0.0)


def build_batten():
    bm = bmesh.new()
    box(bm, Vector((0, 0, 0)), (4.4, 0.12, 0.25))
    # the canvas folded over it, wrinkled
    for i in range(8):
        x = -2.1 + i * 0.6
        box(bm, Vector((x, 0.09, 0.1)), (0.62, 0.06, 0.3), Matrix.Rotation(R.uniform(-0.12, 0.12), 3, "Y"))
    for x in (-1.8, -0.4, 0.9, 1.9):
        cyl(bm, Vector((x, -0.08, 0.0)), Vector((x, 0.16, 0.0)), 0.035, n=5)
    return finish("TarpBatten", bm, smooth=False, jitter=0.003)


pieces = {}
for ob in (
    build_perch(),
    build_head(),
    build_fly(),
    build_arm(-1),
    build_arm(1),
    build_hand(-1, gap=False),
    build_hand(1, gap=True),
    build_shutter(),
    build_sign_arm(),
    build_sign_board(),
    build_gate(),
    build_tarp("TarpA", 1.45, 3.4, 3),
    build_tarp("TarpB", 1.4, 2.6, 7),
    build_tarp("TarpC", 1.5, 3.9, 11),
    build_batten(),
):
    pieces[ob.name] = ob

# the crow's body, head and flying body thinned for phones: about half the triangles, the silhouette kept
# (Roblox also draws distant meshes at a lower detail by itself)
for name in ("CrowPerch", "CrowHead", "CrowFly"):
    ob = pieces[name]
    mod = ob.modifiers.new("thin", "DECIMATE")
    mod.ratio = 0.5
    mod.use_collapse_triangulate = True
    bpy.context.view_layer.objects.active = ob
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
    ob.modifiers.clear()
    old = ob.data
    ob.data = me
    bpy.data.meshes.remove(old)
    me.name = name
    for poly in me.polygons:
        poly.use_smooth = True

tris = {}
for name, ob in pieces.items():
    tris[name] = sum(len(p.vertices) - 2 for p in ob.data.polygons)

# the origin of each piece (its anchor) before centring, in Roblox axes: the controller offsets by `centre`
COLOURS = {
    "Crow": (22, 20, 26),
    "Shutter": (74, 88, 76),
    "SignArm": (34, 30, 28),
    "SignBoard": (64, 38, 34),
    "Gate": (44, 36, 32),
    "Tarp": (86, 84, 64),
}

if PREVIEW:
    mats = {}
    for key, c in COLOURS.items():
        m = bpy.data.materials.new(key)
        m.use_nodes = True
        bsdf = m.node_tree.nodes["Principled BSDF"]
        bsdf.inputs["Base Color"].default_value = (*(((v / 255) ** 2.2) for v in c), 1)
        bsdf.inputs["Roughness"].default_value = 0.42 if key == "Crow" else 0.8
        if key == "Crow":
            bsdf.inputs["Specular IOR Level"].default_value = 0.6
        mats[key] = m
    for name, ob in pieces.items():
        key = next((k for k in COLOURS if name.startswith(k)), "Crow")
        ob.data.materials.append(mats[key])
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 48
    scene.render.resolution_x = 960
    scene.render.resolution_y = 600
    world = bpy.data.worlds.new("W")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.62, 0.66, 0.72, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.8
    scene.world = world
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3.5
    sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(-35))
    scene.collection.objects.link(sun)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    scene.collection.objects.link(cam)
    scene.camera = cam

    def shot(path, loc, target, lens):
        cam.location = loc
        d = Vector(target) - Vector(loc)
        cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
        cam.data.lens = lens
        scene.render.filepath = os.path.join(OUT, path)
        bpy.ops.render.render(write_still=True)

    def show(names):
        for n, ob in pieces.items():
            ob.hide_render = n not in names

    # the perched crow, side and three-quarter, its head on
    head = pieces["CrowHead"]
    head.location = Vector((0, 0.17, 0.55)) + Vector((0, 0.03, 0.03))
    show({"CrowPerch", "CrowHead"})
    shot("crow-perch-side.png", (3.2, 0.2, 0.55), (0, 0.0, 0.5), 60)
    shot("crow-perch-34.png", (2.0, 2.4, 1.0), (0, 0.0, 0.5), 60)
    # in flight: body, head, wings out, a downbeat
    fly = pieces["CrowFly"]
    fly.location = Vector((0, 0, 3))
    head.location = fly.location + Vector((0, 0.03, 0.02))
    for side in (-1, 1):
        arm = pieces[f"CrowArm{'R' if side > 0 else 'L'}"]
        hand = pieces[f"CrowHand{'R' if side > 0 else 'L'}"]
        arm.location = fly.location + Vector((side * 0.15, -0.12, 0.05))
        arm.rotation_euler = (0, -side * 0.25, 0)
        wrist = arm.location + Matrix.Rotation(-side * 0.25, 3, "Y") @ Vector((side * 0.62, 0, 0))
        hand.location = wrist
        hand.rotation_euler = (0, -side * 0.05, 0)
    show({"CrowFly", "CrowHead", "CrowArmL", "CrowArmR", "CrowHandL", "CrowHandR"})
    shot("crow-fly-under.png", (0.3, -0.6, -1.4), (0, -0.1, 3), 40)
    shot("crow-fly-side.png", (3.6, 1.2, 3.6), (0, 0, 3), 55)
    # props
    for n, loc in (("Shutter", (-6, 0, 0)), ("SignArm", (-1.5, 0, 6)), ("SignBoard", (-1.5, -2.5, 6)),
                   ("Gate", (1, 0, 0)), ("TarpA", (7, 0, 5)), ("TarpB", (8.4, 0, 5)), ("TarpC", (9.8, 0, 5)),
                   ("TarpBatten", (8.4, 0, 5.1))):
        pieces[n].location = loc
    show({"Shutter", "SignArm", "SignBoard", "Gate", "TarpA", "TarpB", "TarpC", "TarpBatten"})
    shot("props.png", (1.5, -19, 4.5), (1.5, 0, 3.0), 35)
    for ob in pieces.values():
        ob.location = Vector()
        ob.rotation_euler = (0, 0, 0)
        ob.hide_render = False

# the .blend keeps each piece at its anchor (for tools/stationlife/life_render.py)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "LifeKit.blend"))

# export: each piece centred on its bounding box, turned for the importer
turn = Matrix.Rotation(math.pi, 4, "Z")
info = {}
for name, ob in pieces.items():
    ob.select_set(False)
for name, ob in pieces.items():
    corners = [Vector(c) for c in ob.bound_box]
    centre = sum(corners, Vector()) / 8
    lo = Vector((min(c.x for c in corners), min(c.y for c in corners), min(c.z for c in corners)))
    hi = Vector((max(c.x for c in corners), max(c.y for c in corners), max(c.z for c in corners)))
    info[name] = {
        "size": [round(hi.x - lo.x, 3), round(hi.z - lo.z, 3), round(hi.y - lo.y, 3)],
        "centre": [round(centre.x, 3), round(centre.z, 3), round(-centre.y, 3)],
        "tris": tris[name],
    }
    ob.data.transform(Matrix.Translation(-centre))
    ob.data.transform(turn)
    ob.select_set(True)
bpy.ops.export_scene.fbx(
    filepath=os.path.join(OUT, "LifeKit.fbx"),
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
with open(os.path.join(OUT, "LifeKit.json"), "w") as f:
    json.dump(info, f, indent=1)
print("LIFEKIT", sum(tris.values()), tris)
