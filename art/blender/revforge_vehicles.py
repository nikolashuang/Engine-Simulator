"""REVFORGE chassis shells: hatchback, coupe and supersport bike (fictional).

Each shell is the body of one chassis part (collection named by the part id), without wheels or
aero: those are separate parts (revforge_parts.py) that mount onto it, so players build their
own vehicle and the presets are just part combinations.
"""

import math

import bpy
from mathutils import Matrix

import revforge_common as C

# ---------------------------------------------------------------------------------------------
# Cars: a lower body loft plus a cabin loft, wheel arches cut with booleans

def LowerSection(w, zb, zt, zc):
    # Edges: 0 floor, 1 sill chamfer, 2 side, 3 lamp band, 4 shoulder, 5 hood edge, 6 hood centre
    return [(0, zb), (w - 0.07, zb), (w, zb + 0.14), (w, zt - 0.2), (w, zt - 0.1), (w - 0.06, zt), (w * 0.5, zc + 0.01), (0, zc)]


def CabinSection(wb, wt, zBelt, zRoof):
    return [(0, zBelt - 0.02), (wb, zBelt - 0.02), (wb, zBelt), (wt, zRoof - 0.04), (wt * 0.6, zRoof), (0, zRoof)]


def Interpolate(stations, y, index):
    for (y1, *a), (y2, *b) in zip(stations, stations[1:]):
        if y2 <= y <= y1:
            t = (y - y1) / (y2 - y1)
            return a[index] + (b[index] - a[index]) * t
    raise ValueError(y)


def BuildCar(spec):
    """Car body shell for one chassis part: no wheels or aero (those are separate parts)."""
    collection = C.Collection(spec["Id"])
    C.ClearCollection(collection)
    lower = spec["Lower"]
    lastLower = len(lower) - 2

    def LowerMaterial(segment, edge):
        if edge == 0:
            return 2  # Underside
        if edge == 3 and segment == 0:
            return 3  # Headlights wrap the nose corners, flush with the body
        if edge == 3 and segment == lastLower:
            return 4  # Tail lights wrap the rear corners
        return 0

    body = C.Loft(
        "Body",
        [(y, LowerSection(w, zb, zt, zc)) for y, w, zb, zt, zc in lower],
        LowerMaterial,
        ["Paint", "Glass", "Trim", "HeadLight", "TailLight"],
        collection,
    )
    cabinStations = spec["Cabin"]
    last = len(cabinStations) - 2

    def CabinMaterial(segment, edge):
        if edge >= 3:  # Roof: windscreen first segment, rear glass last
            return 1 if segment in (0, last) else 0
        if edge == 2:  # Side glass
            return 1
        return 0

    cabin = C.Loft(
        "Cabin",
        [(y, CabinSection(wb, wt, Interpolate(lower, y, 2), zr)) for y, wb, wt, zr in cabinStations],
        CabinMaterial,
        ["Paint", "Glass", "Trim"],
        collection,
    )
    radius = spec["WheelRadius"]
    cutters = []
    for axleY in (spec["FrontAxle"], spec["RearAxle"]):
        cutter = C.Cylinder("Arch", (-2, axleY, radius - 0.02), (2, axleY, radius - 0.02), radius + 0.06, "Trim", collection, segments=24)
        cutters.append(cutter)
    C.BooleanCut(body, cutters)

    front, rear = lower[0][0], lower[-1][0]
    width = max(w for _, w, *_ in lower)
    parts = [body, cabin]
    # Bumpers, grille, diffuser, mirrors, exhaust
    parts.append(C.Box("Grille", (0, front - 0.03, spec["GrilleZ"]), (width * 1.1, 0.08, 0.16), "Trim", collection))
    parts.append(C.Box("Diffuser", (0, rear + 0.08, 0.24), (width * 1.5, 0.2, 0.1), "Trim", collection))
    beltAtMirror = Interpolate(lower, spec["MirrorY"], 2)
    for side in (-1, 1):
        parts.append(C.Box("Mirror", (side * (width + 0.04), spec["MirrorY"], beltAtMirror + 0.04), (0.12, 0.08, 0.07), "Paint", collection))
        parts.append(C.Box("SideSkirt", (side * (width - 0.01), (spec["FrontAxle"] + spec["RearAxle"]) / 2, 0.2), (0.05, abs(spec["FrontAxle"] - spec["RearAxle"]) - 2 * radius - 0.1, 0.07), "Trim", collection))
    for x in spec["ExhaustX"]:
        parts.append(C.Cylinder("Exhaust", (x, rear + 0.2, 0.27), (x, rear - 0.04, 0.27), 0.04, "Metal", collection, segments=10))
    C.Join("Body", parts)

    # Light bar across the tail panel, level with the corner lamps
    _, rearWidth, _, rearBelt, _ = lower[-1]
    C.Box("Lights", (0, rear, rearBelt - 0.15), (2 * rearWidth - 0.1, 0.02, 0.07), "TailLight", collection)

    for obj in collection.objects:
        C.ShadeByAngle(obj)
    return collection


