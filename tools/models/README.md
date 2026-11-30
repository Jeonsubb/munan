# 공연장 3D 모델 변환 도구

1. 원본(DAE 1종, GLB 4종)은 `venues.json`의 `source.url`에서 내려받아 저장소 밖에 압축을 푼다. 원본은 저장소에 넣지 않는다.
2. `python3 -m venv <venv> && <venv>/bin/pip install numpy pillow` 로 Python 환경을 만든다(Xcode의 swiftc도 필요하다).
3. `sh run_all.sh <저장소 루트> <작업 폴더> <venv>/bin/python <kspo.dae> <kspo 텍스처 폴더> <handball_simLab.glb> <woori.glb> <88.glb> <lakeside.glb>` 를 실행한다.
4. 결과는 `InsideMap/Resources/Models/<id>.scn`, `docs/models/<id>_{top,persp,interior}.png`, `docs/models/<id>.json` 에 생성된다.
5. 분류 규칙, 기준 바닥 높이, 카메라 위치, 포함 여부 판단 기록은 모두 `venues.json`에서 수정한다.
