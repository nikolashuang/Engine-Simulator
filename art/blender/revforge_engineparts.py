"""REVFORGE engine internals shared by every motorcycle engine: crankshaft, connecting rods,
pistons, cylinder head with valve cover and coil packs, camshafts with chain sprockets.

Drawn in the cylinder frame of an upright inline engine at a reference bore of 86 mm (bike.py scales
the finished engine to the real bore). Catalogue sizes come from src/shared/Components/ComponentConfig.luau.
"""
import math
import bpy
from mathutils import Matrix, Vector
import revforge_enginekit as K



def Geometry(s):
    n = len(s["PinAngles"])
    s = dict(s)
    s["Count"] = n
    s["Xs"] = [(i - (n - 1) / 2) * s["Spacing"] for i in range(n)]
    s["Mains"] = [(i - n / 2) * s["Spacing"] for i in range(n + 1)]
    s["Throw"] = s["Stroke"] / 2
    s["HalfLen"] = n / 2 * s["Spacing"] + 0.024
    s["HeadZ"] = s["Deck"] + 0.0007
    return s


# ---------------------------------------------------------------- block

# ---------------------------------------------------------------- crankshaft
def WebOutline(throw, pin_r, cw_r):
    pts = K.Arc(0, throw, pin_r + 0.006, math.radians(-80), math.radians(80), 10)
    pts.append((0.036, 0.004))
    pts += K.Arc(0, 0, cw_r, math.radians(116), math.radians(244), 18)
    pts.append((-0.036, 0.004))
    return pts


def Crankshaft(s, col, angle=0.0, forged=True, name="Crankshaft"):
    wm = "Forged" if forged else "CastCrank"
    r = s["Throw"]
    mj, rj = s["MainJournal"] / 2, s["RodJournal"] / 2
    sp = s["Spacing"]
    web = 0.016
    rjw = s.get("RodJournalWidth", 0.021)
    parts = []
    for i, x in enumerate(s["Xs"]):
        th = math.radians(s["PinAngles"][i]) + angle
        for side in (-1, 1):
            a0 = x + side * rjw / 2
            a1 = a0 + side * web
            w = K.Prism("web", WebOutline(r, rj, s.get("Counterweight", 0.070)), min(a0, a1), max(a0, a1), wm, col)
            K.Bevel(w, 0.0035, 3, 30)
            K.Rotate(w, -th)
            parts.append(w)
        pin = K.Cyl("pin", (x - rjw / 2 - 0.001, 0, r), (x + rjw / 2 + 0.001, 0, r), rj, "Steel", col, 40)
        K.Rotate(pin, -th)
        parts.append(pin)
    mains = s["Mains"]
    for k, m in enumerate(mains):
        a = m - (sp / 2 - rjw / 2 - web) - 0.001 if k > 0 else m - 0.021
        b = m + (sp / 2 - rjw / 2 - web) + 0.001 if k < len(mains) - 1 else m + 0.021
        parts.append(K.Cyl("main", (a, 0, 0), (b, 0, 0), mj, "Steel", col, 44))
    L = mains[0] - 0.021
    R = mains[-1] + 0.021
    H = s.get("CaseHalf", s["HalfLen"])
    # tapered left end for the alternator rotor, primary drive gear on the right
    parts.append(K.Cyl("taper", (-H - 0.046, 0, 0), (L, 0, 0), 0.018, "Steel", col, 32, radius2=0.020))
    parts.append(K.Cyl("rightend", (R, 0, 0), (H + 0.040, 0, 0), 0.019, "Steel", col, 32))
    crank = K.Join(name, parts)
    K.Finish(crank, 30)
    teeth = []
    n = 38
    for k in range(n):
        a = 2 * math.pi * k / n
        teeth += [(0.049 * math.cos(a + d), 0.049 * math.sin(a + d)) for d in (-0.045, 0.045)]
        teeth += [(0.055 * math.cos(a + math.pi / n + d), 0.055 * math.sin(a + math.pi / n + d)) for d in (-0.028, 0.028)]
    gear = K.Prism("PrimaryGear", teeth, H + 0.022, H + 0.034, "Steel", col)
    K.Bevel(gear, 0.0008, 1, 50)
    K.Finish(gear, 30)
    return [crank, gear]


