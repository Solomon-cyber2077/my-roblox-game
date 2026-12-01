"""Paints the village kit's one colour atlas (1024 x 1024), the texture every village piece shares.

    python3 tools/stationkit/village_atlas.py <out.png>

One image for every piece keeps the stop to a single texture upload and a single texture in memory. Each
material has its own region (REGIONS, in pixels from the top left; village_kit.py maps its faces into them at
40 px a stud). Everything is drawn unit by unit, brick by brick and slate by slate, with crisp edges and its
own colour, chips and stains, not blurred noise: the references (Tyneham, Hethersett, Pilsley) read as
individual bricks and stones with mortar, soot under the eaves, green damp at the foot of the wall and white
lime leaching out of the joints. Seeded, so a rebuild is identical.
"""

import math
import os
import sys

import numpy as np
from PIL import Image

SIZE = 1024
PX = 40  # pixels a stud
REGIONS = {
    "brick": (0, 0, 512, 256),
    "stone": (512, 0, 512, 256),
    "slate": (0, 256, 512, 256),
    "paint": (512, 256, 256, 256),
    "plank": (768, 256, 256, 256),
    "iron": (0, 512, 256, 128),
    "pot": (256, 512, 256, 128),
    "leaf": (512, 512, 256, 256),
    "grass": (768, 512, 256, 256),
    "dark": (0, 640, 256, 128),
    "render": (256, 640, 256, 128),
    "ivy": (0, 768, 512, 256),
    "ivyleaf": (512, 768, 256, 256),
    "glass": (768, 768, 256, 128),
    "cream": (768, 896, 256, 128),
}

rng = np.random.default_rng(1913)
img = np.zeros((SIZE, SIZE, 3), np.float32)


def srgb(*c):
    return np.array(c, np.float32) / 255.0


def value_noise(h, w, cell, seed):
    """Smooth value noise (bilinear between a coarse random grid), for broad stains only."""
    r = np.random.default_rng(seed)
    gh, gw = h // cell + 2, w // cell + 2
    g = r.random((gh, gw)).astype(np.float32)
    y = np.arange(h) / cell
    x = np.arange(w) / cell
    y0 = np.floor(y).astype(int)
    x0 = np.floor(x).astype(int)
    fy = (y - y0)[:, None]
    fx = (x - x0)[None, :]
    fy = fy * fy * (3 - 2 * fy)
    fx = fx * fx * (3 - 2 * fx)
    a = g[y0][:, x0]
    b = g[y0][:, x0 + 1]
    c = g[y0 + 1][:, x0]
    d = g[y0 + 1][:, x0 + 1]
    return a * (1 - fx) * (1 - fy) + b * fx * (1 - fy) + c * (1 - fx) * fy + d * fx * fy


def fbm(h, w, cell, seed, octaves=3):
    out = np.zeros((h, w), np.float32)
    amp, total = 1.0, 0.0
    for o in range(octaves):
        out += amp * value_noise(h, w, max(2, cell >> o), seed + o * 17)
        total += amp
        amp *= 0.5
    return out / total


def grain(h, w, k, seed):
    """Fine per-pixel grit (sand in mortar, tooling on stone), small amplitude."""
    return (np.random.default_rng(seed).random((h, w)).astype(np.float32) - 0.5) * k


def region(name):
    x, y, w, h = REGIONS[name]
    return img[y : y + h, x : x + w]


def mix(a, b, t):
    t = np.clip(t, 0, 1)[..., None] if np.ndim(t) else t
    return a * (1 - t) + b * t


# ----------------------------------------------------------------------------------------------- brick
def brick():
    r = region("brick")
    h, w, _ = r.shape
    mortar = srgb(150, 142, 128)
    bw, bh, joint = 30, 9, 2  # a stretcher 0.75 x 0.225 studs, a 10 mm joint
    out = np.empty_like(r)
    out[:] = mortar
    out += grain(h, w, 0.10, 1)[..., None]
    reds = [srgb(128, 58, 40), srgb(142, 70, 46), srgb(112, 50, 38), srgb(150, 84, 58), srgb(96, 44, 36), srgb(120, 66, 52)]
    rows = h // (bh + joint) + 1
    for row in range(rows):
        y0 = row * (bh + joint)
        # English garden-wall bond: three courses of stretchers, then one of headers
        header = row % 4 == 3
        unit = bw // 2 if header else bw
        off = (row * 13) % unit if not header else (row * 7) % unit
        x = -off
        while x < w:
            uw = unit - joint
            c = reds[rng.integers(len(reds))] * (0.86 + rng.random() * 0.24)
            if header and rng.random() < 0.35:
                c = c * 0.55 + srgb(40, 30, 34) * 0.45  # a burnt (vitrified) header, darker and purplish
            xs, xe = max(0, x), min(w, x + uw)
            ys, ye = y0, min(h, y0 + bh)
            if xe > xs and ye > ys:
                block = np.empty((ye - ys, xe - xs, 3), np.float32)
                block[:] = c
                block += grain(ye - ys, xe - xs, 0.06, int(rng.integers(1 << 30)))[..., None]
                # the arris catches a little light on top, the bottom edge sits in shade
                block[0, :] *= 1.10
                block[-1, :] *= 0.80
                if rng.random() < 0.08:  # a spalled face: lighter, rough, chipped corner
                    cy, cx = rng.integers(0, ye - ys), rng.integers(0, xe - xs)
                    yy, xx = np.mgrid[0 : ye - ys, 0 : xe - xs]
                    m = ((yy - cy) ** 2 + ((xx - cx) * 0.6) ** 2) < (3 + rng.random() * 5) ** 2
                    block[m] = block[m] * 1.25 + 0.03
                out[ys:ye, xs:xe] = block
            x += unit
    # weather: soot darkens toward the eaves, green damp at the foot, lime leaching from the joints
    yy = np.linspace(0, 1, h)[:, None]
    soot = fbm(h, w, 48, 5) * (1 - yy) ** 2
    out *= (1 - 0.35 * soot)[..., None]
    damp = np.clip((yy - 0.78) / 0.22, 0, 1) * (0.6 + 0.4 * fbm(h, w, 24, 6))
    out = mix(out, out * 0.55 + srgb(40, 52, 30) * 0.45, damp * 0.8)
    leach = (fbm(h, w, 20, 7) > 0.62) * np.clip((yy - 0.35) * 2, 0, 1)
    streak = np.clip(fbm(h, w, 6, 8) - 0.45, 0, 1) * leach * 1.5
    out = mix(out, srgb(196, 190, 176), streak * 0.5)
    r[:] = out


