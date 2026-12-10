#!/usr/bin/env python3
"""
Generates Quake 1 MDL (IDPO v6) 3D models + high-res external PNG skins for:
  - progs/v_gameboy.mdl      (first-person Game Boy DMG-01 viewmodel, 5 frames)
  - progs/g_gameboy.mdl      (world pickup Game Boy model)
  - progs/p_gameboy_cart.mdl (flaming Game Boy cartridge projectile model)
  - gfx/p8_white.png         (1x1 white pixel for 3D R_BeginPolygon PICO-8 screen)

Coordinate convention (Quake viewmodel space: +X forward, +Y left, +Z up):
  - Screen faces -X (toward the player's camera).
  - Exact 128x128 PICO-8 screen quad in v_gameboy.mdl local space:
      x = -1.06
      y in [+1.76 (left), -1.76 (right)]
      z in [+4.01 (top),  +0.49 (bottom)]
"""
import math
import os
import struct
import zlib

# Standard Quake 1 palette subset mapped cleanly for embedded fallback MDL skins
QUAKE_PAL_APPROX = [
    (0, 0, 0), (15, 15, 15), (31, 31, 31), (47, 47, 47),
    (63, 63, 63), (75, 75, 75), (91, 91, 91), (107, 107, 107),
    (123, 123, 123), (139, 139, 139), (155, 155, 155), (171, 171, 171),
    (187, 187, 187), (203, 203, 203), (219, 219, 219), (235, 235, 235),
    # Warm grays / browns (16..31)
    (15, 11, 7), (23, 15, 11), (31, 23, 11), (39, 27, 15),
    (47, 35, 19), (55, 43, 23), (63, 47, 23), (75, 55, 27),
    (83, 59, 27), (91, 67, 31), (99, 75, 31), (107, 83, 31),
    (115, 87, 31), (123, 95, 35), (131, 103, 35), (143, 111, 35),
    # Blues/slates (32..47)
    (11, 11, 15), (19, 19, 27), (27, 27, 39), (39, 39, 51),
    (47, 47, 63), (55, 55, 75), (63, 63, 87), (71, 71, 103),
    (79, 79, 115), (91, 91, 127), (99, 99, 139), (107, 107, 151),
    (115, 115, 163), (123, 123, 175), (131, 131, 187), (139, 139, 203),
]
# Fill remaining palette indices with useful Quake colors (greens, reds, yellows, purples)
while len(QUAKE_PAL_APPROX) < 256:
    i = len(QUAKE_PAL_APPROX)
    if i < 64:     # olive greens
        t = (i - 48) / 15.0
        QUAKE_PAL_APPROX.append((int(20 + 60 * t), int(30 + 90 * t), int(15 + 30 * t)))
    elif i < 80:   # reds/magentas
        t = (i - 64) / 15.0
        QUAKE_PAL_APPROX.append((int(40 + 180 * t), int(10 + 35 * t), int(20 + 60 * t)))
    elif i < 112:  # oranges/yellows
        t = (i - 80) / 31.0
        QUAKE_PAL_APPROX.append((int(60 + 195 * t), int(30 + 170 * t), int(10 + 40 * t)))
    else:
        g = int(((i - 112) / 143.0) * 240)
        QUAKE_PAL_APPROX.append((g, g, g))


def nearest_qpal(r, g, b):
    best_i = 0
    best_d = 10**9
    # Use the grayscale + warm/red/orange slots safely
    for i in range(16):
        pr, pg, pb = QUAKE_PAL_APPROX[i]
        d = (r - pr) ** 2 + (g - pg) ** 2 + (b - pb) ** 2
        if d < best_d:
            best_d = d
            best_i = i
    # Also check Quake's known red (index 251 = 255,0,0; 72 = dark red; 235 = yellow)
    extras = [
        (72, (150, 20, 45)),
        (74, (185, 25, 70)),
        (251, (240, 25, 25)),
        (235, (240, 210, 40)),
        (232, (245, 130, 25)),
        (40, (60, 65, 90)),
    ]
    for idx, (pr, pg, pb) in extras:
        d = (r - pr) ** 2 + (g - pg) ** 2 + (b - pb) ** 2
        if d < best_d:
            best_d = d
            best_i = idx
    return best_i


