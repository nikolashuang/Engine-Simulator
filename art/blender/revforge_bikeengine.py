"""REVFORGE motorcycle engines, piece by piece: crankcase with gearbox, tilted cylinder block, head, cams,
crank, pistons, rods, alternator rotor + clutch, ITB intake and 4-2-1 exhaust.

Catalogue sizes (bore, stroke, rod, compression height, deck, bore spacing, pins, journals) are exact.
Styling sizes are drawn at a reference bore of 86 mm and the whole engine is scaled by Bore / 0.086,
so a 600 and a 1000 share one design but keep their own catalogue dimensions.
Frame: X along the crank (bike's right = +X), Y forward, Z up, origin on the crank axis.
"""
import math
import bpy
from mathutils import Matrix, Vector
import revforge_enginekit as K
import revforge_engineparts as E

LENGTHS = ("Bore", "Spacing", "Stroke", "RodLength", "CompressionHeight", "Deck", "Pin", "RodJournal", "MainJournal", "Throttle", "Primary")

SS600 = {
    "Name": "I4_600_SS", "Bore": 0.066, "Spacing": 0.073, "Stroke": 0.0438, "RodLength": 0.088, "CompressionHeight": 0.022,
    "Deck": 0.1324, "Pin": 0.016, "RodJournal": 0.033, "MainJournal": 0.034, "PinAngles": (0, 180, 180, 0),
    "Throttle": 0.040, "Primary": 0.032, "Tilt": 32, "Cover": "CoverBlack", "Case": "CastAlu", "SideCover": "CastAlu", "Lift": 0.0090, "Duration": 245,
}
SINGLE = {
    "Name": "S1_690_SM", "Bore": 0.105, "Spacing": 0.120, "Stroke": 0.080, "RodLength": 0.140, "CompressionHeight": 0.028,
    "Deck": 0.2083, "Pin": 0.022, "RodJournal": 0.044, "MainJournal": 0.050, "PinAngles": (0,),
    "Throttle": 0.050, "Primary": 0.045, "Tilt": 20, "Cover": "CoverBlack", "Case": "CaseBlack", "SideCover": "Amber", "Lift": 0.0110, "Duration": 230,
}
TWIN = {
    "Name": "P2_700_PT", "Bore": 0.080, "Spacing": 0.088, "Stroke": 0.0686, "RodLength": 0.118, "CompressionHeight": 0.024,
    "Deck": 0.1766, "Pin": 0.019, "RodJournal": 0.040, "MainJournal": 0.040, "PinAngles": (0, 270),
    "Throttle": 0.038, "Primary": 0.038, "Tilt": 25, "Cover": "CoverBlack", "Case": "CastAlu", "SideCover": "CaseBlack", "Lift": 0.0090, "Duration": 235,
}
CP3 = {
    "Name": "I3_890_CP", "Bore": 0.078, "Spacing": 0.086, "Stroke": 0.0621, "RodLength": 0.104, "CompressionHeight": 0.022,
    "Deck": 0.1573, "Pin": 0.018, "RodJournal": 0.036, "MainJournal": 0.038, "PinAngles": (0, 240, 120),
    "Throttle": 0.041, "Primary": 0.038, "Tilt": 22, "Cover": "Magnesium", "Case": "CaseBlack", "SideCover": "Magnesium", "Lift": 0.0094, "Duration": 235,
}
I3 = {
    "Name": "I3_765_TR", "Bore": 0.078, "Spacing": 0.086, "Stroke": 0.0534, "RodLength": 0.100, "CompressionHeight": 0.021,
    "Deck": 0.1480, "Pin": 0.017, "RodJournal": 0.034, "MainJournal": 0.038, "PinAngles": (0, 120, 240),
    "Throttle": 0.044, "Primary": 0.036, "Tilt": 28, "Cover": "CoverBlack", "Case": "CastAlu", "SideCover": "CastAlu", "Lift": 0.0100, "Duration": 248,
}
SB1000 = {
    "Name": "I4_1000_SB", "Bore": 0.077, "Spacing": 0.083, "Stroke": 0.0536, "RodLength": 0.102, "CompressionHeight": 0.021,
    "Deck": 0.1500, "Pin": 0.017, "RodJournal": 0.034, "MainJournal": 0.036, "PinAngles": (0, 180, 180, 0),
    "Throttle": 0.046, "Primary": 0.036, "Tilt": 30, "Cover": "Magnesium", "Case": "CaseBlack", "SideCover": "Magnesium", "Lift": 0.0098, "Duration": 255,
}
CROSSPLANE = (0, 270, 90, 180)


