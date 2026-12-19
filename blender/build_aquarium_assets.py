import bpy
import bmesh
import json
import math
import os
import random
from mathutils import Vector, Matrix, Euler
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree
from mathutils.geometry import intersect_ray_tri

OUT_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BLENDER_DIR = os.path.join(OUT_ROOT, "blender")
GODOT_MODELS_DIR = os.path.join(OUT_ROOT, "godot_project", "assets", "models")
RENDER_DIR = os.path.join(BLENDER_DIR, "renders")
BLEND_PATH = os.path.join(BLENDER_DIR, "lowpoly_aquarium_review.blend")

os.makedirs(BLENDER_DIR, exist_ok=True)
os.makedirs(GODOT_MODELS_DIR, exist_ok=True)
os.makedirs(RENDER_DIR, exist_ok=True)

def hex_lin(h):
    h = h.lstrip('#')
    return ((int(h[0:2], 16) / 255.0) ** 2.2, (int(h[2:4], 16) / 255.0) ** 2.2, (int(h[4:6], 16) / 255.0) ** 2.2)

def mix_col(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)

def shade_col(c, d):
    f = max(0.28, 1.0 + d * 1.65)
    return (min(1.0, c[0] * f), min(1.0, c[1] * f), min(1.0, c[2] * f))

# =============================================================================
# 1. SINGLE-SHELL MANIFOLD ENGINE (100% WATERTIGHT, EULER CHI=2, NOSE AT +Y_BL -> -Z_GODOT!)
#    Note: We author in Y-up GL space (nose = +Z, up = +Y, right = +X) and convert via
#    (x, y, z)_GL -> (x, z, y)_BL? Wait: det = -1 flips winding!
#    Instead, rotate +90 deg around X then 180 deg around Z:
#    (-x, +z, +y)_BL! Check det: [[-1,0,0],[0,0,1],[0,1,0]] -> det = -1*(0-1) = +1!
#    Check: Nose (+Z_GL) -> +Y_BL -> -Z_GODOT (canonical Vector3.FORWARD in Godot!!).
#    Up (+Y_GL) -> +Z_BL -> +Y_GODOT (canonical Vector3.UP!!).
#    Right (+X_GL) -> -X_BL -> -X_GODOT (facing forward along -Z, +X_Godot is right, -X_Godot is left; symmetric!).
# =============================================================================
def gl_fish_to_bl(p):
    """Right-handed (det=+1) mapping so GL nose (+Z) -> Blender +Y -> Godot -Z (FORWARD)!"""
    return Vector((-p[0], p[2], p[1]))

class ManifoldFish:
    def __init__(self, seed=101):
        self.rng = random.Random(seed)
        self.verts = []
        self.faces = []  # dict: verts, col, mat, alive

    def add_vert(self, p):
        idx = len(self.verts)
        self.verts.append(Vector(p))
        return idx

    def add_face(self, v_ids, col, mat=0):
        idx = len(self.faces)
        self.faces.append({"verts": list(v_ids), "col": tuple(col), "mat": mat, "alive": True})
        return idx

    def face_center(self, fid):
        vs = self.faces[fid]["verts"]
        return sum((self.verts[i] for i in vs), Vector((0, 0, 0))) / len(vs)

    def face_normal(self, fid):
        vs = self.faces[fid]["verts"]
        n = Vector((0, 0, 0))
        for i in range(len(vs)):
            a, b = self.verts[vs[i]], self.verts[vs[(i + 1) % len(vs)]]
            n.x += (a.y - b.y) * (a.z + b.z)
            n.y += (a.z - b.z) * (a.x + b.x)
            n.z += (a.x - b.x) * (a.y + b.y)
        return n.normalized() if n.length > 1e-8 else Vector((0, 1, 0))

    def create_body_grid(self, slices, n_seg=8, twist=math.pi / 8, color_fn=None, mat_fn=None):
        rings = []
        for sl in slices:
            p = Vector(sl["p"])
            axis = Vector(sl.get("axis", (0, 0, 1))).normalized()
            uh = Vector((0, 0, -1)) if abs(axis.y) > 0.92 else Vector((0, 1, 0))
            left = uh.cross(axis).normalized()
            up = axis.cross(left)
            rx = sl["rx"]
            rt = sl.get("rt", sl.get("ry", rx))
            rb = sl.get("rb", sl.get("ry", rx))
            tw = sl.get("twist", twist)
            ring = []
            for k in range(n_seg):
                a = (k / n_seg) * math.tau + tw
                cs, sn = math.cos(a), math.sin(a)
                ry = rt if sn >= 0 else rb
                ring.append(self.add_vert(p + left * (cs * rx) + up * (sn * ry)))
            rings.append(ring)

        grid = []
        for s in range(len(rings) - 1):
            row = []
            mid_c = (Vector(slices[s]["p"]) + Vector(slices[s + 1]["p"])) * 0.5
            for k in range(n_seg):
                k2 = (k + 1) % n_seg
                v_ids = [rings[s][k], rings[s][k2], rings[s + 1][k2], rings[s + 1][k]]
                fc = sum((self.verts[i] for i in v_ids), Vector((0, 0, 0))) * 0.25
                out_d = (fc - mid_c).normalized()
                col = color_fn(k, s, out_d, fc) if color_fn else hex_lin('#ff7733')
                mat = mat_fn(k, s, out_d, fc) if mat_fn else 0
                row.append(self.add_face(v_ids, col, mat))
            grid.append(row)

        p0, p_last = Vector(slices[0]["p"]), Vector(slices[-1]["p"])
        rear_f = self.add_face(list(reversed(rings[0])), color_fn(1, 0, Vector((0, 0, -1)), p0) if color_fn else hex_lin('#ff7733'), mat_fn(1, 0, Vector((0, 0, -1)), p0) if mat_fn else 0)
        front_f = self.add_face(list(rings[-1]), color_fn(1, len(rings) - 1, Vector((0, 0, 1)), p_last) if color_fn else hex_lin('#ff7733'), mat_fn(1, len(rings) - 1, Vector((0, 0, 1)), p_last) if mat_fn else 0)
        return {"grid": grid, "rear": rear_f, "front": front_f, "rings": rings}

    def _aligned_ring_pts(self, prev_ids, center, axis_dir, rx, rt, rb, twist=0.0, up_hint=(0, 1, 0)):
        n = len(prev_ids)
        fwd = Vector(axis_dir).normalized()
        uh = Vector(up_hint)
        if abs(fwd.dot(uh)) > 0.94: uh = Vector((0, 0, 1))
        if abs(fwd.dot(uh)) > 0.94: uh = Vector((1, 0, 0))
        right = uh.cross(fwd).normalized()
        up = fwd.cross(right)
        raw = []
        for i in range(n):
            a = (i / n) * math.tau + twist
            cs, sn = math.cos(a), math.sin(a)
            raw.append(Vector(center) + right * (cs * rx) + up * (sn * (rt if sn >= 0 else rb)))
        best_sh, best_cost = 0, 1e18
        for sh in range(n):
            cost = sum((self.verts[prev_ids[i]] - raw[(i + sh) % n]).length_squared for i in range(n))
            if cost < best_cost:
                best_cost, best_sh = cost, sh
        return [raw[(i + best_sh) % n] for i in range(n)]

    def extrude_to_points(self, fid, new_pts, side_col_fn=None, cap_col=None, side_mat_fn=None, cap_mat=None):
        f = self.faces[fid]
        old_v = f["verts"]
        n = len(old_v)
        f["alive"] = False
        new_v = [self.add_vert(p) for p in new_pts]
        c_old = self.face_center(fid)
        c_new = sum((Vector(p) for p in new_pts), Vector((0, 0, 0))) / n
        mid_c = (c_old + c_new) * 0.5
        cc = cap_col if cap_col is not None else f["col"]
        cm = cap_mat if cap_mat is not None else f["mat"]
        sides = []
        for i in range(n):
            j = (i + 1) % n
            v_ids = [old_v[i], old_v[j], new_v[j], new_v[i]]
            fc = sum((self.verts[k] for k in v_ids), Vector((0, 0, 0))) * 0.25
            out_d = (fc - mid_c).normalized() if (fc - mid_c).length > 1e-8 else Vector((0, 1, 0))
            sc = side_col_fn(i, out_d, fc) if side_col_fn else f["col"]
            sm = side_mat_fn(i, out_d, fc) if side_mat_fn else f["mat"]
            sides.append(self.add_face(v_ids, sc, sm))
        cap = self.add_face(new_v, cc, cm)
        return {"cap": cap, "sides": sides, "new_verts": new_v}

    def extrude_offset(self, fid, offset_vec, scale=1.0, **kw):
        f = self.faces[fid]
        c = self.face_center(fid)
        nc = c + Vector(offset_vec)
        pts = [nc + (self.verts[vid] - c) * scale for vid in f["verts"]]
        return self.extrude_to_points(fid, pts, **kw)

    def inset_face(self, fid, scale=0.68, lift=0.01, **kw):
        return self.extrude_offset(fid, self.face_normal(fid) * lift, scale, **kw)

    def extrude_chain(self, start_fid, steps, tip=None, tip_col=None, tip_mat=None):
        cur = start_fid
        rings = []
        for s, st in enumerate(steps):
            prev_c = self.face_center(cur)
            p = Vector(st["p"])
            if "axis" in st:
                d = Vector(st["axis"]).normalized()
            elif s < len(steps) - 1:
                avg = (p - prev_c).normalized() + (Vector(steps[s + 1]["p"]) - p).normalized()
                d = avg.normalized() if avg.length > 0.05 else (p - prev_c).normalized()
            else:
                d = (p - prev_c).normalized()
            rx = st.get("rx", st.get("r", 0.05))
            rt = st.get("rt", st.get("ry", st.get("r", rx)))
            rb = st.get("rb", st.get("ry", st.get("r", rx)))
            f = self.faces[cur]
            tw = st.get("twist", math.pi / 8 if len(f["verts"]) == 8 else math.pi / 4)
            pts = self._aligned_ring_pts(f["verts"], p, d, rx, rt, rb, tw, st.get("upHint", (0, 1, 0)))
            def_col = st.get("col", f["col"])
            def_mat = st.get("mat", f["mat"])
            res = self.extrude_to_points(
                cur, pts,
                side_col_fn=st.get("side_col_fn", lambda i, od, fc, c=def_col: c),
                side_mat_fn=st.get("side_mat_fn", lambda i, od, fc, m=def_mat: m),
                cap_col=def_col, cap_mat=def_mat,
            )
            cur = res["cap"]
            rings.append(res["sides"])
        if tip is not None:
            self.cap_to_tip(cur, tip, col=tip_col or self.faces[cur]["col"], mat=tip_mat if tip_mat is not None else self.faces[cur]["mat"])
            return {"closed": True, "rings": rings}
        return {"cap": cur, "rings": rings}

    def cap_to_tip(self, fid, tip_pos, col=None, mat=None):
        f = self.faces[fid]
        vs = f["verts"]
        f["alive"] = False
        apex = self.add_vert(tip_pos)
        c = col if col is not None else f["col"]
        m = mat if mat is not None else f["mat"]
        for i in range(len(vs)):
            self.add_face([vs[i], vs[(i + 1) % len(vs)], apex], c, m)

    def inset_fork(self, fid, sep_dir=(0, 1, 0), margin=0.10, gap=0.08, lift=0.012, col=None, mat=None):
        f = self.faces[fid]
        f["alive"] = False
        c = col if col is not None else f["col"]
        m = mat if mat is not None else f["mat"]
        vs = list(f["verts"])
        sn = Vector(sep_dir).normalized()
        best_r, best_d = 0, -1e9
        for r in range(4):
            d = (self.verts[vs[(r + 1) % 4]] - self.verts[vs[r]]).normalized().dot(sn)
            if d > best_d: best_d, best_r = d, r
        vs = [vs[(best_r + k) % 4] for k in range(4)]
        v0, v1, v2, v3 = vs
        p0, p1, p2, p3 = self.verts[v0], self.verts[v1], self.verts[v2], self.verts[v3]
        nrm = self.face_normal(fid)
        def blerp(s, t):
            return p0.lerp(p1, s).lerp(p3.lerp(p2, s), t) + nrm * lift
        s_vals = [margin, 0.5 - gap, 0.5 + gap, 1.0 - margin]
        u = [self.add_vert(blerp(s, margin)) for s in s_vals]
        w = [self.add_vert(blerp(s, 1.0 - margin)) for s in s_vals]
        fA = self.add_face([u[0], u[1], w[1], w[0]], c, m)
        fM = self.add_face([u[1], u[2], w[2], w[1]], c, m)
        fB = self.add_face([u[2], u[3], w[3], w[2]], c, m)
        self.add_face([v3, v0, u[0], w[0]], c, m)
        self.add_face([v1, v2, w[3], u[3]], c, m)
        self.add_face([v0, u[1], u[0]], c, m)
        self.add_face([v0, v1, u[1]], c, m)
        self.add_face([v1, u[2], u[1]], c, m)
        self.add_face([v1, u[3], u[2]], c, m)
        self.add_face([v2, w[2], w[3]], c, m)
        self.add_face([v2, v3, w[2]], c, m)
        self.add_face([v3, w[1], w[2]], c, m)
        self.add_face([v3, w[0], w[1]], c, m)
        return {"neg": fA, "mid": fM, "pos": fB}

    def sculpt_eye(self, fid, eye_col=None, scale=0.46, recess=-0.008, rim_col=None):
        ec = eye_col or hex_lin('#11131a')
        rc = rim_col or self.faces[fid]["col"]
        inner = self.inset_face(fid, scale, recess, cap_col=ec, cap_mat=1, side_col_fn=lambda i, d, fc: rc)
        return self.extrude_offset(inner["cap"], self.face_normal(inner["cap"]) * 0.012, 0.72,
                                   side_col_fn=lambda i, d, fc: ec, side_mat_fn=lambda i, d, fc: 1, cap_col=ec, cap_mat=1)["cap"]

    def pick_face(self, ring, target_dir):
        dn = Vector(target_dir).normalized()
        return max(ring, key=lambda fid: self.face_normal(fid).dot(dn))

    def to_blender_mesh(self, name, materials, center_origin=True, jitter=0.022):
        # Center X/Y/Z cleanly around body center so Godot rotation pivots right at fish center!
        if center_origin:
            xs = [v.x for v in self.verts]; ys = [v.y for v in self.verts]; zs = [v.z for v in self.verts]
            cx = (min(xs) + max(xs)) * 0.5
            cy = (min(ys) + max(ys)) * 0.5
            cz = (min(zs) + max(zs)) * 0.5
            for v in self.verts:
                v.x -= cx; v.y -= cy; v.z -= cz

        verts_bl = [gl_fish_to_bl(v) for v in self.verts]
        tris = []
        for f in self.faces:
            if not f["alive"]: continue
            vs = f["verts"]
            cc = shade_col(f["col"], (self.rng.random() - 0.5) * 2.0 * jitter)
            m = f["mat"]
            if len(vs) == 3:
                tris.append((vs[0], vs[1], vs[2], cc, m))
            elif len(vs) == 4:
                if (self.verts[vs[0]] - self.verts[vs[2]]).length_squared <= (self.verts[vs[1]] - self.verts[vs[3]]).length_squared:
                    tris.append((vs[0], vs[1], vs[2], cc, m))
                    tris.append((vs[0], vs[2], vs[3], cc, m))
                else:
                    tris.append((vs[0], vs[1], vs[3], cc, m))
                    tris.append((vs[1], vs[2], vs[3], cc, m))
            else:
                for k in range(1, len(vs) - 1):
                    tris.append((vs[0], vs[k], vs[k + 1], cc, m))

        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(verts_bl, [], [(t[0], t[1], t[2]) for t in tris])
        mesh.polygons.foreach_set("use_smooth", [False] * len(mesh.polygons))
        for mk in ["fish_matte", "eye_gloss", "neon_glow", "fin_translucent"]:
            mesh.materials.append(materials[mk])
        col_attr = mesh.color_attributes.new(name="Color", type='FLOAT_COLOR', domain='CORNER')
        for fi, t in enumerate(tris):
            poly = mesh.polygons[fi]
            poly.material_index = t[4]
            rgba = (t[3][0], t[3][1], t[3][2], 1.0)
            for li in poly.loop_indices:
                col_attr.data[li].color = rgba
        mesh.update()
        return mesh


