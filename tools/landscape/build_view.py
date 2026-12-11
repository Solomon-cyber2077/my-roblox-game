"""Landscape programme, step 1: one representative Highland view, built phone-cheap (meshes, not parts).

  blender -b --python build_view.py -- <stretch.json> <out dir> [--render] [--before] [--quick]

<stretch.json> is `lune run preview Highland <out> --hour=15`. The train and the track bed come from it
as they are; everything else in the landscape window is replaced by reused meshes:
  trees   spruce x4, windswept pine x3, dead snag x2, autumn broadleaf x4 (assets/trees crowns),
          young spruce x2, fallen log x2, plus a low-detail spruce and pine for the Mid wall and
          past 250 studs (Performance)
  ground  one terrain mesh per side, 2 tall dry grass patch meshes (alpha cards), 6 boulders
  peaks   3 eroded massif meshes with snow by height and slope, mist collars round their middles
Every placement comes from one seeded Rng, so a rebuild is identical (I-11).
Writes <out>/landscape-view.blend, <out>/stats.json and <out>/meshes/*.obj. With --render it also renders
the train-window and outside cameras at 960x540 (0.5 scale); --before renders the same cameras over the
original primitive landscape, under the same light and haze. Roblox axes: x along the track, y up, z
across; Blender here is x, -z, y with 1 unit = 1 stud."""
import bpy, bmesh, json, math, os, random, sys
from mathutils import Matrix, Vector, noise

argv = sys.argv[sys.argv.index('--') + 1:]
flags = {a for a in argv if a.startswith('--')}
pos = [a for a in argv if not a.startswith('--')]
STRETCH, OUT = os.path.abspath(pos[0]), os.path.abspath(pos[1])
TREES = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'assets', 'trees')
os.makedirs(os.path.join(OUT, 'meshes'), exist_ok=True)
rng = random.Random(20261113)
CONVERT = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
HAZE = (0.30, 0.28, 0.27)  # grey-brown overcast, the haze every layer fades toward
NEAR_X, MID_X = 660, 1200  # half-lengths of the Near (120-stud chunks) and Mid (400) windows

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
coll = scene.collection
stats = {'meshes': {}, 'placed': {}}


def lin(c):
    return tuple((v / 255) ** 2.2 for v in c)


# ---------- materials (procedural stand-ins for the 512px textures each mesh gets as SurfaceAppearance)
def haze_mix(nt, shader_out, alpha=None):
    """Aerial perspective: mix toward HAZE by camera distance, like the Atmosphere does in game."""
    n = nt.nodes
    cam = n.new('ShaderNodeCameraData')
    div = n.new('ShaderNodeMath'); div.operation = 'DIVIDE'; div.inputs[1].default_value = -2600
    nt.links.new(cam.outputs['View Distance'], div.inputs[0])
    ex = n.new('ShaderNodeMath'); ex.operation = 'EXPONENT'; nt.links.new(div.outputs[0], ex.inputs[0])
    fac = n.new('ShaderNodeMath'); fac.operation = 'SUBTRACT'; fac.inputs[0].default_value = 0.88
    fac.use_clamp = True; nt.links.new(ex.outputs[0], fac.inputs[1])  # 0 near, 0.88 at the horizon
    em = n.new('ShaderNodeEmission'); em.inputs['Color'].default_value = (*HAZE, 1); em.inputs['Strength'].default_value = 1
    mix = n.new('ShaderNodeMixShader')
    nt.links.new(fac.outputs[0], mix.inputs[0]); nt.links.new(shader_out, mix.inputs[1]); nt.links.new(em.outputs[0], mix.inputs[2])
    out = mix.outputs[0]
    if alpha is not None:
        tr = n.new('ShaderNodeBsdfTransparent'); cut = n.new('ShaderNodeMixShader')
        nt.links.new(alpha, cut.inputs[0]); nt.links.new(tr.outputs[0], cut.inputs[1]); nt.links.new(out, cut.inputs[2])
        out = cut.outputs[0]
    nt.links.new(out, n['Material Output'].inputs['Surface'])


def new_mat(name):
    m = bpy.data.materials.new(name); m.use_nodes = True
    nt = m.node_tree
    for node in list(nt.nodes):
        if node.type != 'OUTPUT_MATERIAL':
            nt.nodes.remove(node)
    return m, nt, nt.nodes.new('ShaderNodeBsdfPrincipled')


def jitter(nt, color_socket, amount=0.06):
    """Each instance varies about 6% in hue and value (9.1), from Object Info's random."""
    n = nt.nodes
    info = n.new('ShaderNodeObjectInfo')
    hsv = n.new('ShaderNodeHueSaturation')
    a = n.new('ShaderNodeMapRange'); a.inputs['To Min'].default_value = 0.5 - amount; a.inputs['To Max'].default_value = 0.5 + amount
    b = n.new('ShaderNodeMapRange'); b.inputs['To Min'].default_value = 1 - amount * 1.5; b.inputs['To Max'].default_value = 1 + amount * 1.5
    nt.links.new(info.outputs['Random'], a.inputs['Value'])
    rnd2 = n.new('ShaderNodeMath'); rnd2.operation = 'FRACT'
    mul = n.new('ShaderNodeMath'); mul.operation = 'MULTIPLY'; mul.inputs[1].default_value = 7.31
    nt.links.new(info.outputs['Random'], mul.inputs[0]); nt.links.new(mul.outputs[0], rnd2.inputs[0])
    nt.links.new(rnd2.outputs[0], b.inputs['Value'])
    nt.links.new(a.outputs['Result'], hsv.inputs['Hue']); nt.links.new(b.outputs['Result'], hsv.inputs['Value'])
    nt.links.new(color_socket, hsv.inputs['Color'])
    return hsv.outputs['Color']


def paint_image(name, size, painter):
    img = bpy.data.images.new(name, size, size, alpha=True)
    px = [0.0] * (size * size * 4)
    painter(px, size)
    img.pixels = px
    img.filepath_raw = os.path.join(OUT, 'meshes', name + '.png'); img.file_format = 'PNG'; img.save(); img.pack()
    return img


def stroke(px, size, x0, y0, x1, y1, col, w=1):
    steps = int(max(abs(x1 - x0), abs(y1 - y0)) * size) + 1
    for i in range(steps + 1):
        t = i / steps
        cx, cy = int((x0 + (x1 - x0) * t) * size), int((y0 + (y1 - y0) * t) * size)
        for dx in range(-w + 1, w):
            for dy in range(-w + 1, w):
                x, y = cx + dx, cy + dy
                if 0 <= x < size and 0 <= y < size:
                    k = (y * size + x) * 4
                    px[k:k + 4] = [col[0], col[1], col[2], 1.0]


def needles(px, size):
    """A spruce branch card: twig along U, drooping needle sprays, a ragged tapering outline with gaps."""
    r = random.Random(7)
    stroke(px, size, 0.0, 0.5, 1.0, 0.46, (0.05, 0.035, 0.02), 2)
    for i in range(3200):
        u = r.random() ** 0.8; spread = 0.46 * (1 - u * 0.7) * (0.65 + 0.35 * r.random())
        if r.random() < 0.08 or noise.noise(Vector((u * 6, i * 0.001, 0))) > 0.45:  # gaps so sky shows through
            continue
        side = 1 if r.random() < 0.5 else -1
        y0 = 0.5 - u * 0.04
        L = spread * r.random()
        g = 0.75 + 0.5 * r.random()
        stroke(px, size, u, y0, min(1, u + L * 0.35), y0 + side * L - L * 0.25, (0.11 * g, 0.17 * g, 0.12 * g), 2)


def grass(px, size):
    """Tall dry grass: blades from the bottom edge, golden to olive, some bent over."""
    r = random.Random(3)
    for i in range(260):
        x = r.random(); h = 0.45 + 0.55 * r.random(); bend = (r.random() - 0.5) * 0.25
        t = r.random()
        col = (0.30 + 0.25 * t, 0.24 + 0.12 * t, 0.08 + 0.04 * t) if r.random() < 0.7 else (0.16, 0.17, 0.07)
        stroke(px, size, x, 0.0, x + bend * 0.5, h * 0.6, col)
        stroke(px, size, x + bend * 0.5, h * 0.6, x + bend, h, col)