# Class lineup (Nikolas 2026-12-19): sizes from ComponentConfig; styling only differs by colour and tilt
P2_321_SP = {
    "Name": "P2_321_SP", "Bore": 0.068, "Spacing": 0.076, "Stroke": 0.0441, "RodLength": 0.098, "CompressionHeight": 0.024,
    "Deck": 0.1444, "Pin": 0.016, "RodJournal": 0.034, "MainJournal": 0.036, "PinAngles": (0, 180),
    "Throttle": 0.032, "Primary": 0.034, "Tilt": 28, "Cover": "CoverBlack", "Case": "CastAlu", "SideCover": "CastAlu", "Lift": 0.0075, "Duration": 241,
}
I4_399_SP = {
    "Name": "I4_399_SP", "Bore": 0.057, "Spacing": 0.062, "Stroke": 0.0391, "RodLength": 0.086, "CompressionHeight": 0.018,
    "Deck": 0.1238, "Pin": 0.015, "RodJournal": 0.03, "MainJournal": 0.032, "PinAngles": (0, 180, 180, 0),
    "Throttle": 0.034, "Primary": 0.034, "Tilt": 28, "Cover": "CoverBlack", "Case": "CaseBlack", "SideCover": "CaseBlack", "Lift": 0.0065, "Duration": 249,
}
P2_451_SP = {
    "Name": "P2_451_SP", "Bore": 0.07, "Spacing": 0.082, "Stroke": 0.0586, "RodLength": 0.117, "CompressionHeight": 0.025,
    "Deck": 0.1716, "Pin": 0.017, "RodJournal": 0.036, "MainJournal": 0.038, "PinAngles": (0, 180),
    "Throttle": 0.032, "Primary": 0.034, "Tilt": 28, "Cover": "CoverBlack", "Case": "CastAlu", "SideCover": "CastAlu", "Lift": 0.008, "Duration": 236,
}
P2_649_SP = {
    "Name": "P2_649_SP", "Bore": 0.083, "Spacing": 0.094, "Stroke": 0.06, "RodLength": 0.112, "CompressionHeight": 0.027,
    "Deck": 0.1693, "Pin": 0.019, "RodJournal": 0.04, "MainJournal": 0.042, "PinAngles": (0, 180),
    "Throttle": 0.036, "Primary": 0.038, "Tilt": 28, "Cover": "CoverBlack", "Case": "CaseBlack", "SideCover": "CaseBlack", "Lift": 0.0081, "Duration": 229,
}
I4_636_SS = {
    "Name": "I4_636_SS", "Bore": 0.067, "Spacing": 0.073, "Stroke": 0.0451, "RodLength": 0.0925, "CompressionHeight": 0.021,
    "Deck": 0.1363, "Pin": 0.016, "RodJournal": 0.033, "MainJournal": 0.035, "PinAngles": (0, 180, 180, 0),
    "Throttle": 0.038, "Primary": 0.034, "Tilt": 32, "Cover": "CoverBlack", "Case": "CastAlu", "SideCover": "CastAlu", "Lift": 0.0078, "Duration": 244,
}
I4_749_SS = {
    "Name": "I4_749_SS", "Bore": 0.07, "Spacing": 0.077, "Stroke": 0.0487, "RodLength": 0.1, "CompressionHeight": 0.021,
    "Deck": 0.1457, "Pin": 0.017, "RodJournal": 0.034, "MainJournal": 0.036, "PinAngles": (0, 180, 180, 0),
    "Throttle": 0.042, "Primary": 0.034, "Tilt": 32, "Cover": "CoverBlue", "Case": "CaseBlack", "SideCover": "CaseBlack", "Lift": 0.0084, "Duration": 245,
}
I3_660_SS = {
    "Name": "I3_660_SS", "Bore": 0.074, "Spacing": 0.082, "Stroke": 0.0511, "RodLength": 0.1, "CompressionHeight": 0.022,
    "Deck": 0.1478, "Pin": 0.017, "RodJournal": 0.034, "MainJournal": 0.036, "PinAngles": (0, 120, 240),
    "Throttle": 0.04, "Primary": 0.034, "Tilt": 32, "Cover": "CoverBlack", "Case": "CastAlu", "SideCover": "CastAlu", "Lift": 0.0084, "Duration": 238,
}
I4_998_CP = {
    "Name": "I4_998_CP", "Bore": 0.079, "Spacing": 0.086, "Stroke": 0.0509, "RodLength": 0.101, "CompressionHeight": 0.02,
    "Deck": 0.1467, "Pin": 0.017, "RodJournal": 0.034, "MainJournal": 0.036, "PinAngles": (0, 270, 90, 180),
    "Throttle": 0.045, "Primary": 0.034, "Tilt": 30, "Cover": "CoverBlue", "Case": "CastAlu", "SideCover": "CastAlu", "Lift": 0.0097, "Duration": 244,
}
I4_999_RR = {
    "Name": "I4_999_RR", "Bore": 0.08, "Spacing": 0.088, "Stroke": 0.0497, "RodLength": 0.1035, "CompressionHeight": 0.02,
    "Deck": 0.1486, "Pin": 0.017, "RodJournal": 0.034, "MainJournal": 0.036, "PinAngles": (0, 180, 180, 0),
    "Throttle": 0.048, "Primary": 0.034, "Tilt": 30, "Cover": "CoverBlack", "Case": "CaseBlack", "SideCover": "CaseBlack", "Lift": 0.0097, "Duration": 243,
}
I4_998_SC = {
    "Name": "I4_998_SC", "Bore": 0.076, "Spacing": 0.084, "Stroke": 0.055, "RodLength": 0.107, "CompressionHeight": 0.022,
    "Deck": 0.1568, "Pin": 0.018, "RodJournal": 0.036, "MainJournal": 0.038, "PinAngles": (0, 180, 180, 0),
    "Throttle": 0.05, "Primary": 0.034, "Tilt": 30, "Cover": "CoverBlack", "Case": "CastAlu", "SideCover": "CastAlu", "Lift": 0.0089, "Duration": 233, "Supercharger": True,
}


