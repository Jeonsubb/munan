#!/bin/zsh
# 빌드 산출물(.stringsdata)에서 화면 문자열을 String Catalog로 옮기고, tools/l10n/en.json의 영어 번역을 넣는다.
# usage: tools/l10n/sync.sh [DerivedData 경로]   (먼저 앱을 한 번 빌드해야 한다)
ROOT="${0:A:h:h:h}"; DD="${1:-/tmp/kspo_dd}"
APPD=($(find "$DD/Build/Intermediates.noindex" -path "*InsideMap.build/Debug-iphonesimulator/InsideMap.build*" -name "*.stringsdata"))
WIDD=($(find "$DD/Build/Intermediates.noindex" -path "*InsideMapWidget.build*" -name "*.stringsdata"))
xcrun xcstringstool sync "$ROOT/InsideMap/Resources/Localizable.xcstrings" --stringsdata $APPD
xcrun xcstringstool sync "$ROOT/InsideMapWidget/Localizable.xcstrings" --stringsdata $WIDD
python3 -I "$ROOT/tools/l10n/apply.py" "$ROOT/InsideMap/Resources/Localizable.xcstrings" "$ROOT/tools/l10n/en.json" --dump-missing /tmp/l10n_missing_app.json
python3 -I "$ROOT/tools/l10n/apply.py" "$ROOT/InsideMapWidget/Localizable.xcstrings" "$ROOT/tools/l10n/en.json" --dump-missing /tmp/l10n_missing_widget.json
