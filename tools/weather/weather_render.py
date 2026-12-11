"""Pictures of the stop weather kinds (Tuning.Weather, Config/Weather) on a remade stop, for the look gate.

    REMAKE=1 lune run visibility after.json          (with the station remake applied)
    blender -b --factory-startup --python tools/weather/weather_render.py -- <after.json> <VillageKit.blend> \
        <atlas.png> <tiles_dir> <out_dir> [--samples=24] [--kinds=Snow,ThickFog] [--cam=step-off]

The stop, its night, its materials and the carried lantern come from tools/stationkit/village_render.py
(same cameras), so these sit beside the remake's own pictures. On top, each kind's weather as the client
draws it, in Blender's terms:
  * the air: a fog volume whose thickness follows the kind's Atmosphere density over the night's, tinted by
    the kind's air colour; ground mist and fog banks as low, uneven volume; a storm's dimmer moon
  * falling snow as flakes, rain as streaks, leaning with the kind's wind (one still frame of them)
  * settled snow or hoarfrost on everything facing up in the yard and on the roofs (the platform stays
    swept), at the kind's cover by departure, so the picture shows the stop at the end of its dwell
It is a stand-in for Roblox's particles and Atmosphere: judge the mood and the readability, then confirm
in Studio. Writes <out_dir>/weather-<kind>-<camera>.png at 0.5 scale.
"""

import math
import random
import re
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
AFTER, KIT, ATLAS, TILES, OUT = (Path(a).resolve() for a in argv[:5])
KINDS_ARG = next((a.split("=", 1)[1] for a in argv if a.startswith("--kinds=")), None)
CAM = next((a.split("=", 1)[1] for a in argv if a.startswith("--cam=")), "step-off")
HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent

# the renderer's scene builders, without its own before/after loop
source = (ROOT / "tools/stationkit/village_render.py").read_text()
source = source[: source.index("\nfor prefix, path in (")]
sys.argv = [sys.argv[0], "--", "unused.json", str(AFTER), str(KIT), str(ATLAS), str(TILES), str(OUT),
            next((a for a in argv if a.startswith("--samples=")), "--samples=24"), f"--only={CAM}"]
vr = {"__name__": "village_render"}
exec(compile(source, "village_render.py", "exec"), vr)
W = vr["W"]


def read_kinds():
    """Config/Weather's kinds, read from the Luau table (fields used here only)."""
    text = (ROOT / "src/shared/Config/Weather.luau").read_text()
    consts = {}
    for name, body in re.findall(r"local (\w+_AIR) = \{([^}]*)\}", text):
        consts[name] = [float(v) for v in re.findall(r"[\d.]+", body)]
    kinds = {}
    block = text[text.index("local Kinds"): text.index("-- What each country")]
    block = re.sub(r"\n\t(\w+) = \{\},", r"\n\t\1 = {\n\t},", block)  # empty kinds (Clear)
    for name, body in re.findall(r"\n\t(\w+) = \{(.*?)\n\t\}?,", block, re.S):
        d = {}
        for key, val in re.findall(r"(\w+) = ([^,\n]+)", body):
            val = val.strip()
            if val.startswith('"'):
                d[key] = val.strip('"')
            elif val in consts:
                d[key] = consts[val]
            elif val == "true":
                d[key] = True
            elif val.startswith("{"):
                d[key] = [float(v) for v in re.findall(r"[\d.]+", val)]
            else:
                try:
                    d[key] = float(val)
                except ValueError:
                    pass
        for key, body2 in re.findall(r"(\w+) = \{([^}]*)\}", body):
            d[key] = [float(v) for v in re.findall(r"[\d.]+", body2)]
        kinds[name] = d
    kinds.setdefault("Clear", {})
    return kinds


KINDS = read_kinds()
ORDER = ["Clear", "LightSnow", "Snow", "Snowstorm", "LyingSnow", "LightRain", "Rain", "Thunderstorm",
         "LightFog", "ThickFog", "GroundMist", "FreezingFog"]
EYE, LOOK, _ = vr["CAMS"][CAM]
PLATFORM_Z = 22  # studs from the edge: the swept platform (no snow on it)


