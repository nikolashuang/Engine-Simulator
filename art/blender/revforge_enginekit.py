"""Mesh kit for the REVFORGE engine parts: lathes, prisms, pipes, booleans, bevelled finish.

All geometry is built in metres, engine frame: X along the crank (front = -X), Y across (intake -Y,
exhaust +Y), Z up, origin on the crank axis at the middle of the block.
"""
import math
import bmesh
import bpy
from mathutils import Matrix, Vector

PALETTE = {
    "CastIron": ((0.16, 0.16, 0.17), 0.55, 0.62),
    "CastAlu": ((0.42, 0.43, 0.44), 0.55, 0.55),
    "Alu": ((0.66, 0.67, 0.69), 1.0, 0.30),
    "Steel": ((0.78, 0.78, 0.80), 1.0, 0.16),
    "Forged": ((0.50, 0.51, 0.53), 1.0, 0.30),
    "DarkSteel": ((0.20, 0.20, 0.22), 1.0, 0.35),
    "CoverRed": ((0.55, 0.04, 0.03), 0.2, 0.55),
    "CoverBlack": ((0.035, 0.035, 0.04), 0.1, 0.62),
    "CoverBlue": ((0.02, 0.06, 0.32), 0.2, 0.5),
    "Plastic": ((0.03, 0.03, 0.035), 0.0, 0.45),
    "Rubber": ((0.02, 0.02, 0.02), 0.0, 0.8),
    "Stainless": ((0.62, 0.60, 0.58), 1.0, 0.25),
    "HeatBlue": ((0.34, 0.30, 0.36), 1.0, 0.30),
    "Brass": ((0.80, 0.58, 0.25), 1.0, 0.30),
    "Amber": ((0.85, 0.42, 0.05), 0.0, 0.4),
    "CastCrank": ((0.36, 0.36, 0.37), 0.8, 0.5),
    "Moly": ((0.07, 0.07, 0.075), 0.2, 0.6),
    "Magnesium": ((0.20, 0.19, 0.17), 0.6, 0.45),
    "Gold": ((0.75, 0.55, 0.20), 1.0, 0.3),
    "CaseBlack": ((0.045, 0.045, 0.05), 0.4, 0.5),
    "Gasket": ((0.45, 0.42, 0.38), 0.6, 0.45),
    "Filter": ((0.70, 0.08, 0.05), 0.0, 0.7),
}


