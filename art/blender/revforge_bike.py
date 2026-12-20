"""REVFORGE supersport, rebuilt from the measured side view (proportions only, no badges)."""

import math

from mathutils import Matrix, Vector

import revforge_bikekit as K

FRONT_AXLE, REAR_AXLE = 0.685, -0.685
FRONT_RADIUS, REAR_RADIUS = 0.30, 0.315
RIM_RADIUS = 0.226
RAKE = math.radians(23.5)
FORK_X = 0.105
FORK_U = Vector((0.0, -math.sin(RAKE), math.cos(RAKE)))  # Up the fork
FORK_N = Vector((0.0, math.cos(RAKE), math.sin(RAKE)))  # Forward of the fork


def ForkPoint(distance, x=0.0, forward=0.0):
    p = Vector((x, FRONT_AXLE, FRONT_RADIUS)) + FORK_U * distance + FORK_N * forward
    return tuple(p)


# ---------------------------------------------------------------------------------------------
# Traced outlines, (y, z) in metres. 'c' marks a hard corner.

FAIRING = [
    (0.166, 0.792, "c"), (0.25, 0.815), (0.335, 0.83, "c"), (0.39, 0.812), (0.50, 0.808), (0.59, 0.815), (0.625, 0.84, "c"),
    (0.605, 0.91), (0.55, 0.99), (0.48, 1.012), (0.41, 1.025, "c"), (0.393, 1.055, "c"),
    (0.47, 1.045), (0.55, 1.01), (0.60, 0.985), (0.66, 0.92), (0.72, 0.855), (0.78, 0.80, "c"),
    (0.75, 0.72, "c"), (0.65, 0.69), (0.575, 0.655, "c"),
    (0.54, 0.59), (0.47, 0.52), (0.425, 0.47), (0.412, 0.42), (0.40, 0.30), (0.385, 0.185), (0.366, 0.166, "c"),
    (0.0, 0.163), (-0.32, 0.165, "c"), (-0.383, 0.216, "c"),
    (-0.2, 0.30), (-0.116, 0.33), (0.004, 0.36, "c"), (0.136, 0.46, "c"), (0.065, 0.57), (0.01, 0.625, "c"),
    (0.06, 0.70, "c"),
]
VENT_LOW = [(0.268, 0.414), (0.30, 0.423), (0.30, 0.258), (0.21, 0.312)]
VENT_HIGH = [(0.30, 0.625), (0.46, 0.68), (0.435, 0.635), (0.385, 0.565), (0.345, 0.515), (0.30, 0.50), (0.325, 0.545), (0.345, 0.59)]
BLUE_A = [(0.166, 0.84), (0.33, 0.80), (0.5, 0.77), (0.62, 0.74), (0.69, 0.715), (0.65, 0.685), (0.575, 0.655), (0.54, 0.59), (0.53, 0.555), (0.40, 0.56), (0.45, 0.63), (0.47, 0.69), (0.30, 0.63), (0.225, 0.745), (0.19, 0.80)]
BLUE_B = [(0.225, 0.745), (0.30, 0.63), (0.30, 0.60)]
WHITE_A = [(0.10, 0.752), (0.222, 0.745), (0.30, 0.60), (0.335, 0.50), (0.29, 0.50), (0.20, 0.62)]
WHITE_B = [(0.345, 0.50), (0.47, 0.53), (0.53, 0.555), (0.40, 0.56), (0.36, 0.52)]
HEADLIGHT_LIP = [(0.762, 0.752), (0.705, 0.748), (0.683, 0.776), (0.675, 0.770), (0.699, 0.735), (0.758, 0.737)]
HEADLIGHT = [(0.670, 0.826), (0.765, 0.803), (0.772, 0.79), (0.760, 0.75), (0.705, 0.746), (0.682, 0.775), (0.672, 0.80)]
NAVY = [(0.33, 0.80), (0.5, 0.77), (0.62, 0.74), (0.69, 0.715), (0.65, 0.685), (0.56, 0.705), (0.42, 0.74), (0.30, 0.775)]

TANK_BLUE = [(-0.2, 0.80), (-0.1, 0.805), (0.02, 0.862), (0.166, 0.84), (0.166, 0.79), (0.03, 0.822), (-0.03, 0.80), (-0.1, 0.775), (-0.2, 0.77)]
TANK_WHITE = [(-0.2, 0.812), (-0.1, 0.817), (0.02, 0.876), (0.166, 0.853), (0.166, 0.84), (0.02, 0.862), (-0.1, 0.805), (-0.2, 0.80)]
TAIL_BLUE = [(-0.82, 0.958), (-0.70, 0.928), (-0.60, 0.898), (-0.555, 0.865), (-0.525, 0.83), (-0.56, 0.825), (-0.62, 0.862), (-0.70, 0.905)]
TAIL_WHITE = [(-0.86, 0.975), (-0.70, 0.94), (-0.59, 0.908), (-0.60, 0.898), (-0.70, 0.928), (-0.82, 0.958)]
TAIL = [
    (-0.19, 0.79, "c"), (0.02, 0.745, "c"), (-0.205, 0.60, "c"), (-0.30, 0.672), (-0.39, 0.72), (-0.5, 0.753),
    (-0.57, 0.816), (-0.62, 0.858), (-0.686, 0.90), (-0.80, 0.935), (-0.90, 0.975), (-0.935, 0.975, "c"),
    (-0.95, 1.015, "c"), (-0.86, 1.0, "c"), (-0.86, 0.985, "c"), (-0.70, 0.96), (-0.58, 0.94, "c"), (-0.565, 0.93),
    (-0.51, 0.865, "c"), (-0.5, 0.79, "c"), (-0.35, 0.772), (-0.2, 0.765, "c"),
]
TAIL_TOP = K.Curve([(-0.952, 1.015), (-0.86, 1.003), (-0.80, 0.993), (-0.70, 0.977), (-0.58, 0.952), (-0.565, 0.935), (-0.51, 0.865), (-0.495, 0.80), (-0.35, 0.775), (-0.2, 0.768), (-0.19, 0.79), (0.02, 0.748)])
TAIL_BOTTOM = K.Curve([(-0.952, 0.985), (-0.90, 0.975), (-0.80, 0.935), (-0.686, 0.90), (-0.62, 0.858), (-0.57, 0.816), (-0.5, 0.753), (-0.39, 0.72), (-0.30, 0.672), (-0.205, 0.60), (-0.1, 0.672), (0.02, 0.742)])
UNDERTRAY = [(-0.93, 0.955), (-0.93, 0.875), (-0.76, 0.868), (-0.62, 0.822), (-0.50, 0.755), (-0.57, 0.83), (-0.686, 0.91), (-0.80, 0.945)]
COWL_LINING = [(0.335, 0.82), (0.59, 0.805), (0.63, 0.84), (0.61, 0.91), (0.555, 0.995), (0.41, 1.03), (0.40, 0.95), (0.36, 0.90)]
REAR_INNER = [(-0.355, 0.63), (-0.21, 0.64), (-0.21, 0.33), (-0.355, 0.33)]
PEG_BRACKET = [(-0.566, 0.666), (-0.545, 0.682), (-0.32, 0.692), (-0.31, 0.668), (-0.47, 0.635), (-0.505, 0.585), (-0.53, 0.60)]
PEG_BRACKET_HOLE = [(-0.535, 0.662), (-0.40, 0.668), (-0.48, 0.648), (-0.515, 0.625)]
FRAME = [(0.166, 0.792), (0.028, 0.822), (-0.03, 0.76), (-0.215, 0.63), (-0.225, 0.33), (-0.10, 0.33), (-0.10, 0.58), (0.0, 0.63), (0.076, 0.696)]
SWINGARM = [(-0.24, 0.50), (-0.36, 0.535), (-0.60, 0.415), (-0.735, 0.35), (-0.745, 0.265), (-0.66, 0.255), (-0.45, 0.30), (-0.28, 0.36), (-0.20, 0.42)]
SWINGARM_HOLE = [(-0.565, 0.372), (-0.50, 0.408), (-0.425, 0.435), (-0.395, 0.412), (-0.42, 0.372), (-0.50, 0.348)]
HEEL_PLATE = [(-0.35, 0.51), (-0.30, 0.52), (-0.24, 0.44), (-0.17, 0.41), (-0.17, 0.385), (-0.26, 0.37), (-0.30, 0.33), (-0.335, 0.36), (-0.31, 0.44)]
FENDER_LEG = [(0.60, 0.585), (0.665, 0.60), (0.742, 0.565), (0.738, 0.44), (0.724, 0.335), (0.694, 0.322), (0.650, 0.437), (0.606, 0.511)]

