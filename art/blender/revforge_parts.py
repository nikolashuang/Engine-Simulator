"""REVFORGE vehicle parts: chassis shells, tyres, rims and aero, plus the Luau mount config.

Players build a vehicle from parts (src/shared/Vehicle/VehiclePartConfig.luau); presets are just
part combinations. Every visual part is exported here:

    CHASSIS_*.glb  body shell in the chassis frame (origin on the ground between the wheels)
    Tyres.glb      one mesh per tyre part, axle on X through the origin, tread facing +X outboard
    Rims.glb       rim designs (cosmetic), same frame as the tyres
    Aero.glb       aero parts per chassis, modelled in that chassis frame

Every file has an Anchor cube at its origin so the Roblox import can recover the frame.
WriteMountConfig writes src/client/Vehicles/VehicleModelConfig.luau from the same numbers.

Run inside Blender:  import revforge_parts; revforge_parts.BuildAll(); revforge_parts.ExportAll(folder)
"""

import math
import os

import bmesh
import bpy
from mathutils import Matrix, Vector

import revforge_common as C
import revforge_vehicles as V

CAR_TYRE_RADIUS = 0.31  # Nominal: Roblox scales car tyres and rims by chassis WheelRadius / this
CAR_RIM_RADIUS = 0.20
CAR_RIM_WIDTH = 0.20

# id: width, rim radius, shoulder radius (m); outer radius is CAR_TYRE_RADIUS
CAR_TYRES = {
    "TYRE_CAR_ECO": (0.185, 0.19, 0.035),
    "TYRE_CAR_STREET": (0.205, 0.20, 0.03),
    "TYRE_CAR_SPORT": (0.235, 0.215, 0.018),
    "TYRE_CAR_DRAG": (0.300, 0.165, 0.07),
}

# id: (front width, rear width, crown roundness 0..1); radii from the bike chassis
BIKE_TYRES = {
    "TYRE_BIKE_STREET": (0.12, 0.18, 0.9),
    "TYRE_BIKE_SPORT": (0.12, 0.18, 1.0),
    "TYRE_BIKE_SLICK": (0.125, 0.19, 1.0),
}

RIMS = ("RIM_CAR_SPOKE5", "RIM_CAR_MESH", "RIM_CAR_DISH", "RIM_BIKE_SPLIT")
DEFAULT_RIMS = {"CHASSIS_HATCH_FWD": "RIM_CAR_SPOKE5", "CHASSIS_COUPE_RWD": "RIM_CAR_MESH", "CHASSIS_SUPERSPORT": "RIM_BIKE_SPLIT"}


def Anchor(collection):
    C.Box("Anchor", (0, 0, 0), (0.05, 0.05, 0.05), "Trim", collection)


def Revolve(bm, profile, segments, closed=True):
    """Revolve (radius, x) points about the X axis; returns the new faces."""
    rings = []
    for k in range(segments):
        t = 2 * math.pi * k / segments
        rings.append([bm.verts.new((x, r * math.cos(t), r * math.sin(t))) for r, x in profile])
    n = len(profile)
    faces = []
    for k in range(segments):
        a, b = rings[k], rings[(k + 1) % segments]
        for i in range(n if closed else n - 1):
            j = (i + 1) % n
            faces.append(bm.faces.new((a[i], b[i], b[j], a[j])))
    return faces


def Finish(name, bm, materials, collection, smoothMaterials=(0,)):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    obj = C.ObjectFromBmesh(name, bm, materials, collection)
    for polygon in obj.data.polygons:
        polygon.use_smooth = polygon.material_index in smoothMaterials
    return obj


# ---------------------------------------------------------------------------------------------
# Tyres