# ---------------------------------------------------------------- rods and pistons
def ConnectingRod(s, col, name="Rod", hbeam=False):
    l = s["RodLength"]
    be = s["RodJournal"] / 2 + 0.0105
    se = s["Pin"] / 2 + 0.0045
    # outline (y, z): big end around the bottom, beam sides tapering up to the small end
    bw, tw = 0.0135, 0.0085  # beam half widths at bottom and top
    pts = []
    pts += K.Arc(0, 0, be, math.radians(35), math.radians(325), 30)  # right shoulder, round the bottom, left shoulder
    for t in [i / 8 for i in range(1, 8)]:
        z = be * 0.8 + t * (l - se * 0.8 - be * 0.8)
        w = bw + (tw - bw) * t + 0.006 * (1 - t) ** 3 * 0
        pts.append((-w - 0.008 * (1 - t) ** 4, z))
    pts += K.Arc(0, l, se, math.radians(-120), math.radians(120), 18)
    for t in [i / 8 for i in range(7, 0, -1)]:
        z = be * 0.8 + t * (l - se * 0.8 - be * 0.8)
        w = bw + (tw - bw) * t
        pts.append((w + 0.008 * (1 - t) ** 4, z))
    thick = 0.020
    rod = K.Prism(name, pts, -thick / 2, thick / 2, "Forged", col)
    cuts = [
        K.Cyl("cut", (-0.02, 0, 0), (0.02, 0, 0), s["RodJournal"] / 2, "Forged", col, 40),
        K.Cyl("cut", (-0.02, 0, l), (0.02, 0, l), s["Pin"] / 2, "Forged", col, 32),
    ]
    # beam pockets
    z0, z1 = be + 0.006, l - se - 0.004
    pocket = [(-(bw - 0.004), z0), (bw - 0.004, z0), (tw - 0.003, z1), (-(tw - 0.003), z1)]
    if hbeam:
        for side in (-1, 1):
            p = K.Prism("cut", [(side * (bw + 0.004) if u > 0 else side * (bw - 0.0045), v) for u, v in [(1, z0), (-1, z0), (-1, z1), (1, z1)]], -0.0055, 0.0055, "Forged", col)
            cuts.append(p)
    else:
        for side in (-1, 1):
            a = side * (thick / 2 - 0.0035)
            cuts.append(K.Prism("cut", pocket, min(a, side * 0.02), max(a, side * 0.02), "Forged", col))
    # cap split line
    cuts.append(K.Box("cut", (0, 0, -0.001), (0.03, 2 * be + 0.01, 0.0008), "Forged", col))
    K.Boolean(rod, cuts)
    K.Bevel(rod, 0.0012, 2, 35)
    bolts = []
    for y in (-0.0275, 0.0275):
        if abs(y) + 0.005 > be:
            y = math.copysign(be - 0.006, y)
        bolts.append(K.Cyl("bolt", (0, y, -be * 0.62), (0, y, 0.012), 0.0042, "DarkSteel", col, 16))
        bolts.append(K.Cyl("bolthead", (0, y, -be * 0.62 - 0.006), (0, y, -be * 0.62), 0.0058, "DarkSteel", col, 6))
    rod = K.Join(name, [rod] + bolts)
    K.Finish(rod, 30)
    return rod