# Widths. The fairing is one surface x = FairingWidth(y, z): a plan taper along y, a belly-to-shoulder
# profile in z, and above the shoulder line a superellipse crown that closes over the nose under the screen.
_fairY = K.Curve([(-0.40, 0.72), (-0.25, 0.9), (-0.05, 1.0), (0.30, 1.0), (0.45, 0.98), (0.58, 0.94), (0.66, 0.88), (0.72, 0.78), (0.755, 0.62), (0.775, 0.40), (0.79, 0.08)])
_fairZ = K.Curve([(0.16, 0.135), (0.24, 0.165), (0.36, 0.205), (0.50, 0.23), (0.68, 0.232), (0.80, 0.225), (1.2, 0.225)])
CROWN_TOP = K.Curve([(0.39, 1.13), (0.445, 1.12), (0.52, 1.09), (0.60, 1.0), (0.68, 0.915), (0.775, 0.815), (0.79, 0.80)])
COWL_TOP = K.Curve([(0.393, 1.055), (0.47, 1.045), (0.55, 1.01), (0.60, 0.985), (0.66, 0.92), (0.72, 0.855), (0.78, 0.80)])
CROWN_BASE = K.Curve([(0.39, 0.80), (0.60, 0.80), (0.70, 0.76), (0.79, 0.74)])
CROWN_EX, CROWN_EZ = 2.5, 2.2


CREASE_W = K.Curve([(0.39, 0.115), (0.45, 0.135), (0.52, 0.155), (0.60, 0.175), (0.66, 0.19), (0.70, 0.165), (0.74, 0.12), (0.77, 0.065), (0.79, 0.02)])
HOOD_RISE = K.Curve([(0.39, 0.085), (0.45, 0.075), (0.52, 0.055), (0.60, 0.04), (0.70, 0.032), (0.76, 0.02), (0.79, 0.006)])
SHOULDER = 0.80
PAD = [(0.012, 0.628), (0.10, 0.728), (0.205, 0.722), (0.135, 0.615), (0.085, 0.585)]


def _segDist(p, a, b):
    ax, ay = a
    bx, by = b
    dx, dy = bx - ax, by - ay
    t = min(max(((p[0] - ax) * dx + (p[1] - ay) * dy) / (dx * dx + dy * dy), 0.0), 1.0)
    return math.hypot(p[0] - ax - t * dx, p[1] - ay - t * dy)


def _edgeDist(p, poly):
    return min(_segDist(p, poly[i], poly[(i + 1) % len(poly)]) for i in range(len(poly)))


def FairingWidth(y, z):
    w = _fairY(y) * _fairZ(z)
    if y > 0.36 and z > SHOULDER:
        # Cowl sides lean in from the shoulder to the crease where the screen and hood start
        top = COWL_TOP(max(y, 0.393))
        s = min(max((z - SHOULDER) / max(top - SHOULDER, 0.02), 0.0), 1.0)
        fade = min((y - 0.36) / 0.06, 1.0)
        w += (min(CREASE_W(y), w) - w) * fade * s ** 1.4
    if K.Inside((y, z), PAD):
        # Raised facet behind the white stripe
        w += 0.007 * min(_edgeDist((y, z), PAD) / 0.012, 1.0)
    if y < 0.44:
        # Belly line: the lower fairing steps in under a crease
        w -= 0.016 * min(max((0.475 - z) / 0.018, 0.0), 1.0) * min(max((0.44 - y) / 0.03, 0.0), 1.0)
    if 0.15 < y < 0.66:
        # Shoulder crease along the top of the colour band
        line = 0.84 - 0.231 * (y - 0.17)
        w -= 0.010 * min(max((z - line) / 0.014, 0.0), 1.0)
    if y > 0.60 and z < 0.87:
        # Headlight face: below the brow the plan pinches toward the narrow centre intake at the leading edge
        edge = 0.75 + 0.03 * min(max((z - 0.72) / 0.08, 0.0), 1.6)
        pinch = 0.024 + 0.024 * min(max((z - 0.72) / 0.08, 0.0), 1.0) + 1.55 * max(edge - y, 0.0)
        blend = min(max((0.87 - z) / 0.05, 0.0), 1.0)
        w = min(w, pinch * blend + w * (1 - blend))
        if K.Inside((y, z), HEADLIGHT):
            # Lens sits back under the brow
            w -= 0.013 * min(_edgeDist((y, z), HEADLIGHT) / 0.007, 1.0)
        else:
            # Brow: a ridge along the top edge of the lens
            d = _segDist((y, z), HEADLIGHT[0], HEADLIGHT[1])
            if z > 0.79 and d < 0.016:
                w += 0.006 * (1 - d / 0.016) ** 0.7
    return w


def HoodArc(y, share, outer=4, inner=12):
    """Arc across the bike between the cowl creases at station y: (right strip, centre, left strip)."""
    zc = COWL_TOP(y)
    w = min(CREASE_W(y), _fairY(y) * _fairZ(zc))
    rise = HOOD_RISE(y)

    def At(u):
        return (w * u, y + 0.02 * (1 - abs(u) ** 2), zc + rise * (1 - abs(u) ** 2.4))
    right = [At(1 - (1 - share) * i / outer) for i in range(outer + 1)]
    centre = [At(share - 2 * share * i / inner) for i in range(inner + 1)]
    left = [At(-share - (1 - share) * i / outer) for i in range(outer + 1)]
    return right, centre, left