def Normalized(spec):
    k = spec["Bore"] / 0.086
    s = dict(spec)
    for f in LENGTHS:
        s[f] = spec[f] / k
    s = E.Geometry(s)
    s["Scale"] = k
    return s


def Tilt(s):
    """Cylinder frame to engine frame: a V4 bank sets s["M"]; inline engines lean forward by Tilt."""
    if "M" in s:
        return s["M"]
    return Matrix.Rotation(math.radians(-s["Tilt"]), 4, "X")


def TiltAll(s, objs):
    for o in objs:
        o.matrix_world = Tilt(s) @ o.matrix_world
        K.BakeTransform(o)
    return objs


def Chaikin(pts, n=2):
    for _ in range(n):
        out = []
        for i in range(len(pts)):
            a, b = Vector(pts[i]), Vector(pts[(i + 1) % len(pts)])
            out += [tuple(a * 0.75 + b * 0.25), tuple(a * 0.25 + b * 0.75)]
        pts = out
    return pts


# ---------------------------------------------------------------- crankcase + cylinder block
def Crankcase(s, col):
    L = s.get("CaseHalf", s["HalfLen"])
    tunnel = 0.030
    prof = [(0.085, 0.075), (0.112, 0.040), (0.122, -0.020), (0.108, -0.068), (0.070, -0.094), (-0.240, -0.094), (-0.282, -0.072),
            (-0.298, -0.010), (-0.290, 0.045), (-0.250, 0.080), (-0.170, 0.092), (-0.050, 0.100), (0.020, 0.105)]
    cm = s["Case"]
    case = K.Prism("case", Chaikin(prof, 3), -L, L + tunnel, cm, col)
    K.Bevel(case, 0.010, 4, 60)
    parts = [case]
    # parting line ribs and side webs
    for z in (0.0,):
        parts.append(K.Prism("split", [(y, z + dz) for (y, dz) in ((0.124, 0.004), (0.124, -0.004), (-0.300, -0.004), (-0.300, 0.004))], -L - 0.004, L + tunnel + 0.004, cm, col))
    # sump with fins
    sump = K.Box("sump", (-0.08, 0, -0.118), (0.26, 2 * L - 0.06, 0.05), cm, col, 0.012, 3)
    parts.append(sump)
    for k in range(7):
        y = -0.19 + k * 0.035
        parts.append(K.Box("fin", (y, 0, -0.142), (0.004, 2 * L - 0.10, 0.012), cm, col, 0.0015, 2))
    for p in parts[-8:]:
        p.data.transform(Matrix.Rotation(math.pi / 2, 4, "Z"))
    # covers: alternator (left), clutch (right), sprocket cover, crank end
    cl = (0, -0.135, -0.005)
    parts.append(K.Lathe("clutchcover", [(0, L + tunnel + 0.060), (0.055, L + tunnel + 0.060), (0.080, L + tunnel + 0.052), (0.094, L + tunnel + 0.030), (0.098, L + tunnel - 0.01), (0, L + tunnel - 0.01)], s["SideCover"], col, "X", cl, 64))
    parts.append(K.Lathe("altcover", [(0, -L - 0.058), (0.042, -L - 0.058), (0.064, -L - 0.048), (0.074, -L - 0.025), (0.076, -L + 0.01), (0, -L + 0.01)], s["SideCover"], col, "X", (0, 0, 0), 64))
    parts.append(K.Lathe("pickup", [(0, L + tunnel + 0.030), (0.040, L + tunnel + 0.030), (0.050, L + tunnel + 0.018), (0.052, L + tunnel - 0.01), (0, L + tunnel - 0.01)], "CastAlu", col, "X", (0, 0, 0), 48))
    parts.append(K.Lathe("clflange", [(0.090, L + tunnel - 0.01), (0.108, L + tunnel - 0.01), (0.108, L + tunnel + 0.006), (0.090, L + tunnel + 0.008)], s["SideCover"], col, "X", cl, 64))
    parts.append(K.Lathe("altflange", [(0.070, -L + 0.01), (0.086, -L + 0.01), (0.086, -L - 0.006), (0.070, -L - 0.008)], s["SideCover"], col, "X", (0, 0, 0), 64))
    # water pump and hose on the left, gear shift shaft
    parts.append(K.Lathe("pump", [(0, -L - 0.035), (0.030, -L - 0.035), (0.036, -L - 0.028), (0.038, -L + 0.01), (0, -L + 0.01)], s["SideCover"], col, "X", (0, 0.060, -0.072), 40))
    parts.append(K.Pipe("hose", [(-L - 0.02, 0.090, -0.060), (-L - 0.02, 0.150, -0.020), (-L + 0.05, 0.150, 0.080)], 0.011, "Rubber", col, 8, 20))
    parts.append(K.Cyl("shift", (-L + 0.01, -0.205, 0.045), (-L - 0.045, -0.205, 0.045), 0.008, "Steel", col, 16))
    for (c, r, x) in ((cl, 0.099, L + tunnel + 0.006), ((0, 0, 0), 0.078, -L - 0.006)):
        for k in range(10):
            a = 2 * math.pi * k / 10
            y, z = c[1] + r * math.cos(a), c[2] + r * math.sin(a)
            sx = 1 if x > 0 else -1
            parts.append(K.Cyl("bolt", (x, y, z), (x + sx * 0.012, y, z), 0.0055, "Steel", col, 6))
    # starter motor behind the cylinders
    parts.append(K.Lathe("starter", [(0, -0.07), (0.024, -0.07), (0.028, -0.06), (0.028, 0.07), (0.022, 0.08), (0, 0.08)], "DarkSteel", col, "X", (0, -0.13, 0.118), 32))
    case = K.Join("Crankcase", parts)
    K.Finish(case, 30)
    # oil filter, front-bottom
    flt = K.Lathe("OilFilter", [(0, 0), (0.036, 0), (0.038, 0.004), (0.038, 0.070), (0.034, 0.075), (0, 0.076)], "Amber", col, "Z", (0, 0, 0), 48)
    flt.matrix_world = Matrix.Translation((0.06, 0.112, -0.055)) @ Matrix.Rotation(math.radians(-60), 4, "X")
    K.BakeTransform(flt)
    K.Finish(flt)
    # front sprocket on the output shaft, left side
    teeth = []
    for k in range(16):
        a = 2 * math.pi * k / 16
        teeth += [(0.040 * math.cos(a + d), 0.040 * math.sin(a + d)) for d in (-0.08, 0.08)]
        teeth += [(0.050 * math.cos(a + math.pi / 16 + d), 0.050 * math.sin(a + math.pi / 16 + d)) for d in (-0.05, 0.05)]
    spr = K.Prism("FrontSprocket", teeth, -L - 0.040, -L - 0.028, "DarkSteel", col)
    spr.matrix_world = Matrix.Translation((0, -0.255, 0.010))
    K.BakeTransform(spr)
    K.Bevel(spr, 0.001, 1, 50)
    K.Finish(spr, 30)
    return [case, flt, spr]