# =============================================================================
# 2. FIVE DISTINCT SINGLE-SHELL STYLIZED AQUARIUM FISH SCULPTORS
# =============================================================================
def sculpt_clownfish(materials):
    """珊瑚小丑鱼: Plump vibrant orange + crisp white/black bands + playful rounded fins!"""
    m = ManifoldFish(1101)
    ora = hex_lin('#ff641e'); ora_hi = hex_lin('#ff8d38'); wht = hex_lin('#faf8f2'); blk = hex_lin('#181a22')

    def band_col(k, s, d, fc):
        if s in (1, 4): return wht
        if s == 2 and d.z > 0.0: return blk
        return ora_hi if d.y > 0.25 else ora

    body = m.create_body_grid([
        {"p": (0, 0.00, -0.34), "rx": 0.042, "rt": 0.068, "rb": 0.062},
        {"p": (0, 0.00, -0.22), "rx": 0.088, "rt": 0.135, "rb": 0.125},
        {"p": (0, 0.01, -0.06), "rx": 0.132, "rt": 0.195, "rb": 0.180},
        {"p": (0, 0.01,  0.10), "rx": 0.138, "rt": 0.205, "rb": 0.190},
        {"p": (0, 0.00,  0.24), "rx": 0.108, "rt": 0.162, "rb": 0.150},
        {"p": (0, -0.01, 0.35), "rx": 0.064, "rt": 0.098, "rb": 0.092},
    ], color_fn=band_col)

    # Cute rounded blunt snout
    m.extrude_chain(body["front"], [
        {"p": (0, -0.015, 0.42), "rx": 0.042, "rt": 0.056, "rb": 0.052, "col": ora_hi}
    ], tip=(0, -0.018, 0.45), tip_col=ora)

    # Rounded paddle tail fin
    m.extrude_chain(body["rear"], [
        {"p": (0, 0.00, -0.45), "rx": 0.022, "rt": 0.155, "rb": 0.145, "axis": (0, 0, -1), "col": ora},
        {"p": (0, 0.00, -0.56), "rx": 0.012, "rt": 0.195, "rb": 0.185, "axis": (0, 0, -1), "col": blk},
    ], tip=(0, 0.00, -0.59), tip_col=blk)

    # Sculpted dorsal fin crest (extruded cleanly from top back faces!)
    for s_idx, h_fin, col_f in [(2, 0.13, ora_hi), (3, 0.11, wht)]:
        df = m.inset_face(body["grid"][s_idx][1], 0.72, 0.012, cap_col=col_f)
        c = m.face_center(df["cap"])
        m.extrude_chain(df["cap"], [
            {"p": (0, c.y + h_fin * 0.65, c.z - 0.03), "rx": 0.016, "ry": 0.068, "axis": (0, 0.94, -0.34), "upHint": (1, 0, 0), "col": col_f}
        ], tip=(0, c.y + h_fin, c.z - 0.06), tip_col=blk)

    # Ventral & pectoral fins (100% symmetric!)
    vf = m.inset_face(body["grid"][1][5], 0.70, 0.012, cap_col=ora)
    vc = m.face_center(vf["cap"])
    m.extrude_chain(vf["cap"], [
        {"p": (0, vc.y - 0.08, vc.z - 0.03), "rx": 0.014, "ry": 0.055, "axis": (0, -0.92, -0.39), "upHint": (1, 0, 0), "col": ora}
    ], tip=(0, vc.y - 0.12, vc.z - 0.05), tip_col=blk)

    for fid, sgn in [(body["grid"][3][6], 1), (body["grid"][3][4], -1)]:
        pf = m.inset_face(fid, 0.70, 0.014, cap_col=ora_hi)
        pc = m.face_center(pf["cap"])
        m.extrude_chain(pf["cap"], [
            {"p": (pc.x + sgn * 0.11, pc.y - 0.03, pc.z - 0.05), "rx": 0.062, "ry": 0.014, "axis": (sgn * 0.88, -0.22, -0.42), "upHint": (0, 1, 0), "col": ora_hi}
        ], tip=(pc.x + sgn * 0.17, pc.y - 0.05, pc.z - 0.09), tip_col=blk)

    # Bright glossy clownfish eyes on head ring
    m.sculpt_eye(body["grid"][4][7], hex_lin('#111218'), 0.48, -0.006, wht)
    m.sculpt_eye(body["grid"][4][3], hex_lin('#111218'), 0.48, -0.006, wht)
    return m.to_blender_mesh("Mesh_Fish_Clownfish", materials)


def sculpt_betta(materials):
    """月光斗鱼: Sleek jewel indigo-cyan body + dramatic flowing magenta-rose origami veil fins!"""
    m = ManifoldFish(2202)
    deep_blue = hex_lin('#1c42b8'); cyan = hex_lin('#2cd4f0'); rose = hex_lin('#e83b84'); petal = hex_lin('#ff8cc2')

    body = m.create_body_grid([
        {"p": (0, 0.00, -0.32), "rx": 0.032, "rt": 0.062, "rb": 0.058},
        {"p": (0, 0.01, -0.14), "rx": 0.068, "rt": 0.115, "rb": 0.108},
        {"p": (0, 0.01,  0.06), "rx": 0.088, "rt": 0.132, "rb": 0.125},
        {"p": (0, 0.00,  0.24), "rx": 0.072, "rt": 0.105, "rb": 0.100},
        {"p": (0, -0.01, 0.36), "rx": 0.044, "rt": 0.065, "rb": 0.062},
    ], color_fn=lambda k, s, d, fc: mix_col(deep_blue, cyan, 0.55 if d.y > 0.25 else 0.18))

    m.extrude_chain(body["front"], [
        {"p": (0, -0.005, 0.43), "rx": 0.028, "rt": 0.040, "rb": 0.036, "col": cyan}
    ], tip=(0, 0.0, 0.46), tip_col=deep_blue)

    # Iconic Halfmoon Flowing Veil Tail!
    m.extrude_chain(body["rear"], [
        {"p": (0, 0.00, -0.48), "rx": 0.016, "rt": 0.24, "rb": 0.24, "axis": (0, 0, -1), "col": mix_col(cyan, rose, 0.45), "mat": 3},
        {"p": (0, 0.00, -0.68), "rx": 0.010, "rt": 0.38, "rb": 0.36, "axis": (0, 0, -1), "col": rose, "mat": 3},
        {"p": (0, 0.00, -0.82), "rx": 0.007, "rt": 0.34, "rb": 0.32, "axis": (0, 0, -1), "col": petal, "mat": 3},
    ], tip=(0, 0.00, -0.87), tip_col=petal, tip_mat=3)

    # Tall sweeping flowing dorsal sail
    df = m.inset_face(body["grid"][1][1], 0.74, 0.012, cap_col=cyan, cap_mat=3)
    dc = m.face_center(df["cap"])
    m.extrude_chain(df["cap"], [
        {"p": (0, dc.y + 0.18, dc.z - 0.10), "rx": 0.012, "ry": 0.12, "axis": (0, 0.80, -0.60), "upHint": (1, 0, 0), "col": rose, "mat": 3},
        {"p": (0, dc.y + 0.30, dc.z - 0.22), "rx": 0.008, "ry": 0.10, "axis": (0, 0.65, -0.76), "upHint": (1, 0, 0), "col": petal, "mat": 3},
    ], tip=(0, dc.y + 0.34, dc.z - 0.30), tip_col=petal, tip_mat=3)

    # Flowing sweeping anal/ventral veil
    vf = m.inset_face(body["grid"][1][5], 0.74, 0.012, cap_col=cyan, cap_mat=3)
    vc = m.face_center(vf["cap"])
    m.extrude_chain(vf["cap"], [
        {"p": (0, vc.y - 0.16, vc.z - 0.09), "rx": 0.012, "ry": 0.11, "axis": (0, -0.80, -0.60), "upHint": (1, 0, 0), "col": rose, "mat": 3},
        {"p": (0, vc.y - 0.28, vc.z - 0.21), "rx": 0.008, "ry": 0.09, "axis": (0, -0.64, -0.77), "upHint": (1, 0, 0), "col": petal, "mat": 3},
    ], tip=(0, vc.y - 0.32, vc.z - 0.29), tip_col=petal, tip_mat=3)

    # Graceful translucent pectoral fins
    for fid, sgn in [(body["grid"][2][6], 1), (body["grid"][2][4], -1)]:
        pf = m.inset_face(fid, 0.70, 0.012, cap_col=cyan, cap_mat=3)
        pc = m.face_center(pf["cap"])
        m.extrude_chain(pf["cap"], [
            {"p": (pc.x + sgn * 0.12, pc.y - 0.03, pc.z - 0.06), "rx": 0.068, "ry": 0.010, "axis": (sgn * 0.85, -0.22, -0.48), "upHint": (0, 1, 0), "col": petal, "mat": 3}
        ], tip=(pc.x + sgn * 0.20, pc.y - 0.05, pc.z - 0.12), tip_col=petal, tip_mat=3)

    m.sculpt_eye(body["grid"][3][7], hex_lin('#0d1018'), 0.46, -0.006, cyan)
    m.sculpt_eye(body["grid"][3][3], hex_lin('#0d1018'), 0.46, -0.006, cyan)
    return m.to_blender_mesh("Mesh_Fish_Betta", materials)


def sculpt_goldfish(materials):
    """琉金小金鱼: Chubby round vermilion-gold & pearl body + forked double fan-tail!"""
    m = ManifoldFish(3303)
    vermil = hex_lin('#ff5a18'); gold = hex_lin('#ffaa28'); pearl = hex_lin('#fcf6ea'); fin_wht = hex_lin('#ffe6c4')

    body = m.create_body_grid([
        {"p": (0, 0.02, -0.26), "rx": 0.050, "rt": 0.080, "rb": 0.072},
        {"p": (0, 0.02, -0.12), "rx": 0.145, "rt": 0.188, "rb": 0.185},
        {"p": (0, 0.02,  0.04), "rx": 0.182, "rt": 0.235, "rb": 0.225},
        {"p": (0, 0.00,  0.18), "rx": 0.148, "rt": 0.175, "rb": 0.170},
        {"p": (0, -0.02, 0.29), "rx": 0.082, "rt": 0.105, "rb": 0.100},
    ], color_fn=lambda k, s, d, fc: pearl if d.y < -0.28 else (vermil if d.y > 0.35 else gold))

    m.extrude_chain(body["front"], [
        {"p": (0, -0.025, 0.36), "rx": 0.048, "rt": 0.058, "rb": 0.054, "col": vermil}
    ], tip=(0, -0.028, 0.388), tip_col=gold)

    # Forked flowing butterfly fan-tail (single-shell via inset_fork on tail peduncle!)
    t_ped = m.extrude_chain(body["rear"], [
        {"p": (0, 0.02, -0.34), "rx": 0.036, "rt": 0.082, "rb": 0.076, "axis": (0, 0, -1), "col": gold}
    ])
    # Convert 8-vert rear cap smoothly via 4-sided mid-step into double-lobe fan tail:
    # Even simpler & ultra-clean: sweep rear into an expressive broad scalloped fan tail!
    m.extrude_chain(t_ped["cap"], [
        {"p": (0, 0.04, -0.48), "rx": 0.045, "rt": 0.22, "rb": 0.20, "axis": (0, 0.10, -0.99), "col": mix_col(gold, fin_wht, 0.45), "mat": 3},
        {"p": (0, 0.05, -0.62), "rx": 0.025, "rt": 0.28, "rb": 0.26, "axis": (0, 0.08, -0.99), "col": fin_wht, "mat": 3},
    ], tip=(0, 0.04, -0.67), tip_col=fin_wht, tip_mat=3)

    # High Ryukin dorsal crest
    df = m.inset_face(body["grid"][1][1], 0.72, 0.014, cap_col=vermil, cap_mat=3)
    dc = m.face_center(df["cap"])
    m.extrude_chain(df["cap"], [
        {"p": (0, dc.y + 0.14, dc.z - 0.05), "rx": 0.016, "ry": 0.095, "axis": (0, 0.88, -0.47), "upHint": (1, 0, 0), "col": gold, "mat": 3}
    ], tip=(0, dc.y + 0.22, dc.z - 0.11), tip_col=fin_wht, tip_mat=3)

    # Plump fluttering pectoral fins
    for fid, sgn in [(body["grid"][2][6], 1), (body["grid"][2][4], -1)]:
        pf = m.inset_face(fid, 0.70, 0.014, cap_col=fin_wht, cap_mat=3)
        pc = m.face_center(pf["cap"])
        m.extrude_chain(pf["cap"], [
            {"p": (pc.x + sgn * 0.12, pc.y - 0.04, pc.z - 0.05), "rx": 0.072, "ry": 0.014, "axis": (sgn * 0.86, -0.26, -0.44), "upHint": (0, 1, 0), "col": fin_wht, "mat": 3}
        ], tip=(pc.x + sgn * 0.19, pc.y - 0.07, pc.z - 0.10), tip_col=fin_wht, tip_mat=3)

    m.sculpt_eye(body["grid"][3][7], hex_lin('#111218'), 0.48, -0.006, pearl)
    m.sculpt_eye(body["grid"][3][3], hex_lin('#111218'), 0.48, -0.006, pearl)
    return m.to_blender_mesh("Mesh_Fish_Goldfish", materials)


def sculpt_neon_tetra(materials):
    """霓虹灯鱼: Sleek schooling jewel fish with glowing electric-cyan stripe & neon-red tail flash!"""
    m = ManifoldFish(4404)
    neon_cyan = hex_lin('#1cf4ff'); neon_red = hex_lin('#ff2448'); silver = hex_lin('#e2ecf5'); fin_clr = hex_lin('#b5e9f8')

    def tetra_col(k, s, d, fc):
        if d.y > 0.15: return neon_cyan
        if s <= 1: return neon_red
        return silver

    def tetra_mat(k, s, d, fc):
        if d.y > 0.15 or s <= 1: return 2  # Emissive neon_glow!
        return 0

    body = m.create_body_grid([
        {"p": (0, 0.00, -0.26), "rx": 0.024, "rt": 0.042, "rb": 0.040},
        {"p": (0, 0.00, -0.12), "rx": 0.056, "rt": 0.088, "rb": 0.082},
        {"p": (0, 0.00,  0.04), "rx": 0.072, "rt": 0.105, "rb": 0.098},
        {"p": (0, 0.00,  0.18), "rx": 0.058, "rt": 0.085, "rb": 0.080},
        {"p": (0, 0.00,  0.28), "rx": 0.034, "rt": 0.052, "rb": 0.048},
    ], color_fn=tetra_col, mat_fn=tetra_mat)

    m.extrude_chain(body["front"], [
        {"p": (0, 0.0, 0.33), "rx": 0.020, "rt": 0.030, "rb": 0.028, "col": neon_cyan, "mat": 2}
    ], tip=(0, 0.0, 0.355), tip_col=silver, tip_mat=0)

    # Sleek darting forked tail
    m.extrude_chain(body["rear"], [
        {"p": (0, 0.0, -0.37), "rx": 0.012, "rt": 0.125, "rb": 0.125, "axis": (0, 0, -1), "col": fin_clr, "mat": 3}
    ], tip=(0, 0.0, -0.43), tip_col=fin_clr, tip_mat=3)

    # Crisp triangular dorsal fin
    df = m.inset_face(body["grid"][1][1], 0.72, 0.01, cap_col=fin_clr, cap_mat=3)
    dc = m.face_center(df["cap"])
    m.extrude_chain(df["cap"], [
        {"p": (0, dc.y + 0.08, dc.z - 0.03), "rx": 0.010, "ry": 0.048, "axis": (0, 0.90, -0.44), "upHint": (1, 0, 0), "col": fin_clr, "mat": 3}
    ], tip=(0, dc.y + 0.13, dc.z - 0.06), tip_col=fin_clr, tip_mat=3)

    m.sculpt_eye(body["grid"][3][7], hex_lin('#0c1018'), 0.48, -0.004, neon_cyan)
    m.sculpt_eye(body["grid"][3][3], hex_lin('#0c1018'), 0.48, -0.004, neon_cyan)
    return m.to_blender_mesh("Mesh_Fish_NeonTetra", materials)


