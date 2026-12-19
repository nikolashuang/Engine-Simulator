"""REVFORGE chassis shells: hatchback, coupe and supersport bike (fictional; the bike model lives in revforge_bike).

Each shell is the body of one chassis part (collection named by the part id), without wheels or
aero: those are separate parts (revforge_parts.py) that mount onto it, so players build their
own vehicle and the presets are just part combinations.
"""

import math

import bpy
from mathutils import Matrix

import revforge_bike as B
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
# Supersport bike: modelled in revforge_bike (traced from a measured side view, proportions only,
# fictional styling, no badges). The chassis part is everything but the wheels; the wheels are the
# TYRES and RIMS parts (revforge_parts). Mount numbers come from that model.

FRONT_AXLE, REAR_AXLE = B.FRONT_AXLE, B.REAR_AXLE
FRONT_RADIUS, REAR_RADIUS = B.FRONT_RADIUS, B.REAR_RADIUS  # 120/70 and 180/55 tyres on 17 inch rims
RIM_RADIUS = 0.216  # 17 inch bead seat; the revforge_bike rim flange reaches B.RIM_RADIUS

BIKE_MOUNTS = {"WheelF": (0, FRONT_AXLE, FRONT_RADIUS), "WheelR": (0, REAR_AXLE, REAR_RADIUS)}


BIKE_CHUNK_TRIANGLES = 18000  # Roblox imports at most 20k triangles per mesh


def BuildBike():
    """Supersport frame and bodywork for CHASSIS_SUPERSPORT: no wheels or aero.

    The model is a few hundred small objects. They are joined into a few chunks (Body1, Body2, ...)
    of at most BIKE_CHUNK_TRIANGLES each, so the export, which splits every object by material,
    gives a few dozen MeshParts that all stay under Roblox's per-mesh triangle limit."""
    collection = C.Collection("CHASSIS_SUPERSPORT")
    C.ClearCollection(collection)
    chunks, size = [[]], 0
    for obj in B.BuildChassisOnly(collection):
        triangles = sum(len(poly.vertices) - 2 for poly in obj.data.polygons)
        if chunks[-1] and size + triangles > BIKE_CHUNK_TRIANGLES:
            chunks.append([])
            size = 0
        chunks[-1].append(obj)
        size += triangles
    for index, objects in enumerate(chunks):
        B.K.Join(f"Body{index + 1}", objects)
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
