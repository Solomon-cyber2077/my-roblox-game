"""Before and after renders of life at a remade stop (B15), on top of the B12 renderer.

    REMAKE=1 lune run visibility before.json  &&  REMAKE=1 LIFE=1 lune run visibility after.json
    blender -b --python tools/stationlife/life_render.py -- <before.json> <after.json> <VillageKit.blend> \
        <village_atlas.png> <tiles_dir> <LifeKit.blend> <LifeKit.json> <out_dir> [--samples=24] [--only=<camera>] [--pass=before|after|takeoff]

Both exports are the remade stop (Tuning.StationRemake); `after` also carries Builders/StationLife's marks. The
station, night, lantern and materials are tools/stationkit/village_render.py's, so the pictures differ only by
the crows and the moving pieces, each posed at one moment of its motion (Controllers/StationLifeController
moves them in the game). `after-takeoff-crow` shows the close crow view with that roost going up.
Writes <out_dir>/{before,after,after-takeoff}-<camera>.png at 0.5 scale.
"""

import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
BEFORE, AFTER, VKIT, VATLAS, TILES, LKIT, LJSON, OUTDIR = argv[:8]
flags = argv[8:]
here = Path(__file__).resolve().parent
src = (here.parent / "stationkit" / "village_render.py").read_text()
src = src[: src.index('for prefix, path in (("before", BEFORE)')]
sys.argv = ["blender", "--", BEFORE, AFTER, VKIT, VATLAS, TILES, OUTDIR, *flags]
G = {"__name__": "village_render", "__file__": str(here.parent / "stationkit" / "village_render.py")}
exec(compile(src, "village_render.py", "exec"), G)
G["ONLY"] = None  # cameras are filtered here (--only takes a comma list)

SIZES = json.load(open(LJSON))
CONVERT = G["CONVERT"]
INV = CONVERT.inverted()
COLOURS = {
    "Crow": (22, 20, 26, 0.4),
    "Shutter": (74, 88, 76, 0.85),
    "SignArm": (34, 30, 28, 0.6),
    "SignBoard": (64, 38, 34, 0.9),
    "Gate": (44, 36, 32, 0.7),
    "Tarp": (86, 84, 64, 0.95),
}
# where the crow's parts join (Config/StationLife)
PERCH_NECK, FLY_NECK, SHOULDER, WRIST, SIGN_EYES = (0, 0.58, -0.15), (0, 0.02, -0.03), (0.15, 0.05, 0.12), 0.62, (0, -0.12, 2.5)

G["CAMS"] = {
    "gate": ((66, 5.5, 4), (44, 6, 30), 58),  # a gate left on its pier by the forecourt, a crow on the cap
    "crow": ((56, 6.5, 12), (46, 12, 26), 50),  # that pier's cap from below: the crow against the sky
}


def aim(kind, eye, look, fov, pick=0):
    """a camera in a mark's own frame (its +Z out of the wall), from the after export"""
    data = json.load(open(AFTER))
    edge = data.get("edgeZ", 7)
    marks = [m for m in data["stations"][0].get("life") or [] if m["kind"] == kind]
    if len(marks) <= pick:
        return
    m = marks[pick]
    M = G["frame_matrix"](m["p"], m["r"], edge)
    if kind == "Shutter" and m["attrs"].get("Side", -1) > 0:
        eye = (-eye[0], eye[1], eye[2])
    e, l = M @ Vector(eye), M @ Vector(look)
    G["CAMS"][kind.lower()] = ((e.x, e.y, e.z), (l.x, l.y, l.z), fov)  # the renderer's frame (z less edge)


aim("Sign", (9, -5.5, 4), (0, -1.6, 2.4), 50)  # the inn's sign, its board side on
aim("Tarp", (0, -3, 14), (0, -2.4, 0), 50)  # a torn tarp over a broken window
aim("Shutter", (-3, 0, 12), (1, 2.6, 0.5), 50, pick=1)  # a loose shutter


def tree_cam():
    """a crow in a remade tree (on one of its Perch points), from the ground a little off"""
    data = json.load(open(AFTER))
    edge = data.get("edgeZ", 7)
    for m in data["stations"][0].get("life") or []:
        if m["kind"] == "Crow" and m["attrs"].get("Roost", 0) >= 1000 and m["p"][1] > 14:
            x, y, z = m["p"][0], m["p"][1], m["p"][2] - edge
            G["CAMS"]["tree"] = ((x + 9, 5.5, z + 9), (x, y - 1, z), 34)
            return


tree_cam()
if any(f.startswith("--only=") for f in flags):
    only = set(next(f.split("=", 1)[1] for f in flags if f.startswith("--only=")).split(","))
    G["CAMS"] = {k: v for k, v in G["CAMS"].items() if k in only}


def T(x, y, z):
    return Matrix.Translation((x, y, z))


def rot(axis, a):
    return Matrix.Rotation(a, 4, axis)


KIT_CACHE = {}


def load_kit():
    if KIT_CACHE:
        return KIT_CACHE
    with bpy.data.libraries.load(LKIT) as (s, d):
        d.meshes = list(s.meshes)
    mats = {}
    for key, (r, g, b, rough) in COLOURS.items():
        m = bpy.data.materials.new(key)
        m.use_nodes = True
        bsdf = m.node_tree.nodes["Principled BSDF"]
        bsdf.inputs["Base Color"].default_value = (*(G["lin"]((r / 255, g / 255, b / 255))), 1)
        bsdf.inputs["Roughness"].default_value = rough
        mats[key] = m
    kit = {}
    for me in d.meshes:
        key = next((k for k in COLOURS if me.name.startswith(k)), "Crow")
        me.materials.clear()
        me.materials.append(mats[key])
        kit[me.name] = me
    KIT_CACHE.update(kit)
    return kit


