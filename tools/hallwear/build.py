"""Blender 5.2: the Depot hall's lived-in props (Builders/HallWear) as phone-cheap meshes.

blender -b --python tools/hallwear/build.py -- <out dir> [--no-render]

Each prop is one mesh with one baked 512 texture: procedural paint, tin, leather, canvas and wood
with grime gathering in the crevices (ambient occlusion baked into the colour). Sizes are in studs,
standing on z = 0 with the front toward -Y here (-Z in the exported OBJ, the MeshPart front).
Writes <id>.obj/.mtl/.png per prop and a 50% close-up render of each (review_<id>.png).

  churn    a 17-gallon milk churn: lathe body, shoulder and neck, rolled hoops, two handles,
           a lid with its knob, dents, the paint worn to the tin at the hoops and rust at the foot
  trunk    a steamer trunk: domed lid seam, two leather straps with buckles, brass corner caps,
           rivet rows, end handles and travel labels
  hatbox   a round hatbox with its lid rim and a strap
  barrow   a porter's barrow: plank bed on iron rails, nose plate, two spoked wheels, legs
  sack     a full canvas mail sack fallen over: wide flat base, sagging top, folds and creases, a
           pleated neck tied with two turns of rope, the Company's stencil
  coat     a travelling coat thrown over a case, skirts hanging in folds, a sleeve fallen down the front
  puddle   a thin pool with a ragged edge (Builders/HallWear makes it dark glass that holds the lamps)
  spall    brick spalled off a wall's face where a poster hung: a jagged rim of weathered face standing
           proud of raw red cores and crumbled mortar (owner 11-29: posters and signs out, erosion in)
  ivy_hang ivy come in through a gable, hanging down a wall in trailing strands: thick and woody at
           the top, thinning to loose tips (wall at y = 0, leaves toward -Y)
  ivy_trail a narrower trail of the same
  emblem   the floor roundel as the game icon shows it: LobbyBuilder's rings, portal, sleepers and rails
           with worn, tarnished brass, mottled slate and grained sleepers

  --only=a,b builds just those props.
"""
import bpy, bmesh, math, sys, random
from pathlib import Path
from mathutils import Vector, Matrix, noise

args = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
OUT = Path(args[0] if args else 'assets/hallwear')
OUT.mkdir(parents=True, exist_ok=True)
RENDER = '--no-render' not in args
ONLY = next((a.split('=', 1)[1].split(',') for a in args if a.startswith('--only=')), None)
TEX = 512
TEX_FOR = {'emblem': 1024, 'ivy_hang': 1024}
random.seed(1887)


def clear():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob, do_unlink=True)


def mat(name, base, rough=.7, metal=0., grime=.55, rust=None, grain=None):
    """A procedural surface: base colour broken up by noise, darker where occluded (grime), with
    optional rust patches and wood/canvas grain."""
    m = bpy.data.materials.new(name); m.use_nodes = True
    nt = m.node_tree; n = nt.nodes; L = nt.links
    bsdf = n['Principled BSDF']
    bsdf.inputs['Roughness'].default_value = rough; bsdf.inputs['Metallic'].default_value = metal
    tex = n.new('ShaderNodeTexNoise'); tex.inputs['Scale'].default_value = 9; tex.inputs['Detail'].default_value = 8
    ramp = n.new('ShaderNodeValToRGB')
    ramp.color_ramp.elements[0].color = (*[c * .78 for c in base], 1); ramp.color_ramp.elements[1].color = (*base, 1)
    L.new(tex.outputs['Fac'], ramp.inputs['Fac'])
    col = ramp.outputs['Color']
    if grain:
        wave = n.new('ShaderNodeTexWave'); wave.inputs['Scale'].default_value = grain; wave.inputs['Distortion'].default_value = 6
        mix = n.new('ShaderNodeMix'); mix.data_type = 'RGBA'; mix.blend_type = 'MULTIPLY'; mix.inputs['Factor'].default_value = .35
        L.new(col, mix.inputs[6]); L.new(wave.outputs['Color'], mix.inputs[7]); col = mix.outputs[2]
    if rust:
        rn = n.new('ShaderNodeTexNoise'); rn.inputs['Scale'].default_value = 4; rn.inputs['Detail'].default_value = 10
        rr = n.new('ShaderNodeValToRGB'); rr.color_ramp.elements[0].position = .63; rr.color_ramp.elements[1].position = .68
        L.new(rn.outputs['Fac'], rr.inputs['Fac'])
        mix = n.new('ShaderNodeMix'); mix.data_type = 'RGBA'
        mix.inputs[7].default_value = (*rust, 1)
        L.new(rr.outputs['Color'], mix.inputs['Factor']); L.new(col, mix.inputs[6]); col = mix.outputs[2]
    ao = n.new('ShaderNodeAmbientOcclusion'); ao.inputs['Distance'].default_value = .35
    dirt = n.new('ShaderNodeMix'); dirt.data_type = 'RGBA'
    dirt.inputs[7].default_value = (.05, .04, .03, 1)
    inv = n.new('ShaderNodeMath'); inv.operation = 'SUBTRACT'; inv.inputs[0].default_value = 1
    L.new(ao.outputs['AO'], inv.inputs[1])
    gm = n.new('ShaderNodeMath'); gm.operation = 'MULTIPLY'; gm.inputs[1].default_value = grime
    L.new(inv.outputs[0], gm.inputs[0]); L.new(gm.outputs[0], dirt.inputs['Factor'])
    L.new(col, dirt.inputs[6])
    L.new(dirt.outputs[2], bsdf.inputs['Base Color'])
    return m