def card_mat(name, img):
    m, nt, bsdf = new_mat(name)
    tex = nt.nodes.new('ShaderNodeTexImage'); tex.image = img; tex.interpolation = 'Closest' if False else 'Linear'
    col = jitter(nt, tex.outputs['Color'])
    nt.links.new(col, bsdf.inputs['Base Color']); bsdf.inputs['Roughness'].default_value = 0.8
    haze_mix(nt, bsdf.outputs[0], tex.outputs['Alpha'])
    return m


def bark_mat():
    m, nt, bsdf = new_mat('bark')
    n = nt.nodes
    tc = n.new('ShaderNodeTexCoord'); mp = n.new('ShaderNodeMapping'); mp.inputs['Scale'].default_value = (6, 6, 0.6)
    nz = n.new('ShaderNodeTexNoise'); nz.inputs['Scale'].default_value = 4; nz.inputs['Detail'].default_value = 8
    nt.links.new(tc.outputs['Object'], mp.inputs['Vector']); nt.links.new(mp.outputs[0], nz.inputs['Vector'])
    ramp = n.new('ShaderNodeValToRGB')
    ramp.color_ramp.elements[0].color = (*lin((34, 26, 20)), 1); ramp.color_ramp.elements[1].color = (*lin((86, 72, 58)), 1)
    nt.links.new(nz.outputs['Fac'], ramp.inputs[0])
    # lichen and grime near the base (object z under 2.5 studs)
    sep = n.new('ShaderNodeSeparateXYZ'); nt.links.new(tc.outputs['Object'], sep.inputs[0])
    base = n.new('ShaderNodeMapRange'); base.inputs['From Min'].default_value = 3; base.inputs['From Max'].default_value = 0
    nt.links.new(sep.outputs['Z'], base.inputs['Value'])
    mix = n.new('ShaderNodeMix'); mix.data_type = 'RGBA'; mix.inputs[7].default_value = (*lin((70, 82, 52)), 1)
    nt.links.new(base.outputs['Result'], mix.inputs['Factor']); nt.links.new(ramp.outputs['Color'], mix.inputs[6])
    nt.links.new(jitter(nt, mix.outputs[2]), bsdf.inputs['Base Color'])
    bump = n.new('ShaderNodeBump'); bump.inputs['Strength'].default_value = 0.6
    nt.links.new(nz.outputs['Fac'], bump.inputs['Height']); nt.links.new(bump.outputs[0], bsdf.inputs['Normal'])
    bsdf.inputs['Roughness'].default_value = 0.9
    haze_mix(nt, bsdf.outputs[0])
    return m


def leaf_mat():
    """Autumn broadleaf: rust, orange or deep red per tree, inside I-5's 18-232 channel bounds."""
    m, nt, bsdf = new_mat('autumn')
    n = nt.nodes
    info = n.new('ShaderNodeObjectInfo'); ramp = n.new('ShaderNodeValToRGB'); ramp.color_ramp.interpolation = 'CONSTANT'
    els = ramp.color_ramp.elements
    els[0].color = (*lin((128, 52, 26)), 1); els[1].position = 0.35; els[1].color = (*lin((170, 92, 30)), 1)
    e = els.new(0.7); e.color = (*lin((110, 30, 24)), 1)
    nt.links.new(info.outputs['Random'], ramp.inputs[0])
    nz = n.new('ShaderNodeTexNoise'); nz.inputs['Scale'].default_value = 9
    mul = n.new('ShaderNodeMix'); mul.data_type = 'RGBA'; mul.blend_type = 'MULTIPLY'; mul.inputs['Factor'].default_value = 0.5
    nt.links.new(ramp.outputs['Color'], mul.inputs[6]); nt.links.new(nz.outputs['Color'], mul.inputs[7])
    nt.links.new(jitter(nt, mul.outputs[2], 0.03), bsdf.inputs['Base Color'])
    bsdf.inputs['Roughness'].default_value = 0.85
    haze_mix(nt, bsdf.outputs[0])
    return m


def rock_mat():
    m, nt, bsdf = new_mat('rock')
    n = nt.nodes
    nz = n.new('ShaderNodeTexNoise'); nz.inputs['Scale'].default_value = 3; nz.inputs['Detail'].default_value = 10
    vor = n.new('ShaderNodeTexVoronoi'); vor.feature = 'DISTANCE_TO_EDGE'; vor.inputs['Scale'].default_value = 2.5
    ramp = n.new('ShaderNodeValToRGB')
    ramp.color_ramp.elements[0].color = (*lin((58, 58, 56)), 1); ramp.color_ramp.elements[1].color = (*lin((118, 116, 108)), 1)
    nt.links.new(nz.outputs['Fac'], ramp.inputs[0])
    # moss on one side (object -x) and on the tops; wet, darker tops
    geo = n.new('ShaderNodeNewGeometry'); sep = n.new('ShaderNodeSeparateXYZ'); nt.links.new(geo.outputs['Normal'], sep.inputs[0])
    moss = n.new('ShaderNodeMath'); moss.operation = 'MULTIPLY_ADD'; moss.inputs[1].default_value = -0.7; moss.inputs[2].default_value = 0.1
    nt.links.new(sep.outputs['X'], moss.inputs[0])
    mix = n.new('ShaderNodeMix'); mix.data_type = 'RGBA'; mix.inputs[7].default_value = (*lin((52, 70, 36)), 1)
    nt.links.new(moss.outputs[0], mix.inputs['Factor']); nt.links.new(ramp.outputs['Color'], mix.inputs[6])
    nt.links.new(jitter(nt, mix.outputs[2]), bsdf.inputs['Base Color'])
    wet = n.new('ShaderNodeMapRange'); wet.inputs['From Min'].default_value = 0.4; wet.inputs['From Max'].default_value = 1
    wet.inputs['To Min'].default_value = 0.85; wet.inputs['To Max'].default_value = 0.25
    nt.links.new(sep.outputs['Z'], wet.inputs['Value']); nt.links.new(wet.outputs['Result'], bsdf.inputs['Roughness'])
    bump = n.new('ShaderNodeBump'); bump.inputs['Strength'].default_value = 0.5
    nt.links.new(vor.outputs['Distance'], bump.inputs['Height']); nt.links.new(bump.outputs[0], bsdf.inputs['Normal'])
    haze_mix(nt, bsdf.outputs[0])
    return m


def ground_mat():
    """Soil, grass and wet patches instead of flat colour (9.2); dark forest floor under the Mid wall."""
    m, nt, bsdf = new_mat('ground')
    n = nt.nodes
    tc = n.new('ShaderNodeTexCoord')
    nz = n.new('ShaderNodeTexNoise'); nz.inputs['Scale'].default_value = 0.02; nz.inputs['Detail'].default_value = 6
    fine = n.new('ShaderNodeTexNoise'); fine.inputs['Scale'].default_value = 0.4
    nt.links.new(tc.outputs['Object'], nz.inputs['Vector']); nt.links.new(tc.outputs['Object'], fine.inputs['Vector'])
    ramp = n.new('ShaderNodeValToRGB'); els = ramp.color_ramp.elements
    els[0].color = (*lin((54, 46, 34)), 1); els[0].position = 0.35
    els[1].color = (*lin((122, 108, 70)), 1); els[1].position = 0.62
    e = els.new(0.5); e.color = (*lin((78, 88, 56)), 1)
    add = n.new('ShaderNodeMath'); add.operation = 'MULTIPLY_ADD'; add.inputs[1].default_value = 0.25
    nt.links.new(fine.outputs['Fac'], add.inputs[0]); nt.links.new(nz.outputs['Fac'], add.inputs[2])
    nt.links.new(add.outputs[0], ramp.inputs[0])
    sep = n.new('ShaderNodeSeparateXYZ'); nt.links.new(tc.outputs['Object'], sep.inputs[0])
    ab = n.new('ShaderNodeMath'); ab.operation = 'ABSOLUTE'; nt.links.new(sep.outputs['Y'], ab.inputs[0])
    far = n.new('ShaderNodeMapRange'); far.inputs['From Min'].default_value = 200; far.inputs['From Max'].default_value = 320
    nt.links.new(ab.outputs[0], far.inputs['Value'])
    mix = n.new('ShaderNodeMix'); mix.data_type = 'RGBA'; mix.inputs[7].default_value = (*lin((38, 50, 38)), 1)
    nt.links.new(far.outputs['Result'], mix.inputs['Factor']); nt.links.new(ramp.outputs['Color'], mix.inputs[6])
    nt.links.new(mix.outputs[2], bsdf.inputs['Base Color'])
    wet = n.new('ShaderNodeMapRange'); wet.inputs['From Min'].default_value = 0.3; wet.inputs['From Max'].default_value = 0.38
    wet.inputs['To Min'].default_value = 0.15; wet.inputs['To Max'].default_value = 0.9
    nt.links.new(add.outputs[0], wet.inputs['Value']); nt.links.new(wet.outputs['Result'], bsdf.inputs['Roughness'])
    haze_mix(nt, bsdf.outputs[0])
    return m