# ------------------------------------------------------------------------- the air
def fog_volume(d):
    density = d.get("density", 0)
    banks = d.get("banks", 0)
    mist = d.get("mist", 0)
    air = d.get("air", [150, 158, 156, 0])
    if density <= 0 and mist <= 0:
        return
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    centre = W(EYE[0], 30, EYE[2] + 120)
    for v in bm.verts:
        v.co = centre + Vector((v.co.x * 520, v.co.y * 520, v.co.z * 60))
    me = bpy.data.meshes.new("weather_air")
    bm.to_mesh(me)
    bm.free()
    m = bpy.data.materials.new("weather_air")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.remove(nt.nodes["Principled BSDF"])
    vol = nt.nodes.new("ShaderNodeVolumePrincipled")
    tint = [c / 255 for c in air[:3]]
    share = air[3] if len(air) > 3 else 0
    base = (0.55, 0.6, 0.68)
    col = [b + (t - b) * min(1, share * 1.4) for b, t in zip(base, tint)]
    vol.inputs["Color"].default_value = (*col, 1)
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(geo.outputs["Position"], sep.inputs[0])
    # thickness by height: the air's own (Atmosphere density, studs^-1 as Roblox's distance falloff
    # reads it), a knee-deep mist, and banks that come and go with a slow noise
    air_d = density * 0.018  # ThickFog: about half gone by 60 studs, as a Hollow's cut sight (65)
    height = nt.nodes.new("ShaderNodeMapRange")
    height.inputs["From Min"].default_value = 0
    height.inputs["From Max"].default_value = 40
    height.inputs["To Min"].default_value = air_d
    height.inputs["To Max"].default_value = air_d * 0.45
    nt.links.new(sep.outputs["Z"], height.inputs["Value"])
    low = nt.nodes.new("ShaderNodeMapRange")
    low.inputs["From Min"].default_value = 0.2
    low.inputs["From Max"].default_value = 3.2
    low.inputs["To Min"].default_value = 0.05 * mist
    low.inputs["To Max"].default_value = 0
    nt.links.new(sep.outputs["Z"], low.inputs["Value"])
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 0.025
    noise.inputs["Detail"].default_value = 3
    nt.links.new(geo.outputs["Position"], noise.inputs["Vector"])
    lumps = nt.nodes.new("ShaderNodeMapRange")
    lumps.inputs["From Min"].default_value = 0.45
    lumps.inputs["From Max"].default_value = 0.7
    lumps.inputs["To Min"].default_value = 0
    lumps.inputs["To Max"].default_value = 0.007 * banks
    nt.links.new(noise.outputs["Fac"], lumps.inputs["Value"])
    lumps_h = nt.nodes.new("ShaderNodeMapRange")
    lumps_h.inputs["From Min"].default_value = 2
    lumps_h.inputs["From Max"].default_value = 24
    lumps_h.inputs["To Min"].default_value = 1
    lumps_h.inputs["To Max"].default_value = 0
    nt.links.new(sep.outputs["Z"], lumps_h.inputs["Value"])
    bank = nt.nodes.new("ShaderNodeMath")
    bank.operation = "MULTIPLY"
    nt.links.new(lumps.outputs["Result"], bank.inputs[0])
    nt.links.new(lumps_h.outputs["Result"], bank.inputs[1])
    add1 = nt.nodes.new("ShaderNodeMath")
    add1.operation = "ADD"
    nt.links.new(height.outputs["Result"], add1.inputs[0])
    nt.links.new(low.outputs["Result"], add1.inputs[1])
    add2 = nt.nodes.new("ShaderNodeMath")
    add2.operation = "ADD"
    nt.links.new(add1.outputs[0], add2.inputs[0])
    nt.links.new(bank.outputs[0], add2.inputs[1])
    nt.links.new(add2.outputs[0], vol.inputs["Density"])
    nt.links.new(vol.outputs[0], nt.nodes["Material Output"].inputs["Volume"])
    me.materials.append(m)
    vr["COLL"].objects.link(bpy.data.objects.new("weather_air", me))
    # the night's own thin mist is the clear air's: thick weather replaces it
    if "mist" in bpy.data.objects and density > 0.08:
        bpy.data.objects.remove(bpy.data.objects["mist"])


def dim_moon(d):
    dim = d.get("dim", 0)
    for name in ("moon", "sky"):
        o = bpy.data.objects.get(name)
        if o and o.type == "LIGHT":
            o.data.energy *= 1 - dim
    w = bpy.context.scene.world
    if w and w.use_nodes:
        bg = w.node_tree.nodes.get("Background")
        if bg:
            bg.inputs["Strength"].default_value *= 1 - dim


