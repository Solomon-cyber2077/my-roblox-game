"""
Painted maps for the sinkhole edge's full pieces (EdgeLipA-C), baked in Blender from procedural
surfaces: build_kit.py calls bake(ob, out_dir) when run with --bake=<dir>.

Each face carries a zone (the "zone" face attribute build_kit writes): 0 paving, 1 turf, 2 torn soil
facing the train, 3 torn soil going down into the hole, 4 broken stone, 5 root. Each zone gets its
own surface, all in object space (studs), so the pattern runs on across faces:

  paving  granite setts in courses, each stone its own shade and tilt, rounded shoulders, earth
          and grit in the joints, the odd stone gone
  turf    clumped grass with dry and bare patches
  soil    crumbly clods, embedded pebbles, fine root threads, wet streaks running down, darker and
          wetter lower in the face
  stone   a fine grain with pits; the colours from the piece (worn top, fresh breaks, earthy
          underside)
  root    bark with fine ridges

The piece is unwrapped (the train-facing zones get more of the map than the face going down), then
three maps are baked, 1024 square: <name>_color.png (sRGB), <name>_normal.png (tangent space, +Y up,
as Roblox reads it) and <name>_rough.png. The piece's vertex colours then go white and it keeps one
material, so the SurfaceAppearance alone colours it (the Lite versions keep their vertex colours).
"""

import math
import os

import bmesh
import bpy
from bpy_extras.bmesh_utils import bmesh_linked_uv_islands

SIZE = 1024
UV_SCALE = {0: 1.0, 1: 1.0, 2: 1.4, 3: 0.5, 4: 1.0, 5: 0.6, 6: 0.15}  # map share by zone, before packing


class Graph:
    def __init__(self, mat):
        self.nt = mat.node_tree
        self.nt.nodes.clear()
        self.out = self.nt.nodes.new("ShaderNodeOutputMaterial")
        self.bsdf = self.nt.nodes.new("ShaderNodeBsdfPrincipled")
        self.link(self.bsdf.outputs["BSDF"], self.out.inputs["Surface"])
        coord = self.nt.nodes.new("ShaderNodeTexCoord")
        self.o = coord.outputs["Object"]
        vc = self.nt.nodes.new("ShaderNodeVertexColor")
        vc.layer_name = "Col"
        self.vcol = vc.outputs["Color"]

    def link(self, a, b):
        self.nt.links.new(a, b)

    def _in(self, sock, v):
        if isinstance(v, (int, float)):
            sock.default_value = v
        elif isinstance(v, tuple):
            sock.default_value = v if len(sock.default_value) == len(v) else (*v, 1.0)
        else:
            self.link(v, sock)

    def m(self, op, a, b=0.0, c=0.0):
        n = self.nt.nodes.new("ShaderNodeMath")
        n.operation = op
        for i, v in enumerate((a, b, c)):
            self._in(n.inputs[i], v)
        return n.outputs[0]

    def v(self, op, a, b=(0.0, 0.0, 0.0)):
        n = self.nt.nodes.new("ShaderNodeVectorMath")
        n.operation = op
        self._in(n.inputs[0], a)
        self._in(n.inputs[1], b)
        return n.outputs[1] if op in ("DOT_PRODUCT", "LENGTH", "DISTANCE") else n.outputs[0]

    def sep(self, vec):
        n = self.nt.nodes.new("ShaderNodeSeparateXYZ")
        self._in(n.inputs[0], vec)
        return n.outputs[0], n.outputs[1], n.outputs[2]

    def comb(self, x, y, z):
        n = self.nt.nodes.new("ShaderNodeCombineXYZ")
        for i, v in enumerate((x, y, z)):
            self._in(n.inputs[i], v)
        return n.outputs[0]

    def noise(self, vec, scale, detail=4.0, rough=0.55, col=False):
        n = self.nt.nodes.new("ShaderNodeTexNoise")
        self._in(n.inputs["Vector"], vec)
        n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = detail
        n.inputs["Roughness"].default_value = rough
        return n.outputs["Color" if col else "Fac"]

    def voronoi(self, vec, scale, feature="F1", rand=1.0):
        n = self.nt.nodes.new("ShaderNodeTexVoronoi")
        n.feature = feature
        self._in(n.inputs["Vector"], vec)
        n.inputs["Scale"].default_value = scale
        n.inputs["Randomness"].default_value = rand
        return n.outputs["Distance"], n.outputs["Color"]

    def white(self, vec):
        n = self.nt.nodes.new("ShaderNodeTexWhiteNoise")
        n.noise_dimensions = "3D"
        self._in(n.inputs["Vector"], vec)
        return n.outputs["Value"], n.outputs["Color"]

    def smooth(self, x, lo, hi, a=0.0, b=1.0):
        n = self.nt.nodes.new("ShaderNodeMapRange")
        n.interpolation_type = "SMOOTHSTEP"
        n.clamp = True
        for name, v in (("Value", x), ("From Min", lo), ("From Max", hi), ("To Min", a), ("To Max", b)):
            self._in(n.inputs[name], v)
        return n.outputs["Result"]

    def mix(self, fac, a, b):
        n = self.nt.nodes.new("ShaderNodeMix")
        n.data_type = "RGBA"
        self._in(n.inputs[0], fac)
        self._in(n.inputs[6], a)
        self._in(n.inputs[7], b)
        return n.outputs[2]

    def mul(self, col, k):
        n = self.nt.nodes.new("ShaderNodeMix")
        n.data_type = "RGBA"
        n.blend_type = "MULTIPLY"
        n.inputs[0].default_value = 1.0
        self._in(n.inputs[6], col)
        if isinstance(k, (int, float)):
            n.inputs[7].default_value = (k, k, k, 1.0)
        elif isinstance(k, tuple):
            n.inputs[7].default_value = (*k, 1.0)
        else:
            self._in(n.inputs[7], self.comb(k, k, k))
        return n.outputs[2]

    def finish(self, colour, height, rough):
        self.link(colour, self.bsdf.inputs["Base Color"])
        self._in(self.bsdf.inputs["Roughness"], rough)
        bump = self.nt.nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = 1.0
        bump.inputs["Distance"].default_value = 1.0
        self.link(height, bump.inputs["Height"])
        self.link(bump.outputs["Normal"], self.bsdf.inputs["Normal"])
        self.bsdf.inputs["Specular IOR Level"].default_value = 0.35


