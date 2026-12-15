"""Shared Blender helpers for REVFORGE models: materials, lofts, primitives and Roblox export.

Units are metres, Z up, vehicles face +Y (Roblox -Z after FBX export), ground at Z = 0.
"""

import math

import bmesh
import bpy
from mathutils import Matrix, Vector

STUDS_PER_METER = 1 / 0.28  # Matches DragController.STUDS_PER_METER

PALETTE = {
    "Paint": ((0.80, 0.12, 0.08), 0.3, 0.35, None),
    "Glass": ((0.05, 0.07, 0.09), 0.0, 0.05, None),
    "Trim": ((0.03, 0.03, 0.035), 0.0, 0.6, None),
    "Metal": ((0.55, 0.56, 0.58), 1.0, 0.3, None),
    "Rim": ((0.72, 0.73, 0.76), 0.4, 0.3, None),
    "RimBlack": ((0.04, 0.04, 0.045), 0.3, 0.35, None),
    "Tyre": ((0.02, 0.02, 0.02), 0.0, 0.9, None),
    "Seat": ((0.06, 0.06, 0.07), 0.0, 0.8, None),
    "Accent": ((0.03, 0.03, 0.04), 0.2, 0.4, None),
    "Fork": ((0.85, 0.62, 0.15), 0.8, 0.3, None),
    "Asphalt": ((0.11, 0.11, 0.12), 0.0, 0.9, None),
    "Line": ((0.92, 0.92, 0.90), 0.0, 0.6, None),
    "KerbRed": ((0.75, 0.06, 0.05), 0.0, 0.6, None),
    "KerbWhite": ((0.90, 0.90, 0.88), 0.0, 0.6, None),
    "Verge": ((0.16, 0.36, 0.12), 0.0, 0.9, None),
    "Gravel": ((0.55, 0.50, 0.40), 0.0, 1.0, None),
    "Barrier": ((0.70, 0.70, 0.68), 0.0, 0.7, None),
    "Concrete": ((0.52, 0.52, 0.50), 0.0, 0.85, None),
    "Roof": ((0.18, 0.22, 0.30), 0.3, 0.5, None),
    "Stand": ((0.15, 0.30, 0.55), 0.0, 0.6, None),
    "Lamp": ((0.08, 0.08, 0.08), 0.0, 0.4, None),
    "Board": ((0.95, 0.75, 0.10), 0.0, 0.5, None),
    "HeadLight": ((0.95, 0.95, 0.88), 0.0, 0.2, (1.0, 1.0, 0.92)),
    "TailLight": ((0.70, 0.02, 0.02), 0.0, 0.2, (1.0, 0.05, 0.03)),
}


def Material(name):
    color, metallic, roughness, emission = PALETTE[name]
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    mat.diffuse_color = (*color, 1.0)
    mat.metallic = metallic
    mat.roughness = roughness
    bsdf = mat.node_tree.nodes.get("Principled BSDF") if mat.node_tree else None
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (*color, 1.0)
        bsdf.inputs["Metallic"].default_value = metallic
        bsdf.inputs["Roughness"].default_value = roughness
        if emission:
            bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
            bsdf.inputs["Emission Strength"].default_value = 4.0
    return mat


def Collection(name, parent=None):
    collection = bpy.data.collections.get(name)
    if collection is None:
        collection = bpy.data.collections.new(name)
        (parent or bpy.context.scene.collection).children.link(collection)
    return collection


def ClearCollection(collection):
    for obj in list(collection.objects):
        data = obj.data
        bpy.data.objects.remove(obj, do_unlink=True)
        if isinstance(data, bpy.types.Mesh) and data.users == 0:
            bpy.data.meshes.remove(data)


def ObjectFromBmesh(name, bm, materials, collection):
    mesh = bpy.data.meshes.new(name)
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()
    for material in materials:
        mesh.materials.append(Material(material))
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    return obj