def CarMounts(spec):
    """Wheel mounts: axle centres at standard ride height (m, chassis frame)."""
    track, radius = spec["TrackHalf"], spec["WheelRadius"]
    return {
        "WheelFL": (-track, spec["FrontAxle"], radius),
        "WheelFR": (track, spec["FrontAxle"], radius),
        "WheelRL": (-track, spec["RearAxle"], radius),
        "WheelRR": (track, spec["RearAxle"], radius),
    }


# Axles and wheel radius match the chassis parts in src/shared/Vehicle/VehiclePartConfig.luau
HATCHBACK = {
    "Id": "CHASSIS_HATCH_FWD",
    "Name": "Hatchback",
    # y, half width, bottom, beltline, centre top
    "Lower": [
        (1.98, 0.70, 0.30, 0.62, 0.60),
        (1.85, 0.82, 0.22, 0.76, 0.73),
        (1.50, 0.86, 0.19, 0.84, 0.81),
        (0.80, 0.86, 0.18, 0.92, 0.90),
        (-0.80, 0.86, 0.18, 0.95, 0.95),
        (-1.60, 0.85, 0.20, 0.95, 0.95),
        (-1.88, 0.80, 0.26, 0.92, 0.92),
        (-1.97, 0.70, 0.36, 0.88, 0.88),
    ],
    # y, half width at belt, half width at roof, roof height
    "Cabin": [
        (0.78, 0.83, 0.80, 0.93),
        (-0.05, 0.81, 0.66, 1.46),
        (-1.45, 0.80, 0.64, 1.45),
        (-1.84, 0.76, 0.66, 1.00),
    ],
    "FrontAxle": 1.28,
    "RearAxle": -1.32,  # Wheelbase 2.6 m
    "WheelRadius": 0.31,
    "TyreWidth": 0.2,
    "TrackHalf": 0.76,
    "GrilleZ": 0.42,
    "MirrorY": 0.62,
    "ExhaustX": [0.45],
}

COUPE = {
    "Id": "CHASSIS_COUPE_RWD",
    "Name": "Coupe",
    "Lower": [
        (2.28, 0.72, 0.28, 0.55, 0.53),
        (2.15, 0.86, 0.20, 0.67, 0.64),
        (1.70, 0.92, 0.17, 0.73, 0.70),
        (0.60, 0.92, 0.16, 0.80, 0.78),
        (-0.90, 0.92, 0.16, 0.84, 0.84),
        (-1.60, 0.94, 0.17, 0.86, 0.86),
        (-2.10, 0.88, 0.22, 0.85, 0.85),
        (-2.22, 0.78, 0.32, 0.82, 0.82),
    ],
    "Cabin": [
        (0.56, 0.86, 0.84, 0.81),
        (-0.35, 0.82, 0.62, 1.26),
        (-0.95, 0.80, 0.60, 1.25),
        (-1.98, 0.80, 0.72, 0.87),
    ],
    "FrontAxle": 1.30,
    "RearAxle": -1.20,  # Wheelbase 2.5 m
    "WheelRadius": 0.32,
    "TyreWidth": 0.25,
    "TrackHalf": 0.8,
    "GrilleZ": 0.38,
    "MirrorY": 0.42,
    "ExhaustX": [-0.5, -0.38, 0.38, 0.5],
}

