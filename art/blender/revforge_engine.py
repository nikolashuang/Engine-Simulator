"""REVFORGE motorcycle engines. Run headless: blender -b -P art/blender/revforge_engine.py

Exports every motorcycle engine part as its own model, one GLB per engine family, and write
src/client/Engines/EngineModelConfig.luau (cylinder frames, crank export angle, piece names).

GLB layout: root nodes are catalogue part ids (empties); their children are meshes split one
material each (<Piece>_<Material>), so every Roblox MeshPart has one material. Engine frame,
metres: X along the crank (bike's right), Y forward, Z up, origin on the crank axis. Pistons and
rods are exported once, at their own pivots: piston on the wrist pin, rod on the big end, cylinder
axis +Z, crank axis +X. An Anchor cube marks the origin, as with the vehicle GLBs.
"""
import math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, bmesh
from mathutils import Matrix, Vector
import revforge_enginekit as K, revforge_engineparts as E, revforge_bikeengine as BK, revforge_v4engine as V4M

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.environ.get("OUT", os.path.join(ROOT, "art", "export", "engines"))
CONFIG = os.path.join(ROOT, "src", "client", "Engines", "EngineModelConfig.luau")
os.makedirs(OUT, exist_ok=True)

CATEGORIES = ("Block", "Crankshaft", "Pistons", "ConnectingRods", "CylinderHead", "Camshaft", "Intake", "Exhaust", "Flywheel")


def Ids(*ids):
    return dict(zip(CATEGORIES, ids))


def LineupIds(family):
    """The class lineup names every part <PREFIX>_<family>; the supercharged four adds its blower."""
    ids = dict(zip(CATEGORIES, (f"{p}_{family}" for p in ("BLK", "CRK", "PST", "ROD", "HEAD", "CAM", "INT", "EXH", "FLY"))))
    if family == "I4_998_SC":
        ids["Turbo"] = "SC_I4_998_SC"
    return ids


# (family, builder, spec, catalogue ids per category, extra crank (id, pins) built on the same case)
FAMILIES = [
    ("P2_700_PT", "Inline", BK.TWIN, Ids("BLK_P2_700_PT", "CRK_686_P2", "PST_80_FORGED_P2", "ROD_118_P2", "HEAD_P2_700_PT",
                                         "CAM_P2_235", "INT_P2_TB", "EXH_P2_21", "FLY_P2_ROTOR"), None),
    ("I3_890_CP", "Inline", BK.CP3, Ids("BLK_I3_890_CP", "CRK_621_CP3", "PST_78_FORGED_CP3", "ROD_104_CP3", "HEAD_I3_890_CP",
                                        "CAM_CP3_235", "INT_CP3_TB", "EXH_CP3_31", "FLY_CP3_ROTOR"), None),
    ("I3_765_TR", "Inline", BK.I3, Ids("BLK_I3_765_TR", "CRK_534_I3", "PST_78_FORGED_I3", "ROD_100_I3", "HEAD_I3_765_TR",
                                       "CAM_I3_248", "INT_I3_ITB", "EXH_I3_31", "FLY_I3_ROTOR"), None),
    ("I4_600_SS", "Inline", BK.SS600, Ids("BLK_I4_600_SS", "CRK_438_SS", "PST_66_FORGED_SS", "ROD_88_SS", "HEAD_I4_600_SS",
                                          "CAM_SS_245", "INT_SS_ITB", "EXH_SS_421", "FLY_SS_ROTOR"), None),
    ("I4_1000_SB", "Inline", BK.SB1000, Ids("BLK_I4_1000_SB", "CRK_536_FLAT", "PST_77_FORGED_SB", "ROD_102_SB", "HEAD_I4_1000_SB",
                                            "CAM_SB_255", "INT_SB_ITB", "EXH_SB_421", "FLY_SB_ROTOR"), ("CRK_536_CROSS", BK.CROSSPLANE)),
    ("V4_1000_SB", "V", V4M.V4, Ids("BLK_V4_1000_SB", "CRK_484_V4", "PST_81_FORGED_V4", "ROD_93_V4", "HEAD_V4_1000_SB",
                                    "CAM_V4_250", "INT_V4_ITB", "EXH_V4_SB", "FLY_V4_ROTOR"), None),
    # The 1103 shares the V4 R top end: only its own crankcase and crank are exported
    ("V4_1103_SB", "V", V4M.V4_1103, {"Block": "BLK_V4_1103_SB", "Crankshaft": "CRK_535_V4"}, None),
    ("V2_955_SS", "V", V4M.VTWIN, LineupIds("V2_955_SS"), None),
] + [(f, "Inline", getattr(BK, f), LineupIds(f), None) for f in (
    "P2_321_SP", "I4_399_SP", "P2_451_SP", "P2_649_SP", "I4_636_SS", "I4_749_SS", "I3_660_SS", "I4_998_CP", "I4_999_RR", "I4_998_SC")]

