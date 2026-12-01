"""Before and after renders of a remade stop, from the game's own build (B12, the station remake).

    REMAKE=1 lune run visibility after.json  &&  lune run visibility before.json
    blender -b --python tools/stationkit/village_render.py -- <before.json> <after.json> <VillageKit.blend> \
        <atlas.png> <tiles_dir> <out_dir> [--samples=32] [--only=<camera>] [--after-only]

Both exports come from .lune/visibility (StationBuilder, headless): `before` is the stop as the game builds
it today; `after` is the same seed with Tuning.StationRemake forced on, every village piece recorded at
its anchor (Builders/VillageDress) and the primitives it replaces gone. So the two pictures differ only
by the remake, from the same cameras under the same night (the 11-13 prototype's moonlit night and mist),
with a carried lantern at the eye as a player has.

Roblox's materials are approximated the same way in both: brick, setts, slate and planks from the
settlement kit's tiles, grass, earth and mud as rough procedural surfaces, all tinted by the part's colour.
Writes <out_dir>/{before,after}-<camera>.png at 0.5 scale.
"""

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
BEFORE, AFTER, KIT, ATLAS, TILES, OUT = (Path(a).resolve() for a in argv[:6])
OUT.mkdir(parents=True, exist_ok=True)
SAMPLES = int(next((a.split("=", 1)[1] for a in argv if a.startswith("--samples=")), "32"))
TIER = next((a.split("=", 1)[1] for a in argv if a.startswith("--tier=")), "quality")
# the kit pieces on the tree atlas (village_kit.py writes "atlas": "Trees" for them into VillageKit.json)
TREE_PIECES = {"OakDeadA", "OakDeadALite", "OakDeadB", "OakDeadBLite", "OakStag", "OakStagLite", "PoplarDead",
               "PoplarDeadLite", "SaplingA", "SaplingB", "Hedge", "HedgeLite", "Thicket", "ThicketLite", "PineDead",
               "PineDeadLite", "PineDying", "PineDyingLite", "BirchDead", "BirchDeadLite", "Snag", "SnagLite", "RoofClay",
               "Woodpile", "WoodpileLite", "Brash", "BrashLite", "Bramble", "BrambleLite"}
ONLY = next((a.split("=", 1)[1] for a in argv if a.startswith("--only=")), None)
CONVERT = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))  # Roblox -> Blender


def W(x, y, z):
    return Vector((x, -z, y))


def lin(c):
    return tuple(max(0.0, v) ** 2.2 for v in c)


def srgb(r, g, b):
    return (r / 255, g / 255, b / 255)


# ------------------------------------------------------------------------- Roblox material stand-ins
TILE = {"Brick": ("tile_brick", 6.0), "Cobblestone": ("tile_setts", 7.0), "Slate": ("tile_slate", 6.0),
        "WoodPlanks": ("tile_plank", 6.0), "Wood": ("tile_plank", 8.0)}
ROUGH = {"Grass": (0.55, 18.0), "Ground": (0.35, 10.0), "Mud": (0.25, 6.0), "Concrete": (0.12, 8.0),
         "Plaster": (0.1, 10.0), "CorrodedMetal": (0.4, 4.0)}
CACHE = {}


def tile_image(name):
    key = "img_" + name
    if key not in bpy.data.images:
        img = bpy.data.images.load(str(TILES / f"{name}_color.png"))
        img.name = key
    return bpy.data.images[key]