def mountain_mat():
    """Forest low, rock above the tree line, snow on the upper faces and in the gullies (height + slope)."""
    m, nt, bsdf = new_mat('massif')
    n = nt.nodes
    tc = n.new('ShaderNodeTexCoord'); sep = n.new('ShaderNodeSeparateXYZ'); nt.links.new(tc.outputs['Generated'], sep.inputs[0])
    geo = n.new('ShaderNodeNewGeometry'); nsep = n.new('ShaderNodeSeparateXYZ'); nt.links.new(geo.outputs['Normal'], nsep.inputs[0])
    nz = n.new('ShaderNodeTexNoise'); nz.inputs['Scale'].default_value = 18; nz.inputs['Detail'].default_value = 8
    nt.links.new(tc.outputs['Generated'], nz.inputs['Vector'])
    h = n.new('ShaderNodeMath'); h.operation = 'MULTIPLY_ADD'; h.inputs[1].default_value = 0.12
    nt.links.new(nz.outputs['Fac'], h.inputs[0]); nt.links.new(sep.outputs['Z'], h.inputs[2])
    rock = n.new('ShaderNodeMix'); rock.data_type = 'RGBA'
    rock.inputs[6].default_value = (*lin((30, 40, 34)), 1); rock.inputs[7].default_value = (*lin((92, 88, 84)), 1)
    tl = n.new('ShaderNodeMapRange'); tl.inputs['From Min'].default_value = 0.30; tl.inputs['From Max'].default_value = 0.40
    nt.links.new(h.outputs[0], tl.inputs['Value']); nt.links.new(tl.outputs['Result'], rock.inputs['Factor'])
    snowline = n.new('ShaderNodeMapRange'); snowline.inputs['From Min'].default_value = 0.52; snowline.inputs['From Max'].default_value = 0.62
    nt.links.new(h.outputs[0], snowline.inputs['Value'])
    flat = n.new('ShaderNodeMapRange'); flat.inputs['From Min'].default_value = 0.45; flat.inputs['From Max'].default_value = 0.75
    nt.links.new(nsep.outputs['Z'], flat.inputs['Value'])
    both = n.new('ShaderNodeMath'); both.operation = 'MULTIPLY'; nt.links.new(snowline.outputs['Result'], both.inputs[0])
    nt.links.new(flat.outputs['Result'], both.inputs[1])
    snow = n.new('ShaderNodeMix'); snow.data_type = 'RGBA'; snow.inputs[7].default_value = (*lin((210, 214, 222)), 1)
    nt.links.new(both.outputs[0], snow.inputs['Factor']); nt.links.new(rock.outputs[2], snow.inputs[6])
    nt.links.new(snow.outputs[2], bsdf.inputs['Base Color']); bsdf.inputs['Roughness'].default_value = 0.9
    haze_mix(nt, bsdf.outputs[0])
    return m


def mist_mat():
    m, nt, bsdf = new_mat('mist')
    n = nt.nodes
    nt.nodes.remove(bsdf)
    tc = n.new('ShaderNodeTexCoord'); nz = n.new('ShaderNodeTexNoise'); nz.inputs['Scale'].default_value = 3; nz.inputs['Detail'].default_value = 4
    nt.links.new(tc.outputs['UV'], nz.inputs['Vector'])
    sep = n.new('ShaderNodeSeparateXYZ'); nt.links.new(tc.outputs['UV'], sep.inputs[0])
    band = n.new('ShaderNodeMath'); band.operation = 'PINGPONG'; band.inputs[1].default_value = 0.5
    nt.links.new(sep.outputs['Y'], band.inputs[0])
    a = n.new('ShaderNodeMath'); a.operation = 'MULTIPLY'; nt.links.new(band.outputs[0], a.inputs[0]); nt.links.new(nz.outputs['Fac'], a.inputs[1])
    a2 = n.new('ShaderNodeMath'); a2.operation = 'MULTIPLY'; a2.inputs[1].default_value = 1.6; a2.use_clamp = True
    nt.links.new(a.outputs[0], a2.inputs[0])
    em = n.new('ShaderNodeEmission'); em.inputs['Color'].default_value = (0.42, 0.40, 0.40, 1); em.inputs['Strength'].default_value = 1
    tr = n.new('ShaderNodeBsdfTransparent'); mix = n.new('ShaderNodeMixShader')
    nt.links.new(a2.outputs[0], mix.inputs[0]); nt.links.new(tr.outputs[0], mix.inputs[1]); nt.links.new(em.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], n['Material Output'].inputs['Surface'])
    return m


# ---------- mesh helpers
def finish(name, bm, mats, category):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me); bm.free()
    for mt in mats:
        me.materials.append(mt)
    for p in me.polygons:
        p.use_smooth = True
    tris = sum(len(p.vertices) - 2 for p in me.polygons)
    stats['meshes'][name] = {'tris': tris, 'category': category}
    return me


def ring(bm, center, radius, sides, z_axis=Vector((0, 0, 1)), jit=0.0, r=None):
    q = z_axis.to_track_quat('Z', 'Y')
    out = []
    for i in range(sides):
        a = 2 * math.pi * i / sides
        rr = radius * (1 + (r.uniform(-jit, jit) if r else 0))
        out.append(bm.verts.new(center + q @ Vector((math.cos(a) * rr, math.sin(a) * rr, 0))))
    return out


def tube(bm, path, radii, sides, mat=0, jit=0.0, r=None, cap=True):
    rings = []
    for i, (p, rad) in enumerate(zip(path, radii)):
        d = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
        rings.append(ring(bm, p, rad, sides, d, jit, r))
    for a, b in zip(rings, rings[1:]):
        for i in range(sides):
            f = bm.faces.new((a[i], a[(i + 1) % sides], b[(i + 1) % sides], b[i])); f.material_index = mat
    if cap:
        f = bm.faces.new(rings[-1]); f.material_index = mat


def card(bm, uv, root, direction, length, width, droop, up=Vector((0, 0, 1)), mat=1, segs=2, twist=0.0):
    """A branch card: a strip from root along direction, bending down by droop, UVs along the twig."""
    side = direction.cross(up).normalized()
    if twist:
        side = (side * math.cos(twist) + up * math.sin(twist)).normalized()
    pts = []
    for s in range(segs + 1):
        t = s / segs
        p = root + direction * length * t - Vector((0, 0, droop * length * t * t))
        w = width * (1 - 0.55 * t)
        pts.append((p - side * w, p + side * w, t))
    for (a0, a1, t0), (b0, b1, t1) in zip(pts, pts[1:]):
        vs = [bm.verts.new(v) for v in (a0, a1, b1, b0)]
        f = bm.faces.new(vs); f.material_index = mat
        for loop, (u, v) in zip(f.loops, ((t0, 0), (t0, 1), (t1, 1), (t1, 0))):
            loop[uv].uv = (u, v)


def spruce(name, r, height, tiers, per_tier, lod=False):
    bm = bmesh.new(); uv = bm.loops.layers.uv.new()
    sides = 4 if lod else 8
    # trunk with a root flare and slight wander
    path, radii = [], []
    base_r = height * 0.018
    for i in range(6 if lod else 9):
        t = i / (5 if lod else 8)
        path.append(Vector((r.uniform(-.3, .3) * t, r.uniform(-.3, .3) * t, height * t)))
        radii.append(base_r * (1.6 if i == 0 else 1.0) * (1 - 0.92 * t) + 0.05)
    tube(bm, path, radii, sides, 0, 0.12, r)
    # tiers: long drooping branches low, short at the top, ragged lengths
    for k in range(tiers):
        t = 0.18 + 0.8 * k / tiers
        reach = height * 0.21 * (1 - t) ** 0.9 + 0.6
        n = per_tier if t < 0.8 else max(3, per_tier - 2)
        off = r.random() * 6.28
        for j in range(n):
            if r.random() < 0.12 and not lod:  # a broken, missing limb
                continue
            a = off + 6.28 * j / n + r.uniform(-.3, .3)
            d = Vector((math.cos(a), math.sin(a), r.uniform(-0.25, 0.05))).normalized()
            L = reach * r.uniform(0.7, 1.25)
            root = Vector((0, 0, height * t + r.uniform(-.4, .4)))
            card(bm, uv, root, d, L, L * 0.38, r.uniform(0.25, 0.55), mat=1, segs=1 if lod else 2)
            if not lod and t < 0.55:  # a second, tilted card on the lower limbs, for volume from the side
                card(bm, uv, root, d, L * 0.85, L * 0.3, r.uniform(0.3, 0.6), mat=1, segs=1, twist=1.2)
    # a ragged leader at the top
    card(bm, uv, Vector((0, 0, height * 0.96)), Vector((0, 0.05, 1)).normalized(), height * 0.08, height * 0.03, 0, up=Vector((1, 0, 0)), mat=1, segs=1)
    return bm