def lin(c):
    return tuple(((x / 255 + 0.055) / 1.055) ** 2.4 for x in c)


def warp(g, amount, scale):
    n = g.noise(g.o, scale, 2.0, 0.5, col=True)
    offset = g.v("MULTIPLY", g.v("SUBTRACT", n, (0.5, 0.5, 0.5)), (amount, amount, amount))
    return g.v("ADD", g.o, offset)


def setts(mat):
    g = Graph(mat)
    W, H = 0.46, 0.38  # a sett's length along the edge and the course's depth, in studs
    p = warp(g, 0.14, 1.6)
    x, y, _ = g.sep(p)
    ry = g.m("DIVIDE", y, H)
    r = g.m("FLOOR", ry)
    fy = g.m("SUBTRACT", ry, r)
    row_rand, _ = g.white(g.comb(r, 7.3, 0))
    xo = g.m("ADD", g.m("ADD", g.m("DIVIDE", x, W), g.m("MULTIPLY", g.m("MODULO", g.m("ABSOLUTE", r), 2), 0.5)), g.m("MULTIPLY", row_rand, 0.3))
    c = g.m("FLOOR", xo)
    fx = g.m("SUBTRACT", xo, c)
    v, rc = g.white(g.comb(c, r, 0))
    r1, r2, r3 = g.sep(rc)
    dx = g.m("MULTIPLY", g.m("MINIMUM", fx, g.m("SUBTRACT", 1, fx)), W)
    dy = g.m("MULTIPLY", g.m("MINIMUM", fy, g.m("SUBTRACT", 1, fy)), H)
    d = g.m("MINIMUM", dx, dy)
    joint = g.m("ADD", 0.035, g.m("MULTIPLY", r1, 0.05))
    shoulder = g.smooth(g.m("SUBTRACT", g.m("ADD", d, g.m("MULTIPLY", g.noise(g.o, 11, 3), 0.05)), joint), 0.0, 0.14)
    # each sett domed, worn round: highest in its middle
    ex = g.m("SUBTRACT", fx, 0.5)
    ey = g.m("SUBTRACT", fy, 0.5)
    dome = g.m("MAXIMUM", g.m("SUBTRACT", 1, g.m("MULTIPLY", g.m("ADD", g.m("MULTIPLY", ex, ex), g.m("MULTIPLY", ey, ey)), 3.2)), 0)
    sunk = g.m("MULTIPLY", g.m("GREATER_THAN", r3, 0.8), -0.03)  # the odd one trodden down
    present = g.m("LESS_THAN", v, 0.9)  # about one stone in ten gone
    stone = g.m("MULTIPLY", shoulder, present)
    tilt = g.m("ADD", g.m("MULTIPLY", g.m("SUBTRACT", fx, 0.5), g.m("MULTIPLY", g.m("SUBTRACT", r2, 0.5), 0.16)),
               g.m("MULTIPLY", g.m("SUBTRACT", fy, 0.5), g.m("MULTIPLY", g.m("SUBTRACT", r3, 0.5), 0.12)))
    grain = g.noise(g.o, 26, 8, 0.6)
    grit = g.noise(g.o, 60, 3, 0.7)
    top = g.m("ADD", g.m("ADD", 0.05, tilt), g.m("ADD", g.m("MULTIPLY", dome, 0.035), sunk))
    height = g.m("ADD", g.m("MULTIPLY", stone, top), g.m("ADD", g.m("MULTIPLY", grain, 0.012), g.m("MULTIPLY", grit, 0.01)))
    base = g.mix(0.5, lin((80, 78, 74)), g.vcol)
    shade = g.m("MULTIPLY", g.m("ADD", 0.6, g.m("MULTIPLY", r1, 0.55)), g.m("ADD", 0.72, g.m("MULTIPLY", grain, 0.5)))
    rock = g.mul(g.mix(g.m("MULTIPLY", r2, 0.5), base, lin((92, 80, 66))), shade)
    grime = g.smooth(g.noise(g.o, 3.5, 4), 0.45, 0.7, 0.0, 0.6)  # earth trodden over the stones
    rock = g.mix(grime, rock, lin((52, 44, 36)))
    earth = g.mul(lin((40, 33, 27)), g.m("ADD", 0.6, g.m("MULTIPLY", grit, 0.8)))
    colour = g.mix(stone, earth, g.mul(rock, g.smooth(shoulder, 0.0, 0.6, 0.55, 1.0)))
    rough = g.m("ADD", g.m("MULTIPLY", stone, g.m("SUBTRACT", g.m("MULTIPLY", grain, 0.14), 0.1)), 0.95)
    g.finish(colour, height, rough)