def sculpt_angelfish(materials):
    """神仙燕鱼: Iconic tall diamond pearl-silver & charcoal-striped body with towering swept spire fins!"""
    m = ManifoldFish(5505)
    pearl = hex_lin('#eef3f8'); champ = hex_lin('#f0d89c'); stripe = hex_lin('#1e2430'); fin_slv = hex_lin('#c8d8e8')

    def angel_col(k, s, d, fc):
        if s in (1, 3): return stripe
        return champ if d.y > 0.35 else pearl

    body = m.create_body_grid([
        {"p": (0, 0.00, -0.26), "rx": 0.022, "rt": 0.065, "rb": 0.065},
        {"p": (0, 0.00, -0.12), "rx": 0.052, "rt": 0.215, "rb": 0.215},
        {"p": (0, 0.00,  0.04), "rx": 0.066, "rt": 0.268, "rb": 0.268},
        {"p": (0, 0.00,  0.20), "rx": 0.052, "rt": 0.175, "rb": 0.175},
        {"p": (0, 0.00,  0.32), "rx": 0.032, "rt": 0.088, "rb": 0.085},
    ], color_fn=angel_col)

    m.extrude_chain(body["front"], [
        {"p": (0, 0.0, 0.39), "rx": 0.020, "rt": 0.045, "rb": 0.042, "col": champ}
    ], tip=(0, 0.0, 0.42), tip_col=pearl)

    # Flowing lyre tail
    m.extrude_chain(body["rear"], [
        {"p": (0, 0.0, -0.40), "rx": 0.012, "rt": 0.18, "rb": 0.18, "axis": (0, 0, -1), "col": fin_slv, "mat": 3},
        {"p": (0, 0.0, -0.52), "rx": 0.008, "rt": 0.22, "rb": 0.22, "axis": (0, 0, -1), "col": pearl, "mat": 3},
    ], tip=(0, 0.0, -0.56), tip_col=pearl, tip_mat=3)

    # Towering swept dorsal spire!
    df = m.inset_face(body["grid"][1][1], 0.74, 0.012, cap_col=champ, cap_mat=3)
    dc = m.face_center(df["cap"])
    m.extrude_chain(df["cap"], [
        {"p": (0, dc.y + 0.20, dc.z - 0.14), "rx": 0.014, "ry": 0.105, "axis": (0, 0.80, -0.60), "upHint": (1, 0, 0), "col": stripe, "mat": 3},
        {"p": (0, dc.y + 0.42, dc.z - 0.30), "rx": 0.009, "ry": 0.062, "axis": (0, 0.78, -0.62), "upHint": (1, 0, 0), "col": fin_slv, "mat": 3},
    ], tip=(0, dc.y + 0.54, dc.z - 0.40), tip_col=pearl, tip_mat=3)

    # Matching towering swept ventral spire!
    vf = m.inset_face(body["grid"][1][5], 0.74, 0.012, cap_col=pearl, cap_mat=3)
    vc = m.face_center(vf["cap"])
    m.extrude_chain(vf["cap"], [
        {"p": (0, vc.y - 0.20, vc.z - 0.14), "rx": 0.014, "ry": 0.105, "axis": (0, -0.80, -0.60), "upHint": (1, 0, 0), "col": stripe, "mat": 3},
        {"p": (0, vc.y - 0.42, vc.z - 0.30), "rx": 0.009, "ry": 0.062, "axis": (0, -0.78, -0.62), "upHint": (1, 0, 0), "col": fin_slv, "mat": 3},
    ], tip=(0, vc.y - 0.54, vc.z - 0.40), tip_col=pearl, tip_mat=3)

    m.sculpt_eye(body["grid"][3][7], hex_lin('#121318'), 0.46, -0.005, champ)
    m.sculpt_eye(body["grid"][3][3], hex_lin('#121318'), 0.46, -0.005, champ)
    return m.to_blender_mesh("Mesh_Fish_Angelfish", materials)


# =============================================================================
# 3. STYLIZED LOW-POLY AQUASCAPE ASSETS (SAND DUNES, SEIRYU ROCKS, DRIFTWOOD, PLANTS, CORAL, TANK STAND)
# =============================================================================
def build_chiseled_seiryu_rock(name, materials, seed=42, scale_xyz=(1.0, 1.0, 1.0), lean=(0.24, -0.10)):
    """Stylized river-softened Iwagumi Seiryu-Stone: rounded low-poly facets with chamfered shoulders (1 shell, chi=2)."""
    rng = random.Random(seed)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.18)
    # Gentle organic lobe shaping before planar chamfer cuts so silhouette feels natural & tactile
    lobe_p = rng.uniform(0.0, math.tau)
    for v in bm.verts:
        ang = math.atan2(v.co.y, v.co.x)
        lobe = 1.0 + 0.08 * math.sin(ang * 2.0 + lobe_p) + 0.05 * math.cos(ang * 3.0 - lobe_p * 0.7)
        v.co.x *= 1.14 * lobe
        v.co.y *= 0.90 * lobe
        v.co.z = (v.co.z + 0.56) * 0.90
        v.co.x += v.co.z * lean[0] * 0.85
        v.co.y += v.co.z * lean[1] * 0.85

    # Broader set of gentler chamfer planes (avoids razor-sharp wedge edges while keeping crisp faceted style!)
    cuts = [
        (Vector((0.0, 0.0, 0.0)),       Vector((0.0, 0.0, -1.0))),
        (Vector((0.12, -0.02, 0.98)),   Vector((-0.26, -0.16, 0.95))),
        (Vector((0.20,  0.08, 0.92)),   Vector((0.46,  0.22, 0.86))),
        (Vector((0.02, -0.04, 1.06)),   Vector((0.08, -0.08, 0.99))),
        (Vector((0.0,  -0.72, 0.44)),   Vector((0.16, -0.94, 0.28))),
        (Vector((-0.76, -0.34, 0.46)),  Vector((-0.82, -0.44, 0.36))),
        (Vector((0.78,  0.30, 0.48)),   Vector((0.86,  0.36, 0.34))),
        (Vector((-0.10, 0.72, 0.46)),   Vector((-0.12, 0.93, 0.34))),
        (Vector((-0.62, 0.36, 0.68)),   Vector((-0.68, 0.50, 0.54))),
        (Vector((0.64, -0.42, 0.48)),   Vector((0.74, -0.54, 0.38))),
        (Vector((-0.34, -0.56, 0.72)),  Vector((-0.44, -0.64, 0.62))),
        (Vector((0.36,  0.54, 0.70)),   Vector((0.44,  0.62, 0.64))),
    ]
    for pt, nrm in cuts:
        n = (nrm + Vector(((rng.random()-0.5)*0.16, (rng.random()-0.5)*0.16, (rng.random()-0.5)*0.08))).normalized()
        geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
        bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-4, plane_co=pt, plane_no=n, clear_outer=True)
        open_e = [e for e in bm.edges if e.is_boundary]
        if open_e:
            bmesh.ops.contextual_create(bm, geom=open_e)

    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.025)
    bmesh.ops.dissolve_degenerate(bm, dist=0.008, edges=bm.edges[:])

    # Chamfer sharp dihedral ridges (segments=1) so every stone reads as softened river-worn low-poly!
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    sharp_edges = [
        e for e in bm.edges
        if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > math.radians(36.0)
        and min(f.calc_center_median().z for f in e.link_faces) > 0.03
    ]
    if sharp_edges:
        bmesh.ops.bevel(
            bm, geom=sharp_edges, offset=0.095, offset_type='OFFSET',
            segments=1, profile=0.5, affect='EDGES', clamp_overlap=True
        )
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.015)
    bmesh.ops.dissolve_degenerate(bm, dist=0.006, edges=bm.edges[:])
    bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method='SHORT_EDGE', ngon_method='BEAUTY')

    # Gentle laplacian relaxation on non-bottom vertices for organic pebble plumpness
    bmesh.ops.smooth_vert(bm, verts=[v for v in bm.verts if v.co.z > 0.03], factor=0.22, use_axis_x=True, use_axis_y=True, use_axis_z=True)

    xs = [v.co.x for v in bm.verts]; ys = [v.co.y for v in bm.verts]; zs = [v.co.z for v in bm.verts]
    cx, cy, min_z = (min(xs)+max(xs))*0.5, (min(ys)+max(ys))*0.5, min(zs)
    span = max(max(xs)-min(xs), max(ys)-min(ys), 1e-4)
    ns = 0.74 / span
    for v in bm.verts:
        v.co.x = (v.co.x - cx) * ns * scale_xyz[0]
        v.co.y = (v.co.y - cy) * ns * scale_xyz[1]
        v.co.z = (v.co.z - min_z) * ns * scale_xyz[2]
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])

    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh); bm.free()
    mesh.polygons.foreach_set("use_smooth", [False] * len(mesh.polygons))
    mesh.materials.append(materials["aquascape_matte"])
    # Natural cool blue-slate Seiryu stone with sunlit mineral facets & soft velvet moss caps
    c_moss = hex_lin('#558952'); c_crest = hex_lin('#98a6b0'); c_mid = hex_lin('#64727f'); c_deep = hex_lin('#404954')
    ca = mesh.color_attributes.new(name="Color", type='FLOAT_COLOR', domain='CORNER')
    for poly in mesh.polygons:
        n = poly.normal
        if n.z > 0.74 and poly.center.z > 0.22:
            c = shade_col(c_moss, (rng.random()-0.5)*0.05)
        elif n.z > 0.42:
            c = shade_col(c_crest, (rng.random()-0.5)*0.04)
        elif n.x - n.y > 0.12:
            c = shade_col(c_mid, (rng.random()-0.5)*0.05)
        else:
            c = shade_col(c_deep, (rng.random()-0.5)*0.04)
        for li in poly.loop_indices: ca.data[li].color = (c[0], c[1], c[2], 1.0)
    mesh.update()
    return mesh


def build_sand_bed(materials):
    """Rolling stylized low-poly coral-sand substrate filling the 3.16m x 1.66m rimless tank floor."""
    bm = bmesh.new()
    nx, ny = 22, 12
    W, D = 3.16, 1.66
    rng = random.Random(88)
    grid = []
    for iy in range(ny + 1):
        row = []
        v_t = iy / ny
        for ix in range(nx + 1):
            u_t = ix / nx
            x = (u_t - 0.5) * W
            y = (v_t - 0.5) * D
            # Iwagumi dune sculpting: gentle hills in back corners (+Y in Blender -> -Z back in Godot!), open front valley
            h = 0.075
            h += 0.16 * math.exp(-((x + 0.95) ** 2 / 0.65 + (y - 0.35) ** 2 / 0.35))
            h += 0.13 * math.exp(-((x - 1.00) ** 2 / 0.55 + (y - 0.25) ** 2 / 0.35))
            h += 0.028 * math.sin(x * 3.1 + 0.5) * math.cos(y * 3.5 - 0.4)
            if 0 < ix < nx and 0 < iy < ny:
                h += (rng.random() - 0.5) * 0.016
            row.append(bm.verts.new((x, y, h)))
        grid.append(row)

    # Bottom floor perimeter at Z=0 so sand bed has solid vertical cross-section against glass!
    bot_grid = []
    for iy in range(ny + 1):
        row = []
        for ix in range(nx + 1):
            if ix == 0 or ix == nx or iy == 0 or iy == ny:
                p = grid[iy][ix].co
                row.append(bm.verts.new((p.x, p.y, 0.0)))
            else:
                row.append(None)
        bot_grid.append(row)

    # Top dunes
    for iy in range(ny):
        for ix in range(nx):
            bm.faces.new((grid[iy][ix], grid[iy][ix + 1], grid[iy + 1][ix + 1], grid[iy + 1][ix]))
    # 4 vertical glass-wall sand skirts!
    for ix in range(nx):
        bm.faces.new((bot_grid[0][ix], bot_grid[0][ix + 1], grid[0][ix + 1], grid[0][ix]))
        bm.faces.new((grid[ny][ix], grid[ny][ix + 1], bot_grid[ny][ix + 1], bot_grid[ny][ix]))
    for iy in range(ny):
        bm.faces.new((grid[iy][0], bot_grid[iy][0], bot_grid[iy + 1][0], grid[iy + 1][0]))
        bm.faces.new((bot_grid[iy][nx], grid[iy][nx], grid[iy + 1][nx], bot_grid[iy + 1][nx]))

    bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method='SHORT_EDGE')
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    mesh = bpy.data.meshes.new("Mesh_Aquarium_Sand")
    bm.to_mesh(mesh); bm.free()
    mesh.polygons.foreach_set("use_smooth", [False] * len(mesh.polygons))
    mesh.materials.append(materials["aquascape_matte"])
    c_sand_hi = hex_lin('#ebdcb8'); c_sand_mid = hex_lin('#d7c298'); c_soil = hex_lin('#6e5c47')
    ca = mesh.color_attributes.new(name="Color", type='FLOAT_COLOR', domain='CORNER')
    for poly in mesh.polygons:
        if abs(poly.normal.z) < 0.35:
            c = shade_col(c_soil, (rng.random()-0.5)*0.06)
        else:
            c = shade_col(mix_col(c_sand_mid, c_sand_hi, min(1.0, poly.center.z * 3.8)), (rng.random()-0.5)*0.05)
        for li in poly.loop_indices: ca.data[li].color = (c[0], c[1], c[2], 1.0)
    mesh.update()
    return mesh


def _add_curved_aquatic_ribbon(b, origin, dir_xy, height, width, arch, col_base, col_tip):
    """Builds a refined 3-segment curved aquatic leaf blade with midrib crease (graceful organic taper)."""
    o = Vector(origin)
    d_xy = Vector((dir_xy[0], dir_xy[1], 0.0))
    if d_xy.length < 1e-4:
        d_xy = Vector((1.0, 0.0, 0.0))
    else:
        d_xy.normalize()
    side = Vector((-d_xy.y, d_xy.x, 0.0))

    # 3 stations + tip: base -> mid-rise -> outward arch -> delicate pointed tip
    pts = [
        o,
        o + Vector((0, 0, height * 0.36)) + d_xy * (arch * 0.22),
        o + Vector((0, 0, height * 0.72)) + d_xy * (arch * 0.62),
        o + Vector((0, 0, height * 0.96)) + d_xy * (arch * 1.05),
    ]
    ws = [width * 0.28, width * 0.52, width * 0.38]
    th = [width * 0.10, width * 0.13, width * 0.09]
    rings = []
    for k in range(3):
        c = pts[k]
        up_n = Vector((0, 0, 1)) if k == 0 else (pts[min(3, k + 1)] - pts[k - 1]).normalized()
        out_n = d_xy if abs(up_n.z) > 0.9 else side.cross(up_n).normalized()
        rings.append((
            c - side * ws[k],
            c + out_n * th[k],
            c + side * ws[k],
            c - out_n * th[k],
        ))
    # Base cap
    r0 = rings[0]
    b.add_quad(r0[0], r0[3], r0[2], r0[1], shade_col(col_base, -0.14), 0, 0.015)
    # 2 smooth curved segments
    for k in range(2):
        ra, rb = rings[k], rings[k + 1]
        cm = mix_col(col_base, col_tip, 0.25 + k * 0.38)
        for i in range(4):
            j = (i + 1) % 4
            b.add_quad(ra[i], ra[j], rb[j], rb[i], shade_col(cm, 0.03 if i in (0, 1) else -0.05), 0, 0.02)
    # Pointed tip pyramid
    rt = rings[2]
    tip = pts[3]
    for i in range(4):
        j = (i + 1) % 4
        b.add_tri(rt[i], rt[j], tip, shade_col(col_tip, 0.06 if i in (0, 1) else -0.04), 0, 0.02)


