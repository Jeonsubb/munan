#!/bin/sh
# 사용법: run_all.sh <repo_root> <work_dir> <python> <kspo.dae> <kspo_texture_dir> <handball.glb> <woori.glb> <lawn88.glb> <lakeside.glb>
set -e
REPO="$1"; WORK="$2"; PY="$3"; T="$REPO/tools/models"
mkdir -p "$WORK/cache" "$WORK/work" "$REPO/docs/models" "$REPO/InsideMap/Resources/Models"
"$PY" -I "$T/dae_extract.py" "$4" "$5" "$WORK/cache/kspo_dome.npz"
"$PY" -I "$T/glb_extract.py" "$6" "$WORK/cache/sk_handball.npz"
"$PY" -I "$T/glb_extract.py" "$7" "$WORK/cache/woori_art_hall.npz"
"$PY" -I "$T/glb_extract.py" "$8" "$WORK/cache/lawn_88.npz"
"$PY" -I "$T/glb_extract.py" "$9" "$WORK/cache/lakeside_stage.npz"
xcrun swiftc -O "$T/scnbuild.swift" -o "$WORK/scnbuild"
for v in kspo_dome sk_handball woori_art_hall lakeside_stage lawn_88; do
  "$PY" -I "$T/simplify.py" "$T/venues.json" $v "$WORK/cache/$v.npz" "$WORK/work/$v"
  "$WORK/scnbuild" "$WORK/work/$v" "$REPO/InsideMap/Resources/Models/$v.scn" "$REPO/docs/models" $v
done
"$PY" -I "$T/make_docs.py" "$T/venues.json" "$WORK/work" "$REPO/docs/models"