def CylinderBlock(s, col):
    B, Z, L = s["Bore"], s["Deck"], s["HalfLen"]
    tunnel = 0.030
    hw = B / 2 + 0.040
    sec = [(hw, Z), (hw, Z - 0.012), (hw - 0.006, Z - 0.020), (hw - 0.006, 0.075), (hw + 0.004, 0.062), (hw + 0.004, 0.040),
           (-hw - 0.004, 0.040), (-hw - 0.004, 0.062), (-hw + 0.006, 0.075), (-hw + 0.006, Z - 0.020), (-hw, Z - 0.012), (-hw, Z)]
    blk = K.Prism("CylinderBlock", sec, -L + 0.006, L + tunnel - 0.006, "CastAlu", col)
    cuts = [K.Cyl("cut", (x, 0, 0.0), (x, 0, Z + 0.02), B / 2, "CastAlu", col, 56) for x in s["Xs"]]
    cuts.append(K.Box("cut", (L + tunnel / 2 - 0.004, 0, Z), (tunnel - 0.010, 0.050, 0.15), "CastAlu", col))
    K.Boolean(blk, cuts)
    K.Bevel(blk, 0.003, 2, 50)
    parts = [blk]
    for side in (-1, 1):
        for x in s["Mains"]:
            parts.append(K.Box("rib", (x, side * (hw - 0.004), (Z + 0.075) / 2), (0.008, 0.008, Z - 0.095), "CastAlu", col, 0.002, 2))
    # coolant outlet on the front
    parts.append(K.Pipe("coolant", [(0.0, hw - 0.004, Z - 0.035), (0.0, hw + 0.025, Z - 0.035), (0.03, hw + 0.045, Z - 0.02)], 0.011, "CastAlu", col, 6, 20))
    for x in s["Xs"]:
        parts.append(K.Lathe("liner", [(B / 2, Z - 0.003), (B / 2 + 0.002, Z - 0.003), (B / 2 + 0.002, Z + 0.0002), (B / 2, Z + 0.0002)], "DarkSteel", col, "Z", (x, 0, 0), 56))
    blk = K.Join("CylinderBlock", parts)
    K.Finish(blk)
    return TiltAll(s, [blk])