# ------------------------------------------------------------------------- what falls
def falling(d, rng):
    fall = d.get("fall")
    if not fall:
        return
    rate = d.get("rate", 0) + d.get("heavy", 0) * 0.6
    wind = d.get("wind", 0)
    eye = W(*EYE)
    look = W(*LOOK)
    fwd = (look - eye)
    fwd.z = 0
    fwd.normalize()
    bm = bmesh.new()
    count = int((9000 if fall == "Snow" else 6500) * rate)
    if fall == "Snow":
        lean = Vector((-0.6, 0.4, -1)).normalized() if wind < 10 else Vector((-1.4, 0.6, -1)).normalized()
        length = 0.1 + min(wind, 30) * 0.01  # flakes smear with the shutter, a storm's most
    else:
        lean = Vector((-wind * 0.012, 0, -1)).normalized()
        length = 2.6
    for _ in range(count):
        # spread in front of the camera, densest near it, out to 140 studs
        r = 6 + (rng.random() ** 1.5) * 140
        a = (rng.random() - 0.5) * math.radians(95)
        side = Vector((-fwd.y, fwd.x, 0))
        p = eye + (fwd * math.cos(a) + side * math.sin(a)) * r
        p.z = rng.uniform(0.2, 34)
        # flakes at the size the game draws them (WeatherFx: about a fifth of a stud across close by)
        size = rng.uniform(0.03, 0.045) if fall == "Snow" else rng.uniform(0.004, 0.007)
        size *= 1 + min(r, 60) / 40  # far ones a little bigger, as the game's far layer is
        a0 = p - lean * length * 0.5
        a1 = p + lean * length * 0.5
        ret = bmesh.ops.create_icosphere(bm, subdivisions=1, radius=size)
        verts = ret["verts"]
        for v in verts:
            t = v.co.dot(lean) / max(size, 1e-6)
            v.co = (a0 + a1) * 0.5 + v.co + lean * (length * 0.5 * max(-1, min(1, t)))
    me = bpy.data.meshes.new("weather_fall")
    bm.to_mesh(me)
    bm.free()
    m = bpy.data.materials.new("weather_fall")
    m.use_nodes = True
    p = m.node_tree.nodes["Principled BSDF"]
    if fall == "Snow":
        p.inputs["Base Color"].default_value = (0.92, 0.94, 0.98, 1)
        p.inputs["Roughness"].default_value = 0.7
        p.inputs["Emission Color"].default_value = (0.7, 0.75, 0.85, 1)
        p.inputs["Emission Strength"].default_value = 0.02
    else:
        p.inputs["Base Color"].default_value = (0.55, 0.6, 0.66, 1)
        p.inputs["Roughness"].default_value = 0.15
        p.inputs["Alpha"].default_value = 0.22
    me.materials.append(m)
    o = bpy.data.objects.new("weather_fall", me)
    o.visible_shadow = False
    vr["COLL"].objects.link(o)


def rime(d, rng):
    if not d.get("rime"):
        return
    bm = bmesh.new()
    eye = W(*EYE)
    for _ in range(900):
        p = eye + Vector((rng.uniform(-30, 30), rng.uniform(-60, 4), 0))
        p.z = rng.uniform(1, 14)
        ret = bmesh.ops.create_icosphere(bm, subdivisions=1, radius=rng.uniform(0.02, 0.04))
        for v in ret["verts"]:
            v.co += p
    me = bpy.data.meshes.new("rime")
    bm.to_mesh(me)
    bm.free()
    m = bpy.data.materials.new("rime")
    m.use_nodes = True
    p = m.node_tree.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = (0.8, 0.88, 1, 1)
    p.inputs["Emission Color"].default_value = (0.8, 0.88, 1, 1)
    p.inputs["Emission Strength"].default_value = 0.6
    me.materials.append(m)
    o = bpy.data.objects.new("rime", me)
    o.visible_shadow = False
    vr["COLL"].objects.link(o)


# ------------------------------------------------------------------------- what lies
UNDO = []  # (node tree, output socket, original surface, nodes added): the renderer keeps its materials


def undo_lying():
    for nt, out, src, added in UNDO:
        nt.links.new(src, out.inputs["Surface"])
        for n in added:
            nt.nodes.remove(n)
    UNDO.clear()