def lod_spruce(name, r, height):
    """The far spruce: three stacked, jagged, opaque cones and a stub of trunk, ~30 triangles. From the
    mid field a closed crown reads as the dense wall of refs 1-2; alpha cards there only read as poles."""
    bm = bmesh.new()
    tube(bm, [Vector((0, 0, 0)), Vector((0, 0, height * 0.2))], [height * 0.02, height * 0.015], 4, 0, cap=False)
    for k, (z0, z1, rad) in enumerate([(0.1, 0.42, 0.25), (0.3, 0.62, 0.2), (0.5, 0.82, 0.14), (0.7, 1.0, 0.08)]):
        rim = ring(bm, Vector((0, 0, height * z0)), height * rad, 8, jit=0.4, r=r)
        for i, v in enumerate(rim):
            v.co.z -= r.uniform(0, height * 0.07) if i % 2 else 0  # drooping, ragged hem
        tip = bm.verts.new((r.uniform(-.6, .6), r.uniform(-.6, .6), height * z1))
        for i in range(8):
            bm.faces.new((rim[i], rim[(i + 1) % 8], tip)).material_index = 2
    return bm


def windswept(name, r, height, lean_deg, lod=False):
    """Thin, leaning pine: a bent trunk, sparse broken limbs that droop, needle clumps at the ends (ref 3)."""
    bm = bmesh.new(); uv = bm.loops.layers.uv.new()
    lean = math.radians(lean_deg)
    path, radii = [], []
    segs = 5 if lod else 8
    for i in range(segs + 1):
        t = i / segs
        bendx = math.sin(lean) * height * t * (0.6 + 0.4 * t)  # bends harder toward the top, all to +x (the wind)
        path.append(Vector((bendx + r.uniform(-.2, .2), r.uniform(-.2, .2), height * t * math.cos(lean * 0.6))))
        radii.append(height * 0.014 * (1.5 if i == 0 else 1) * (1 - 0.85 * t) + 0.05)
    tube(bm, path, radii, 4 if lod else 6, 0, 0.15, r)
    limbs = 5 if lod else r.randint(8, 11)
    for k in range(limbs):
        t = r.uniform(0.22, 0.92)
        i = int(t * segs); root = path[i].lerp(path[min(i + 1, segs)], t * segs - i)
        a = r.random() * 6.28
        d = Vector((math.cos(a) + 0.8, math.sin(a), r.uniform(-0.4, 0.1))).normalized()  # limbs swept downwind
        L = height * r.uniform(0.16, 0.30) * (1.25 - t * 0.6)
        if not lod:
            tip = root + d * L
            tube(bm, [root, tip], [0.12, 0.04], 3, 0, cap=False)
        for c in range(2 if lod else 3):
            card(bm, uv, root + d * L * 0.3, d, L * 1.1, L * 0.6, r.uniform(0.12, 0.32), mat=1, segs=1 if lod else 2, twist=c * 1.05)
    top = path[-1]
    card(bm, uv, top - Vector((0, 0, 1)), Vector((1, 0, 0.3)).normalized(), height * 0.12, height * 0.06, 0.4, mat=1, segs=1)
    return bm


def snag(name, r, height):
    """Dead, bare, split at the top, with a few stubs."""
    bm = bmesh.new()
    path = [Vector((0, 0, height * t)) + Vector((r.uniform(-.3, .3), r.uniform(-.3, .3), 0)) * t for t in (0, .2, .4, .6, .75)]
    rad = [height * 0.03 * f for f in (1.6, 1.0, 0.85, 0.7, 0.6)]
    tube(bm, path, rad, 7, 0, 0.2, r)
    for s in (-1, 1):  # the split crown
        top = path[-1] + Vector((s * height * 0.06, 0, height * 0.2))
        tube(bm, [path[-1], top], [rad[-1] * 0.7, 0.05], 5, 0, 0.2, r)
    for k in range(r.randint(3, 5)):
        z = height * r.uniform(0.25, 0.7); a = r.random() * 6.28
        root = Vector((0, 0, z)); tip = root + Vector((math.cos(a), math.sin(a), 0.2)) * height * r.uniform(0.05, 0.12)
        tube(bm, [root, tip], [0.2, 0.04], 4, 0, cap=False)
    return bm


def broadleaf(name, r, height, crown_file):
    bm = bmesh.new()
    path = [Vector((0, 0, height * t)) + Vector((r.uniform(-.4, .4), r.uniform(-.4, .4), 0)) * t for t in (0, .2, .45, .62)]
    tube(bm, path, [height * 0.035 * f for f in (1.7, 1.0, 0.8, 0.6)], 7, 0, 0.15, r)
    for k in range(3):
        a = r.random() * 6.28
        tip = path[-1] + Vector((math.cos(a) * height * .15, math.sin(a) * height * .15, height * .12))
        tube(bm, [path[2], tip], [height * 0.018, 0.08], 5, 0, cap=False)
    # crown from assets/trees (unit size, Y up)
    verts, faces = [], []
    for line in open(os.path.join(TREES, crown_file)):
        if line.startswith('v '):
            x, y, z = map(float, line.split()[1:4]); verts.append((x, -z, y))
        elif line.startswith('f '):
            faces.append([int(t.split('/')[0]) - 1 for t in line.split()[1:]])
    xs = [v[0] for v in verts]; ys = [v[1] for v in verts]; zs = [v[2] for v in verts]
    span = max(max(xs) - min(xs), max(ys) - min(ys), max(zs) - min(zs))
    s = height * 0.62 / span; cz = height * 0.68
    bv = [bm.verts.new(((x - (max(xs) + min(xs)) / 2) * s, (y - (max(ys) + min(ys)) / 2) * s, (z - (max(zs) + min(zs)) / 2) * s * 0.9 + cz)) for x, y, z in verts]
    for f in faces:
        try:
            bm.faces.new([bv[i] for i in f]).material_index = 1
        except ValueError:
            pass
    return bm


def log(name, r, length):
    bm = bmesh.new()
    path = [Vector((length * (t - .5), r.uniform(-.2, .2), 0)) for t in (0, .33, .66, 1)]
    tube(bm, path, [length * 0.06 * f for f in (1.3, 1.0, 0.95, 0.85)], 8, 0, 0.15, r)
    for k in range(3):
        root = path[r.randint(1, 2)]; a = r.random() * 6.28
        tube(bm, [root, root + Vector((r.uniform(-1, 1), math.cos(a), math.sin(a) + .3)) * length * 0.12], [length * .02, .04], 4, 0, cap=False)
    return bm


def boulder(name, r):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1)
    sx, sy, sz = r.uniform(.8, 1.3), r.uniform(.7, 1.1), r.uniform(.5, .8)
    off = Vector((r.random() * 50, r.random() * 50, r.random() * 50))
    for v in bm.verts:
        p = v.co.copy()
        d = 1 + 0.28 * noise.fractal(p * 1.3 + off, 0.6, 2.2, 4) - 0.12 * abs(noise.noise(p * 3 + off))  # cracks
        v.co = Vector((p.x * sx, p.y * sy, max(p.z * sz, -0.35))) * d  # flat underside, sunk in the ground
    return bm


