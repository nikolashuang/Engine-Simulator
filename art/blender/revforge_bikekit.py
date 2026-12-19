"""Modelling kit for the REVFORGE supersport: traced side panels, lofts, sweeps, lathes and tubes.

Blender materials are named MATERIAL_PREFIX + palette name so they never share a material with
revforge_common (both palettes have Paint, Metal, Rim, Tyre, ...).

Frame: metres, +X right, +Y forward, +Z up, ground at z = 0."""

import math

import bmesh
import bpy
from mathutils import Vector
from mathutils.geometry import delaunay_2d_cdt

# name: (colour, metallic, roughness, emission, alpha)
PALETTE = {
    "Paint": ((0.47, 0.002, 0.006), 0.0, 0.18, None, 1.0),
    "PaintDark": ((0.012, 0.012, 0.014), 0.0, 0.3, None, 1.0),
    "PaintBlue": ((0.004, 0.012, 0.21), 0.0, 0.22, None, 1.0),
    "PaintNavy": ((0.002, 0.004, 0.07), 0.0, 0.22, None, 1.0),
    "PaintWhite": ((0.85, 0.85, 0.85), 0.0, 0.22, None, 1.0),
    "Plastic": ((0.012, 0.012, 0.013), 0.0, 0.55, None, 1.0),
    "Frame": ((0.03, 0.03, 0.033), 0.6, 0.45, None, 1.0),
    "Engine": ((0.02, 0.02, 0.022), 0.5, 0.5, None, 1.0),
    "Metal": ((0.45, 0.46, 0.48), 1.0, 0.38, None, 1.0),
    "Chrome": ((0.85, 0.85, 0.87), 1.0, 0.12, None, 1.0),
    "Gold": ((0.75, 0.58, 0.22), 1.0, 0.3, None, 1.0),
    "Rim": ((0.012, 0.012, 0.013), 0.6, 0.35, None, 1.0),
    "Tyre": ((0.009, 0.009, 0.009), 0.0, 0.85, None, 1.0),
    "Seat": ((0.008, 0.008, 0.009), 0.0, 0.6, None, 1.0),
    "Glass": ((0.55, 0.6, 0.62), 0.0, 0.03, None, 0.28),
    "Lens": ((0.015, 0.016, 0.02), 0.2, 0.04, None, 1.0),
    "HeadLight": ((0.95, 0.96, 1.0), 0.0, 0.2, (0.9, 0.95, 1.0), 1.0),
    "TailLight": ((0.6, 0.01, 0.01), 0.0, 0.2, (1.0, 0.03, 0.02), 1.0),
    "Amber": ((0.9, 0.42, 0.03), 0.0, 0.25, None, 1.0),
    "Disc": ((0.42, 0.41, 0.39), 1.0, 0.42, None, 1.0),
}


MATERIAL_PREFIX = "Bike"


def Material(name):
    mat = bpy.data.materials.get(MATERIAL_PREFIX + name)
    if mat:
        return mat
    color, metallic, roughness, emission, alpha = PALETTE[name]
    mat = bpy.data.materials.new(MATERIAL_PREFIX + name)
    mat.use_nodes = True
    mat.diffuse_color = (*color, alpha)
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Alpha"].default_value = alpha
    if name.startswith("Paint"):
        bsdf.inputs["Coat Weight"].default_value = 0.3
        bsdf.inputs["Coat Roughness"].default_value = 0.05
    if emission:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 2.0
    return mat


def Collection(name):
    collection = bpy.data.collections.get(name)
    if collection is None:
        collection = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(collection)
    return collection


def Finish(name, bm, material, collection, angle=40.0):
    """bmesh to a smooth-shaded object with sharp edges above angle degrees."""
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(Material(material))
    for poly in mesh.polygons:
        poly.use_smooth = True
    mesh.set_sharp_from_angle(angle=math.radians(angle))
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    return obj


# ---------------------------------------------------------------------------------------------
# Curves


def Curve(points):
    """Smooth function through (t, value) points (Catmull-Rom, clamped at the ends)."""
    points = sorted(points)

    def At(t):
        if t <= points[0][0]:
            return points[0][1]
        if t >= points[-1][0]:
            return points[-1][1]
        for i in range(len(points) - 1):
            (t1, v1), (t2, v2) = points[i], points[i + 1]
            if t1 <= t <= t2:
                t0, v0 = points[i - 1] if i > 0 else (2 * t1 - t2, 2 * v1 - v2)
                t3, v3 = points[i + 2] if i + 2 < len(points) else (2 * t2 - t1, 2 * v2 - v1)
                u = (t - t1) / (t2 - t1)
                m1 = (v2 - v0) / (t2 - t0) * (t2 - t1)
                m2 = (v3 - v1) / (t3 - t1) * (t2 - t1)
                u2, u3 = u * u, u * u * u
                return (2 * u3 - 3 * u2 + 1) * v1 + (u3 - 2 * u2 + u) * m1 + (-2 * u3 + 3 * u2) * v2 + (u3 - u2) * m2
        return points[-1][1]
    return At


