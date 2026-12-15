"""REVFORGE tracks built from the same segment lists as src/shared/Race/TrackConfig.luau.

The geometry follows Track.luau exactly (map X, Y in metres, heading 0 = +X, left turns +1), so
a distance along the simulated track lands on the modelled road. Blender X, Y = map X, Y and
Z is up; the road surface is at Z = 0 and the start line at the origin, heading +X.

Every track also has two hidden markers under the start line, Anchor at (0, 0) and AnchorX at
(20, 0), so the Roblox side can recover the map frame whatever the importer does to the pivot.

Run inside Blender:  import revforge_tracks; revforge_tracks.BuildAll()
"""

import math

import bmesh
import bpy
from mathutils import Matrix

import revforge_common as C

QUARTER = math.pi / 2
CHUNK_LENGTH = 250.0  # m of centreline per mesh chunk; keeps every MeshPart well under 2048 studs
ARC_STEP = math.radians(3)


def Corner(radius, angle, turn=1):
    return {"Length": radius * angle, "Radius": radius, "Turn": turn}


def Straight(length):
    return {"Length": length}


def Chicane(radius, angle):
    return [Corner(radius, angle, 1), Corner(radius, 2 * angle, -1), Corner(radius, angle, 1)]


def ChicaneAdvance(radius, angle):
    return 4 * radius * math.sin(angle)


def Flatten(*items):
    out = []
    for item in items:
        out.extend(item if isinstance(item, list) else [item])
    return out


def _Club():
    r1, r2, r3, r4, s1, s2 = 30, 60, 25, 90, 700, 300
    s3 = s1 + r1 - r2 - r3 + r4
    s4 = r1 + s2 + r2 - r3 - r4
    cr, ca = 25, math.radians(40)
    return Flatten(
        Straight(s1), Corner(r1, QUARTER), Straight(s2), Corner(r2, QUARTER),
        Straight(300), Chicane(cr, ca), Straight(s3 - 300 - ChicaneAdvance(cr, ca)), Corner(r3, QUARTER),
        Straight(s4), Corner(r4, QUARTER),
    )


def _Road():
    r1, r2, r3, r4, s1, s2 = 50, 120, 40, 150, 900, 400
    s3 = s1 + r1 - r2 - r3 + r4
    s4 = r1 + s2 + r2 - r3 - r4
    cr, ca = 35, math.radians(30)
    return Flatten(
        Straight(400), Chicane(cr, ca), Straight(s1 - 400 - ChicaneAdvance(cr, ca)), Corner(r1, QUARTER),
        Straight(s2), Corner(r2, QUARTER), Straight(s3), Corner(r3, QUARTER), Straight(s4), Corner(r4, QUARTER),
    )


TRACKS = {
    "CLUB_CIRCUIT": {"Segments": _Club(), "Width": 12.0, "Circuit": True, "Stands": (60, 260)},
    "ROAD_COURSE": {"Segments": _Road(), "Width": 14.0, "Circuit": True, "Stands": (60, 300)},
    "SPEED_OVAL": {"Segments": Flatten(Straight(800), Corner(150, math.pi), Straight(800), Corner(150, math.pi)), "Width": 16.0, "Circuit": True, "Stands": (150, 650)},
    "TOP_SPEED_STRAIGHT": {"Segments": [Straight(8000)], "Width": 16.0, "Circuit": False, "Stands": (-20, 180)},
}

# ---------------------------------------------------------------------------------------------
# Centreline (mirrors Track.luau)