def CarTyre(name, width, rimRadius, shoulder, collection, radius=CAR_TYRE_RADIUS):
    half = width / 2
    profile = [(rimRadius + 0.008, -half * 0.86), ((rimRadius + radius - shoulder) / 2, -half - 0.006)]
    for i in range(5):  # Shoulder arc from the sidewall to the tread
        a = math.pi / 2 * i / 4
        profile.append((radius - shoulder + shoulder * math.sin(a), -half + shoulder - shoulder * math.cos(a)))
    for i in range(5):
        a = math.pi / 2 * i / 4
        profile.append((radius - shoulder * (1 - math.cos(a)), half - shoulder + shoulder * math.sin(a)))
    profile += [((rimRadius + radius - shoulder) / 2, half + 0.006), (rimRadius + 0.008, half * 0.86)]
    bm = bmesh.new()
    Revolve(bm, profile, 40)
    # Tread grooves: four shallow circumferential rings, darker by being slightly inset
    return Finish(name, bm, ["Tyre"], collection)


def BikeTyre(name, width, radius, rimRadius, roundness, collection):
    half = width / 2
    crown = half * roundness + 0.01 * (1 - roundness)
    profile = [(rimRadius + 0.005, -half * 0.78)]
    for i in range(13):
        a = -math.pi / 2 + math.pi * i / 12
        profile.append((radius - crown + crown * math.cos(a), half * math.sin(a)))
    profile.append((rimRadius + 0.005, half * 0.78))
    bm = bmesh.new()
    Revolve(bm, profile, 40)
    return Finish(name, bm, ["Tyre"], collection)


def BuildTyres():
    collection = C.Collection("TYRES")
    C.ClearCollection(collection)
    for tyreId, (width, rimRadius, shoulder) in CAR_TYRES.items():
        CarTyre(tyreId, width, rimRadius, shoulder, collection)
    for tyreId, (front, rear, roundness) in BIKE_TYRES.items():
        BikeTyre(f"{tyreId}_F", front, V.FRONT_RADIUS, V.RIM_RADIUS, roundness, collection)
        BikeTyre(f"{tyreId}_R", rear, V.REAR_RADIUS, V.RIM_RADIUS, roundness, collection)
    Anchor(collection)
    return collection


# ---------------------------------------------------------------------------------------------
# Rims: barrel, spokes on the outboard (+X) face, hub, brake disc inboard. Materials Rim, Metal.


def RimBarrel(bm, radius, width, lipDepth=0.0):
    half = width / 2
    profile = [(radius, -half), (radius + 0.012, -half), (radius + 0.012, half), (radius, half + lipDepth), (radius - 0.012, half), (radius - 0.012, -half)]
    return Revolve(bm, profile, 32)


def Spoke(bm, x, r0, r1, angle, width, thickness, twist=0.0):
    p0 = Vector((x, r0 * math.cos(angle), r0 * math.sin(angle)))
    p1 = Vector((x - twist, r1 * math.cos(angle), r1 * math.sin(angle)))
    axis = (p1 - p0)
    rotation = axis.normalized().to_track_quat("Z", "X").to_matrix().to_4x4()
    matrix = Matrix.Translation((p0 + p1) / 2) @ rotation
    cube = bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector((thickness, width, axis.length)), verts=cube["verts"])
    bmesh.ops.transform(bm, matrix=matrix, verts=cube["verts"])
    return cube