def turf(mat):
    g = Graph(mat)
    clump = g.noise(g.o, 1.4, 3)
    fine = g.noise(g.o, 18, 8, 0.65)
    blades, _ = g.voronoi(g.v("MULTIPLY", g.o, (1, 1, 3)), 34)
    bare = g.smooth(clump, 0.66, 0.74, 0.0, 0.8)
    tuft = g.noise(g.o, 7, 4)
    green = g.mix(0.65, g.vcol, lin((78, 82, 54)))  # the piece's own patches, softened
    grass = g.mix(g.smooth(g.noise(g.o, 3.1, 2), 0.42, 0.62, 0.0, 0.6), green, lin((92, 86, 60)))
    grass = g.mul(grass, g.m("MULTIPLY", g.m("ADD", 0.7, g.m("MULTIPLY", fine, 0.5)), g.m("ADD", 0.8, g.m("MULTIPLY", tuft, 0.35))))
    soil = g.mul(lin((60, 50, 40)), g.m("ADD", 0.7, g.m("MULTIPLY", fine, 0.5)))
    colour = g.mix(bare, grass, soil)
    height = g.m("ADD", g.m("MULTIPLY", g.m("SUBTRACT", 1, blades), g.m("MULTIPLY", g.m("SUBTRACT", 1, bare), 0.035)), g.m("MULTIPLY", fine, 0.03))
    g.finish(colour, height, g.m("ADD", 0.86, g.m("MULTIPLY", bare, 0.08)))