def write_png(path, w, h, rgb_bytes):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    def chunk(ctype, data):
        c = zlib.crc32(ctype + data) & 0xffffffff
        return struct.pack('>I', len(data)) + ctype + data + struct.pack('>I', c)
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        row = y * w * 3
        raw.extend(rgb_bytes[row:row + w * 3])
    ihdr = struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)
    png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', ihdr) + chunk(b'IDAT', zlib.compress(bytes(raw), 9)) + chunk(b'IEND', b'')
    with open(path, 'wb') as f:
        f.write(png)


class MeshBuilder:
    def __init__(self):
        self.verts = []   # list of (x, y, z)
        self.uvs = []     # list of (u, v) in 0..1
        self.tris = []    # list of (i0, i1, i2)

    def add_quad(self, p0, p1, p2, p3, uv0, uv1, uv2, uv3):
        base = len(self.verts)
        self.verts.extend([p0, p1, p2, p3])
        self.uvs.extend([uv0, uv1, uv2, uv3])
        self.tris.append((base, base + 1, base + 2))
        self.tris.append((base, base + 2, base + 3))

    def add_box(self, x0, y0, z0, x1, y1, z1, uv_front, uv_side=None, uv_back=None, uv_top=None):
        """
        Adds an axis-aligned box with outward-facing Quake winding (CW when viewed from outside for MDL).
        Note: Quake MDL front-face culling expects CW winding from outside, or let's match standard Quake normals.
        """
        if uv_side is None:
            uv_side = uv_front
        if uv_back is None:
            uv_back = uv_side
        if uv_top is None:
            uv_top = uv_side

        def rect_uvs(r):
            u0, v0, u1, v1 = r
            return ((u0, v0), (u1, v0), (u1, v1), (u0, v1))

        # Front face (-X, facing viewer): top-left=(x0,y1,z1), top-right=(x0,y0,z1), bot-right=(x0,y0,z0), bot-left=(x0,y1,z0)
        uf = rect_uvs(uv_front)
        self.add_quad((x0, y1, z1), (x0, y0, z1), (x0, y0, z0), (x0, y1, z0), uf[0], uf[1], uf[2], uf[3])

        # Back face (+X): viewed from +X, left is y0, right is y1
        ub = rect_uvs(uv_back)
        self.add_quad((x1, y0, z1), (x1, y1, z1), (x1, y1, z0), (x1, y0, z0), ub[0], ub[1], ub[2], ub[3])

        # Left face (+Y)
        us = rect_uvs(uv_side)
        self.add_quad((x1, y1, z1), (x0, y1, z1), (x0, y1, z0), (x1, y1, z0), us[0], us[1], us[2], us[3])

        # Right face (-Y)
        self.add_quad((x0, y0, z1), (x1, y0, z1), (x1, y0, z0), (x0, y0, z0), us[0], us[1], us[2], us[3])

        # Top face (+Z)
        ut = rect_uvs(uv_top)
        self.add_quad((x1, y1, z1), (x1, y0, z1), (x0, y0, z1), (x0, y1, z1), ut[0], ut[1], ut[2], ut[3])

        # Bottom face (-Z)
        self.add_quad((x0, y1, z0), (x0, y0, z0), (x1, y0, z0), (x1, y1, z0), ut[0], ut[1], ut[2], ut[3])

    def add_cylinder_x(self, x_back, x_front, cy, cz, r, segs, uv_rect):
        """Adds an octagonal/cylindrical button protruding toward -X."""
        u0, v0, u1, v1 = uv_rect
        uc, vc = (u0 + u1) * 0.5, (v0 + v1) * 0.5
        ur, vr = (u1 - u0) * 0.45, (v1 - v0) * 0.45
        c_idx = len(self.verts)
        self.verts.append((x_front, cy, cz))
        self.uvs.append((uc, vc))

        ring_f = []
        ring_b = []
        for k in range(segs):
            ang = (2.0 * math.pi * k) / segs
            py = cy + r * math.cos(ang)
            pz = cz + r * math.sin(ang)
            ring_f.append(len(self.verts))
            self.verts.append((x_front, py, pz))
            self.uvs.append((uc - ur * math.cos(ang), vc - vr * math.sin(ang)))
            ring_b.append(len(self.verts))
            self.verts.append((x_back, py, pz))
            self.uvs.append((u0, v0))

        for k in range(segs):
            kn = (k + 1) % segs
            # Front cap (normal -X, clockwise from viewer at -X)
            self.tris.append((c_idx, ring_f[k], ring_f[kn]))
            # Side rim
            self.tris.append((ring_f[k], ring_f[kn], ring_b[kn]))
            self.tris.append((ring_f[k], ring_b[kn], ring_b[k]))