def CarRim(name, design, collection, radius=CAR_RIM_RADIUS, width=CAR_RIM_WIDTH):
    bm = bmesh.new()
    face = width / 2 - 0.02  # Spoke face, outboard
    if design == "DISH":
        RimBarrel(bm, radius, width, lipDepth=0.0)
        Revolve(bm, [(radius - 0.012, face + 0.01), (radius * 0.72, face - 0.05), (radius * 0.72, face - 0.065), (radius - 0.012, face - 0.005)], 32)  # Deep dish lip
        spokes, spokeWidth, inset = 6, 0.04, 0.06
    elif design == "MESH":
        RimBarrel(bm, radius, width)
        spokes, spokeWidth, inset = 10, 0.014, 0.0
    else:
        RimBarrel(bm, radius, width)
        spokes, spokeWidth, inset = 5, 0.05, 0.0
    for k in range(spokes):
        angle = 2 * math.pi * k / spokes
        if design == "MESH":
            for split in (-0.09, 0.09):
                Spoke(bm, face, 0.045, radius - 0.008, angle + split, spokeWidth, 0.018)
        else:
            Spoke(bm, face - inset, 0.045, (radius * 0.72 if design == "DISH" else radius - 0.008), angle, spokeWidth, 0.022)
    bmesh.ops.create_cone(bm, cap_ends=True, segments=16, radius1=0.055, radius2=0.04, depth=0.05, matrix=Matrix.Translation((face - inset, 0, 0)) @ Matrix.Rotation(math.pi / 2, 4, "Y"))
    rimFaces = set(bm.faces)
    bmesh.ops.create_cone(bm, cap_ends=True, segments=24, radius1=radius * 0.72, radius2=radius * 0.72, depth=0.022, matrix=Matrix.Translation((-0.02, 0, 0)) @ Matrix.Rotation(math.pi / 2, 4, "Y"))
    for f in bm.faces:
        f.material_index = 0 if f in rimFaces else 1
    return Finish(name, bm, ["Rim", "Metal"], collection, smoothMaterials=())


def BikeRim(name, width, collection, spokes=5):
    bm = bmesh.new()
    radius = V.RIM_RADIUS
    RimBarrel(bm, radius - 0.006, width * 0.8)
    bmesh.ops.create_cone(bm, cap_ends=True, segments=16, radius1=0.05, radius2=0.05, depth=width * 0.7, matrix=Matrix.Rotation(math.pi / 2, 4, "Y"))
    for k in range(spokes):
        base = 2 * math.pi * k / spokes
        for split in (-0.12, 0.12):
            Spoke(bm, 0, 0.045, radius - 0.015, base + split * 0.0, 0.018, 0.012, twist=0.0) if False else None
            p0 = Vector((0, 0.045 * math.cos(base), 0.045 * math.sin(base)))
            p1 = Vector((0, (radius - 0.015) * math.cos(base + split), (radius - 0.015) * math.sin(base + split)))
            axis = p1 - p0
            matrix = Matrix.Translation((p0 + p1) / 2) @ axis.normalized().to_track_quat("Z", "X").to_matrix().to_4x4()
            cube = bmesh.ops.create_cube(bm, size=1.0)
            bmesh.ops.scale(bm, vec=Vector((0.012, 0.018, axis.length)), verts=cube["verts"])
            bmesh.ops.transform(bm, matrix=matrix, verts=cube["verts"])
    return Finish(name, bm, ["RimBlack"], collection, smoothMaterials=())


def BuildRims():
    collection = C.Collection("RIMS")
    C.ClearCollection(collection)
    CarRim("RIM_CAR_SPOKE5", "SPOKE5", collection)
    CarRim("RIM_CAR_MESH", "MESH", collection)
    CarRim("RIM_CAR_DISH", "DISH", collection)
    BikeRim("RIM_BIKE_SPLIT_F", 0.10, collection)
    BikeRim("RIM_BIKE_SPLIT_R", 0.15, collection)
    Anchor(collection)
    return collection


# ---------------------------------------------------------------------------------------------
# Aero, per chassis, in that chassis frame