def grass_patch(name, r, size, clumps):
    """One patch mesh holds many crossed-card clumps, so a strip of grass is a few dozen parts, not thousands."""
    bm = bmesh.new(); uv = bm.loops.layers.uv.new()
    for c in range(clumps):
        cx, cy = r.uniform(-size / 2, size / 2), r.uniform(-size / 2, size / 2)
        h = r.uniform(2.6, 4.4)  # knee to waist on a 5-stud player
        for k in range(3):
            a = r.random() * math.pi + k * math.pi / 3; w = r.uniform(1.4, 2.2)
            dx, dy = math.cos(a) * w, math.sin(a) * w
            lean = Vector((r.uniform(-.5, .5), r.uniform(-.5, .5), 0))
            vs = [bm.verts.new(v) for v in (Vector((cx - dx, cy - dy, -0.2)), Vector((cx + dx, cy + dy, -0.2)),
                                             Vector((cx + dx, cy + dy, h)) + lean, Vector((cx - dx, cy - dy, h)) + lean)]
            f = bm.faces.new(vs)
            u0 = r.random() * 0.5
            for loop, (u, v) in zip(f.loops, ((u0, 0), (u0 + .5, 0), (u0 + .5, 1), (u0, 1))):
                loop[uv].uv = (u, v)
    return bm


def massif(name, r, summits):
    """An eroded massif: summits joined by a ridgeline, ridged noise for gullies and scree, steep faces."""
    bm = bmesh.new()
    N = 80
    off = Vector((r.random() * 100, r.random() * 100, 0))
    grid = []
    for j in range(N + 1):
        row = []
        for i in range(N + 1):
            x, y = -1.5 + 3 * i / N, -1 + 2 * j / N
            h = 0
            for sx, sh, sw in summits:
                h = max(h, sh * math.exp(-((x - sx) ** 2) / (sw * sw) - (y * y) / 0.18))
            ridge = 0.55 * math.exp(-(y * y) / 0.08) * math.exp(-(x * x) / 1.6)
            h = max(h, ridge)
            ero = noise.ridged_multi_fractal(Vector((x * 2.2, y * 2.2, 0)) + off, 0.9, 2.1, 6, 1.0, 2.0)
            h = h * (0.72 + 0.12 * ero) - 0.06 * abs(noise.noise(Vector((x * 9, y * 9, 0)) + off))
            edge = min(1, (1 - abs(y)) * 4, (1.5 - abs(x)) * 3)
            row.append(bm.verts.new((x, y, max(0, h) * edge - 0.02)))
        grid.append(row)
    for j in range(N):
        for i in range(N):
            bm.faces.new((grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i])).material_index = 0
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    return bm


def decimate(me, ratio):
    ob = bpy.data.objects.new('tmp', me); coll.objects.link(ob)
    mod = ob.modifiers.new('d', 'DECIMATE'); mod.ratio = ratio
    bpy.context.view_layer.objects.active = ob; ob.select_set(True)
    bpy.ops.object.modifier_apply(modifier='d')
    bpy.data.objects.remove(ob)
    stats['meshes'][me.name]['tris'] = sum(len(p.vertices) - 2 for p in me.polygons)
    return me


def mist_ring(name, segs=20):
    bm = bmesh.new(); uv = bm.loops.layers.uv.new()
    lo, hi = [], []
    for i in range(segs + 1):
        a = 6.28 * i / segs
        lo.append(bm.verts.new((math.cos(a) * 1.2, math.sin(a) * .8, -0.5)))
        hi.append(bm.verts.new((math.cos(a) * 1.35, math.sin(a) * .95, 0.5)))
    for i in range(segs):
        f = bm.faces.new((lo[i], lo[i + 1], hi[i + 1], hi[i]))
        for loop, (u, v) in zip(f.loops, ((i / segs, 0), ((i + 1) / segs, 0), ((i + 1) / segs, 1), (i / segs, 1))):
            loop[uv].uv = (u * 4, v)
    return bm


# ---------- terrain
def H(x, y):
    """Ground height at Blender (x, y): flat by the track, rising into hills away from it."""
    d = abs(y) - 26
    if d <= 0:
        return -1.0
    rise = min(1, d / 420) ** 1.4
    n = noise.fractal(Vector((x / 520, y / 520, 3.1)), 0.55, 2.0, 4)
    return -1.0 + d * 0.012 + rise * (34 + 30 * n) + 3 * noise.noise(Vector((x / 60, y / 60, 0)))


def terrain(name, side):
    bm = bmesh.new()
    xs = [-MID_X * 1.6 + i * (MID_X * 3.2) / 90 for i in range(91)]
    ds = [8 + (t / 40) ** 1.9 * 2600 for t in range(41)]  # dense by the track, coarse far out
    grid = [[bm.verts.new((x, side * d, H(x, side * d))) for x in xs] for d in ds]
    for j in range(len(ds) - 1):
        for i in range(len(xs) - 1):
            q = (grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i])
            bm.faces.new(q if side < 0 else q[::-1])
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    return bm


# ---------- build the library
needle_img = paint_image('needles', 256, needles)
grass_img = paint_image('grass', 256, grass)
M = {'bark': bark_mat(), 'needles': card_mat('needles', needle_img), 'grass': card_mat('grass', grass_img),
     'autumn': leaf_mat(), 'rock': rock_mat(), 'ground': ground_mat(), 'massif': mountain_mat(), 'mist': mist_mat()}
tree_mats = [M['bark'], M['needles']]
lib = {}
for i in range(4):
    lib[f'spruce_{i}'] = finish(f'spruce_{i}', spruce('', random.Random(100 + i), 1.0 * 60, 15 + i, 6), tree_mats, 'tree')
lib['spruce_lod'] = finish('spruce_lod', lod_spruce('', random.Random(150), 60), tree_mats + [M['needles']], 'tree-lod')
for i in range(3):
    lib[f'pine_{i}'] = finish(f'pine_{i}', windswept('', random.Random(200 + i), 45, 12 + 3 * i), tree_mats, 'tree')
lib['pine_lod'] = finish('pine_lod', windswept('', random.Random(250), 45, 14, lod=True), tree_mats, 'tree-lod')
for i in range(2):
    lib[f'snag_{i}'] = finish(f'snag_{i}', snag('', random.Random(300 + i), 40), [M['bark']], 'tree')
for i, crown in enumerate(['crown_oak_a.obj', 'crown_oak_b.obj', 'crown_elm.obj', 'crown_birch.obj']):
    lib[f'broad_{i}'] = finish(f'broad_{i}', broadleaf('', random.Random(400 + i), 35, crown), [M['bark'], M['autumn']], 'tree')
lib['broad_lod'] = decimate(finish('broad_lod', broadleaf('', random.Random(450), 35, 'crown_oak_b.obj'), [M['bark'], M['autumn']], 'tree-lod'), 0.18)
for i in range(2):
    lib[f'young_{i}'] = finish(f'young_{i}', spruce('', random.Random(500 + i), 14, 8, 5), tree_mats, 'tree')
    lib[f'log_{i}'] = finish(f'log_{i}', log('', random.Random(600 + i), 26), [M['bark']], 'tree')
for i in range(6):
    lib[f'rock_{i}'] = finish(f'rock_{i}', boulder('', random.Random(700 + i)), [M['rock']], 'rock')
for i in range(2):
    lib[f'grass_{i}'] = finish(f'grass_{i}', grass_patch('', random.Random(800 + i), 24, 30), [M['grass']], 'grass')
lib['grass_tuft'] = finish('grass_tuft', grass_patch('', random.Random(860), 4, 4), [M['grass']], 'grass-tuft')  # verge tufts
lib['grass_perf'] = finish('grass_perf', grass_patch('', random.Random(850), 24, 15), [M['grass']], 'grass-perf')
for i, s in enumerate([[(-.4, 1.0, .35), (.5, .8, .4)], [(0, 1.0, .3)], [(-.7, .75, .45), (.1, .95, .25), (.8, .7, .4)]]):
    lib[f'massif_{i}'] = decimate(finish(f'massif_{i}', massif('', random.Random(900 + i), s), [M['massif']], 'mountain'), 0.06)
lib['mist'] = finish('mist', mist_ring(''), [M['mist']], 'mist')
for side, nm in ((1, 'terrain_n'), (-1, 'terrain_s')):
    lib[nm] = finish(nm, terrain(nm, side), [M['ground']], 'ground')


# ---------- baked textures: a Roblox MeshPart carries one SurfaceAppearance, so each family shares one
# 512px atlas and every mesh gets UVs into it. The renders use these same images, so they show what ships.
import numpy as np