# ---------------------------------------------------------------------------------------------
# Supersport bike (600 class proportions: 1.37 m wheelbase, 0.85 m seat, sharp nose, high short
# tail). Every outline below was measured off a side-view blueprint at 573 px/m (proportions only,
# fictional styling, no badges). Bodywork is a dense loft along y whose top, bottom and width follow
# those outlines exactly, with crisp chines from angled sections instead of a subdivided blob.

FRONT_AXLE, REAR_AXLE = 0.685, -0.685
FRONT_RADIUS, REAR_RADIUS = 0.30, 0.315  # 120/70 and 180/55 tyres on 17 inch rims
RIM_RADIUS = 0.216
RAKE = math.radians(23.5)
FORK_LENGTH = 0.62  # Axle to top clamp
SWINGARM_PIVOT = (-0.27, 0.53)
BIKE_STEP = 0.012  # m between loft stations


def Curve(points):
    """Smooth curve through (y, value) points (Catmull-Rom), as a function of y."""
    points = sorted(points)

    def At(y):
        if y <= points[0][0]:
            return points[0][1]
        if y >= points[-1][0]:
            return points[-1][1]
        for i in range(len(points) - 1):
            (y1, v1), (y2, v2) = points[i], points[i + 1]
            if y1 <= y <= y2:
                y0, v0 = points[i - 1] if i > 0 else (2 * y1 - y2, 2 * v1 - v2)
                y3, v3 = points[i + 2] if i + 2 < len(points) else (2 * y2 - y1, 2 * v2 - v1)
                t = (y - y1) / (y2 - y1)
                m1 = (v2 - v0) / (y2 - y0) * (y2 - y1)
                m2 = (v3 - v1) / (y3 - y1) * (y2 - y1)
                t2, t3 = t * t, t * t * t
                return (2 * t3 - 3 * t2 + 1) * v1 + (t3 - 2 * t2 + t) * m1 + (-2 * t3 + 3 * t2) * v2 + (t3 - t2) * m2
        return points[-1][1]
    return At


def SilhouetteLoft(name, y0, y1, top, bottom, width, section, material, materials, collection):
    """Loft from y0 to y1 whose side outline is bottom(y)..top(y) and half width width(y).
    material(y, edge) picks each face's material from its position and section edge."""
    count = max(int((y1 - y0) / BIKE_STEP), 2)
    ys = [y0 + (y1 - y0) * i / count for i in range(count + 1)]
    stations = [(y, section(max(width(y), 0.004), bottom(y), max(top(y), bottom(y) + 0.004))) for y in ys]
    loft = C.Loft(name, stations, lambda segment, edge: material((ys[segment] + ys[segment + 1]) / 2, edge), materials, collection)
    C.ShadeByAngle(loft, 32)
    return loft


def FairingSection(w, zb, zt):
    h = zt - zb
    # Edges: 0 belly, 1 lower chine, 2 lower side, 3 upper side, 4 shoulder, 5 top chine, 6 top
    return [(0, zb), (0.5 * w, zb), (0.9 * w, zb + 0.12 * h), (w, zb + 0.45 * h), (0.97 * w, zb + 0.78 * h), (0.85 * w, zb + 0.95 * h), (0.5 * w, zt), (0, zt)]


def TankSection(w, zb, zt):
    h = zt - zb
    return [(0, zb), (0.6 * w, zb), (0.95 * w, zb + 0.3 * h), (w, zb + 0.6 * h), (0.8 * w, zb + 0.9 * h), (0.4 * w, zt), (0, zt)]


def TailSection(w, zb, zt):
    h = zt - zb
    # Edges: 0 underside, 1 lower chine, 2 side, 3 upper chine, 4 top
    return [(0, zb), (0.6 * w, zb), (w, zb + 0.35 * h), (0.9 * w, zb + 0.85 * h), (0.5 * w, zt), (0, zt)]


def SeatSection(w, zb, zt):
    return [(0, zb), (w, zb), (w, zt - 0.025), (0.85 * w, zt - 0.006), (0.5 * w, zt), (0, zt)]


