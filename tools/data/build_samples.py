#!/usr/bin/env python3
"""공공데이터포털에서 내려받은 원본 CSV(cp949)와 공식 미리보기 응답을 앱 번들용 샘플 JSON으로 변환한다.
usage: python3 -I build_samples.py <원본 디렉터리> <미리보기 디렉터리> <출력 디렉터리>
원본 디렉터리에는 data_<식별자>.bin 파일이, 미리보기 디렉터리에는 prev_<id>.json 파일이 있어야 한다."""
import sys, csv, io, json, os, re, html

src, prev, out = sys.argv[1:4]

def rows(ident):
    raw = open(os.path.join(src, f"data_{ident}.bin"), "rb").read()
    for enc in ("utf-8-sig", "cp949"):
        try:
            text = raw.decode(enc); break
        except UnicodeDecodeError:
            continue
    r = list(csv.reader(io.StringIO(text)))
    return r[0], r[1:]

def dump(name, meta, items):
    with open(os.path.join(out, name), "w", encoding="utf-8") as f:
        json.dump({"meta": meta, "items": items}, f, ensure_ascii=False, indent=1)
    print(name, len(items))

# 주차장 혼잡도 정보 (15164156)
_, r = rows("15164156")
dump("sample_congestion.json",
     {"dataset": "한국체육산업개발주식회사_주차장 혼잡도 정보", "identifier": "15164156", "fileDate": "2026-08-12",
      "note": "원본의 등록시간은 HH:MM:SS 형식이지만 분과 초 자리에 등록일의 월과 일이 들어 있어 시(時)만 사용한다."},
     [{"seq": int(x[0]), "lotId": int(x[1]), "lot": x[2], "level": x[3], "date": x[4], "hour": int(x[5][:2])} for x in r])

# 공연 포스터 정보 (15099006)
_, r = rows("15099006")
dump("sample_performances_ko.json",
     {"dataset": "한국체육산업개발주식회사_공연 포스터 정보", "identifier": "15099006", "fileDate": "2025-05-08"},
     [{"id": "poster-" + x[1], "title": x[2].strip(), "dateText": x[3].strip(), "venue": x[4].strip(), "artist": x[5].strip(),
       "imageURL": x[6].strip(), "registered": x[7].strip()} for x in r])

# 영문 공연정보 (15149169)
_, r = rows("15149169")
dump("sample_performances_en.json",
     {"dataset": "한국체육산업개발주식회사_영문 공연정보", "identifier": "15149169", "fileDate": "2026-09-01"},
     [{"id": x[0].strip(), "title": x[1].strip(), "detailURL": x[3].strip(), "imageURL": x[4].strip(), "date": x[5].strip()} for x in r])

# 실감형 콘텐츠 목록 (15127487)
_, r = rows("15127487")
dump("sample_immersive_files.json",
     {"dataset": "한국체육산업개발주식회사_올림픽공원 공연장 실감형 콘텐츠", "identifier": "15127487", "fileDate": "2025-03-24"},
     [{"seq": int(x[0]), "type": x[1], "venue": x[2], "format": x[3], "file": x[4], "page": x[5]} for x in r])

# 문화공공데이터광장 공식 미리보기 응답 (인증키 없이 볼 수 있는 샘플)
def unescape(o):
    if isinstance(o, str):
        s = o
        for _ in range(3):
            s = html.unescape(s)
        return s
    if isinstance(o, list): return [unescape(i) for i in o]
    if isinstance(o, dict): return {k: unescape(v) for k, v in o.items()}
    return o

for pid, name, title, ident in (("96", "sample_kcisa_performances.json", "올림픽공원 공연정보", "3037877"),
                                ("353", "sample_kcisa_rentals.json", "올림픽공원 대관정보", "15015212"),
                                ("659", "sample_kcisa_inout.json", "올림픽공원 입출차정보(전체구역)", "15159093"),
                                ("675", "sample_kcisa_linked.json", "올림픽공원 차량입출차, 공연, 날씨정보 등 연계 데이터", "15164822")):
    j = json.load(open(os.path.join(prev, f"prev_{pid}.json")))
    d = j["data"]["result2"]
    if isinstance(d, str): d = json.loads(d.replace("&quot;", '"').replace("&amp;", "&"))
    d = unescape(d)
    with open(os.path.join(out, name), "w", encoding="utf-8") as f:
        json.dump(d, f, ensure_ascii=False, indent=1)
    print(name, len(d["response"]["body"]["items"]["item"]), title, ident)