# ----------------------------------------------------------------------------------------------- stone
def stone():
    """Dressed limestone: coursed blocks for sills, lintels and quoins (Purbeck-like, the Tyneham rows)."""
    r = region("stone")
    h, w, _ = r.shape
    out = np.empty_like(r)
    out[:] = srgb(120, 112, 98)
    y = 0
    while y < h:
        ch = int(28 + rng.integers(0, 22))
        x = -int(rng.integers(0, 60))
        while x < w:
            cw = int(50 + rng.integers(0, 70))
            c = srgb(176, 164, 136) * (0.82 + rng.random() * 0.22)
            if rng.random() < 0.25:
                c = c * 0.9 + srgb(150, 140, 110) * 0.1
            xs, xe, ys, ye = max(0, x + 2), min(w, x + cw - 2), y + 2, min(h, y + ch - 2)
            if xe > xs and ye > ys:
                bh_, bw_ = ye - ys, xe - xs
                block = np.empty((bh_, bw_, 3), np.float32)
                block[:] = c
                # tooling: fine diagonal batting marks, then grit
                yy, xx = np.mgrid[0:bh_, 0:bw_]
                block *= (1 + 0.035 * np.sin((xx + yy) * 1.7))[..., None]
                block += grain(bh_, bw_, 0.07, int(rng.integers(1 << 30)))[..., None]
                # weathered arrises: the edges a little darker and rounder
                edge = np.minimum(np.minimum(yy, bh_ - 1 - yy), np.minimum(xx, bw_ - 1 - xx))
                block *= (0.78 + 0.22 * np.clip(edge / 3, 0, 1))[..., None]
                out[ys:ye, xs:xe] = block
            x += cw
        y += ch
    # lichen: small grey-green and orange spots, more of them low down
    for _ in range(260):
        cy, cx = rng.integers(0, h), rng.integers(0, w)
        if rng.random() > (cy / h) * 1.3:
            continue
        rad = 1 + rng.random() * 3.5
        col = srgb(150, 150, 120) if rng.random() < 0.7 else srgb(176, 130, 50)
        ys, ye = max(0, int(cy - rad)), min(h, int(cy + rad) + 1)
        xs, xe = max(0, int(cx - rad)), min(w, int(cx + rad) + 1)
        yy, xx = np.mgrid[ys:ye, xs:xe]
        m = (yy - cy) ** 2 + (xx - cx) ** 2 < rad**2
        out[ys:ye, xs:xe][m] = out[ys:ye, xs:xe][m] * 0.4 + col * 0.6
    yy = np.linspace(0, 1, h)[:, None]
    out *= (1 - 0.3 * fbm(h, w, 40, 11) * (1 - yy))[..., None]
    r[:] = out