def obj_from(bm, name, material):
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(ob)
    me.materials.append(material)
    return ob


def lathe(profile, segs=24, name='lathe', material=None):
    """Revolve (radius, height) pairs about z."""
    bm = bmesh.new(); rings = []
    for r, z in profile:
        rings.append([bm.verts.new((r * math.cos(a), r * math.sin(a), z)) for a in
                      [2 * math.pi * i / segs for i in range(segs)]])
    for a, b in zip(rings, rings[1:]):
        for i in range(segs):
            bm.faces.new((a[i], a[(i + 1) % segs], b[(i + 1) % segs], b[i]))
    bm.faces.new(list(reversed(rings[0]))); bm.faces.new(rings[-1])
    return obj_from(bm, name, material)


def torus(R, r, at, rot=(0, 0, 0), name='ring', material=None, segs=(24, 8)):
    bpy.ops.mesh.primitive_torus_add(major_radius=R, minor_radius=r, major_segments=segs[0], minor_segments=segs[1],
                                     location=at, rotation=rot)
    ob = bpy.context.object; ob.name = name; ob.data.materials.append(material); return ob


def box(size, at, rot=(0, 0, 0), bevel=.04, name='box', material=None):
    bpy.ops.mesh.primitive_cube_add(size=1, location=at, rotation=rot)
    ob = bpy.context.object; ob.scale = size; ob.name = name
    bpy.ops.object.transform_apply(scale=True)
    if bevel:
        mod = ob.modifiers.new('b', 'BEVEL'); mod.width = bevel; mod.segments = 2
        bpy.ops.object.modifier_apply(modifier='b')
    ob.data.materials.append(material); return ob


def cyl(r, depth, at, rot=(0, 0, 0), name='cyl', material=None, verts=16):
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=depth, location=at, rotation=rot, vertices=verts)
    ob = bpy.context.object; ob.name = name; ob.data.materials.append(material); return ob


def ball(r, at, name='ball', material=None):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=r, location=at, segments=10, ring_count=6)
    ob = bpy.context.object; ob.name = name; ob.data.materials.append(material); return ob


def dent(ob, centre, radius, depth):
    """Push vertices near `centre` inward along their normals."""
    for v in ob.data.vertices:
        d = (ob.matrix_world @ v.co - Vector(centre)).length
        if d < radius:
            v.co -= v.normal * depth * (1 - d / radius) ** 2


def join(objs, name):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join(); ob = bpy.context.object; ob.name = name
    bpy.ops.object.shade_auto_smooth(angle=math.radians(35))
    return ob


def bake_export(ob):
    """One UV atlas, the materials' colour (with baked grime) into one 512 image, OBJ out."""
    bpy.ops.object.select_all(action='DESELECT'); ob.select_set(True); bpy.context.view_layer.objects.active = ob
    # stand it on its base, centred, as Builders/HallWear places it (MeshParts sit on their box centre)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    lo = [v.co for v in ob.data.vertices]
    shift = Vector(((min(v.x for v in lo) + max(v.x for v in lo)) / 2, (min(v.y for v in lo) + max(v.y for v in lo)) / 2,
                    min(v.z for v in lo)))
    for v in ob.data.vertices:
        v.co -= shift
        v.co.x, v.co.y = -v.co.x, -v.co.y  # half round, so the front (-Y) leaves the OBJ facing -Z
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=.02)
    bpy.ops.object.mode_set(mode='OBJECT')
    tex = TEX_FOR.get(ob.name, TEX)
    im = bpy.data.images.new(f'{ob.name}_tex', tex, tex)
    for m in ob.data.materials:
        node = m.node_tree.nodes.new('ShaderNodeTexImage'); node.image = im
        m.node_tree.nodes.active = node
    if ob.name == 'emblem':   # its brass bakes as colour: a metal's diffuse pass is black
        for m in ob.data.materials:
            m.node_tree.nodes['Principled BSDF'].inputs['Metallic'].default_value = 0
    sc = bpy.context.scene; sc.render.engine = 'CYCLES'; sc.cycles.samples = 32
    sc.render.bake.use_pass_direct = False; sc.render.bake.use_pass_indirect = False
    sc.render.bake.margin = 4
    bpy.ops.object.bake(type='DIFFUSE')
    if HAUL:  # the haul sits in the dim saloon: a quarter lighter, or it sinks into the dark table
        import numpy as np
        px = np.array(im.pixels[:], dtype=np.float32).reshape(-1, 4)
        px[:, :3] = np.clip(px[:, :3] * 1.25, 0, 1)
        im.pixels = px.ravel()
    im.filepath_raw = str(OUT / f'{ob.name}.png'); im.file_format = 'PNG'; im.save()
    # the exported mesh carries just the baked image
    baked = bpy.data.materials.new(f'{ob.name}_baked'); baked.use_nodes = True
    t = baked.node_tree.nodes.new('ShaderNodeTexImage'); t.image = im
    baked.node_tree.links.new(t.outputs['Color'], baked.node_tree.nodes['Principled BSDF'].inputs['Base Color'])
    ob.data.materials.clear(); ob.data.materials.append(baked)
    bpy.ops.wm.obj_export(filepath=str(OUT / f'{ob.name}.obj'), export_selected_objects=True, forward_axis='NEGATIVE_Z',
                          up_axis='Y', export_materials=True, path_mode='RELATIVE', export_normals=True, export_uv=True)
    return len(ob.data.polygons)


