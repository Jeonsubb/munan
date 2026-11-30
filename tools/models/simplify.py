#!/usr/bin/env python3
"""추출된 삼각형(npz)을 분류, 좌석 상자 치환, 정점 클러스터링으로 경량화한다.
사용법: python3 -I simplify.py <venues.json> <venue_id> <input.npz> <out_dir>
out_dir 에 meta.json, mesh.bin, seats.json(좌석 상자를 만든 경우)을 쓴다.
"""
import sys, json, os, math
import numpy as np

GROUPS = ['seats', 'aisles', 'stairs', 'fences', 'stage', 'roof', 'floor', 'nature', 'other']

def node_paths(parent, names):
    n = len(parent); paths = [''] * n
    for i in range(n):       # 부모의 인덱스가 자식보다 작다고 가정하지 않고 필요할 때 계산
        pass
    done = [False] * n
    for i in range(n):
        chain = []; k = i
        while k >= 0 and not done[k]:
            chain.append(k); k = parent[k]
        base = paths[k] if k >= 0 else ''
        for c in reversed(chain):
            base = base + '/' + names[c]; paths[c] = base; done[c] = True
    return paths

def cluster(tri, key_extra, g):
    """tri: (N,3,3) float64, key_extra: (N,) int (재질 인덱스). 반환: verts, vkey_extra, faces(M,3), face_src(M,)"""
    if len(tri) == 0:
        return np.zeros((0, 3)), np.zeros(0, dtype=np.int64), np.zeros((0, 3), dtype=np.int64), np.zeros(0, dtype=np.int64)
    P = tri.reshape(-1, 3)
    cell = np.floor(P / g).astype(np.int64)
    cell -= cell.min(axis=0)
    dims = cell.max(axis=0) + 1
    k = (cell[:, 0] * dims[1] + cell[:, 1]) * dims[2] + cell[:, 2]
    k = k * (int(key_extra.max()) + 1) + np.repeat(key_extra, 3)
    uk, inv = np.unique(k, return_inverse=True)
    cnt = np.bincount(inv).astype(np.float64)
    V = np.stack([np.bincount(inv, weights=P[:, a]) / cnt for a in range(3)], axis=1)
    F = inv.reshape(-1, 3)
    ok = (F[:, 0] != F[:, 1]) & (F[:, 1] != F[:, 2]) & (F[:, 0] != F[:, 2])
    src = np.flatnonzero(ok); F = F[ok]
    S = np.sort(F, axis=1)
    fk = (S[:, 0] * len(uk) + S[:, 1]) * len(uk) + S[:, 2]
    _, first = np.unique(fk, return_index=True)
    first.sort()
    F = F[first]; src = src[first]
    vext = np.zeros(len(uk), dtype=np.int64); vext[inv] = np.repeat(key_extra, 3)
    return V, vext, F, src

def min_area_rect(xz):
    best = None
    for deg in range(0, 90, 5):
        a = math.radians(deg); c, s = math.cos(a), math.sin(a)
        u = xz[:, 0] * c + xz[:, 1] * s; v = -xz[:, 0] * s + xz[:, 1] * c
        area = (u.max() - u.min()) * (v.max() - v.min())
        if best is None or area < best[0]:
            best = (area, a, u.min(), u.max(), v.min(), v.max())
    return best[1:]