def lying(d, cover):
    if cover <= 0:
        return
    frost = bool(d.get("frost"))
    for m in list(bpy.data.materials):
        if not m.use_nodes or m.name.startswith(("weather_", "rime", "mist")):
            continue
        nt = m.node_tree
        out = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"), None)
        if out is None or not out.inputs["Surface"].links:
            continue
        src = out.inputs["Surface"].links[0].from_socket
        if src.node.type == "EMISSION":
            continue
        snow = nt.nodes.new("ShaderNodeBsdfPrincipled")
        snow.inputs["Base Color"].default_value = (0.78, 0.82, 0.88, 1) if frost else (0.9, 0.92, 0.95, 1)
        snow.inputs["Roughness"].default_value = 0.45 if frost else 0.75
        geo = nt.nodes.new("ShaderNodeNewGeometry")
        sep = nt.nodes.new("ShaderNodeSeparateXYZ")
        nt.links.new(geo.outputs["Normal"], sep.inputs[0])
        up = nt.nodes.new("ShaderNodeMapRange")
        up.inputs["From Min"].default_value = 0.45
        up.inputs["From Max"].default_value = 0.85
        nt.links.new(sep.outputs["Z"], up.inputs["Value"])
        # no snow on the swept platform: Blender y = -Roblox z, the platform is z < PLATFORM_Z
        psep = nt.nodes.new("ShaderNodeSeparateXYZ")
        nt.links.new(geo.outputs["Position"], psep.inputs[0])
        yard = nt.nodes.new("ShaderNodeMapRange")
        yard.inputs["From Min"].default_value = -PLATFORM_Z + 1
        yard.inputs["From Max"].default_value = -PLATFORM_Z - 1
        nt.links.new(psep.outputs["Y"], yard.inputs["Value"])
        noise = nt.nodes.new("ShaderNodeTexNoise")
        noise.inputs["Scale"].default_value = 0.35
        noise.inputs["Detail"].default_value = 6
        nt.links.new(geo.outputs["Position"], noise.inputs["Vector"])
        patch = nt.nodes.new("ShaderNodeMapRange")
        patch.inputs["From Min"].default_value = 1.05 - cover - 0.12
        patch.inputs["From Max"].default_value = 1.05 - cover + 0.12
        patch.inputs["To Max"].default_value = 0.55 if frost else 1.0
        nt.links.new(noise.outputs["Fac"], patch.inputs["Value"])
        mul = nt.nodes.new("ShaderNodeMath")
        mul.operation = "MULTIPLY"
        nt.links.new(up.outputs["Result"], mul.inputs[0])
        nt.links.new(patch.outputs["Result"], mul.inputs[1])
        mul2 = nt.nodes.new("ShaderNodeMath")
        mul2.operation = "MULTIPLY"
        nt.links.new(mul.outputs[0], mul2.inputs[0])
        nt.links.new(yard.outputs["Result"], mul2.inputs[1])
        mix = nt.nodes.new("ShaderNodeMixShader")
        nt.links.new(mul2.outputs[0], mix.inputs["Fac"])
        nt.links.new(src, mix.inputs[1])
        nt.links.new(snow.outputs[0], mix.inputs[2])
        nt.links.new(mix.outputs[0], out.inputs["Surface"])
        UNDO.append((nt, out, src, [snow, geo, sep, up, psep, yard, noise, patch, mul, mul2, mix]))


def blanket(d, cover):
    """The yard's snow as the game lays it (Scenery/StationSnow): a sheet over every yard slab, reaching
    over the seams to its neighbours, so the yard reads as one blanket. Frost is left to the overlay."""
    if cover <= 0 or d.get("frost"):
        return
    import json
    from mathutils import Matrix
    data = json.load(open(AFTER))
    edge = data.get("edgeZ", 7)
    st = data["stations"][0]
    m = bpy.data.materials.new("weather_blanket")
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.9, 0.92, 0.95, 1)
    bsdf.inputs["Roughness"].default_value = 0.75
    bsdf.inputs["Alpha"].default_value = min(1.0, 0.2 + 1.4 * cover)
    thick = 0.08 + (0.42 - 0.08) * cover
    me = vr["base"]("B")
    for part in st["parts"]:
        z = part["z"]
        yard = part.get("s", "B") == "B" and abs(z[0] - 11.88) < 0.05 and abs(z[2] - 11.88) < 0.05 and abs(z[1] - 2) < 0.05
        if not yard or part["p"][2] - edge < PLATFORM_Z:
            continue
        o = bpy.data.objects.new("weather_blanket", me)
        o.matrix_world = (CONVERT @ vr["frame_matrix"](part["p"], part["r"], edge)
                          @ Matrix.Translation((0, z[1] / 2 + 0.07, 0))  # grows both ways, as the game's sheet
                          @ Matrix.Diagonal((12.08, thick, 12.08, 1)))
        vr["COLL"].objects.link(o)
        if not me.materials:
            me.materials.append(None)
        o.material_slots[0].link = "OBJECT"
        o.material_slots[0].material = m


CONVERT = vr["CONVERT"]


def shoot_kind(kind, cover=None, tag=None):
    d = KINDS.get(kind, {})
    rng = random.Random(1234)
    vr["reset"]()
    vr["night"]()
    vr["import_station"](AFTER)
    dim_moon(d)
    fog_volume(d)
    falling(d, rng)
    rime(d, rng)
    c = d.get("cover", [0, 0])
    lying(d, c[-1] if cover is None else cover)
    blanket(d, c[-1] if cover is None else cover)
    sc = bpy.context.scene
    sc.render.use_motion_blur = False
    vr["shoot"](f"weather-{tag or kind}")
    undo_lying()


kinds = KINDS_ARG.split(",") if KINDS_ARG else ORDER
for kind in kinds:
    if ":" in kind:  # Snow:0.3 renders a kind at a set cover (the doors opening)
        name, cover = kind.split(":")
        shoot_kind(name, float(cover), f"{name}-{cover}")
    else:
        shoot_kind(kind)
print("rendered", OUT)