def shot(ob, path):
    sc = bpy.context.scene
    for o in list(sc.objects):
        if o.type in ('CAMERA', 'LIGHT'):
            bpy.data.objects.remove(o, do_unlink=True)
    lo = [ob.matrix_world @ Vector(c) for c in ob.bound_box]
    centre = sum(lo, Vector()) / 8; span = max((a - b).length for a in lo for b in lo)
    cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam')); sc.collection.objects.link(cam)
    # wall pieces face +Y once bake_export has turned them for the OBJ: look at their face, not the wall side
    face = 1 if ob.name in ('spall', 'ivy_hang', 'ivy_trail') else -1
    cam.location = centre + Vector((span * .8 * -face, span * 1.3 * face, span * .55)); cam.data.lens = 50
    if ob.name == 'emblem':   # a floor inlay: from above, a little toward the hall
        cam.location = centre + Vector((0, -span * .35, span * 1.25))
    cam.rotation_euler = (centre - cam.location).to_track_quat('-Z', 'Y').to_euler(); sc.camera = cam
    for loc, e, col in [((3, -4, 5), 600, (1, .82, .62)), ((-4, -1, 3), 180, (.7, .78, 1))]:
        lamp = bpy.data.objects.new('l', bpy.data.lights.new('l', 'AREA')); sc.collection.objects.link(lamp)
        lamp.data.energy = e * span; lamp.data.size = span; lamp.data.color = col
        lamp.location = centre + Vector((loc[0], loc[1] * -face, loc[2])) * span * .5
        lamp.rotation_euler = (centre - lamp.location).to_track_quat('-Z', 'Y').to_euler()
    sc.world.use_nodes = True; sc.world.node_tree.nodes['Background'].inputs['Color'].default_value = (.03, .03, .035, 1)
    sc.render.resolution_x = sc.render.resolution_y = 480; sc.cycles.samples = 48; sc.cycles.use_denoising = True
    sc.view_settings.view_transform = 'AgX'; sc.render.filepath = str(path); bpy.ops.render.render(write_still=True)


# ---------------------------------------------------------------------------------------------
# linear colours (they read lighter on screen): dark, as the hall's lamps will lift them
TIN = (.34, .35, .33); PAINT = (.07, .11, .09); RUST = (.11, .035, .012)
LEATHER = (.16, .07, .035); BRASS = (.5, .34, .12); CANVAS = (.19, .15, .09); WOOD = (.2, .1, .05); IRON = (.05, .045, .04)


def churn():
    painted = mat('churn_paint', PAINT, rough=.6, rust=RUST, grime=.6)
    tin = mat('churn_tin', TIN, rough=.35, metal=.85, rust=RUST, grime=.5)
    body = lathe([(.0, 0), (.6, 0), (.64, .05), (.65, .3), (.66, 1.3), (.6, 1.55), (.42, 1.82), (.34, 1.9), (.34, 2.08),
                  (.4, 2.1), (.4, 2.16), (.0, 2.16)], segs=28, name='body', material=painted)
    for c, r, d in [((.5, -.4, .9), .3, .05), ((-.45, .45, .6), .25, .04), ((.2, .62, 1.2), .22, .035)]:
        dent(body, c, r, d)
    parts = [body]
    for z in (.32, 1.3):
        parts.append(torus(.665, .035, (0, 0, z), name='hoop', material=tin))
    for s in (-1, 1):
        parts.append(torus(.16, .03, (s * .5, 0, 1.62), rot=(math.pi / 2, 0, 0), name='handle', material=tin))
    parts.append(cyl(.43, .12, (0, 0, 2.22), name='lid', material=tin, verts=24))
    parts.append(cyl(.12, .14, (0, 0, 2.34), name='knob', material=tin, verts=12))
    parts.append(ball(.07, (0, 0, 2.43), name='knob_top', material=tin))
    for i in range(16):  # rivets round the shoulder seam
        a = 2 * math.pi * i / 16
        parts.append(ball(.025, (.61 * math.cos(a), .61 * math.sin(a), 1.52), name='rivet', material=tin))
    return join(parts, 'churn')


def trunk():
    hide = mat('trunk_hide', LEATHER, rough=.75, grime=.6)
    brass = mat('trunk_brass', BRASS, rough=.3, metal=.9, grime=.55)
    strap = mat('trunk_strap', (.16, .08, .05), rough=.65, grime=.5)
    label = mat('trunk_label', (.42, .34, .2), rough=.9, grime=.4)
    W, D, H = 2.2, 1.3, 1.25
    parts = [box((W, D, H * .72), (0, 0, H * .36), name='base', material=hide, bevel=.05),
             box((W, D, H * .28), (0, 0, H * .86), name='lid', material=hide, bevel=.07)]
    parts.append(box((W + .02, D + .02, .05), (0, 0, H * .72), name='seam', material=brass, bevel=.01))
    for x in (-.55, .55):
        parts.append(box((.16, D + .04, H + .04), (x, 0, H / 2), name='strap', material=strap, bevel=.01))
        parts.append(box((.2, .04, .16), (x, -D / 2 - .03, H * .62), name='buckle', material=brass, bevel=.008))
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (0, 1):
                parts.append(box((.18, .18, .18), (sx * (W / 2 - .07), sy * (D / 2 - .07), .07 + sz * (H - .14)),
                                 name='corner', material=brass, bevel=.03))
        parts.append(box((.06, .5, .1), (sx * (W / 2 + .03), 0, H * .62), name='handle', material=strap, bevel=.02))
    for i in range(9):  # rivet row along the lid seam
        parts.append(ball(.022, (-W / 2 + .2 + i * (W - .4) / 8, -D / 2 - .01, H * .68), name='rivet', material=brass))
    for x, z, r in [(-.25, .45, 8), (.2, .25, -5)]:  # travel labels on the front
        lab = box((.38, .01, .26), (x, -D / 2 - .012, z), rot=(0, math.radians(r), 0), name='label', material=label, bevel=0)
        parts.append(lab)
    return join(parts, 'trunk')


