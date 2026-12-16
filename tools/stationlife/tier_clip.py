"""A short walk-through clip of a remade stop on one graphics setting (Tuning.StationLook.Tiers and
Tuning.StationLife.PhoneKinds), on top of life_render.py (B15) and village_render.py (B12).

    REMAKE=1 LIFE=1 lune run visibility after.json
    blender -b --factory-startup --python tools/stationlife/tier_clip.py -- <after.json> <VillageKit.blend> \
        <village_atlas.png> <tiles_dir> <LifeKit.blend> <LifeKit.json> <out_dir> --tier=quality|performance \
        [--frames=48] [--samples=12] [--path=<file.json>] [--exposure=2.5] [--mist=1] [--lantern=900] [--glow=4]

Both settings: every lamp, lit window and its glass in the flame colour (Logic/LampTone, Tuning.StationLook).
  quality      the same lamps lit as performance (owner 12-15), a gentle flicker (Steady +- Flicker), shadows from the ShadowCap lamps nearest
               the camera within ShadowReach; crows plus everything the wind moves (signs, shutters, gates,
               tarps), moving with one gust curve.
  performance  steady lamps (Steady), no shadows; only the StationPhone LightCap lamps nearest the camera and
               any within LightAlways are lit, the rest glow in their glass only; crows only (fewer: PhoneCrows).
The camera walks a straight line (--path: {"eye": [[a],[b]], "look": [[a],[b]], "fov": n}, station axes).
Writes <out_dir>/<tier>/f####.png (0.5 scale) and <out_dir>/<tier>-counts.json (lights lit and shadowed per frame).
"""

import json
import re
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1 :]
AFTER, VKIT, VATLAS, TILES, LKIT, LJSON, OUTDIR = argv[:7]
flags = argv[7:]


def flag(name, default):
    return next((a.split("=", 1)[1] for a in flags if a.startswith(f"--{name}=")), default)


TIER = flag("tier", "quality")
FRAMES = int(flag("frames", "48"))
SAMPLES = flag("samples", "12")
PATH = flag("path", None)
PERF = TIER == "performance"
EXPOSURE = float(flag("exposure", "2.5"))  # AgX stops; the 12-14 demo used 2.5, too bright for the game's night
NIGHT = float(flag("night", "1"))  # the night sky's fill x this (Performance: Tuning.Visibility.Performance lifts)
MIST = float(flag("mist", "1"))  # the mist's colour x this (lower: darker air, less glow round the lantern)
LANTERN = float(flag("lantern", "900"))  # the carried lantern's energy
GLOW = float(flag("glow", "4"))  # glowing (Neon) glass's emission: 4 burns flame glass to white under AgX

# the game's numbers (Tuning.StationLook / StationPhone / StationLife), read from the source so they cannot drift
TUNING = (Path(__file__).resolve().parents[2] / "src/shared/Config/Tuning.luau").read_text()


def block_text(block):
    if block == "Tiers":  # StationLook's own (other blocks have a Tiers too)
        look = TUNING.index("\tStationLook = {")
        start = TUNING.index("\t\tTiers = {", look)
    else:
        start = TUNING.index("\t" + block + " = {")
    return TUNING[start:]


def num(block, key):
    return float(re.search(r"\b" + key + r" = (-?[\d.]+)", block_text(block)).group(1))


def triple(block, key):
    seg = block_text(block)
    seg = seg[seg.index(f"{key} = {{") + len(key) + 4 :]
    return [float(v) for v in seg[: seg.index("}")].split(",")]


FLAME = triple("StationLook", "Flame")
BLUE = triple("StationLook", "FlameBlue")
GLASS = num("StationLook", "Glass")
STEADY, FLICK = num("Tiers", "Steady"), num("Tiers", "Flicker")
SHADOW_CAP, SHADOW_REACH = int(num("Tiers", "ShadowCap")), num("Tiers", "ShadowReach")
LIGHT_CAP, LIGHT_ALWAYS = int(num("StationPhone", "LightCap")), num("StationPhone", "LightAlways")
PHONE_CROWS = int(num("StationLife", "PhoneCrows"))
LIFT = num("Tiers", "PhoneLift")  # Performance lamps' lift
POOL = num("Tiers", "PoolRange")  # both tiers: every lamp's reach x this (energy goes with range squared)