# ---------------------------------------------------------------- rotor + clutch (Flywheel category)
def RotorAndClutch(s, col):
    L = s.get("CaseHalf", s["HalfLen"])
    tunnel = 0.030
    x0 = -L - 0.048
    rotor = K.Lathe("Rotor", [(0.014, x0), (0.054, x0), (0.058, x0 + 0.004), (0.058, x0 + 0.034), (0.053, x0 + 0.034), (0.053, x0 + 0.006), (0.020, x0 + 0.006), (0.020, x0 + 0.020), (0.014, x0 + 0.020)], "DarkSteel", col, "X", (0, 0, 0), 64)
    mags = []
    for k in range(12):
        a = 2 * math.pi * k / 12
        m = K.Box("mag", (x0 + 0.020, 0.050 * math.cos(a), 0.050 * math.sin(a)), (0.024, 0.006, 0.020), "Steel", col)
        m.matrix_world = Matrix.Translation(m.matrix_world.translation) @ Matrix.Rotation(a, 4, "X") @ Matrix.Translation(-m.matrix_world.translation) @ m.matrix_world
        K.BakeTransform(m)
        mags.append(m)
    rotor = K.Join("Rotor", [rotor] + mags)
    K.Finish(rotor, 30)
    # clutch basket with primary driven gear, plates and springs
    cx = L + tunnel + 0.004
    c = (0, -0.135, -0.005)
    basket = K.Lathe("basket", [(0.020, cx), (0.080, cx), (0.080, cx + 0.010), (0.072, cx + 0.010), (0.072, cx + 0.048), (0.066, cx + 0.048), (0.066, cx + 0.012), (0.020, cx + 0.012)], "CastAlu", col, "X", c, 72)
    slots = []
    for k in range(10):
        a = 2 * math.pi * k / 10
        sl = K.Box("cut", (cx + 0.032, c[1] + 0.069 * math.cos(a), c[2] + 0.069 * math.sin(a)), (0.030, 0.014, 0.014), "CastAlu", col)
        sl.matrix_world = Matrix.Translation(sl.matrix_world.translation) @ Matrix.Rotation(a, 4, "X") @ Matrix.Translation(-sl.matrix_world.translation) @ sl.matrix_world
        K.BakeTransform(sl)
        slots.append(sl)
    K.Boolean(basket, slots)
    teeth = []
    n = 60
    for k in range(n):
        a = 2 * math.pi * k / n
        teeth += [(0.080 * math.cos(a + d), 0.080 * math.sin(a + d)) for d in (-0.03, 0.03)]
        teeth += [(0.086 * math.cos(a + math.pi / n + d), 0.086 * math.sin(a + math.pi / n + d)) for d in (-0.018, 0.018)]
    gear = K.Prism("gear", teeth, cx - 0.012, cx, "Steel", col)
    gear.matrix_world = Matrix.Translation((0, c[1], c[2]))
    K.BakeTransform(gear)
    plates = [K.Lathe("plates", [(0.030, cx + 0.014), (0.064, cx + 0.014), (0.064, cx + 0.044), (0.030, cx + 0.044)], "Moly", col, "X", c, 64)]
    plates.append(K.Lathe("pressure", [(0.010, cx + 0.044), (0.065, cx + 0.044), (0.065, cx + 0.050), (0.040, cx + 0.054), (0.010, cx + 0.054)], "Alu", col, "X", c, 64))
    for k in range(6):
        a = 2 * math.pi * k / 6
        y, z = c[1] + 0.032 * math.cos(a), c[2] + 0.032 * math.sin(a)
        plates.append(K.Cyl("spring", (cx + 0.050, y, z), (cx + 0.066, y, z), 0.007, "Steel", col, 16))
    clutch = K.Join("Clutch", [basket, gear] + plates)
    K.Finish(clutch, 30)
    return [rotor, clutch]