_tailY = K.Curve([(-0.955, 0.055), (-0.93, 0.085), (-0.85, 0.112), (-0.70, 0.13), (-0.55, 0.145), (-0.40, 0.155), (-0.20, 0.165), (0.02, 0.17)])


def TailWidth(y, z):
    # Tucks in toward the underside
    tuck = min(max((z - 0.60) / 0.2, 0.0), 1.0)
    return _tailY(y) * (0.9 + 0.1 * tuck)


tankTop = K.Curve([(-0.195, 0.80), (-0.185, 0.85), (-0.16, 0.888), (-0.11, 0.938), (-0.05, 0.97), (0.0, 0.985), (0.05, 0.985), (0.15, 0.967), (0.25, 0.945), (0.33, 0.925), (0.345, 0.90)])
tankW = K.Curve([(-0.195, 0.08), (-0.16, 0.135), (-0.10, 0.17), (0.0, 0.195), (0.12, 0.205), (0.24, 0.19), (0.31, 0.16), (0.345, 0.12)])


def _superX(z, w, zb, zt, top, bottom, shoulder):
    zc = zb + (zt - zb) * shoulder
    e = top if z >= zc else bottom
    h = (zt - zc) if z >= zc else (zc - zb)
    s = min(abs(z - zc) / max(h, 1e-5), 1.0)
    return w * max(1.0 - s ** e, 0.0) ** (1.0 / e)


def TankX(y, z):
    knee = min(max((0.12 - y) / 0.28, 0.0), 1.0)
    return _superX(z, tankW(y), 0.76, tankTop(y), 2.6, 3.0 - 1.6 * knee, 0.52 + 0.22 * knee) + 0.0015


def TailX(y, z):
    zb, zt = TAIL_BOTTOM(y), TAIL_TOP(y)
    return _superX(z, max(_tailY(y), 0.01), zb, max(zt, zb + 0.006), 4.5, 2.6, 0.55) + 0.003


# ---------------------------------------------------------------------------------------------