def hatbox():
    card = mat('hat_card', (.14, .045, .04), rough=.85, grime=.5)
    band = mat('hat_band', (.12, .07, .05), rough=.6, grime=.4)
    parts = [lathe([(0, 0), (.5, 0), (.5, .55), (0, .55)], segs=28, name='box', material=card),
             lathe([(0, .5), (.53, .5), (.53, .72), (0, .72)], segs=28, name='lid', material=card),
             box((.08, 1.1, .02), (0, 0, .73), name='strap', material=band, bevel=0),
             box((.08, .02, .7), (0, -.53, .37), name='strap2', material=band, bevel=0),
             box((.08, .02, .7), (0, .53, .37), name='strap3', material=band, bevel=0)]
    return join(parts, 'hatbox')


def barrow():
    wood = mat('bar_wood', WOOD, rough=.8, grime=.6, grain=6)
    iron = mat('bar_iron', IRON, rough=.5, metal=.8, rust=RUST, grime=.4)
    L = 4.6
    parts = []
    for i in range(5):  # the plank bed, gaps between planks
        parts.append(box((L * .78, .38, .1), (-.2, -.84 + i * .42, .95), name='plank', material=wood, bevel=.015))
    for s in (-1, 1):  # rails running out into handles
        parts.append(box((L + .4, .12, .12), (-.1, s * 1.02, 1.0), name='rail', material=iron, bevel=.02))
        parts.append(cyl(.06, .5, (-L / 2 - .3, s * 1.02, 1.0), rot=(0, math.pi / 2, 0), name='grip', material=wood))
        parts.append(box((.1, .1, .9), (-1.6, s * .95, .5), name='leg', material=iron, bevel=.015))
        # a spoked wheel
        hub = (1.3, s * 1.2, .75)
        parts.append(torus(.7, .06, hub, rot=(math.pi / 2, 0, 0), name='rim', material=iron, segs=(28, 8)))
        parts.append(cyl(.14, .22, hub, rot=(math.pi / 2, 0, 0), name='hub', material=iron, verts=12))
        for k in range(8):
            a = math.pi * k / 4
            parts.append(box((.05, .05, 1.28), hub, rot=(0, a, 0), name='spoke', material=iron, bevel=0))
    parts.append(box((.12, 2.3, .9), (L / 2 - .25, 0, 1.4), name='nose', material=iron, bevel=.02))
    parts.append(cyl(.05, 2.5, (1.3, 0, .75), rot=(math.pi / 2, 0, 0), name='axle', material=iron, verts=10))
    return join(parts, 'barrow')


def sack():
    canvas = mat('sack_canvas', CANVAS, rough=.95, grime=.7, grain=40)
    ink = mat('sack_ink', (.012, .01, .008), rough=.9, grime=.2)
    rope = mat('sack_rope', (.16, .11, .05), rough=.9, grime=.5, grain=60)
    # a full canvas sack fallen over: a wide flat base settled onto the floor, the top sagging
    # between what is packed inside, folds and creases in the cloth, narrowing to a bunched neck at +X
    bpy.ops.mesh.primitive_cube_add(size=2, location=(0, 0, 0))
    bag = bpy.context.object; bag.name = 'bag'; bag.data.materials.append(canvas)
    sub = bag.modifiers.new('s', 'SUBSURF'); sub.levels = 3; bpy.ops.object.modifier_apply(modifier='s')
    for v in bag.data.vertices:
        x, y, z = v.co  # each in -1..1 (rounded)
        neck = max(x - .25, 0) / .75
        w = .55 * (1 - .62 * neck ** 1.3) * (1 + .16 * min(max(-z, 0), 1))  # the base spreads wider
        h = .32 * (1 - .5 * neck ** 1.1)
        top = max(z, 0)
        sag = .3 * math.exp(-((x + .15) / .55) ** 2) * top  # the middle settles
        fold = .045 * math.sin(x * 9 + 2.2 * math.sin(y * 3.1)) * (z > -.4)  # long folds across the cloth
        crease = .03 * math.sin(math.atan2(y, z + 1.2) * 11) * neck  # pleats gathering to the neck
        lump = noise.noise(Vector((x * 1.6, y * 1.6, z * 1.6))) * .06 * top
        zz = (z * h + h) * (1 - sag) + (fold + lump) * (z > -.3)
        if z < -.6:
            zz = min(zz, .015)  # flat on the floor
        v.co = Vector((x * .78, y * w + crease * y, max(zz, 0)))
    parts = [bag]
    # the neck: canvas gathered into pleats, flaring above the tie
    bpy.ops.mesh.primitive_cylinder_add(radius=1, depth=1, vertices=32, location=(0, 0, 0))
    neck = bpy.context.object; neck.name = 'neck'; neck.data.materials.append(canvas)
    sub = neck.modifiers.new('s', 'SUBSURF'); sub.levels = 2; bpy.ops.object.modifier_apply(modifier='s')
    for v in neck.data.vertices:
        t = v.co.z + .5  # 0..1 along the neck
        r = .2 - .08 * math.sin(math.pi * min(t / .55, 1)) + .07 * max(t - .55, 0) / .45
        a = math.atan2(v.co.y, v.co.x)
        r *= 1 + .16 * math.sin(a * 9 + t * 3)  # pleats
        v.co = Vector((t * .42, r * math.cos(a), r * math.sin(a)))
    neck.location = (.66, 0, .22)
    parts.append(neck)
    for k, dx in enumerate((.86, .9)):  # two turns of rope round the gather
        parts.append(torus(.135 + k * .01, .028, (dx, 0, .22), rot=(0, math.pi / 2, 0), name='tie', material=rope, segs=(18, 6)))
    tail = cyl(.022, .4, (.92, -.12, .07), rot=(math.radians(70), 0, math.radians(20)), name='end', material=rope, verts=6)
    parts.append(tail)
    bpy.ops.object.text_add(location=(-.12, 0, 1.0))
    txt = bpy.context.object; txt.data.body = 'C.D. MAILS'; txt.data.size = .22; txt.data.align_x = 'CENTER'
    txt.data.align_y = 'CENTER'; txt.data.extrude = .003
    bpy.ops.object.convert(target='MESH'); txt.data.materials.append(ink)
    sw = txt.modifiers.new('w', 'SHRINKWRAP'); sw.target = bag; sw.wrap_method = 'PROJECT'
    sw.use_project_z = True; sw.use_negative_direction = True; sw.offset = .004
    bpy.context.view_layer.objects.active = txt; bpy.ops.object.modifier_apply(modifier='w')
    parts.append(txt)
    return join(parts, 'sack')