def _add_tiger_lotus(b, cx, cy, cz, height=0.52, scale=1.0, seed=1):
    """红睡莲 (Red Tiger Lotus): Curved stems supporting notched burgundy-crimson floating/submerged heart pads."""
    rng = random.Random(seed)
    stem_c = hex_lin('#5b4d34')
    pad_top = hex_lin('#a82e46'); pad_hi = hex_lin('#cf485d'); pad_bot = hex_lin('#3f4c36')
    for i in range(5):
        a = (i / 5.0) * math.tau + rng.uniform(-0.25, 0.25)
        h = height * rng.uniform(0.55, 1.05) * scale
        r_out = rng.uniform(0.08, 0.20) * scale
        tx, ty, tz = cx + math.cos(a) * r_out, cy + math.sin(a) * r_out, cz + h
        # Slender curved petiole
        pts = [(cx, cy, cz), (cx + math.cos(a) * r_out * 0.45, cy + math.sin(a) * r_out * 0.45, cz + h * 0.55), (tx, ty, tz)]
        for k in range(2):
            p0, p1 = Vector(pts[k]), Vector(pts[k + 1])
            d = (p1 - p0).normalized()
            side = d.cross(Vector((0, 0, 1)))
            side = Vector((1, 0, 0)) if side.length < 1e-4 else side.normalized()
            up_v = side.cross(d).normalized()
            r0, r1 = 0.008 * scale, 0.006 * scale
            ra = [p0 - side * r0, p0 + up_v * r0, p0 + side * r0, p0 - up_v * r0]
            rb = [p1 - side * r1, p1 + up_v * r1, p1 + side * r1, p1 - up_v * r1]
            for s in range(4):
                ns = (s + 1) % 4
                b.add_quad(ra[s], ra[ns], rb[ns], rb[s], stem_c, 0, 0.02)
        # Broad notched heart-lily pad (slightly tilted toward light!)
        pr = rng.uniform(0.095, 0.145) * scale
        n_seg = 7
        t_dir = Vector((math.cos(a) * 0.25, math.sin(a) * 0.25, 0.96)).normalized()
        u = t_dir.cross(Vector((1, 0, 0)) if abs(t_dir.x) < 0.8 else Vector((0, 1, 0))).normalized()
        v = t_dir.cross(u).normalized()
        c_top = Vector((tx, ty, tz)) + t_dir * (0.012 * scale)
        c_bot = Vector((tx, ty, tz)) - t_dir * (0.014 * scale)
        rim = []
        for s in range(n_seg):
            ang = (s / n_seg) * math.tau + a
            notch = 0.58 if s == 0 else (1.0 + 0.08 * math.sin(s * 2.1))
            pt = Vector((tx, ty, tz)) + (u * math.cos(ang) + v * math.sin(ang)) * (pr * notch) + t_dir * (math.sin(s * 1.4) * 0.008 * scale)
            rim.append(pt)
        c_col = pad_hi if i % 2 == 0 else pad_top
        for s in range(n_seg):
            ns = (s + 1) % n_seg
            b.add_tri(c_top, rim[s], rim[ns], shade_col(c_col, (s % 2) * 0.04), 0, 0.025)
            b.add_tri(c_bot, rim[ns], rim[s], pad_bot, 0, 0.02)


def _add_cabomba_whorl(b, cx, cy, cz, height=0.68, scale=1.0, seed=2):
    """绿菊花草 / 金鱼藻 (Cabomba / Hornwort): Vertical stem stacked with tiered radial feathery fan whorls."""
    rng = random.Random(seed)
    c_stem = hex_lin('#3f7836'); c_tip = hex_lin('#8ae86e'); c_mid = hex_lin('#48bd56'); c_bot = hex_lin('#226835')
    n_tiers = 6
    drift_x = rng.uniform(0.05, 0.14) * scale
    drift_y = rng.uniform(-0.06, 0.06) * scale
    prev = (cx, cy, cz)
    for t in range(1, n_tiers + 1):
        frac = t / n_tiers
        cur = (cx + drift_x * frac * frac, cy + drift_y * frac, cz + height * frac * scale)
        # Tiny stem segment
        p0, p1 = Vector(prev), Vector(cur)
        r = 0.009 * scale
        ra = [p0 + Vector((-r, 0, 0)), p0 + Vector((0, r, 0)), p0 + Vector((r, 0, 0)), p0 + Vector((0, -r, 0))]
        rb = [p1 + Vector((-r, 0, 0)), p1 + Vector((0, r, 0)), p1 + Vector((r, 0, 0)), p1 + Vector((0, -r, 0))]
        for s in range(4):
            ns = (s + 1) % 4
            b.add_quad(ra[s], ra[ns], rb[ns], rb[s], c_stem, 0, 0.015)
        # Radial whorl of 6 crisp pointed fan needles at this tier!
        r_fan = (0.065 + (1.0 - abs(frac - 0.62) * 1.1) * 0.085) * scale
        col_f = mix_col(c_mid, c_tip, frac)
        for s in range(6):
            ang = (s / 6.0) * math.tau + t * 0.55
            dir_v = Vector((math.cos(ang), math.sin(ang), 0.28)).normalized()
            side = Vector((-math.sin(ang), math.cos(ang), 0.0))
            tip_p = p1 + dir_v * r_fan
            m_l = p1 + dir_v * (r_fan * 0.45) - side * (0.022 * scale)
            m_r = p1 + dir_v * (r_fan * 0.45) + side * (0.022 * scale)
            m_t = p1 + dir_v * (r_fan * 0.45) + Vector((0, 0, 0.012 * scale))
            m_b = p1 + dir_v * (r_fan * 0.45) - Vector((0, 0, 0.012 * scale))
            b.add_tri(p1, m_r, m_t, col_f, 0, 0.02)
            b.add_tri(m_t, m_r, tip_p, col_f, 0, 0.02)
            b.add_tri(p1, m_t, m_l, shade_col(col_f, 0.05), 0, 0.02)
            b.add_tri(m_t, tip_p, m_l, shade_col(col_f, 0.05), 0, 0.02)
            b.add_tri(p1, m_b, m_r, c_bot, 0, 0.015)
            b.add_tri(m_b, tip_p, m_r, c_bot, 0, 0.015)
            b.add_tri(p1, m_l, m_b, c_bot, 0, 0.015)
            b.add_tri(m_b, m_l, tip_p, c_bot, 0, 0.015)
        prev = cur


def _add_corkscrew_val(b, cx, cy, cz, height=0.78, n_blades=6, scale=1.0, seed=3):
    """螺旋苦草 (Corkscrew Vallisneria): Helical twisting emerald-teal ribbon blades."""
    rng = random.Random(seed)
    c_base = hex_lin('#185e3e'); c_tip = hex_lin('#4ad19a')
    for i in range(n_blades):
        a0 = (i / n_blades) * math.tau + rng.uniform(-0.2, 0.2)
        h = height * rng.uniform(0.72, 1.08) * scale
        w = rng.uniform(0.032, 0.048) * scale
        ox, oy = cx + math.cos(a0) * 0.045 * scale, cy + math.sin(a0) * 0.045 * scale
        rings = []
        n_seg = 5
        for k in range(n_seg):
            f = k / n_seg
            tw = a0 + f * math.tau * 1.15
            center = Vector((ox + f * 0.14 * scale + math.cos(tw) * 0.025 * scale, oy + math.sin(tw) * 0.025 * scale, cz + h * f))
            side = Vector((math.cos(tw), math.sin(tw), 0.0)) * (w * (1.0 - f * 0.35))
            th = Vector((-math.sin(tw), math.cos(tw), 0.0)) * (w * 0.16)
            rings.append((center - side, center + th, center + side, center - th))
        tip = Vector((ox + 0.18 * scale, oy, cz + h))
        r0 = rings[0]
        b.add_quad(r0[0], r0[3], r0[2], r0[1], c_base, 0, 0.01)
        for k in range(n_seg - 1):
            cm = mix_col(c_base, c_tip, (k + 0.5) / n_seg)
            for s in range(4):
                ns = (s + 1) % 4
                b.add_quad(rings[k][s], rings[k][ns], rings[k + 1][ns], rings[k + 1][s], shade_col(cm, 0.04 if s < 2 else -0.04), 0, 0.02)
        rt = rings[-1]
        for s in range(4):
            ns = (s + 1) % 4
            b.add_tri(rt[s], rt[ns], tip, c_tip, 0, 0.02)


def _add_ludwigia_stem(b, cx, cy, cz, height=0.62, scale=1.0, seed=4):
    """红蝴蝶 / 金黄丁香 (Ludwigia): Paired opposite teardrop leaves shifting gold-olive to warm coral-rose."""
    rng = random.Random(seed)
    c_stem = hex_lin('#6e5536'); c_lo = hex_lin('#7da83c'); c_hi = hex_lin('#e86842')
    n_pairs = 6
    lean_x = rng.uniform(0.05, 0.14) * scale
    lean_y = rng.uniform(-0.08, 0.06) * scale
    prev = (cx, cy, cz)
    for k in range(1, n_pairs + 1):
        f = k / n_pairs
        cur = (cx + lean_x * f, cy + lean_y * f, cz + height * f * scale)
        p0, p1 = Vector(prev), Vector(cur)
        r = 0.008 * scale
        ra = [p0 + Vector((-r, 0, 0)), p0 + Vector((0, r, 0)), p0 + Vector((r, 0, 0)), p0 + Vector((0, -r, 0))]
        rb = [p1 + Vector((-r, 0, 0)), p1 + Vector((0, r, 0)), p1 + Vector((r, 0, 0)), p1 + Vector((0, -r, 0))]
        for s in range(4):
            ns = (s + 1) % 4
            b.add_quad(ra[s], ra[ns], rb[ns], rb[s], c_stem, 0, 0.015)
        col_l = mix_col(c_lo, c_hi, f)
        ang_base = k * 1.15
        ll = (0.095 - abs(f - 0.55) * 0.04) * scale
        lw = ll * 0.44
        for side_sgn in (-1, 1):
            ang = ang_base + (0.0 if side_sgn == 1 else math.pi)
            dv = Vector((math.cos(ang), math.sin(ang), 0.36)).normalized()
            sd = Vector((-math.sin(ang), math.cos(ang), 0.0))
            tip = p1 + dv * ll
            m = p1 + dv * (ll * 0.5)
            ml, mr = m - sd * lw, m + sd * lw
            mt, mb = m + Vector((0, 0, 0.012 * scale)), m - Vector((0, 0, 0.012 * scale))
            b.add_tri(p1, mr, mt, col_l, 0, 0.02)
            b.add_tri(mt, mr, tip, col_l, 0, 0.02)
            b.add_tri(p1, mt, ml, shade_col(col_l, 0.06), 0, 0.02)
            b.add_tri(mt, tip, ml, shade_col(col_l, 0.06), 0, 0.02)
            b.add_tri(p1, mb, mr, shade_col(col_l, -0.14), 0, 0.015)
            b.add_tri(mb, tip, mr, shade_col(col_l, -0.14), 0, 0.015)
            b.add_tri(p1, ml, mb, shade_col(col_l, -0.14), 0, 0.015)
            b.add_tri(mb, ml, tip, shade_col(col_l, -0.14), 0, 0.015)
        prev = cur