def Loft(name, stations, edgeMaterial, materials, collection, capMaterial=0):
    """Closed loft through mirrored cross sections.

    stations: [(y, [(x, z), ...])], each list the right half from bottom centre (x = 0) to top
    centre (x = 0), same point count at every station. edgeMaterial(segment, edge) gives the
    material index of the quad between stations segment and segment + 1 on right-half edge edge.
    """
    bm = bmesh.new()
    n = len(stations[0][1])
    ringLayer = bm.verts.layers.int.new("ring")
    rings = []
    for y, points in stations:
        ring = [(x, z) for x, z in points] + [(-x, z) for x, z in reversed(points[1:-1])]
        verts = [bm.verts.new((x, y, z)) for x, z in ring]
        for k, vert in enumerate(verts):
            vert[ringLayer] = k if k < n else 2 * n - 2 - k  # Mirrored points share the right-half index
        rings.append(verts)
    m = len(rings[0])
    for i in range(len(rings) - 1):
        for k in range(m):
            face = bm.faces.new((rings[i][k], rings[i + 1][k], rings[i + 1][(k + 1) % m], rings[i][(k + 1) % m]))
            face.material_index = edgeMaterial(i, k if k < n - 1 else 2 * n - 3 - k)
    for ring in (rings[0], rings[-1]):
        face = bm.faces.new(ring)
        face.material_index = capMaterial
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-4)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return ObjectFromBmesh(name, bm, materials, collection)


def Box(name, center, size, material, collection, rotation=None):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    if rotation:
        bmesh.ops.rotate(bm, matrix=rotation, verts=bm.verts)
    bmesh.ops.translate(bm, vec=Vector(center), verts=bm.verts)
    return ObjectFromBmesh(name, bm, [material], collection)


def _AlignMatrix(p1, p2):
    p1, p2 = Vector(p1), Vector(p2)
    axis = p2 - p1
    rotation = axis.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
    return Matrix.Translation((p1 + p2) / 2) @ rotation, axis.length


def Cylinder(name, p1, p2, radius, material, collection, segments=12, radius2=None):
    matrix, length = _AlignMatrix(p1, p2)
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=segments, radius1=radius, radius2=radius2 if radius2 is not None else radius, depth=length, matrix=matrix)
    return ObjectFromBmesh(name, bm, [material], collection)


def Beam(name, p1, p2, width, height, material, collection):
    matrix, length = _AlignMatrix(p1, p2)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector((width, height, length)), verts=bm.verts)
    bmesh.ops.transform(bm, matrix=matrix, verts=bm.verts)
    return ObjectFromBmesh(name, bm, [material], collection)


def Wheel(name, center, radius, width, collection, segments=20, rimFraction=0.66):
    """Tyre and rim as one object, axle along X, origin at the axle centre (spins in Roblox)."""
    bm = bmesh.new()
    axis = Matrix.Rotation(math.pi / 2, 4, "Y")
    bmesh.ops.create_cone(bm, cap_ends=True, segments=segments, radius1=radius, radius2=radius, depth=width, matrix=axis)
    tyreFaces = set(bm.faces)
    bmesh.ops.create_cone(bm, cap_ends=True, segments=segments, radius1=radius * rimFraction, radius2=radius * rimFraction, depth=width + 0.012, matrix=axis)
    for face in bm.faces:
        face.material_index = 0 if face in tyreFaces else 1
    obj = ObjectFromBmesh(name, bm, ["Tyre", "Rim"], collection)
    obj.location = Vector(center)
    return obj


def ArcShell(name, center, radius, width, a0, a1, thickness, material, collection, steps=10):
    """Curved strip around the X axis (fenders, huggers): angle 0 = +Y, increasing towards +Z."""
    bm = bmesh.new()
    rings = []
    cy, cz = center
    for i in range(steps + 1):
        a = a0 + (a1 - a0) * i / steps
        ring = []
        for r, x in ((radius, -width / 2), (radius, width / 2), (radius + thickness, width / 2), (radius + thickness, -width / 2)):
            ring.append(bm.verts.new((x, cy + r * math.cos(a), cz + r * math.sin(a))))
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        for k in range(4):
            bm.faces.new((a[k], a[(k + 1) % 4], b[(k + 1) % 4], b[k]))
    bm.faces.new(rings[0])
    bm.faces.new(list(reversed(rings[-1])))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return ObjectFromBmesh(name, bm, [material], collection)