def BuildBody(col):
    parts = []
    # One mesh per side keeps each under the game importer's triangle limit
    for side, tag in ((1, "R"), (-1, "L")):
        parts.append(K.SidePanel("Fairing" + tag, K.Mixed(FAIRING, 0.012), FairingWidth, "Paint", col, holes=[VENT_LOW, K.Smooth(VENT_HIGH, 0.012, closed=True)], lip=0.014, roll=0.022, res=0.0085, regions=[(NAVY, "PaintNavy"), (BLUE_A, "PaintBlue"), (BLUE_B, "PaintBlue"), (WHITE_A, "PaintWhite"), (WHITE_B, "PaintWhite"), (HEADLIGHT, "Lens"), (HEADLIGHT_LIP, "Plastic")], sides=(side,)))
    rings = []
    for i in range(81):
        y = -0.952 + 0.97 * i / 80
        zb, zt = TAIL_BOTTOM(y), TAIL_TOP(y)
        rings.append(K.SuperRing(y, max(_tailY(y), 0.01), zb, max(zt, zb + 0.006), count=48, top=4.5, bottom=2.6, shoulder=0.55))
    parts.append(K.Loft("Tail", rings, "Paint", col))
    parts.append(K.SidePanel("TailStripe", TAIL_BLUE, TailX, "PaintBlue", col, lip=0.0, res=0.008))
    parts.append(K.SidePanel("TailPin", TAIL_WHITE, TailX, "PaintWhite", col, lip=0.0, res=0.008))
    parts.append(K.SidePanel("Undertray", K.Smooth(UNDERTRAY, 0.01, closed=True), lambda y, z: 0.07, "Plastic", col, lip=0.03, res=0.01))
    # Inner panels: shelf under the tank edge, cockpit floor and lining
    parts.append(K.Sweep("Shelf", [(0.10, 0.775), (0.25, 0.80), (0.335, 0.815), (0.59, 0.80), (0.63, 0.83)], lambda t, s: K.Arch(0.17, 0.0, 4), "Plastic", col))

    # Screen and hood: arcs between the cowl creases. Clear screen up top, painted hood with a centre stripe below
    screenShare = K.Curve([(0.40, 0.97), (0.52, 0.95), (0.60, 0.88), (0.66, 0.70)])
    stripeShare = K.Curve([(0.64, 0.50), (0.70, 0.38), (0.76, 0.30), (0.79, 0.30)])
    upper = [HoodArc(0.40 + 0.25 * i / 30, screenShare(0.40 + 0.25 * i / 30)) for i in range(31)]
    lower = [HoodArc(0.65 + 0.137 * i / 20, stripeShare(0.65 + 0.137 * i / 20)) for i in range(21)]
    parts.append(K.Loft("Screen", [arc[1] for arc in upper], "Glass", col, closed=False))
    parts.append(K.Loft("CowlRight", [arc[0] for arc in upper], "Paint", col, closed=False))
    parts.append(K.Loft("CowlLeft", [arc[2] for arc in upper], "Paint", col, closed=False))
    parts.append(K.Loft("HoodStripe", [[(x, y, z + 0.0016) for x, y, z in arc[1]] for arc in lower], "PaintNavy", col, closed=False))
    pins = [HoodArc(0.65 + 0.137 * i / 20, stripeShare(0.65 + 0.137 * i / 20) + 0.07) for i in range(21)]
    parts.append(K.Loft("HoodPin", [[(x, y, z + 0.0008) for x, y, z in arc[1]] for arc in pins], "PaintWhite", col, closed=False))
    # Intake mouth reaching up into the hood, with the painted beak between its two peaks
    for side in (1, -1):
        mouth = []
        for i in range(13):
            t = i / 12
            ys = 0.752 + 0.037 * t
            zc, rise = COWL_TOP(ys), HOOD_RISE(ys)
            w = min(CREASE_W(ys), _fairY(ys) * _fairZ(zc))
            inner = max(0.03 * (1 - t / 0.85), 0.0015)
            outer = min(0.03 + 0.024 * t ** 0.6, w * 0.97)
            inner = min(inner, outer - 0.001)
            row = []
            for j in range(5):
                u = side * (inner + (outer - inner) * j / 4) / w
                row.append((w * u, ys + 0.02 * (1 - u * u), zc + rise * (1 - abs(u) ** 2.4) + 0.0026))
            mouth.append(row)
        parts.append(K.Loft("IntakeTop", mouth, "Plastic", col, closed=False))
    parts.append(K.Loft("HoodRight", [arc[0] for arc in lower], "Paint", col, closed=False))
    parts.append(K.Loft("HoodLeft", [arc[2] for arc in lower], "Paint", col, closed=False))
    # Chin under the nose and the belly pan floor
    parts.append(K.Sweep("NoseIntake", [(0.786, 0.803), (0.771, 0.76), (0.756, 0.716)], lambda t, s: K.Arch(0.052 - 0.02 * t, 0.024 - 0.006 * t, 10), "Plastic", col))
    parts.append(K.Sweep("Beak", [(0.789, 0.806), (0.785, 0.787), (0.778, 0.768)], lambda t, s: K.Arch(0.012 * (1 - t) ** 1.3 + 0.0015, 0.003, 4), "Paint", col))
    chin = K.Curve([(0.0, 0.75), (0.49, 0.65), (1.0, 0.575)])
    chinZ = K.Curve([(0.0, 0.72), (0.49, 0.69), (1.0, 0.655)])
    parts.append(K.Sweep("Chin", [(0.75, 0.72), (0.65, 0.69), (0.575, 0.655)], lambda t, s: K.Arch(max(FairingWidth(chin(t), chinZ(t)), 0.01), 0.0, 8), "Paint", col))
    # Mouth: the fairing's front edge returns inward below the chin, hiding most of the radiator
    mouthEdge = K.Smooth([(0.575, 0.655), (0.54, 0.59), (0.47, 0.52), (0.425, 0.47), (0.412, 0.42), (0.405, 0.34)], 0.02)
    for side in (1, -1):
        rows = []
        for i, (y, z) in enumerate(mouthEdge):
            t = i / (len(mouthEdge) - 1)
            w = FairingWidth(y - 0.012, z)
            depth = 0.085 - 0.04 * t
            rows.append([(side * (w - 0.001 - depth * u), y - 0.012 - 0.03 * u * u, z) for u in (0.0, 0.2, 0.45, 0.72, 1.0)])
        parts.append(K.Loft("MouthLip", rows, "Paint", col, closed=False))
    bellyPath = [(-0.383, 0.216), (-0.32, 0.165), (0.0, 0.163), (0.366, 0.166), (0.385, 0.185)]
    parts.append(K.Sweep("Belly", bellyPath, lambda t, s: K.Arch(FairingWidth(-0.383 + 0.768 * t, 0.166), 0.0, 8), "Paint", col))

    # Tank
    rings = []
    n = 44
    for i in range(n + 1):
        y = -0.195 + 0.54 * i / n
        knee = min(max((0.12 - y) / 0.28, 0.0), 1.0)  # 0 at the front, 1 at the seat
        rings.append(K.SuperRing(y, tankW(y), 0.76, tankTop(y), count=32, top=2.6, bottom=3.0 - 1.6 * knee, shoulder=0.52 + 0.22 * knee))
    parts.append(K.Loft("Tank", rings, "Paint", col))
    parts.append(K.SidePanel("TankStripe", TANK_BLUE, TankX, "PaintBlue", col, lip=0.0, res=0.008))
    parts.append(K.SidePanel("TankPin", TANK_WHITE, TankX, "PaintWhite", col, lip=0.0, res=0.008))

    parts.append(K.Lathe("FuelCapCore", [(0.002, 0.0), (0.0055, 0.004), (0.0055, 0.027), (0.002, 0.029)], (0, 0), "Metal", col, segments=28))
    parts[-1].matrix_world = Matrix.Translation((0, 0.17, 0.966)) @ Matrix.Rotation(math.radians(-8), 4, "X") @ Matrix.Rotation(math.radians(90), 4, "Y")
    parts.append(K.Lathe("FuelCap", [(0.0, 0.027), (0.004, 0.029), (0.0045, 0.043), (0.0, 0.047)], (0, 0), "Metal", col, segments=32))
    cap = parts[-1]
    cap.matrix_world = Matrix.Translation((0, 0.17, 0.966)) @ Matrix.Rotation(math.radians(-8), 4, "X") @ Matrix.Rotation(math.radians(90), 4, "Y")
    capFrame = cap.matrix_world.copy()
    for k in range(7):
        a = 2 * math.pi * (k + 0.5) / 7
        bolt = K.Tube("FuelCapBolt", [(0.003, 0.037 * math.cos(a), 0.037 * math.sin(a)), (0.0062, 0.037 * math.cos(a), 0.037 * math.sin(a))], 0.0035, "Frame", col, segments=8)
        bolt.matrix_world = capFrame
        parts.append(bolt)
    flap = K.Box("FuelCapFlap", (0.0055, 0.0, 0.006), (0.003, 0.03, 0.022), "Frame", col, bevel=0.001)
    flap.matrix_world = capFrame
    parts.append(flap)
    for side in (1, -1):
        sx = FairingWidth(0.665, 0.85)
        parts.append(K.Tube("SignalStalk", [(side * (sx - 0.015), 0.665, 0.85), (side * (sx + 0.03), 0.662, 0.852)], 0.007, "Plastic", col, segments=10))
        parts.append(K.Ellipsoid("Signal", (side * (sx + 0.05), 0.662, 0.853), (0.03, 0.02, 0.013), "Amber", col, power=2.6))
        for ly, lz, lr in ((0.738, 0.781, 0.011), (0.712, 0.79, 0.009)):
            parts.append(K.Ellipsoid("HeadlightLed", (side * (FairingWidth(ly, lz) - 0.004), ly, lz), (lr, lr, lr), "Chrome", col, power=2.0))
    # Seats
    seatPath = [(-0.195, 0.823), (-0.25, 0.825), (-0.35, 0.835), (-0.45, 0.852), (-0.515, 0.868)]
    seatW = K.Curve([(0.0, 0.10), (0.3, 0.125), (0.7, 0.155), (1.0, 0.15)])

    def SeatSection(t, s):
        w = seatW(t)
        return [(-w, 0.065), (-w, 0.02), (-w * 0.85, 0.0), (-w * 0.4, -0.006), (w * 0.4, -0.006), (w * 0.85, 0.0), (w, 0.02), (w, 0.065)]
    parts.append(K.Sweep("Seat", seatPath, SeatSection, "Seat", col, closed=True, caps=True))
    pillionPath = [(-0.865, 0.99), (-0.80, 0.982), (-0.70, 0.968), (-0.59, 0.948), (-0.572, 0.935)]  # Runs forward so the pad builds upward
    pw = K.Curve([(0.0, 0.085), (0.5, 0.108), (1.0, 0.115)])

    def PillionSection(t, s):
        w = pw(t)
        return [(-0.5 * w, 0.027), (-0.85 * w, 0.02), (-w, 0.008), (-w, -0.012), (-w * 0.7, 0.0), (w * 0.7, 0.0), (w, -0.012), (w, 0.008), (0.85 * w, 0.02), (0.5 * w, 0.027), (0, 0.03)]
    parts.append(K.Sweep("Pillion", pillionPath, PillionSection, "Seat", col, closed=True, caps=True))
    parts.append(K.Box("TailLight", (0, -0.948, 0.992), (0.11, 0.012, 0.03), "TailLight", col))
    return parts


