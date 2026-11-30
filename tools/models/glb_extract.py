#!/usr/bin/env python3
"""glTF 2.0 바이너리(.glb) 파서 (Draco 미지원).
사용법: python3 -I glb_extract.py <input.glb> <output.npz>
출력 좌표계: glTF 그대로(미터, Y-up). 노드 변환을 모두 적용한 월드 좌표 삼각형을 저장한다.
"""
import sys, json, struct, io, time
import numpy as np

CT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NC = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}

def quat_to_mat(q):
    x, y, z, w = q
    return np.array([[1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)],
                     [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)],
                     [2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)]])

def main():
    src, out = sys.argv[1], sys.argv[2]
    t0 = time.time()
    data = open(src, 'rb').read()
    magic, ver, length = struct.unpack_from('<III', data, 0)
    assert magic == 0x46546C67 and ver == 2
    clen, ctype = struct.unpack_from('<II', data, 12)
    j = json.loads(data[20:20+clen])
    boff = 20 + clen
    blen, btype = struct.unpack_from('<II', data, boff)
    bin_ = memoryview(data)[boff+8: boff+8+blen]
    assert not (j.get('extensionsRequired') or [])
    bvs, accs = j.get('bufferViews', []), j.get('accessors', [])

    def accessor(i):
        a = accs[i]; bv = bvs[a['bufferView']]
        dt = np.dtype(CT[a['componentType']]); nc = NC[a['type']]
        off = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
        stride = bv.get('byteStride') or dt.itemsize * nc
        if stride == dt.itemsize * nc:
            arr = np.frombuffer(bin_, dtype=dt, count=a['count'] * nc, offset=off).reshape(a['count'], nc)
        else:
            raw = np.frombuffer(bin_, dtype=np.uint8, count=stride * (a['count'] - 1) + dt.itemsize * nc, offset=off)
            idx = (np.arange(a['count'])[:, None] * stride + np.arange(dt.itemsize * nc)[None, :])
            arr = raw[idx].copy().view(dt).reshape(a['count'], nc)
        return arr

    nodes = j.get('nodes', [])
    n = len(nodes)
    parent = np.full(n, -1, dtype=np.int32)
    for i, nd in enumerate(nodes):
        for c in nd.get('children', []):
            parent[c] = i
    local = []
    for nd in nodes:
        if 'matrix' in nd:
            m = np.array(nd['matrix'], dtype=np.float64).reshape(4, 4).T
        else:
            m = np.eye(4)
            s = nd.get('scale', [1, 1, 1]); r = nd.get('rotation', [0, 0, 0, 1]); t = nd.get('translation', [0, 0, 0])
            m[:3, :3] = quat_to_mat(r) @ np.diag(s)
            m[:3, 3] = t
        local.append(m)
    world = [None] * n
    def get_world(i):
        chain = []
        k = i
        while k >= 0 and world[k] is None:
            chain.append(k); k = parent[k]
        for c in reversed(chain):
            world[c] = local[c] if parent[c] < 0 else world[parent[c]] @ local[c]
        return world[i]

    tris, tri_mat, tri_node = [], [], []
    mesh_cache = {}
    scene_nodes = set()
    def walk(roots):
        st = list(roots)
        while st:
            k = st.pop(); scene_nodes.add(k); st.extend(nodes[k].get('children', []))
    walk(j['scenes'][j.get('scene', 0)]['nodes'])
    for i in sorted(scene_nodes):
        nd = nodes[i]
        if 'mesh' not in nd:
            continue
        w = get_world(i)
        mi = nd['mesh']
        if mi not in mesh_cache:
            prims = []
            for pr in j['meshes'][mi]['primitives']:
                if pr.get('mode', 4) != 4 or 'POSITION' not in pr['attributes']:
                    continue
                pos = accessor(pr['attributes']['POSITION']).astype(np.float64)
                if 'indices' in pr:
                    idx = accessor(pr['indices']).astype(np.int64).reshape(-1)
                else:
                    idx = np.arange(len(pos), dtype=np.int64)
                idx = idx[: (len(idx) // 3) * 3].reshape(-1, 3)
                prims.append((pos, idx, pr.get('material', -1)))
            mesh_cache[mi] = prims
        for pos, idx, mat in mesh_cache[mi]:
            wp = pos @ w[:3, :3].T + w[:3, 3]
            t = wp[idx].astype(np.float32)
            tris.append(t)
            tri_mat.append(np.full(len(t), mat, dtype=np.int32))
            tri_node.append(np.full(len(t), i, dtype=np.int32))
    tri = np.concatenate(tris); tri_mat = np.concatenate(tri_mat); tri_node = np.concatenate(tri_node)

    def image_avg(ii):
        try:
            from PIL import Image
            im = j['images'][ii]
            bv = bvs[im['bufferView']]
            off = bv.get('byteOffset', 0)
            pil = Image.open(io.BytesIO(bytes(bin_[off: off + bv['byteLength']]))).convert('RGB').resize((8, 8))
            a = np.asarray(pil, dtype=np.float64).reshape(-1, 3).mean(axis=0) / 255.0
            return [float(a[0]), float(a[1]), float(a[2])]
        except Exception:
            return None
    mats = []
    for m in j.get('materials', []):
        color, kind = None, 'default'
        pbr = m.get('pbrMetallicRoughness', {})
        sg = (m.get('extensions') or {}).get('KHR_materials_pbrSpecularGlossiness', {})
        factor = pbr.get('baseColorFactor') or sg.get('diffuseFactor')
        tex = pbr.get('baseColorTexture') or sg.get('diffuseTexture')
        if tex is not None:
            src_i = j['textures'][tex['index']].get('source')
            avg = image_avg(src_i) if src_i is not None else None
            if avg:
                f = factor or [1, 1, 1, 1]
                color = [avg[0]*f[0], avg[1]*f[1], avg[2]*f[2], f[3] if len(f) > 3 else 1.0]; kind = 'texture-average'
        if color is None and factor:
            color = list(factor) + ([1.0] if len(factor) == 3 else []); kind = 'color'
        if color is None:
            color = [0.7, 0.7, 0.7, 1.0]
        mats.append({'name': m.get('name', ''), 'color': color, 'colorSource': kind,
                     'transparency': None, 'alphaMode': m.get('alphaMode')})
    mats.append({'name': '__none__', 'color': [0.7, 0.7, 0.7, 1.0], 'colorSource': 'default', 'transparency': None})
    tri_mat[tri_mat < 0] = len(mats) - 1
    np.savez(out, tri=tri, tri_mat=tri_mat, tri_inst=tri_node, inst_node=np.arange(n, dtype=np.int32),
             node_parent=parent,
             meta=json.dumps({'node_names': [nd.get('name', '') for nd in nodes], 'materials': mats,
                              'unit_scale': 1.0, 'up_axis': 'Y_UP', 'axis_note': 'none',
                              'generator': j.get('asset', {}).get('generator')}))
    p = tri.reshape(-1, 3)
    print(f'[saved] {src.split("/")[-1]} triangles={len(tri)} materials={len(mats)} bbox_min={p.min(0)} bbox_max={p.max(0)} t={time.time()-t0:.1f}s')

if __name__ == '__main__':
    main()