CATEGORY = {"BLK": "Block", "CRK": "Crankshaft", "PST": "Pistons", "ROD": "ConnectingRods", "HEAD": "CylinderHead",
            "CAM": "Camshaft", "INT": "Intake", "EXH": "Exhaust", "FLY": "Flywheel"}


def Reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for m in list(bpy.data.materials):
        bpy.data.materials.remove(m)


def SplitByMaterial(obj, parent, col):
    me = obj.data
    pieces = []
    used = sorted({p.material_index for p in me.polygons})
    for mi in used:
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index != mi], context="FACES")
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        mat = me.materials[mi]
        for f in bm.faces:
            f.material_index = 0
        name = obj.name.split("_", 3)[-1].split(".")[0] if obj.name.startswith("__src") else obj.name.split(".")[0]
        piece = f"{name}_{mat.name}"
        new = bpy.data.meshes.new(piece)
        bm.to_mesh(new)
        bm.free()
        new.materials.append(mat)
        o = bpy.data.objects.new(piece, new)
        o.matrix_world = obj.matrix_world.copy()
        col.objects.link(o)
        o.parent = parent
        pieces.append(o)
    return pieces


def Export(family, groups, path):
    # free the plain names for the exported pieces
    for i, o in enumerate(list(bpy.data.objects)):
        o.name = f"__src{i}_" + o.name
    col = K.Collection("_Export_" + family)
    count = 0
    names = {}
    for pid, objs in groups.items():
        e = bpy.data.objects.new(pid, None)
        col.objects.link(e)
        names[pid] = []
        for o in objs:
            for p in SplitByMaterial(o, e, col):
                names[pid].append(p.name.split(".")[0])
                count += sum(len(f.vertices) - 2 for f in p.data.polygons)
    anchor = K.Box("Anchor", (0, 0, 0), (0.01, 0.01, 0.01), "Steel", col)
    bpy.ops.object.select_all(action="DESELECT")
    for o in col.objects:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
                              export_cameras=False, export_lights=False)
    print("EXPORT", path, count, "tris")
    return names


def ByName(parts):
    return {o.name.split(".")[0]: o for objs in parts.values() for o in objs}


def Standalone(s, col, pistonId, rodId):
    k = s["Scale"]
    p = E.Piston(s, col, pistonId + "_Piston", "dome", True)
    r = E.ConnectingRod(s, col, rodId + "_Rod")
    for o in (p, r):
        o.data.transform(Matrix.Scale(k, 4))
    p.name, r.name = "Piston", "Rod"
    return p, r


def Grouped(parts, ids):
    """Catalogue id -> objects, for every category but the pistons and rods (exported standalone)."""
    for o in parts["Pistons"] + parts["ConnectingRods"]:
        bpy.data.objects.remove(o)
    keep = {c: ids[c] for c in ids if c not in ("Pistons", "ConnectingRods")}
    for c, objs in parts.items():
        if c not in keep and c not in ("Pistons", "ConnectingRods"):
            for o in objs:
                bpy.data.objects.remove(o)
    return {pid: list(parts[c]) for c, pid in keep.items()}