def puddle():
    water = mat('puddle_water', (.006, .007, .009), rough=.05, grime=.0)
    # a thin pool with a ragged, uneven edge: a fan of points round a noisy outline
    bm = bmesh.new(); n = 56
    centre = bm.verts.new((0, 0, .004))
    ring = []
    for i in range(n):
        a = 2 * math.pi * i / n
        r = 1 + .32 * noise.noise(Vector((math.cos(a) * 1.7, math.sin(a) * 1.7, .3))) + .12 * math.sin(a * 5 + 1) \
            + .07 * math.sin(a * 13)
        ring.append(bm.verts.new((r * math.cos(a) * 1.15, r * math.sin(a) * .78, .004)))
    for i in range(n):
        bm.faces.new((centre, ring[i], ring[(i + 1) % n]))
    return obj_from(bm, 'puddle', water)


def coat():
    wool = mat('coat_wool', (.2, .17, .12), rough=.95, grime=.6, grain=80)
    lining = mat('coat_lining', (.12, .03, .03), rough=.7, grime=.5)
    # a travelling coat thrown over a case: a cloth draped over a 1.5 x 1.0 top, its skirts hanging down
    # the front and side in folds, a sleeve fallen down the front, the collar turned up at the back
    bpy.ops.mesh.primitive_grid_add(x_subdivisions=28, y_subdivisions=36, size=1)
    cloth = bpy.context.object; cloth.name = 'cloth'; cloth.data.materials.append(wool)
    for v in cloth.data.vertices:
        u, w = v.co.x + .5, v.co.y + .5  # 0..1 across, 0..1 down the length
        x = (u - .5) * 1.6
        d = w * 2.6  # distance laid along the coat from the collar
        if d < 1.05:  # lying over the top, a little crumpled
            y, z = .5 - d, 0.0 + .03 * math.sin(u * 17) * math.sin(d * 6)
        else:  # over the front edge and hanging, folds deepening as it falls
            t = d - 1.05
            y = -.55 - .06 * t - .05 * math.sin(u * 13 + t * 2)
            z = -t
        z += noise.noise(Vector((x * 2, y * 2, d))) * .025
        v.co = Vector((x * (1 + .05 * max(d - 1.05, 0)), y, z))
    sol = cloth.modifiers.new('t', 'SOLIDIFY'); sol.thickness = .04
    bpy.context.view_layer.objects.active = cloth; bpy.ops.object.modifier_apply(modifier='t')
    parts = [cloth]
    sleeve = cyl(.16, 1.3, (-.62, -.62, -.55), rot=(math.radians(12), math.radians(8), 0), name='sleeve', material=wool, verts=12)
    parts.append(sleeve)
    parts.append(cyl(.17, .14, (-.55, -.66, -1.2), rot=(math.radians(12), 0, 0), name='cuff', material=lining, verts=12))
    dark = mat('coat_collar', (.1, .08, .06), rough=.9, grime=.5)
    parts.append(box((1.1, .16, .2), (0, .46, .09), rot=(math.radians(-25), 0, 0), name='collar', material=dark, bevel=.05))
    ob = join(parts, 'coat')
    for v in ob.data.vertices:
        v.co.z += 1.55  # its top lies 1.55 above the floor, the hem ends near the floor
    return ob