def write_mdl(path, mesh, frames_verts, skin_w, skin_h, skin_rgb):
    """Writes a valid Quake 1 MDL (IDPO v6) file + companion high-res PNG skin."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    # Write companion PNG skin for DarkPlaces true-color rendering
    write_png(path + '_0.png', skin_w, skin_h, skin_rgb)

    # Convert RGB skin to indexed palette skin for embedded MDL fallback
    skin_idx = bytearray(skin_w * skin_h)
    for i in range(skin_w * skin_h):
        skin_idx[i] = nearest_qpal(skin_rgb[i * 3], skin_rgb[i * 3 + 1], skin_rgb[i * 3 + 2])

    # Compute global bounding box across all frames for quantization
    all_v = [v for fv in frames_verts for v in fv]
    min_x = min(v[0] for v in all_v)
    min_y = min(v[1] for v in all_v)
    min_z = min(v[2] for v in all_v)
    max_x = max(v[0] for v in all_v)
    max_y = max(v[1] for v in all_v)
    max_z = max(v[2] for v in all_v)

    scale_x = max(1e-5, (max_x - min_x) / 255.0)
    scale_y = max(1e-5, (max_y - min_y) / 255.0)
    scale_z = max(1e-5, (max_z - min_z) / 255.0)
    radius = max(math.sqrt(v[0] ** 2 + v[1] ** 2 + v[2] ** 2) for v in all_v)

    num_verts = len(mesh.verts)
    num_tris = len(mesh.tris)
    num_frames = len(frames_verts)

    # IDPO v6 header (84 bytes: 4s i 3f 3f f 3f 8i f)
    header = struct.pack(
        '<4si3f3ff3f8if',
        b'IDPO', 6,
        scale_x, scale_y, scale_z,
        min_x, min_y, min_z,
        radius,
        0.0, 0.0, 0.0,
        1, skin_w, skin_h,
        num_verts, num_tris, num_frames,
        0, 0,
        1.0,
    )

    out = bytearray(header)
    # 1 single skin (group=0)
    out += struct.pack('<i', 0)
    out += skin_idx

    # Texture coordinates (stvert: onseam, s, t)
    for (u, v) in mesh.uvs:
        s = max(0, min(skin_w - 1, int(round(u * (skin_w - 1)))))
        t = max(0, min(skin_h - 1, int(round(v * (skin_h - 1)))))
        out += struct.pack('<iii', 0, s, t)

    # Triangles (facesfront=1, v0, v1, v2)
    for (i0, i1, i2) in mesh.tris:
        out += struct.pack('<iiii', 1, i0, i1, i2)

    # Frames
    for fi, fv in enumerate(frames_verts):
        qverts = []
        bmin = [255, 255, 255]
        bmax = [0, 0, 0]
        for (x, y, z) in fv:
            qx = max(0, min(255, int(round((x - min_x) / scale_x))))
            qy = max(0, min(255, int(round((y - min_y) / scale_y))))
            qz = max(0, min(255, int(round((z - min_z) / scale_z))))
            bmin[0] = min(bmin[0], qx); bmin[1] = min(bmin[1], qy); bmin[2] = min(bmin[2], qz)
            bmax[0] = max(bmax[0], qx); bmax[1] = max(bmax[1], qy); bmax[2] = max(bmax[2], qz)
            qverts.append((qx, qy, qz, 0))
        name = f'frame{fi}'.encode('ascii')[:15].ljust(16, b'\x00')
        out += struct.pack('<i4B4B16s', 0, bmin[0], bmin[1], bmin[2], 0, bmax[0], bmax[1], bmax[2], 0, name)
        for qv in qverts:
            out += struct.pack('<4B', *qv)

    with open(path, 'wb') as f:
        f.write(out)
    print(f'wrote {path} ({len(out)} bytes, {num_verts} verts, {num_tris} tris, {num_frames} frames)')


def make_gameboy_skin(w=512, h=512):
    """Paints a crisp, classic DMG-01 Game Boy texture atlas."""
    buf = bytearray(w * h * 3)

    def fill_rect(x0, y0, x1, y1, col):
        r, g, b = col
        for y in range(max(0, y0), min(h, y1)):
            row = y * w * 3
            for x in range(max(0, x0), min(w, x1)):
                idx = row + x * 3
                buf[idx] = r; buf[idx + 1] = g; buf[idx + 2] = b

    def draw_line(x0, y0, x1, y1, col, thick=1):
        steps = max(abs(x1 - x0), abs(y1 - y0), 1)
        for s in range(steps + 1):
            x = int(round(x0 + (x1 - x0) * s / steps))
            y = int(round(y0 + (y1 - y0) * s / steps))
            fill_rect(x - thick // 2, y - thick // 2, x + (thick + 1) // 2, y + (thick + 1) // 2, col)

    # Classic DMG-01 palette (calibrated for DarkPlaces 2x overbright lighting so warm gray shell never blows out to white)
    SHELL = (140, 138, 128)
    SHELL_DARK = (112, 110, 102)
    SHELL_GROOVE = (76, 74, 68)
    BEZEL = (62, 66, 78)
    BEZEL_HI = (82, 86, 98)
    SCREEN_BG = (14, 22, 18)
    MAGENTA = (132, 18, 62)
    MAGENTA_HI = (168, 32, 84)
    DPAD = (30, 32, 38)
    DPAD_HI = (52, 54, 62)
    LED_RED = (212, 24, 24)
    LED_GLOW = (255, 92, 72)
    STRIPE_BLUE = (38, 42, 116)
    STRIPE_RED = (138, 24, 68)
    PILL_GRAY = (84, 86, 94)
    CART_GRAY = (106, 108, 114)

    # Base fill: warm DMG shell gray
    fill_rect(0, 0, w, h, SHELL)

    # Subtle micro-grain on shell
    for y in range(h):
        for x in range(w):
            n = ((x * 37 + y * 91) ^ (x * 13)) & 7
            idx = (y * w + x) * 3
            d = n - 3
            buf[idx] = max(0, min(255, buf[idx] + d))
            buf[idx + 1] = max(0, min(255, buf[idx + 1] + d))
            buf[idx + 2] = max(0, min(255, buf[idx + 2] + d))

    # --- Quadrant 1 (u: 0..0.5, v: 0..1.0): Front face of Game Boy body (256x512)
    # Top horizontal groove & vertical side grooves
    fill_rect(0, 32, 256, 37, SHELL_GROOVE)
    fill_rect(22, 0, 27, 36, SHELL_GROOVE)
    fill_rect(229, 0, 234, 36, SHELL_GROOVE)
    # Subtle bevel border around front face
    fill_rect(0, 0, 256, 6, (224, 222, 214))
    fill_rect(0, 0, 6, 512, (220, 218, 210))
    fill_rect(250, 0, 256, 512, SHELL_DARK)
    fill_rect(0, 504, 256, 512, SHELL_DARK)

    # Recessed dark bezel area printed onto front face (as backup + frame)
    fill_rect(18, 48, 238, 248, BEZEL)
    fill_rect(22, 52, 234, 244, BEZEL_HI)
    fill_rect(25, 55, 231, 241, BEZEL)
    # Iconic purple & navy stripes across top of bezel
    fill_rect(30, 60, 226, 64, STRIPE_RED)
    fill_rect(30, 66, 226, 70, STRIPE_BLUE)
    # Dark screen pocket
    fill_rect(54, 76, 202, 224, SCREEN_BG)

    # Diagonal speaker grille slots (bottom-right of front face)
    for k in range(6):
        sx = 178 + k * 11
        sy = 438 + k * 4
        draw_line(sx, sy, sx + 14, sy + 42, (62, 64, 68), thick=4)
        draw_line(sx - 2, sy, sx + 12, sy + 42, SHELL_DARK, thick=2)

    # Recessed D-pad shadow ring + A/B pill recess on front face
    fill_rect(34, 310, 108, 384, SHELL_DARK)
    fill_rect(144, 322, 236, 374, SHELL_DARK)
    # Small blue-purple accent dots under A/B & Select/Start
    fill_rect(162, 378, 174, 384, STRIPE_BLUE)
    fill_rect(208, 356, 220, 362, STRIPE_BLUE)
    fill_rect(94, 448, 118, 454, STRIPE_BLUE)
    fill_rect(134, 448, 158, 454, STRIPE_BLUE)

    # --- Right half (u: 0.5..1.0): Material swatches
    # [0.50..0.75, 0.00..0.25]: Bezel dark charcoal
    fill_rect(256, 0, 384, 128, BEZEL)
    fill_rect(262, 8, 378, 14, STRIPE_RED)
    fill_rect(262, 18, 378, 24, STRIPE_BLUE)
    # [0.75..1.00, 0.00..0.25]: Screen recessed dark glass
    fill_rect(384, 0, 512, 128, SCREEN_BG)
    # [0.50..0.75, 0.25..0.50]: D-pad dark plastic
    fill_rect(256, 128, 384, 256, DPAD)
    fill_rect(264, 136, 376, 248, DPAD_HI)
    fill_rect(272, 144, 368, 240, DPAD)
    # [0.75..1.00, 0.25..0.50]: Magenta A/B buttons
    fill_rect(384, 128, 512, 256, MAGENTA)
    fill_rect(404, 148, 492, 236, MAGENTA_HI)
    # [0.50..0.75, 0.50..0.75]: Power LED glowing red
    fill_rect(256, 256, 384, 384, LED_RED)
    fill_rect(288, 288, 352, 352, LED_GLOW)
    # [0.75..1.00, 0.50..0.75]: Select/Start rubber gray
    fill_rect(384, 256, 512, 384, PILL_GRAY)
    # [0.50..0.75, 0.75..1.00]: Shell side/back gray with vent lines
    fill_rect(256, 384, 384, 512, SHELL_DARK)
    for y in range(410, 490, 12):
        fill_rect(276, y, 364, y + 4, SHELL_GROOVE)
    # [0.75..1.00, 0.75..1.00]: Back cartridge top ridge
    fill_rect(384, 384, 512, 512, CART_GRAY)
    for y in range(394, 444, 10):
        fill_rect(392, y, 504, y + 4, (112, 114, 120))

    return buf


def build_gameboy_mesh(scale=1.0):
    m = MeshBuilder()
    UV_FRONT = (0.01, 0.01, 0.49, 0.99)
    UV_SIDE = (0.52, 0.77, 0.73, 0.98)
    UV_BEZEL = (0.52, 0.02, 0.73, 0.23)
    UV_SCREEN = (0.77, 0.02, 0.98, 0.23)
    UV_DPAD = (0.52, 0.27, 0.73, 0.48)
    UV_AB = (0.77, 0.27, 0.98, 0.48)
    UV_LED = (0.52, 0.52, 0.73, 0.73)
    UV_PILL = (0.77, 0.52, 0.98, 0.73)
    UV_CART = (0.77, 0.77, 0.98, 0.98)

    # Main Game Boy shell body
    m.add_box(-1.0, -3.0, -4.9, 1.0, 3.0, 4.9, UV_FRONT, UV_SIDE, UV_SIDE, UV_SIDE)

    # Raised charcoal screen bezel frame (4 border strips around the recessed screen pocket)
    # Pocket is y in [-1.80, +1.80], z in [+0.45, +4.05]; outer bezel is y in [-2.58, +2.58], z in [+0.10, +4.45]
    m.add_box(-1.05, -2.58, 4.05, -1.00, 2.58, 4.45, UV_BEZEL, UV_BEZEL)   # top bezel bar
    m.add_box(-1.05, -2.58, 0.10, -1.00, 2.58, 0.45, UV_BEZEL, UV_BEZEL)   # bottom bezel bar
    m.add_box(-1.05, 1.80, 0.45, -1.00, 2.58, 4.05, UV_BEZEL, UV_BEZEL)    # left bezel bar
    m.add_box(-1.05, -2.58, 0.45, -1.00, -1.80, 4.05, UV_BEZEL, UV_BEZEL)  # right bezel bar
    # Dark screen pocket backing (flush at x=-1.01 so 3D PICO-8 screen at x=-1.06 sits cleanly over it)
    m.add_box(-1.02, -1.80, 0.45, -1.00, 1.80, 4.05, UV_SCREEN, UV_SCREEN)

    # Glowing red Battery LED on left bezel
    m.add_cylinder_x(-1.04, -1.09, 2.20, 2.45, 0.16, 8, UV_LED)

    # 3D Raised D-Pad cross (left side, y=+1.45, z=-1.85)
    m.add_box(-1.28, 1.18, -2.62, -0.98, 1.72, -1.08, UV_DPAD, UV_DPAD)  # vertical bar
    m.add_box(-1.28, 0.68, -2.12, -0.98, 2.22, -1.58, UV_DPAD, UV_DPAD)  # horizontal bar

    # 3D Raised Magenta B & A buttons (right side)
    m.add_cylinder_x(-0.98, -1.28, -0.82, -2.25, 0.46, 10, UV_AB)  # B button
    m.add_cylinder_x(-0.98, -1.28, -1.96, -1.60, 0.46, 10, UV_AB)  # A button

    # 3D Select & Start pill buttons
    m.add_box(-1.14, 0.15, -3.72, -0.98, 0.92, -3.44, UV_PILL, UV_PILL)
    m.add_box(-1.14, -0.92, -3.72, -0.98, -0.15, -3.44, UV_PILL, UV_PILL)

    # Cartridge inserted into the back slot (protruding slightly from back/top)
    m.add_box(0.35, -2.15, 1.60, 1.24, 2.15, 5.15, UV_CART, UV_CART)

    if scale != 1.0:
        m.verts = [(x * scale, y * scale, z * scale) for (x, y, z) in m.verts]
    return m


def make_cart_skin(w=256, h=256):
    """Paints a classic fiery Game Boy cartridge texture."""
    buf = bytearray(w * h * 3)

    def fill_rect(x0, y0, x1, y1, col):
        r, g, b = col
        for y in range(max(0, y0), min(h, y1)):
            row = y * w * 3
            for x in range(max(0, x0), min(w, x1)):
                idx = row + x * 3
                buf[idx] = r; buf[idx + 1] = g; buf[idx + 2] = b

    CART_BODY = (138, 140, 148)
    CART_DARK = (96, 98, 106)
    CART_HI = (176, 178, 184)
    FLAME_RED = (225, 42, 24)
    FLAME_ORG = (250, 136, 20)
    FLAME_YEL = (255, 224, 52)
    GOLD = (210, 174, 56)

    fill_rect(0, 0, w, h, CART_BODY)
    # Front face (left half: 0..128)
    # Top grip ridges
    for y in range(14, 62, 10):
        fill_rect(8, y, 120, y + 5, CART_DARK)
        fill_rect(8, y + 5, 120, y + 7, CART_HI)
    # Recessed header pill ("GAME BOY")
    fill_rect(26, 20, 102, 54, (118, 120, 128))
    fill_rect(32, 26, 96, 48, CART_HI)
    # Fiery cartridge artwork sticker label!
    fill_rect(14, 72, 114, 212, (28, 18, 32))
    fill_rect(18, 76, 110, 208, FLAME_RED)
    fill_rect(22, 108, 106, 204, FLAME_ORG)
    fill_rect(30, 146, 98, 198, FLAME_YEL)
    # Pixel flame tips
    for k in range(5):
        fx = 24 + k * 17
        fill_rect(fx, 92 + (k % 2) * 14, fx + 12, 146, FLAME_ORG)
        fill_rect(fx + 3, 118 + (k % 2) * 10, fx + 9, 170, FLAME_YEL)
    # Bottom gold connector pins
    for k in range(10):
        fill_rect(16 + k * 10, 228, 22 + k * 10, 250, GOLD)

    # Right half (128..256): side/back casing
    fill_rect(128, 0, 256, 256, CART_DARK)
    fill_rect(136, 12, 248, 244, CART_BODY)
    fill_rect(152, 86, 232, 176, (112, 114, 122))
    return buf


def build_cart_mesh(scale=1.0):
    """Builds a 3D Game Boy cartridge projectile (flies along +X, flat face facing +Z/-Z or forward)."""
    m = MeshBuilder()
    UV_FRONT = (0.01, 0.01, 0.49, 0.99)
    UV_SIDE = (0.52, 0.02, 0.98, 0.98)

    # Classic cartridge dimensions (centered at origin): ~5.6 x 6.4 x 0.9
    m.add_box(-0.45, -2.8, -3.2, 0.45, 2.8, 3.2, UV_FRONT, UV_SIDE, UV_SIDE, UV_SIDE)
    # Slight raised top grip cap
    m.add_box(-0.52, -2.6, 1.5, 0.52, 2.6, 3.25, UV_SIDE, UV_SIDE)
    # Bottom lip cutout rim
    m.add_box(-0.50, -2.85, -3.25, 0.50, -2.2, 1.5, UV_SIDE, UV_SIDE)
    m.add_box(-0.50, 2.2, -3.25, 0.50, 2.85, 1.5, UV_SIDE, UV_SIDE)

    if scale != 1.0:
        m.verts = [(x * scale, y * scale, z * scale) for (x, y, z) in m.verts]
    return m


def write_png_rgba(path, width, height, rgba_bytes):
    """Writes a minimal valid 32-bit RGBA PNG file using only stdlib zlib."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    def chunk(tag, data):
        return struct.pack('>I', len(data)) + tag + data + struct.pack('>I', zlib.crc32(tag + data) & 0xffffffff)
    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)
        raw.extend(rgba_bytes[y * stride:(y + 1) * stride])
    ihdr = struct.pack('>IIBBBBB', width, height, 8, 6, 0, 0, 0)
    png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', ihdr) + chunk(b'IDAT', zlib.compress(bytes(raw), 9)) + chunk(b'IEND', b'')
    with open(path, 'wb') as f:
        f.write(png)