def Smooth(points, step=0.012, closed=False):
    """Resample a polyline of tuples (any dimension) as a centripetal-ish Catmull-Rom spline."""
    pts = [Vector(p) for p in points]
    count = len(pts)
    out = []
    segments = count if closed else count - 1
    for i in range(segments):
        p1, p2 = pts[i], pts[(i + 1) % count]
        p0 = pts[(i - 1) % count] if (closed or i > 0) else p1 + (p1 - p2)
        p3 = pts[(i + 2) % count] if (closed or i + 2 < count) else p2 + (p2 - p1)
        length = (p2 - p1).length
        steps = max(int(math.ceil(length / step)), 1)
        m1 = (p2 - p0) * 0.5
        m2 = (p3 - p1) * 0.5
        # Limit tangents so tight corners do not overshoot
        for m in (m1, m2):
            if m.length > 1.5 * length and m.length > 0:
                m *= 1.5 * length / m.length
        for k in range(steps):
            u = k / steps
            u2, u3 = u * u, u * u * u
            out.append((2 * u3 - 3 * u2 + 1) * p1 + (u3 - 2 * u2 + u) * m1 + (-2 * u3 + 3 * u2) * p2 + (u3 - u2) * m2)
    if not closed:
        out.append(pts[-1])
    return [tuple(p) for p in out]


def Mixed(points, step=0.012):
    """Closed outline from points; a point tagged (y, z, 'c') is a hard corner, runs between corners are splined."""
    count = len(points)
    corners = [i for i, p in enumerate(points) if len(p) > 2]
    if not corners:
        return Smooth([p[:2] for p in points], step, closed=True)
    out = []
    for k, start in enumerate(corners):
        end = corners[(k + 1) % len(corners)]
        run = []
        i = start
        while True:
            run.append(points[i][:2])
            if i == end and len(run) > 1:
                break
            i = (i + 1) % count
        out += Smooth(run, step)[:-1]
    return out


def Densify(poly, step):
    out = []
    for i, p in enumerate(poly):
        a, b = Vector(p), Vector(poly[(i + 1) % len(poly)])
        steps = max(int(math.ceil((b - a).length / step)), 1)
        out += [tuple(a.lerp(b, k / steps)) for k in range(steps)]
    return out


def Inside(point, poly):
    x, y = point
    inside = False
    j = len(poly) - 1
    for i in range(len(poly)):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
            inside = not inside
        j = i
    return inside


# ---------------------------------------------------------------------------------------------
# Primitives