# Logic/LampTone, in Python
def is_lamp(c):
    top = max(c)
    if top <= 200:
        return False
    return (c[0] >= top and c[1] >= c[0] * 0.5) or min(c) > 200


def warm(c):
    t = min(max((c[2] / max(c[0], 1) - BLUE[0]) / (BLUE[1] - BLUE[0]), 0), 1)
    return [math.floor(c[i] + (FLAME[i] - c[i]) * t + 0.5) for i in range(3)]


# tone the export the way Builders/StationLook does at the server, into a copy
data = json.load(open(AFTER))
st = data["stations"][0]
for l in st.get("lights", []):
    if is_lamp(l["c"]):
        l["c"] = warm(l["c"])
for p in st["parts"]:
    if p.get("m") == "Neon" and is_lamp(p["c"]):
        f = warm(p["c"])
        p["c"] = [math.floor(v * GLASS + 0.5) for v in f] if max(p["c"]) > 230 else f
if PERF:  # Performance: crows only, the first PhoneCrows of them
    st["life"] = [m for m in st.get("life") or [] if m["kind"] == "Crow" and m["attrs"].get("Order", 1) <= PHONE_CROWS]
out = Path(OUTDIR)
(out / TIER).mkdir(parents=True, exist_ok=True)
toned = out / f"toned-{TIER}.json"
json.dump(data, open(toned, "w"))

here = Path(__file__).resolve().parent
src = (here / "life_render.py").read_text()
src = src[: src.index("passes = (")]
sys.argv = ["blender", "--", str(toned), str(toned), VKIT, VATLAS, TILES, LKIT, LJSON, str(out), f"--samples={SAMPLES}"]
G = {"__name__": "life_render", "__file__": str(here / "life_render.py")}
exec(compile(src, "life_render.py", "exec"), G)
V = G["G"]  # village_render's namespace

# record the stop's lights as they are made (village_render.light)
LIGHTS = []


def light(pos, energy, colour, size):
    d = bpy.data.lights.new("l", "POINT")
    d.energy, d.color, d.shadow_soft_size = energy, colour, size
    o = bpy.data.objects.new("l", d)
    o.location = V["W"](*pos)
    o.visible_camera = False  # Cycles draws a sized point light as a ball: the game never shows the light itself
    o.visible_glossy = False
    V["COLL"].objects.link(o)
    LIGHTS.append((o, energy * POOL**2))


V["light"] = light
V["reset"]()
V["night"]()
V["import_station"](str(toned))
kit = G["load_kit"]()
T, rot, put, CONVERT, INV = G["T"], G["rot"], G["put"], V["CONVERT"], G["INV"]
edge = data.get("edgeZ", 7)


def noise(t, seed):
    return 0.5 * math.sin(t * 2.3 + seed * 1.7) + 0.3 * math.sin(t * 5.1 + seed * 0.7) + 0.2 * math.sin(t * 9.7 + seed)


def gust(t):
    return 0.15 + 0.85 * max(0.0, math.sin(t * 2 * math.pi / 11)) ** 2