def CarAero(spec, collection):
    lower = spec["Lower"]
    front, rear = lower[0][0], lower[-1][0]
    width = max(w for _, w, *_ in lower)
    chassis = spec["Id"]
    cabin = spec["Cabin"]
    roofY, roofZ = cabin[-2][0], cabin[-2][3]
    # Front lip (splitter with end blades) plus a roof spoiler
    lip = [C.Box("Lip", (0, front - 0.06, 0.19), (width * 1.65, 0.24, 0.03), "Trim", collection)]
    for side in (-1, 1):
        lip.append(C.Box("LipBlade", (side * width * 0.84, front - 0.06, 0.24), (0.02, 0.22, 0.09), "Trim", collection))
    # The hatch's only spoiler is the roof wing below, so its lip kit is the splitter alone
    if chassis != "CHASSIS_HATCH_FWD":
        _, rearWidth, _, rearBelt, _ = lower[-1]
        lip.append(C.Box("RoofSpoiler", (0, rear + 0.10, rearBelt + 0.04), (rearWidth * 1.9, 0.18, 0.04), "Paint", collection, rotation=Matrix.Rotation(math.radians(12), 3, "X")))
    C.Join(f"AERO_CAR_LIP@{chassis}", lip)
    # Rear wing on swan-neck posts with end plates
    if chassis == "CHASSIS_HATCH_FWD":
        wingY, wingZ, postBase = roofY - 0.42, roofZ + 0.10, roofZ - 0.02
    else:
        wingY, wingZ, postBase = rear + 0.22, lower[-1][3] + 0.22, lower[-2][3]
    wing = [C.Box("Wing", (0, wingY, wingZ), (width * 1.75, 0.30, 0.03), "Trim", collection, rotation=Matrix.Rotation(math.radians(-6), 3, "X"))]
    for side in (-1, 1):
        wing.append(C.Box("EndPlate", (side * width * 0.88, wingY, wingZ), (0.015, 0.34, 0.16), "Trim", collection))
        wing.append(C.Beam("Post", (side * width * 0.45, wingY + 0.12, postBase), (side * width * 0.45, wingY, wingZ - 0.01), 0.03, 0.08, "Trim", collection))
    C.Join(f"AERO_CAR_WING@{chassis}", wing)


def BikeAero(collection):
    fins = []
    for side in (-1, 1):
        fins.append(C.Box("Winglet", (side * 0.235, 0.52, 0.74), (0.08, 0.14, 0.012), "Accent", collection, rotation=Matrix.Rotation(side * math.radians(12), 3, "Y")))
        fins.append(C.Box("WingletPlate", (side * 0.275, 0.52, 0.73), (0.008, 0.14, 0.05), "Accent", collection))
    C.Join("AERO_BIKE_WINGLETS@CHASSIS_SUPERSPORT", fins)


def BuildAero():
    collection = C.Collection("AERO")
    C.ClearCollection(collection)
    for spec in V.CARS:
        CarAero(spec, collection)
    BikeAero(collection)
    for obj in collection.objects:
        C.ShadeByAngle(obj)
    Anchor(collection)
    return collection


# ---------------------------------------------------------------------------------------------


PART_COLLECTIONS = ("CHASSIS_HATCH_FWD", "CHASSIS_COUPE_RWD", "CHASSIS_SUPERSPORT", "TYRES", "RIMS", "AERO")
EXPORT_NAMES = {"TYRES": "Tyres", "RIMS": "Rims", "AERO": "Aero"}


def BuildAll():
    root = C.Collection("VehicleParts")
    mounts = V.BuildShells()
    for chassisId in mounts:
        Anchor(bpy.data.collections[chassisId])
    BuildTyres()
    BuildRims()
    BuildAero()
    for name in PART_COLLECTIONS:
        collection = bpy.data.collections[name]
        if collection.name not in root.children:
            bpy.context.scene.collection.children.unlink(collection)
            root.children.link(collection)
    return mounts


def ExportAll(folder):
    return {name: C.ExportCollection(bpy.data.collections[name], os.path.join(folder, EXPORT_NAMES.get(name, name) + ".glb")) for name in PART_COLLECTIONS}


