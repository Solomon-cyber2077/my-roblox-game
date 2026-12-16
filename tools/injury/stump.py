"""The arm-loss stump: a tied-off sleeve over a linen-bandaged stub, no gore (owner 2026-12-14:
"sounds good with the bandaged stump"). Run:

    blender -b --python tools/injury/stump.py -- [out_dir]

Builds the left stump in studs (1 Blender unit = 1 stud, R6 arm 1 x 2 x 1, shoulder top at y = 0),
renders before (the arm simply gone, as the game does today) and after at 0.5 scale, and exports
StumpL.fbx. The right side is the same mesh turned half round in the game, so the knot sits at the back
there: never a mirror image. References: tools/injury/REFERENCES.md.
"""
import bpy, math, random, sys
from pathlib import Path
from mathutils import Vector, Euler

ROOT = Path(__file__).resolve().parent
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = Path(argv[0]) if argv else ROOT / "renders"
OUT.mkdir(parents=True, exist_ok=True)
rnd = random.Random(14)

bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)
for block in (bpy.data.meshes, bpy.data.materials):
    for item in list(block):
        block.remove(item)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.samples = 48
scene.cycles.use_denoising = True
scene.render.resolution_percentage = 50
scene.view_settings.view_transform = "AgX"
scene.world.use_nodes = True
scene.world.node_tree.nodes["Background"].inputs[0].default_value = (0.11, 0.11, 0.12, 1)


# Materials -------------------------------------------------------------------------------------
def cloth(name, base, weave_scale, bump, rough=0.9, tint_edge=None):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = rough
    coord = nt.nodes.new("ShaderNodeTexCoord")
    # two crossed waves: warp and weft
    waves = []
    for axis in ("X", "Z"):
        w = nt.nodes.new("ShaderNodeTexWave")
        w.wave_type = "BANDS"
        w.bands_direction = axis
        w.inputs["Scale"].default_value = weave_scale
        w.inputs["Distortion"].default_value = 1.2
        nt.links.new(coord.outputs["Object"], w.inputs["Vector"])
        waves.append(w)
    mix = nt.nodes.new("ShaderNodeMath")
    mix.operation = "MULTIPLY"
    nt.links.new(waves[0].outputs["Fac"], mix.inputs[0])
    nt.links.new(waves[1].outputs["Fac"], mix.inputs[1])
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 9
    noise.inputs["Detail"].default_value = 6
    nt.links.new(coord.outputs["Object"], noise.inputs["Vector"])
    # colour: base, darkened in the weave's gaps and mottled by wear
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (*[c * 0.72 for c in base], 1)
    ramp.color_ramp.elements[1].color = (*base, 1)
    add = nt.nodes.new("ShaderNodeMath")
    add.operation = "ADD"
    nt.links.new(mix.outputs[0], add.inputs[0])
    nt.links.new(noise.outputs["Fac"], add.inputs[1])
    half = nt.nodes.new("ShaderNodeMath")
    half.operation = "MULTIPLY"
    half.inputs[1].default_value = 0.55
    nt.links.new(add.outputs[0], half.inputs[0])
    nt.links.new(half.outputs[0], ramp.inputs["Fac"])
    color_out = ramp.outputs["Color"]
    if tint_edge:
        # age: linen goes faintly yellow-grey where it has been handled (dust, sweat), never red
        grime = nt.nodes.new("ShaderNodeTexNoise")
        grime.inputs["Scale"].default_value = 3.5
        nt.links.new(coord.outputs["Object"], grime.inputs["Vector"])
        gr = nt.nodes.new("ShaderNodeValToRGB")
        gr.color_ramp.elements[0].position = 0.45
        gr.color_ramp.elements[1].position = 0.75
        mixc = nt.nodes.new("ShaderNodeMixRGB")
        mixc.inputs["Color2"].default_value = (*tint_edge, 1)
        nt.links.new(grime.outputs["Fac"], gr.inputs["Fac"])
        nt.links.new(gr.outputs["Color"], mixc.inputs["Fac"])
        nt.links.new(ramp.outputs["Color"], mixc.inputs["Color1"])
        color_out = mixc.outputs["Color"]
    nt.links.new(color_out, bsdf.inputs["Base Color"])
    b = nt.nodes.new("ShaderNodeBump")
    b.inputs["Strength"].default_value = bump
    b.inputs["Distance"].default_value = 0.02
    nt.links.new(add.outputs[0], b.inputs["Height"])
    nt.links.new(b.outputs["Normal"], bsdf.inputs["Normal"])
    return m