def soil(mat):
    g = Graph(mat)
    p = warp(g, 0.25, 1.3)
    clods, _ = g.voronoi(p, 2.4, "SMOOTH_F1")
    fine = g.noise(g.o, 24, 8, 0.6)
    # stones in the soil: few, of all sizes, irregular, earthy (not dots)
    peb_d, peb_c = g.voronoi(warp(g, 0.18, 6.0), 4.2)
    pr, pg, pb = g.sep(peb_c)
    is_peb = g.m("LESS_THAN", pr, 0.24)
    size = g.m("ADD", 0.12, g.m("MULTIPLY", pb, 0.3))
    peb = g.m("MULTIPLY", is_peb, g.smooth(peb_d, size, g.m("MULTIPLY", size, 0.45)))
    chunks, _ = g.voronoi(p, 0.9, "SMOOTH_F1")  # bigger lumps, a stud or so across
    _, _, z = g.sep(g.o)
    streak = g.noise(g.v("MULTIPLY", g.o, (5, 5, 0.5)), 1.0, 3)
    threads = g.smooth(g.m("ABSOLUTE", g.m("SUBTRACT", g.noise(g.v("MULTIPLY", g.o, (0.7, 9, 9)), 1.0, 2), 0.5)), 0.012, 0.0)
    lumps = g.m("ADD", g.m("MULTIPLY", g.m("SUBTRACT", 1, clods), 0.12), g.m("MULTIPLY", g.m("SUBTRACT", 1, chunks), 0.16))
    height = g.m("ADD", lumps, g.m("ADD", g.m("MULTIPLY", fine, 0.025), g.m("MULTIPLY", peb, 0.05)))
    # shadow kept in the cracks between clods, so the face still reads with a light straight on it
    cavity = g.m("MULTIPLY", g.smooth(clods, 0.7, 0.25, 0.22, 1.0), g.smooth(chunks, 0.85, 0.35, 0.45, 1.0))
    mottle = g.m("MULTIPLY", g.m("ADD", 0.7, g.m("MULTIPLY", fine, 0.6)), g.m("ADD", 0.72, g.m("MULTIPLY", streak, 0.5)))
    band = g.mul(g.mix(g.smooth(g.noise(p, 1.6, 2), 0.35, 0.65), g.vcol, g.mul(g.vcol, 0.8)), 0.72)
    earth = g.mul(g.mul(band, mottle), cavity)
    stones = g.mul(lin((78, 74, 68)), g.m("MULTIPLY", g.m("ADD", 0.6, g.m("MULTIPLY", pg, 0.5)), g.m("ADD", 0.75, g.m("MULTIPLY", fine, 0.4))))
    colour = g.mix(g.m("MULTIPLY", threads, 0.6), g.mix(peb, earth, stones), lin((70, 52, 36)))
    wet = g.smooth(z, -5.0, 0.8, 0.4, 0.72)  # wet all through, wetter lower down the face
    seep = g.smooth(streak, 0.55, 0.75)  # water seeping down in streaks: darker, glossier
    earth = g.mul(earth, g.m("SUBTRACT", 1, g.m("MULTIPLY", seep, 0.5)))
    rough = g.m("SUBTRACT", g.m("SUBTRACT", wet, g.m("MULTIPLY", seep, 0.18)), g.m("MULTIPLY", peb, 0.1))
    g.finish(colour, height, rough)
    g.bsdf.inputs["Specular IOR Level"].default_value = 0.5  # wet earth catches the light


def stone(mat):
    g = Graph(mat)
    grain = g.noise(g.o, 32, 10, 0.62)
    pits, _ = g.voronoi(g.o, 11)
    blotch = g.noise(g.o, 2.5, 3)
    height = g.m("ADD", g.m("MULTIPLY", grain, 0.02), g.m("MULTIPLY", g.smooth(pits, 0.08, 0.0), -0.015))
    colour = g.mul(g.vcol, g.m("MULTIPLY", g.m("ADD", 0.72, g.m("MULTIPLY", grain, 0.45)), g.m("ADD", 0.82, g.m("MULTIPLY", blotch, 0.3))))
    # earth smeared on from the ground it came out of
    dirt = g.smooth(g.noise(g.o, 4.5, 4), 0.32, 0.55, 0.15, 0.85)
    colour = g.mix(dirt, colour, g.mul(lin((46, 38, 30)), g.m("ADD", 0.7, g.m("MULTIPLY", grain, 0.5))))
    colour = g.mul(colour, 0.5)  # dark, damp stone: it sits right under the lamps and lanterns
    g.finish(colour, height, g.m("ADD", 0.68, g.m("MULTIPLY", grain, 0.2)))