CROW = 1.2  # Tuning.StationLife.CrowScale


def put(kit, name, frame, scale=(1, 1, 1)):
    o = bpy.data.objects.new(name, kit[name])
    o.matrix_world = CONVERT @ frame @ Matrix.Diagonal((*scale, 1)) @ INV
    G["COLL"].objects.link(o)


def life(data, kit, fly_roost=None):
    edge = data.get("edgeZ", 7)
    st = data["stations"][0]
    n = 0
    for m in st.get("life") or []:
        kind, a = m["kind"], m["attrs"]
        M = G["frame_matrix"](m["p"], m["r"], edge)
        seed = a.get("Seed", 0)
        if kind == "Crow":
            n += 1
            if fly_roost is not None and a.get("Roost") == fly_roost:
                # one moment of the take-off: up and away from the camera's side, wings mid-stroke
                t = 0.25 + 0.15 * (n % 3)  # the first half-second of the jump, so it is in shot
                body = M @ T(0.5 * (n % 3 - 1), 0.8 + 3.2 * t, -(0.6 + 3 * t)) @ rot("X", math.radians(30 - 8 * t))
                put(kit, "CrowFly", body, (CROW,) * 3)
                put(kit, "CrowHead", body @ T(*(v * CROW for v in FLY_NECK)), (CROW,) * 3)
                arm = 0.85 if n % 2 else -0.35
                hand = arm * 1.1 + (0.2 if n % 2 else -0.15)
                for side, tag in ((-1, "L"), (1, "R")):
                    sh = body @ T(side * SHOULDER[0] * CROW, SHOULDER[1] * CROW, SHOULDER[2] * CROW) @ rot("Z", side * arm)
                    put(kit, f"CrowArm{tag}", sh, (CROW,) * 3)
                    put(kit, f"CrowHand{tag}", sh @ T(side * WRIST * CROW, 0, 0) @ rot("Z", side * hand), (CROW,) * 3)
                continue
            yaw = ((seed % 23) / 23 - 0.5) * 1.6
            put(kit, "CrowPerch", M, (CROW,) * 3)
            put(kit, "CrowHead", M @ T(*(v * CROW for v in PERCH_NECK)) @ rot("Y", yaw), (CROW,) * 3)
        elif kind == "Shutter":
            side = a.get("Side", -1)
            w, h = a.get("Width", 2), a.get("Height", 5)
            hinge = M @ rot("Y", math.pi) if side > 0 else M
            ang = [1.1, 2.9, 0.5, 2.2][seed % 4]
            put(kit, "Shutter", hinge @ rot("Y", ang if side > 0 else -ang), (w / 2, h / 5, 1))
        elif kind == "Gate":
            put(kit, "Gate", M @ rot("Y", -0.55))
        elif kind == "Sign":
            put(kit, "SignArm", M)
            put(kit, "SignBoard", M @ T(*SIGN_EYES) @ rot("Z", 0.16))
        elif kind == "Tarp":
            w, h = a.get("Width", 4), a.get("Height", 5)
            put(kit, "TarpBatten", M @ T(0, 0.1, 0), ((w + 0.4) / 4.4, 1, 1))
            for i, name in enumerate(("TarpA", "TarpB", "TarpC"), 1):
                theta = (0.35, 0.75, 0.45)[i - 1]
                sx = w / 3 / SIZES[name]["size"][0] * 1.08
                put(kit, name, M @ T((i - 2) * w / 3, -0.05, 0.05 * i) @ rot("X", -theta), (sx, h / 5, 1))


passes = (("before", BEFORE, None), ("after", AFTER, None), ("after-takeoff", AFTER, "crow"))
# one pass per Blender run (--pass=before|after|takeoff): the B12 kit's meshes load once per file
PASS = next((f.split("=", 1)[1] for f in flags if f.startswith("--pass=")), None)
if PASS:
    passes = tuple(p for p in passes if p[0] == {"takeoff": "after-takeoff"}.get(PASS, PASS))
for prefix, path, takeoff in passes:
    if takeoff and takeoff not in G["CAMS"]:
        continue
    G["reset"]()
    G["night"]()
    data = G["import_station"](path)
    if prefix != "before":
        kit = load_kit()
        # the takeoff frame: the roost of the crow nearest where the camera looks
        roost = None
        if takeoff:
            look = G["CAMS"][takeoff][1]
            best = 1e9
            for m in data["stations"][0].get("life") or []:
                if m["kind"] == "Crow":
                    p = m["p"]
                    d = (p[0] - look[0]) ** 2 + (p[1] - look[1]) ** 2 + (p[2] - data.get("edgeZ", 7) - look[2]) ** 2
                    if d < best:
                        best, roost = d, m["attrs"].get("Roost")
        life(data, kit, roost)
    if takeoff:
        cams = G["CAMS"]
        G["CAMS"] = {takeoff: cams[takeoff]}
        G["shoot"](prefix)
        G["CAMS"] = cams
    else:
        G["shoot"](prefix)
print("rendered", OUTDIR)