def make_gameboy_hud_icon(w=64, h=64):
    """Creates a crisp 64x64 RGBA DMG-01 Game Boy HUD inventory icon."""
    buf = bytearray(w * h * 4)
    def fill(x0, y0, x1, y1, col):
        r, g, b, a = col
        for y in range(max(0, y0), min(h, y1)):
            for x in range(max(0, x0), min(w, x1)):
                i = (y * w + x) * 4
                buf[i] = r; buf[i + 1] = g; buf[i + 2] = b; buf[i + 3] = a

    # Subtle dark outline + classic DMG-01 body (centered in 64x64)
    fill(14, 4, 50, 60, (24, 24, 28, 255))
    fill(16, 6, 48, 58, (198, 196, 184, 255))
    # Rounded bottom-right corner notch (iconic DMG-01 silhouette)
    fill(45, 55, 50, 60, (0, 0, 0, 0))
    fill(44, 54, 46, 56, (24, 24, 28, 255))
    # Shell shading rim
    fill(45, 6, 48, 54, (164, 162, 150, 255))
    fill(16, 55, 44, 58, (164, 162, 150, 255))
    # Charcoal screen bezel + top magenta/blue accent stripes
    fill(18, 9, 46, 33, (78, 82, 96, 255))
    fill(19, 10, 45, 11, (186, 36, 90, 255))
    fill(19, 12, 45, 13, (52, 58, 146, 255))
    # Glowing green/teal retro LCD screen with mini pixel mountain/sun icon
    fill(23, 14, 43, 30, (28, 44, 34, 255))
    fill(24, 15, 42, 29, (118, 178, 72, 255))
    fill(24, 23, 42, 29, (46, 98, 52, 255))
    fill(27, 20, 33, 24, (46, 98, 52, 255))
    fill(35, 17, 39, 21, (240, 236, 120, 255))
    # Glowing red battery LED
    fill(20, 19, 22, 21, (255, 48, 48, 255))
    # Dark cross D-pad
    fill(22, 37, 26, 49, (34, 36, 42, 255))
    fill(18, 41, 30, 45, (34, 36, 42, 255))
    # Magenta B & A buttons
    fill(34, 43, 39, 48, (192, 32, 92, 255))
    fill(40, 39, 45, 44, (192, 32, 92, 255))
    # Select / Start pills
    fill(26, 51, 31, 53, (108, 110, 120, 255))
    fill(33, 51, 38, 53, (108, 110, 120, 255))
    return bytes(buf)