def material(c, m, t):
    key = (tuple(c), m, round(t, 2))
    if key in CACHE:
        return CACHE[key]
    mat = bpy.data.materials.new(str(key))
    mat.use_nodes = True
    nt = mat.node_tree
    b = nt.nodes["Principled BSDF"]
    col = (*lin(srgb(*c)), 1)
    b.inputs["Base Color"].default_value = col
    b.inputs["Roughness"].default_value = 0.35 if m in ("Metal", "Glass", "SmoothPlastic", "Marble") else 0.88
    if m in TILE:
        name, scale = TILE[m]
        # world-space triplanar: each face takes the tile from the plane it faces, so a tile keeps its
        # size and its way up on every part, however the part is turned
        geo = nt.nodes.new("ShaderNodeNewGeometry")
        pos = nt.nodes.new("ShaderNodeVectorMath")
        pos.operation = "SCALE"
        pos.inputs["Scale"].default_value = 1 / scale
        nt.links.new(geo.outputs["Position"], pos.inputs[0])
        sep = nt.nodes.new("ShaderNodeSeparateXYZ")
        nt.links.new(pos.outputs["Vector"], sep.inputs[0])
        nrm = nt.nodes.new("ShaderNodeVectorMath")
        nrm.operation = "ABSOLUTE"
        nt.links.new(geo.outputs["Normal"], nrm.inputs[0])
        nsep = nt.nodes.new("ShaderNodeSeparateXYZ")
        nt.links.new(nrm.outputs["Vector"], nsep.inputs[0])
        total = None
        for (ua, va, wa) in (("Y", "Z", "X"), ("X", "Z", "Y"), ("X", "Y", "Z")):
            cmb = nt.nodes.new("ShaderNodeCombineXYZ")
            nt.links.new(sep.outputs[ua], cmb.inputs["X"])
            nt.links.new(sep.outputs[va], cmb.inputs["Y"])
            tex = nt.nodes.new("ShaderNodeTexImage")
            tex.image = tile_image(name)
            nt.links.new(cmb.outputs["Vector"], tex.inputs["Vector"])
            pw = nt.nodes.new("ShaderNodeMath")
            pw.operation = "POWER"
            pw.inputs[1].default_value = 8.0
            nt.links.new(nsep.outputs[wa], pw.inputs[0])
            sc = nt.nodes.new("ShaderNodeVectorMath")
            sc.operation = "SCALE"
            nt.links.new(tex.outputs["Color"], sc.inputs[0])
            nt.links.new(pw.outputs[0], sc.inputs["Scale"])
            wsum = pw
            if total is None:
                total, weights = sc, pw
            else:
                add = nt.nodes.new("ShaderNodeVectorMath")
                add.operation = "ADD"
                nt.links.new(total.outputs["Vector"], add.inputs[0])
                nt.links.new(sc.outputs["Vector"], add.inputs[1])
                total = add
                wadd = nt.nodes.new("ShaderNodeMath")
                wadd.operation = "ADD"
                nt.links.new(weights.outputs[0], wadd.inputs[0])
                nt.links.new(wsum.outputs[0], wadd.inputs[1])
                weights = wadd
        inv = nt.nodes.new("ShaderNodeMath")
        inv.operation = "DIVIDE"
        inv.inputs[0].default_value = 1.0
        nt.links.new(weights.outputs[0], inv.inputs[1])
        norm = nt.nodes.new("ShaderNodeVectorMath")
        norm.operation = "SCALE"
        nt.links.new(total.outputs["Vector"], norm.inputs[0])
        nt.links.new(inv.outputs[0], norm.inputs["Scale"])
        mul = nt.nodes.new("ShaderNodeVectorMath")
        mul.operation = "MULTIPLY"
        nt.links.new(norm.outputs["Vector"], mul.inputs[0])
        mul.inputs[1].default_value = tuple(min(1.0, v * 2.2) for v in col[:3])
        nt.links.new(mul.outputs["Vector"], b.inputs["Base Color"])
    elif m in ROUGH:
        amount, scale = ROUGH[m]
        noise = nt.nodes.new("ShaderNodeTexNoise")
        noise.inputs["Scale"].default_value = scale / 10
        noise.inputs["Detail"].default_value = 8
        geo = nt.nodes.new("ShaderNodeNewGeometry")
        nt.links.new(geo.outputs["Position"], noise.inputs["Vector"])
        ramp = nt.nodes.new("ShaderNodeMapRange")
        ramp.inputs["To Min"].default_value = 1 - amount
        ramp.inputs["To Max"].default_value = 1 + amount
        nt.links.new(noise.outputs["Fac"], ramp.inputs["Value"])
        mul = nt.nodes.new("ShaderNodeVectorMath")
        mul.operation = "SCALE"
        mul.inputs[0].default_value = col[:3]
        nt.links.new(ramp.outputs["Result"], mul.inputs["Scale"])
        nt.links.new(mul.outputs["Vector"], b.inputs["Base Color"])
    if m == "Neon":
        b.inputs["Emission Color"].default_value = col
        b.inputs["Emission Strength"].default_value = 4
    if t > 0.01:
        b.inputs["Alpha"].default_value = 1 - t
    CACHE[key] = mat
    return mat


MESHES = {}


def base(code):
    if code in MESHES:
        return MESHES[code]
    bm = bmesh.new()
    if code == "S":
        bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=8, radius=0.5)
    elif code == "C":
        bmesh.ops.create_cone(bm, cap_ends=True, segments=16, radius1=0.5, radius2=0.5, depth=1)
        bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0), matrix=Matrix.Rotation(math.pi / 2, 3, "Y"))
    elif code == "W":
        vs = [bm.verts.new(p) for p in ((-.5, -.5, -.5), (.5, -.5, -.5), (-.5, -.5, .5), (.5, -.5, .5), (-.5, .5, .5), (.5, .5, .5))]
        for f in ((0, 2, 3, 1), (2, 4, 5, 3), (0, 4, 2), (1, 3, 5), (0, 1, 5, 4)):
            bm.faces.new([vs[i] for i in f])
    else:
        bmesh.ops.create_cube(bm, size=1.0)
    me = bpy.data.meshes.new(code)
    bm.to_mesh(me)
    bm.free()
    MESHES[code] = me
    return me