def BuildChassis(col):
    parts = []
    parts.append(K.SidePanel("Frame", FRAME, lambda y, z: 0.15, "Frame", col, lip=0.035, res=0.02))
    parts.append(K.SidePanel("Swingarm", K.Smooth(SWINGARM, 0.012, closed=True), lambda y, z: 0.145, "Frame", col, holes=[K.Smooth(SWINGARM_HOLE, 0.01, closed=True)], lip=0.04, roll=0.012, res=0.014))
    parts.append(K.SidePanel("RearInner", REAR_INNER, lambda y, z: 0.07, "Plastic", col, lip=0.07, res=0.03))
    parts.append(K.SidePanel("Subframe", [(-0.56, 0.75), (-0.33, 0.70), (-0.25, 0.62), (-0.40, 0.60), (-0.52, 0.66)], lambda y, z: 0.10, "Plastic", col, lip=0.02, res=0.02))
    parts.append(K.SidePanel("PegBracket", PEG_BRACKET, lambda y, z: 0.15, "Metal", col, holes=[PEG_BRACKET_HOLE], lip=0.012, res=0.01))
    for side in (1, -1):
        parts.append(K.Tube("PillionPeg", [(side * 0.15, -0.515, 0.60), (side * 0.235, -0.515, 0.60)], 0.011, "Metal", col, segments=10))
    parts.append(K.Tube("Shock", [(0, -0.33, 0.40), (0, -0.25, 0.66)], 0.035, "Gold", col, segments=14))
    parts.append(K.Box("SwingBridge", (0, -0.30, 0.43), (0.25, 0.08, 0.12), "Frame", col, bevel=0.01))
    parts.append(K.SidePanel("HeelPlate", HEEL_PLATE, lambda y, z: 0.168, "Metal", col, lip=0.008, res=0.012))
    for y, z in ((0.115, 0.69), (0.085, 0.59), (0.165, 0.48), (0.37, 0.47), (0.115, 0.30), (-0.12, 0.29), (0.47, 0.80)):
        for side in (1, -1):
            x = FairingWidth(y, z)
            parts.append(K.Tube("FairingBolt", [(side * (x - 0.004), y, z), (side * (x + 0.002), y, z)], 0.007, "Frame", col, segments=8))
    for i in range(3):
        for j in range(3):
            y, z = -0.342 + 0.024 * i + 0.006 * j, 0.458 + 0.022 * j
            if not K.Inside((y, z), HEEL_PLATE):
                continue
            for side in (1, -1):
                parts.append(K.Tube("HeelHole", [(side * 0.1685, y, z), (side * 0.1692, y, z)], 0.006, "Plastic", col, segments=8))
    # Mounts: rearset plates bolt to the frame, pillion peg hangers to the subframe
    for side in (1, -1):
        for y, z in ((-0.19, 0.40), (-0.215, 0.415)):
            parts.append(K.Tube("RearsetMount", [(side * 0.14, y, z), (side * 0.173, y, z)], 0.009, "Metal", col, segments=8))
        for y, z in ((-0.33, 0.681), (-0.515, 0.667)):
            parts.append(K.Tube("HangerMount", [(side * 0.09, y, z), (side * 0.153, y, z)], 0.011, "Metal", col, segments=8))
    for side in (1, -1):
        parts.append(K.Tube("Peg", [(side * 0.165, -0.205, 0.397), (side * 0.25, -0.205, 0.397)], 0.012, "Metal", col, segments=10))
    # Engine
    parts.append(K.Box("Crankcase", (0, 0.0, 0.45), (0.33, 0.34, 0.26), "Engine", col, bevel=0.02))
    parts.append(K.Box("Cylinders", (0, 0.13, 0.62), (0.30, 0.20, 0.26), "Engine", col, rotation=Matrix.Rotation(math.radians(-30), 3, "X"), bevel=0.015))
    parts.append(K.Lathe("ClutchCover", [(0.165, 0.0), (0.185, 0.03), (0.19, 0.075), (0.18, 0.088), (0.16, 0.09)], (0.0, 0.505), "Engine", col, segments=32))
    parts.append(K.Lathe("StatorCover", [(-0.165, 0.0), (-0.185, 0.03), (-0.19, 0.06), (-0.18, 0.07), (-0.16, 0.072)], (0.06, 0.46), "Engine", col, segments=32))
    parts.append(K.Box("Radiator", (0, 0.40, 0.55), (0.34, 0.03, 0.26), "Engine", col, rotation=Matrix.Rotation(math.radians(-18), 3, "X")))
    for x in (-0.105, -0.035, 0.035, 0.105):
        parts.append(K.Tube("Header", [(x, 0.20, 0.62), (x, 0.29, 0.56), (x, 0.31, 0.42), (x * 0.8, 0.24, 0.29), (x * 0.5, 0.08, 0.235), (x * 0.4, -0.12, 0.25), (x * 0.4, -0.22, 0.30)], 0.017, "Metal", col, segments=10, step=0.03))
    parts.append(K.Tube("MidPipe", [(0.05, -0.30, 0.33), (0.06, -0.345, 0.45), (0.06, -0.40, 0.58), (0.04, -0.52, 0.76), (0.0, -0.64, 0.86), (0.0, -0.72, 0.89)], 0.022, "Metal", col, segments=12, step=0.03))
    for side in (1, -1):
        parts.append(K.Tube("RadiatorHose", [(side * 0.12, 0.43, 0.655), (side * 0.125, 0.32, 0.71), (side * 0.12, 0.20, 0.68)], 0.012, "Plastic", col, segments=8, step=0.03))
        parts.append(K.Tube("RadiatorStay", [(side * 0.14, 0.44, 0.44), (side * 0.14, 0.16, 0.42)], 0.007, "Frame", col, segments=6))
    for i in range(7):
        parts.append(K.Box("RadiatorFin", (0, 0.417 + 0.0117 * (i - 3), 0.55 + 0.036 * (i - 3)), (0.33, 0.006, 0.004), "Metal", col, rotation=Matrix.Rotation(math.radians(-18), 3, "X")))
    parts.append(K.Box("Collector", (0.0, -0.27, 0.31), (0.30, 0.16, 0.07), "Metal", col, bevel=0.015))
    parts.append(K.Lathe("ClutchInner", [(0.186, 0.0), (0.198, 0.02), (0.198, 0.048), (0.186, 0.052)], (0.0, 0.505), "Frame", col, segments=24))
    for k in range(8):
        a = 2 * math.pi * k / 8
        c = (0.187, 0.078 * math.cos(a), 0.505 + 0.078 * math.sin(a))
        parts.append(K.Tube("CoverBolt", [c, (c[0] + 0.006, c[1], c[2])], 0.005, "Frame", col, segments=8))
    for y, z in ((-0.165, 0.44), (-0.165, 0.60), (-0.13, 0.36)):
        for side in (1, -1):
            parts.append(K.Tube("FrameBolt", [(side * 0.15, y, z), (side * 0.156, y, z)], 0.009, "Metal", col, segments=10))
    parts.append(K.Box("StandPivot", (-0.155, -0.14, 0.335), (0.03, 0.05, 0.03), "Frame", col, bevel=0.004))
    parts.append(K.Tube("SideStand", [(-0.165, -0.14, 0.33), (-0.19, -0.42, 0.265)], 0.011, "Frame", col, segments=8))
    parts.append(K.Box("ChainGuard", (-0.118, -0.48, 0.475), (0.03, 0.34, 0.02), "Plastic", col, rotation=Matrix.Rotation(math.radians(-24), 3, "X"), bevel=0.005))
    # Under-tail silencer: boxy black can with a polished wedge tip
    rings = []
    for i in range(11):
        t = i / 10
        y = -0.70 - 0.215 * t
        zc = 0.892 + 0.008 * t
        w = 0.082 * (0.7 + 0.3 * min(t * 3, 1.0))
        rings.append(K.SuperRing(y, w, zc - 0.036, zc + 0.04, count=24, top=4.5, bottom=3.5, shoulder=0.5))
    parts.append(K.Loft("Silencer", rings, "Plastic", col))
    rings = []
    for i in range(6):
        t = i / 5
        y = -0.915 - 0.05 * t
        rings.append(K.SuperRing(y, 0.084 - 0.012 * t, 0.862 + 0.025 * t * t, 0.942 - 0.004 * t, count=24, top=4.5, bottom=3.5, shoulder=0.5))
    parts.append(K.Loft("SilencerTip", rings, "Metal", col))
    parts.append(K.Box("SilencerMouth", (0, -0.9655, 0.908), (0.10, 0.003, 0.04), "Plastic", col))
    # Rear hugger
    def Hugger(t, s):
        return K.Arch(0.108, 0.03, 10)
    hug = [(REAR_AXLE + (REAR_RADIUS + 0.03) * math.cos(a), REAR_RADIUS + (REAR_RADIUS + 0.03) * math.sin(a)) for a in [math.radians(d) for d in range(25, 95, 5)]]
    parts.append(K.Sweep("Hugger", list(reversed(hug)), Hugger, "Plastic", col))
    return parts