def Family(family, builder, spec, ids, extraCrank):
    Reset()
    if builder == "V":
        s, parts = V4M.Build(spec, angle=0.0, scale=True)
    else:
        s, parts = BK.Build(spec, angle=0.0, scale=True)
    k = s["Scale"]
    if builder == "V":
        cyl = {}
        for b in V4M.Banks(dict(s, Scale=k)):
            axis = b["M"].to_3x3() @ Vector((0, 0, 1))
            for x, n in zip(b["Xs"], b["Numbers"]):
                cyl[n] = {"X": (b["M"] @ Vector((x, 0, 0))).x * k, "Axis": tuple(round(c, 6) for c in axis)}
        cylinders = [cyl[n] for n in sorted(cyl)]
        exportAngle = 0.0
    else:
        t = math.radians(s["Tilt"])
        cylinders = [{"X": x * k, "Axis": (0.0, math.sin(t), math.cos(t))} for x in s["Xs"]]
        exportAngle = s["Tilt"]
    out = Grouped(parts, ids)
    col = K.Collection("Standalone")
    if "Pistons" in ids:
        p, r = Standalone(s, col, ids["Pistons"], ids["ConnectingRods"])
        out[ids["Pistons"]] = [p]
        out[ids["ConnectingRods"]] = [r]
    if extraCrank:
        cid, pins = extraCrank
        s2 = dict(s)
        s2["PinAngles"] = pins
        cr = BK.TiltAll(s2, E.Crankshaft(s2, col, 0.0, True, "CrossplaneCrank"))
        cr[1].name = "CrossplaneGear"
        for o in cr:
            o.data.transform(Matrix.Scale(k, 4))
        out[cid] = cr
    names = Export(family, out, f"{OUT}/Engine_{family}.glb")
    return {"Family": family, "Names": names, "Cylinders": cylinders, "CrankExportAngle": exportAngle}


def V(t):
    return f"Vector3.new({t[0]:.4f}, {t[1]:.4f}, {t[2]:.4f})"


def SRGB(c):
    return tuple(round(255 * (12.92 * x if x <= 0.0031308 else 1.055 * x ** (1 / 2.4) - 0.055)) for x in c)


def WriteConfig(families, path):
    L = []
    L.append("--!strict")
    L.append("")
    L.append("-- GENERATED by art/blender/revforge_engine.py (export). Edit the Blender script, not this file.")
    L.append("-- Where each motorcycle engine's moving parts sit. Metres, Blender engine frame: +X along the crank")
    L.append("-- (bike's right), +Y forward, +Z up, origin on the crank axis. Crank angle 0 = cylinder 1 at top dead")
    L.append("-- centre. Pistons pivot on the wrist pin and rods on the big end, cylinder axis +Z, crank axis +X.")
    L.append("")
    L.append("local EngineModelConfig = {}")
    L.append("")
    L.append("-- Pin angles are not repeated here: they come from the crankshaft in ComponentConfig.")
    L.append("EngineModelConfig.Families = table.freeze({")
    for f in families:
        L.append(f"    {f['Family']} = table.freeze({{")
        L.append(f"        CrankExportAngle = {f['CrankExportAngle']:.4f}, -- deg, where crank pin 1 points in the exported mesh")
        L.append("        Cylinders = table.freeze({")
        for c in f["Cylinders"]:
            L.append(f"            table.freeze({{ X = {c['X']:.4f}, Axis = {V(c['Axis'])} }}),")
        L.append("        }),")
        L.append("    }),")
    L.append("})")
    L.append("")
    L.append("-- Which family each catalogue part belongs to, and its mesh pieces (<Piece>_<Material>)")
    L.append("EngineModelConfig.Parts = table.freeze({")
    for f in families:
        for pid, names in f["Names"].items():
            pieces = ", ".join(f'"{n}"' for n in names)
            L.append(f"    {pid} = table.freeze({{ Family = \"{f['Family']}\", Pieces = table.freeze({{ {pieces} }}) }}),")
    L.append("})")
    L.append("")
    L.append("-- Material colours (sRGB) for the Studio import, which brings meshes in grey")
    L.append("EngineModelConfig.Colors = table.freeze({")
    used = sorted({n.rsplit("_", 1)[-1] if "_" in n else None for f in families for ns in f["Names"].values() for n in ns} - {None})
    for name in sorted(K.PALETTE):
        r, g, b = SRGB(K.PALETTE[name][0])
        metal = K.PALETTE[name][1] >= 0.5
        L.append(f"    {name} = table.freeze({{ Color = Color3.fromRGB({r}, {g}, {b}), Metal = {'true' if metal else 'false'} }}),")
    L.append("})")
    L.append("")
    L.append("return EngineModelConfig")
    open(path, "w").write("\n".join(L) + "\n")


if __name__ == "__main__":
    # Reset() wipes the scene between families: never run this inside an open Blender session
    if not bpy.app.background:
        raise RuntimeError("Run headless: blender -b -P art/blender/revforge_engine.py")
    only = os.environ.get("FAMILY")
    fams = [Family(*f) for f in FAMILIES if not only or f[0] == only]
    WriteConfig(fams, os.environ.get("CONFIG", CONFIG))