def fbm(w, h, scale, octaves, seed, stretch=(1, 1)):
    """Tileable value-noise fbm in [0, 1] (numpy), periodic so atlas regions don't seam."""
    g = np.random.default_rng(seed)
    out = np.zeros((h, w)); amp = 1; total = 0
    for o in range(octaves):
        cx, cy = int(scale * stretch[0]) * 2 ** o, int(scale * stretch[1]) * 2 ** o
        grid = g.random((cy, cx))
        ys = np.linspace(0, cy, h, endpoint=False); xs = np.linspace(0, cx, w, endpoint=False)
        y0 = ys.astype(int); x0 = xs.astype(int); fy = (ys - y0)[:, None]; fx = (xs - x0)[None, :]
        fy = fy * fy * (3 - 2 * fy); fx = fx * fx * (3 - 2 * fx)
        a = grid[y0 % cy][:, x0 % cx]; b = grid[y0 % cy][:, (x0 + 1) % cx]
        c = grid[(y0 + 1) % cy][:, x0 % cx]; d = grid[(y0 + 1) % cy][:, (x0 + 1) % cx]
        out += amp * ((a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy)
        total += amp; amp *= 0.5
    return out / total


def ramp(t, stops):
    """Colour ramp over t (h x w) from [(pos, (r, g, b) 0-255)], in display (sRGB) values."""
    t = np.clip(t, 0, 1)
    out = np.zeros(t.shape + (3,))
    for (p0, c0), (p1, c1) in zip(stops, stops[1:]):
        m = (t >= p0) & (t <= p1)
        f = ((t - p0) / max(p1 - p0, 1e-6))[..., None]
        out[m] = (np.array(c0) * (1 - f) + np.array(c1) * f)[m] / 255
    return out


def bark_pixels(w, h):
    streak = fbm(w, h, 6, 4, 11, stretch=(4, 0.5))  # vertical fissures
    grain = fbm(w, h, 16, 3, 12)
    t = 0.65 * streak + 0.35 * grain
    rgb = ramp(t, [(0, (30, 24, 19)), (0.45, (62, 50, 40)), (0.7, (92, 78, 62)), (1, (110, 96, 80))])
    moss = np.clip((np.linspace(1, 0, h)[:, None] - 0.82) * 6, 0, 1) * (fbm(w, h, 8, 3, 13) > 0.45)
    rgb = rgb * (1 - moss[..., None] * 0.7) + np.array([70, 84, 50]) / 255 * moss[..., None] * 0.7  # lichen at the base
    return rgb


def to_image(name, rgba):
    h, w = rgba.shape[:2]
    img = bpy.data.images.new(name, w, h, alpha=True)
    img.pixels = np.flipud(rgba).astype(np.float32).ravel()  # (Blender rows start at the bottom)
    img.filepath_raw = os.path.join(OUT, 'meshes', name + '.png'); img.file_format = 'PNG'; img.save(); img.pack()
    return img


def image_rgba(img):
    w, h = img.size
    return np.flipud(np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4))


