"""REVFORGE V engines (90-degree V4 and V-twin), piece by piece.

Two banks of two cylinders. Front bank (cylinders 1, 2) leans forward, rear bank (3, 4) leans back,
90 degrees apart. Each crank pin carries a front and a rear rod side by side, so the banks are offset
along the crank by one rod width (CylinderOffsets in the catalogue). Intakes sit in the vee.
"""
import math
from mathutils import Matrix, Vector
import revforge_enginekit as K
import revforge_engineparts as E
import revforge_bikeengine as BK

V4 = {
    "Name": "V4_1000_SB", "Bore": 0.081, "Spacing": 0.088, "Stroke": 0.0484, "RodLength": 0.093, "CompressionHeight": 0.020,
    "Deck": 0.1374, "Pin": 0.018, "RodJournal": 0.036, "MainJournal": 0.040, "PinAngles": (0, 180), "CatalogPins": (0, 180, 0, 180), "BankCylinders": ((1, 2), (3, 4)),
    "Offsets": (0, 0.088, 0.021, 0.109), "BankAngle": 90, "FrontTilt": 52,
    "Throttle": 0.048, "Primary": 0.038, "Tilt": 0, "Cover": "CoverRed", "Case": "CaseBlack", "SideCover": "Magnesium",
    "Lift": 0.0100, "Duration": 250, "ItbLean": 0.0,
}

VTWIN = {
    "Name": "V2_955_SS", "Bore": 0.100, "Spacing": 0.100, "Stroke": 0.0608, "RodLength": 0.124, "CompressionHeight": 0.027,
    "Deck": 0.1817, "Pin": 0.022, "RodJournal": 0.044, "MainJournal": 0.048, "PinAngles": (0,), "CatalogPins": (0, 0),
    "Offsets": (0, 0.026), "BankCylinders": ((1,), (2,)), "BankAngle": 90, "FrontTilt": 62,
    "Throttle": 0.062, "Primary": 0.045, "Tilt": 0, "Cover": "CoverRed", "Case": "CastAlu", "SideCover": "CaseBlack",
    "Lift": 0.0121, "Duration": 231, "ItbLean": 0.0,
}

# V4 R top end on the 1103's longer stroke and taller deck
V4_1103 = dict(V4, Name="V4_1103_SB", Stroke=0.0535, Deck=0.1405)


def Banks(s):
    """Per-bank specs, each with its cylinder-frame to engine-frame matrix in s["M"]."""
    k = s["Scale"]
    offs = [o / k for o in s["Offsets"]]
    centre = sum(offs) / len(offs)
    ft = math.radians(s["FrontTilt"])
    rt = ft - math.radians(s["BankAngle"])  # negative: leans back
    banks = []
    for (name, tilt, flip), cylinders in zip((("Front", ft, False), ("Rear", rt, True)), s["BankCylinders"]):
        b = dict(s)
        bank_offs = [offs[c - 1] for c in cylinders]
        bx = sum(bank_offs) / len(bank_offs) - centre
        m = Matrix.Translation((bx, 0, 0)) @ Matrix.Rotation(-tilt, 4, "X")
        if flip:
            m = m @ Matrix.Rotation(math.pi, 4, "Z")  # intake side faces into the vee
        # flipping the rear bank reverses its cylinder order along the crank
        order = list(reversed(cylinders)) if flip else list(cylinders)
        b["PinAngles"] = tuple(s["CatalogPins"][c - 1] for c in order)
        b["Numbers"] = tuple(order)
        b["Spacing"] = abs(bank_offs[1] - bank_offs[0]) if len(bank_offs) > 1 else s["Spacing"]
        b = E.Geometry(b)
        b["M"] = m
        b["BankName"] = name
        b["TiltRad"] = tilt
        b["Flip"] = flip
        banks.append(b)
    return banks


def Rename(objs, suffix):
    for o in objs:
        o.name = o.name.split(".")[0] + suffix
        o.data.name = o.name
    return objs