def BuildFront(col):
    parts = []
    for side in (1, -1):
        x = side * FORK_X
        parts.append(K.Tube("ForkFoot", [ForkPoint(-0.035, x), ForkPoint(0.10, x)], 0.03, "Frame", col, segments=14))
        parts.append(K.Tube("ForkInner", [ForkPoint(0.10, x), ForkPoint(0.32, x)], 0.0215, "Chrome", col, segments=14))
        parts.append(K.Tube("ForkOuter", [ForkPoint(0.30, x), ForkPoint(0.665, x)], 0.028, "Frame", col, segments=16))
        parts.append(K.Tube("ForkCap", [ForkPoint(0.665, x), ForkPoint(0.678, x)], 0.022, "PaintBlue", col, segments=14))
        parts.append(K.Tube("ForkCapNut", [ForkPoint(0.678, x), ForkPoint(0.684, x)], 0.01, "Metal", col, segments=6))
        # Brake disc, carrier and radial caliper
        dx = side * 0.072
        parts.append(K.Lathe("Disc", [(dx - 0.003, 0.108), (dx - 0.003, 0.155), (dx + 0.003, 0.155), (dx + 0.003, 0.108)], (FRONT_AXLE, FRONT_RADIUS), "Disc", col))
        parts.append(K.Lathe("DiscCarrier", [(dx - 0.002, 0.098), (dx - 0.002, 0.11), (dx + 0.002, 0.11), (dx + 0.002, 0.098)], (FRONT_AXLE, FRONT_RADIUS), "Gold", col, segments=32))
        parts.append(K.Lathe("DiscHub", [(dx - 0.002, 0.03), (dx - 0.002, 0.052), (dx + 0.002, 0.052), (dx + 0.002, 0.03)], (FRONT_AXLE, FRONT_RADIUS), "Gold", col, segments=24))
        for k in range(6):
            a = 2 * math.pi * k / 6
            p0 = (dx, FRONT_AXLE + 0.05 * math.cos(a), FRONT_RADIUS + 0.05 * math.sin(a))
            p1 = (dx, FRONT_AXLE + 0.10 * math.cos(a + 0.35), FRONT_RADIUS + 0.10 * math.sin(a + 0.35))
            parts.append(K.Tube("CarrierArm", [p0, p1], 0.007, "Gold", col, segments=6))
        # Drilled-disc look: a ring of dark dots on the outer face
        for k in range(18):
            a = 2 * math.pi * k / 18
            r = 0.125 if k % 2 else 0.142
            c = (dx + side * 0.0034, FRONT_AXLE + r * math.cos(a), FRONT_RADIUS + r * math.sin(a))
            parts.append(K.Tube("DiscHole", [c, (c[0] + side * 0.0004, c[1], c[2])], 0.0055, "Plastic", col, segments=8))
        parts.append(K.Box("CaliperMount", ForkPoint(0.10, side * 0.098, -0.045), (0.03, 0.05, 0.08), "Frame", col, rotation=Matrix.Rotation(RAKE, 3, "X"), bevel=0.006))
        parts.append(K.Box("Caliper", ForkPoint(0.10, side * 0.078, -0.09), (0.045, 0.06, 0.10), "Frame", col, rotation=Matrix.Rotation(RAKE, 3, "X"), bevel=0.008))
        for d in (0.068, 0.132):
            c = Vector(ForkPoint(d, side * 0.097, -0.09))
            parts.append(K.Tube("CaliperBolt", [tuple(c), tuple(c + Vector((side * 0.012, 0, 0)))], 0.009, "Metal", col, segments=8))
        c = Vector(ForkPoint(0.10, side * 0.1, -0.09))
        parts.append(K.Box("CaliperBadge", tuple(c + Vector((side * 0.001, 0, 0))), (0.004, 0.03, 0.05), "Metal", col, rotation=Matrix.Rotation(RAKE, 3, "X"), bevel=0.001))
        parts.append(K.Tube("AxleNut", [(side * 0.12, FRONT_AXLE, FRONT_RADIUS), (side * 0.135, FRONT_AXLE, FRONT_RADIUS)], 0.015, "Frame", col, segments=6))
        r0 = Vector(ForkPoint(0.115, side * 0.112, -0.05))
        parts.append(K.Tube("ForkReflector", [tuple(r0), tuple(r0 + Vector((side * 0.006, 0, 0)))], 0.019, "Amber", col, segments=14))
        for by, bz in ((0.69, 0.42), (0.706, 0.365)):
            parts.append(K.Tube("FenderBolt", [(side * 0.132, by, bz), (side * 0.137, by, bz)], 0.007, "Metal", col, segments=8))
        # Clip-on, grip, lever
        top = Vector(ForkPoint(0.62, x))
        end = Vector((side * 0.335, top.y - 0.075, top.z - 0.035))
        parts.append(K.Tube("Clipon", [tuple(top), tuple(top.lerp(end, 0.45))], 0.012, "Frame", col, segments=10))
        parts.append(K.Tube("Grip", [tuple(top.lerp(end, 0.45)), tuple(end)], 0.017, "Seat", col, segments=12))
        parts.append(K.Tube("BarEnd", [tuple(end), tuple(end + (end - top).normalized() * 0.02)], 0.014, "Metal", col, segments=12))
        parts.append(K.Box("Switchgear", tuple(top.lerp(end, 0.4)), (0.034, 0.042, 0.04), "Plastic", col, bevel=0.006))
        l0 = top.lerp(end, 0.4) + Vector((0, 0.04, 0.0))
        parts.append(K.Tube("Lever", [tuple(top.lerp(end, 0.4)), tuple(l0), tuple(end + Vector((0, 0.055, 0.0)))], 0.006, "Metal", col, segments=8))
        # Mirror
        base = Vector((side * 0.145, 0.615, 0.975))
        head = Vector((side * 0.29, 0.585, 1.045))
        parts.append(K.Tube("MirrorStalk", [tuple(base), tuple(base.lerp(head, 0.5) + Vector((0, 0, 0.015))), tuple(head)], 0.008, "Plastic", col, segments=8, step=0.03))
        parts.append(K.Ellipsoid("Mirror", tuple(head + Matrix.Rotation(side * math.radians(-42), 3, "Z") @ Vector((side * 0.06, 0, 0))), (0.085, 0.022, 0.047), "Plastic", col, power=3.2, rotation=Matrix.Rotation(side * math.radians(-42), 3, "Z")))
        back = Matrix.Rotation(side * math.radians(-42), 3, "Z") @ Vector((0, -0.013, 0))
        parts.append(K.Ellipsoid("MirrorGlass", tuple(head + Matrix.Rotation(side * math.radians(-42), 3, "Z") @ Vector((side * 0.06, 0, 0)) + back), (0.074, 0.012, 0.038), "Chrome", col, power=3.2, rotation=Matrix.Rotation(side * math.radians(-42), 3, "Z")))
    parts.append(K.Tube("Axle", [(-0.12, FRONT_AXLE, FRONT_RADIUS), (0.12, FRONT_AXLE, FRONT_RADIUS)], 0.012, "Metal", col, segments=12))
    parts.append(K.Box("LowerClamp", ForkPoint(0.44), (0.27, 0.07, 0.035), "Frame", col, rotation=Matrix.Rotation(RAKE, 3, "X"), bevel=0.008))
    parts.append(K.Box("TopClamp", ForkPoint(0.645), (0.27, 0.075, 0.022), "Frame", col, rotation=Matrix.Rotation(RAKE, 3, "X"), bevel=0.006))
    parts.append(K.Tube("SteeringStem", [ForkPoint(0.42, 0, -0.03), ForkPoint(0.66, 0, -0.03)], 0.028, "Frame", col, segments=14))
    parts.append(K.Ellipsoid("CockpitFill", (0, 0.45, 0.85), (0.14, 0.15, 0.075), "Plastic", col, power=2.6))
    parts.append(K.Box("DashStay", (0, 0.50, 0.90), (0.07, 0.06, 0.09), "Plastic", col, bevel=0.008))
    for side in (1, -1):
        parts.append(K.Tube("Hose", [(side * 0.14, 0.44, 0.875), (side * 0.15, 0.50, 0.93), (side * 0.135, 0.55, 0.88), (side * 0.12, 0.50, 0.79), (side * 0.112, 0.485, 0.77)], 0.006, "Plastic", col, segments=6, step=0.03))
    parts.append(K.Box("Dash", (0, 0.515, 0.945), (0.20, 0.03, 0.09), "Plastic", col, rotation=Matrix.Rotation(math.radians(-55), 3, "X"), bevel=0.008))
    parts.append(K.Box("CowlLiner", (0, 0.555, 0.925), (0.28, 0.02, 0.12), "Plastic", col, rotation=Matrix.Rotation(math.radians(-55), 3, "X"), bevel=0.006))
    # Cockpit: ignition, brake reservoir, instrument dial and side displays
    parts.append(K.Tube("Ignition", [ForkPoint(0.655, 0, -0.03), ForkPoint(0.685, 0, -0.03)], 0.02, "Plastic", col, segments=14))
    parts.append(K.Tube("Reservoir", [(0.15, 0.47, 0.895), (0.15, 0.47, 0.94)], 0.022, "PaintWhite", col, segments=14))
    parts.append(K.Tube("ReservoirCap", [(0.15, 0.47, 0.94), (0.15, 0.47, 0.952)], 0.025, "Plastic", col, segments=14))
    face = Vector((0, -0.574, 0.819))
    centre = Vector((0, 0.515, 0.945))
    parts.append(K.Tube("DialRing", [tuple(centre + face * 0.014), tuple(centre + face * 0.019)], 0.04, "Metal", col, segments=28))
    parts.append(K.Tube("Dial", [tuple(centre + face * 0.019), tuple(centre + face * 0.021)], 0.036, "Lens", col, segments=28))
    parts.append(K.Tube("DialNeedle", [tuple(centre + face * 0.022), tuple(centre + face * 0.022 + Vector((0.022, 0.018, 0.012)))], 0.002, "TailLight", col, segments=6))
    for side in (1, -1):
        parts.append(K.Box("Display", tuple(centre + face * 0.016 + Vector((side * 0.068, 0, 0))), (0.045, 0.004, 0.035), "Amber" if side > 0 else "Lens", col, rotation=Matrix.Rotation(math.radians(-55), 3, "X")))
    # Fender: arch over the tyre plus leg guards down the fork
    radius = FRONT_RADIUS + 0.022
    arc = [(FRONT_AXLE + radius * math.cos(math.radians(a)), FRONT_RADIUS + radius * math.sin(math.radians(a))) for a in range(110, 53, -2)]
    fw = K.Curve([(0.0, 0.03), (0.12, 0.066), (0.4, 0.076), (0.62, 0.09), (0.8, 0.126), (1.0, 0.126)])
    parts.append(K.Sweep("Fender", arc, lambda t, s: K.Arch(fw(1 - t), 0.012 + 0.043 * min((1 - t) * 5.0, 1.0), 14, power=3.0), "Paint", col))
    parts.append(K.SidePanel("FenderLeg", FENDER_LEG, lambda y, z: 0.134, "Paint", col, lip=0.006, res=0.012))
    return parts