def build_driftwood_and_plants(materials):
    """Builds sculptural Bonsai Driftwood + Dense 3-Tier Aquatic Flora (gap-free!) + Separate Coral Reef."""
    import sys
    sys.path.insert(0, r"C:\Users\tao\.gemini\antigravity\scratch\lowpoly-world\blender")
    from world_assets_and_gn import LowPolyAssetBuilder, _add_curved_branch, _add_bamboo_leaf_blade, _add_stylized_canopy_pad

    # 1. Sculptural Bonsai Driftwood sweeping from left hero rock over central valley
    bw = LowPolyAssetBuilder(501)
    w_dark = hex_lin('#472f1e'); w_mid = hex_lin('#6e4c34'); moss_hi = hex_lin('#5db552'); moss_md = hex_lin('#3f8e42'); moss_lo = hex_lin('#255c2e')
    _add_curved_branch(bw, [(-1.08, 0.26, 0.10), (-0.76, 0.16, 0.44), (-0.28, 0.04, 0.72), (0.30, -0.06, 0.84)], [0.115, 0.078, 0.054, 0.028], w_dark, w_mid, 6)
    _add_curved_branch(bw, [(-0.72, 0.15, 0.46), (-0.50, -0.20, 0.74), (-0.20, -0.34, 0.93)], [0.058, 0.036, 0.019], w_dark, w_mid, 5)
    _add_curved_branch(bw, [(-0.34, 0.06, 0.68), (-0.12, 0.34, 0.94), (0.16, 0.44, 1.04)], [0.048, 0.030, 0.018], w_dark, w_mid, 5)
    _add_curved_branch(bw, [(-0.98, 0.20, 0.22), (-1.26, -0.08, 0.48), (-1.34, -0.22, 0.62)], [0.064, 0.040, 0.022], w_dark, w_mid, 5)
    # Fine secondary twigs for natural bonsai silhouette
    _add_curved_branch(bw, [(-0.08, 0.00, 0.78), (0.08, -0.18, 0.92), (0.24, -0.26, 0.98)], [0.030, 0.020, 0.012], w_dark, w_mid, 5)
    _add_curved_branch(bw, [(-0.56, 0.08, 0.56), (-0.42, 0.34, 0.72), (-0.26, 0.48, 0.79)], [0.032, 0.021, 0.013], w_dark, w_mid, 5)
    # Layered stylized moss cushions seated accurately on EVERY branch tip (no misplaced pad on trunk!)
    _add_stylized_canopy_pad(bw, -0.20, -0.34, 0.94, 0.25, 0.20, 0.09, 0.05, moss_hi, moss_md, moss_lo, 7, 0.3)
    _add_stylized_canopy_pad(bw,  0.16,  0.44, 1.05, 0.23, 0.19, 0.08, 0.05, moss_hi, moss_md, moss_lo, 7, 0.9)
    _add_stylized_canopy_pad(bw,  0.30, -0.06, 0.85, 0.22, 0.18, 0.08, 0.05, moss_hi, moss_md, moss_lo, 7, 1.4)
    _add_stylized_canopy_pad(bw, -0.26,  0.48, 0.80, 0.17, 0.15, 0.06, 0.04, moss_hi, moss_md, moss_lo, 6, 0.7)
    _add_stylized_canopy_pad(bw,  0.24, -0.26, 0.99, 0.16, 0.14, 0.06, 0.04, moss_hi, moss_md, moss_lo, 6, 1.9)
    _add_stylized_canopy_pad(bw, -1.34, -0.22, 0.63, 0.20, 0.17, 0.07, 0.04, moss_hi, moss_md, moss_lo, 6, 0.2)
    mesh_wood = bw.to_mesh("Mesh_Aquascape_Driftwood", {"matte": materials["aquascape_matte"], "eye": materials["eye_gloss"], "ivory": materials["aquascape_matte"], "cloud": materials["aquascape_matte"]})

    # 2. Lush Multi-Tier Swaying Aquatic Plants (filling the entire back & midground cleanly!)
    bp = LowPolyAssetBuilder(602)
    rng_p = random.Random(602)
    g_lime = hex_lin('#7ce063'); g_sun = hex_lin('#4fc458'); g_mid = hex_lin('#2e964b'); g_deep = hex_lin('#195932')
    g_teal = hex_lin('#2c9d78'); g_olive = hex_lin('#6e9e3e')
    r_tip = hex_lin('#e2784e'); r_base = hex_lin('#5b6a38')

    # Tier A: Continuous Back Curtain (Vallisneria & Amazon Swords spanning -1.38 .. +1.34 with ZERO center hole!)
    back_curtain = [
        (-1.34, 0.56, 0.15, 11, 0.96, 0.115, 0.34, g_deep, g_sun),
        (-1.02, 0.63, 0.15, 10, 0.88, 0.110, 0.30, g_deep, g_mid),
        (-0.68, 0.66, 0.14, 12, 0.98, 0.120, 0.34, g_deep, g_lime),
        (-0.34, 0.64, 0.13, 11, 0.90, 0.112, 0.28, g_deep, g_teal),
        ( 0.00, 0.65, 0.13, 13, 0.96, 0.118, 0.32, g_deep, g_sun),
        ( 0.32, 0.64, 0.13, 11, 0.92, 0.114, 0.30, g_deep, g_lime),
        ( 0.64, 0.64, 0.14, 12, 0.94, 0.115, 0.32, g_deep, g_mid),
        ( 0.98, 0.60, 0.15, 10, 0.88, 0.110, 0.30, g_deep, g_sun),
        ( 1.30, 0.54, 0.15, 11, 0.92, 0.115, 0.34, g_deep, g_teal),
    ]
    for cx, cy, cz, nb, blen, bw_w, arch, cb, ct in back_curtain:
        for i in range(nb):
            a = (i / nb) * math.tau + cx * 2.1 + rng_p.uniform(-0.22, 0.22)
            # Bias blades slightly inward & rightward gently (echoing the tank flow aesthetic!)
            dx = math.cos(a) * 0.72 + 0.38
            dy = math.sin(a) * 0.68 - 0.18
            off_r = rng_p.uniform(0.02, 0.12)
            h = blen * rng_p.uniform(0.68, 1.08)
            _add_curved_aquatic_ribbon(
                bp, (cx + math.cos(a) * off_r, cy + math.sin(a) * off_r * 0.7, cz),
                (dx, dy), h, bw_w * rng_p.uniform(0.85, 1.18), arch * rng_p.uniform(0.75, 1.25),
                cb, shade_col(ct, rng_p.uniform(-0.06, 0.08))
            )

    # Warm Rotala stem-plant accents tucked seamlessly behind the central rock & driftwood!
    rotala_clusters = [(-0.20, 0.50, 0.12, 8, 0.66), (0.18, 0.52, 0.12, 9, 0.72), (0.48, 0.48, 0.12, 7, 0.62)]
    for cx, cy, cz, nb, blen in rotala_clusters:
        for i in range(nb):
            a = (i / nb) * math.tau + rng_p.uniform(-0.3, 0.3)
            _add_curved_aquatic_ribbon(
                bp, (cx + math.cos(a) * 0.08, cy + math.sin(a) * 0.06, cz),
                (math.cos(a) * 0.6 + 0.3, math.sin(a) * 0.6 - 0.15),
                blen * rng_p.uniform(0.72, 1.08), 0.082, 0.22,
                r_base, shade_col(r_tip, rng_p.uniform(-0.08, 0.10))
            )

    # Tier B: Midground Broad-Leaf Anubias & Java Fern Rosettes hugging rocks & driftwood base!
    rosettes = [
        (-1.12, 0.02, 0.14, 10, 0.34, 0.13, g_deep, g_olive),
        (-0.66, 0.04, 0.13, 10, 0.38, 0.14, g_deep, g_mid),
        (-0.34, 0.26, 0.12,  9, 0.42, 0.13, g_deep, g_sun),
        (-0.06, 0.18, 0.11, 10, 0.36, 0.13, g_deep, g_teal),
        ( 0.26, 0.22, 0.11, 10, 0.38, 0.14, g_deep, g_mid),
        ( 0.58, 0.26, 0.13,  9, 0.36, 0.13, g_deep, g_olive),
        (-1.32, -0.44, 0.10, 8, 0.44, 0.11, g_deep, g_sun),
        ( 1.32,  0.10, 0.13, 9, 0.42, 0.12, g_deep, g_mid),
    ]
    for cx, cy, cz, nb, blen, bw_w, cb, ct in rosettes:
        for i in range(nb):
            a = (i / nb) * math.tau + cx * 1.3
            r_tilt = 0.52 + (i % 3) * 0.18
            dv = (math.cos(a) * r_tilt, math.sin(a) * r_tilt, 0.72)
            _add_bamboo_leaf_blade(
                bp, (cx + math.cos(a) * 0.03, cy + math.sin(a) * 0.03, cz), dv,
                blen * (0.78 + (i % 3) * 0.15), bw_w, 0.08,
                shade_col(ct, rng_p.uniform(-0.04, 0.06)), cb
            )

    # Tier C: Delicate Foreground Hairgrass & Cryptocoryne Carpeting Tufts (cleanly outside rock footprints!)
    carpet_tufts = [
        (-1.12, -0.56, 0.08), (-0.78, -0.48, 0.08), (-0.42, -0.58, 0.08),
        (-0.18, -0.26, 0.08), ( 0.14, -0.20, 0.08), ( 0.34, -0.56, 0.08),
        ( 0.72, -0.56, 0.08), ( 1.12, -0.60, 0.08), (-0.98, -0.34, 0.09),
        ( 0.42,  0.04, 0.09), (-0.54,  0.42, 0.12), ( 0.06,  0.50, 0.11),
    ]
    for cx, cy, cz in carpet_tufts:
        n_b = 7
        for i in range(n_b):
            a = (i / n_b) * math.tau + cx * 3.1
            _add_curved_aquatic_ribbon(
                bp, (cx + math.cos(a) * 0.04, cy + math.sin(a) * 0.04, cz),
                (math.cos(a), math.sin(a)),
                rng_p.uniform(0.14, 0.26), 0.048, rng_p.uniform(0.08, 0.15),
                g_deep, g_lime if i % 2 == 0 else g_sun
            )

    # Tier D: 4 BRAND-NEW BOTANICAL SPECIES woven throughout the aquascape for IAPLC diversity!
    # 1) Red Tiger Lotus (红睡莲) framing both sides of the sunlit sandy clearing
    _add_tiger_lotus(bp, -0.78, 0.28, 0.13, height=0.58, scale=1.05, seed=11)
    _add_tiger_lotus(bp,  0.48, 0.34, 0.12, height=0.52, scale=0.92, seed=23)
    # 2) Cabomba / Hornwort Feathery Whorls (绿菊花草) towering delicately behind the rocks
    for cx, cy, cz, h, sd in [(-0.88, 0.54, 0.14, 0.86, 31), (-0.16, 0.58, 0.13, 0.92, 37), (0.36, 0.58, 0.13, 0.88, 41), (0.86, 0.54, 0.14, 0.84, 43)]:
        _add_cabomba_whorl(bp, cx, cy, cz, height=h, scale=1.05, seed=sd)
    # 3) Spiral Corkscrew Vallisneria (螺旋苦草) weaving along the mid-back edge
    for cx, cy, cz, h, sd in [(-1.16, 0.44, 0.14, 0.78, 53), (-0.48, 0.52, 0.13, 0.82, 59), (0.14, 0.52, 0.13, 0.76, 61), (1.14, 0.40, 0.14, 0.74, 67)]:
        _add_corkscrew_val(bp, cx, cy, cz, height=h, n_blades=6, scale=1.0, seed=sd)
    # 4) Golden/Rose Ludwigia Stem Clusters (红蝴蝶/金黄丁香) adding lush autumn warmth!
    for cx, cy, cz, h, sd in [(-0.38, 0.38, 0.12, 0.64, 71), (0.04, 0.42, 0.12, 0.68, 73), (0.62, 0.42, 0.13, 0.62, 79)]:
        _add_ludwigia_stem(bp, cx, cy, cz, height=h, scale=1.05, seed=sd)

    mesh_plants = bp.to_mesh("Mesh_Aquascape_Plants", {"matte": materials["aquascape_matte"], "eye": materials["eye_gloss"], "ivory": materials["aquascape_matte"], "cloud": materials["aquascape_matte"]})

    # 3. Separate Rigid Sculptural Coral Reef & Anemone Home (right rock shelf for Clownfish!)
    bc = LowPolyAssetBuilder(703)
    c_pink = hex_lin('#ff687c'); c_orange = hex_lin('#ff9448'); c_violet = hex_lin('#9f6aff'); c_cream = hex_lin('#f6c9a6')
    coral_spots = [
        (0.92, -0.22, 0.13, c_pink,   0.40, 8),
        (1.20, -0.34, 0.12, c_orange, 0.34, 7),
        (0.76,  0.16, 0.15, c_violet, 0.36, 7),
        (1.06,  0.02, 0.16, c_cream,  0.26, 6),
    ]
    for cx, cy, cz, ccol, h, branches in coral_spots:
        # Cozy rounded base cushion so corals feel rooted on the sand/rock
        _add_stylized_canopy_pad(bc, cx, cy, cz + 0.04, 0.13, 0.12, 0.06, 0.04, shade_col(ccol, 0.04), shade_col(ccol, -0.06), shade_col(ccol, -0.20), 6, cx)
        for i in range(branches):
            a = (i / branches) * math.tau + cx
            r1 = 0.08 + (i % 2) * 0.03
            r2 = 0.17 + (i % 3) * 0.04
            bh = h * (0.82 + (i % 3) * 0.14)
            _add_curved_branch(bc, [
                (cx + math.cos(a) * 0.02, cy + math.sin(a) * 0.02, cz + 0.02),
                (cx + math.cos(a) * r1, cy + math.sin(a) * r1, cz + bh * 0.52),
                (cx + math.cos(a) * r2, cy + math.sin(a) * r2, cz + bh),
            ], [0.032, 0.023, 0.014], shade_col(ccol, -0.16), shade_col(ccol, 0.10), 5)
            # Small secondary fork on alternating branches
            if i % 2 == 0:
                af = a + 0.42
                _add_curved_branch(bc, [
                    (cx + math.cos(a) * r1, cy + math.sin(a) * r1, cz + bh * 0.52),
                    (cx + math.cos(af) * (r2 + 0.05), cy + math.sin(af) * (r2 + 0.05), cz + bh * 0.86),
                ], [0.020, 0.012], shade_col(ccol, -0.06), shade_col(ccol, 0.14), 5)

    mesh_corals = bc.to_mesh("Mesh_Aquascape_Corals", {"matte": materials["aquascape_matte"], "eye": materials["eye_gloss"], "ivory": materials["aquascape_matte"], "cloud": materials["aquascape_matte"]})
    return mesh_wood, mesh_plants, mesh_corals


def _build_smooth_glass_tube(bm, pts, radii, sides=16, wall_thickness=0.0, flare_open_end=False):
    """Builds a silky-smooth curved borosilicate glass pipe (optionally hollow-walled at the flared outlet!)."""
    n_pts = len(pts)
    frames = []
    for k in range(n_pts):
        p = Vector(pts[k])
        if k == 0:
            t = (Vector(pts[1]) - p).normalized()
        elif k == n_pts - 1:
            t = (p - Vector(pts[k - 1])).normalized()
        else:
            t = (Vector(pts[k + 1]) - Vector(pts[k - 1])).normalized()
        up_h = Vector((0, 1, 0)) if abs(t.y) < 0.9 else Vector((1, 0, 0))
        u = t.cross(up_h).normalized()
        v = t.cross(u).normalized()
        frames.append((p, u, v))

    outer_rings = []
    for k in range(n_pts):
        p, u, v = frames[k]
        r = radii[k]
        outer_rings.append([bm.verts.new(p + (u * math.cos((i / sides) * math.tau) + v * math.sin((i / sides) * math.tau)) * r) for i in range(sides)])
    for k in range(n_pts - 1):
        for i in range(sides):
            j = (i + 1) % sides
            bm.faces.new((outer_rings[k][i], outer_rings[k][j], outer_rings[k + 1][j], outer_rings[k + 1][i]))

    if flare_open_end and wall_thickness > 0.0:
        # Hollow rim lip wrapping cleanly inward into the flared glass trumpet bell!
        inner_rings = []
        lip_start = max(0, n_pts - 4)
        for k in range(lip_start, n_pts):
            p, u, v = frames[k]
            ri = max(0.008, radii[k] - wall_thickness)
            inner_rings.append([bm.verts.new(p + (u * math.cos((i / sides) * math.tau) + v * math.sin((i / sides) * math.tau)) * ri) for i in range(sides)])
        for idx in range(len(inner_rings) - 1):
            for i in range(sides):
                j = (i + 1) % sides
                bm.faces.new((inner_rings[idx][j], inner_rings[idx][i], inner_rings[idx + 1][i], inner_rings[idx + 1][j]))
        # Connect outer mouth rim to inner mouth rim cleanly
        for i in range(sides):
            j = (i + 1) % sides
            bm.faces.new((outer_rings[-1][i], outer_rings[-1][j], inner_rings[-1][j], inner_rings[-1][i]))
        # Cap bottom base & deep inner throat
        bm.faces.new(list(reversed(outer_rings[0])))
        bm.faces.new(inner_rings[0])
    else:
        bm.faces.new(list(reversed(outer_rings[0])))
        bm.faces.new(outer_rings[-1])


def build_aquarium_filter(materials):
    """Builds architectural rim-mounted external filter box (left side) + smooth hollow glass Lily-Pipes!"""
    # 1. External sleek matte-slate filter canister housing hanging outside the LEFT tank glass wall!
    bm = bmesh.new()
    # Main canister body with subtle beveled corners for refined industrial design
    body_ret = bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((-1.79, 0.34, 0.84)) @ Matrix.Diagonal((0.28, 0.72, 1.18, 1.0)))
    bmesh.ops.bevel(bm, geom=[e for e in bm.edges if all(v in body_ret["verts"] for v in e.verts)], offset=0.018, segments=1, affect='EDGES', clamp_overlap=True)
    # Chamfered top lid housing + subtle recessed silver trim band
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((-1.79, 0.34, 1.46)) @ Matrix.Diagonal((0.30, 0.74, 0.06, 1.0)))
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((-1.79, 0.34, 1.42)) @ Matrix.Diagonal((0.292, 0.728, 0.016, 1.0)))
    # Twin side-mounted latch clips for authentic canister craftsmanship
    for sy in (0.08, 0.60):
        bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((-1.936, sy, 1.38)) @ Matrix.Diagonal((0.022, 0.065, 0.14, 1.0)))
    # Slim rim-mount saddle clamp bridging cleanly over the 28mm left glass rim
    for sy in (0.18, 0.52):
        bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((-1.61, sy, 1.48)) @ Matrix.Diagonal((0.16, 0.085, 0.055, 1.0)))
    # Intake/outflow machined aluminum collar fittings on top of filter lid
    for sy in (0.18, 0.52):
        bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=True, segments=16, radius1=0.044, radius2=0.036, depth=0.075,
                              matrix=Matrix.Translation((-1.70, sy, 1.515)))
    # Front brushed aluminum badge plate + recessed cyan power/flow LED indicator
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((-1.79, -0.026, 1.24)) @ Matrix.Diagonal((0.20, 0.016, 0.048, 1.0)))
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((-1.79, -0.036, 1.24)) @ Matrix.Diagonal((0.125, 0.010, 0.014, 1.0)))
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])

    mesh_body = bpy.data.meshes.new("Mesh_Aquarium_Filter_Body")
    bm.to_mesh(mesh_body); bm.free()
    mesh_body.polygons.foreach_set("use_smooth", [False] * len(mesh_body.polygons))
    mesh_body.materials.append(materials["aquascape_matte"])
    c_body = hex_lin('#242933'); c_lid = hex_lin('#1a1e26'); c_trim = hex_lin('#8894a2'); c_led = hex_lin('#2cf0ff')
    ca = mesh_body.color_attributes.new(name="Color", type='FLOAT_COLOR', domain='CORNER')
    for poly in mesh_body.polygons:
        zc = poly.center.z
        if poly.center.y < -0.030 and abs(zc - 1.24) < 0.012:
            c = c_led
        elif poly.center.y < -0.020 and abs(zc - 1.24) < 0.032:
            c = c_trim
        elif zc > 1.495 or (1.41 < zc < 1.43) or poly.center.x < -1.93:
            c = c_trim
        elif zc > 1.43:
            c = c_lid
        else:
            c = c_body
        for li in poly.loop_indices: ca.data[li].color = (c[0], c[1], c[2], 1.0)
    mesh_body.update()

    # 2. Silky Smooth Hollow Borosilicate Glass Lily-Pipe Inflow & Flared Outflow!
    bm_p = bmesh.new()
    # Smooth inflow strainer pipe curving over left rim
    _build_smooth_glass_tube(bm_p, [
        (-1.70, 0.52, 1.51),
        (-1.70, 0.52, 1.59),
        (-1.66, 0.52, 1.645),
        (-1.58, 0.52, 1.665),
        (-1.49, 0.52, 1.64),
        (-1.44, 0.52, 1.56),
        (-1.44, 0.52, 1.12),
        (-1.44, 0.52, 0.44),
    ], [0.026, 0.026, 0.026, 0.026, 0.026, 0.026, 0.026, 0.030], sides=16)
    # Refined cylindrical intake strainer guard with ribbed collars
    for rz, rr in [(0.42, 0.036), (0.37, 0.038), (0.32, 0.035)]:
        bmesh.ops.create_cone(bm_p, cap_ends=True, cap_tris=True, segments=16, radius1=rr, radius2=rr, depth=0.022,
                              matrix=Matrix.Translation((-1.44, 0.52, rz)))

    # Smooth Hollow Flared Lily-Pipe Outflow trumpet bell!
    _build_smooth_glass_tube(bm_p, [
        (-1.70, 0.18, 1.51),
        (-1.70, 0.18, 1.57),
        (-1.66, 0.18, 1.615),
        (-1.58, 0.18, 1.630),
        (-1.49, 0.18, 1.605),
        (-1.44, 0.18, 1.50),
        (-1.44, 0.18, 1.34),
        (-1.40, 0.18, 1.26),
        (-1.33, 0.175, 1.225),
        (-1.26, 0.168, 1.215),
        (-1.18, 0.158, 1.210),
    ], [0.025, 0.025, 0.025, 0.025, 0.025, 0.025, 0.025, 0.028, 0.036, 0.052, 0.072],
        sides=18, wall_thickness=0.006, flare_open_end=True)

    bmesh.ops.triangulate(bm_p, faces=bm_p.faces[:])
    bmesh.ops.recalc_face_normals(bm_p, faces=bm_p.faces[:])
    mesh_pipes = bpy.data.meshes.new("Mesh_Aquarium_Filter_Pipes")
    bm_p.to_mesh(mesh_pipes); bm_p.free()
    # Smooth shading on borosilicate glass tubes for genuine curved glass specular highlights!
    mesh_pipes.polygons.foreach_set("use_smooth", [True] * len(mesh_pipes.polygons))
    mesh_pipes.materials.append(materials["aquascape_matte"])
    c_pipe = hex_lin('#c4eef5')
    ca_p = mesh_pipes.color_attributes.new(name="Color", type='FLOAT_COLOR', domain='CORNER')
    for li in range(len(ca_p.data)):
        ca_p.data[li].color = (c_pipe[0], c_pipe[1], c_pipe[2], 1.0)
    mesh_pipes.update()
    return mesh_body, mesh_pipes