# ---------------------------------------------------------------- ITB intake
def ThrottleBodies(s, col):
    Z, B = s["HeadZ"], s["Bore"]
    hw = B / 2 + 0.046
    T = Tilt(s)
    tr = s["Throttle"] / 2
    d = (T.to_3x3() @ Vector((0, -1, 0)) * s.get("ItbLean", 0.45) + Vector((0, 0, 1))).normalized()
    side = Vector((1, 0, 0))
    bodies, boots, stacks = [], [], []
    tops = []
    for x in s["Xs"]:
        p0 = T @ Vector((x, -hw - 0.006, Z + 0.040))
        out = (T.to_3x3() @ Vector((0, -1, 0)))
        a = p0 + out * 0.020
        b = a + out * 0.018 + d * 0.020
        boots.append(K.Pipe("boot", [tuple(p0 - out * 0.002), tuple(a), tuple(b)], tr + 0.005, "Rubber", col, 8, 32))
        base = b + d * 0.006
        body = K.Lathe("body", [(tr, -0.010), (tr + 0.008, -0.010), (tr + 0.008, 0.050), (tr, 0.050)], "Alu", col, "Z", (0, 0, 0), 40)
        pad = K.Box("pad", (tr + 0.010, 0, 0.022), (0.012, 0.026, 0.040), "Alu", col, 0.003, 2)
        blade = K.Cyl("blade", (-tr, 0, 0.022), (tr, 0, 0.022), 0.0012, "Steel", col, 8)
        inj = K.Cyl("injector", (-(tr + 0.004), 0, 0.034), (-(tr + 0.020), 0, 0.044), 0.0055, "Plastic", col, 16)
        stack = K.Lathe("stack", [(tr, 0.050), (tr + 0.002, 0.050), (tr + 0.003, 0.070), (tr + 0.008, 0.086), (tr + 0.016, 0.093), (tr + 0.020, 0.095), (tr + 0.018, 0.097), (tr + 0.012, 0.095), (tr + 0.004, 0.088), (tr - 0.001, 0.072), (tr - 0.001, 0.052)], "Gold", col, "Z", (0, 0, 0), 48)
        m = Matrix.Translation(base) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4() @ Matrix.Rotation(math.pi / 2, 4, "Z")
        for o in (body, pad, blade, inj, stack):
            o.matrix_world = m
            K.BakeTransform(o)
        bodies += [body, pad, blade, inj]
        stacks.append(stack)
        tops.append((m @ Vector((-(tr + 0.020), 0, 0.044)), m @ Vector((0, 0, 0.022))))
    # fuel rail and throttle shaft across all bodies
    x0, x1 = min(t[0].x for t in tops) - 0.03, max(t[0].x for t in tops) + 0.03
    rail_y = tops[0][0]
    bodies.append(K.Cyl("rail", (x0, rail_y.y, rail_y.z), (x1, rail_y.y, rail_y.z), 0.0075, "Alu", col, 20))
    sh = tops[0][1]
    bodies.append(K.Cyl("shaft", (x0 - 0.01, sh.y, sh.z), (x1 + 0.01, sh.y, sh.z), 0.0035, "Steel", col, 12))
    bodies.append(K.Cyl("pulley", (x0 - 0.016, sh.y, sh.z), (x0 - 0.006, sh.y, sh.z), 0.020, "Alu", col, 32))
    itb = K.Join("ThrottleBodies", bodies + boots)
    K.Finish(itb, 30)
    st = K.Join("VelocityStacks", stacks)
    K.Finish(st, 30)
    return [itb, st]