# the moving pieces, posed per frame (Logic/StationLife's motions, simplified)
MOVERS = []  # (object, base matrix function of t)
for m in st.get("life") or []:
    kind, a = m["kind"], m["attrs"]
    M = V["frame_matrix"](m["p"], m["r"], edge)
    seed = a.get("Seed", 0)

    def add(name, fn, scale=(1, 1, 1)):
        o = bpy.data.objects.new(name, kit[name])
        V["COLL"].objects.link(o)
        MOVERS.append((o, fn, scale))

    if kind == "Crow":
        yaw0 = ((seed % 23) / 23 - 0.5) * 1.6
        add("CrowPerch", lambda t, M=M: M, (1.2,) * 3)
        neck = tuple(v * 1.2 for v in G["PERCH_NECK"])
        # Quality: quick head snaps; Performance: no idle head turns
        add("CrowHead", lambda t, M=M, y=yaw0, s=seed, n=neck: M @ T(*n) @ rot("Y", y + (0 if PERF else 0.6 * round(math.sin(t * 0.9 + s)))), (1.2,) * 3)
    elif kind == "Shutter":
        side = a.get("Side", -1)
        w, h = a.get("Width", 2), a.get("Height", 5)
        hinge = M @ rot("Y", math.pi) if side > 0 else M
        add("Shutter", lambda t, H=hinge, sd=side, s=seed: H @ rot("Y", (1 if sd > 0 else -1) * (1.2 + 0.9 * gust(t) * math.sin(t * 1.6 + s))), (w / 2, h / 5, 1))
    elif kind == "Gate":
        add("Gate", lambda t, M=M, s=seed: M @ rot("Y", -0.55 - 0.3 * gust(t) * math.sin(t * 0.8 + s)))
    elif kind == "Sign":
        add("SignArm", lambda t, M=M: M)
        add("SignBoard", lambda t, M=M: M @ T(*G["SIGN_EYES"]) @ rot("Z", 0.22 * gust(t) * math.sin(t * 2.2)))
    elif kind == "Tarp":
        w, h = a.get("Width", 4), a.get("Height", 5)
        add("TarpBatten", lambda t, M=M: M @ T(0, 0.1, 0), ((w + 0.4) / 4.4, 1, 1))
        for i, name in enumerate(("TarpA", "TarpB", "TarpC"), 1):
            sx = w / 3 / G["SIZES"][name]["size"][0] * 1.08
            add(name, lambda t, M=M, i=i, s=seed: M @ T((i - 2) * w / 3, -0.05, 0.05 * i) @ rot("X", -(0.3 + 0.5 * gust(t) * (0.5 + 0.5 * math.sin(t * 4 + i + s)))), (sx, h / 5, 1))

path = json.load(open(PATH)) if PATH else {"eye": [[6, 5.5, 20], [-40, 5.5, 96]], "look": [[-40, 8, 60], [-100, 9, 200]], "fov": 64}
sc = bpy.context.scene
sc.render.engine = "CYCLES"
sc.cycles.device = "CPU"
sc.cycles.samples = int(SAMPLES)
sc.cycles.use_denoising = True
sc.cycles.volume_step_rate = 4.0
sc.cycles.seed = 7  # the same noise every frame: no shimmer from the sampler
sc.render.resolution_x, sc.render.resolution_y = 1280, 720
sc.render.resolution_percentage = 50
sc.render.threads_mode, sc.render.threads = "FIXED", 4
sc.view_settings.view_transform = "AgX"
sc.view_settings.exposure = EXPOSURE
if NIGHT != 1:  # the game's readability floor raises the ambient, not the lamps: lift the sky's fill
    bg = sc.world.node_tree.nodes["Background"]
    bg.inputs[1].default_value *= NIGHT
    for o in sc.objects:
        if o.type == "LIGHT" and o.data.type == "SUN":
            o.data.energy *= NIGHT
for mat in bpy.data.materials:
    bsdf = mat.node_tree.nodes.get("Principled BSDF") if mat.use_nodes and mat.node_tree else None
    if bsdf and bsdf.inputs["Emission Strength"].default_value == 4:
        bsdf.inputs["Emission Strength"].default_value = GLOW