def Smooth(obj, levels=2, creases=()):
    """Apply a subdivision surface so a coarse cage becomes rounded bodywork.

    creases: section point indices (see Loft) whose lengthwise edges stay sharp, giving the
    crisp character lines of real bodywork instead of an inflated look.
    """
    if creases and "ring" in obj.data.attributes:
        ring = obj.data.attributes["ring"].data
        crease = obj.data.attributes.get("crease_edge") or obj.data.attributes.new("crease_edge", "FLOAT", "EDGE")
        for edge in obj.data.edges:
            a, b = edge.vertices
            if ring[a].value == ring[b].value and ring[a].value in creases:
                crease.data[edge.index].value = 1.0
    modifier = obj.modifiers.new("Subsurf", "SUBSURF")
    modifier.levels = levels
    modifier.render_levels = levels
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=modifier.name)
    for polygon in obj.data.polygons:
        polygon.use_smooth = True
    return obj


def MotoWheel(name, center, radius, width, rimRadius, collection, segments=40, spokes=5):
    """Motorcycle wheel: round-crowned tyre revolved about the X axis, rim band, split spokes, hub."""
    bm = bmesh.new()
    half = width / 2
    profile = [(rimRadius + 0.005, -half * 0.78)]
    for i in range(13):
        a = -math.pi / 2 + math.pi * i / 12
        profile.append((radius - half + half * math.cos(a), half * math.sin(a)))
    profile.append((rimRadius + 0.005, half * 0.78))
    rings = []
    for k in range(segments):
        t = 2 * math.pi * k / segments
        rings.append([bm.verts.new((x, r * math.cos(t), r * math.sin(t))) for r, x in profile])
    n = len(profile)
    for k in range(segments):
        a, b = rings[k], rings[(k + 1) % segments]
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((a[i], b[i], b[j], a[j]))
    tyreFaces = set(bm.faces)
    # Rim band
    band = [(rimRadius + 0.006, -half * 0.8), (rimRadius + 0.006, half * 0.8), (rimRadius - 0.02, half * 0.7), (rimRadius - 0.02, -half * 0.7)]
    rings = []
    for k in range(segments):
        t = 2 * math.pi * k / segments
        rings.append([bm.verts.new((x, r * math.cos(t), r * math.sin(t))) for r, x in band])
    for k in range(segments):
        a, b = rings[k], rings[(k + 1) % segments]
        for i in range(4):
            j = (i + 1) % 4
            bm.faces.new((a[i], b[i], b[j], a[j]))
    # Hub and split spokes
    bmesh.ops.create_cone(bm, cap_ends=True, segments=16, radius1=0.05, radius2=0.05, depth=width * 0.7, matrix=Matrix.Rotation(math.pi / 2, 4, "Y"))
    for k in range(spokes):
        base = 2 * math.pi * k / spokes
        for split in (-0.12, 0.12):
            t0, t1 = base, base + split
            p0 = Vector((0, 0.045 * math.cos(t0), 0.045 * math.sin(t0)))
            p1 = Vector((0, (rimRadius - 0.015) * math.cos(t1), (rimRadius - 0.015) * math.sin(t1)))
            matrix, length = _AlignMatrix(p0, p1)
            spoke = bmesh.ops.create_cube(bm, size=1.0)
            bmesh.ops.scale(bm, vec=Vector((0.018, 0.012, length)), verts=spoke["verts"])
            bmesh.ops.transform(bm, matrix=matrix, verts=spoke["verts"])
    for face in bm.faces:
        face.material_index = 0 if face in tyreFaces else 1
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    obj = ObjectFromBmesh(name, bm, ["Tyre", "Rim"], collection)
    for polygon in obj.data.polygons:
        polygon.use_smooth = polygon.material_index == 0
    obj.location = Vector(center)
    return obj