class Centreline:
    def __init__(self, segments):
        self.Segments = []
        x = y = heading = 0.0
        start = 0.0
        for item in segments:
            turn = item.get("Turn", 1)
            self.Segments.append({"Start": start, "Length": item["Length"], "Radius": item.get("Radius"), "Turn": turn, "X": x, "Y": y, "Heading": heading})
            x, y, heading = self._Advance(x, y, heading, item.get("Radius"), turn, item["Length"])
            start += item["Length"]
        self.Length = start
        self.ClosureError = math.hypot(x, y)

    @staticmethod
    def _Advance(x, y, heading, radius, turn, distance):
        if not radius:
            return x + distance * math.cos(heading), y + distance * math.sin(heading), heading
        angle = distance / radius * turn
        cx = x - radius * turn * math.sin(heading)
        cy = y + radius * turn * math.cos(heading)
        h = heading + angle
        return cx + radius * turn * math.sin(h), cy - radius * turn * math.cos(h), h

    def Segment(self, distance):
        distance = min(max(distance, 0.0), self.Length)
        for segment in reversed(self.Segments):
            if segment["Start"] <= distance + 1e-9:
                return segment
        return self.Segments[0]

    def Pose(self, distance):
        """Map position and heading at a distance (clamped, no wrap: callers pass 0..Length)."""
        if distance < 0 or distance > self.Length:  # Run-off before the start or after the end
            end = 0.0 if distance < 0 else self.Length
            x, y, h = self.Pose(end)
            extra = distance - end
            return x + extra * math.cos(h), y + extra * math.sin(h), h
        segment = self.Segment(distance)
        return self._Advance(segment["X"], segment["Y"], segment["Heading"], segment["Radius"], segment["Turn"], distance - segment["Start"])

    def Point(self, distance, offset, z=0.0):
        x, y, h = self.Pose(distance)
        return (x - offset * math.sin(h), y + offset * math.cos(h), z)

    def Samples(self, d0, d1):
        """Distances from d0 to d1 dense enough that chords follow the arcs."""
        out = [d0]
        for segment in self.Segments:
            a, b = segment["Start"], segment["Start"] + segment["Length"]
            if b <= d0 or a >= d1:
                continue
            if segment["Radius"]:
                step = segment["Radius"] * ARC_STEP
                d = max(a, d0)
                while d + step < min(b, d1) - 1e-6:
                    d += step
                    out.append(d)
            if d0 < b < d1:
                out.append(b)
        out.append(d1)
        return sorted(set(round(d, 6) for d in out))


# ---------------------------------------------------------------------------------------------
# Mesh building: one bmesh per material per chunk


class Builder:
    def __init__(self):
        self.Meshes = {}

    def Bm(self, material):
        if material not in self.Meshes:
            self.Meshes[material] = bmesh.new()
        return self.Meshes[material]

    def Ribbon(self, line, d0, d1, inner, outer, z, material):
        bm = self.Bm(material)
        previous = None
        for d in line.Samples(d0, d1):
            pair = (bm.verts.new(line.Point(d, inner, z)), bm.verts.new(line.Point(d, outer, z)))
            if previous:
                bm.faces.new((previous[0], previous[1], pair[1], pair[0]))
            previous = pair

    def Wall(self, line, d0, d1, inner, outer, z0, z1, material):
        bm = self.Bm(material)
        previous = None
        first = last = None
        for d in line.Samples(d0, d1):
            ring = [bm.verts.new(line.Point(d, o, z)) for o, z in ((inner, z0), (inner, z1), (outer, z1), (outer, z0))]
            if previous:
                for k in range(3):
                    bm.faces.new((previous[k], previous[k + 1], ring[k + 1], ring[k]))
            else:
                first = ring
            previous = ring
            last = ring
        bm.faces.new(first)
        bm.faces.new(list(reversed(last)))

    def Block(self, center, size, heading, material):
        bm = self.Bm(material)
        matrix = Matrix.Translation(center) @ Matrix.Rotation(heading, 4, "Z") @ Matrix.Diagonal((*size, 1.0))
        bmesh.ops.create_cube(bm, size=1.0, matrix=matrix)

    def Flush(self, prefix, collection):
        objects = []
        for material, bm in self.Meshes.items():
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
            objects.append(C.ObjectFromBmesh(f"{prefix}_{material}", bm, [material], collection))
        self.Meshes = {}
        return objects


def Anchors(collection):
    b = Builder()
    b.Block((0, 0, -1.5), (1, 1, 1), 0, "Trim")
    objs = b.Flush("Anchor", collection)
    objs[0].name = "Anchor"
    b.Block((20, 0, -1.5), (1, 1, 1), 0, "Trim")
    objs = b.Flush("AnchorX", collection)
    objs[0].name = "AnchorX"