def Piston(s, col, name="Piston", crown="flat", forged=False):
    R = s["Bore"] / 2 - 0.0002
    ch = s["CompressionHeight"]
    skirt = -0.020
    prof = [(0, ch), (R - 0.0012, ch), (R, ch - 0.0012)]
    groove_tops = [ch - 0.0055, ch - 0.0095, ch - 0.0135]
    hs = [0.0012, 0.0012, 0.0024]
    for gt, h in zip(groove_tops, hs):
        prof += [(R, gt), (R - 0.0022, gt), (R - 0.0022, gt - h), (R, gt - h)]
    prof += [(R - 0.0001, skirt + 0.003), (R - 0.0006, skirt), (R - 0.0045, skirt), (R - 0.0045, ch - 0.017), (R - 0.012, ch - 0.0075), (0, ch - 0.0075)]
    p = K.Lathe(name, prof, "Alu", col, "Z", (0, 0, 0), 64)
    cuts = []
    # relieve the skirt on the pin sides (pin axis = X)
    for side in (-1, 1):
        cuts.append(K.Box("cut", (side * (R + 0.006 - 0.008), 0, skirt - 0.01 + 0.014), (0.028, 0.08, 0.032), "Alu", col))
    # valve reliefs: intake -Y, exhaust +Y
    vr = 0.0165 if s["Bore"] > 0.08 else 0.013
    off = s["Bore"] * 0.2
    for vx in (-off, off):
        for vy in (-off, off):
            c = K.Cyl("cut", (vx, vy, ch - 0.0012), (vx, vy, ch + 0.02), vr, "Alu", col, 40)
            K.Rotate(c, math.radians(14 if vy > 0 else -14), "X", (vx, vy, ch))
            cuts.append(c)
    if crown == "dish":
        cuts.append(K.Lathe("cut", [(0, ch - 0.004), (R * 0.62, ch - 0.0005), (R * 0.62, ch + 0.01), (0, ch + 0.01)], "Alu", col, "Z", (0, 0, 0), 48))
    K.Boolean(p, cuts)
    if forged:
        p.data.materials.append(K.Material("Moly"))
        zc = groove_tops[-1] - hs[-1] - 0.003
        for f in p.data.polygons:
            c = f.center
            if c.z < zc and math.hypot(c.x, c.y) > R - 0.0012 and abs(f.normal.z) < 0.5:
                f.material_index = 1
    extras = []
    if crown == "dome":
        dome = K.Lathe("dome", [(0, ch + 0.004), (R * 0.45, ch + 0.0032), (R * 0.75, ch + 0.0012), (R * 0.82, ch - 0.0005), (0, ch - 0.0005)], "Alu", col, "Z", (0, 0, 0), 48)
        extras.append(dome)
    # pin bosses and wrist pin
    for side in (-1, 1):
        extras.append(K.Cyl("boss", (side * 0.012, 0, 0), (side * (R - 0.004), 0, 0), s["Pin"] / 2 + 0.0045, "Alu", col, 28))
    pin = K.Lathe("wristpin", [(0.0062, -R + 0.0035), (s["Pin"] / 2, -R + 0.0035), (s["Pin"] / 2, R - 0.0035), (0.0062, R - 0.0035)], "Steel", col, "X", (0, 0, 0), 28)
    rings = []
    for gt, h in zip(groove_tops, hs):
        rings.append(K.Lathe("ring", [(R - 0.0021, gt - 0.0001), (R + 0.0001, gt - 0.0001), (R + 0.0001, gt - h + 0.0001), (R - 0.0021, gt - h + 0.0001)], "DarkSteel", col, "Z", (0, 0, 0), 64))
    p = K.Join(name, [p] + extras + [pin] + rings)
    K.Bevel(p, 0.0005, 1, 60)
    K.Finish(p, 30)
    return p


def PistonsAndRods(s, col_p, col_r, angle=0.0, crown="flat", hbeam=False, forged=False):
    r, l = s["Throw"], s["RodLength"]
    pistons, rods = [], []
    for i, x in enumerate(s["Xs"]):
        th = math.radians(s["PinAngles"][i]) + angle
        py, pz = r * math.sin(th), r * math.cos(th)
        wz = pz + math.sqrt(l * l - py * py)
        rod = ConnectingRod(s, col_r, f"Rod{i + 1}", hbeam)
        a = math.atan2(py, wz - pz)  # R_x(a) maps +Z to (0, -sin a, cos a) = (-py, wz - pz)/l
        rod.matrix_world = Matrix.Translation((x, py, pz)) @ Matrix.Rotation(a, 4, "X")
        pis = Piston(s, col_p, f"Piston{i + 1}", crown, forged)
        pis.matrix_world = Matrix.Translation((x, 0, wz))
        pistons.append(pis)
        rods.append(rod)
    return pistons, rods


# ---------------------------------------------------------------- cylinder head
def CamYs(s, sohc):
    return [0.0] if sohc else [-0.040, 0.040]