def Header(s, banks, col):
    pr = s["Primary"] / 2
    Z, B = s["HeadZ"], s["Bore"]
    hw = B / 2 + 0.046
    flanges, pipes = [], []
    lanes = {("Front", 0): -0.045, ("Front", 1): 0.015, ("Rear", 0): -0.015, ("Rear", 1): 0.045}
    for b in banks:
        T = b["M"]
        out = T.to_3x3() @ Vector((0, 1, 0))
        for i, x in enumerate(b["Xs"]):
            p0 = T @ Vector((x, hw + 0.006, Z + 0.040))
            fl = K.Prism("flange", K.RoundRect(0.056, 0.048, 0.006, 3), 0, 0.008, "Stainless", col, axis="Y")
            fl.matrix_world = Matrix.Translation(p0) @ T.to_3x3().to_4x4()
            K.BakeTransform(fl)
            flanges.append(fl)
            g = p0.x * 0.75
            if b["BankName"] == "Front":
                pts = [p0, p0 + out * 0.045, Vector((p0.x * 0.9, 0.17, -0.06)), Vector((g * 1.2, 0.12, -0.150)), Vector((g, 0.0, -0.168)), Vector((g * 0.7, -0.10, -0.170))]
            else:
                pts = [p0, p0 + out * 0.045, Vector((p0.x * 0.9, -0.33, 0.05)), Vector((g * 1.1, -0.34, -0.09)), Vector((g * 0.9, -0.28, -0.165)), Vector((g * 0.7, -0.20, -0.170))]
            pipes.append(K.Pipe(f"Primary{b['BankName']}{i + 1}", [tuple(p) for p in pts], pr, "HeatBlue", col, 10, 24))
    fl = K.Join("ExhaustFlanges", flanges)
    K.Finish(fl)
    # front pipes merge rearward, rear pipes merge forward, into one collector box under the gearbox
    box = K.Box("collector", (0, -0.15, -0.172), (0.14, 0.11, pr * 3.2), "Stainless", col, 0.018, 4)
    link = K.Pipe("link", [(0.05, -0.17, -0.172), (0.11, -0.24, -0.16), (0.15, -0.34, -0.12)], pr * 1.7, "Stainless", col, 8, 28)
    hdr = K.Join("Header", pipes + [box, link])
    K.Finish(hdr, 30)
    return [fl, hdr]


def Build(spec=V4, angle=math.radians(40), scale=False):
    s = BK.Normalized(spec)
    # crank: two pins, each carrying a front and a rear rod
    s["RodJournalWidth"] = 0.043
    s["Counterweight"] = 0.050
    root = K.Collection("Engine_" + s["Name"])
    cols = {c: K.Collection(c, root) for c in ("Block", "Crankshaft", "Pistons", "ConnectingRods", "CylinderHead", "Camshaft", "Intake", "Exhaust", "Flywheel")}
    banks = Banks(s)
    blockL = max(0.150, max(abs(b["M"].translation.x) + b["HalfLen"] for b in banks))
    case = dict(s)
    case["HalfLen"] = blockL
    parts = {c: [] for c in cols}
    parts["Block"] += BK.Crankcase(case, cols["Block"])
    crank = dict(s)
    crank["HalfLen"] = blockL
    parts["Crankshaft"] += E.Crankshaft(crank, cols["Crankshaft"], angle, True, "Crankshaft")
    parts["Flywheel"] += BK.RotorAndClutch(case, cols["Flywheel"])
    for b in banks:
        suf = b["BankName"]
        parts["Block"] += Rename(BK.CylinderBlock(b, cols["Block"]), suf)
        # slider-crank in the bank's own frame: pin angle seen from the bank axis
        a = angle - b["TiltRad"]
        if b["Flip"]:
            a = -a
        p, r = E.PistonsAndRods(b, cols["Pistons"], cols["ConnectingRods"], a, "dome", False, True)
        idx = b["Numbers"]
        for o, n in zip(p, idx):
            o.name = f"Piston{n}"
        for o, n in zip(r, idx):
            o.name = f"Rod{n}"
        for o in p + r:
            K.BakeTransform(o)
        parts["Pistons"] += BK.TiltAll(b, p)
        parts["ConnectingRods"] += BK.TiltAll(b, r)
        parts["CylinderHead"] += Rename(BK.TiltAll(b, E.CylinderHead(b, cols["CylinderHead"], cover=b["Cover"], tunnel=0.030)), suf)
        parts["Camshaft"] += Rename(BK.TiltAll(b, E.Camshafts(b, cols["Camshaft"], b["Lift"] / b["Scale"], b["Duration"])), suf)
        parts["Intake"] += Rename(BK.ThrottleBodies(b, cols["Intake"]), suf)
    parts["Exhaust"] += Header(s, banks, cols["Exhaust"])
    s["Tilt"] = s["FrontTilt"]
    if scale:
        for objs in parts.values():
            for o in objs:
                o.data.transform(Matrix.Scale(s["Scale"], 4))
    return s, parts