def root(mat):
    g = Graph(mat)
    ridges = g.noise(g.v("MULTIPLY", g.o, (10, 10, 10)), 1.0, 6, 0.7)
    colour = g.mul(g.vcol, g.m("ADD", 0.6, g.m("MULTIPLY", ridges, 0.7)))
    g.finish(colour, g.m("MULTIPLY", ridges, 0.03), 0.8)


SURFACES = (setts, turf, soil, soil, stone, root, soil)


def unwrap(ob):
    bpy.context.view_layer.objects.active = ob
    for o in bpy.context.view_layer.objects:
        o.select_set(o == ob)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.0, area_weight=0.0, scale_to_bounds=False)
    bm = bmesh.from_edit_mesh(ob.data)
    uv = bm.loops.layers.uv.active
    zone = bm.faces.layers.int.get("zone")
    for island in bmesh_linked_uv_islands(bm, uv):
        votes = {}
        for f in island:
            z = f[zone] if zone else 2
            votes[z] = votes.get(z, 0) + f.calc_area()
        k = UV_SCALE[max(votes, key=votes.get)]
        loops = [l for f in island for l in f.loops]
        cx = sum(l[uv].uv.x for l in loops) / len(loops)
        cy = sum(l[uv].uv.y for l in loops) / len(loops)
        for l in loops:
            l[uv].uv.x = cx + (l[uv].uv.x - cx) * k
            l[uv].uv.y = cy + (l[uv].uv.y - cy) * k
    bmesh.update_edit_mesh(ob.data)
    bpy.ops.uv.pack_islands(rotate=True, scale=True, margin=0.006)
    bm = bmesh.from_edit_mesh(ob.data)
    uv = bm.loops.layers.uv.active
    dens = {}
    for f in bm.faces:
        a3 = f.calc_area()
        co = [l[uv].uv for l in f.loops]
        a2 = abs(sum(co[i].x * co[i - 1].y - co[i - 1].x * co[i].y for i in range(len(co)))) / 2
        z = f[zone] if zone else 2
        d = dens.setdefault(z, [0.0, 0.0])
        d[0] += a2
        d[1] += a3
    print("TEXELS", ob.name, {z: round(SIZE * math.sqrt(a / max(b, 1e-6))) for z, (a, b) in dens.items()}, "px/stud")
    bpy.ops.object.mode_set(mode="OBJECT")


def bake(ob, out_dir):
    os.makedirs(out_dir, exist_ok=True)
    me = ob.data
    zone = me.attributes.get("zone")
    mats = []
    for i, build in enumerate(SURFACES):
        mat = bpy.data.materials.new(f"{ob.name}_{build.__name__}{i}")
        mat.use_nodes = True
        build(mat)
        mats.append(mat)
        me.materials.append(mat)
    for poly in me.polygons:
        poly.material_index = zone.data[poly.index].value if zone else 2
    unwrap(ob)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 8
    sc.render.bake.margin = 8
    sc.render.bake.use_selected_to_active = False
    for kind, suffix, colourspace in (("DIFFUSE", "color", "sRGB"), ("NORMAL", "normal", "Non-Color"), ("ROUGHNESS", "rough", "Non-Color")):
        img = bpy.data.images.new(f"{ob.name}_{suffix}", SIZE, SIZE, alpha=False, float_buffer=False)
        img.colorspace_settings.name = colourspace
        for mat in mats:
            node = mat.node_tree.nodes.get("BakeTarget") or mat.node_tree.nodes.new("ShaderNodeTexImage")
            node.name = "BakeTarget"
            node.image = img
            mat.node_tree.nodes.active = node
        kw = {"type": kind, "margin": 8}
        if kind == "DIFFUSE":
            kw["pass_filter"] = {"COLOR"}
        if kind == "NORMAL":
            kw.update(normal_space="TANGENT", normal_r="POS_X", normal_g="POS_Y", normal_b="POS_Z")
        bpy.ops.object.bake(**kw)
        img.filepath_raw = os.path.join(out_dir, f"{ob.name}_{suffix}.png")
        img.file_format = "PNG"
        img.save()
    # the maps carry the colour now: plain white vertex colours, one material (one MeshPart)
    col = me.color_attributes.get("Col")
    if col:
        for d in col.data:
            d.color = (1.0, 1.0, 1.0, 1.0)
    me.materials.clear()
    me.materials.append(bpy.data.materials.new(ob.name))
    for poly in me.polygons:
        poly.material_index = 0