def CylinderHead(s, col, sohc=False, cover="CoverBlack", name="CylinderHead", tunnel=0.0):
    Z, L, B = s["HeadZ"], s["HalfLen"], s["Bore"]
    hw = B / 2 + 0.046
    H = 0.118
    camz = Z + 0.098
    camys = CamYs(s, sohc)
    section = [(hw, 0), (hw, 0.050), (hw - 0.004, 0.070), (hw - 0.004, H), (-hw + 0.004, H), (-hw + 0.004, 0.070), (-hw, 0.050), (-hw, 0)]
    head = K.Prism("HeadBody", [(u, v + Z) for u, v in section], -L, L + tunnel, "CastAlu", col)
    cuts = []
    # valley: open top between the outer rails
    cuts.append(K.Box("cut", (0, 0, Z + 0.069 + 0.06), (2 * L - 0.016, 2 * hw - 0.024, 0.12), "CastAlu", col))
    # ports (intake -Y, exhaust +Y)
    for x in s["Xs"]:
        for side, w, h in ((-1, 0.034, 0.026), (1, 0.030, 0.028)):
            c = K.Prism("cut", K.RoundRect(w, h, 0.010, 4), -0.02, 0.02, "CastAlu", col, axis="Y")
            c.matrix_world = Matrix.Translation((x, side * hw, Z + 0.040))
            K.BakeTransform(c)
            cuts.append(c)
        # combustion chamber
        cuts.append(K.Lathe("cut", [(0, Z + 0.012), (B / 2 * 0.7, Z + 0.009), (B / 2 - 0.001, Z + 0.002), (B / 2 - 0.001, Z - 0.01), (0, Z - 0.01)], "CastAlu", col, "Z", (x, 0, 0), 48))
    K.Boolean(head, cuts)
    K.Bevel(head, 0.0025, 2, 50)
    parts = [head]
    # cam towers (bulkheads) and bearing caps
    for x in s["Mains"]:
        parts.append(K.Box("tower", (x, 0, Z + 0.069 + (camz - Z - 0.069) / 2), (0.016, 2 * hw - 0.026, camz - Z - 0.069), "CastAlu", col))
        for cy in camys:
            cap = K.Prism("cap", [(-0.022, -0.000), (0.022, 0), (0.022, 0.004), (0.014, 0.018), (-0.014, 0.018), (-0.022, 0.004)], -0.008, 0.008, "CastAlu", col)
            cap.matrix_world = Matrix.Translation((x, cy, camz))
            K.BakeTransform(cap)
            K.Bevel(cap, 0.002, 2, 50)
            parts.append(cap)
            for by in (-0.016, 0.016):
                parts.append(K.Cyl("capbolt", (x, cy + by, camz + 0.012), (x, cy + by, camz + 0.022), 0.0045, "DarkSteel", col, 6))
    # buckets under each lobe, plug tubes
    off = B * 0.2
    for x in s["Xs"]:
        for cy in camys:
            for vx in (-off, off):
                parts.append(K.Cyl("bucket", (x + vx, cy, Z + 0.062), (x + vx, cy, camz - 0.0175), 0.0145, "Steel", col, 28))
        parts.append(K.Cyl("plugtube", (x, PlugY(sohc), Z + 0.06), (x, PlugY(sohc), Z + H - 0.004), 0.013, "CastAlu", col, 28))
    for side in (-1, 1):
        parts.append(K.Box("headrib", (0, side * (hw + 0.002), Z + 0.072), (2 * L - 0.01, 0.008, 0.008), "CastAlu", col, 0.002, 2))
        for x in s["Mains"]:
            parts.append(K.Box("headweb", (x, side * (hw + 0.002), Z + 0.035), (0.010, 0.008, 0.06), "CastAlu", col, 0.002, 2))
    # port flanges and studs
    for x in s["Xs"]:
        for side in (-1, 1):
            fl = K.Prism("flange", K.RoundRect(0.060, 0.050, 0.008, 3), side * hw, side * (hw + 0.006), "CastAlu", col, axis="Y")
            fl.matrix_world = Matrix.Translation((x, 0, Z + 0.040))
            K.BakeTransform(fl)
            parts.append(fl)
    body = K.Join(name, parts)
    # re-cut the ports through the flanges
    cuts = []
    for x in s["Xs"]:
        for side, w, h in ((-1, 0.034, 0.026), (1, 0.030, 0.028)):
            c = K.Prism("cut", K.RoundRect(w, h, 0.010, 4), -0.04, 0.04, "CastAlu", col, axis="Y")
            c.matrix_world = Matrix.Translation((x, side * hw, Z + 0.040))
            K.BakeTransform(c)
            cuts.append(c)
    K.Boolean(body, cuts)
    K.Finish(body)
    gasket = K.Prism("HeadGasket", K.RoundRect(2 * L, 2 * (B / 2 + 0.040), 0.01, 4), Z - 0.0007, Z, "Gasket", col, axis="Z")
    gcuts = [K.Cyl("cut", (x, 0, Z - 0.01), (x, 0, Z + 0.01), B / 2 + 0.001, "Gasket", col, 56) for x in s["Xs"]]
    K.Boolean(gasket, gcuts)
    # valve cover with coil packs
    vc = ValveCover(s, col, Z + H, hw, L + tunnel / 2, cover, PlugY(sohc), tunnel / 2)
    return [body, gasket] + vc