S = 512
# conifer: bark on the left half, the needle card on the right (alpha)
needle = image_rgba(needle_img)
needle = np.repeat(np.repeat(needle, 2, axis=0), 1, axis=1)  # 256x256 -> 512 tall x 256 wide
conifer = np.zeros((S, S, 4)); conifer[:, :S // 2, :3] = bark_pixels(S // 2, S); conifer[:, :S // 2, 3] = 1
conifer[:, S // 2:] = needle
strip = S // 8  # bottom rows of the bark half: solid foliage for the far spruce
fol = ramp(fbm(S // 2, strip, 12, 4, 51), [(0, (20, 32, 24)), (0.5, (32, 50, 36)), (1, (46, 66, 46))])
conifer[S - strip:, :S // 2, :3] = fol
ATLAS = {'Conifer': to_image('conifer_atlas', conifer)}
# broadleaf: bark left, four leaf colours right (rust, orange, red, deep red), leaf-clump shading
leaf = np.zeros((S, S // 2, 3))
shade = 0.55 + 0.45 * fbm(S // 2, S, 10, 4, 21)
for q, c in enumerate([(128, 52, 26), (170, 92, 30), (140, 40, 28), (104, 30, 24)]):
    leaf[:, q * S // 8:(q + 1) * S // 8] = np.array(c) / 255 * shade[:, q * S // 8:(q + 1) * S // 8, None]
broad = np.ones((S, S, 4)); broad[:, :S // 2, :3] = bark_pixels(S // 2, S); broad[:, S // 2:, :3] = leaf
ATLAS['Broadleaf'] = to_image('broadleaf_atlas', broad)
# rock: grey with cracks, moss in patches
crack = np.abs(fbm(S, S, 5, 4, 31) - 0.5) < 0.03
rock = ramp(0.6 * fbm(S, S, 6, 5, 32) + 0.4 * fbm(S, S, 24, 2, 33), [(0, (54, 54, 52)), (0.5, (96, 94, 88)), (1, (128, 124, 116))])
rock[crack] *= 0.45
moss = fbm(S, S, 4, 3, 34) > 0.62
rock[moss] = rock[moss] * 0.4 + np.array([52, 70, 36]) / 255 * 0.6
ATLAS['Rock'] = to_image('rock', np.dstack([rock, np.ones((S, S))]))
# massif: height runs up the texture (forest, rock, snow), streaks for gullies and scree
v = np.linspace(1, 0, S)[:, None] * np.ones((1, S))
gully = fbm(S, S, 10, 4, 41, stretch=(3, 0.4))
t = v + (gully - 0.5) * 0.25
mass = ramp(t, [(0, (30, 40, 34)), (0.3, (36, 46, 38)), (0.38, (84, 80, 76)), (0.55, (100, 96, 92)), (0.62, (200, 204, 212)), (1, (222, 226, 232))])
ATLAS['Massif'] = to_image('massif', np.dstack([mass, np.ones((S, S))]))
ATLAS['Grass'] = grass_img


def atlas_mat(look):
    m, nt, bsdf = new_mat('atlas_' + look)
    tex = nt.nodes.new('ShaderNodeTexImage'); tex.image = ATLAS[look]
    nt.links.new(tex.outputs['Color'], bsdf.inputs['Base Color'])
    bsdf.inputs['Roughness'].default_value = 0.85
    alpha = tex.outputs['Alpha'] if look in ('Conifer', 'Grass') else None
    haze_mix(nt, bsdf.outputs[0], alpha)
    return m


ATLAS_MAT = {k: atlas_mat(k) for k in ATLAS}


def to_atlas(key, me, look, quadrant=0):
    """Remap a mesh's UVs into its atlas and give it the atlas as its only material."""
    bm = bmesh.new(); bm.from_mesh(me)
    uv = bm.loops.layers.uv.verify()
    zs = [v.co.z for v in bm.verts]; zlo, zhi = min(zs), max(zs); span = max(zhi - zlo, 1e-6)
    xs = [v.co.x for v in bm.verts]; xlo, xhi = min(xs), max(xs)
    for f in bm.faces:
        for loop in f.loops:
            p = loop.vert.co
            if look in ('Conifer', 'Broadleaf') and f.material_index == 0:  # bark: wrapped round the trunk
                bottom = 0.13 if look == 'Conifer' else 0  # (above the conifer atlas's foliage strip)
                loop[uv].uv = ((math.atan2(p.y, p.x) / 6.2832 + 0.5) * 0.5, bottom + (1 - bottom) * (p.z - zlo) / span)
            elif look == 'Conifer' and f.material_index == 2:  # the far spruce: the solid foliage strip
                loop[uv].uv = (0.02 + 0.46 * (math.atan2(p.y, p.x) / 6.2832 + 0.5), 0.01 + 0.10 * (p.z - zlo) / span)
            elif look == 'Conifer':  # needle cards keep their own UVs, moved to the right half
                u, vv = loop[uv].uv
                loop[uv].uv = (0.5 + 0.5 * min(max(u, 0), 1), vv)
            elif look == 'Broadleaf':  # the crown: one of four leaf colours
                loop[uv].uv = (0.5 + 0.125 * (quadrant + 0.05 + 0.9 * (math.atan2(p.y, p.x) / 6.2832 + 0.5)), (p.z - zlo) / span)
            elif look == 'Rock':
                d = p.normalized() if p.length else Vector((0, 0, 1))
                loop[uv].uv = (math.atan2(d.y, d.x) / 6.2832 + 0.5, math.asin(max(-1, min(1, d.z))) / 3.1416 + 0.5)
            elif look == 'Massif':  # height up the texture; steep faces read as rock, not snow
                steep = 1 - abs(f.normal.z)
                loop[uv].uv = ((p.x - xlo) / max(xhi - xlo, 1e-6), max(0, (p.z - zlo) / span - 0.12 * steep))
    for f in bm.faces:
        f.material_index = 0
    bm.to_mesh(me); bm.free()
    me.materials.clear(); me.materials.append(ATLAS_MAT[look])
    stats['meshes'][key]['look'] = look


for key, me in lib.items():
    if key.startswith(('spruce', 'pine', 'young', 'snag', 'log')):
        to_atlas(key, me, 'Conifer')
    elif key.startswith('broad'):
        to_atlas(key, me, 'Broadleaf', int(key[-1]) if key[-1].isdigit() else 1)
    elif key.startswith('rock'):
        to_atlas(key, me, 'Rock')
    elif key.startswith('massif'):
        to_atlas(key, me, 'Massif')
    elif key.startswith('grass'):
        stats['meshes'][key]['look'] = 'Grass'

lod_of = lambda k: 'spruce_lod' if k.startswith(('spruce', 'young')) else 'pine_lod' if k.startswith('pine') else 'broad_lod' if k.startswith('broad') else k
placed = []  # (mesh key, location, yaw, scale (x,y,z), layer)


def place(key, x, y, scale, layer, yaw=None, z=None, sz=None):
    if math.hypot(x + 170, y - 46) < 50:  # keep the outside camera's own spot clear (photos only)
        return
    if layer == 'near' and math.hypot(x, y) > 400:  # 9.4: low-detail meshes past about 400 studs
        key = lod_of(key)
    yaw = rng.random() * 6.28 if yaw is None else yaw
    mirror = -1 if rng.random() < 0.5 else 1  # mirrored and scaled so no two neighbours match
    placed.append((key, Vector((x, y, H(x, y) if z is None else z)), yaw, (scale * mirror, scale, scale * (sz or 1)), layer))


# Near layer: clumps of 8-20 trees with gaps between trunks, lone trees in the meadow, boulders, logs
for side in (1, -1):
    x = -NEAR_X
    while x < NEAR_X:
        cx, cy = x + rng.uniform(-20, 20), side * rng.uniform(55, 130)
        for t in range(rng.randint(8, 20)):
            px, py = cx + rng.gauss(0, 22), cy + side * abs(rng.gauss(0, 18))
            if abs(py) < 34:
                continue
            roll = rng.random()
            if roll < 0.40:
                place(f'spruce_{rng.randint(0, 3)}', px, py, rng.uniform(.75, 1.4), 'near')
            elif roll < 0.62:
                place(f'pine_{rng.randint(0, 2)}', px, py, rng.uniform(.7, 1.3), 'near', yaw=rng.uniform(-.15, .15))
            elif roll < 0.78:
                place(f'broad_{rng.randint(0, 3)}', px, py, rng.uniform(.75, 1.3), 'near')
            elif roll < 0.92:
                place(f'young_{rng.randint(0, 1)}', px, py, rng.uniform(.7, 1.4), 'near')
            else:
                place(f'snag_{rng.randint(0, 1)}', px, py, rng.uniform(.8, 1.3), 'near')
        if rng.random() < 0.5:
            place(f'log_{rng.randint(0, 1)}', cx + rng.uniform(-30, 30), cy + rng.uniform(-10, 10), rng.uniform(.8, 1.2), 'near')
        x += rng.uniform(70, 120)
    for k in range(10):  # lone trees out in the meadow
        place(f'pine_{rng.randint(0, 2)}', rng.uniform(-NEAR_X, NEAR_X), side * rng.uniform(36, 60), rng.uniform(.7, 1.1), 'near', yaw=rng.uniform(-.15, .15))
    for k in range(14):  # boulder clusters of 3-9, half sunk
        cx, cy = rng.uniform(-NEAR_X, NEAR_X), side * rng.uniform(30, 150)
        for b in range(rng.randint(3, 9)):
            s = rng.uniform(2, 7)
            px, py = cx + rng.gauss(0, 7), cy + rng.gauss(0, 5)
            place(f'rock_{rng.randint(0, 5)}', px, py, s, 'near', z=H(px, py) - s * 0.25)
    # tall dry grass: patches along the track so the ground mostly disappears near it
    for gx in range(-NEAR_X, NEAR_X, 22):
        for gy in range(14, 110, 22):
            if rng.random() < 0.85 - gy / 300:
                place(f'grass_{rng.randint(0, 1)}', gx + rng.uniform(-4, 4), side * (gy + rng.uniform(-4, 4)), rng.uniform(.9, 1.15), 'near')

# Mid layer: continuous walls of low-detail spruce, at least 3 rows deep, ragged edge, an autumn band in front
for side in (1, -1):
    for gx in range(-MID_X, MID_X, 14):
        edge = 160 + 35 * noise.noise(Vector((gx / 140, side * 5, 0))) + rng.uniform(-8, 8)
        rows = rng.randint(3, 5)
        for k in range(rows):
            py = side * (edge + k * 12 + rng.uniform(-4, 4)); px = gx + rng.uniform(-5, 5)
            if k == 0 and noise.noise(Vector((gx / 220, side * 9, 1))) > 0.15:
                place('broad_lod', px, py - side * 6, rng.uniform(.8, 1.2), 'mid')
            key = 'pine_lod' if rng.random() < 0.2 else 'spruce_lod'
            place(key, px, py, rng.uniform(.8, 1.5), 'mid' if k < 3 else 'mid-back', yaw=rng.uniform(-.15, .15) if key == 'pine_lod' else None)
    for k in range(150):  # tree lines stepping up the hillsides behind
        px, py = rng.uniform(-MID_X, MID_X), side * rng.uniform(260, 700)
        place('spruce_lod', px, py, rng.uniform(.9, 1.4), 'mid')

# Horizon: massifs 3,000-9,000 studs out, peaks 1,500-3,500 high, mist collars round their middles
for k in range(9):
    side = 1 if k < 6 else -1
    x = -7000 + k * 1700 + rng.uniform(-500, 500) if side > 0 else -4000 + (k - 6) * 3500
    y = side * rng.uniform(3200, 8500)
    h = rng.uniform(1500, 3500); w = h * rng.uniform(1.3, 1.9)
    placed.append((f'massif_{k % 3}', Vector((x, y, -40)), rng.uniform(-.3, .3), (w, w * 0.8, h), 'horizon'))
    placed.append(('mist', Vector((x, y, h * rng.uniform(.38, .5))), rng.random() * 6.28, (w * 0.9, w * 0.75, h * 0.12), 'horizon'))
for nm in ('terrain_n', 'terrain_s'):
    placed.append((nm, Vector((0, 0, 0)), 0, (1, 1, 1), 'ground'))

# ---------- the train and the track bed from the real stretch
data = json.load(open(STRETCH))
prim = {}


def prim_mesh(code):
    if code in prim:
        return prim[code]
    bm = bmesh.new()
    if code == 'S':
        bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=8, radius=.5)
    elif code == 'C':
        bmesh.ops.create_cone(bm, cap_ends=True, segments=16, radius1=.5, radius2=.5, depth=1,
                              matrix=Matrix.Rotation(math.pi / 2, 4, 'Y'))
    elif code == 'W':
        vs = [bm.verts.new(v) for v in [(-.5, -.5, -.5), (.5, -.5, -.5), (-.5, -.5, .5), (.5, -.5, .5), (-.5, .5, .5), (.5, .5, .5)]]
        for f in [(0, 2, 3, 1), (2, 4, 5, 3), (0, 4, 2), (1, 3, 5), (0, 1, 5, 4)]:
            bm.faces.new([vs[i] for i in f])
    else:
        bmesh.ops.create_cube(bm, size=1)
    me = bpy.data.meshes.new('prim_' + code); bm.to_mesh(me); bm.free()
    me.materials.append(None)
    prim[code] = me
    return me


pmats = {}


def part_mat(c, m, t):
    key = (tuple(c), m, round(t, 2))
    if key not in pmats:
        mt, nt, bsdf = new_mat(str(key))
        bsdf.inputs['Base Color'].default_value = (*lin(c), 1)
        bsdf.inputs['Roughness'].default_value = .35 if m in ('Metal', 'Glass', 'SmoothPlastic', 'Marble') else .85
        if m == 'Metal':
            bsdf.inputs['Metallic'].default_value = .6
        if m == 'Neon':
            bsdf.inputs['Emission Color'].default_value = (*lin(c), 1); bsdf.inputs['Emission Strength'].default_value = 4
        if t > 0.01:
            bsdf.inputs['Alpha'].default_value = 1 - t
        haze_mix(nt, bsdf.outputs[0])
        pmats[key] = mt
    return pmats[key]


before = '--before' in flags
kept = {'train': 0, 'track': 0, 'landscape': 0}
for part in data['parts']:
    x, y, z = part['p']
    if part['k'] == 0:
        kind = 'train'
    elif abs(z) < 13 and y < 8:
        kind = 'track'  # bed, sleepers, rails, trackside: kept in both builds
    else:
        kind = 'landscape'
        if not before:
            continue
    kept[kind] += 1
    r = part['r']
    ob = bpy.data.objects.new('p', prim_mesh(part['s']))
    rot = Matrix(((r[0], r[3], r[6], x), (r[1], r[4], r[7], y), (r[2], r[5], r[8], z), (0, 0, 0, 1)))
    ob.matrix_world = CONVERT @ rot @ Matrix.Diagonal((*part['z'], 1))
    ob.material_slots[0].link = 'OBJECT'; ob.material_slots[0].material = part_mat(part['c'], part['m'], part.get('t', 0))
    coll.objects.link(ob)
for light in data.get('lights', []):
    lamp = bpy.data.lights.new('l', 'POINT'); lamp.color = lin(light['c'])
    lamp.energy = light['b'] * light['r'] ** 2 * 2.5; lamp.use_custom_distance = True; lamp.cutoff_distance = light['r'] * 1.5
    ob = bpy.data.objects.new('l', lamp); ob.location = CONVERT @ Vector(light['p']); coll.objects.link(ob)

if not before:
    land = bpy.data.collections.new('landscape'); coll.children.link(land)
    for key, loc, yaw, s, layer in placed:
        ob = bpy.data.objects.new(key, lib[key]); ob.location = loc; ob.rotation_euler = (0, 0, yaw); ob.scale = s
        ob['layer'] = layer
        land.objects.link(ob)

# ---------- light, sky and cameras (the same for before and after)
world = bpy.data.worlds.new('sky'); scene.world = world; world.use_nodes = True
wn = world.node_tree.nodes; bg = wn['Background']
tc = wn.new('ShaderNodeTexCoord'); sep = wn.new('ShaderNodeSeparateXYZ'); world.node_tree.links.new(tc.outputs['Generated'], sep.inputs[0])
ramp = wn.new('ShaderNodeValToRGB'); ramp.color_ramp.elements[0].color = (*HAZE, 1); ramp.color_ramp.elements[1].color = (0.12, 0.10, 0.10, 1)
ramp.color_ramp.elements[1].position = 0.45
clouds = wn.new('ShaderNodeTexNoise'); clouds.inputs['Scale'].default_value = 2.5; clouds.inputs['Detail'].default_value = 6
world.node_tree.links.new(tc.outputs['Generated'], clouds.inputs['Vector'])
mix = wn.new('ShaderNodeMix'); mix.data_type = 'RGBA'; mix.blend_type = 'OVERLAY'; mix.inputs['Factor'].default_value = 0.5
world.node_tree.links.new(sep.outputs['Z'], ramp.inputs[0]); world.node_tree.links.new(ramp.outputs['Color'], mix.inputs[6])
world.node_tree.links.new(clouds.outputs['Color'], mix.inputs[7]); world.node_tree.links.new(mix.outputs[2], bg.inputs['Color'])
bg.inputs['Strength'].default_value = 1.4
sun = bpy.data.objects.new('sun', bpy.data.lights.new('sun', 'SUN')); sun.data.energy = 1.6; sun.data.angle = math.radians(25)
sun.data.color = (1.0, 0.86, 0.74); sun.rotation_euler = (math.radians(62), 0, math.radians(-35)); coll.objects.link(sun)


def camera(name, eye, look, lens):
    cam = bpy.data.objects.new(name, bpy.data.cameras.new(name)); coll.objects.link(cam)
    cam.location = CONVERT @ Vector(eye)
    cam.rotation_euler = ((CONVERT @ Vector(look)) - cam.location).to_track_quat('-Z', 'Y').to_euler()
    cam.data.lens = lens; cam.data.clip_end = 30000
    return cam


cams = {
    'window': camera('cam_window', (-28.2, 5.4, 1.2), (-12, 14, 300), 24),   # seated, through a +z window
    'outside': camera('cam_outside', (-170, 30, -46), (60, 26, 160), 28),  # the outside camera, behind and beside
}
scene.render.engine = 'CYCLES'; scene.cycles.samples = 16 if '--quick' in flags else 48; scene.cycles.use_denoising = True
scene.cycles.transparent_max_bounces = 16
scene.render.resolution_x, scene.render.resolution_y = (480, 270) if '--quick' in flags else (960, 540)
scene.view_settings.view_transform = 'AgX'; scene.view_settings.exposure = 0.3

# ---------- device cost: per mesh, per layer, per build; Performance swaps near trees past 250 studs for LODs
lod_of = lambda k: 'spruce_lod' if k.startswith(('spruce', 'young')) else 'pine_lod' if k.startswith('pine') else 'broad_lod' if k.startswith('broad') else k
quality = {}; perf = {}; parts = {}
for key, loc, yaw, s, layer in placed:
    t = stats['meshes'][key]['tris']
    cat = stats['meshes'][key]['category'].replace('-lod', '').replace('-perf', '')
    quality[cat] = quality.get(cat, 0) + t
    parts[layer] = parts.get(layer, 0) + 1
    if layer == 'mid-back':  # Performance: fewer Mid rows (the front three stay)
        perf['_dropped_parts'] = perf.get('_dropped_parts', 0) + 1
        continue
    pk = key
    if layer == 'near' and Vector((loc.x, loc.y)).length > 250:
        pk = lod_of(key)
    if key.startswith('grass_'):
        pk = 'grass_perf'
    perf[cat] = perf.get(cat, 0) + stats['meshes'][pk]['tris']
track_tris = 0
TRI = {'B': 12, 'W': 8, 'C': 88, 'S': 432}  # the audit's per-primitive estimate
for part in data['parts']:
    if part['k'] == 1 and abs(part['p'][2]) < 13 and part['p'][1] < 8:
        track_tris += TRI[part['s']]
stats['placed'] = {k: sum(1 for p in placed if p[0] == k) for k in lib}
stats['window'] = {
    'meshparts_by_layer': parts,
    'meshparts': sum(parts.values()),
    'track_parts_kept': kept['track'], 'track_tris_est': track_tris,
    'train_parts': kept['train'],
    'unique_meshes': {c: sum(1 for m in stats['meshes'].values() if m['category'].split('-')[0] == c) for c in ('tree', 'rock', 'grass', 'mountain', 'mist', 'ground')},
    'quality_tris_by_kind': quality, 'quality_tris': sum(quality.values()),
    'performance_tris_by_kind': perf, 'performance_tris': sum(v for k, v in perf.items() if not k.startswith('_')),
    'textures': ['needles.png 256', 'grass.png 256', '+ bark, rock, ground, massif to bake at 512'],
}
if not before:
    json.dump(stats, open(os.path.join(OUT, 'stats.json'), 'w'), indent=1)
    for key, me in lib.items():  # one OBJ per mesh, for the Studio 3D Importer later
        ob = bpy.data.objects.new(key, me); coll.objects.link(ob)
        bpy.ops.object.select_all(action='DESELECT'); ob.select_set(True); bpy.context.view_layer.objects.active = ob
        bpy.ops.wm.obj_export(filepath=os.path.join(OUT, 'meshes', key + '.obj'), export_selected_objects=True,
                              forward_axis='NEGATIVE_Z', up_axis='Y', export_materials=False)
        bpy.data.objects.remove(ob)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, 'landscape-view.blend'))
    print('STATS', json.dumps(stats['window']))
if '--render' in flags:
    for name, cam in cams.items():
        scene.camera = cam
        scene.render.filepath = os.path.join(OUT, f"{'before' if before else 'after'}-{name}.png")
        bpy.ops.render.render(write_still=True)