def TaperBeam(name, p1, p2, size1, size2, material, collection):
    """Box from p1 to p2 whose (width, height) goes from size1 to size2."""
    matrix, length = C._AlignMatrix(p1, p2)
    bm = C.bmesh.new()
    bmesh_cube = C.bmesh.ops.create_cube(bm, size=1.0)
    for vert in bmesh_cube["verts"]:
        w, h = size2 if vert.co.z > 0 else size1
        vert.co.x *= w
        vert.co.y *= h
        vert.co.z *= length
    C.bmesh.ops.transform(bm, matrix=matrix, verts=bm.verts)
    return C.ObjectFromBmesh(name, bm, [material], collection)


# Side outlines (y, z) and half widths, from the blueprint
FAIRING_TOP = Curve([(-0.395, 0.16), (-0.36, 0.24), (-0.29, 0.31), (-0.20, 0.37), (-0.10, 0.45), (0.0, 0.58), (0.05, 0.68), (0.10, 0.75),
                     (0.20, 0.785), (0.35, 0.80), (0.45, 0.85), (0.52, 0.94), (0.60, 0.955), (0.68, 0.92), (0.74, 0.87), (0.80, 0.80)])
FAIRING_BOTTOM = Curve([(-0.395, 0.15), (-0.30, 0.15), (-0.10, 0.17), (0.10, 0.20), (0.30, 0.235), (0.38, 0.25), (0.42, 0.30), (0.46, 0.42),
                        (0.52, 0.56), (0.60, 0.63), (0.70, 0.71), (0.74, 0.735), (0.80, 0.765)])
FAIRING_WIDTH = Curve([(-0.395, 0.13), (-0.20, 0.17), (0.0, 0.19), (0.20, 0.20), (0.40, 0.21), (0.52, 0.20), (0.60, 0.18), (0.68, 0.14), (0.74, 0.09), (0.80, 0.025)])
TANK_TOP = Curve([(-0.20, 0.86), (-0.12, 0.93), (0.05, 0.99), (0.22, 0.97), (0.32, 0.94), (0.37, 0.91)])
TANK_WIDTH = Curve([(-0.20, 0.09), (-0.10, 0.17), (0.05, 0.20), (0.20, 0.19), (0.30, 0.15), (0.37, 0.09)])
TAIL_TOP = Curve([(-0.98, 1.02), (-0.80, 1.015), (-0.65, 1.0), (-0.57, 0.98), (-0.50, 0.89), (-0.42, 0.81), (-0.30, 0.80), (-0.20, 0.80)])
TAIL_BOTTOM = Curve([(-0.98, 0.95), (-0.85, 0.89), (-0.73, 0.855), (-0.60, 0.81), (-0.50, 0.77), (-0.42, 0.72), (-0.30, 0.67), (-0.20, 0.64)])
TAIL_WIDTH = Curve([(-0.98, 0.035), (-0.85, 0.08), (-0.70, 0.11), (-0.55, 0.14), (-0.42, 0.155), (-0.20, 0.15)])
MID_TOP = Curve([(-0.21, 0.775), (0.0, 0.785), (0.16, 0.79)])
MID_BOTTOM = Curve([(-0.21, 0.56), (-0.05, 0.51), (0.16, 0.56)])
MID_WIDTH = Curve([(-0.21, 0.14), (0.0, 0.175), (0.16, 0.18)])
SCREEN_TOP = Curve([(0.455, 1.115), (0.49, 1.11), (0.54, 1.07), (0.60, 1.02), (0.665, 0.955)])
SCREEN_WIDTH = Curve([(0.455, 0.05), (0.49, 0.09), (0.54, 0.12), (0.60, 0.13), (0.665, 0.125)])


def FairingMaterial(y, edge):
    if edge <= 1:
        return 1  # Black chin and belly
    if edge in (3, 4) and 0.69 <= y <= 0.775:
        return 2  # Headlights set into the nose sides
    if edge == 2 and y <= 0.46:
        return 1  # Black lower fairing (two-tone)
    return 0


def MidMaterial(y, edge):
    if edge == 2 and -0.10 <= y <= 0.10:
        return 1  # Slim vent line
    return 0


def TailMaterial(y, edge):
    if edge <= 1 and y < -0.50:
        return 1
    if edge == 4 and -0.78 <= y <= -0.57:
        return 2  # Pillion seat cover
    return 0