def spall():
    """Brick spalled off the face where a poster hung, about 7.4 x 6 studs, wall at y = 0, out toward -Y."""
    rnd = random.Random(29)
    face = mat('spall_face', (.11, .045, .03), rough=.95, grime=.8)
    cores = [mat('spall_core', (.2, .07, .042), rough=.9, grime=.7), mat('spall_core2', (.13, .05, .033), rough=.9, grime=.75),
             mat('spall_core3', (.25, .1, .06), rough=.9, grime=.65), mat('spall_core4', (.08, .04, .03), rough=.95, grime=.8)]
    mortar = mat('spall_mortar', (.09, .08, .065), rough=1., grime=.9)
    W_, H_ = 7.4, 6.0
    def edge(a):  # the break's outline: a ragged ellipse, lower edge drooping where the water ran
        r = 1 + .18 * noise.noise(Vector((math.cos(a) * 2.3, math.sin(a) * 2.3, .7))) + .07 * math.sin(a * 9 + 2)
        return Vector((math.cos(a) * W_ * .42 * r, 0, H_ / 2 + math.sin(a) * H_ * .4 * r * (1.12 if math.sin(a) < 0 else 1)))
    parts = []
    # the broken rim of the old face: a band round the outline, standing 0.09 proud, its inner edge chipped
    bm = bmesh.new(); n = 72; outer = []; inner = []
    for i in range(n):
        a = 2 * math.pi * i / n; e = edge(a); c = Vector((0, 0, H_ / 2))
        band = 1.08 + .14 * (.5 + .5 * noise.noise(Vector((math.cos(a) * 3.1, math.sin(a) * 3.1, 4.2))))
        o = c + (e - c) * band; o.y = -.05 - rnd.uniform(0, .02)
        k = c + (e - c) * (1 - rnd.uniform(.0, .09)); k.y = -.1 - rnd.uniform(0, .04)
        outer.append(bm.verts.new(o)); inner.append(bm.verts.new(k))
    for i in range(n):
        bm.faces.new((outer[i], outer[(i + 1) % n], inner[(i + 1) % n], inner[i]))
    parts.append(obj_from(bm, 'rim', face))
    # inside: courses of raw brick cores, broken unevenly, with mortar sunk between them
    pools = [bmesh.new() for _ in cores]
    bm2 = bmesh.new()
    def inside(x, z):
        nx, nz = x / (W_ * .42), (z - H_ / 2) / (H_ * .4)
        a = math.atan2(nz, nx); e = edge(a)
        en = math.hypot(e.x / (W_ * .42), (e.z - H_ / 2) / (H_ * .4))
        return math.hypot(nx, nz) < en * .9
    row = 0; z = .3
    while z < H_ - .2:
        x = -W_ / 2 + (0.5 if row % 2 else 0)
        while x < W_ / 2:
            bw = 1.0 - .04; bh = .33 - .05
            cx, cz = x + .5, z + .165
            if inside(cx, cz) and rnd.random() > .1:     # a few gone altogether, the mortar behind showing
                bm = rnd.choices(pools, weights=(5, 3, 2, 1))[0]
                d = -.02 - rnd.uniform(0, .05)
                l0 = -bw / 2 + (rnd.uniform(0, .35) if rnd.random() < .25 else 0)   # some broken short
                l1 = bw / 2 - (rnd.uniform(0, .35) if rnd.random() < .25 else 0)
                tilt = rnd.uniform(-.015, .015)
                v = [bm.verts.new((cx + sx + rnd.uniform(-.04, .04), d + tilt * sx + rnd.uniform(-.01, .01), cz + sz * bh / 2 + rnd.uniform(-.03, .03)))
                     for sx, sz in ((l0, -1), (l1, -1), (l1, 1), (l0, 1))]
                bm.faces.new(v)
            x += 1.0
        z += .33; row += 1
    for i, (b_, m_) in enumerate(zip(pools, cores)):
        parts.append(obj_from(b_, f'cores{i}', m_))
    # the mortar bed behind the cores, filling the break
    n2 = 48; c0 = bm2.verts.new((0, -.012, H_ / 2)); ring = []
    for i in range(n2):
        e = edge(2 * math.pi * i / n2); e.y = -.012; ring.append(bm2.verts.new(e))
    for i in range(n2):
        bm2.faces.new((c0, ring[(i + 1) % n2], ring[i]))
    parts.append(obj_from(bm2, 'bed', mortar))
    return join(parts, 'spall')