def BuildCircuit(trackId):
    spec = TRACKS[trackId]
    line = Centreline(spec["Segments"])
    half = spec["Width"] / 2
    verge = 10.0
    collection = C.Collection(trackId)
    C.ClearCollection(collection)
    runOff = 0.0 if spec["Circuit"] else 400.0  # Straights get braking room past the end
    lead = 0.0 if spec["Circuit"] else -60.0
    total = line.Length + runOff
    chunks = max(1, math.ceil((total - lead) / CHUNK_LENGTH))
    chunkLength = (total - lead) / chunks
    for index in range(chunks):
        d0 = lead + index * chunkLength
        d1 = d0 + chunkLength
        b = Builder()
        b.Ribbon(line, d0, d1, -half, half, 0.0, "Asphalt")
        for side in (-1, 1):
            b.Ribbon(line, d0, d1, side * (half - 0.45), side * (half - 0.2), 0.01, "Line")
            b.Ribbon(line, d0, d1, side * half, side * (half + verge), -0.03, "Verge")
            b.Wall(line, d0, d1, side * (half + verge), side * (half + verge + 0.6), -0.1, 1.0, "Barrier")
        # Kerbs on corners: 3 m red and white blocks on both edges
        for segment in line.Segments:
            if not segment["Radius"]:
                continue
            a = max(segment["Start"], d0)
            e = min(segment["Start"] + segment["Length"], d1)
            d = segment["Start"] + math.floor((a - segment["Start"]) / 3.0) * 3.0
            while d < e - 1e-6:
                s, t = max(d, a), min(d + 3.0, e)
                if t > s:
                    colour = "KerbRed" if int(round((d - segment["Start"]) / 3.0)) % 2 == 0 else "KerbWhite"
                    for side in (-1, 1):
                        b.Ribbon(line, s, t, side * half, side * (half + 1.2), 0.04, colour)
                d += 3.0
        b.Flush(f"C{index:02d}", collection)

    StartFinish(line, half, collection)
    if not spec["Circuit"]:
        DistanceMarkers(line, half, collection)
    Stands(line, half, verge, spec["Stands"], collection)
    Anchors(collection)
    return collection, line


def StartFinish(line, half, collection):
    b = Builder()
    squares = int(half * 2)
    for row in range(2):
        for k in range(squares):
            material = "Line" if (row + k) % 2 == 0 else "Trim"
            lateral = -half + k + 0.5
            x, y, z = line.Point(-row * 1.0 - 0.5, lateral, 0.02)
            b.Block((x, y, z), (1.0, 1.0, 0.02), 0, material)
    # Grid boxes for eight starters, staggered
    for slot in range(8):
        d = -8.0 - slot * 8.0
        lateral = half * 0.45 * (1 if slot % 2 == 0 else -1)
        x, y, _ = line.Point(d, lateral)
        b.Block((x, y, 0.015), (0.3, 2.4, 0.02), 0, "Line")
    # Gantry over the line
    for side in (-1, 1):
        x, y, _ = line.Point(0, side * (half + 2.0))
        b.Block((x, y, 3.6), (0.6, 0.6, 7.2), 0, "Concrete")
    x, y, _ = line.Point(0, 0)
    b.Block((x, y, 7.0), (1.2, half * 2 + 5.0, 1.4), 0, "Trim")
    b.Flush("StartLine", collection)
    lights = Builder()
    for k in range(5):
        lights.Block((x - 0.61, y - 2.0 + k, 6.9), (0.05, 0.6, 0.6), 0, "Lamp")
        lights.Flush(f"StartLight{k + 1}", collection)


def DistanceMarkers(line, half, collection):
    b = Builder()
    d = 0.0
    while d <= line.Length + 1e-6:
        for side in (-1, 1):
            x, y, _ = line.Point(d, side * (half + 3.0))
            b.Block((x, y, 1.5), (0.2, 0.2, 3.0), 0, "Concrete")
            b.Block((x, y, 3.3), (0.1, 1.6, 1.0), 0, "Board")
        d += 1000.0
    b.Flush("Markers", collection)