def main():
    cfg_all = json.load(open(sys.argv[1])); vid = sys.argv[2]; cfg = cfg_all[vid]
    z = np.load(sys.argv[3]); out = sys.argv[4]; os.makedirs(out, exist_ok=True)
    meta = json.loads(str(z['meta']))
    tri = z['tri'].astype(np.float64); tm = z['tri_mat'].astype(np.int64); ti = z['tri_inst'].astype(np.int64)
    inst_node = z['inst_node'].astype(np.int64); parent = z['node_parent'].astype(np.int64)
    names = meta['node_names']; mats = meta['materials']
    src_tris = len(tri)
    report = {'sourceTriangles': int(src_tris)}

    # 1) 영역 잘라내기 (원본 좌표, 미터, Y-up)
    if 'crop' in cfg:
        c = cfg['crop']; cen = tri.mean(axis=1)
        keep = (cen[:, 0] >= c['xmin']) & (cen[:, 0] <= c['xmax']) & (cen[:, 2] >= c['zmin']) & (cen[:, 2] <= c['zmax'])
        report['croppedTriangles'] = int((~keep).sum())
        tri, tm, ti = tri[keep], tm[keep], ti[keep]

    # 2) 분류
    paths = node_paths(parent, names)
    inst_path = [paths[n] for n in inst_node]
    grp = np.full(len(tri), -1, dtype=np.int64)
    gid = {g: i for i, g in enumerate(GROUPS)}; DROP = 99
    rule_hits = []
    for rule in cfg.get('rules', []):
        target = DROP if rule['group'] == 'drop' else gid[rule['group']]
        m = np.zeros(len(tri), dtype=bool)
        if 'materials' in rule:
            sel = [i for i, mm in enumerate(mats) if any(p in mm['name'] for p in rule['materials'])]
            m |= np.isin(tm, sel)
        if 'nodes' in rule:
            sel = np.array([any(p in ip for p in rule['nodes']) for ip in inst_path], dtype=bool)
            m |= sel[ti]
        m &= (grp == -1)
        grp[m] = target
        rule_hits.append({'group': rule['group'], 'materials': rule.get('materials'), 'nodes': rule.get('nodes'), 'triangles': int(m.sum())})
    grp[grp == -1] = gid['other']
    if 'roof_cut_y' in cfg:
        cutg = [gid[g] for g in cfg.get('roof_cut_groups', ['other'])]
        m = np.isin(grp, cutg) & (tri[:, :, 1].min(axis=1) >= cfg['roof_cut_y'])
        grp[m] = gid['roof']
        rule_hits.append({'group': 'roof', 'rule': f"min y >= {cfg['roof_cut_y']} (원본 좌표) 인 삼각형", 'triangles': int(m.sum())})
    keep = grp != DROP
    report['droppedTriangles'] = int((~keep).sum())
    tri, tm, ti, grp = tri[keep], tm[keep], ti[keep], grp[keep]
    report['rules'] = rule_hits

    # 3) 좌표 이동: XZ 경계 상자 중심 -> 원점, 바닥 -> y=0
    P = tri.reshape(-1, 3)
    bmin, bmax = P.min(axis=0), P.max(axis=0)
    shift = np.array([-(bmin[0] + bmax[0]) / 2, -cfg['floor_y'], -(bmin[2] + bmax[2]) / 2])
    tri = tri + shift
    report['transform'] = {'unitScale': meta['unit_scale'], 'axis': meta['axis_note'],
                           'translation': shift.round(4).tolist(),
                           'note': '최종 좌표 = (원본 좌표 x 단위 스케일, 축 변환 적용) + translation. 미터, Y-up.'}

    # 3-1) 변환 후 좌표 기준의 영역 규칙: 상자 안에 완전히 들어가는 삼각형의 그룹을 바꾼다
    for pr in cfg.get('post_rules', []):
        bx = pr['box']; src_g = [gid[g] for g in pr.get('from', ['other'])]
        lo3 = tri.min(axis=1); hi3 = tri.max(axis=1)
        m = np.isin(grp, src_g) & (lo3 >= np.array(bx[:3])).all(axis=1) & (hi3 <= np.array(bx[3:])).all(axis=1)
        grp[m] = gid[pr['group']]
        rule_hits.append({'group': pr['group'], 'rule': f"변환 후 좌표의 상자 {bx} 안에 완전히 포함되는 삼각형", 'triangles': int(m.sum())})

    # 4) 좌석 상자 치환
    box_tris, box_mat, seats = [], [], []
    sb = cfg.get('seat_boxes')
    if sb:
        ninst = len(inst_node); nn = len(parent)
        seat_tri = grp == gid['seats']
        imn = np.full((ninst, 3), np.inf); imx = np.full((ninst, 3), -np.inf)
        np.minimum.at(imn, ti, tri.min(axis=1)); np.maximum.at(imx, ti, tri.max(axis=1))
        nmn = np.full((nn, 3), np.inf); nmx = np.full((nn, 3), -np.inf)
        np.minimum.at(nmn, inst_node, imn); np.maximum.at(nmx, inst_node, imx)
        depth = np.zeros(nn, dtype=np.int64)
        order = []
        kids = [[] for _ in range(nn)]
        for i, p in enumerate(parent):
            if p >= 0: kids[p].append(i)
        st = [i for i in range(nn) if parent[i] < 0]
        while st:
            k = st.pop(); order.append(k); st.extend(kids[k])
        for k in reversed(order):
            p = parent[k]
            if p >= 0:
                nmn[p] = np.minimum(nmn[p], nmn[k]); nmx[p] = np.maximum(nmx[p], nmx[k])
        mxz, my = sb.get('max_xz', 1.1), sb.get('max_y', 1.4)
        seat_inst = np.unique(ti[seat_tri])
        unit_of_node = {}
        for ii in seat_inst:
            n = inst_node[ii]
            d = imx[ii] - imn[ii]
            if max(d[0], d[2]) > mxz or d[1] > my:
                continue
            best = -1
            dn = nmx[n] - nmn[n]
            if max(dn[0], dn[2]) <= mxz and dn[1] <= my:
                best = n
                while parent[best] >= 0:
                    p = parent[best]; d = nmx[p] - nmn[p]
                    if max(d[0], d[2]) > mxz or d[1] > my: break
                    best = p
            unit_of_node[ii] = best if best >= 0 else -(ii + 2)   # 노드 단위로 묶지 못하면 인스턴스 단독
        # 노드 -> 단위 노드 매핑을 모든 인스턴스에 전파
        unit_nodes = set(u for u in unit_of_node.values() if u >= 0)
        node_unit = np.full(nn, -1, dtype=np.int64)
        for k in order:
            if k in unit_nodes: node_unit[k] = k
            elif parent[k] >= 0 and node_unit[parent[k]] >= 0: node_unit[k] = node_unit[parent[k]]
        tri_unit = node_unit[inst_node[ti]]
        solo = {ii: u for ii, u in unit_of_node.items() if u < 0}
        if solo:
            inst_solo = np.full(ninst, -1, dtype=np.int64)
            for ii, u in solo.items(): inst_solo[ii] = u
            m = (tri_unit < 0) & (inst_solo[ti] != -1)
            tri_unit[m] = inst_solo[ti][m]
        in_unit = tri_unit != -1
        idx = np.flatnonzero(in_unit)
        o = idx[np.argsort(tri_unit[idx], kind='stable')]
        us = tri_unit[o]
        starts = np.flatnonzero(np.r_[True, us[1:] != us[:-1]]); ends = np.r_[starts[1:], len(o)]
        min_h = sb.get('min_size', 0.2)
        replaced = np.zeros(len(tri), dtype=bool)
        for s, e in zip(starts, ends):
            sel = o[s:e]
            if len(sel) == 0: continue
            pts = tri[sel].reshape(-1, 3)
            if len(pts) > 600: pts_s = pts[:: len(pts) // 300]
            else: pts_s = pts
            a, u0, u1, v0, v1 = min_area_rect(pts_s[:, [0, 2]])
            y0, y1 = pts[:, 1].min(), pts[:, 1].max()
            if max(u1 - u0, v1 - v0) < min_h or (y1 - y0) < 0.1:
                continue
            c, sn = math.cos(a), math.sin(a)
            def w(u, v, y): return [u * c - v * sn, y, u * sn + v * c]
            corners = np.array([w(u0, v0, y0), w(u1, v0, y0), w(u1, v1, y0), w(u0, v1, y0),
                                w(u0, v0, y1), w(u1, v0, y1), w(u1, v1, y1), w(u0, v1, y1)])
            faces = [(4, 5, 6), (4, 6, 7), (0, 1, 5), (0, 5, 4), (1, 2, 6), (1, 6, 5), (2, 3, 7), (2, 7, 6), (3, 0, 4), (3, 4, 7)]
            smask = seat_tri[sel]
            mm = tm[sel][smask] if smask.any() else tm[sel]
            mat = int(np.bincount(mm).argmax())
            box_tris.append(corners); box_mat.append(mat)
            cu, cv = (u0 + u1) / 2, (v0 + v1) / 2
            ctr = w(cu, cv, (y0 + y1) / 2)
            seats.append({'x': round(ctr[0], 3), 'y': round(float(y0), 3), 'z': round(ctr[2], 3), 'top': round(float(y1), 3),
                          'yawDeg': round(math.degrees(a), 1), 'w': round(float(u1 - u0), 3), 'd': round(float(v1 - v0), 3)})
            replaced[sel] = True
        report['seatBoxes'] = {'count': len(seats), 'replacedTriangles': int(replaced.sum()),
                               'limits': {'max_xz': mxz, 'max_y': my},
                               'note': '노드 계층에서 좌석 재질을 포함하고 크기가 한도 이내인 가장 큰 상위 노드를 좌석 1개로 간주하고, 그 하위 삼각형 전체를 방향 맞춘 상자 1개(윗면과 옆면 4개, 삼각형 10개)로 치환했다. 원본의 좌석 형상(등받이 등)은 남지 않는다.'}
        keepm = ~replaced
        tri, tm, ti, grp = tri[keepm], tm[keepm], ti[keepm], grp[keepm]
    nbox = 10 * len(box_tris)

    # 5) 클러스터링: 예산에 맞는 격자 크기 탐색
    budget = cfg.get('target_triangles', 300000) - nbox
    factors = {g: 1.0 for g in GROUPS}; factors.update(cfg.get('grid_factors', {}))
    def run(base):
        res = {}; total = 0
        for g in GROUPS:
            m = grp == gid[g]
            if not m.any(): continue
            V, vext, F, src = cluster(tri[m], tm[m], base * factors[g])
            res[g] = (V, vext, F); total += len(F)
        return res, total
    lo, hi = cfg.get('min_grid', 0.04), 2.0
    res, total = run(lo)
    base = lo
    if total > budget:
        for _ in range(12):
            mid = math.sqrt(lo * hi)
            r, t = run(mid)
            if t > budget: lo = mid
            else: hi = mid; res, total, base = r, t, mid
    report['grid'] = {'base': round(base, 4), 'factors': {g: factors[g] for g in res}}

    # 6) 출력
    blobs = []; off = 0; meshes = []
    def emit(name, V, F, vcol_mat):
        nonlocal off
        if len(F) == 0: return
        used = np.unique(F); remap = np.full(len(V), -1, dtype=np.int64); remap[used] = np.arange(len(used))
        V = V[used]; vcol_mat = vcol_mat[used]; F = remap[F]
        T = V[F]
        n = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); area2 = np.linalg.norm(n, axis=1)
        unit = n / np.maximum(area2, 1e-12)[:, None]
        shade_t = 0.42 + 0.43 * np.abs(unit[:, 1]) + 0.15 * np.abs(unit[:, 0])
        VN = np.zeros_like(V); sw = np.zeros(len(V)); ss = np.zeros(len(V))
        for k in range(3):
            np.add.at(VN, F[:, k], n); np.add.at(sw, F[:, k], area2); np.add.at(ss, F[:, k], area2 * shade_t)
        ln = np.linalg.norm(VN, axis=1); VN = np.where(ln[:, None] > 1e-12, VN / np.maximum(ln, 1e-12)[:, None], np.array([0, 1, 0]))
        shade = np.where(sw > 0, ss / np.maximum(sw, 1e-12), 0.8)
        base_col = np.array([mats[i]['color'][:3] for i in range(len(mats))])
        if 'color_overrides' in cfg:
            for i, mm in enumerate(mats):
                for pat, col in cfg['color_overrides'].items():
                    if pat in mm['name']: base_col[i] = col
        col = base_col[vcol_mat]
        if name in cfg.get('group_colors', {}):
            col = np.tile(np.array(cfg['group_colors'][name], dtype=np.float64), (len(V), 1))
        C = np.clip(col * shade[:, None], 0, 1)
        arrs = [V.astype('<f4'), VN.astype('<f4'), C.astype('<f4'), F.astype('<u4')]
        m = {'name': name, 'vertexCount': int(len(V)), 'triangleCount': int(len(F)), 'offsets': [], 'bbox': [V.min(0).round(3).tolist(), V.max(0).round(3).tolist()]}
        for a in arrs:
            b = a.tobytes(); m['offsets'].append([off, len(b)]); blobs.append(b); off += len(b)
        meshes.append(m)
    for g in GROUPS:
        V, vext, F = res.get(g, (np.zeros((0, 3)), np.zeros(0, dtype=np.int64), np.zeros((0, 3), dtype=np.int64)))
        if g == 'seats' and nbox:
            # 상자 1개 = 정점 12개(옆면 공유 8개 + 윗면 전용 4개), 삼각형 10개
            C8 = np.stack(box_tris)                              # (B, 8, 3)
            bv = np.concatenate([C8, C8[:, 4:8]], axis=1).reshape(-1, 3)
            tmpl = np.array([(8, 9, 10), (8, 10, 11), (0, 1, 5), (0, 5, 4), (1, 2, 6), (1, 6, 5), (2, 3, 7), (2, 7, 6), (3, 0, 4), (3, 4, 7)])
            bf = (tmpl[None, :, :] + (np.arange(len(C8)) * 12)[:, None, None]).reshape(-1, 3) + len(V)
            V = np.concatenate([V, bv]); vext = np.concatenate([vext, np.repeat(np.array(box_mat, dtype=np.int64), 12)]); F = np.concatenate([F, bf])
        emit(g, V, F, vext)
    with open(os.path.join(out, 'mesh.bin'), 'wb') as f:
        for b in blobs: f.write(b)
    allmin = np.min([m['bbox'][0] for m in meshes], axis=0); allmax = np.max([m['bbox'][1] for m in meshes], axis=0)
    report.update({'id': vid, 'meshes': meshes, 'triangles': int(sum(m['triangleCount'] for m in meshes)),
                   'bbox': {'min': allmin.round(3).tolist(), 'max': allmax.round(3).tolist()},
                   'bboxWithoutRoof': {'min': np.min([m['bbox'][0] for m in meshes if m['name'] != 'roof'], axis=0).round(3).tolist(),
                                       'max': np.max([m['bbox'][1] for m in meshes if m['name'] != 'roof'], axis=0).round(3).tolist()},
                   'render': cfg.get('render', {}), 'source': cfg.get('source', {})})
    json.dump(report, open(os.path.join(out, 'meta.json'), 'w'), ensure_ascii=False, indent=1)
    if seats:
        json.dump({'note': '좌석 상자의 중심(x, z), 바닥 높이 y, 윗면 높이 top (미터, 변환 후 좌표). 모델의 노드 계층에서 기계적으로 추출한 값이며 실제 좌석 번호나 휠체어석 여부와는 대응되지 않는다.',
                   'count': len(seats), 'seats': seats}, open(os.path.join(out, 'seats.json'), 'w'), ensure_ascii=False)
    print(vid, 'src', src_tris, '->', report['triangles'], 'grid', report['grid'], 'boxes', len(seats),
          {m['name']: m['triangleCount'] for m in meshes}, 'bbox', report['bbox'])

if __name__ == '__main__':
    main()