def light(pos, energy, colour, size):
    data = bpy.data.lights.new("l", "POINT")
    data.energy = energy
    data.color = colour
    data.shadow_soft_size = size
    o = bpy.data.objects.new("l", data)
    o.location = W(*pos)
    COLL.objects.link(o)


def frame_matrix(p, r, edge):
    x, y, z = p
    return Matrix(((r[0], r[3], r[6], x), (r[1], r[4], r[7], y), (r[2], r[5], r[8], z - edge), (0, 0, 0, 1)))


def import_station(path):
    data = json.load(open(path))
    edge = data.get("edgeZ", 7)
    st = data["stations"][0]
    for part in st["parts"]:
        if part.get("t", 0) > 0.98:
            continue
        o = bpy.data.objects.new("p", base(part["s"]))
        o.matrix_world = CONVERT @ frame_matrix(part["p"], part["r"], edge) @ Matrix.Diagonal((*part["z"], 1))
        COLL.objects.link(o)
        if not o.data.materials:
            o.data.materials.append(None)
        o.material_slots[0].link = "OBJECT"
        o.material_slots[0].material = material(part["c"], part["m"], part.get("t", 0))
    for l in st.get("lights", []):
        x, y, z = l["p"]
        light((x, y, z - edge), l["b"] * l["r"] ** 2 * 2.5, srgb(*l["c"]), 0.3)
    kit = {}
    if st.get("village"):
        with bpy.data.libraries.load(str(KIT)) as (src, dst):
            names = list(src.meshes)
            dst.meshes = list(names)
        # by the blend file's own names: a second scene's load comes in renamed (Hedge.001)
        for name, me in zip(names, dst.meshes):
            kit[name] = me
        atlas = bpy.data.materials.new("atlas")
        atlas.use_nodes = True
        tex = atlas.node_tree.nodes.new("ShaderNodeTexImage")
        tex.image = bpy.data.images.load(str(ATLAS))
        bsdf = atlas.node_tree.nodes["Principled BSDF"]
        bsdf.inputs["Roughness"].default_value = 0.85
        atlas.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        trees = atlas.copy()  # the trees, hedges and thickets: their own atlas beside the village one
        trees.node_tree.nodes["Image Texture"].image = bpy.data.images.load(str(Path(ATLAS).parent / "tree_atlas.png"))
        trees.node_tree.nodes["Principled BSDF"].inputs["Specular IOR Level"].default_value = 0.15
        inv = CONVERT.inverted()
        for v in st["village"]:
            me = kit.get(v["piece"])
            if me is None:
                continue
            # Quality draws the detail pieces, Performance their phone versions (--tier=performance)
            if (TIER == "performance" and v.get("detail")) or (TIER != "performance" and v.get("fallback")):
                continue
            me.materials.clear()
            me.materials.append(trees if v["piece"] in TREE_PIECES else atlas)
            o = bpy.data.objects.new(v["piece"], me)
            o.matrix_world = CONVERT @ frame_matrix(v["p"], v["r"], edge) @ Matrix.Diagonal((*v["scale"], 1)) @ inv
            COLL.objects.link(o)
    return data


def night():
    """The 11-13 prototype's night: a low red moon, a cold sky, thin ground mist (I-4)."""
    w = bpy.context.scene.world
    w.use_nodes = True
    bg = w.node_tree.nodes["Background"]
    bg.inputs[0].default_value = (*lin((0.055, 0.06, 0.085)), 1)
    bg.inputs[1].default_value = 0.6
    sun = bpy.data.lights.new("moon", "SUN")
    sun.energy = 0.35
    sun.color = (1.0, 0.55, 0.45)
    sun.angle = math.radians(2.0)
    o = bpy.data.objects.new("moon", sun)
    o.rotation_euler = (math.radians(68), 0, math.radians(200))
    COLL.objects.link(o)
    fill = bpy.data.lights.new("sky", "SUN")
    fill.energy = 0.06
    fill.color = (0.55, 0.65, 1.0)
    o = bpy.data.objects.new("sky", fill)
    o.rotation_euler = (math.radians(20), 0, math.radians(30))
    COLL.objects.link(o)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = W(0, 4, 180) + Vector((v.co.x * 460, v.co.y * 420, v.co.z * 16))
    me = bpy.data.meshes.new("mist")
    bm.to_mesh(me)
    bm.free()
    m = bpy.data.materials.new("mist")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.remove(nt.nodes["Principled BSDF"])
    vol = nt.nodes.new("ShaderNodeVolumePrincipled")
    vol.inputs["Color"].default_value = (0.6, 0.62, 0.7, 1)
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(geo.outputs["Position"], sep.inputs[0])
    fall = nt.nodes.new("ShaderNodeMapRange")
    fall.inputs["From Min"].default_value = 0.0
    fall.inputs["From Max"].default_value = 9.0
    fall.inputs["To Min"].default_value = 0.005
    fall.inputs["To Max"].default_value = 0.0
    nt.links.new(sep.outputs["Z"], fall.inputs["Value"])
    nt.links.new(fall.outputs["Result"], vol.inputs["Density"])
    nt.links.new(vol.outputs[0], nt.nodes["Material Output"].inputs["Volume"])
    me.materials.append(m)
    COLL.objects.link(bpy.data.objects.new("mist", me))