def build_tank_cabinet(materials):
    """Standalone replaceable walnut stand cabinet + dark slate tank leveling mat."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((0, 0, -0.49)) @ Matrix.Diagonal((3.30, 1.80, 0.90, 1.0)))
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((0, 0, -0.02)) @ Matrix.Diagonal((3.24, 1.74, 0.04, 1.0)))
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    mesh = bpy.data.meshes.new("Mesh_Aquarium_Cabinet")
    bm.to_mesh(mesh); bm.free()
    mesh.polygons.foreach_set("use_smooth", [False] * len(mesh.polygons))
    mesh.materials.append(materials["aquascape_matte"])
    c_walnut = hex_lin('#4d3525'); c_slate = hex_lin('#1e222a')
    ca = mesh.color_attributes.new(name="Color", type='FLOAT_COLOR', domain='CORNER')
    for poly in mesh.polygons:
        c = c_walnut if poly.center.z < -0.05 else c_slate
        for li in poly.loop_indices: ca.data[li].color = (c[0], c[1], c[2], 1.0)
    mesh.update()
    return mesh


def build_tank_lamp(materials):
    """Standalone replaceable suspended anodized aluminum LED light bar & bracket arms."""
    bm = bmesh.new()
    for sx in (-1.32, 1.32):
        bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((sx, 0.86, 0.92)) @ Matrix.Diagonal((0.035, 0.035, 1.82, 1.0)))
        bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((sx, 0.43, 1.82)) @ Matrix.Diagonal((0.035, 0.88, 0.035, 1.0)))
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((0, 0.0, 1.81)) @ Matrix.Diagonal((2.82, 0.18, 0.045, 1.0)))
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    mesh = bpy.data.meshes.new("Mesh_Aquarium_Lamp")
    bm.to_mesh(mesh); bm.free()
    mesh.polygons.foreach_set("use_smooth", [False] * len(mesh.polygons))
    mesh.materials.append(materials["aquascape_matte"])
    c_metal = hex_lin('#2a2f3a'); c_led = hex_lin('#fff8e8')
    ca = mesh.color_attributes.new(name="Color", type='FLOAT_COLOR', domain='CORNER')
    for poly in mesh.polygons:
        c = c_led if (poly.center.z > 1.77 and poly.normal.z < -0.8) else c_metal
        for li in poly.loop_indices: ca.data[li].color = (c[0], c[1], c[2], 1.0)
    mesh.update()
    return mesh


def build_tank_glass_body(materials):
    """Standalone replaceable rimless 28mm thick Starphire glass tank body (hollow open-top box!)."""
    bm = bmesh.new()
    hx_in, hz_in, h, t = 1.60, 0.85, 1.45, 0.028
    hx_out, hz_out = hx_in + t, hz_in + t
    # Bottom glass base slab (22mm thick)
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((0, 0, 0.011)) @ Matrix.Diagonal((hx_out * 2.0, hz_out * 2.0, 0.022, 1.0)))
    # Front & Back 28mm walls
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((0, -hz_in - t * 0.5, h * 0.5)) @ Matrix.Diagonal((hx_out * 2.0, t, h, 1.0)))
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((0,  hz_in + t * 0.5, h * 0.5)) @ Matrix.Diagonal((hx_out * 2.0, t, h, 1.0)))
    # Left & Right 28mm walls
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((-hx_in - t * 0.5, 0, h * 0.5)) @ Matrix.Diagonal((t, hz_in * 2.0, h, 1.0)))
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation(( hx_in + t * 0.5, 0, h * 0.5)) @ Matrix.Diagonal((t, hz_in * 2.0, h, 1.0)))
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    mesh = bpy.data.meshes.new("Mesh_Aquarium_Glass_Body")
    bm.to_mesh(mesh); bm.free()
    mesh.polygons.foreach_set("use_smooth", [False] * len(mesh.polygons))
    mesh.materials.append(materials["aquascape_matte"])
    c_glass = hex_lin('#82d6d0')
    ca = mesh.color_attributes.new(name="Color", type='FLOAT_COLOR', domain='CORNER')
    for li in range(len(ca.data)):
        ca.data[li].color = (c_glass[0], c_glass[1], c_glass[2], 1.0)
    mesh.update()
    return mesh


def build_tank_cabinet_and_lamp(materials):
    """Legacy combined wrapper kept for compatibility."""
    return build_tank_cabinet(materials)


def audit_fish(mesh_data):
    bm = bmesh.new(); bm.from_mesh(mesh_data)
    bm.verts.ensure_lookup_table(); bm.edges.ensure_lookup_table(); bm.faces.ensure_lookup_table()
    visited = set(); shells = 0
    for v in bm.verts:
        if v.index in visited: continue
        shells += 1; st = [v]; visited.add(v.index)
        while st:
            cur = st.pop()
            for e in cur.link_edges:
                nb = e.other_vert(cur)
                if nb.index not in visited: visited.add(nb.index); st.append(nb)
    nm = sum(1 for e in bm.edges if not e.is_manifold) + sum(1 for v in bm.verts if not v.is_manifold)
    chi = len(bm.verts) - len(bm.edges) + len(bm.faces)
    orig_n = [f.normal.copy() for f in bm.faces]
    bm2 = bm.copy(); bm2.faces.ensure_lookup_table()
    bmesh.ops.recalc_face_normals(bm2, faces=bm2.faces)
    flips = sum(1 for i, f in enumerate(bm2.faces) if f.normal.dot(orig_n[i]) < 0)
    bm2.free()
    bvh = BVHTree.FromBMesh(bm, epsilon=1e-6)
    self_x = 0; seen = set()
    for i1, i2 in bvh.overlap(bvh):
        if i1 >= i2 or (i1, i2) in seen: continue
        seen.add((i1, i2))
        f1, f2 = bm.faces[i1], bm.faces[i2]
        if set(v.index for v in f1.verts) & set(v.index for v in f2.verts): continue
        p1, p2 = [v.co for v in f1.verts], [v.co for v in f2.verts]
        for k in range(3):
            h1 = intersect_ray_tri(p2[0], p2[1], p2[2], p1[(k+1)%3]-p1[k], p1[k], True)
            if h1:
                d = p1[(k+1)%3]-p1[k]
                t = (h1 - p1[k]).dot(d) / max(d.length_squared, 1e-12)
                if 1e-4 < t < 1.0 - 1e-4: self_x += 1; break
    kd = KDTree(len(bm.verts))
    for i, v in enumerate(bm.verts): kd.insert(v.co, i)
    kd.balance()
    sym = max(kd.find(Vector((-v.co.x, v.co.y, v.co.z)))[2] for v in bm.verts)
    res = {"verts": len(bm.verts), "tris": len(bm.faces), "shells": shells, "chi": chi, "nm": nm, "flips": flips, "self_x": self_x, "sym": round(sym, 5)}
    bm.free()
    return res


def create_mat(name, rough=0.72, spec=0.45, coat=0.0, emit=0.0, alpha=1.0):
    mat = bpy.data.materials.new(name)
    nt = mat.node_tree; nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial"); out.location = (380, 0)
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled"); bsdf.location = (100, 0)
    bsdf.inputs["Roughness"].default_value = rough
    if "Specular IOR Level" in bsdf.inputs: bsdf.inputs["Specular IOR Level"].default_value = spec
    if "Coat Weight" in bsdf.inputs: bsdf.inputs["Coat Weight"].default_value = coat
    if "Alpha" in bsdf.inputs: bsdf.inputs["Alpha"].default_value = alpha
    if "Emission Strength" in bsdf.inputs: bsdf.inputs["Emission Strength"].default_value = emit
    vc = nt.nodes.new("ShaderNodeVertexColor"); vc.layer_name = "Color"; vc.location = (-220, 60)
    nt.links.new(vc.outputs["Color"], bsdf.inputs["Base Color"])
    if emit > 0 and "Emission Color" in bsdf.inputs:
        nt.links.new(vc.outputs["Color"], bsdf.inputs["Emission Color"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def export_single_glb(obj_list, filename):
    bpy.ops.object.select_all(action='DESELECT')
    for o in obj_list:
        o.hide_viewport = False
        o.select_set(True)
    out_p = os.path.join(GODOT_MODELS_DIR, filename)
    bpy.ops.export_scene.gltf(
        filepath=out_p,
        export_format='GLB',
        use_selection=True,
        export_apply=True,
        export_yup=True,
        export_normals=True,
        export_attributes=True,
    )
    print("Exported GLB ->", out_p)


def sculpt_guppy(materials):
    """孔雀鱼 (Fancy Sunset Guppy): Tiny slender iridescent silver-teal body + sweeping ornate sunset-flame fan tail!"""
    m = ManifoldFish(6606)
    slv = hex_lin('#e2eef6'); teal = hex_lin('#32d8d2'); ind = hex_lin('#2e52b8')
    flame = hex_lin('#ff464e'); amber = hex_lin('#ffb832'); gold = hex_lin('#ffe06e')

    def gup_col(k, s, d, fc):
        if s == 0: return ind
        if d.y > 0.25: return teal
        return slv

    body = m.create_body_grid([
        {"p": (0, 0.00, -0.26), "rx": 0.022, "rt": 0.042, "rb": 0.040},
        {"p": (0, 0.00, -0.10), "rx": 0.048, "rt": 0.072, "rb": 0.068},
        {"p": (0, 0.01,  0.06), "rx": 0.064, "rt": 0.092, "rb": 0.088},
        {"p": (0, 0.00,  0.20), "rx": 0.052, "rt": 0.078, "rb": 0.074},
        {"p": (0, -0.01, 0.30), "rx": 0.032, "rt": 0.048, "rb": 0.044},
    ], color_fn=gup_col)

    m.extrude_chain(body["front"], [
        {"p": (0, -0.01, 0.35), "rx": 0.018, "rt": 0.026, "rb": 0.024, "col": slv}
    ], tip=(0, -0.01, 0.375), tip_col=teal)

    # Iconic Oversized Flowing Triangular Sunset-Flame Guppy Fan Tail!
    m.extrude_chain(body["rear"], [
        {"p": (0, 0.00, -0.40), "rx": 0.014, "rt": 0.16, "rb": 0.16, "axis": (0, 0, -1), "col": flame, "mat": 3},
        {"p": (0, 0.01, -0.60), "rx": 0.009, "rt": 0.30, "rb": 0.28, "axis": (0, 0, -1), "side_col_fn": lambda i, d, fc: gold if abs(d.y) > 0.55 else amber, "col": amber, "mat": 3},
        {"p": (0, 0.01, -0.72), "rx": 0.006, "rt": 0.32, "rb": 0.30, "axis": (0, 0, -1), "col": gold, "mat": 3},
    ], tip=(0, 0.01, -0.76), tip_col=flame, tip_mat=3)

    # Dainty high flowing dorsal flag
    df = m.inset_face(body["grid"][1][1], 0.72, 0.01, cap_col=flame, cap_mat=3)
    dc = m.face_center(df["cap"])
    m.extrude_chain(df["cap"], [
        {"p": (0, dc.y + 0.13, dc.z - 0.08), "rx": 0.009, "ry": 0.072, "axis": (0, 0.80, -0.60), "upHint": (1, 0, 0), "col": amber, "mat": 3},
    ], tip=(0, dc.y + 0.21, dc.z - 0.16), tip_col=gold, tip_mat=3)

    # Tiny delicate pectoral fins
    for fid, sgn in [(body["grid"][2][6], 1), (body["grid"][2][4], -1)]:
        pf = m.inset_face(fid, 0.70, 0.01, cap_col=teal, cap_mat=3)
        pc = m.face_center(pf["cap"])
        m.extrude_chain(pf["cap"], [
            {"p": (pc.x + sgn * 0.08, pc.y - 0.02, pc.z - 0.04), "rx": 0.048, "ry": 0.008, "axis": (sgn * 0.85, -0.22, -0.48), "upHint": (0, 1, 0), "col": slv, "mat": 3}
        ], tip=(pc.x + sgn * 0.13, pc.y - 0.04, pc.z - 0.08), tip_col=amber, tip_mat=3)

    m.sculpt_eye(body["grid"][3][7], hex_lin('#0d1018'), 0.48, -0.004, slv)
    m.sculpt_eye(body["grid"][3][3], hex_lin('#0d1018'), 0.48, -0.004, slv)
    return m.to_blender_mesh("Mesh_Fish_Guppy", materials)


def sculpt_bluetang(materials):
    """蓝倒吊 (Regal Blue Tang): Iconic royal-cobalt teardrop disk, charcoal palette stripe, lemon-yellow tail!"""
    m = ManifoldFish(7707)
    cobalt = hex_lin('#1b6cff'); dark = hex_lin('#172033'); yellow = hex_lin('#ffe02e'); sky = hex_lin('#42b8ff')
    def tang_col(k, s, d, fc):
        if d.y > 0.28 and s in (1, 2): return dark
        if d.y > 0.58: return dark
        return sky if d.y < -0.25 else cobalt
    body = m.create_body_grid([
        {"p": (0, 0.00, -0.26), "rx": 0.024, "rt": 0.068, "rb": 0.066},
        {"p": (0, 0.00, -0.10), "rx": 0.062, "rt": 0.205, "rb": 0.195},
        {"p": (0, 0.00,  0.06), "rx": 0.074, "rt": 0.235, "rb": 0.222},
        {"p": (0, 0.00,  0.22), "rx": 0.056, "rt": 0.165, "rb": 0.155},
        {"p": (0, -0.01, 0.34), "rx": 0.032, "rt": 0.088, "rb": 0.082},
    ], color_fn=tang_col)
    m.extrude_chain(body["front"], [{"p": (0, -0.015, 0.41), "rx": 0.018, "rt": 0.044, "rb": 0.040, "col": cobalt}], tip=(0, -0.018, 0.44), tip_col=dark)
    m.extrude_chain(body["rear"], [
        {"p": (0, 0.00, -0.37), "rx": 0.014, "rt": 0.145, "rb": 0.145, "axis": (0, 0, -1), "col": yellow, "mat": 3},
        {"p": (0, 0.00, -0.46), "rx": 0.010, "rt": 0.175, "rb": 0.175, "axis": (0, 0, -1), "col": yellow, "mat": 3},
    ], tip=(0, 0.00, -0.50), tip_col=yellow, tip_mat=3)
    df = m.inset_face(body["grid"][1][1], 0.72, 0.012, cap_col=dark, cap_mat=3)
    dc = m.face_center(df["cap"])
    m.extrude_chain(df["cap"], [{"p": (0, dc.y + 0.11, dc.z - 0.08), "rx": 0.012, "ry": 0.075, "axis": (0, 0.78, -0.62), "upHint": (1, 0, 0), "col": cobalt, "mat": 3}], tip=(0, dc.y + 0.15, dc.z - 0.16), tip_col=dark, tip_mat=3)
    for fid, sgn in [(body["grid"][2][6], 1), (body["grid"][2][4], -1)]:
        pf = m.inset_face(fid, 0.70, 0.012, cap_col=yellow, cap_mat=3)
        pc = m.face_center(pf["cap"])
        m.extrude_chain(pf["cap"], [{"p": (pc.x + sgn * 0.10, pc.y - 0.02, pc.z - 0.04), "rx": 0.056, "ry": 0.009, "axis": (sgn * 0.85, -0.22, -0.48), "upHint": (0, 1, 0), "col": yellow, "mat": 3}], tip=(pc.x + sgn * 0.15, pc.y - 0.04, pc.z - 0.09), tip_col=yellow, tip_mat=3)
    m.sculpt_eye(body["grid"][3][7], hex_lin('#0d1018'), 0.46, -0.005, dark)
    m.sculpt_eye(body["grid"][3][3], hex_lin('#0d1018'), 0.46, -0.005, dark)
    return m.to_blender_mesh("Mesh_Fish_BlueTang", materials)


def sculpt_discus(materials):
    """七彩神仙 (Turquoise Discus): Tall jewel-like round disk with amber-coral core & turquoise bars!"""
    m = ManifoldFish(8808)
    turq = hex_lin('#26d6d2'); coral = hex_lin('#ff734a'); amber = hex_lin('#f6b44e'); royal = hex_lin('#1f5aa6')
    def disc_col(k, s, d, fc):
        if s in (1, 3): return turq
        return royal if abs(d.y) > 0.45 else (coral if s == 2 else amber)
    body = m.create_body_grid([
        {"p": (0, 0.00, -0.24), "rx": 0.022, "rt": 0.092, "rb": 0.092},
        {"p": (0, 0.00, -0.10), "rx": 0.052, "rt": 0.245, "rb": 0.245},
        {"p": (0, 0.00,  0.04), "rx": 0.068, "rt": 0.285, "rb": 0.285},
        {"p": (0, 0.00,  0.18), "rx": 0.054, "rt": 0.232, "rb": 0.232},
        {"p": (0, 0.00,  0.30), "rx": 0.032, "rt": 0.118, "rb": 0.118},
    ], color_fn=disc_col)
    m.extrude_chain(body["front"], [{"p": (0, -0.01, 0.36), "rx": 0.020, "rt": 0.048, "rb": 0.046, "col": coral}], tip=(0, -0.012, 0.39), tip_col=amber)
    m.extrude_chain(body["rear"], [
        {"p": (0, 0.00, -0.36), "rx": 0.012, "rt": 0.155, "rb": 0.155, "axis": (0, 0, -1), "col": turq, "mat": 3}
    ], tip=(0, 0.00, -0.43), tip_col=royal, tip_mat=3)
    df = m.inset_face(body["grid"][1][1], 0.72, 0.012, cap_col=turq, cap_mat=3)
    dc = m.face_center(df["cap"])
    m.extrude_chain(df["cap"], [{"p": (0, dc.y + 0.10, dc.z - 0.12), "rx": 0.011, "ry": 0.088, "axis": (0, 0.65, -0.76), "upHint": (1, 0, 0), "col": royal, "mat": 3}], tip=(0, dc.y + 0.13, dc.z - 0.22), tip_col=turq, tip_mat=3)
    vf = m.inset_face(body["grid"][1][5], 0.72, 0.012, cap_col=turq, cap_mat=3)
    vc = m.face_center(vf["cap"])
    m.extrude_chain(vf["cap"], [{"p": (0, vc.y - 0.10, vc.z - 0.12), "rx": 0.011, "ry": 0.088, "axis": (0, -0.65, -0.76), "upHint": (1, 0, 0), "col": royal, "mat": 3}], tip=(0, vc.y - 0.13, vc.z - 0.22), tip_col=turq, tip_mat=3)
    m.sculpt_eye(body["grid"][3][7], hex_lin('#c8281c'), 0.48, -0.005, amber)
    m.sculpt_eye(body["grid"][3][3], hex_lin('#c8281c'), 0.48, -0.005, amber)
    return m.to_blender_mesh("Mesh_Fish_Discus", materials)


def sculpt_koicarp(materials):
    """红白锦鲤 (Kohaku Koi): Sleek graceful pearl-white carp with vermilion dorsal saddles & flowing fins!"""
    m = ManifoldFish(9909)
    pearl = hex_lin('#f6f4ee'); red = hex_lin('#f03e22'); gold = hex_lin('#ffb848'); veil = hex_lin('#fae9dc')
    def koi_col(k, s, d, fc):
        if d.y > 0.22 and s in (1, 3): return red
        if d.y > 0.42 and s == 2: return gold
        return pearl
    body = m.create_body_grid([
        {"p": (0, 0.00, -0.34), "rx": 0.032, "rt": 0.056, "rb": 0.052},
        {"p": (0, 0.00, -0.14), "rx": 0.095, "rt": 0.118, "rb": 0.112},
        {"p": (0, 0.01,  0.08), "rx": 0.128, "rt": 0.142, "rb": 0.135},
        {"p": (0, 0.00,  0.26), "rx": 0.105, "rt": 0.118, "rb": 0.110},
        {"p": (0, -0.01, 0.40), "rx": 0.062, "rt": 0.074, "rb": 0.068},
    ], color_fn=koi_col)
    m.extrude_chain(body["front"], [{"p": (0, -0.018, 0.48), "rx": 0.038, "rt": 0.044, "rb": 0.040, "col": red}], tip=(0, -0.022, 0.51), tip_col=pearl)
    m.extrude_chain(body["rear"], [
        {"p": (0, 0.01, -0.49), "rx": 0.020, "rt": 0.155, "rb": 0.150, "axis": (0, 0, -1), "col": veil, "mat": 3},
        {"p": (0, 0.02, -0.64), "rx": 0.010, "rt": 0.215, "rb": 0.205, "axis": (0, 0, -1), "col": pearl, "mat": 3},
    ], tip=(0, 0.02, -0.70), tip_col=veil, tip_mat=3)
    df = m.inset_face(body["grid"][1][1], 0.72, 0.012, cap_col=red, cap_mat=3)
    dc = m.face_center(df["cap"])
    m.extrude_chain(df["cap"], [{"p": (0, dc.y + 0.11, dc.z - 0.10), "rx": 0.012, "ry": 0.088, "axis": (0, 0.72, -0.69), "upHint": (1, 0, 0), "col": veil, "mat": 3}], tip=(0, dc.y + 0.14, dc.z - 0.20), tip_col=pearl, tip_mat=3)
    for fid, sgn in [(body["grid"][2][6], 1), (body["grid"][2][4], -1)]:
        pf = m.inset_face(fid, 0.70, 0.014, cap_col=veil, cap_mat=3)
        pc = m.face_center(pf["cap"])
        m.extrude_chain(pf["cap"], [{"p": (pc.x + sgn * 0.14, pc.y - 0.04, pc.z - 0.06), "rx": 0.082, "ry": 0.012, "axis": (sgn * 0.86, -0.24, -0.45), "upHint": (0, 1, 0), "col": veil, "mat": 3}], tip=(pc.x + sgn * 0.22, pc.y - 0.07, pc.z - 0.14), tip_col=gold, tip_mat=3)
    m.sculpt_eye(body["grid"][3][7], hex_lin('#111218'), 0.46, -0.005, red)
    m.sculpt_eye(body["grid"][3][3], hex_lin('#111218'), 0.46, -0.005, red)
    return m.to_blender_mesh("Mesh_Fish_KoiCarp", materials)


def sculpt_yellowtang(materials):
    """黄金吊 (Yellow Tang): Crisp sunlit lemon-gold angular diamond tang with delicate snout!"""
    m = ManifoldFish(1010)
    lemon = hex_lin('#ffe12b'); warm = hex_lin('#ffbc1f'); cream = hex_lin('#fff59c')
    body = m.create_body_grid([
        {"p": (0, 0.00, -0.24), "rx": 0.022, "rt": 0.064, "rb": 0.062},
        {"p": (0, 0.00, -0.08), "rx": 0.056, "rt": 0.215, "rb": 0.208},
        {"p": (0, 0.00,  0.06), "rx": 0.068, "rt": 0.242, "rb": 0.232},
        {"p": (0, 0.00,  0.20), "rx": 0.050, "rt": 0.165, "rb": 0.155},
        {"p": (0, -0.02, 0.34), "rx": 0.028, "rt": 0.068, "rb": 0.064},
    ], color_fn=lambda k, s, d, fc: cream if d.y < -0.35 else (warm if d.y > 0.35 else lemon))
    m.extrude_chain(body["front"], [{"p": (0, -0.03, 0.44), "rx": 0.016, "rt": 0.030, "rb": 0.028, "col": lemon}], tip=(0, -0.035, 0.48), tip_col=warm)
    m.extrude_chain(body["rear"], [
        {"p": (0, 0.00, -0.36), "rx": 0.012, "rt": 0.145, "rb": 0.145, "axis": (0, 0, -1), "col": cream, "mat": 3},
    ], tip=(0, 0.00, -0.43), tip_col=lemon, tip_mat=3)
    df = m.inset_face(body["grid"][1][1], 0.72, 0.012, cap_col=warm, cap_mat=3)
    dc = m.face_center(df["cap"])
    m.extrude_chain(df["cap"], [{"p": (0, dc.y + 0.14, dc.z - 0.09), "rx": 0.011, "ry": 0.082, "axis": (0, 0.80, -0.60), "upHint": (1, 0, 0), "col": lemon, "mat": 3}], tip=(0, dc.y + 0.20, dc.z - 0.16), tip_col=cream, tip_mat=3)
    vf = m.inset_face(body["grid"][1][5], 0.72, 0.012, cap_col=warm, cap_mat=3)
    vc = m.face_center(vf["cap"])
    m.extrude_chain(vf["cap"], [{"p": (0, vc.y - 0.13, vc.z - 0.08), "rx": 0.011, "ry": 0.075, "axis": (0, -0.80, -0.60), "upHint": (1, 0, 0), "col": lemon, "mat": 3}], tip=(0, vc.y - 0.18, vc.z - 0.15), tip_col=cream, tip_mat=3)
    m.sculpt_eye(body["grid"][3][7], hex_lin('#12141a'), 0.46, -0.005, cream)
    m.sculpt_eye(body["grid"][3][3], hex_lin('#12141a'), 0.46, -0.005, cream)
    return m.to_blender_mesh("Mesh_Fish_YellowTang", materials)


def build_pedestal_mesh(materials, radius=0.46, height=0.14):
    """Sleek chamfered dark-slate museum display pedestal (replicates Low-Poly World Asset Kit showcase)."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=True, segments=8, radius1=radius * 1.08, radius2=radius * 0.96, depth=height,
                          matrix=Matrix.Translation((0, 0, height * 0.5)))
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=True, segments=8, radius1=radius * 0.92, radius2=radius * 0.92, depth=0.024,
                          matrix=Matrix.Translation((0, 0, height + 0.012)))
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    mesh = bpy.data.meshes.new("Mesh_Museum_Pedestal")
    bm.to_mesh(mesh); bm.free()
    mesh.polygons.foreach_set("use_smooth", [False] * len(mesh.polygons))
    mesh.materials.append(materials["aquascape_matte"])
    c_base = hex_lin('#1f2630'); c_top = hex_lin('#34404f'); c_rim = hex_lin('#4f6578')
    ca = mesh.color_attributes.new(name="Color", type='FLOAT_COLOR', domain='CORNER')
    for poly in mesh.polygons:
        if poly.normal.z > 0.85 and poly.center.z > height:
            c = c_top
        elif poly.center.z > height * 0.9:
            c = c_rim
        else:
            c = c_base
        for li in poly.loop_indices: ca.data[li].color = (c[0], c[1], c[2], 1.0)
    mesh.update()
    return mesh


