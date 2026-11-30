#!/usr/bin/env python3
"""녹화 원본과 장면 시각 기록으로 자막 파일(SRT)과 자막이 들어간 demo.mov를 만든다.
usage: python3 compose.py <work dir> <out dir> <make_caption 실행 파일>
work dir에는 raw.mov, record_start.txt(녹화 시작 시각), log.txt(시험이 남긴 장면 로그)가 있어야 한다."""
import subprocess, sys, os, json

work, out, captioner = sys.argv[1:4]
import re, datetime
start = float(open(os.path.join(work, "record_start.txt")).read().strip())
scenes = []
# 로그 줄 앞의 기록 시각(시뮬레이터는 호스트 시계를 쓴다)을 사용한다. 로그가 화면에 전달되는 시각은 몇 초 늦을 수 있다.
pattern = re.compile(r"^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d+).*DEMOSCENE\|(\d+)\|(.*)$")
for line in open(os.path.join(work, "log.txt"), encoding="utf-8", errors="replace"):
    m = pattern.match(line.rstrip("\r\n"))
    if m:
        when = datetime.datetime.strptime(m.group(1)[:26], "%Y-%m-%d %H:%M:%S.%f").timestamp()
        scenes.append((when - start, int(m.group(2)), m.group(3).strip()))
scenes.sort()

def sync_scale():
    """기록 시각을 영상 시간축으로 옮기는 배율을 구한다.
    simctl로 녹화한 영상은 실제 경과 시간보다 조금 짧게 기록되어(측정값 약 5%), 뒤로 갈수록 자막이 늦어진다.
    시험이 다크 모드로 바꾸기 직전에 남긴 DEMOSYNC 로그 시각과 영상에서 화면이 어두워지는 시각을 맞춰 배율을 정한다."""
    mark = None
    for line in open(os.path.join(work, "log.txt"), encoding="utf-8", errors="replace"):
        m = re.match(r"^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d+).*DEMOSYNC\|dark", line)
        if m:
            mark = datetime.datetime.strptime(m.group(1)[:26], "%Y-%m-%d %H:%M:%S.%f").timestamp() - start
    if mark is None or mark <= 0:
        return 1.0
    fps = 10
    raw = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", os.path.join(work, "raw.mov"), "-vf", f"fps={fps},scale=16:32,format=gray",
                          "-f", "rawvideo", "-"], capture_output=True, check=True).stdout
    size = 16 * 32
    means = [sum(raw[i:i + size]) / size for i in range(0, len(raw) - size + 1, size)]
    # 로그 시각 앞 25초부터 뒤 5초 사이에서 밝은 화면(평균 150 이상)이 어두운 화면(평균 80 이하)으로 바뀌는 첫 프레임을 찾는다.
    lo, hi = max(int((mark - 25) * fps), 1), min(int((mark + 5) * fps), len(means) - 1)
    for i in range(lo, hi):
        if means[i] < 80 and max(means[max(i - 8, 0):i]) > 150:
            return (i / fps - 0.3) / mark   # 화면 전환에는 0.3초쯤 걸린다.
    return 1.0

scale = sync_scale()
print(f"time scale {scale:.4f} (영상 시각 / 기록 시각)")
scenes = [(t * scale, number, caption) for t, number, caption in scenes]
probe = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height:format=duration",
                        "-of", "json", os.path.join(work, "raw.mov")], capture_output=True, text=True, check=True)
info = json.loads(probe.stdout)
width, height = info["streams"][0]["width"], info["streams"][0]["height"]
duration = float(info["format"]["duration"])

head = max(scenes[0][0] - 0.6, 0)
tail = min(scenes[-1][0] + 0.4, duration) if not scenes[-1][2] else duration
spans = []
for i, (t, number, caption) in enumerate(scenes):
    if not caption:
        continue
    end = scenes[i + 1][0] if i + 1 < len(scenes) else tail
    spans.append((max(t - head, 0), end - head, number, caption))

def stamp(seconds):
    ms = int(round(seconds * 1000))
    return f"{ms // 3600000:02d}:{ms // 60000 % 60:02d}:{ms // 1000 % 60:02d},{ms % 1000:03d}"

with open(os.path.join(out, "demo.srt"), "w", encoding="utf-8") as f:
    for index, (a, b, _, caption) in enumerate(spans, 1):
        f.write(f"{index}\n{stamp(a)} --> {stamp(b - 0.05)}\n{caption}\n\n")

inputs = ["-ss", f"{head:.3f}", "-t", f"{tail - head:.3f}", "-i", os.path.join(work, "raw.mov")]
filters, last = [], "0:v"
for index, (a, b, number, caption) in enumerate(spans, 1):
    png = os.path.join(work, f"caption_{number:02d}.png")
    subprocess.run([captioner, str(width), caption, png], check=True)
    inputs += ["-i", png]
    filters.append(f"[{last}][{index}:v]overlay=0:H-h-{int(height * 0.045)}:enable='between(t,{a:.3f},{b:.3f})'[v{index}]")
    last = f"v{index}"
# 3분을 넘으면 넘는 만큼만 재생 속도를 올린다(최대 1.12배). 적용한 배율은 출력에 적는다.
LIMIT = 178.0
speed = min(max((tail - head) / LIMIT, 1.0), 1.12)
filters.append(f"[{last}]setpts=PTS/{speed:.4f},scale=-2:1920,format=yuv420p[vout]")
print(f"playback speed {speed:.3f}x, final length {(tail - head) / speed:.1f}s")
with open(os.path.join(out, "demo.srt"), "w", encoding="utf-8") as f:
    for index, (a, b, _, caption) in enumerate(spans, 1):
        f.write(f"{index}\n{stamp(a / speed)} --> {stamp(b / speed - 0.05)}\n{caption}\n\n")
command = ["ffmpeg", "-y", "-loglevel", "error"] + inputs + ["-filter_complex", ";".join(filters), "-map", "[vout]",
           "-c:v", "libx264", "-preset", "medium", "-crf", "22", "-movflags", "+faststart", "-an", os.path.join(out, "demo.mov")]
subprocess.run(command, check=True)
print(f"scenes {len(spans)}, length {tail - head:.1f}s, source {width}x{height}")
for a, b, number, caption in spans:
    print(f"  {number:2d} {a:6.1f}-{b:6.1f}  {caption[:60]}")