def ivy(name, w, h, strands, seed):
    """Ivy hanging down a wall from the top edge (wall at y = 0, leaves toward -Y, base at z = 0):
    strands wander down and branch, the cells near them fill with a lumpy leaf mass, three-lobed leaves
    stand off its edges and over it, woody stems show at the top."""
    rnd = random.Random(seed)
    dark = mat(f'{name}_dark', (.018, .045, .016), rough=.45, grime=.7)
    mid = mat(f'{name}_mid', (.045, .1, .03), rough=.4, grime=.45)
    pale = mat(f'{name}_pale', (.09, .15, .045), rough=.45, grime=.35)
    yel = mat(f'{name}_yellow', (.16, .12, .03), rough=.5, grime=.4)
    rust = mat(f'{name}_rust', (.14, .05, .015), rough=.6, grime=.4)
    wood = mat(f'{name}_stem', (.08, .05, .03), rough=.9, grime=.6, grain=60)
    cell = .25
    seen = []
    todo = [((rnd.uniform(-w / 2 + .5, w / 2 - .5), h - .1), rnd.gauss(0, .3), b) for b in strands]
    while todo:
        (x, z), a, budget = todo.pop()
        while budget > 0:
            seen.append((x, z, budget))
            a = max(-1.2, min(1.2, a * .85 + rnd.gauss(0, .22)))   # hangs: the angle eases to straight down
            nx = x + .35 * math.sin(a)
            if not (-w / 2 + .3 < nx < w / 2 - .3):
                a = -a; nx = x + .35 * math.sin(a)
            x = nx; z -= .35 * math.cos(a); budget -= .35
            if z < .2:
                break
            if rnd.random() < .09:
                todo.append(((x, z), a + rnd.choice((-1, 1)) * rnd.uniform(.4, .8), budget * .6))
    nx_, nz_ = int(w / cell) + 1, int(h / cell) + 1
    cov = set()
    for (sx, sz, b) in seen:
        rr = .35 + .5 * min(1., b / 6)        # thick near the top where the stems are old
        for i in range(int((sx - rr + w / 2) / cell) - 1, int((sx + rr + w / 2) / cell) + 2):
            for k in range(int((sz - rr) / cell) - 1, int((sz + rr) / cell) + 2):
                cx, cz = -w / 2 + (i + .5) * cell, (k + .5) * cell
                if 0 <= i < nx_ and 0 <= k < nz_ and (cx - sx) ** 2 + (cz - sz) ** 2 < rr * rr:
                    cov.add((i, k))
    bm = bmesh.new(); verts = {}
    def vert(i, k):
        if (i, k) not in verts:
            full = all(c in cov for c in ((i - 1, k - 1), (i, k - 1), (i - 1, k), (i, k)))
            x, z = -w / 2 + i * cell, k * cell
            sw = .5 + .3 * noise.noise(Vector((x * .9, z * .9, seed))) + .2 * math.sin(x * 1.7 + z)
            verts[(i, k)] = bm.verts.new((x, -(.08 + .22 * sw + rnd.uniform(0, .04)) if full else -.04, z))
        return verts[(i, k)]
    for (i, k) in cov:
        bm.faces.new([vert(i, k), vert(i + 1, k), vert(i + 1, k + 1), vert(i, k + 1)])
    parts = [obj_from(bm, f'{name}_mass', dark)]
    pools = {m: bmesh.new() for m in (mid, pale, yel, rust)}
    def leaf(x, z, out, size, ang, tilt):
        roll = rnd.random()
        m = mid if roll < .55 else pale if roll < .85 else yel if roll < .95 else rust
        b = pools[m]
        up = Vector((math.sin(ang), 0, -math.cos(ang)))          # hanging leaves point down
        side = Vector((math.cos(ang), 0, math.sin(ang)))
        nrm = Vector((0, -1, 0))
        up = (up * math.cos(tilt) + nrm * math.sin(tilt)).normalized()
        c = Vector((x, -out, z)) - up * size * .3
        for lobe, length, spread in ((0., 1., .34), (1.05, .7, .3), (-1.05, .7, .3)):
            d = up * math.cos(lobe) + side * math.sin(lobe)
            q = d.cross(nrm).normalized()
            pts = [c - q * size * spread, c + d * size * length, c + q * size * spread]
            if (pts[1] - pts[0]).cross(pts[2] - pts[1]).y > 0:
                pts.reverse()
            b.faces.new([b.verts.new(v) for v in pts])
    for (i, k) in sorted(cov):
        cx, cz = -w / 2 + (i + .5) * cell, (k + .5) * cell
        edge = [d for d in ((1, 0), (-1, 0), (0, 1), (0, -1)) if (i + d[0], k + d[1]) not in cov]
        for d in edge[:2]:   # leaves standing off the edges break up the grid's outline
            leaf(cx + d[0] * .3 + rnd.uniform(-.12, .12), cz + d[1] * .3 + rnd.uniform(-.12, .12), .08 + rnd.uniform(0, .15),
                 rnd.uniform(.32, .5), rnd.uniform(-.6, .6) + d[0] * .6, rnd.uniform(.1, .6))
        if rnd.random() < (.6 if not edge else .35):   # and a shingle of leaves over the mass
            leaf(cx + rnd.uniform(-.15, .15), cz + rnd.uniform(-.15, .15), .25 + rnd.uniform(0, .15), rnd.uniform(.3, .48),
                 rnd.uniform(-.7, .7), rnd.uniform(.3, .9))
    for m, b in pools.items():
        parts.append(obj_from(b, f'{name}_leaves_{m.name}', m))
    for (sx, sz, b_) in seen[::6]:   # the old woody stems show only where the leaf mass is thin, along the top
        if b_ > 6 and rnd.random() < .5:
            parts.append(cyl(.035, .5, (sx, -.05, sz), rot=(0, rnd.uniform(-.4, .4), 0), name='stem', material=wood, verts=5))
    return join(parts, name)