# ---------------------------------------------------------------- 4-2-1 exhaust
def Header(s, col):
    Z, B = s["HeadZ"], s["Bore"]
    hw = B / 2 + 0.046
    T = Tilt(s)
    pr = s["Primary"] / 2
    out = T.to_3x3() @ Vector((0, 1, 0))
    xs = s["Xs"]
    flanges, pipes = [], []
    lane = {0: -1.5, 1: -0.5, 2: 0.5, 3: 1.5}
    for i, x in enumerate(xs):
        p0 = T @ Vector((x, hw + 0.006, Z + 0.040))
        fl = K.Prism("flange", K.RoundRect(0.056, 0.048, 0.006, 3), 0, 0.008, "Stainless", col, axis="Y")
        fl.matrix_world = Matrix.Translation(p0) @ T
        K.BakeTransform(fl)
        flanges.append(fl)
        if len(xs) != 4:
            g = (i - (len(xs) - 1) / 2) * 0.036
            pts = [p0, p0 + out * 0.045, Vector((x * 0.85, 0.165, -0.020)), Vector((x * 0.6 + g * 0.2, 0.150, -0.115)),
                   Vector((g * 0.9, 0.060, -0.160)), Vector((g * 0.45, -0.050, -0.168))]
            pipes.append(K.Pipe(f"Primary{i + 1}", [tuple(p) for p in pts], pr, "HeatBlue", col, 10, 24))
            continue
        g = lane[i] * 0.030
        pair = 1 if i in (0, 3) else -1
        pts = [p0, p0 + out * 0.045, Vector((x * 0.85, 0.165, -0.020)), Vector((x * 0.55 + g * 0.2, 0.150, -0.115)),
               Vector((g * 0.9, 0.060, -0.160 - 0.004 * pair)), Vector((pair * 0.034 + g * 0.08, -0.050, -0.168))]
        pipes.append(K.Pipe(f"Primary{i + 1}", [tuple(p) for p in pts], pr, "HeatBlue", col, 10, 24))
    fl = K.Join("ExhaustFlanges", flanges)
    K.Finish(fl)
    merges = []
    if len(xs) != 4:
        return [fl, SmallHeader(s, col, pipes, pr)]
    for pair in (1, -1):
        c = Vector((pair * 0.034, -0.052, -0.168))
        merges.append(K.Lathe("merge", [(0, 0), (pr * 2.1, 0), (pr * 1.25, -0.060), (pr * 1.25, -0.075), (0, -0.075)], "HeatBlue", col, "Y", tuple(c), 36))
        merges.append(K.Pipe("secondary", [tuple(c + Vector((0, -0.070, 0))), tuple(c + Vector((-pair * 0.012, -0.120, 0.0))), (0, -0.200, -0.168)], pr * 1.25, "HeatBlue", col, 8, 24))
    merges.append(K.Lathe("collector", [(0, 0), (pr * 2.6, 0), (pr * 1.6, -0.070), (pr * 1.6, -0.090), (0, -0.090)], "Stainless", col, "Y", (0, -0.195, -0.168), 40))
    merges.append(K.Pipe("link", [(0, -0.280, -0.168), (0.03, -0.330, -0.160), (0.09, -0.380, -0.130)], pr * 1.6, "Stainless", col, 8, 28))
    # o2 sensor
    merges.append(K.Cyl("o2", (0.0, -0.230, -0.168 + pr * 1.6), (0.0, -0.230, -0.168 + pr * 1.6 + 0.022), 0.006, "Steel", col, 12))
    hdr = K.Join("Header", pipes + merges)
    K.Finish(hdr, 30)
    return [fl, hdr]


def SmallHeader(s, col, pipes, pr):
    """1, 2 or 3 primaries into one collector under the engine, then the link pipe."""
    n = len(s["Xs"])
    merges = []
    if n > 1:
        merges.append(K.Lathe("collector", [(0, 0), (pr * (1.4 + 0.55 * n), 0), (pr * 1.5, -0.080), (pr * 1.5, -0.100), (0, -0.100)], "HeatBlue", col, "Y", (0, -0.048, -0.168), 40))
        y0 = -0.145
    else:
        merges.append(K.Pipe("bend", [(0, -0.050, -0.168), (0, -0.100, -0.168)], pr, "HeatBlue", col, 4, 24))
        y0 = -0.100
    r = pr * (1.5 if n > 1 else 1.1)
    merges.append(K.Pipe("link", [(0, y0, -0.168), (0, -0.280, -0.168), (0.03, -0.330, -0.160), (0.09, -0.380, -0.130)], r, "Stainless", col, 8, 28))
    merges.append(K.Cyl("o2", (0.0, -0.230, -0.168 + r), (0.0, -0.230, -0.168 + r + 0.022), 0.006, "Steel", col, 12))
    hdr = K.Join("Header", pipes + merges)
    K.Finish(hdr, 30)
    return hdr