def Material(name):
    m = bpy.data.materials.get(name)
    if m:
        return m
    color, metal, rough = PALETTE[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    m.diffuse_color = (*color, 1)
    return m


def Collection(name, parent=None):
    c = bpy.data.collections.get(name) or bpy.data.collections.new(name)
    p = parent or bpy.context.scene.collection
    if c.name not in [x.name for x in p.children]:
        p.children.link(c)
    return c


def FromBmesh(name, bm, material, collection):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    me.materials.append(Material(material))
    collection.objects.link(o)
    return o


def Lathe(name, profile, material, collection, axis="X", center=(0, 0, 0), segments=48, start=0.0):
    """profile = [(r, a)] with a along the axis; revolved fully. Ends at r = 0 close the solid."""
    bm = bmesh.new()

    def P(r, a, t):
        c, s = math.cos(t) * r, math.sin(t) * r
        p = (a, c, s) if axis == "X" else (s, a, c) if axis == "Y" else (c, s, a)
        return Vector(p) + Vector(center)

    rings = []
    for r, a in profile:
        if r < 1e-9:
            rings.append([bm.verts.new(P(0, a, 0))])
        else:
            rings.append([bm.verts.new(P(r, a, start + 2 * math.pi * i / segments)) for i in range(segments)])
    for a, b in zip(rings, rings[1:]):
        for i in range(segments):
            j = (i + 1) % segments
            if len(a) == 1 and len(b) == 1:
                continue
            if len(a) == 1:
                bm.faces.new((a[0], b[j], b[i]))
            elif len(b) == 1:
                bm.faces.new((a[i], a[j], b[0]))
            else:
                bm.faces.new((a[i], a[j], b[j], b[i]))
    edges = [e for e in bm.edges if e.is_boundary]
    if edges:
        bmesh.ops.holes_fill(bm, edges=edges, sides=0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return FromBmesh(name, bm, material, collection)


def Prism(name, outline, a0, a1, material, collection, axis="X"):
    """2D outline (u, v) extruded from a0 to a1 along axis. For X: (u, v) = (y, z)."""
    bm = bmesh.new()

    def P(u, v, a):
        if axis == "X":
            return (a, u, v)
        if axis == "Y":
            return (u, a, v)
        return (u, v, a)

    bottom = [bm.verts.new(P(u, v, a0)) for u, v in outline]
    top = [bm.verts.new(P(u, v, a1)) for u, v in outline]
    n = len(outline)
    bm.faces.new(bottom)
    bm.faces.new(top)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((bottom[i], bottom[j], top[j], top[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    # triangulate concave caps cleanly so booleans and bevels behave
    return FromBmesh(name, bm, material, collection)


def Box(name, center, size, material, collection, bevel=0.0, segments=3):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2])) + Vector(center)
    o = FromBmesh(name, bm, material, collection)
    if bevel:
        Bevel(o, bevel, segments, angle=80)
    return o


def Cyl(name, p1, p2, radius, material, collection, segments=32, radius2=None, caps=True):
    p1, p2 = Vector(p1), Vector(p2)
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=caps, segments=segments, radius1=radius, radius2=radius2 if radius2 is not None else radius, depth=(p2 - p1).length)
    rot = (p2 - p1).to_track_quat("Z", "Y").to_matrix().to_4x4()
    bmesh.ops.transform(bm, matrix=Matrix.Translation((p1 + p2) / 2) @ rot, verts=bm.verts)
    return FromBmesh(name, bm, material, collection)


def Pipe(name, points, radius, material, collection, resolution=6, segments=24, caps=True, smooth=True):
    """Smooth swept tube through points (bezier, auto handles)."""
    cu = bpy.data.curves.new(name + "_c", "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = radius
    cu.bevel_resolution = max(2, segments // 4 - 2)
    cu.resolution_u = resolution
    cu.use_fill_caps = caps
    sp = cu.splines.new("BEZIER")
    sp.bezier_points.add(len(points) - 1)
    for bp, p in zip(sp.bezier_points, points):
        bp.co = p
        bp.handle_left_type = bp.handle_right_type = "AUTO"
    tmp = bpy.data.objects.new(name + "_tmp", cu)
    collection.objects.link(tmp)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(tmp.evaluated_get(dg))
    bpy.data.objects.remove(tmp)
    bpy.data.curves.remove(cu)
    me.name = name
    o = bpy.data.objects.new(name, me)
    me.materials.clear()
    me.materials.append(Material(material))
    collection.objects.link(o)
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = smooth
    return o


def Boolean(target, cutters, op="DIFFERENCE", keep=False):
    if not isinstance(cutters, (list, tuple)):
        cutters = [cutters]
    for c in cutters:
        m = target.modifiers.new("b", "BOOLEAN")
        m.operation = op
        m.solver = "EXACT"
        m.object = c
        Apply(target)
        if not keep:
            bpy.data.objects.remove(c)
    return target


def Apply(o):
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(dg))
    old = o.data
    o.modifiers.clear()
    o.data = me
    if old.users == 0:
        bpy.data.meshes.remove(old)
    me.name = o.name


def Bevel(o, width, segments=3, angle=40, apply=True):
    m = o.modifiers.new("bv", "BEVEL")
    m.width = width
    m.segments = segments
    m.limit_method = "ANGLE"
    m.angle_limit = math.radians(angle)
    m.harden_normals = False
    m.miter_outer = "MITER_ARC"
    if apply:
        Apply(o)
    return o


def Finish(o, angle=35):
    """Smooth shading split by angle, then weighted normals so flats stay flat."""
    for p in o.data.polygons:
        p.use_smooth = True
    if hasattr(o.data, "set_sharp_from_angle"):
        o.data.set_sharp_from_angle(angle=math.radians(angle))
    m = o.modifiers.new("wn", "WEIGHTED_NORMAL")
    m.keep_sharp = True
    m.weight = 50
    Apply(o)
    return o


def Join(name, objects):
    objects = [o for o in objects if o]
    base = objects[0]
    bm = bmesh.new()
    mats = []
    for o in objects:
        me = o.data
        idx = {}
        for i, m in enumerate(me.materials):
            if m.name not in mats:
                mats.append(m.name)
            idx[i] = mats.index(m.name)
        tmp = bmesh.new()
        tmp.from_mesh(me)
        tmp.transform(o.matrix_world)
        for f in tmp.faces:
            f.material_index = idx.get(f.material_index, 0)
        me2 = bpy.data.meshes.new("t")
        tmp.to_mesh(me2)
        tmp.free()
        bm.from_mesh(me2)
        bpy.data.meshes.remove(me2)
    col = base.users_collection[0]
    for o in objects:
        bpy.data.objects.remove(o)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in mats:
        me.materials.append(bpy.data.materials[m])
    o = bpy.data.objects.new(name, me)
    col.objects.link(o)
    return o


def Rotate(o, angle, axis="X", pivot=(0, 0, 0)):
    pv = Vector(pivot)
    o.matrix_world = Matrix.Translation(pv) @ Matrix.Rotation(angle, 4, axis) @ Matrix.Translation(-pv) @ o.matrix_world
    return o


def BakeTransform(o):
    o.data.transform(o.matrix_world)
    o.matrix_world = Matrix.Identity(4)
    return o


def Arc(cx, cy, r, a0, a1, n):
    """Points on a circle, angle from +v axis clockwise: (cx + r sin a, cy + r cos a)."""
    return [(cx + r * math.sin(a0 + (a1 - a0) * i / n), cy + r * math.cos(a0 + (a1 - a0) * i / n)) for i in range(n + 1)]


def RoundRect(w, h, r, n=6, cx=0.0, cy=0.0):
    pts = []
    for (sx, sy, a0) in ((1, 1, 0), (1, -1, 90), (-1, -1, 180), (-1, 1, 270)):
        ccx, ccy = cx + sx * (w / 2 - r), cy + sy * (h / 2 - r)
        for i in range(n + 1):
            a = math.radians(a0 + 90 * i / n)
            pts.append((ccx + r * math.sin(a), ccy + r * math.cos(a)))
    return pts


def Count(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)