# A lamp's glass holds its light: in the render the light burns the glass to white from inside, where the game
# draws it as glowing glass. Each part a light sits in becomes flame glass (StationLook Glass) that the light
# passes through.
flame_glass = bpy.data.materials.new("flame-glass")
flame_glass.use_nodes = True
nt = flame_glass.node_tree
nt.nodes.remove(nt.nodes["Principled BSDF"])
em = nt.nodes.new("ShaderNodeEmission")  # glow only: no glare from the light right behind it
em.inputs["Color"].default_value = (*V["lin"](V["srgb"](*[math.floor(v * GLASS + 0.5) for v in FLAME])), 1)
em.inputs["Strength"].default_value = GLOW
nt.links.new(em.outputs[0], nt.nodes["Material Output"].inputs["Surface"])
spots = [o.location.copy() for o, _ in LIGHTS]  # (matrix_world is not updated until the scene is evaluated)
for o in list(V["COLL"].objects):
    if o.type != "MESH" or max(o.dimensions) > 4:
        continue
    inv = o.matrix_world.inverted()
    for p in spots:
        q = inv @ p
        if all(abs(c) <= 0.55 for c in q):  # the base meshes are unit cubes about the origin
            o.material_slots[0].material = flame_glass
            o.visible_shadow = False
            break
mist = bpy.data.materials.get("mist")
if mist:
    vol = next(n for n in mist.node_tree.nodes if n.type == "PRINCIPLED_VOLUME")
    vol.inputs["Color"].default_value = (0.6 * MIST, 0.62 * MIST, 0.7 * MIST, 1)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
V["COLL"].objects.link(cam)
cam.data.sensor_fit = "HORIZONTAL"
cam.data.angle = math.radians(path["fov"])
cam.data.clip_end = 3000
sc.camera = cam
lantern = bpy.data.objects.new("lantern", bpy.data.lights.new("lantern", "POINT"))
lantern.data.energy, lantern.data.color, lantern.data.shadow_soft_size = LANTERN, (1.0, 0.72, 0.42), 0.2
V["COLL"].objects.link(lantern)

counts = []
for f in range(FRAMES):
    u = f / max(FRAMES - 1, 1)
    t = f / 12  # 12 frames a second
    eye = [a + (b - a) * u for a, b in zip(*path["eye"])]
    look = [a + (b - a) * u for a, b in zip(*path["look"])]
    e, lk = V["W"](*eye), V["W"](*look)
    cam.location = e
    cam.rotation_euler = (lk - e).to_track_quat("-Z", "Y").to_euler()
    lantern.location = e + (lk - e).normalized() * 2.5 + Vector((0, 0, -2.2))
    dist = [(o.location - e).length for o, _ in LIGHTS]
    order = sorted(range(len(LIGHTS)), key=lambda i: dist[i])
    lit = shadowed = 0
    for rank, i in enumerate(order):
        o, energy = LIGHTS[i]
        if PERF:
            on = rank < LIGHT_CAP or dist[i] <= LIGHT_ALWAYS  # Logic/LightBudget.keep
            o.data.energy = energy * STEADY * LIFT if on else 0.0
            o.hide_render = not on
            o.data.use_shadow = False
        else:  # the same pools as Performance (owner 12-15), with flicker and shadows
            on = rank < LIGHT_CAP or dist[i] <= LIGHT_ALWAYS
            o.hide_render = not on
            o.data.energy = energy * (STEADY + FLICK * noise(t, i * 1.37)) if on else 0.0
            cast = rank < SHADOW_CAP and dist[i] <= SHADOW_REACH  # Logic/LightBudget.shadowed
            o.data.use_shadow = cast
            shadowed += cast
        lit += on
    counts.append({"frame": f, "lights": len(LIGHTS), "lit": lit, "shadowed": shadowed})
    for o, fn, scale in MOVERS:
        from mathutils import Matrix

        o.matrix_world = CONVERT @ fn(t) @ Matrix.Diagonal((*scale, 1)) @ INV
    sc.render.filepath = str(out / TIER / f"f{f:04d}.png")
    bpy.ops.render.render(write_still=True)
json.dump(counts, open(out / f"{TIER}-counts.json", "w"), indent=0)
print("rendered", out / TIER)