def Preview(chassisId, tyreId, rimId, aeroId, name):
    """Assemble a vehicle from parts with linked copies (for renders only)."""
    collection = C.Collection(name)
    C.ClearCollection(collection)
    mounts = V.BuildShells.__globals__["BIKE_MOUNTS"] if chassisId == "CHASSIS_SUPERSPORT" else V.CarMounts(next(s for s in V.CARS if s["Id"] == chassisId))

    def Link(source, matrix):
        copy = source.copy()
        copy.matrix_world = matrix
        collection.objects.link(copy)

    for obj in bpy.data.collections[chassisId].objects:
        if obj.name.startswith("Anchor"):
            continue
        Link(obj, Matrix.Identity(4))
    for obj in bpy.data.collections["AERO"].objects:
        if obj.name.startswith(aeroId + "@" + chassisId):
            Link(obj, Matrix.Identity(4))
    for mount, (x, y, z) in mounts.items():
        if chassisId == "CHASSIS_SUPERSPORT":
            end = mount[-1]
            Link(bpy.data.objects[f"{tyreId}_{end}"], Matrix.Translation((x, y, z)))
            Link(bpy.data.objects[f"{rimId}_{end}"], Matrix.Translation((x, y, z)))
        else:
            scale = next(s for s in V.CARS if s["Id"] == chassisId)["WheelRadius"] / CAR_TYRE_RADIUS
            width = CAR_TYRES[tyreId][0]
            rimRadius = CAR_TYRES[tyreId][1]
            mirror = Matrix.Rotation(math.pi, 4, "Z") if x < 0 else Matrix.Identity(4)
            base = Matrix.Translation((x, y, z)) @ mirror
            Link(bpy.data.objects[tyreId], base @ Matrix.Diagonal((scale, scale, scale, 1)))
            rimScale = Matrix.Diagonal((width * 0.9 / CAR_RIM_WIDTH * scale, rimRadius / CAR_RIM_RADIUS * scale, rimRadius / CAR_RIM_RADIUS * scale, 1))
            Link(bpy.data.objects[rimId], base @ rimScale)
    return collection


def WriteMountConfig(path, mounts):
    lines = [
        "--!strict",
        "",
        "-- GENERATED by art/blender/revforge_parts.py (WriteMountConfig). Edit the Blender script, not this file.",
        "-- Where vehicle parts mount on each chassis and how tyre and rim meshes are sized. Metres, chassis",
        "-- frame: +X right, +Y forward, +Z up, origin on the ground between the axles at standard ride height.",
        "",
        "local VehicleModelConfig = {}",
        "",
        f"VehicleModelConfig.CAR_TYRE_RADIUS = {CAR_TYRE_RADIUS} -- Car tyre meshes are modelled at this radius",
        f"VehicleModelConfig.CAR_RIM_RADIUS = {CAR_RIM_RADIUS}",
        f"VehicleModelConfig.CAR_RIM_WIDTH = {CAR_RIM_WIDTH}",
        "",
        "VehicleModelConfig.Mounts = table.freeze({",
    ]
    for chassisId, points in mounts.items():
        lines.append(f"    {chassisId} = table.freeze({{")
        for mount, (x, y, z) in points.items():
            lines.append(f"        {mount} = Vector3.new({x:.4f}, {y:.4f}, {z:.4f}),")
        lines.append("    }),")
    lines += ["})", "", "-- Tyre meshes: width and rim radius (m) so the rim can be sized to fit", "VehicleModelConfig.Tyres = table.freeze({"]
    for tyreId, (width, rimRadius, _) in CAR_TYRES.items():
        lines.append(f"    {tyreId} = table.freeze({{ Width = {width}, RimRadius = {rimRadius} }}),")
    for tyreId, (front, rear, _) in BIKE_TYRES.items():
        lines.append(f"    {tyreId} = table.freeze({{ Width = {rear}, FrontWidth = {front}, RimRadius = {V.RIM_RADIUS} }}),")
    lines += ["})", "", "VehicleModelConfig.RIMS = table.freeze({ " + ", ".join(f'"{r}"' for r in RIMS) + " })", "", "VehicleModelConfig.DefaultRims = table.freeze({"]
    for chassisId, rimId in DEFAULT_RIMS.items():
        lines.append(f'    {chassisId} = "{rimId}",')
    lines += ["})", "", "return VehicleModelConfig", ""]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", newline="\n") as file:
        file.write("\n".join(lines))
    return path