def SidePanel(name, outline, width, material, collection, holes=(), res=0.014, lip=0.012, sides=(1, -1), angle=40.0, roll=0.0, regions=()):
    """Body panel traced in the side view. outline/holes are closed (y, z) polygons; width(y, z) is
    the panel's x. The mesh is a constrained Delaunay fill of the outline pushed out to width, with a
    lip folded inward along every edge so the panel reads as a moulded shell."""
    loops = [Densify(outline, res)] + [Densify(h, res * 0.7) for h in holes]
    verts, edges = [], []
    for loop in loops:
        base = len(verts)
        verts += [Vector(p) for p in loop]
        edges += [(base + i, base + (i + 1) % len(loop)) for i in range(len(loop))]
    regionLoops = [Densify(poly, res) for poly, _ in regions]
    for loop in regionLoops:
        base = len(verts)
        verts += [Vector(p) for p in loop]
        edges += [(base + i, base + (i + 1) % len(loop)) for i in range(len(loop))]
    ys = [p[0] for p in loops[0]]
    zs = [p[1] for p in loops[0]]
    boundary = [p for loop in loops for p in loop]
    # Rings of vertices parallel to every edge, so the rolled band is built from even strips
    band = 0.0
    if roll > 0:
        band = roll
        def Valid(p):
            return Inside(p, loops[0]) and not any(Inside(p, h) for h in loops[1:])
        for loop in loops:
            count = len(loop)
            for offset in (roll * 0.3, roll * 0.62, roll):
                for i in range(count):
                    a, b = Vector(loop[i - 1]), Vector(loop[(i + 1) % count])
                    t = (b - a)
                    if t.length < 1e-9:
                        continue
                    n = Vector((-t.y, t.x)).normalized()
                    for sign in (1, -1):
                        p = Vector(loop[i]) + n * offset * sign
                        if Valid(tuple(p)) and min((p.x - q[0]) ** 2 + (p.y - q[1]) ** 2 for q in boundary) > (offset * 0.93) ** 2:
                            verts.append(p)
                            break
    y = min(ys) + res * 0.5
    row = 0
    while y < max(ys):
        z = min(zs) + (res * 0.5 if row % 2 else res)
        while z < max(zs):
            p = (y, z)
            if Inside(p, loops[0]) and not any(Inside(p, h) for h in loops[1:]):
                if min((p[0] - b[0]) ** 2 + (p[1] - b[1]) ** 2 for b in boundary) > (band + res * 0.55) ** 2:
                    verts.append(Vector(p))
            z += res
        y += res * 0.866
        row += 1
    outVerts, _, outFaces, *_ = delaunay_2d_cdt(verts, edges, [], 0, 1e-6)
    faces, faceMaterial = [], []
    for face in outFaces:
        c = sum((outVerts[i] for i in face), Vector((0, 0))) / len(face)
        if Inside(tuple(c), loops[0]) and not any(Inside(tuple(c), h) for h in loops[1:]):
            faces.append(tuple(face))
            faceMaterial.append(next((k + 1 for k, loop in enumerate(regionLoops) if Inside(tuple(c), loop)), 0))
    edgeUse = {}
    for face in faces:
        for k in range(3):
            key = tuple(sorted((face[k], face[(k + 1) % 3])))
            edgeUse[key] = edgeUse.get(key, 0) + 1
    rim = [key for key, used in edgeUse.items() if used == 1]
    # Roll the surface inward near every edge (quarter-round of radius roll)
    xs = []
    edgePoints = [Vector(p) for loop in loops for p in Densify(loop, res * 0.5)]
    for p in outVerts:
        w = width(p.x, p.y)
        if roll > 0:
            d = min((p - q).length_squared for q in edgePoints) ** 0.5
            u = 1.0 - min(d / roll, 1.0)
            w -= roll * (1.0 - math.sqrt(max(1.0 - u * u, 0.0)))
        xs.append(max(w, 0.0))
    bm = bmesh.new()
    for side in sides:
        outer = [bm.verts.new((side * xs[i], p.x, p.y)) for i, p in enumerate(outVerts)]
        for face, index in zip(faces, faceMaterial):
            a, b, c = (outer[i] for i in face)
            normal = (b.co - a.co).cross(c.co - a.co)
            try:
                bm.faces.new((a, b, c) if normal.x * side > 0 else (a, c, b)).material_index = index
            except ValueError:
                pass
        if lip > 0:
            inner = {}
            for key in rim:
                for i in key:
                    if i not in inner:
                        p = outVerts[i]
                        inner[i] = bm.verts.new((side * max(xs[i] - lip, 0.0), p.x, p.y))
                try:
                    bm.faces.new((outer[key[0]], outer[key[1]], inner[key[1]], inner[key[0]]))
                except ValueError:
                    pass
    obj = Finish(name, bm, material, collection, angle)
    for _, extra in regions:
        obj.data.materials.append(Material(extra))
    return obj


def PaintRegions(obj, regions):
    """Give faces whose (y, z) centre falls inside a side-view polygon another material."""
    mesh = obj.data
    slots = {}
    for poly in mesh.polygons:
        c = poly.center
        for outline, material in regions:
            if Inside((c.y, c.z), outline):
                if material not in slots:
                    mesh.materials.append(Material(material))
                    slots[material] = len(mesh.materials) - 1
                poly.material_index = slots[material]
                break
    return obj


def Loft(name, rings, material, collection, caps=True, closed=True, angle=40.0):
    """Skin between rings (lists of 3D points, same count each)."""
    bm = bmesh.new()
    vrings = [[bm.verts.new(p) for p in ring] for ring in rings]
    count = len(rings[0])
    span = count if closed else count - 1
    for a, b in zip(vrings, vrings[1:]):
        for i in range(span):
            j = (i + 1) % count
            try:
                bm.faces.new((a[i], a[j], b[j], b[i]))
            except ValueError:
                pass
    if caps and closed:
        for ring, flip in ((vrings[0], True), (vrings[-1], False)):
            try:
                bm.faces.new(list(reversed(ring)) if not flip else ring)
            except ValueError:
                pass
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return Finish(name, bm, material, collection, angle)


def SuperRing(y, w, zb, zt, count=28, top=2.4, bottom=2.4, shoulder=0.5):
    """Closed cross-section at station y: half width w, from zb to zt, widest at shoulder (0..1 of the
    height); top/bottom are superellipse exponents (2 = ellipse, higher = boxier)."""
    zc = zb + (zt - zb) * shoulder
    ring = []
    for i in range(count):
        a = -math.pi / 2 + 2 * math.pi * i / count
        c, s = math.cos(a), math.sin(a)
        e = top if s >= 0 else bottom
        x = w * math.copysign(abs(c) ** (2 / e), c)
        h = (zt - zc) if s >= 0 else (zc - zb)
        ring.append((x, y, zc + h * math.copysign(abs(s) ** (2 / e), s)))
    return ring