def PlugY(sohc):
    return -0.045 if sohc else 0.0


def ValveCover(s, col, z0, hw, L, mat, py, cx=0.0):
    h = 0.045
    sec = [(hw - 0.004, 0), (hw - 0.004, 0.006), (hw - 0.010, 0.010), (hw - 0.016, h * 0.85), (hw - 0.030, h), (-hw + 0.030, h), (-hw + 0.016, h * 0.85), (-hw + 0.010, 0.010), (-hw + 0.004, 0.006), (-hw + 0.004, 0)]
    cover = K.Prism("ValveCover", [(u, v + z0) for u, v in sec], cx - L + 0.004, cx + L - 0.004, mat, col)
    # round the ends: intersect with a rounded plan
    plan = K.Prism("plan", K.RoundRect(2 * L - 0.008, 2 * hw - 0.008, 0.03, 6, cx), z0 - 0.01, z0 + h + 0.01, mat, col, axis="Z")
    K.Boolean(cover, plan, "INTERSECT")
    # centre channel for the coil packs
    chan = K.Box("cut", (cx, py, z0 + h), (2 * L - 0.07, 0.050, 0.03), mat, col, 0.008, 3)
    K.Boolean(cover, chan)
    K.Bevel(cover, 0.003, 3, 30)
    parts = [cover]
    # ribs on both shoulders
    for side in (-1, 1):
        for k in range(5):
            y = side * (0.036 + k * 0.0085)
            if abs(y - py) < 0.034:
                continue
            zt = z0 + h - (k * 0.0085) ** 1.6 * 4 + 0.002
            if zt < z0 + 0.012:
                continue
            parts.append(K.Box("rib", (cx, y, zt - 0.003), (2 * L - 0.08, 0.003, 0.006), mat, col, 0.0012, 2))
    # bolts round the flange
    for x in (cx - L + 0.03, cx - L / 3, cx + L / 3, cx + L - 0.03):
        for side in (-1, 1):
            parts.append(K.Cyl("vcbolt", (x, side * (hw - 0.012), z0 + 0.006), (x, side * (hw - 0.012), z0 + 0.016), 0.0045, "Steel", col, 6))
    cov = K.Join("ValveCover", parts)
    K.Finish(cov, 30)
    coils = []
    for x in s["Xs"]:
        c = K.Box("coil", (x, py, z0 + h - 0.006), (0.028, 0.040, 0.020), "Plastic", col, 0.005, 3)
        c2 = K.Cyl("coilboot", (x, py, z0 + h - 0.016), (x, py, z0 + h + 0.010), 0.011, "Plastic", col, 24)
        plugc = K.Box("conn", (x - 0.012, py - 0.012, z0 + h + 0.003), (0.012, 0.012, 0.010), "Amber", col, 0.002, 2)
        coils.append(K.Join(f"Coil", [c, c2, plugc]))
    coil = K.Join("CoilPacks", coils)
    K.Finish(coil, 30)
    cap = K.Lathe("OilCap", [(0, z0 + h + 0.012), (0.019, z0 + h + 0.012), (0.021, z0 + h + 0.009), (0.021, z0 + h - 0.002), (0.015, z0 + h - 0.002), (0.015, z0 + h - 0.008), (0, z0 + h - 0.008)], "Plastic", col, "Z", (L * 0.55, 0.050 if py < 0 else -0.050, 0), 40)
    K.Finish(cap)
    return [cov, coil, cap]


