#!/bin/zsh
# 시연 시나리오(UI 테스트)를 실행하면서 시뮬레이터 화면을 녹화하고, 자막이 들어간 demo.mov와 demo.srt를 만든다.
# usage: tools/demo/record_demo.sh [출력 디렉터리]
set -u
zmodload zsh/datetime
ROOT="${0:A:h:h:h}"
OUT="${1:-$ROOT/docs/demo}"
DEVICE="${DEVICE:-iPhone 17 Pro}"
DD="${DERIVED_DATA:-/tmp/kspo_dd}"
WORK="$(mktemp -d /tmp/insidemap_demo.XXXXXX)"
mkdir -p "$OUT"
echo "work: $WORK"

xcrun simctl boot "$DEVICE" 2>/dev/null
xcrun simctl bootstatus "$DEVICE" -b >/dev/null
xcrun simctl terminate "$DEVICE" com.jeonsubb.InsideMap 2>/dev/null   # 녹화가 홈 화면에서 시작되게 한다
xcrun simctl ui "$DEVICE" appearance light
xcrun simctl ui "$DEVICE" content_size large
xcrun simctl ui "$DEVICE" increase_contrast disabled
xcrun simctl status_bar "$DEVICE" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 2>/dev/null

cd "$ROOT" && xcodegen generate >/dev/null
xcodebuild -project InsideMap.xcodeproj -scheme InsideMap -destination "platform=iOS Simulator,name=$DEVICE" \
  -derivedDataPath "$DD" build-for-testing 2>&1 | grep -E "error:|BUILD|\*\* " | sort -u

swiftc -O "$ROOT/tools/demo/make_caption.swift" -o "$WORK/make_caption" 2>/dev/null

# 시험이 남기는 장면 시각과 설정 변경 요청을 읽는다.
: > "$WORK/log.txt"
# 장면 전환 시각은 시험이 남긴 로그 줄의 기록 시각에서 읽는다.
xcrun simctl spawn "$DEVICE" log stream --level default --style compact \
  --predicate 'eventMessage CONTAINS "DEMOSCENE|" OR eventMessage CONTAINS "DEMOSYNC|"' > "$WORK/log.txt" 2>/dev/null &
LOGPID=$!
# 설정 변경 요청은 시뮬레이터 클립보드로 받는다.
echo "idle" | xcrun simctl pbcopy "$DEVICE"
( last=""
  while true; do
    value="$(xcrun simctl pbpaste "$DEVICE" 2>/dev/null)"
    if [[ "$value" == DEMOCMD\|* && "$value" != "$last" ]]; then
      last="$value"
      cmd="${value#DEMOCMD|*|}"
      xcrun simctl ui "$DEVICE" ${=cmd}
    fi
    sleep 0.3
  done ) &
WATCHPID=$!

xcrun simctl io "$DEVICE" recordVideo --codec h264 --force "$WORK/raw.mov" 2> "$WORK/record.err" &
RECPID=$!
for i in {1..100}; do grep -q "Recording started" "$WORK/record.err" 2>/dev/null && break; sleep 0.1; done
echo "$EPOCHREALTIME" > "$WORK/record_start.txt"

xcodebuild -project InsideMap.xcodeproj -scheme InsideMap -destination "platform=iOS Simulator,name=$DEVICE" \
  -derivedDataPath "$DD" test-without-building -only-testing:InsideMapUITests/DemoScenarioTests 2>&1 \
  | grep -E "error: -\[|Executed [0-9]+ test|\*\* TEST" | sed -E 's/^.*DemoScenarioTests\.swift/DemoScenarioTests.swift/' | sort -u
sleep 1
kill -INT $RECPID 2>/dev/null; wait $RECPID 2>/dev/null
sleep 3; kill $LOGPID 2>/dev/null; kill $WATCHPID 2>/dev/null

xcrun simctl ui "$DEVICE" appearance light
xcrun simctl ui "$DEVICE" content_size large
xcrun simctl ui "$DEVICE" increase_contrast disabled
xcrun simctl status_bar "$DEVICE" clear 2>/dev/null

python3 -I "$ROOT/tools/demo/compose.py" "$WORK" "$OUT" "$WORK/make_caption"
ls -la "$OUT"