def main():
    root = os.path.join(os.path.dirname(__file__), '..', '..', 'assets', 'gameboy')
    progs = os.path.join(root, 'progs')
    gfx = os.path.join(root, 'gfx')

    # 1. v_gameboy.mdl (viewmodel with 5 frames: 0=idle, 1..4=cartridge throw kickback)
    gb_skin = make_gameboy_skin(512, 512)
    v_mesh = build_gameboy_mesh(scale=1.0)
    v_frames = [v_mesh.verts]
    kicks = [(1.2, 0.0, 0.6), (2.2, 0.0, 1.0), (1.4, 0.0, 0.5), (0.4, 0.0, 0.1)]
    for (kx, ky, kz) in kicks:
        v_frames.append([(x + kx, y + ky, z + kz) for (x, y, z) in v_mesh.verts])
    write_mdl(os.path.join(progs, 'v_gameboy.mdl'), v_mesh, v_frames, 512, 512, gb_skin)

    # 2. g_gameboy.mdl (world pickup model, larger & standing upright)
    g_mesh = build_gameboy_mesh(scale=2.2)
    write_mdl(os.path.join(progs, 'g_gameboy.mdl'), g_mesh, [g_mesh.verts], 512, 512, gb_skin)

    # 3. p_gameboy_cart.mdl (flaming Game Boy cartridge projectile)
    cart_skin = make_cart_skin(256, 256)
    c_mesh = build_cart_mesh(scale=1.6)
    write_mdl(os.path.join(progs, 'p_gameboy_cart.mdl'), c_mesh, [c_mesh.verts], 256, 256, cart_skin)

    # 4. gfx/p8_white.png (4x4 pure white texture for crisp vertex-colored R_BeginPolygon screen quads)
    write_png(os.path.join(gfx, 'p8_white.png'), 4, 4, bytes([255] * (4 * 4 * 3)))
    print(f'wrote {os.path.join(gfx, "p8_white.png")}')

    # 5. gfx/quake/inv_gameboy.png (64x64 RGBA HUD inventory icon)
    icon_path = os.path.join(gfx, 'quake', 'inv_gameboy.png')
    write_png_rgba(icon_path, 64, 64, make_gameboy_hud_icon(64, 64))
    print(f'wrote {icon_path}')


if __name__ == '__main__':
    main()