def Stands(line, half, verge, span, collection):
    """Grandstand outside the start straight (right side) and pit garages inside it."""
    d0, d1 = span
    length = d1 - d0
    xm, ym, heading = line.Pose((d0 + d1) / 2)
    b = Builder()

    def Place(offset, z, size, material):
        x, y, _ = line.Point((d0 + d1) / 2, offset)
        b.Block((x, y, z), size, heading, material)

    base = -(half + verge + 3.0)
    for step in range(6):
        Place(base - step * 1.6 - 0.8, 0.45 + step * 0.9, (length, 1.6, 0.9 + step * 1.8), "Concrete" if step == 0 else "Stand")
    Place(base - 5.0, 9.5, (length + 4, 12.0, 0.3), "Roof")
    for k in range(int(length // 20) + 1):
        x, y, _ = line.Point(d0 + k * (length / max(1, int(length // 20))), base - 9.4)
        b.Block((x, y, 4.8), (0.4, 0.4, 9.6), heading, "Metal")
    pit = half + verge + 6.0
    Place(pit + 5.0, 3.5, (length, 10.0, 7.0), "Concrete")
    Place(pit + 5.0, 7.2, (length + 2, 11.0, 0.4), "Roof")
    for k in range(int(length // 8)):
        x, y, _ = line.Point(d0 + 4 + k * 8, pit - 0.02)
        b.Block((x, y, 2.0), (6.0, 0.1, 4.0), heading, "Trim")
    b.Flush("Buildings", collection)


# ---------------------------------------------------------------------------------------------
# Drag strip: matches DragController (start line at the origin, lanes 8 studs either side)

QUARTER_MILE = 402.336
LANE_OFFSET = 8 * 0.28
DRAG_MARKS = [(18.288, "60 ft"), (100.584, "330 ft"), (201.168, "1/8"), (304.8, "1000 ft"), (QUARTER_MILE, "1/4")]


def BuildDragStrip():
    collection = C.Collection("DRAG_STRIP")
    C.ClearCollection(collection)
    line = Centreline([Straight(QUARTER_MILE + 200)])
    half = LANE_OFFSET * 2
    start, end = -60.0, QUARTER_MILE + 200
    chunks = math.ceil((end - start) / CHUNK_LENGTH)
    step = (end - start) / chunks
    for index in range(chunks):
        d0, d1 = start + index * step, start + (index + 1) * step
        b = Builder()
        b.Ribbon(line, d0, d1, -half, half, 0.0, "Asphalt")
        b.Ribbon(line, d0, d1, -0.1, 0.1, 0.01, "Line")
        for side in (-1, 1):
            b.Ribbon(line, d0, d1, side * (half - 0.25), side * (half - 0.1), 0.01, "Line")
            b.Ribbon(line, d0, d1, side * half, side * (half + 6), -0.03, "Concrete")
            b.Wall(line, d0, d1, side * (half + 0.6), side * (half + 1.0), -0.1, 1.1, "Barrier")
        b.Flush(f"C{index:02d}", collection)
    b = Builder()
    b.Ribbon(line, -40, -12, -half + 0.2, half - 0.2, 0.005, "Gravel")  # Burnout box
    for d, _ in [(0.0, "Start")] + DRAG_MARKS:
        b.Ribbon(line, d - 0.15, d + 0.15, -half, half, 0.015, "Line")
        for side in (-1, 1):
            x, y, _ = line.Point(d, side * (half + 2.5))
            b.Block((x, y, 2.0), (0.25, 0.25, 4.0), 0, "Concrete")
            b.Block((x, y, 4.4), (0.1, 2.0, 0.9), 0, "Board")
    # Finish scoreboards, one per lane, facing the start
    for side in (-1, 1):
        x, y, _ = line.Point(QUARTER_MILE + 15, side * (half + 6))
        b.Block((x, y, 4.0), (0.6, 0.6, 8.0), 0, "Concrete")
    b.Flush("Strip", collection)
    for lane, side in (("L", 1), ("R", -1)):
        x, y, _ = line.Point(QUARTER_MILE + 15, side * (half + 6))
        board = Builder()
        board.Block((x, y, 8.5), (0.3, 7.0, 3.0), 0, "Trim")
        board.Flush(f"Scoreboard{lane}", collection)
    ChristmasTree(line, collection)
    Stands(line, half, 6.0, (-10, 120), collection)
    Anchors(collection)
    return collection, line


def ChristmasTree(line, collection):
    """Starting lights between the lanes behind the line; each lamp is its own mesh to light up."""
    x, y, _ = line.Point(-4.0, 0)
    b = Builder()
    b.Block((x, y, 1.6), (0.25, 0.25, 3.2), 0, "Metal")
    b.Block((x, y, 3.4), (0.35, 0.9, 2.6), 0, "Trim")
    b.Flush("Tree", collection)
    lamps = [("PreStage", 4.45), ("Stage", 4.2), ("Amber1", 3.85), ("Amber2", 3.5), ("Amber3", 3.15), ("Green", 2.8), ("Red", 2.45)]
    for lane, side in (("L", 1), ("R", -1)):
        for name, z in lamps:
            lamp = Builder()
            lamp.Block((x - 0.2, y + side * 0.24, z), (0.06, 0.26, 0.26), 0, "Lamp")
            lamp.Flush(f"Tree{lane}_{name}", collection)


def BuildAll():
    root = C.Collection("Tracks")
    report = {}
    for trackId in TRACKS:
        collection, line = BuildCircuit(trackId)
        report[trackId] = {"Length": round(line.Length, 3), "ClosureError": round(line.ClosureError, 6), "Objects": len(collection.objects)}
    collection, line = BuildDragStrip()
    report["DRAG_STRIP"] = {"Objects": len(collection.objects)}
    for trackId in list(TRACKS) + ["DRAG_STRIP"]:
        collection = bpy.data.collections[trackId]
        if collection.name not in root.children:
            bpy.context.scene.collection.children.unlink(collection)
            root.children.link(collection)
    return report


def ExportAll(folder):
    import os

    return {trackId: C.ExportCollection(bpy.data.collections[trackId], os.path.join(folder, f"{trackId}.glb")) for trackId in list(TRACKS) + ["DRAG_STRIP"]}