# station axes (x along the track, y up, z away from the train); the Halt's buildings at seed 424242
# (x and z extents from the export): booking hall -62..-22, 42..69; stationmaster's house 103..161, 42..97;
# goods shed -29..53, 174..212; inn -17..53, 258..313; houses -146..-106, 210..238 and three more
CAMS = {
    "step-off": ((4, 5.5, 26), (-42, 9, 56), 62),  # off the train, the booking hall across the forecourt
    "yard": ((52, 5.5, 214), (16, 11, 262), 62),  # up the yard to the inn (moved off a hedge in step 4)
    "cover": ((-78, 5.5, 116), (-104, 4.5, 150), 60),  # a bramble thicket and a garden hedge (step 4)
    "cottage": ((-104, 5.2, 174), (-128, 9, 212), 60),  # a cottage's front from across its yard
    "gable": ((-74, 5.5, 196), (-112, 13, 226), 60),  # a cottage's gable end, its bargeboards and stack
    "lane": ((-56, 5.5, 128), (-112, 9, 290), 62),  # between the goods shed and the cottages
    "aerial": ((-60, 190, -110), (10, 0, 170), 55),
}


# --cams=<file.json>: {name: [eye, look, fov]} in station axes, for the other stop types (step 5)
CAMS_FILE = next((a.split("=", 1)[1] for a in argv if a.startswith("--cams=")), None)
if CAMS_FILE:
    CAMS = {k: (tuple(v[0]), tuple(v[1]), v[2]) for k, v in json.load(open(CAMS_FILE)).items()}


def shoot(prefix):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = SAMPLES
    sc.cycles.use_denoising = True
    sc.cycles.volume_step_rate = 4.0
    sc.render.resolution_x, sc.render.resolution_y = 1600, 900
    sc.render.resolution_percentage = 50
    sc.view_settings.view_transform = "AgX"
    sc.view_settings.exposure = 2.5
    for name, (eye, look, fov) in CAMS.items():
        if ONLY and name != ONLY:
            continue
        cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
        COLL.objects.link(cam)
        e, l = W(*eye), W(*look)
        cam.location = e
        cam.rotation_euler = (l - e).to_track_quat("-Z", "Y").to_euler()
        cam.data.sensor_fit = "HORIZONTAL"
        cam.data.angle = math.radians(fov)
        cam.data.clip_end = 3000
        sc.camera = cam
        lantern = None
        if name != "aerial":  # the lantern a player carries, at the hip a little ahead
            lantern = bpy.data.lights.new("lantern", "POINT")
            lantern.energy = 900
            lantern.color = (1.0, 0.72, 0.42)
            lantern.shadow_soft_size = 0.2
            lo = bpy.data.objects.new("lantern", lantern)
            fwd = (l - e).normalized()
            lo.location = e + fwd * 2.5 + Vector((0.8, 0, -2.2))
            COLL.objects.link(lo)
        sc.render.filepath = str(OUT / f"{prefix}-{name}.png")
        bpy.ops.render.render(write_still=True)
        bpy.data.objects.remove(cam)
        if lantern:
            bpy.data.objects.remove(bpy.data.objects["lantern"])


def reset():
    global COLL
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    if bpy.context.scene.world is None:
        bpy.context.scene.world = bpy.data.worlds.new("w")
    COLL = bpy.context.scene.collection


for prefix, path in (("before", BEFORE), ("after", AFTER)):
    if prefix == "before" and "--after-only" in argv:
        continue
    reset()
    night()
    import_station(path)
    shoot(prefix)
print("rendered", OUT)