def Sweep(name, path, section, material, collection, closed=False, caps=False, angle=40.0, step=0.012):
    """Sweep a cross-section along a (y, z) path. section(t, s) with t in 0..1 returns (x, d) points,
    d measured along the path normal (to the left of travel: up when the path runs toward -y)."""
    pts = Smooth(path, step)
    lengths = [0.0]
    for a, b in zip(pts, pts[1:]):
        lengths.append(lengths[-1] + (Vector(b) - Vector(a)).length)
    total = lengths[-1] or 1.0
    rings = []
    for i, p in enumerate(pts):
        a = Vector(pts[max(i - 1, 0)])
        b = Vector(pts[min(i + 1, len(pts) - 1)])
        tangent = (b - a).normalized()
        normal = Vector((-tangent.y, tangent.x))
        rings.append([(x, p[0] + d * normal.x, p[1] + d * normal.y) for x, d in section(lengths[i] / total, lengths[i])])
    return Loft(name, rings, material, collection, caps=caps, closed=closed, angle=angle)


def Arch(w, drop, count=14, power=2.0):
    """Open arch section: crest at d = 0 in the middle, edges at x = +-w dropped by drop."""
    return [(w * (2 * i / count - 1), -drop * abs(2 * i / count - 1) ** power) for i in range(count + 1)]


def Tube(name, points, radius, material, collection, segments=12, caps=True, angle=40.0, step=None):
    """Round tube along 3D points. radius is a number or a function of 0..1."""
    pts = [Vector(p) for p in (Smooth(points, step) if step else points)]
    rings = []
    up = Vector((0, 0, 1))
    for i, p in enumerate(pts):
        tangent = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        side = tangent.cross(up)
        if side.length < 1e-4:
            side = tangent.cross(Vector((0, 1, 0)))
        side.normalize()
        other = side.cross(tangent).normalized()
        r = radius(i / max(len(pts) - 1, 1)) if callable(radius) else radius
        rings.append([tuple(p + r * (math.cos(2 * math.pi * k / segments) * side + math.sin(2 * math.pi * k / segments) * other)) for k in range(segments)])
    return Loft(name, rings, material, collection, caps=caps, angle=angle)


def Lathe(name, profile, center, material, collection, segments=48, closed=True, angle=40.0):
    """Revolve (x, r) profile points about the X axis through center = (y, z)."""
    rings = []
    for k in range(segments):
        a = 2 * math.pi * k / segments
        rings.append([(x, center[0] + r * math.cos(a), center[1] + r * math.sin(a)) for x, r in profile])
    rings.append(rings[0])
    return Loft(name, rings, material, collection, caps=False, closed=closed, angle=angle)


def Box(name, center, size, material, collection, rotation=None, bevel=0.0, angle=40.0):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=2, affect="EDGES", profile=0.5)
    if rotation is not None:
        bmesh.ops.transform(bm, matrix=rotation.to_4x4(), verts=bm.verts)
    bmesh.ops.translate(bm, vec=Vector(center), verts=bm.verts)
    return Finish(name, bm, material, collection, angle)


def Ellipsoid(name, center, radii, material, collection, power=2.4, rotation=None):
    """Superellipsoid pod (mirror heads, covers)."""
    rings = []
    stacks, slices = 12, 20
    for i in range(stacks + 1):
        phi = -math.pi / 2 + math.pi * i / stacks
        ring = []
        for k in range(slices):
            th = 2 * math.pi * k / slices
            def P(v):
                return math.copysign(abs(v) ** (2 / power), v)
            p = Vector((radii[0] * P(math.cos(phi)) * P(math.cos(th)), radii[1] * P(math.cos(phi)) * P(math.sin(th)), radii[2] * P(math.sin(phi))))
            if rotation is not None:
                p = rotation @ p
            ring.append(tuple(p + Vector(center)))
        rings.append(ring)
    return Loft(name, rings, material, collection, caps=False)


def Join(name, objects):
    objects = [o for o in objects if o is not None]
    ctx = bpy.context
    for o in ctx.view_layer.objects:
        o.select_set(False)
    for o in objects:
        o.select_set(True)
    ctx.view_layer.objects.active = objects[0]
    if len(objects) > 1:
        with ctx.temp_override(active_object=objects[0], selected_editable_objects=objects, selected_objects=objects):
            bpy.ops.object.join()
    objects[0].name = name
    objects[0].data.name = name
    return objects[0]