# ---------------------------------------------------------------- camshafts
def LobeOutline(base, lift, duration_deg=240, n=72):
    """Polar cam profile: smooth flank from base circle to nose, angles in cam degrees."""
    half = math.radians(duration_deg / 2) / 2 + 0.25  # crank to cam degrees, plus ramps
    pts = []
    for i in range(n):
        a = 2 * math.pi * i / n - math.pi
        t = abs(a) / half
        r = base + (lift * (0.5 + 0.5 * math.cos(math.pi * t)) if t < 1 else 0)
        pts.append((r * math.sin(a), r * math.cos(a)))
    return pts


def Camshafts(s, col, lift=0.0095, duration=220, sohc=False, prefix=""):
    Z, L = s["HeadZ"], s["HalfLen"]
    camz = Z + 0.098
    off = s["Bore"] * 0.2
    base = 0.0175
    objs = []
    order = [1, 3, 4, 2]  # cosmetic lobe phasing only
    fire = {c: k * 180 for k, c in enumerate(order)}
    shafts = [("Camshaft", 0.0, 0)] if sohc else [("IntakeCam", -0.040, -1), ("ExhaustCam", 0.040, 1)]
    for name, cy, side in shafts:
        name = prefix + name
        parts = [K.Cyl("shaft", (-L - 0.035, cy, camz), (L - 0.004, cy, camz), 0.0115, "Forged", col, 28)]
        for x in s["Mains"]:
            parts.append(K.Cyl("journal", (x - 0.0085, cy, camz), (x + 0.0085, cy, camz), 0.0135, "Steel", col, 32))
        for i, x in enumerate(s["Xs"]):
            # lobe nose angle in cam degrees: intake opens around 0 crank after TDC of its cycle
            ang = math.radians((fire[i + 1] + (110 if side < 0 else -110)) / 2)
            for vx in (-off, off):
                lobe = K.Prism("lobe", LobeOutline(base, lift, duration), x + vx - 0.0075, x + vx + 0.0075, "Steel", col)
                K.Bevel(lobe, 0.0008, 1, 50)
                lobe.matrix_world = Matrix.Translation((0, cy, camz)) @ Matrix.Rotation(ang, 4, "X")
                K.BakeTransform(lobe)
                parts.append(lobe)
        # hex for the wrench
        parts.append(K.Cyl("hex", (L - 0.06, cy, camz), (L - 0.05, cy, camz), 0.014, "Forged", col, 6))
        cam = K.Join(name, parts)
        K.Finish(cam, 30)
        # chain sprocket in the cam chain tunnel on the right
        teeth = []
        for k in range(36):
            a = 2 * math.pi * k / 36
            teeth += [(0.040 * math.cos(a + d), 0.040 * math.sin(a + d)) for d in (-0.035, 0.035)]
            teeth += [(0.046 * math.cos(a + math.pi / 36 + d), 0.046 * math.sin(a + math.pi / 36 + d)) for d in (-0.02, 0.02)]
        shaft_end = [K.Cyl("stub", (L - 0.004, cy, camz), (L + 0.022, cy, camz), 0.0115, "Forged", col, 28)]
        cam = K.Join(name, [cam] + shaft_end)
        pul = K.Prism(name + "Sprocket", teeth, L + 0.008, L + 0.016, "Steel", col)
        K.Bevel(pul, 0.0006, 1, 50)
        pul.matrix_world = Matrix.Translation((0, cy, camz))
        K.BakeTransform(pul)
        K.Finish(pul, 30)
        objs += [cam, pul]
    return objs