def build_asset_pedestal_gallery(col_gal, materials, fish_builders, mat_dict_lp, rock_mesh, wood_mesh, corals_mesh, fbody_mesh, fpipes_mesh, glass_mesh, cabinet_mesh, lamp_mesh):
    """Places EVERY SINGLE aquarium model (25 total: 10 Fish + 7 Plants + 8 Props/Tank/Hardware) on its own museum pedestal!"""
    import sys
    sys.path.insert(0, r"C:\Users\tao\.gemini\antigravity\scratch\lowpoly-world\blender")
    from world_assets_and_gn import LowPolyAssetBuilder, _add_bamboo_leaf_blade, _add_stylized_canopy_pad, _add_curved_branch

    ped_mesh = build_pedestal_mesh(materials, radius=0.48, height=0.14)
    g_lime = hex_lin('#7ce063'); g_sun = hex_lin('#4fc458'); g_mid = hex_lin('#2e964b'); g_deep = hex_lin('#195932')
    g_olive = hex_lin('#6e9e3e'); c_pink = hex_lin('#ff687c')

    def make_plant_val():
        b = LowPolyAssetBuilder(901)
        for i in range(9):
            a = (i / 9.0) * math.tau
            _add_curved_aquatic_ribbon(b, (math.cos(a) * 0.04, math.sin(a) * 0.04, 0.0), (math.cos(a), math.sin(a)), 0.72 + (i % 3) * 0.08, 0.10, 0.24, g_deep, g_sun)
        return b.to_mesh("Show_Plant_Vallisneria", mat_dict_lp)

    def make_plant_cork():
        b = LowPolyAssetBuilder(902)
        _add_corkscrew_val(b, 0.0, 0.0, 0.0, height=0.72, n_blades=6, scale=1.0, seed=53)
        return b.to_mesh("Show_Plant_CorkscrewVal", mat_dict_lp)

    def make_plant_lotus():
        b = LowPolyAssetBuilder(903)
        _add_tiger_lotus(b, 0.0, 0.0, 0.0, height=0.56, scale=1.25, seed=11)
        return b.to_mesh("Show_Plant_TigerLotus", mat_dict_lp)

    def make_plant_cabomba():
        b = LowPolyAssetBuilder(904)
        _add_cabomba_whorl(b, 0.0, 0.0, 0.0, height=0.74, scale=1.22, seed=31)
        return b.to_mesh("Show_Plant_Cabomba", mat_dict_lp)

    def make_plant_anubias():
        b = LowPolyAssetBuilder(905)
        for i in range(9):
            a = (i / 9.0) * math.tau
            _add_bamboo_leaf_blade(b, (math.cos(a) * 0.03, math.sin(a) * 0.03, 0.0), (math.cos(a) * 0.6, math.sin(a) * 0.6, 0.72), 0.36, 0.13, 0.08, g_olive if i % 2 == 0 else g_mid, g_deep)
        return b.to_mesh("Show_Plant_Anubias", mat_dict_lp)

    def make_plant_ludwigia():
        b = LowPolyAssetBuilder(906)
        _add_ludwigia_stem(b, 0.0, 0.0, 0.0, height=0.68, scale=1.25, seed=71)
        return b.to_mesh("Show_Plant_Ludwigia", mat_dict_lp)

    def make_plant_hairgrass():
        b = LowPolyAssetBuilder(907)
        for i in range(12):
            a = (i / 12.0) * math.tau
            _add_curved_aquatic_ribbon(b, (math.cos(a) * 0.08, math.sin(a) * 0.08, 0.0), (math.cos(a), math.sin(a)), 0.24 + (i % 3) * 0.05, 0.052, 0.12, g_deep, g_lime)
        return b.to_mesh("Show_Plant_Hairgrass", mat_dict_lp)

    def make_coral_single():
        b = LowPolyAssetBuilder(908)
        _add_stylized_canopy_pad(b, 0.0, 0.0, 0.05, 0.14, 0.13, 0.06, 0.04, c_pink, shade_col(c_pink, -0.06), shade_col(c_pink, -0.20), 6, 0.3)
        for i in range(7):
            a = (i / 7.0) * math.tau
            _add_curved_branch(b, [(0, 0, 0.02), (math.cos(a) * 0.09, math.sin(a) * 0.09, 0.24), (math.cos(a) * 0.18, math.sin(a) * 0.18, 0.44 + (i % 2) * 0.08)], [0.032, 0.022, 0.014], shade_col(c_pink, -0.15), shade_col(c_pink, 0.10), 5)
        return b.to_mesh("Show_Prop_CoralReef", mat_dict_lp)

    items = []
    # 10 Single-Shell Watertight Fish Species
    for fname, fn in fish_builders:
        items.append((fname, fn(materials), 0.72, math.radians(-78), True))
    # 7 Distinct Aquatic Plant Species
    items.extend([
        ("Plant_Vallisneria",  make_plant_val(),      0.86, 0.0, False),
        ("Plant_CorkscrewVal", make_plant_cork(),     0.86, 0.0, False),
        ("Plant_TigerLotus",   make_plant_lotus(),    0.88, 0.0, False),
        ("Plant_Cabomba",      make_plant_cabomba(),  0.88, 0.0, False),
        ("Plant_Anubias",      make_plant_anubias(),  1.05, 0.0, False),
        ("Plant_Ludwigia",     make_plant_ludwigia(), 0.90, 0.0, False),
        ("Plant_Hairgrass",    make_plant_hairgrass(), 1.25, 0.0, False),
    ])
    # 8 Separate Replaceable Aquascape, Filter & Tank Hardware Components
    items.extend([
        ("Prop_CoralReef",     make_coral_single(),    1.15, 0.0, False),
        ("Prop_SeiryuRock",    rock_mesh,              0.72, 0.3, False),
        ("Prop_Driftwood",     wood_mesh,              0.38, 0.0, False),
        ("Prop_FilterBody",    fbody_mesh,             0.46, 0.25, False),
        ("Prop_LilyPipes",     fpipes_mesh,            0.52, 0.35, False),
        ("Tank_GlassBody",     glass_mesh,             0.23, 0.25, False),
        ("Tank_CabinetStand",  cabinet_mesh,           0.22, 0.25, False),
        ("Tank_LampFixture",   lamp_mesh,              0.24, 0.25, False),
    ])

    def _center_on_pedestal(obj, px, py, pz, lift_extra=0.0):
        bbox = [Vector(c) for c in obj.bound_box]
        # Compute world-space bounds after scale/rot
        mat = obj.matrix_basis
        wpts = [mat @ c for c in bbox]
        cx = (min(p.x for p in wpts) + max(p.x for p in wpts)) * 0.5
        cy = (min(p.y for p in wpts) + max(p.y for p in wpts)) * 0.5
        min_z = min(p.z for p in wpts)
        obj.location = (px - cx, py - cy, pz - min_z + lift_extra)

    CN_LABELS = {
        "fish_clownfish": "小丑鱼",
        "fish_betta": "月光斗鱼",
        "fish_goldfish": "琉金金鱼",
        "fish_neontetra": "霓虹灯鱼",
        "fish_angelfish": "神仙燕鱼",
        "fish_guppy": "孔雀鱼",
        "fish_bluetang": "蓝倒吊",
        "fish_discus": "七彩神仙",
        "fish_koicarp": "红白锦鲤",
        "fish_yellowtang": "黄金吊",
        "Plant_Vallisneria": "苦草",
        "Plant_CorkscrewVal": "螺旋苦草",
        "Plant_TigerLotus": "红睡莲",
        "Plant_Cabomba": "绿菊花草",
        "Plant_Anubias": "小水榕",
        "Plant_Ludwigia": "红蝴蝶",
        "Plant_Hairgrass": "前景矮草",
        "Prop_CoralReef": "鹿角珊瑚",
        "Prop_SeiryuRock": "圆润青龙石",
        "Prop_Driftwood": "盆景沉木",
        "Prop_FilterBody": "外挂过滤器",
        "Prop_LilyPipes": "玻璃百合管",
        "Tank_GlassBody": "超白缸体",
        "Tank_CabinetStand": "胡桃木底座",
        "Tank_LampFixture": "悬挂灯具",
    }
    # Load real Chinese font so 3D plaques render razor-sharp Chinese inside Blender (no tofu boxes!)
    cjk_font = None
    for fp in (r"C:\Windows\Fonts\msyhbd.ttc", r"C:\Windows\Fonts\simhei.ttf", r"C:\Windows\Fonts\msyh.ttc"):
        if os.path.exists(fp):
            try:
                cjk_font = bpy.data.fonts.load(fp, check_existing=True)
                break
            except Exception:
                pass
    label_mat = bpy.data.materials.new("LP_LabelText")
    lb_nt = label_mat.node_tree
    lb_bsdf = lb_nt.nodes.get("Principled BSDF")
    if lb_bsdf:
        lb_bsdf.inputs["Base Color"].default_value = (0.94, 0.98, 1.0, 1.0)
        if "Emission Color" in lb_bsdf.inputs:
            lb_bsdf.inputs["Emission Color"].default_value = (0.85, 0.95, 1.0, 1.0)
            lb_bsdf.inputs["Emission Strength"].default_value = 0.65

    os.makedirs(os.path.join(BLENDER_DIR, "exports", "assets"), exist_ok=True)
    cols = 5
    for idx, (label, mesh_data, sc, yaw, is_fish) in enumerate(items):
        cn_name = CN_LABELS.get(label, label)
        col_i = idx % cols
        row_i = idx // cols
        px = (col_i - 2.0) * 1.56
        py = -3.8 - row_i * 1.72
        # Pedestal
        po = bpy.data.objects.new(f"展台_{idx+1:02d}_{cn_name}", ped_mesh)
        po.location = (px, py, 0.0)
        col_gal.objects.link(po)
        # Model placed squarely on top of pedestal (Z = 0.164)!
        mo = bpy.data.objects.new(f"{idx+1:02d}_{cn_name}", mesh_data)
        col_gal.objects.link(mo)
        mo.scale = (sc, sc, sc)
        mo.rotation_euler = (0.0, 0.0, yaw)
        bpy.context.view_layer.update()
        _center_on_pedestal(mo, px, py, 0.164, 0.18 if is_fish else 0.0)
        # Clean floating 3D CHINESE plaque text positioned clearly IN FRONT of pedestal base!
        bpy.ops.object.text_add(location=(px, py - 0.66, 0.06), rotation=(math.radians(52), 0.0, 0.0))
        to = bpy.context.active_object
        to.name = f"标签_{idx+1:02d}_{cn_name}"
        to.data.body = cn_name
        if cjk_font:
            to.data.font = cjk_font
        to.data.materials.append(label_mat)
        to.data.align_x = 'CENTER'
        to.data.size = 0.165
        to.data.extrude = 0.008
        for c in list(to.users_collection):
            c.objects.unlink(to)
        col_gal.objects.link(to)
        # Individual GLB export for standalone inspection!
        out_asset = os.path.join(BLENDER_DIR, "exports", "assets", f"{label}.glb")
        orig_loc = mo.location.copy()
        orig_rot = mo.rotation_euler.copy()
        orig_sc = mo.scale.copy()
        mo.location = (0, 0, 0); mo.rotation_euler = (0, 0, 0); mo.scale = (1, 1, 1)
        bpy.ops.object.select_all(action='DESELECT')
        mo.select_set(True)
        bpy.ops.export_scene.gltf(filepath=out_asset, export_format='GLB', use_selection=True, export_apply=True, export_yup=True, export_normals=True, export_attributes=True)
        mo.location = orig_loc; mo.rotation_euler = orig_rot; mo.scale = orig_sc
    print(f"PEDESTAL_GALLERY_BUILT -> {len(items)} standalone models on museum pedestals!")


