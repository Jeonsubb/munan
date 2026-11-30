#!/usr/bin/env python3
"""SketchUp COLLADA(.dae) 스트리밍 파서.
사용법: python3 -I dae_extract.py <input.dae> <texture_dir> <output.npz>
출력 좌표계: 미터, Y-up (원본이 Z_UP이면 (x, y, z) -> (x, z, -y) 로 변환).
"""
import sys, os, json, time
import xml.etree.ElementTree as ET
import numpy as np

NS = '{http://www.collada.org/2005/11/COLLADASchema}'

def main():
    src, texdir, out = sys.argv[1], sys.argv[2], sys.argv[3]
    t0 = time.time()
    unit = 1.0
    up = 'Y_UP'
    node_parent, node_name, node_local = [], [], []
    stack = []
    inst = []            # (node_idx, geom_id, {symbol: material_id})
    by_geom = {}
    world = None
    tris, tri_mat, tri_inst = [], [], []
    mat_index = {}       # material id -> index
    materials = {}       # id -> name
    mat_effect = {}      # material id -> effect id
    effects = {}         # effect id -> {'color':[...]} or {'image': image_id}
    images = {}          # image id -> path
    in_scene = False
    ngeom = 0
    for ev, el in ET.iterparse(src, events=('start', 'end')):
        tag = el.tag[len(NS):] if el.tag.startswith(NS) else el.tag
        if ev == 'start':
            if tag == 'visual_scene':
                in_scene = True
            elif tag == 'node' and in_scene:
                idx = len(node_parent)
                node_parent.append(stack[-1] if stack else -1)
                node_name.append(el.get('name') or '')
                node_local.append(None)
                stack.append(idx)
            continue
        # end events
        if tag == 'unit':
            unit = float(el.get('meter', '1'))
        elif tag == 'up_axis':
            up = (el.text or 'Y_UP').strip()
        elif tag == 'matrix' and in_scene and stack:
            node_local[stack[-1]] = np.array(el.text.split(), dtype=np.float64).reshape(4, 4)
        elif tag == 'instance_geometry' and in_scene:
            gid = el.get('url')[1:]
            binds = {}
            for im in el.iter(NS + 'instance_material'):
                binds[im.get('symbol')] = im.get('target')[1:]
            i = len(inst)
            inst.append((stack[-1], gid, binds))
            by_geom.setdefault(gid, []).append(i)
            el.clear()
        elif tag == 'node' and in_scene:
            stack.pop()
            el.clear()
        elif tag == 'visual_scene':
            in_scene = False
            n = len(node_parent)
            world = np.zeros((n, 4, 4))
            for i in range(n):
                m = node_local[i] if node_local[i] is not None else np.eye(4)
                world[i] = m if node_parent[i] < 0 else world[node_parent[i]] @ m
            print(f'[scene] nodes={n} instances={len(inst)} t={time.time()-t0:.1f}s', flush=True)
        elif tag == 'geometry':
            gid = el.get('id')
            mesh = el.find(NS + 'mesh')
            if mesh is not None and gid in by_geom:
                sources = {}
                for s in mesh.findall(NS + 'source'):
                    fa = s.find(NS + 'float_array')
                    if fa is None or not fa.text:
                        continue
                    acc = s.find(f'{NS}technique_common/{NS}accessor')
                    stride = int(acc.get('stride', '3')) if acc is not None else 3
                    sources[s.get('id')] = (fa.text, stride)
                vmap = {}
                for v in mesh.findall(NS + 'vertices'):
                    for inp in v.findall(NS + 'input'):
                        if inp.get('semantic') == 'POSITION':
                            vmap[v.get('id')] = inp.get('source')[1:]
                pos_cache = {}
                for tr in mesh.findall(NS + 'triangles'):
                    inputs = tr.findall(NS + 'input')
                    nstride = max(int(i.get('offset', '0')) for i in inputs) + 1
                    voff, vsrc = 0, None
                    for i in inputs:
                        if i.get('semantic') == 'VERTEX':
                            voff = int(i.get('offset', '0')); vsrc = i.get('source')[1:]
                    p = tr.find(NS + 'p')
                    if vsrc is None or p is None or not p.text:
                        continue
                    sid = vmap.get(vsrc, vsrc)
                    if sid not in sources:
                        continue
                    if sid not in pos_cache:
                        text, stride = sources[sid]
                        pos_cache[sid] = np.array(text.split(), dtype=np.float64).reshape(-1, stride)[:, :3]
                    pos = pos_cache[sid]
                    idx = np.array(p.text.split(), dtype=np.int64).reshape(-1, nstride)[:, voff]
                    idx = idx[: (len(idx) // 3) * 3].reshape(-1, 3)
                    if len(idx) == 0:
                        continue
                    sym = tr.get('material')
                    for ii in by_geom[gid]:
                        nidx, _, binds = inst[ii]
                        mid = binds.get(sym, sym or '__none__')
                        mi = mat_index.setdefault(mid, len(mat_index))
                        w = world[nidx]
                        wp = pos @ w[:3, :3].T + w[:3, 3]
                        t = wp[idx].astype(np.float32)
                        tris.append(t)
                        tri_mat.append(np.full(len(t), mi, dtype=np.int32))
                        tri_inst.append(np.full(len(t), ii, dtype=np.int32))
            ngeom += 1
            if ngeom % 20000 == 0:
                print(f'[geom] {ngeom} t={time.time()-t0:.1f}s', flush=True)
            el.clear()
        elif tag == 'material':
            materials[el.get('id')] = el.get('name') or el.get('id')
            ie = el.find(NS + 'instance_effect')
            if ie is not None:
                mat_effect[el.get('id')] = ie.get('url')[1:]
        elif tag == 'effect':
            info = {}
            dif = None
            for d in el.iter(NS + 'diffuse'):
                dif = d; break
            if dif is not None:
                c = dif.find(NS + 'color')
                if c is not None and c.text:
                    info['color'] = [float(x) for x in c.text.split()]
                elif dif.find(NS + 'texture') is not None:
                    for init in el.iter(NS + 'init_from'):
                        if init.text:
                            info['image'] = init.text.strip(); break
            tr = None
            for d in el.iter(NS + 'transparency'):
                f = d.find(NS + 'float')
                if f is not None and f.text:
                    info['transparency'] = float(f.text)
            effects[el.get('id')] = info
            el.clear()
        elif tag == 'image':
            init = el.find(NS + 'init_from')
            if init is not None and init.text:
                images[el.get('id')] = init.text.strip()
    print(f'[parse done] t={time.time()-t0:.1f}s', flush=True)
    tri = np.concatenate(tris) * unit
    del tris
    if up == 'Z_UP':
        tri = np.stack([tri[..., 0], tri[..., 2], -tri[..., 1]], axis=-1)
    tri_mat = np.concatenate(tri_mat); tri_inst = np.concatenate(tri_inst)
    # materials
    def avg_color(path):
        try:
            from PIL import Image
            im = Image.open(path).convert('RGB').resize((8, 8))
            a = np.asarray(im, dtype=np.float64).reshape(-1, 3).mean(axis=0) / 255.0
            return [float(a[0]), float(a[1]), float(a[2]), 1.0]
        except Exception as e:
            return None
    mats = [None] * len(mat_index)
    for mid, mi in mat_index.items():
        name = materials.get(mid, mid)
        info = effects.get(mat_effect.get(mid, ''), {})
        color = info.get('color')
        src_kind = 'color'
        if color is None and 'image' in info:
            rel = images.get(info['image'], info['image'])
            color = avg_color(os.path.join(texdir, os.path.basename(rel)))
            src_kind = 'texture-average' if color else 'default'
        if color is None:
            color = [0.7, 0.7, 0.7, 1.0]; src_kind = 'default'
        mats[mi] = {'name': name, 'color': color, 'colorSource': src_kind, 'transparency': info.get('transparency')}
    inst_node = np.array([i[0] for i in inst], dtype=np.int32)
    np.savez(out, tri=tri, tri_mat=tri_mat, tri_inst=tri_inst, inst_node=inst_node,
             node_parent=np.array(node_parent, dtype=np.int32),
             meta=json.dumps({'node_names': node_name, 'materials': mats, 'unit_scale': unit, 'up_axis': up,
                              'axis_note': '(x,y,z)->(x,z,-y)' if up == 'Z_UP' else 'none'}))
    print(f'[saved] triangles={len(tri)} materials={len(mats)} bbox_min={tri.reshape(-1,3).min(0)} bbox_max={tri.reshape(-1,3).max(0)} t={time.time()-t0:.1f}s')

if __name__ == '__main__':
    main()