def emblem():
    """The floor roundel (Builders/LobbyBuilder's rosette, 30 across) as the game icon shows it (icon
    B, passed 11-18): the same rings, portal, sleepers and rails, with the icon's worn surfaces: brass
    polished unevenly with dark tarnish where boots never reach, slate mottled, sleepers in grain.
    -Y here is toward the train."""
    def lin3(r, g, b):
        return tuple((c / 255) ** 2.2 for c in (r, g, b))

    def worn(name, rgb, rough, amount, grain=False, tarnish=False):
        m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; n = nt.nodes; L = nt.links
        b = n['Principled BSDF']; b.inputs['Roughness'].default_value = rough
        tex = n.new('ShaderNodeTexNoise'); tex.inputs['Scale'].default_value = .9 if grain else 2.4; tex.inputs['Detail'].default_value = 9
        if grain:
            mp = n.new('ShaderNodeMapping'); mp.inputs['Scale'].default_value = (14, 1, 1)
            tc = n.new('ShaderNodeTexCoord'); L.new(tc.outputs['Object'], mp.inputs['Vector']); L.new(mp.outputs['Vector'], tex.inputs['Vector'])
        ramp = n.new('ShaderNodeValToRGB')
        base = lin3(*rgb)
        ramp.color_ramp.elements[0].color = (*[c * (1 - amount) for c in base], 1)
        ramp.color_ramp.elements[1].color = (*[min(1, c * (1 + amount * .6)) for c in base], 1)
        L.new(tex.outputs['Fac'], ramp.inputs['Fac']); col = ramp.outputs['Color']
        if tarnish:
            t2 = n.new('ShaderNodeTexNoise'); t2.inputs['Scale'].default_value = 3.5; t2.inputs['Detail'].default_value = 6
            tr = n.new('ShaderNodeValToRGB'); tr.color_ramp.elements[0].position = .5; tr.color_ramp.elements[1].position = .68
            mix = n.new('ShaderNodeMix'); mix.data_type = 'RGBA'; mix.inputs[7].default_value = (*lin3(70, 58, 36), 1)
            L.new(t2.outputs['Fac'], tr.inputs['Fac']); L.new(tr.outputs['Color'], mix.inputs['Factor']); L.new(col, mix.inputs[6]); col = mix.outputs[2]
        ao = n.new('ShaderNodeAmbientOcclusion'); ao.inputs['Distance'].default_value = .25
        dirt = n.new('ShaderNodeMix'); dirt.data_type = 'RGBA'; dirt.inputs[7].default_value = (.02, .018, .015, 1)
        inv = n.new('ShaderNodeMath'); inv.operation = 'SUBTRACT'; inv.inputs[0].default_value = 1; L.new(ao.outputs['AO'], inv.inputs[1])
        gm = n.new('ShaderNodeMath'); gm.operation = 'MULTIPLY'; gm.inputs[1].default_value = .7; L.new(inv.outputs[0], gm.inputs[0])
        L.new(gm.outputs[0], dirt.inputs['Factor']); L.new(col, dirt.inputs[6]); L.new(dirt.outputs[2], b.inputs['Base Color'])
        return m

    SLATE = worn('em_slate', (38, 40, 44), .75, .6)
    BRASS = worn('em_brass', (172, 138, 80), .42, .45, tarnish=True)
    VOID = worn('em_bore', (8, 8, 10), .9, .2)
    WOOD = worn('em_sleeper', (110, 80, 54), .7, .4, grain=True)
    parts = []

    def disc(d, h, z, m, x=0., y=0., seg=96):
        bpy.ops.mesh.primitive_cylinder_add(vertices=seg, radius=d / 2, depth=h, location=(x, y, z + h / 2))
        o = bpy.context.object; o.data.materials.append(m)
        bev = o.modifiers.new('b', 'BEVEL'); bev.width = min(.03, h * .3); bev.segments = 2
        bpy.ops.object.modifier_apply(modifier='b'); parts.append(o); return o

    def slab(size, loc, m, rot=0.):
        o = box(size, loc, rot=(0, 0, rot), bevel=.03, name='slab', material=m); parts.append(o); return o

    # the rings at LobbyBuilder's heights (each layer's top 0.04 above the last)
    disc(30, .04, 0, SLATE); disc(26, .08, 0, BRASS); disc(24.6, .12, 0, SLATE)
    disc(24.1, .125, 0, BRASS, seg=128); disc(23.8, .13, 0, SLATE, seg=128)   # a fine bead inside the band
    GROOVE = worn('em_joint', (14, 14, 16), .9, .2)
    for k in range(16):   # the outer slate band laid as 16 cut stones
        a = 2 * math.pi * k / 16
        slab((2.0, .07, .01), (math.cos(a) * 14.0, math.sin(a) * 14.0, .045), GROOVE, rot=a)
    BORE = -4.6     # toward the train
    # the track runs under the portal's ring and into the dark: sleepers and rails sit below its top
    RF, RN, VN, VF = 1.4, 5.8, -10.6, 2.4
    for k in range(6):
        t = 1 - (1 - k / 6) ** 1.6
        v = VN + .6 + t * (VF - VN - 1.4)
        half = RN + (RF - RN) * (v - VN) / (VF - VN)
        slab((2 * half + 1.4 - k * .2, .9 - k * .09, .06), (0, -v, .135), WOOD)
    for side in (-1, 1):
        x0, y0, x1, y1 = side * RN, -VN, side * RF, -VF
        L_ = math.hypot(x1 - x0, y1 - y0); ang = math.atan2(y1 - y0, x1 - x0)
        nx_, ny_ = -math.sin(ang) * side, math.cos(ang) * side
        slab((L_, .46, .05), ((x0 + x1) / 2, (y0 + y1) / 2, .17), BRASS, rot=ang)              # the head
        slab((L_, .16, .04), ((x0 + x1) / 2 + nx_ * .3, (y0 + y1) / 2 + ny_ * .3, .15), VOID, rot=ang)   # its shadow
    disc(9.4, .16, .06, BRASS, y=BORE); disc(8.4, .2, .06, VOID, y=BORE)
    return join(parts, 'emblem')


report = {}
BUILDS = (churn, trunk, hatbox, barrow, sack, puddle, coat, spall,
          lambda: ivy('ivy_hang', 7.2, 12.0, (14, 12, 9, 7, 5), 41),
          lambda: ivy('ivy_trail', 3.0, 9.0, (10, 6), 53), emblem)
NAMES = ('churn', 'trunk', 'hatbox', 'barrow', 'sack', 'puddle', 'coat', 'spall', 'ivy_hang', 'ivy_trail', 'emblem')
for name, build in zip(NAMES, BUILDS):
    if ONLY and name not in ONLY:
        continue
    clear()
    ob = build()
    report[ob.name] = bake_export(ob)
    if RENDER:
        shot(ob, OUT / f'review_{ob.name}.png')
print('HALLWEAR', report)