def Panel(name, outline, x, thickness, material, collection, bevel=0.008):
    """Flat bodywork panel: an outline of (y, z) points extruded outward from x (mirrors for x < 0)."""
    bm = bmesh.new()
    side = 1 if x >= 0 else -1
    verts = [bm.verts.new((x, y, z)) for y, z in outline]
    face = bm.faces.new(verts)
    extruded = bmesh.ops.extrude_face_region(bm, geom=[face])
    moved = [g for g in extruded["geom"] if isinstance(g, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, vec=Vector((side * thickness, 0, 0)), verts=moved)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=2, affect="EDGES", profile=0.5)
    return ObjectFromBmesh(name, bm, [material], collection)


def Join(name, objects):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.join()
    joined = bpy.context.view_layer.objects.active
    joined.name = name
    joined.data.name = name
    return joined


def BooleanCut(target, cutters, solver="EXACT"):
    for cutter in cutters:
        modifier = target.modifiers.new("Cut", "BOOLEAN")
        modifier.operation = "DIFFERENCE"
        modifier.solver = solver
        modifier.object = cutter
        if hasattr(modifier, "material_mode"):
            modifier.material_mode = "TRANSFER"
        bpy.context.view_layer.objects.active = target
        bpy.ops.object.modifier_apply(modifier=modifier.name)
        bpy.data.objects.remove(cutter, do_unlink=True)


def ShadeByAngle(obj, degrees=35):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    try:
        bpy.ops.object.shade_smooth_by_angle(angle=math.radians(degrees))
    except Exception:
        bpy.ops.object.shade_flat()


def ExportCollection(collection, path):
    """Export a collection to GLB for the Roblox importer: one mesh per material, in metres.

    Roblox imports GLB at 1 m = 1 stud, so the Roblox side scales models by STUDS_PER_METER.

    Objects are copied and split by material so each Roblox MeshPart has one material; a split
    piece is named <Object>_<Material>. Origins are kept so wheels spin about their axles.
    """
    bpy.ops.object.select_all(action="DESELECT")
    temp = Collection("_Export")
    ClearCollection(temp)
    # Free the plain names (Body, Lights, ...) for the exported copies, then restore them
    originals = {}
    for index, obj in enumerate(list(bpy.data.objects)):
        if obj.users_collection and obj.users_collection[0] != temp:
            originals[f"__src{index}"] = (obj.name, obj.data.name if obj.data else None)
            obj.name = f"__src{index}"
            if obj.data:
                obj.data.name = f"__src{index}"
    for obj in collection.objects:
        if obj.type != "MESH":
            continue
        copy = obj.copy()
        copy.data = obj.data.copy()
        temp.objects.link(copy)
        bpy.ops.object.select_all(action="DESELECT")
        copy.select_set(True)
        bpy.context.view_layer.objects.active = copy
        if len(copy.data.materials) > 1:
            bpy.ops.mesh.separate(type="MATERIAL")
        for piece in list(bpy.context.selected_objects):
            used = {poly.material_index for poly in piece.data.polygons}
            materialName = piece.data.materials[min(used)].name if used and piece.data.materials else "Part"
            baseName = originals[obj.name][0].split(".")[0]  # Body.001 -> Body: names repeat across vehicles
            piece.name = baseName if len(obj.data.materials) == 1 else f"{baseName}_{materialName}"
            piece.data.name = piece.name
    bpy.ops.object.select_all(action="DESELECT")
    for obj in temp.objects:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_cameras=False,
        export_lights=False,
    )
    count = len(temp.objects)
    ClearCollection(temp)
    bpy.data.collections.remove(temp)
    for temporary, (name, dataName) in originals.items():
        obj = bpy.data.objects[temporary]
        obj.name = name
        if dataName:
            obj.data.name = dataName
    return count