BIKE_MOUNTS = {"WheelF": (0, FRONT_AXLE, FRONT_RADIUS), "WheelR": (0, REAR_AXLE, REAR_RADIUS)}


def BuildBike():
    """Supersport frame and bodywork for CHASSIS_SUPERSPORT: no wheels or aero."""
    collection = C.Collection("CHASSIS_SUPERSPORT")
    C.ClearCollection(collection)
    parts = [
        SilhouetteLoft("Fairing", -0.395, 0.80, FAIRING_TOP, FAIRING_BOTTOM, FAIRING_WIDTH, FairingSection, FairingMaterial,
                       ["Paint", "Accent", "HeadLight", "Metal"], collection),
        # Side panel between the tank and the engine
        SilhouetteLoft("MidPanel", -0.21, 0.16, MID_TOP, MID_BOTTOM, MID_WIDTH, FairingSection, MidMaterial, ["Paint", "Accent"], collection),
        SilhouetteLoft("Tank", -0.20, 0.37, TANK_TOP, lambda y: 0.78, TANK_WIDTH, TankSection, lambda y, e: 0, ["Paint"], collection),
        SilhouetteLoft("Tail", -0.98, -0.20, TAIL_TOP, TAIL_BOTTOM, TAIL_WIDTH, TailSection, TailMaterial, ["Paint", "Accent", "Seat"], collection),
        SilhouetteLoft("Seat", -0.56, -0.17, lambda y: 0.855 + 0.06 * max(0.0, (y + 0.24) / 0.07) if y > -0.24 else 0.855, lambda y: 0.77,
                       Curve([(-0.56, 0.12), (-0.45, 0.15), (-0.28, 0.15), (-0.17, 0.09)]), SeatSection, lambda y, e: 0, ["Seat"], collection),
        # Engine, seen behind the open rear of the fairing
        C.Box("Crankcase", (0, -0.03, 0.36), (0.30, 0.36, 0.28), "Trim", collection),
        C.Box("Cylinders", (0, 0.13, 0.58), (0.28, 0.20, 0.28), "Trim", collection, rotation=Matrix.Rotation(math.radians(-35), 3, "X")),
        C.Cylinder("ClutchCover", (0.15, -0.06, 0.42), (0.175, -0.06, 0.42), 0.10, "Metal", collection, segments=24),
        C.Cylinder("StatorCover", (-0.15, 0.08, 0.40), (-0.172, 0.08, 0.40), 0.08, "Metal", collection, segments=24),
        # Exhaust: under-tail silencer (the link pipe runs hidden inside the tail)
        C.Cylinder("Silencer", (0, -0.80, 0.865), (0, -0.985, 0.925), 0.052, "Metal", collection, segments=18),
        C.Cylinder("SilencerTip", (0, -0.985, 0.925), (0, -1.0, 0.93), 0.040, "Trim", collection, segments=18),
        C.ArcShell("Hugger", (REAR_AXLE, REAR_RADIUS), REAR_RADIUS + 0.018, 0.17, math.radians(50), math.radians(118), 0.012, "Accent", collection, steps=16),
        C.ArcShell("Fender", (FRONT_AXLE, FRONT_RADIUS), FRONT_RADIUS + 0.022, 0.13, math.radians(35), math.radians(140), 0.012, "Paint", collection, steps=20),
        C.Box("TopClamp", (0, 0.44, 0.875), (0.20, 0.08, 0.03), "Metal", collection, rotation=Matrix.Rotation(RAKE, 3, "X")),
        C.Box("Steering", (0, 0.43, 0.82), (0.07, 0.07, 0.10), "Metal", collection, rotation=Matrix.Rotation(RAKE, 3, "X")),
    ]
    forkDirection = (-math.sin(RAKE), math.cos(RAKE))
    def ForkPoint(distance):
        return (FRONT_AXLE + forkDirection[0] * distance, FRONT_RADIUS + forkDirection[1] * distance)
    pivotY, pivotZ = SWINGARM_PIVOT
    for side in (-1, 1):
        parts += [
            # Upside-down forks: gold lower legs, black tubes up to the clamps
            C.Cylinder("ForkLower", (side * 0.085, FRONT_AXLE, FRONT_RADIUS), (side * 0.085, *ForkPoint(0.30)), 0.026, "Fork", collection, segments=14),
            C.Cylinder("ForkUpper", (side * 0.085, *ForkPoint(0.30)), (side * 0.085, *ForkPoint(FORK_LENGTH)), 0.031, "Trim", collection, segments=14),
            C.Cylinder("Disc", (side * 0.068, FRONT_AXLE, FRONT_RADIUS), (side * 0.074, FRONT_AXLE, FRONT_RADIUS), 0.155, "Metal", collection, segments=28),
            C.Box("Caliper", (side * 0.09, FRONT_AXLE - 0.13, FRONT_RADIUS + 0.04), (0.035, 0.05, 0.11), "Trim", collection, rotation=Matrix.Rotation(math.radians(20), 3, "X")),
            C.Cylinder("Clipon", (side * 0.09, 0.45, 0.88), (side * 0.31, 0.38, 0.86), 0.016, "Trim", collection, segments=8),
            C.Cylinder("Grip", (side * 0.22, 0.408, 0.868), (side * 0.32, 0.376, 0.858), 0.019, "Tyre", collection, segments=10),
            # Aluminium twin-spar frame from the steering head to the swingarm pivot
            C.Beam("Spar", (side * 0.13, 0.34, 0.74), (side * 0.15, pivotY + 0.03, pivotZ + 0.06), 0.035, 0.09, "Metal", collection),
            C.Beam("PivotPlate", (side * 0.15, pivotY + 0.01, pivotZ + 0.08), (side * 0.15, pivotY + 0.01, pivotZ - 0.06), 0.03, 0.08, "Metal", collection),
            TaperBeam("Swingarm", (side * 0.13, pivotY, pivotZ), (side * 0.12, REAR_AXLE, REAR_RADIUS), (0.045, 0.13), (0.04, 0.06), "Trim", collection),
            C.Box("Mirror", (side * 0.245, 0.585, 1.035), (0.10, 0.035, 0.055), "Accent", collection, rotation=Matrix.Rotation(side * math.radians(12), 3, "Z")),
            C.Beam("MirrorStalk", (side * 0.17, 0.60, 0.94), (side * 0.22, 0.59, 1.01), 0.012, 0.012, "Accent", collection),
            C.Beam("Rearset", (side * 0.17, -0.16, 0.64), (side * 0.185, -0.33, 0.40), 0.018, 0.05, "Metal", collection),
            C.Cylinder("Peg", (side * 0.17, -0.32, 0.40), (side * 0.27, -0.32, 0.40), 0.013, "Metal", collection, segments=8),
            C.Cylinder("Signal", (side * 0.05, -0.93, 0.90), (side * 0.11, -0.93, 0.90), 0.012, "Board", collection, segments=8),
        ]
    parts.append(C.Cylinder("RearDisc", (-0.10, REAR_AXLE, REAR_RADIUS), (-0.106, REAR_AXLE, REAR_RADIUS), 0.11, "Metal", collection, segments=24))
    body = C.Join("Body", parts)
    C.ShadeByAngle(body, 32)

    # Raked screen: a thin bubble from the nose up and back over the clocks
    screenBase = lambda y: max(FAIRING_TOP(y), 0.95 + (0.665 - y) / 0.21 * 0.13) - 0.015
    screen = SilhouetteLoft("Glass", 0.455, 0.665, SCREEN_TOP, screenBase, SCREEN_WIDTH,
                            lambda w, zb, zt: [(0, zb), (w, zb), (0.85 * w, zb + 0.6 * (zt - zb)), (0.45 * w, zt), (0, zt)],
                            lambda y, e: 0, ["Glass"], collection)
    C.ShadeByAngle(screen, 60)
    lights = [C.Box("Tail", (0, -0.982, 0.985), (0.06, 0.02, 0.035), "TailLight", collection)]
    C.Join("Lights", lights)
    return collection


CARS = (HATCHBACK, COUPE)


def BuildShells():
    """Build every chassis shell; returns {chassis id: wheel mounts}."""
    mounts = {}
    for spec in CARS:
        BuildCar(spec)
        mounts[spec["Id"]] = CarMounts(spec)
    BuildBike()
    mounts["CHASSIS_SUPERSPORT"] = dict(BIKE_MOUNTS)
    return mounts