def main():
    bpy.ops.wm.read_factory_settings(use_empty=False)
    for col in (bpy.data.objects, bpy.data.collections, bpy.data.meshes, bpy.data.materials, bpy.data.cameras, bpy.data.lights, bpy.data.worlds):
        for item in list(col):
            try: col.remove(item)
            except Exception: pass

    scene = bpy.context.scene
    materials = {
        "fish_matte":      create_mat("LP_FishBody", rough=0.45, spec=0.55, coat=0.25),
        "eye_gloss":       create_mat("LP_FishEye",  rough=0.06, spec=0.85, coat=0.80),
        "neon_glow":       create_mat("LP_NeonGlow", rough=0.30, spec=0.60, emit=1.8),
        "fin_translucent": create_mat("LP_FinSilky", rough=0.35, spec=0.55, coat=0.20),
        "aquascape_matte": create_mat("LP_Aquascape", rough=0.82, spec=0.32),
    }

    col_fish = bpy.data.collections.new("01_鱼类阵列")
    col_tank = bpy.data.collections.new("02_水族造景主场景")
    col_studio = bpy.data.collections.new("03_摄影棚灯光")
    col_gal = bpy.data.collections.new("04_独立资产展台")
    for c in (col_fish, col_tank, col_studio, col_gal): scene.collection.children.link(c)

    # 1. Build, Audit & Export ALL 10 Single-Shell Aquarium Fish!
    fish_builders = [
        ("fish_clownfish",  sculpt_clownfish),
        ("fish_betta",      sculpt_betta),
        ("fish_goldfish",   sculpt_goldfish),
        ("fish_neontetra",  sculpt_neon_tetra),
        ("fish_angelfish",  sculpt_angelfish),
        ("fish_guppy",      sculpt_guppy),
        ("fish_bluetang",   sculpt_bluetang),
        ("fish_discus",     sculpt_discus),
        ("fish_koicarp",    sculpt_koicarp),
        ("fish_yellowtang", sculpt_yellowtang),
    ]
    print("\n================ AQUARIUM 10 FISH BLENDER BMESH AUDIT ================")
    fish_objs = []
    for i, (fname, fn) in enumerate(fish_builders):
        mdata = fn(materials)
        rep = audit_fish(mdata)
        print(f"  {fname:<16} V={rep['verts']:>3} T={rep['tris']:>3} Sh={rep['shells']} Chi={rep['chi']} NM={rep['nm']} Flips={rep['flips']} SelfX={rep['self_x']} Sym={rep['sym']:.4f}")
        obj = bpy.data.objects.new(fname, mdata)
        col_fish.objects.link(obj)
        # Export centered at origin (0,0,0) for Godot! (Nose at +Y_BL -> -Z_Godot!)
        obj.location = (0, 0, 0)
        obj.rotation_euler = (0, 0, 0)
        export_single_glb([obj], f"{fname}.glb")
        # Then place sideways in Blender inspection lineup so side silhouettes are 100% readable!
        obj.location = ((i - 4.5) * 1.05, -2.6, 0.75)
        obj.rotation_euler = (0, 0, math.radians(-78))
        fish_objs.append(obj)

    # 2. Build & Export Complete Modular Aquascape Assets (every part separate & replaceable!)
    sand_m = build_sand_bed(materials)
    sand_o = bpy.data.objects.new("Aquarium_Sand", sand_m); col_tank.objects.link(sand_o)
    export_single_glb([sand_o], "aquarium_sand.glb")

    cab_m = build_tank_cabinet(materials)
    cab_o = bpy.data.objects.new("Aquarium_Cabinet", cab_m); col_tank.objects.link(cab_o)
    export_single_glb([cab_o], "aquarium_cabinet.glb")

    lamp_m = build_tank_lamp(materials)
    lamp_o = bpy.data.objects.new("Aquarium_Lamp", lamp_m); col_tank.objects.link(lamp_o)
    export_single_glb([lamp_o], "aquarium_lamp.glb")

    glass_m = build_tank_glass_body(materials)
    glass_o = bpy.data.objects.new("Aquarium_Glass_Body", glass_m); col_tank.objects.link(glass_o)
    glass_o.hide_render = True
    export_single_glb([glass_o], "aquarium_glass_body.glb")

    wood_m, plants_m, corals_m = build_driftwood_and_plants(materials)
    wood_o = bpy.data.objects.new("Aquascape_Driftwood", wood_m); col_tank.objects.link(wood_o)
    plants_o = bpy.data.objects.new("Aquascape_Plants", plants_m); col_tank.objects.link(plants_o)
    corals_o = bpy.data.objects.new("Aquascape_Corals", corals_m); col_tank.objects.link(corals_o)
    export_single_glb([wood_o], "aquascape_driftwood.glb")
    export_single_glb([plants_o], "aquascape_plants.glb")
    export_single_glb([corals_o], "aquascape_corals.glb")

    fbody_m, fpipes_m = build_aquarium_filter(materials)
    fbody_o = bpy.data.objects.new("Aquarium_Filter_Body", fbody_m); col_tank.objects.link(fbody_o)
    fpipes_o = bpy.data.objects.new("Aquarium_Filter_Pipes", fpipes_m); col_tank.objects.link(fpipes_o)
    export_single_glb([fbody_o], "aquarium_filter_body.glb")
    export_single_glb([fpipes_o], "aquarium_filter_pipes.glb")

    # 5 Iwagumi Seiryu Chiseled Rocks arranged cleanly in Golden Ratio!
    rock_specs = [
        ("Rock_Oyaishi_Main",  (-0.92,  0.22, 0.14), (1.35, 1.05, 1.55), ( 0.34, -0.10),  15.0, 11),
        ("Rock_Fukuishi_Right",( 0.96,  0.14, 0.12), (1.15, 0.95, 1.18), (-0.30, -0.12), -28.0, 27),
        ("Rock_Soeishi_Left",  (-0.48, -0.22, 0.08), (0.82, 0.75, 0.68), ( 0.22,  0.14),  42.0, 43),
        ("Rock_Soeishi_Right", ( 0.56, -0.26, 0.07), (0.76, 0.68, 0.58), (-0.24,  0.10), -55.0, 59),
        ("Rock_Center_Slate",  ( 0.06,  0.34, 0.09), (0.92, 0.72, 0.48), ( 0.18, -0.16),  12.0, 73),
    ]
    rock_objs = []
    for rname, loc, sc, lean, yaw, sd in rock_specs:
        rm = build_chiseled_seiryu_rock(f"Mesh_{rname}", materials, seed=sd, scale_xyz=sc, lean=lean)
        ro = bpy.data.objects.new(rname, rm); col_tank.objects.link(ro)
        ro.location = loc; ro.rotation_euler = (0, 0, math.radians(yaw))
        rock_objs.append(ro)
    export_single_glb(rock_objs, "aquascape_rocks.glb")

    # Studio Lights & Camera for Blender Fish Preview Render!
    wd = bpy.data.worlds.new("Aqua_Studio"); scene.world = wd
    bg = wd.node_tree.nodes.get("Background")
    if bg: bg.inputs["Color"].default_value = (0.07, 0.16, 0.24, 1.0); bg.inputs["Strength"].default_value = 0.85

    ld = bpy.data.lights.new("Sun", 'SUN'); ld.energy = 3.2; ld.color = (1.0, 0.97, 0.92)
    lo = bpy.data.objects.new("Sun", ld); lo.rotation_euler = (math.radians(42), math.radians(15), math.radians(30))
    col_studio.objects.link(lo)

    cd = bpy.data.cameras.new("Cam_Fish"); cd.lens = 48.0
    cam = bpy.data.objects.new("Cam_Fish", cd); col_studio.objects.link(cam)
    scene.camera = cam

    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)

    # Build 25-Pedestal Independent Asset Showcase Gallery (10 Fish + 7 Plants + 8 Props/Tank/Hardware!)
    mat_dict_lp = {"matte": materials["aquascape_matte"], "eye": materials["eye_gloss"], "ivory": materials["aquascape_matte"], "cloud": materials["aquascape_matte"]}
    build_asset_pedestal_gallery(col_gal, materials, fish_builders, mat_dict_lp, rock_objs[0].data, wood_m, corals_m, fbody_m, fpipes_m, glass_m, cab_m, lamp_m)
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)

    # Render crisp Blender preview of all 5 fish + Aquascape interior + 18-Pedestal Asset Gallery!
    scene.render.engine = 'BLENDER_EEVEE'
    scene.render.image_settings.file_format = 'PNG'
    scene.view_settings.view_transform = 'AgX'
    scene.render.resolution_x = 1280; scene.render.resolution_y = 520

    col_tank.hide_render = True; col_gal.hide_render = True
    cam.location = Vector((0.0, -8.8, 1.05))
    cam.rotation_euler = (Vector((0.0, -2.6, 0.72)) - cam.location).to_track_quat('-Z', 'Y').to_euler()
    scene.render.filepath = os.path.join(RENDER_DIR, "blender_5_fish_lineup.png")
    bpy.ops.render.render(write_still=True)

    col_fish.hide_render = True; col_tank.hide_render = False; col_gal.hide_render = True
    scene.render.resolution_x = 1280; scene.render.resolution_y = 720
    cam.location = Vector((2.8, -3.9, 1.75))
    cam.rotation_euler = (Vector((0.0, 0.0, 0.55)) - cam.location).to_track_quat('-Z', 'Y').to_euler()
    scene.render.filepath = os.path.join(RENDER_DIR, "blender_aquascape_preview.png")
    bpy.ops.render.render(write_still=True)

    col_fish.hide_render = True; col_tank.hide_render = True; col_gal.hide_render = False
    scene.render.resolution_x = 1600; scene.render.resolution_y = 1120
    cam.location = Vector((0.0, -18.8, 9.2))
    cam.rotation_euler = (Vector((0.0, -7.2, 0.20)) - cam.location).to_track_quat('-Z', 'Y').to_euler()
    scene.render.filepath = os.path.join(RENDER_DIR, "blender_asset_pedestal_gallery.png")
    bpy.ops.render.render(write_still=True)

    print("AQUARIUM_ASSETS_BUILT_AND_RENDERED ->", BLEND_PATH)

if __name__ == "__main__":
    main()
