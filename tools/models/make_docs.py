#!/usr/bin/env python3
"""work/<id>/meta.json, render.json 과 venues.json 의 판단 기록을 합쳐 docs/models/<id>.json 을 만든다.
사용법: python3 -I make_docs.py <venues.json> <work_root> <docs_dir>
"""
import sys, json, os, shutil
cfg = json.load(open(sys.argv[1])); work = sys.argv[2]; docs = sys.argv[3]
for vid, c in cfg.items():
    w = os.path.join(work, vid)
    if not os.path.exists(os.path.join(w, 'render.json')): continue
    m = json.load(open(os.path.join(w, 'meta.json'))); r = json.load(open(os.path.join(w, 'render.json')))
    out = {
        'id': vid, 'scnFile': f'InsideMap/Resources/Models/{vid}.scn', 'scnBytes': r['scnBytes'],
        'source': c.get('source'),
        'sourceTriangles': m['sourceTriangles'], 'triangles': m['triangles'],
        'coordinateSystem': '미터, Y-up, 오른손 좌표계. XZ 경계 상자 중심이 원점, 기준 바닥이 y=0.',
        'transform': m['transform'],
        'floorReference': f"원본 좌표의 y = {c['floor_y']} m 를 y = 0 으로 옮겼다 (수평면 면적 분포에서 고른 기준 바닥).",
        'bbox': m['bbox'], 'bboxWithoutRoof': m['bboxWithoutRoof'],
        'nodes': [{'name': x['name'], 'triangles': x['triangleCount'], 'vertices': x['vertexCount'], 'bbox': x['bbox']} for x in m['meshes']],
        'nodeTree': 'rootNode > venue > (' + ', '.join(x['name'] for x in m['meshes']) + ')',
        'material': '노드마다 재질 1개(lightingModel = constant, 양면). 색과 음영은 정점 색(color 소스)에 구워 넣었다. 법선 소스도 들어 있다.',
        'simplification': {'method': '재질별 정점 클러스터링(격자 스냅 후 병합, 퇴화·중복 삼각형 제거)', 'grid': m['grid'],
                           'seatBoxes': m.get('seatBoxes'), 'croppedTriangles': m.get('croppedTriangles'), 'droppedTriangles': m.get('droppedTriangles')},
        'classificationRules': m['rules'],
        'contains': c.get('contains'), 'hints': c.get('hints'), 'notes': c.get('notes'),
        'topImage': r['topImage'], 'perspImage': r['perspImage'], 'interiorImage': r['interiorImage'],
    }
    json.dump(out, open(os.path.join(docs, vid + '.json'), 'w'), ensure_ascii=False, indent=1)
    s = os.path.join(w, 'seats.json')
    if os.path.exists(s): shutil.copy(s, os.path.join(docs, vid + '_seats.json'))
    print(vid, 'tris', out['triangles'], 'scn', out['scnBytes'])