def flat(name, color, rough=0.6):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*color, 1)
    m.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = rough
    return m


WOOL = cloth("Sleeve wool", (0.055, 0.065, 0.085), 140, 0.35)
LINEN = cloth("Linen bandage", (0.74, 0.70, 0.61), 220, 0.5, rough=0.95, tint_edge=(0.58, 0.53, 0.42))
SKIN = flat("Skin", (0.80, 0.62, 0.48))
COAT = cloth("Coat", (0.055, 0.065, 0.085), 140, 0.3)
TROUSER = flat("Trousers", (0.10, 0.09, 0.08), 0.85)


# Helpers ---------------------------------------------------------------------------------------
def rounded_box(name, size, loc, bevel, mat, segments=5, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = bpy.context.object
    o.name = name
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    m = o.modifiers.new("bevel", "BEVEL")
    m.width = bevel
    m.segments = segments
    m.limit_method = "NONE"
    o.data.materials.append(mat)
    bpy.ops.object.shade_smooth()
    return o


def jitter(o, amount, seed):
    """Hand-made unevenness: a little displacement so no band is a perfect machine ring."""
    tex = bpy.data.textures.new(f"j{seed}", "CLOUDS")
    tex.noise_scale = 0.18
    s = o.modifiers.new("sub", "SUBSURF")
    s.levels = 1
    s.render_levels = 1
    d = o.modifiers.new("disp", "DISPLACE")
    d.texture = tex
    d.strength = amount
    d.mid_level = 0.5
    d.texture_coords = "GLOBAL"
    o.location += Vector((0, 0, 0))
    return o


def upright(objs):
    """Everything is written in Roblox's Y-up studs (front is -Z); Blender is Z-up, so a quarter turn about X
    puts Roblox's front toward Blender's +Y."""
    turn = Euler((math.radians(90), 0, 0)).to_matrix().to_4x4()
    for o in objs:
        o.matrix_world = turn @ o.matrix_world


def body(missing_left: bool):
    parts = []
    parts.append(rounded_box("Torso", (2, 2, 1), (0, -1, 0), 0.04, COAT, 2))
    parts.append(rounded_box("Head", (1.2, 1.2, 1.2), (0, 0.6, 0), 0.32, SKIN, 4))
    parts.append(rounded_box("RightArm", (1, 2, 1), (1.5, -1, 0), 0.04, COAT, 2))
    if not missing_left:
        parts.append(rounded_box("LeftArm", (1, 2, 1), (-1.5, -1, 0), 0.04, COAT, 2))
    parts.append(rounded_box("RightLeg", (1, 2, 1), (0.5, -3, 0), 0.04, TROUSER, 2))
    parts.append(rounded_box("LeftLeg", (1, 2, 1), (-0.5, -3, 0), 0.04, TROUSER, 2))
    upright(parts)
    return parts


# The stump, built Y-up in studs around the left arm's column (x = -1.5), shoulder top y = 0 ---------
# One lofted stub, a lofted sleeve, and bandage strips swept over the stub's surface with a soft, flattened profile.
import bmesh

X = -1.5
HALF = 0.46  # the stub's half-width under the linen (a blocky arm is 1 stud wide)
SQUARE = 4.0  # superellipse power: 2 is round, higher is the blocky arm's softened square
END_TOP, END = -0.78, -1.08  # the domed end starts here and closes here


def se(theta):
    c, s_ = math.cos(theta), math.sin(theta)
    f = lambda v: math.copysign(abs(v) ** (2 / SQUARE), v)
    return f(c), f(s_)


def radius(y):
    if y >= END_TOP:
        return 1.0
    u = min((END_TOP - y) / (END_TOP - END), 1.0)
    return math.sqrt(max(1 - u * u, 0.0))


def surface(theta, y, out=0.0):
    """A point on the stub (plus `out` studs along its normal) and that normal."""
    def at(t, yy):
        cx, cz = se(t)
        r = HALF * radius(yy)
        return Vector((X + cx * r, yy, cz * r))
    p = at(theta, y)
    d = 1e-3
    dt = at(theta + d, y) - at(theta - d, y)
    dy = at(theta, y + d) - at(theta, y - d)
    n = dy.cross(dt)
    if n.length < 1e-6 or radius(y) < 0.05:
        n = Vector((0, -1, 0))
    n.normalize()
    if (p - Vector((X, min(y, END_TOP), 0))).dot(n) < 0:
        n = -n
    return p + n * out, n


def new_object(name, bm, mat):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    scene.collection.objects.link(o)
    o.data.materials.append(mat)
    for poly in o.data.polygons:
        poly.use_smooth = True
    return o


def loft(name, rings, mat, cap_bottom=False, cap_top=None):
    """rings: lists of Vectors, top to bottom, same count each."""
    bm = bmesh.new()
    verts = [[bm.verts.new(v) for v in ring] for ring in rings]
    n = len(rings[0])
    for a, b in zip(verts, verts[1:]):
        for k in range(n):
            bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    if cap_top is not None:
        # the shoulder: a low dome over the top ring, so nothing shows inside from above
        tv = bm.verts.new(sum(rings[0], Vector()) / n + Vector((0, cap_top, 0)))
        first = verts[0]
        for k in range(n):
            bm.faces.new((first[(k + 1) % n], first[k], tv))
    if cap_bottom:
        c = sum(rings[-1], Vector()) / n
        cv = bm.verts.new(c)
        last = verts[-1]
        for k in range(n):
            bm.faces.new((last[k], last[(k + 1) % n], cv))
    return new_object(name, bm, mat)


def sweep(name, path, width, thick, mat, closed=False, fray=0.0, seed=0):
    """A strip along `path` (list of (point, outward normal)): a flattened ellipse profile, `width` across the
    surface and `thick` off it, so every edge is soft like folded cloth."""
    r = random.Random(seed)
    bm = bmesh.new()
    seg = 10
    rings = []
    m = len(path)
    for idx, (p, n) in enumerate(path):
        a = path[(idx + 1) % m][0] if (closed or idx + 1 < m) else p + (p - path[idx - 1][0])
        b = path[idx - 1][0] if (closed or idx > 0) else p - (path[idx + 1][0] - p)
        t = (a - b).normalized()
        side = t.cross(n).normalized()
        w = width * (1 + fray * (r.random() - 0.5))
        ring = []
        for k in range(seg):
            ang = 2 * math.pi * k / seg
            ring.append(bm.verts.new(p + n * (thick * 0.5 * (1 + math.sin(ang))) + side * (w * 0.5 * math.cos(ang))))
        rings.append(ring)
    pairs = list(zip(rings, rings[1:])) + ([(rings[-1], rings[0])] if closed else [])
    for a, b in pairs:
        for k in range(seg):
            bm.faces.new((a[k], a[(k + 1) % seg], b[(k + 1) % seg], b[k]))
    if not closed:
        for ring in (rings[0], rings[-1]):
            bm.faces.new(ring if ring is rings[-1] else list(reversed(ring)))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_object(name, bm, mat)


def stump():
    pieces = []
    N = 64
    thetas = [2 * math.pi * k / N for k in range(N)]
    # the stub itself, under everything (only its domed end shows between the recurrent passes)
    ys = [0.0] + [END_TOP + (END - END_TOP) * (k / 10) for k in range(11)]
    ys = [y for y in [0.0, -0.3, -0.6] + ys[1:]]
    pieces.append(loft("Stub", [[surface(t, y)[0] for t in thetas] for y in ys], LINEN, cap_bottom=True))
    # the sleeve: a little loose, gathered toward the hem where the cloth was cut and tied in, the hem uneven
    hem = -0.56
    srings = []
    for k in range(9):
        y = hem * k / 8
        gather = (k / 8) ** 2
        ring = []
        for t in thetas:
            cx, cz = se(t)
            crease = 1 - 0.05 * gather * (0.5 + 0.5 * math.sin(7 * t + 1.3 + 0.6 * math.sin(3 * t)))
            r = (HALF + 0.07) * crease
            yy = y - (0.03 * math.sin(2 * t + 0.4) * gather if k == 8 else 0)
            ring.append(Vector((X + cx * r, yy, cz * r)))
        srings.append(ring)
    srings.insert(0, [v * 0.82 + Vector((X * 0.18, 0.05, 0)) for v in srings[0]])  # the shoulder rounds over
    sleeve = loft("Sleeve", srings, WOOL, cap_top=0.03)
    sleeve.modifiers.new("solid", "SOLIDIFY").thickness = 0.03
    pieces.append(sleeve)
    # the hem rolled up once: a thick soft roll around it, not quite level
    roll = []
    for t in thetas:
        p, n = surface(t, hem + 0.02 + 0.02 * math.sin(t + 0.7), HALF * 0 + 0.07)
        roll.append((p, n))
    pieces.append(sweep("CuffRoll", roll, 0.11, 0.07, WOOL, closed=True, fray=0.15, seed=2))
    # figure-of-eight turns below the hem: each tilted the other way from the last, half over the one before
    y0 = hem - 0.02
    for i in range(5):
        tilt = (1 if i % 2 == 0 else -1) * (0.05 + rnd.uniform(-0.012, 0.012))
        phase = rnd.uniform(0, 2 * math.pi)
        mid = y0 - 0.055 * i
        path = []
        for t in thetas:
            y = max(mid + tilt * math.sin(t + phase), END_TOP - 0.12)
            path.append(surface(t, y, 0.012 + 0.012 * i))
        pieces.append(sweep(f"Turn{i}", path, 0.13, 0.03, LINEN, closed=True, fray=0.12, seed=10 + i))
    # recurrent passes over the end, crossing at different angles
    for i, ang in enumerate((-0.45, 0.15, 0.75)):
        d = Vector((math.cos(ang + rnd.uniform(-0.05, 0.05)), 0, math.sin(ang)))
        path = []
        steps = 28
        for k in range(steps + 1):
            u = math.pi * k / steps
            side = math.cos(u)
            # up the side, round the dome, up the other side
            y = END_TOP - (END_TOP - END) * math.sin(u) + 0.12 * (abs(side) ** 6)
            theta = math.atan2(d.z * side, d.x * side) if abs(side) > 1e-3 else math.atan2(d.z, d.x)
            radial = abs(side)
            p, n = surface(theta, y, 0.07 + 0.012 * i)
            if radial < 0.98:  # across the end: pull toward the centre line of this pass
                q = Vector((X, y, 0)) + Vector((d.x, 0, d.z)) * (HALF * radius(y) * side)
                p = Vector((q.x, p.y, q.z)) + n * 0.0
            path.append((p, n))
        pieces.append(sweep(f"Recurrent{i}", path, 0.15, 0.03, LINEN, fray=0.1, seed=20 + i))
    # the tie: two lobes of a reef knot on the outside of the arm, and two short uneven tails
    base, n = surface(math.pi + 0.35, -0.72, 0.1)
    for i, (dx, dy) in enumerate(((0.0, 0.03), (0.0, -0.05))):
        bpy.ops.mesh.primitive_uv_sphere_add(radius=0.065, location=base + Vector((0, dy, 0.04 * i)), segments=14, ring_count=8)
        lobe = bpy.context.object
        lobe.name = f"Knot{i}"
        lobe.scale = (0.75, 0.9, 1.2)
        lobe.data.materials.append(LINEN)
        bpy.ops.object.shade_smooth()
        pieces.append(lobe)
    for i, (length, swing) in enumerate(((0.3, 0.25), (0.21, -0.35))):
        path = []
        for k in range(12):
            f = k / 11
            p = base + Vector((-0.06 * f, -length * f, swing * 0.3 * f * f + 0.03 * i)) + n * (0.02 + 0.05 * f * f)
            path.append((p, n))
        pieces.append(sweep(f"Tail{i}", path, 0.085 - 0.02 * i, 0.02, LINEN, fray=0.25, seed=40 + i))
    upright(pieces)
    return pieces


# Lights and cameras ----------------------------------------------------------------------------
def light(name, kind, loc, energy, color, size=1.0):
    data = bpy.data.lights.new(name, kind)
    data.energy = energy
    data.color = color
    if kind == "AREA":
        data.size = size
    o = bpy.data.objects.new(name, data)
    o.location = loc
    o.rotation_euler = (Vector((0, 0, -0.5)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(o)


light("Key", "AREA", (-4, 5, 3), 700, (1.0, 0.93, 0.82), 3)
light("Fill", "AREA", (5, 3, 1), 180, (0.78, 0.85, 1.0), 4)
light("Rim", "AREA", (-1, -5, 3), 380, (0.9, 0.9, 1.0), 2)


def camera(loc, target, lens):
    data = bpy.data.cameras.new("Cam")
    data.lens = lens
    o = bpy.data.objects.new("Cam", data)
    o.location = loc
    o.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(o)
    return o


def shoot(name, cam, w, h):
    scene.camera = cam
    scene.render.resolution_x, scene.render.resolution_y = w, h
    scene.render.filepath = str(OUT / name)
    bpy.ops.render.render(write_still=True)


def clear(objs):
    for o in objs:
        bpy.data.objects.remove(o, do_unlink=True)


full = camera((-5.2, 7.5, 1.4), (-0.4, 0, -1.2), 42)
close = camera((-3.6, 3.0, 0.35), (-1.55, 0, -0.55), 55)
back = camera((-3.3, -2.6, 0.1), (-1.55, 0, -0.6), 55)

figure = body(missing_left=True)
shoot("before_full.png", full, 1200, 1400)
shoot("before_close.png", close, 1400, 1200)
pieces = stump()
shoot("after_full.png", full, 1200, 1400)
shoot("after_close.png", close, 1400, 1200)
shoot("after_back.png", back, 1400, 1200)

# Export the stump alone, modifiers applied, origin at the shoulder pivot
clear(figure)
bpy.ops.object.select_all(action="DESELECT")
for p in pieces:
    p.select_set(True)
bpy.context.view_layer.objects.active = pieces[0]
bpy.ops.object.convert(target="MESH")
bpy.ops.object.join()
mesh = bpy.context.object
mesh.name = "StumpL"
bpy.context.scene.cursor.location = (-1.5, 0, 0)  # the shoulder pivot, after the turn
bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
print("STUMP_TRIS", sum(len(p.vertices) - 2 for p in mesh.data.polygons))
bpy.ops.export_scene.fbx(filepath=str(OUT / "StumpL.fbx"), use_selection=True, apply_unit_scale=True)

# Bake the look into maps for a SurfaceAppearance: colour (no lighting) and the weave's normals, 1024 px
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.02)
bpy.ops.object.mode_set(mode="OBJECT")
for pass_name, kind in (("StumpL_color", "DIFFUSE"), ("StumpL_normal", "NORMAL")):
    image = bpy.data.images.new(pass_name, 1024, 1024)
    if kind == "NORMAL":
        image.colorspace_settings.name = "Non-Color"
    for slot in mesh.material_slots:
        nt = slot.material.node_tree
        node = nt.nodes.get("BakeTarget") or nt.nodes.new("ShaderNodeTexImage")
        node.name = "BakeTarget"
        node.image = image
        nt.nodes.active = node
    if kind == "DIFFUSE":
        scene.render.bake.use_pass_direct = False
        scene.render.bake.use_pass_indirect = False
        scene.render.bake.use_pass_color = True
    scene.cycles.samples = 8
    bpy.ops.object.bake(type=kind, margin=8)
    image.filepath_raw = str(OUT / f"{pass_name}.png")
    image.file_format = "PNG"
    image.save()
bpy.ops.export_scene.fbx(filepath=str(OUT / "StumpL.fbx"), use_selection=True, apply_unit_scale=True)
print("BAKED")