def Build(spec=SB1000, angle=math.radians(40), crank_pins=None, scale=False):
    s = Normalized(spec)
    if crank_pins:
        s["PinAngles"] = crank_pins
    root = K.Collection("Engine_" + s["Name"])
    cols = {c: K.Collection(c, root) for c in ("Block", "Crankshaft", "Pistons", "ConnectingRods", "CylinderHead", "Camshaft", "Intake", "Exhaust", "Flywheel")}
    # catalogue-driven counterweight clearance to the piston skirts at bottom dead centre
    s["Counterweight"] = min(0.068, s["RodLength"] - s["Throw"] - 0.020 - 0.006)
    s["CaseHalf"] = max(s["HalfLen"], 0.150)  # gearbox, clutch and alternator need this width even on a single
    parts = {}
    parts["Block"] = Crankcase(s, cols["Block"]) + CylinderBlock(s, cols["Block"])
    parts["Crankshaft"] = TiltAll(s, BikeCrank(s, cols["Crankshaft"], angle))
    p, r = E.PistonsAndRods(s, cols["Pistons"], cols["ConnectingRods"], angle, "dome", False, True)
    for o in p + r:
        K.BakeTransform(o)
    parts["Pistons"], parts["ConnectingRods"] = TiltAll(s, p), TiltAll(s, r)
    parts["CylinderHead"] = TiltAll(s, E.CylinderHead(s, cols["CylinderHead"], cover=s["Cover"], tunnel=0.030))
    parts["Camshaft"] = TiltAll(s, E.Camshafts(s, cols["Camshaft"], s["Lift"] / s["Scale"], s["Duration"]))
    parts["Intake"] = ThrottleBodies(s, cols["Intake"])
    parts["Exhaust"] = Header(s, cols["Exhaust"])
    parts["Flywheel"] = RotorAndClutch(s, cols["Flywheel"])
    if s.get("Supercharger"):
        parts["Turbo"] = Supercharger(s, K.Collection("Turbo", root), parts["Intake"], parts["Block"])
    if scale:
        for objs in parts.values():
            for o in objs:
                o.data.transform(Matrix.Scale(s["Scale"], 4))
    return s, parts



def Supercharger(s, col, intake, block):
    """Gear-driven centrifugal blower on the crankcase behind the cylinders, feeding a sealed plenum
    that encloses the throttle stacks. Every piece touches the one it bolts to."""
    def Bounds(objs):
        pts = [o.matrix_world @ Vector(c) for o in objs for c in o.bound_box]
        return (Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts))),
                Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts))))
    lo, hi = Bounds(intake)
    case = [o for o in block if o.name.startswith("Crankcase")]
    clo, chi = Bounds(case)
    cyl = [o for o in block if o.name.startswith("CylinderBlock")]
    blo, _ = Bounds(cyl)
    # plenum: from the throttle bodies' shoulders up over the stacks
    cx, cy = (lo.x + hi.x) / 2, (lo.y + hi.y) / 2
    z0, z1 = hi.z - 0.075, hi.z + 0.014
    w, d = hi.x - lo.x + 0.030, hi.y - lo.y + 0.040
    plenum = K.Box("Plenum", (cx, cy, (z0 + z1) / 2), (w, d, z1 - z0), "CastAlu", col, 0.012, 3)
    # blower: scroll on the crankcase top behind the cylinders, inlet facing left
    r = 0.058
    hc = Vector((-0.42 * s["CaseHalf"], blo.y - r - 0.004, chi.z + r * 0.80))
    m = Matrix.Translation(hc) @ Matrix.Rotation(math.pi, 4, "Y")
    housing = K.Lathe("BlowerHousing", [(0.0, -0.030), (r * 0.70, -0.030), (r, -0.020), (r + 0.004, 0.0), (r, 0.022), (r * 0.55, 0.030), (r * 0.42, 0.048), (r * 0.42, 0.060), (0.0, 0.060)],
                      "CastAlu", col, "X", (0, 0, 0), 64)
    bell = K.Lathe("BlowerInlet", [(r * 0.40, 0.056), (r * 0.46, 0.056), (r * 0.62, 0.084), (r * 0.66, 0.090), (r * 0.60, 0.090), (r * 0.38, 0.066)], "Alu", col, "X", (0, 0, 0), 48)
    for o in (housing, bell):
        o.matrix_world = m
        K.BakeTransform(o)
    drive = K.Cyl("BlowerDrive", (hc.x + 0.026, hc.y, hc.z), (hc.x + 0.070, hc.y, hc.z), r * 0.45, "CaseBlack", col, 40)
    # pedestal down into the crankcase, which slopes away behind the cylinders
    fz0 = chi.z - 0.090
    foot = K.Box("BlowerFoot", (hc.x + 0.012, hc.y, (fz0 + hc.z) / 2), (0.070, 0.074, hc.z - fz0), "CastAlu", col, 0.008, 2)
    # outlet: tangential off the top of the scroll, up into the back of the plenum
    p0 = Vector((hc.x, hc.y + r * 0.35, hc.z + r * 0.85))
    p3 = Vector((cx - w * 0.22, cy - d / 2 + 0.012, (z0 + z1) / 2))
    duct = K.Pipe("BlowerDuct", [tuple(p0), tuple(p0 + Vector((0, 0.004, 0.045))), tuple(p3 + Vector((0, -0.045, -0.006))), tuple(p3)], 0.026, "CastAlu", col, 12, 40)
    objs = [plenum, housing, bell, drive, foot, duct]
    for o in objs:
        K.Finish(o)
    return objs


def BikeCrank(s, col, angle):
    objs = E.Crankshaft(s, col, angle, True, "Crankshaft")
    return objs