# ----------------------------------------------------------------------------------------------- slate
def slate():
    r = region("slate")
    h, w, _ = r.shape
    out = np.empty_like(r)
    out[:] = srgb(30, 28, 30)  # the shadowed gap and felt between slates
    sw, sh = 26, 16  # a slate 0.65 wide, 0.4 of it showing per course
    rows = h // sh + 1
    for row in range(rows):
        y0 = row * sh
        off = (sw // 2) if row % 2 else 0
        x = -off
        while x < w:
            if rng.random() < 0.015:  # a slipped slate: batten and felt show, no slate
                xs, xe = max(0, x + 1), min(w, x + sw - 1)
                out[y0 : min(h, y0 + sh), xs:xe] = srgb(46, 38, 30)
                x += sw
                continue
            tone = rng.random()
            c = srgb(66, 64, 76) * (1 - tone) + srgb(82, 80, 84) * tone
            c = c * (0.82 + rng.random() * 0.3)
            if rng.random() < 0.1:
                c = c * 0.85 + srgb(70, 58, 70) * 0.15  # the odd purple Welsh slate in a grey roof
            jit = int(rng.integers(-1, 2))  # slates never sit quite in line
            xs, xe = max(0, x + 1 + jit), min(w, x + sw - 1 + jit)
            ys, ye = y0, min(h, y0 + sh - 1)
            if xe > xs and ye > ys:
                block = np.empty((ye - ys, xe - xs, 3), np.float32)
                block[:] = c
                block += grain(ye - ys, xe - xs, 0.05, int(rng.integers(1 << 30)))[..., None]
                block[-2:, :] *= 1.18  # the lit lower edge of each slate
                block[:2, :] *= 0.7  # the shadow cast by the course above
                if rng.random() < 0.05:  # a cracked corner
                    block[-5:, : 4 + int(rng.integers(0, 6))] = srgb(32, 30, 32)
                out[ys:ye, xs:xe] = block
            x += sw
    # moss and lichen gather toward the eaves (bottom of the region) and in drifts
    yy = np.linspace(0, 1, h)[:, None]
    moss = np.clip(fbm(h, w, 30, 21) * 1.6 - 0.75 + yy * 0.45, 0, 1)
    out = mix(out, srgb(58, 70, 36) * (0.8 + 0.4 * fbm(h, w, 5, 22))[..., None], moss * 0.7)
    for _ in range(120):
        cy, cx = rng.integers(0, h), rng.integers(0, w)
        rad = 1 + rng.random() * 2.5
        ys, ye = max(0, int(cy - rad)), min(h, int(cy + rad) + 1)
        xs, xe = max(0, int(cx - rad)), min(w, int(cx + rad) + 1)
        yy2, xx2 = np.mgrid[ys:ye, xs:xe]
        m = (yy2 - cy) ** 2 + (xx2 - cx) ** 2 < rad**2
        out[ys:ye, xs:xe][m] = out[ys:ye, xs:xe][m] * 0.45 + srgb(170, 120, 48) * 0.55
    r[:] = out


# ----------------------------------------------------------------------------------------------- wood
def planks(h, w, base, seed, gap=True):
    r = np.random.default_rng(seed)
    out = np.empty((h, w, 3), np.float32)
    pw = 28
    for i in range(0, w, pw):
        c = base * (0.8 + r.random() * 0.3)
        xx = np.arange(min(pw, w - i))
        yy = np.arange(h)[:, None]
        g = np.sin(yy * 0.08 + np.sin(yy * 0.013 + r.random() * 6) * 3 + xx * 0.9 + r.random() * 6)
        g += 0.5 * np.sin(xx * 2.3 + yy * 0.02)
        col = c * (1 + 0.07 * g)[..., None]
        out[:, i : i + pw] = col
        if gap:
            out[:, i : i + 1] *= 0.35
            out[:, min(w - 1, i + pw - 1) : i + pw] *= 0.6
    return out


def paint():
    """Dark green door and window paint, cracked and flaking to silver-grey wood, dirt in the cracks."""
    r = region("paint")
    h, w, _ = r.shape
    wood = planks(h, w, srgb(120, 112, 100), 31, gap=False)
    green = srgb(40, 62, 46) * (0.9 + 0.2 * fbm(h, w, 16, 32))[..., None]
    lost = np.clip((fbm(h, w, 10, 33, 4) - 0.56) * 6, 0, 1)
    cracks = (np.abs(np.sin(np.arange(w)[None, :] * 0.4 + fbm(h, w, 8, 34) * 9)) < 0.07) * (fbm(h, w, 12, 35) > 0.5)
    out = mix(green, wood, lost)
    out[cracks] *= 0.45
    out += grain(h, w, 0.04, 36)[..., None]
    r[:] = out


def plank():
    """Boarding-up timber: rough-sawn deal gone silver, rust bleeding from the nails."""
    r = region("plank")
    h, w, _ = r.shape
    out = planks(h, w, srgb(128, 120, 106), 41)
    out *= (0.85 + 0.25 * fbm(h, w, 20, 42))[..., None]
    for _ in range(40):
        cy, cx = rng.integers(0, h), rng.integers(0, w)
        ln = int(4 + rng.random() * 16)
        out[cy : min(h, cy + ln), cx : cx + 2] = out[cy : min(h, cy + ln), cx : cx + 2] * 0.6 + srgb(110, 60, 30) * 0.4
    r[:] = out


def iron():
    r = region("iron")
    h, w, _ = r.shape
    out = np.empty_like(r)
    out[:] = srgb(30, 30, 32)
    rust = np.clip((fbm(h, w, 12, 51, 4) - 0.5) * 4, 0, 1)
    out = mix(out, srgb(96, 52, 30) * (0.8 + 0.4 * fbm(h, w, 4, 52))[..., None], rust)
    yy = np.linspace(0, 1, h)[:, None]
    streak = np.clip(fbm(h, w, 3, 53) - 0.55, 0, 1) * 3 * yy
    out = mix(out, srgb(120, 66, 34), streak * 0.5)
    r[:] = out


def pot():
    r = region("pot")
    h, w, _ = r.shape
    base = srgb(166, 92, 58)
    out = base * (0.85 + 0.25 * fbm(h, w, 16, 61))[..., None]
    yy = np.linspace(0, 1, h)[:, None]
    soot = np.clip(1 - yy * 2.2, 0, 1) * (0.6 + 0.4 * fbm(h, w, 8, 62))
    out = mix(out, srgb(30, 26, 24), soot * 0.85)
    out += grain(h, w, 0.05, 63)[..., None]
    # three pot glazes across the region: plain red, buff, and a salt-glazed brown
    out[:, w // 3 : 2 * w // 3] *= np.array([1.1, 1.05, 0.9], np.float32)
    out[:, 2 * w // 3 :] = out[:, 2 * w // 3 :] * 0.7 + srgb(90, 64, 40) * 0.3
    r[:] = out


def leaf():
    """Dock, nettle and willowherb leaves: left half living green, right half going brown."""
    r = region("leaf")
    h, w, _ = r.shape
    xx = np.linspace(0, 1, w)[None, :, None]
    yy = np.linspace(0, 1, h)[:, None, None]
    green = srgb(52, 70, 34) * (1 - xx) + srgb(110, 84, 44) * xx
    out = np.broadcast_to(green, (h, w, 3)).copy()
    out *= (0.75 + 0.35 * fbm(h, w, 10, 71))[..., None]
    vein = np.abs(np.sin(yy[..., 0] * 40 + np.abs(xx[..., 0] - 0.5) * 30)) < 0.08
    out[vein] *= 1.25
    out[np.broadcast_to(np.abs(np.sin(xx[..., 0] * 6.28 * 8)) < 0.04, (h, w))] *= 1.3  # midribs
    holes = fbm(h, w, 6, 72) > 0.78  # chewed, rusted spots
    out[holes] = out[holes] * 0.5 + srgb(90, 60, 30) * 0.5
    r[:] = out


def grass():
    """Rough grass: blades run up the region; left green at the base, right straw and dead."""
    r = region("grass")
    h, w, _ = r.shape
    xx = np.linspace(0, 1, w)[None, :]
    yy = np.linspace(0, 1, h)[:, None]
    yv = yy[..., None]
    live = srgb(56, 72, 36) * (1 - yv) + srgb(108, 116, 60) * yv
    dead = srgb(96, 82, 52) * (1 - yv) + srgb(170, 150, 100) * yv
    t = np.clip(xx * 1.4 - 0.2, 0, 1)[..., None]
    out = live * (1 - t) + dead * t
    stripes = np.sin(np.arange(w)[None, :] * 1.3 + fbm(h, w, 30, 81) * 8)
    out *= (0.82 + 0.18 * stripes)[..., None]
    out *= np.clip(0.55 + yy * 0.6, 0, 1.1)[..., None]  # the base of the clump in its own shade
    r[:] = out


def dark():
    r = region("dark")
    h, w, _ = r.shape
    r[:] = srgb(14, 13, 12) + (fbm(h, w, 20, 91) * 0.05)[..., None]


def render():
    """Lime render and limewash: off-white, gone grey with grime and streaked under the sills."""
    r = region("render")
    h, w, _ = r.shape
    out = srgb(196, 188, 168) * (0.85 + 0.2 * fbm(h, w, 24, 101, 4))[..., None]
    streak = np.clip(fbm(h, w, 4, 102) - 0.5, 0, 1) * 2 * np.linspace(0.2, 1, h)[:, None]
    out = mix(out, srgb(110, 104, 92), streak * 0.6)
    out += grain(h, w, 0.04, 103)[..., None]
    r[:] = out


def ivy_leaf_shape(cx, cy, size, ang, r):
    """An ivy leaf's outline: three to five pointed lobes, the middle one longest, stalk end down."""
    lobes = 5 if r.random() < 0.6 else 3
    pts = []
    for k in range(40):
        t = -math.pi + 2 * math.pi * k / 40
        lobe = abs(math.cos(t * lobes / 2)) ** 1.6
        rad = size * (0.55 + 0.45 * lobe) * (1.25 if abs(t) < 0.5 else 1.0)
        a = t + ang + math.pi / 2
        pts.append((cx + rad * math.cos(a), cy - rad * math.sin(a)))
    return pts


def ivy():
    """A dense ivy carpet: dark glossy leaves on deep shadow, a few yellowed and a few gone rust-brown,
    each with a pale vein; leaves lower in the pile darker. Painted leaf by leaf, back to front."""
    from PIL import ImageDraw
    r = region("ivy")
    h, w, _ = r.shape
    rng = __import__("random").Random(811)
    im = Image.new("RGB", (w, h), (10, 16, 9))
    d = ImageDraw.Draw(im)
    for layer in range(4):
        shade = 0.45 + 0.18 * layer
        for _ in range(900):
            x, y = rng.uniform(-8, w + 8), rng.uniform(-8, h + 8)
            size = rng.uniform(5, 9)
            kind = rng.random()
            base = (32, 54, 30) if kind < 0.6 else (44, 64, 34) if kind < 0.95 else (70, 72, 38) if kind < 0.98 else (72, 46, 30)
            v = shade * rng.uniform(0.85, 1.1)
            col = tuple(int(min(255, c * v)) for c in base)
            ang = rng.uniform(-0.9, 0.9)
            d.polygon(ivy_leaf_shape(x, y, size, ang, rng), fill=col)
            vein = tuple(int(min(255, c * 1.35 + 8)) for c in col)
            d.line([(x, y + size * 0.4), (x + size * 0.7 * math.sin(ang), y - size * 0.7 * math.cos(ang))], fill=vein, width=1)
    r[:] = np.asarray(im, np.float32) / 255.0


def ivyleaf():
    """Single ivy leaves' colour for the loose leaves at a patch's edge: dark green, a pale vein fan."""
    r = region("ivyleaf")
    h, w, _ = r.shape
    base = srgb(38, 62, 32) * (0.8 + 0.35 * fbm(h, w, 8, 121))[..., None]
    base *= (0.92 + 0.12 * fbm(h, w, 40, 122))[..., None]
    r[:] = base


def glass():
    """Old window glass at night: near black with a cold grey-green sheen, filmed with dust that thickens
    toward the bottom of each pane, broken panes are left out of the meshes."""
    r = region("glass")
    h, w, _ = r.shape
    yy = np.linspace(0, 1, h)[:, None]
    out = srgb(26, 30, 30) * (0.8 + 0.4 * fbm(h, w, 30, 131))[..., None]
    sheen = np.clip(fbm(h, w, 60, 132, 2) - 0.45, 0, 1) * 1.6
    out = mix(out, srgb(70, 80, 78), sheen * 0.5)
    dust = np.clip(fbm(h, w, 6, 133, 4) * 0.6 + yy * 0.5 - 0.45, 0, 1)
    out = mix(out, srgb(92, 88, 76), dust * 0.55)
    # a faint ripple in the old crown glass
    out *= (1 + 0.05 * np.sin(np.arange(w)[None, :] * 0.21 + fbm(h, w, 20, 134) * 7))[..., None]
    out += grain(h, w, 0.03, 135)[..., None]
    r[:] = out


def cream():
    """Cream joinery paint (signal cabins, shop fronts, door frames): yellowed, chalky, flaking to grey
    timber along the grain, grime in the corners and run-marks from the sills."""
    r = region("cream")
    h, w, _ = r.shape
    wood = planks(h, w, srgb(112, 104, 92), 141, gap=False)
    paint = srgb(196, 184, 150) * (0.82 + 0.22 * fbm(h, w, 18, 142))[..., None]
    # paint lifts along the grain: noise stretched up the boards, so the bare wood shows as long slivers
    along = np.repeat(fbm(h // 8 + 1, w, 6, 143, 4), 8, axis=0)[:h]
    lost = np.clip((along * 0.8 + fbm(h, w, 10, 146) * 0.3 - 0.62) * 6, 0, 1)
    out = mix(paint, wood, lost)
    streak = np.clip(fbm(h, w, 3, 144) - 0.55, 0, 1) * 2.5 * np.linspace(0.3, 1, h)[:, None]
    out = mix(out, srgb(96, 90, 76), streak * 0.5)
    out += grain(h, w, 0.04, 145)[..., None]
    r[:] = out


for f in (brick, stone, slate, paint, plank, iron, pot, leaf, grass, dark, render, ivy, ivyleaf, glass, cream):
    f()

# ------------------------------------------------------------------------------- trees (B12 step 4)
# A second 1024 atlas for the trees, hedges, brambles and saplings (tree_atlas.png, one more Image upload).
# From the references: stag-headed and dead oaks (fissured grey bark, limbs gone silver where the bark has
# dropped, snapped ends showing pale heartwood), an overgrown hawthorn hedge (grey multi-stems, small dark
# lobed leaves, dull red haws), bramble thickets (purple-red canes, big serrated leaves going red and
# yellow), sycamore saplings (bronze-yellow autumn leaves). Dark and muted: the stops are seen at night.
TREE_REGIONS = {
    "t_bark": (0, 0, 512, 256),
    "t_dead": (512, 0, 512, 256),
    "t_twig": (0, 256, 256, 128),
    "t_stem": (256, 256, 256, 128),
    "t_cane": (0, 384, 256, 128),
    "t_wound": (256, 384, 256, 128),
    "t_hedge": (512, 256, 512, 256),
    "t_bramble": (0, 512, 512, 256),
    "t_oakleaf": (512, 512, 256, 256),
    "t_leaf": (768, 512, 256, 256),
    "t_birch": (0, 768, 256, 128),
    "t_clay": (0, 896, 256, 128),
    "t_pine": (256, 768, 256, 128),
    "t_needle": (256, 896, 256, 128),
    "t_bleaf": (512, 768, 256, 256),
    "t_dark": (768, 768, 256, 256),
}
timg = np.zeros((SIZE, SIZE, 3), np.float32)


def tregion(name):
    x, y, w, h = TREE_REGIONS[name]
    return timg[y : y + h, x : x + w]


def fissures(h, w, seed, cols, depth):
    """Bark furrows drawn one by one: each seam walks down the trunk on its own, wider in places, and now
    and then forks into its neighbour (oak bark's long interlaced net); short checks cut across the plates.
    Returns 1 on the plates, down to 1 - depth in the furrows, a little light along the plates' edges."""
    from PIL import ImageDraw, ImageFilter
    import random as _r
    rnd = _r.Random(seed)
    im = Image.new("L", (w, h), 255)
    d = ImageDraw.Draw(im)
    period = w / cols
    seams = [(i + rnd.uniform(0.2, 0.8)) * period for i in range(cols)]
    for i, x0 in enumerate(seams):
        x, y = x0, -8.0
        width = rnd.uniform(1.5, 3.5)
        while y < h + 8:
            step = rnd.uniform(5, 11)
            nx = x + rnd.gauss(0, 1.6)
            width = max(1.0, min(5.0, width + rnd.gauss(0, 0.5)))
            d.line([(x, y), (nx, y + step)], fill=0, width=int(round(width)))
            if rnd.random() < 0.05:  # a fork across to the next seam
                tx = nx + rnd.choice((-1, 1)) * period * rnd.uniform(0.6, 1.0)
                d.line([(nx, y + step), (tx, y + step + rnd.uniform(18, 40))], fill=0, width=max(1, int(width * 0.7)))
            x, y = nx, y + step
    for _ in range(int(h * w / 900)):  # cross checks on the plates
        x, y = rnd.uniform(0, w), rnd.uniform(0, h)
        d.line([(x, y), (x + rnd.uniform(2, period * 0.5), y + rnd.uniform(-1, 1))], fill=90, width=1)
    soft = np.asarray(im.filter(ImageFilter.GaussianBlur(0.8)), np.float32) / 255.0
    halo = np.asarray(im.filter(ImageFilter.GaussianBlur(3.0)), np.float32) / 255.0
    edge = np.clip(soft - halo, 0, 1)  # plates catch light just beside a furrow
    return np.clip(1 - (1 - soft) * depth + edge * 0.5, 0, 1.2)


def t_bark():
    """Oak bark: grey-brown plates, deep furrows, grey-green lichen in patches, moss toward the foot."""
    r = tregion("t_bark")
    h, w, _ = r.shape
    plates = fissures(h, w, 901, 18, 0.8) * fissures(h, w, 906, 11, 0.6)  # a dense interlaced net
    base = srgb(78, 70, 62) * (0.8 + 0.3 * fbm(h, w, 20, 902))[..., None]
    out = base * (0.35 + 0.75 * plates)[..., None]
    lichen = np.clip((fbm(h, w, 14, 903) - 0.58) * 5, 0, 1) * plates
    out = mix(out, srgb(120, 128, 108), lichen * 0.55)
    foot = np.clip(np.linspace(-0.6, 1.0, h), 0, 1)[:, None] * np.clip((fbm(h, w, 18, 904) - 0.45) * 3, 0, 1)
    out = mix(out, srgb(56, 70, 36), foot * 0.7)
    out += grain(h, w, 0.05, 905)[..., None]
    r[:] = out


def t_dead():
    """Dead oak gone silver: bare grey wood with long drying cracks, a few curling scraps of bark left."""
    r = tregion("t_dead")
    h, w, _ = r.shape
    wood = srgb(140, 134, 122) * (0.82 + 0.25 * fbm(h, w, 30, 911))[..., None]
    streak = fissures(h, w, 912, 40, 0.35)
    out = wood * (0.7 + 0.35 * streak)[..., None]
    cracks = fissures(h, w, 913, 9, 1.0) < 0.3
    out[cracks] *= 0.35
    scraps = np.clip((fbm(h, w, 16, 914) - 0.66) * 6, 0, 1)
    out = mix(out, srgb(58, 50, 44) * (0.5 + 0.6 * fissures(h, w, 915, 14, 0.7))[..., None], scraps)
    out = mix(out, srgb(96, 104, 90), np.clip((fbm(h, w, 10, 916) - 0.7) * 4, 0, 1) * 0.5)  # lichen
    out += grain(h, w, 0.06, 917)[..., None]
    r[:] = out


def t_twig():
    r = tregion("t_twig")
    h, w, _ = r.shape
    out = srgb(64, 58, 52) * (0.75 + 0.35 * fbm(h, w, 8, 921))[..., None]
    out = mix(out, srgb(112, 108, 98), np.clip((fbm(h, w, 6, 922) - 0.62) * 4, 0, 1) * 0.6)
    r[:] = out + grain(h, w, 0.05, 923)[..., None]


def t_stem():
    """Hawthorn and sapling stems: smooth grey-brown, faint lenticels, greener toward the tips."""
    r = tregion("t_stem")
    h, w, _ = r.shape
    yy = np.linspace(0, 1, h)[:, None, None]
    out = srgb(86, 82, 72) * (1 - yy) + srgb(74, 80, 58) * yy
    out = out * (0.8 + 0.3 * fbm(h, w, 12, 931))[..., None]
    dots = np.random.default_rng(932).random((h, w)) > 0.985
    out[dots] *= 1.4
    r[:] = out + grain(h, w, 0.04, 933)[..., None]


def t_cane():
    """Bramble cane: dull purple-red, greener on the shaded side, pale prickles in rows."""
    r = tregion("t_cane")
    h, w, _ = r.shape
    xx = np.linspace(0, 1, w)[None, :, None]
    out = srgb(92, 40, 48) * (1 - xx) + srgb(70, 78, 44) * xx
    out = out * (0.8 + 0.3 * fbm(h, w, 10, 941))[..., None]
    prick = (np.random.default_rng(942).random((h, w)) > 0.975)
    out[prick] = srgb(170, 150, 120)
    r[:] = out


def t_wound():
    """A snapped limb's end: pale split heartwood, dark rot in the middle, rings."""
    r = tregion("t_wound")
    h, w, _ = r.shape
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.hypot((xx % 128) - 64, (yy % 128) - 64) / 64
    out = srgb(150, 124, 92) * (0.8 + 0.2 * np.sin(d * 40))[..., None]
    out = mix(out, srgb(46, 34, 26), np.clip(1.4 - d * 3 + (fbm(h, w, 8, 951) - 0.5), 0, 1))
    r[:] = out + grain(h, w, 0.06, 952)[..., None]


def lobed(cx, cy, size, ang, lobes, rnd, sharp=1.6):
    pts = []
    for k in range(28):
        t = 2 * math.pi * k / 28
        lobe = abs(math.cos(t * lobes / 2)) ** sharp
        rad = size * (0.5 + 0.5 * lobe) * rnd.uniform(0.92, 1.08)
        pts.append((cx + rad * math.cos(t + ang), cy + rad * 0.75 * math.sin(t + ang)))
    return pts


def leaf_carpet(name, seed, palette, layers, count, size, lobes, berries=None, dim=1.0):
    """A dense leaf mass painted leaf by leaf, back (dark) to front (lit): the hull of a hedge or thicket."""
    from PIL import ImageDraw
    import random as _r
    r = tregion(name)
    h, w, _ = r.shape
    rnd = _r.Random(seed)
    im = Image.new("RGB", (w, h), (8, 12, 8))
    d = ImageDraw.Draw(im)
    for layer in range(layers):
        shade = 0.38 + 0.62 * layer / max(1, layers - 1)
        for _ in range(count):
            x, y = rnd.uniform(-10, w + 10), rnd.uniform(-10, h + 10)
            pick = rnd.random()
            acc = 0
            for col, share in palette:
                acc += share
                if pick <= acc:
                    break
            v = shade * rnd.uniform(0.82, 1.12) * dim
            c = tuple(int(min(255, ch * v)) for ch in col)
            s = rnd.uniform(*size)
            d.polygon(lobed(x, y, s, rnd.uniform(0, 6.28), lobes, rnd), fill=c)
            if rnd.random() < 0.25:  # a twig through the mass
                a = rnd.uniform(0, 6.28)
                d.line([(x, y), (x + 14 * math.cos(a), y + 14 * math.sin(a))], fill=(40, 34, 30), width=1)
        if berries and layer >= layers - 2:
            for _ in range(berries):
                x, y = rnd.uniform(0, w), rnd.uniform(0, h)
                d.ellipse([x - 1.4, y - 1.4, x + 1.4, y + 1.4], fill=(70, 22, 20))
    r[:] = np.asarray(im, np.float32) / 255.0


def t_hedge():
    leaf_carpet("t_hedge", 961, [((44, 60, 32), 0.5), ((54, 68, 36), 0.3), ((66, 72, 38), 0.14),
                                 ((80, 70, 40), 0.06)], 5, 1300, (3.5, 6.0), 3, berries=25)


def t_bramble():
    leaf_carpet("t_bramble", 971, [((40, 56, 34), 0.62), ((48, 62, 36), 0.18), ((54, 46, 42), 0.1),
                                   ((66, 64, 36), 0.06), ((70, 46, 38), 0.04)], 4, 700, (6.0, 10.0), 5)


def t_oakleaf():
    """Withered oak leaves' colours: russet, olive and brown in blotches (each leaf takes a small spot)."""
    r = tregion("t_oakleaf")
    h, w, _ = r.shape
    a = fbm(h, w, 12, 981)
    b = fbm(h, w, 7, 982)
    out = mix(srgb(70, 72, 36), srgb(112, 70, 34), a * 1.3 - 0.15)
    out = mix(out, srgb(76, 56, 38), np.clip((b - 0.55) * 4, 0, 1))
    r[:] = out * (0.85 + 0.2 * fbm(h, w, 3, 983))[..., None]


def t_leaf():
    """Sycamore and hawthorn loose leaves: yellow-green going bronze, tar spots."""
    r = tregion("t_leaf")
    h, w, _ = r.shape
    a = fbm(h, w, 16, 991)
    out = mix(srgb(76, 82, 34), srgb(120, 84, 36), a * 1.4 - 0.2)
    out = mix(out, srgb(52, 64, 32), np.clip((fbm(h, w, 9, 992) - 0.6) * 4, 0, 1))
    spots = fbm(h, w, 3, 993) > 0.8
    out[spots] *= 0.35
    r[:] = out


def t_birch():
    """Dead birch: chalky white bark gone grey, black diamond scars and horizontal lenticels, peeling
    curls, green algae on one side, dark rot where it has split."""
    from PIL import ImageDraw
    import random as _r
    r = tregion("t_birch")
    h, w, _ = r.shape
    rnd = _r.Random(1041)
    base = srgb(166, 162, 152) * (0.75 + 0.3 * fbm(h, w, 20, 1042))[..., None]
    base = mix(base, srgb(100, 112, 86), np.clip((fbm(h, w, 14, 1043) - 0.6) * 3, 0, 1) * 0.6)
    lost = np.clip((fbm(h, w, 10, 1045) - 0.64) * 6, 0, 1)  # bark gone: the brown wood beneath
    base = mix(base, srgb(96, 70, 52) * (0.7 + 0.4 * fbm(h, w, 4, 1046))[..., None], lost)
    im = Image.fromarray((np.clip(base, 0, 1) * 255).astype(np.uint8))
    d = ImageDraw.Draw(im)
    for _ in range(140):  # lenticels: short dark dashes across the stem
        x, y = rnd.uniform(0, w), rnd.uniform(0, h)
        d.line([(x, y), (x + rnd.uniform(4, 14), y + rnd.uniform(-0.6, 0.6))], fill=(48, 44, 40), width=1)
    for _ in range(5):  # dark scars where branches fell, ragged
        x, y, s_ = rnd.uniform(0, w), rnd.uniform(0, h), rnd.uniform(2, 4)
        d.polygon([(x + rnd.uniform(-1, 1), y - s_ * 1.6), (x + s_, y + rnd.uniform(-1, 1)),
                   (x + rnd.uniform(-1, 1), y + s_ * 1.3), (x - s_ * 0.8, y)], fill=(44, 40, 36))
    r[:] = np.asarray(im, np.float32) / 255.0 + grain(h, w, 0.04, 1044)[..., None]


def t_clay():
    """Clay pantiles: rows of S-curved tiles (courses drawn squat: the roof stretches them up the slope),
    orange-red gone dull and dark with soot and lichen, moss in the laps, a few darker replacements."""
    r = tregion("t_clay")
    h, w, _ = r.shape
    rnd = np.random.default_rng(1051)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    course = 9.0  # pixels a course (about twice that on the slope)
    row = np.floor(yy / course)
    width = 13.0
    phase = (xx + (row % 2) * 0.0) / width
    wave = np.sin(phase * 2 * math.pi)  # the S: a round roll then a pan
    lit = 0.62 + 0.3 * wave
    lap = (yy % course) / course
    shade = np.where(lap > 0.82, 0.45, 1.0)  # the next course's lip throws a line of shadow
    tile_id = np.floor(phase) + row * 97
    tint = (np.sin(tile_id * 12.9898) * 43758.5453) % 1.0
    base = mix(srgb(146, 74, 44), srgb(104, 58, 40), tint * 0.9)
    base = mix(base, srgb(70, 46, 36), (tint > 0.9).astype(np.float32))  # odd replacements
    out = base * (lit * shade)[..., None]
    out = mix(out, srgb(56, 50, 40), np.clip((fbm(h, w, 18, 1052) - 0.45) * 2, 0, 1) * 0.55)  # soot
    out = mix(out, srgb(70, 80, 46), np.clip((fbm(h, w, 6, 1053) - 0.62) * 4, 0, 1) * (lap > 0.7))  # moss in laps
    r[:] = out + grain(h, w, 0.04, 1054)[..., None]


def t_pine():
    """Scots pine's upper bark: thin orange flakes over grey, peeling in papery scales."""
    r = tregion("t_pine")
    h, w, _ = r.shape
    plates = fissures(h, w, 1061, 12, 0.5)
    base = mix(srgb(150, 92, 58), srgb(104, 84, 70), fbm(h, w, 10, 1062) * 1.2)
    out = base * (0.55 + 0.5 * plates)[..., None]
    flakes = np.clip((fbm(h, w, 4, 1063) - 0.6) * 5, 0, 1)
    out = mix(out, srgb(176, 120, 80), flakes * 0.5)
    r[:] = out + grain(h, w, 0.05, 1064)[..., None]


def t_needle():
    """A dying pine's needle tufts: grey-green going rust-brown, needles as fine strokes in bundles."""
    from PIL import ImageDraw
    import random as _r
    r = tregion("t_needle")
    h, w, _ = r.shape
    rnd = _r.Random(1071)
    im = Image.new("RGB", (w, h), (52, 50, 38))
    d = ImageDraw.Draw(im)
    for _ in range(2200):
        x, y = rnd.uniform(0, w), rnd.uniform(0, h)
        k = rnd.random()
        col = (60, 74, 52) if k < 0.4 else (118, 76, 42) if k < 0.8 else (92, 84, 64)
        v = rnd.uniform(0.6, 1.1)
        col = tuple(int(c * v) for c in col)
        for _ in range(4):
            a = rnd.uniform(0, 6.28)
            ln = rnd.uniform(4, 8)
            d.line([(x, y), (x + ln * math.cos(a), y + ln * math.sin(a))], fill=col, width=1)
    r[:] = np.asarray(im, np.float32) / 255.0


def t_bleaf():
    """Bramble leaves' colours: deep green, purple-red at the edges of the older ones, a few gone yellow."""
    r = tregion("t_bleaf")
    h, w, _ = r.shape
    a = fbm(h, w, 12, 1014)
    out = mix(srgb(36, 54, 30), srgb(58, 66, 34), a * 1.3 - 0.1)
    out = mix(out, srgb(70, 38, 42), np.clip((fbm(h, w, 7, 1015) - 0.62) * 4, 0, 1))
    out = mix(out, srgb(96, 86, 40), np.clip((fbm(h, w, 5, 1016) - 0.72) * 4, 0, 1))
    r[:] = out * (0.85 + 0.25 * fbm(h, w, 3, 1017))[..., None]


def t_dark():
    """The shade inside a hedge or thicket: leaves barely lit, almost black-green."""
    leaf_carpet("t_dark", 1031, [((44, 60, 32), 0.6), ((60, 70, 36), 0.25), ((70, 60, 40), 0.15)], 3, 1000,
                (3.0, 6.0), 3, dim=0.6)


for f in (t_bark, t_dead, t_twig, t_stem, t_cane, t_wound, t_hedge, t_bramble, t_oakleaf, t_leaf, t_birch,
          t_clay, t_pine, t_needle, t_bleaf, t_dark):
    f()

if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "village_atlas.png"
    Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8)).save(out)
    print("atlas", out)
    trees = os.path.join(os.path.dirname(os.path.abspath(out)), "tree_atlas.png")
    Image.fromarray((np.clip(timg, 0, 1) * 255).astype(np.uint8)).save(trees)
    print("atlas", trees)