# ---------------------------------------------------------------------------------------------
# Wheels


def TyreProfile(width, radius, rimRadius):
    half = width / 2
    profile = []
    # Round motorcycle crown from bead to bead
    for i in range(17):
        a = math.radians(-100 + 200 * i / 16)
        crown = radius - (radius - rimRadius) * 0.50
        profile.append((half * math.sin(a) * (1.0 if abs(a) < 1.6 else 0.9), crown + (radius - crown) * math.cos(a)))
    profile.insert(0, (-half * 0.72, rimRadius - 0.004))
    profile.append((half * 0.72, rimRadius - 0.004))
    return profile


def BuildWheel(col, front, atOrigin=False, width=None):
    """Tyre plus rim (barrel, hub, spokes). atOrigin centres the wheel on the origin, as the game's wheel parts are."""
    y, radius = (FRONT_AXLE, FRONT_RADIUS) if front else (REAR_AXLE, REAR_RADIUS)
    axle = (0.0, 0.0) if atOrigin else (y, radius)
    width = width or (0.12 if front else 0.185)
    rim = RIM_RADIUS - 0.012  # Flange edge of a 17 inch rim; the tyre bead covers the rest
    rimW = 0.09 if front else 0.15
    name = "F" if front else "R"
    parts = [K.Lathe("Tyre" + name, TyreProfile(width, radius, rim), axle, "Tyre", col, segments=192, closed=False, angle=50)]
    # Tread: slanted grooves pressed into the shoulders, mirrored left to right
    half = width / 2
    for v in parts[0].data.vertices:
        dy, dz = v.co.y - axle[0], v.co.z - axle[1]
        u = abs(v.co.x) / half
        if 0.22 < u < 0.92 and math.hypot(dy, dz) > rim + 0.03:
            phase = (math.atan2(dz, dy) / (2 * math.pi) * 20 + 0.9 * u) % 1.0
            if abs(phase - 0.5) < 0.09:
                k = 1.0 - 0.004 / math.hypot(dy, dz)
                v.co.y, v.co.z = axle[0] + dy * k, axle[1] + dz * k
    h = rimW / 2
    barrel = [(-h, rim + 0.012), (-h + 0.006, rim + 0.012), (-h + 0.012, rim - 0.004), (-0.02, rim - 0.01), (0.02, rim - 0.01),
              (h - 0.012, rim - 0.004), (h - 0.006, rim + 0.012), (h, rim + 0.012), (h, rim - 0.012), (0.02, rim - 0.02), (-0.02, rim - 0.02), (-h, rim - 0.012)]
    parts.append(K.Lathe("Rim" + name, barrel, axle, "Rim", col, segments=64))
    hubW = 0.06 if front else 0.075
    parts.append(K.Lathe("Hub" + name, [(-hubW, 0.011), (-hubW, 0.04), (-0.02, 0.05), (0.02, 0.05), (hubW, 0.04), (hubW, 0.011)], axle, "Rim", col, segments=32))
    # Six pairs of thin, nearly parallel spokes
    for k in range(6):
        a = 2 * math.pi * k / 6 + (0.0 if front else 0.2)
        radial = Vector((0, math.cos(a), math.sin(a)))
        across = Vector((0, -math.sin(a), math.cos(a)))
        for offset in (-1, 1):
            p0 = Vector((0, axle[0], axle[1])) + radial * 0.04 + across * offset * 0.016
            p1 = Vector((0, axle[0], axle[1])) + radial * (rim - 0.016) + across * offset * 0.03
            rings = []
            for p, (sx, st) in ((p0, (0.02, 0.006)), (p1, (0.011, 0.0045))):
                direction = (p1 - p0).normalized()
                tangent = Vector((1, 0, 0)).cross(direction)
                rings.append([tuple(p + Vector((sx * cx, 0, 0)) + tangent * st * ct) for cx, ct in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
            parts.append(K.Loft("Spoke", rings, "Rim", col))
    return parts


def BuildRear(col):
    parts = []
    parts.append(K.Lathe("RearDisc", [(0.098, 0.07), (0.098, 0.11), (0.103, 0.11), (0.103, 0.07)], (REAR_AXLE, REAR_RADIUS), "Disc", col))
    parts.append(K.Box("RearCaliper", (0.10, REAR_AXLE + 0.02, REAR_RADIUS + 0.095), (0.04, 0.08, 0.04), "Frame", col, bevel=0.006))
    for k in range(14):
        a = 2 * math.pi * k / 14
        r = 0.083 if k % 2 else 0.098
        c = (0.1032, REAR_AXLE + r * math.cos(a), REAR_RADIUS + r * math.sin(a))
        parts.append(K.Tube("DiscHole", [c, (c[0] + 0.0004, c[1], c[2])], 0.005, "Plastic", col, segments=8))
    parts.append(K.Lathe("RearCarrier", [(0.097, 0.035), (0.097, 0.072), (0.104, 0.072), (0.104, 0.035)], (REAR_AXLE, REAR_RADIUS), "Frame", col, segments=24))
    parts.append(K.Lathe("Sprocket", [(-0.112, 0.03), (-0.112, 0.105), (-0.118, 0.105), (-0.118, 0.03)], (REAR_AXLE, REAR_RADIUS), "Metal", col, segments=44))
    # Chain runs
    front = Vector((-0.115, -0.16, 0.44))
    for dz in (0.1, -0.1):
        a = Vector((-0.115, REAR_AXLE, REAR_RADIUS + dz))
        b = front + Vector((0, 0, dz * 0.35))
        tilt = Matrix.Rotation(math.atan2(b.z - a.z, b.y - a.y), 3, "X")
        parts.append(K.Box("Chain", tuple((a + b) / 2), (0.009, (b - a).length, 0.011), "Frame", col, rotation=tilt))
        count = int((b - a).length / 0.032)
        for i in range(count):
            p = a + (b - a) * ((i + 0.5) / count)
            parts.append(K.Box("ChainLink", tuple(p), (0.019, 0.018, 0.015), "Metal" if i % 2 else "Frame", col, rotation=tilt, bevel=0.002))
    wrap = [(-0.115, REAR_AXLE + 0.1 * math.cos(math.radians(90 + 180 * i / 14)), REAR_RADIUS + 0.1 * math.sin(math.radians(90 + 180 * i / 14))) for i in range(15)]
    parts.append(K.Tube("ChainWrap", wrap, 0.0075, "Frame", col, segments=8))
    parts.append(K.Tube("RearBrakeHose", [(0.10, REAR_AXLE + 0.02, REAR_RADIUS + 0.11), (0.125, -0.60, 0.44), (0.152, -0.50, 0.478), (0.153, -0.40, 0.523), (0.158, -0.34, 0.522), (0.166, -0.31, 0.505)], 0.005, "Plastic", col, segments=8, step=0.02))
    for side in (1, -1):
        parts.append(K.Box("AxleBlock", (side * 0.151, REAR_AXLE, REAR_RADIUS), (0.012, 0.05, 0.04), "Frame", col, bevel=0.004))
        parts.append(K.Box("AxlePlate", (side * 0.158, REAR_AXLE, REAR_RADIUS), (0.004, 0.036, 0.03), "Metal", col, bevel=0.001))
        parts.append(K.Tube("RearAxleNut", [(side * 0.157, REAR_AXLE, REAR_RADIUS), (side * 0.168, REAR_AXLE, REAR_RADIUS)], 0.016, "Metal", col, segments=6))
    parts.append(K.Tube("RearAxle", [(-0.157, REAR_AXLE, REAR_RADIUS), (0.157, REAR_AXLE, REAR_RADIUS)], 0.014, "Metal", col, segments=12))
    return parts


def BuildChassisOnly(col):
    """Everything except the wheels: the game's CHASSIS_SUPERSPORT part."""
    return [p for p in BuildBody(col) + BuildChassis(col) + BuildFront(col) + BuildRear(col) if p]


MOUNTS = {"WheelF": (0, FRONT_AXLE, FRONT_RADIUS), "WheelR": (0, REAR_AXLE, REAR_RADIUS)}


def Build():
    col = K.Collection("BIKE")
    parts = BuildBody(col) + BuildChassis(col) + BuildFront(col) + BuildRear(col) + BuildWheel(col, True) + BuildWheel(col, False)
    return col, [p for p in parts if p]
