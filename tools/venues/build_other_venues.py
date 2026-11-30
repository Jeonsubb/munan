import json, os, sys
ROOT = sys.argv[1]
VEN = os.path.join(ROOT, "InsideMap/Resources/Venues")
RET = "2026-11-30"
def T(ko, en): return {"ko": ko, "en": en}
E = T("", "")

def place(pid, kind, floor, ko, en, xy, size, verified, src, note=E):
    plan = None if xy is None else {"x": round(xy[0] / size[0], 4), "y": round(xy[1] / size[1], 4)}
    return {"id": pid, "kind": kind, "floor": floor, "name": T(ko, en), "plan": plan, "verified": verified, "sourceId": src, "note": note}

class V:
    def __init__(s): s.places = []; s.links = []; s.n = 0
    def p(s, *a, **k): s.places.append(place(*a, **k))
    def l(s, a, b, kind, src, dist=None, stepFree=None, verified=False, note=E, slope=None, door=None):
        s.n += 1
        s.links.append({"id": f"l{s.n}", "from": a, "to": b, "kind": kind, "distanceM": dist, "slopePercent": slope, "doorWidthCm": door, "stepFree": stepFree, "verified": verified, "sourceId": src, "note": note})

# ---------------------------------------------------------------- SK handball
H = (1600, 1280)
URL_H = "https://www.ksponco.or.kr/menu.es?mid=a10405050200"
DL = "https://www.ksponco.or.kr/attachFiles/download/kspo/"
v = V()
N_GATE = T("도면에 문 이름과 화살표가 표기되어 있음. 좌표는 화살표가 가리키는 출입문 기호 위치로 잡았음.", "The gate name and an arrow are printed on the plan. The coordinate is the door symbol the arrow points to.")
N_SYM_ELEV = T("도면에 명칭이 없고 X 표시 사각형 기호만 있어 엘리베이터로 추정함. 1층, 2층, 3층 도면의 같은 위치(동쪽 코어, 계단 옆)에 같은 기호가 있음. 현장 확인 필요.", "No name on the plan; assumed to be an elevator from the crossed-box symbol. The same symbol appears at the same spot (east core, next to stairs) on the 1F, 2F and 3F plans. Needs on-site check.")
N_SYM_STAIR = T("도면에 명칭이 없고 계단 기호로 판단함.", "No name on the plan; identified from the stair symbol.")
N_SYM_WC = T("도면에 명칭이 없고 위생기구 기호로 화장실로 추정함. 장애인 화장실 여부는 도면으로 확인할 수 없음. 현장 확인 필요.", "No name on the plan; assumed to be a restroom from fixture symbols. Whether an accessible restroom exists cannot be confirmed from the plan. Needs on-site check.")
N_CONC = T("경로 탐색용 분기점. 도면의 복도 위치에 임의로 둔 점이며 실제 시설물이 아님.", "Routing junction placed on the corridor in the plan; not a physical facility.")
N_LINK = T("도면에서 복도로 이어진 것으로 보이나, 개방 여부와 단차 유무는 확인하지 못함.", "Appears connected by a corridor on the plan; whether it is open to the public or step-free is not confirmed.")
N_DIST = T("거리는 '무대보강구간' 도면의 30,000mm 치수로 환산한 직선거리 근사값(오차 약 20%)이며, 단차 유무는 확인하지 못함.", "Distance is a straight-line approximation (about 20% error) scaled from the 30,000 mm dimension on the stage-zone drawing; step-free status is not confirmed.")

# 1F
for pid, ko, en, xy in [("gate_1_1", "1-1문", "Gate 1-1", (455, 988)), ("gate_1_2", "1-2문", "Gate 1-2", (203, 866)), ("gate_1_3", "1-3문", "Gate 1-3", (713, 872)), ("gate_1_4", "1-4문", "Gate 1-4", (172, 744)), ("gate_1_5", "1-5문", "Gate 1-5", (857, 688))]:
    v.p(pid, "gate", "1F", ko, en, xy, H, True, "plan1f", N_GATE)
for pid, ko, en, xy in [("conc_1f_s", "1층 남쪽 복도", "1F south corridor", (460, 832)), ("conc_1f_sw", "1층 남서쪽 복도", "1F south-west corridor", (255, 820)), ("conc_1f_se", "1층 남동쪽 복도", "1F south-east corridor", (690, 820)), ("conc_1f_e", "1층 동쪽 연결 복도", "1F east link corridor", (790, 655))]:
    v.p(pid, "concourse", "1F", ko, en, xy, H, False, "plan1f", N_CONC)
v.p("elev_e_1f", "elevator", "1F", "동쪽 엘리베이터(추정)", "East elevator (assumed)", (739, 630), H, False, "plan1f", N_SYM_ELEV)
v.p("stairs_e_1f", "stairs", "1F", "동쪽 계단", "East stairs", (742, 606), H, False, "plan1f", N_SYM_STAIR)
v.p("seat_floor", "seatZone", "1F", "1층 수납식 관람석", "1F retractable seating", (470, 560), H, True, "seatmap", T("좌석 배치도 표에 '수납식 관람석 1,998석'으로 표기됨. 좌표는 경기장 바닥 중앙 북쪽의 대표점임.", "Listed as 'retractable seating 1,998 seats' in the seat-map table. The coordinate is a representative point north of the arena centre."))
v.l("gate_1_1", "conc_1f_s", "door", "plan1f", dist=20, note=N_DIST)
v.l("gate_1_2", "conc_1f_sw", "door", "plan1f", dist=10, note=N_DIST)
v.l("gate_1_4", "conc_1f_sw", "door", "plan1f", dist=15, note=N_DIST)
v.l("gate_1_3", "conc_1f_se", "door", "plan1f", dist=10, note=N_DIST)
v.l("gate_1_5", "conc_1f_e", "door", "plan1f", dist=10, note=N_DIST)
v.l("conc_1f_sw", "conc_1f_s", "walk", "plan1f", dist=30, note=N_DIST)
v.l("conc_1f_s", "conc_1f_se", "walk", "plan1f", dist=30, note=N_DIST)
v.l("conc_1f_se", "conc_1f_e", "walk", "plan1f", dist=25, note=N_DIST)
v.l("conc_1f_e", "elev_e_1f", "walk", "plan1f", dist=10, note=N_DIST)
v.l("conc_1f_e", "stairs_e_1f", "walk", "plan1f", dist=10, note=N_DIST)
v.l("conc_1f_s", "seat_floor", "walk", "plan1f", note=T("복도에서 경기장 바닥 관람석으로 들어가는 출입구 위치는 도면에서 확인하지 못함.", "The doorway from the corridor to the arena-floor seating could not be identified on the plan."))

# 2F
for pid, ko, en, xy in [("gate_2_1", "2-1문", "Gate 2-1", (277, 680)), ("gate_2_2", "2-2문", "Gate 2-2", (355, 432)), ("gate_2_3", "2-3문", "Gate 2-3", (705, 220)), ("gate_2_4", "2-4문", "Gate 2-4", (1072, 432)), ("gate_2_5", "2-5문", "Gate 2-5", (1147, 680))]:
    v.p(pid, "gate", "2F", ko, en, xy, H, True, "plan2f", N_GATE)
C2 = [("conc_2f_w", "2층 서쪽 복도", "2F west concourse", (330, 680)), ("conc_2f_nw", "2층 북서쪽 복도", "2F north-west concourse", (440, 432)), ("conc_2f_n", "2층 북쪽 복도", "2F north concourse", (705, 290)), ("conc_2f_ne", "2층 북동쪽 복도", "2F north-east concourse", (976, 430)), ("conc_2f_e", "2층 동쪽 복도", "2F east concourse", (1090, 680)), ("conc_2f_se", "2층 남동쪽 복도", "2F south-east concourse", (1039, 847)), ("conc_2f_s", "2층 남쪽 복도", "2F south concourse", (705, 1048)), ("conc_2f_sw", "2층 남서쪽 복도", "2F south-west concourse", (387, 847))]
for pid, ko, en, xy in C2: v.p(pid, "concourse", "2F", ko, en, xy, H, False, "plan2f", N_CONC)
v.p("elev_e_2f", "elevator", "2F", "동쪽 엘리베이터(추정)", "East elevator (assumed)", (1043, 701), H, False, "plan2f", N_SYM_ELEV)
v.p("stairs_e_2f", "stairs", "2F", "동쪽 계단", "East stairs", (1043, 665), H, False, "plan2f", N_SYM_STAIR)
for pid, ko, en, xy in [("stairs_nw_2f", "북서쪽 계단실", "North-west stairs", (478, 322)), ("stairs_ne_2f", "북동쪽 계단실", "North-east stairs", (942, 320)), ("stairs_sw_2f", "남서쪽 계단실", "South-west stairs", (478, 1035)), ("stairs_se_2f", "남동쪽 계단실", "South-east stairs", (942, 1035))]:
    v.p(pid, "stairs", "2F", ko, en, xy, H, False, "plan2f", N_SYM_STAIR)
RR = [("rr_2f_w_n", "화장실(서쪽 북측, 추정)", "Restroom (west, north side, assumed)", (392, 612), "conc_2f_w"), ("rr_2f_w_s", "화장실(서쪽 남측, 추정)", "Restroom (west, south side, assumed)", (392, 737), "conc_2f_w"), ("rr_2f_ne", "화장실(북동쪽, 추정)", "Restroom (north-east, assumed)", (902, 421), "conc_2f_ne"), ("rr_2f_e_n", "화장실(동쪽 북측, 추정)", "Restroom (east, north side, assumed)", (1022, 612), "conc_2f_e"), ("rr_2f_e_s", "화장실(동쪽 남측, 추정)", "Restroom (east, south side, assumed)", (1028, 745), "conc_2f_e"), ("rr_2f_sw", "화장실(남서쪽, 추정)", "Restroom (south-west, assumed)", (455, 862), "conc_2f_sw"), ("rr_2f_se", "화장실(남동쪽, 추정)", "Restroom (south-east, assumed)", (985, 852), "conc_2f_se")]
for pid, ko, en, xy, c in RR: v.p(pid, "restroom", "2F", ko, en, xy, H, False, "plan2f", N_SYM_WC)
for g, c in [("gate_2_1", "conc_2f_w"), ("gate_2_2", "conc_2f_nw"), ("gate_2_3", "conc_2f_n"), ("gate_2_4", "conc_2f_ne"), ("gate_2_5", "conc_2f_e")]:
    v.l(g, c, "door", "plan2f", note=N_LINK)
ring = ["conc_2f_w", "conc_2f_nw", "conc_2f_n", "conc_2f_ne", "conc_2f_e", "conc_2f_se", "conc_2f_s", "conc_2f_sw", "conc_2f_w"]
for a, b in zip(ring, ring[1:]): v.l(a, b, "walk", "plan2f", note=N_LINK)
v.l("conc_2f_e", "elev_e_2f", "walk", "plan2f", note=N_LINK); v.l("conc_2f_e", "stairs_e_2f", "walk", "plan2f", note=N_LINK)
for s, c in [("stairs_nw_2f", "conc_2f_nw"), ("stairs_ne_2f", "conc_2f_ne"), ("stairs_sw_2f", "conc_2f_sw"), ("stairs_se_2f", "conc_2f_se")]: v.l(c, s, "walk", "plan2f", note=N_LINK)
for pid, ko, en, xy, c in RR: v.l(c, pid, "walk", "plan2f", note=N_LINK)

# 3F (seat map drawing)
for pid, ko, en, xy in [("conc_3f_n", "3층 북쪽 복도", "3F north concourse", (705, 222)), ("conc_3f_e", "3층 동쪽 복도", "3F east concourse", (1058, 575)), ("conc_3f_s", "3층 남쪽 복도", "3F south corridor", (700, 870))]:
    v.p(pid, "concourse", "3F", ko, en, xy, H, False, "seatmap", N_CONC)
v.p("elev_e_3f", "elevator", "3F", "동쪽 엘리베이터(추정)", "East elevator (assumed)", (1017, 577), H, False, "seatmap", N_SYM_ELEV)
v.p("stairs_e_3f", "stairs", "3F", "동쪽 계단", "East stairs", (1018, 553), H, False, "seatmap", N_SYM_STAIR)
for pid, ko, en, xy in [("stairs_nw_3f", "북서쪽 계단실", "North-west stairs", (485, 222)), ("stairs_ne_3f", "북동쪽 계단실", "North-east stairs", (930, 222)), ("stairs_sw_3f", "남서쪽 계단실", "South-west stairs", (484, 885)), ("stairs_se_3f", "남동쪽 계단실", "South-east stairs", (930, 885))]:
    v.p(pid, "stairs", "3F", ko, en, xy, H, False, "seatmap", N_SYM_STAIR)
v.p("seat_upper", "seatZone", "3F", "3층 고정석", "3F fixed seating", (705, 330), H, True, "seatmap", T("좌석 배치도 표에 '고정석 합계 2,714석'(특별석 46, 기자석 20, 일반석 2,632, 인테넷석 16)으로 표기됨. 좌표는 북쪽 객석의 대표점임.", "Listed as 'fixed seats total 2,714' (special 46, press 20, general 2,632, internet 16) in the seat-map table. The coordinate is a representative point in the north stand."))
for a, b in [("conc_3f_n", "stairs_nw_3f"), ("conc_3f_n", "stairs_ne_3f"), ("conc_3f_e", "stairs_ne_3f"), ("conc_3f_e", "stairs_se_3f"), ("conc_3f_s", "stairs_sw_3f"), ("conc_3f_s", "stairs_se_3f"), ("conc_3f_e", "elev_e_3f"), ("conc_3f_e", "stairs_e_3f")]:
    v.l(a, b, "walk", "seatmap", note=N_LINK)
N_SEATLINK = T("객석 입구의 위치와 단차 유무는 도면에서 확인하지 못함.", "The seating entrances and step-free status could not be confirmed from the plan.")
v.l("conc_3f_n", "seat_upper", "walk", "seatmap", note=N_SEATLINK); v.l("conc_3f_e", "seat_upper", "walk", "seatmap", note=N_SEATLINK)
N_EL = T("엘리베이터로 추정한 기호를 층 사이에 연결한 것임. 명칭 표기가 없어 운행 층과 운행 여부는 현장 확인 필요.", "Connects the assumed elevator symbols between floors. No name is printed, so served floors and operation need on-site check.")
N_ST = T("계단 기호를 층 사이에 연결한 것임. 계단이므로 휠체어와 유아차는 이용할 수 없음.", "Connects stair symbols between floors. Stairs are not usable with wheelchairs or strollers.")
v.l("elev_e_1f", "elev_e_2f", "elevator", "plan2f", stepFree=True, note=N_EL); v.l("elev_e_2f", "elev_e_3f", "elevator", "seatmap", stepFree=True, note=N_EL)
v.l("stairs_e_1f", "stairs_e_2f", "stairs", "plan2f", stepFree=False, note=N_ST); v.l("stairs_e_2f", "stairs_e_3f", "stairs", "seatmap", stepFree=False, note=N_ST)
for k in ("nw", "ne", "sw", "se"): v.l(f"stairs_{k}_2f", f"stairs_{k}_3f", "stairs", "seatmap", stepFree=False, note=N_ST)

N_NOWC = T("좌석 배치도 표에 '장애인석 20석'이 있으나 위치는 글자로 표시되어 있지 않음(공식 평면도에 휠체어석 위치가 표시되어 있지 않음). 도면 남쪽의 노란색 강조 구역 2곳은 의미가 표기되어 있지 않아 휠체어석으로 단정하지 않았음.", "The seat-map table lists 'accessible seats: 20' but their location is not labelled (wheelchair positions are not shown on the official plan). The two yellow-highlighted blocks on the south side carry no caption, so they are not treated as wheelchair seating.")
sk = {
 "id": "sk_handball",
 "name": T("SK핸드볼경기장", "SK Handball Stadium"),
 "aliases": ["SK핸드볼경기장", "핸드볼경기장", "펜싱경기장", "티켓링크 라이브 아레나", "티켓링크 라이브 아레나(핸드볼경기장)", "SK올림픽핸드볼경기장"],
 "summary": T("기관 대관 안내 페이지의 현재 표기는 '티켓링크 라이브 아레나(핸드볼경기장)'이다. 좌석 배치도 표 기준 합계 5,003석(고정석 2,714, 회전석 155, 장애인석 20, 이동식좌석 116, 수납식 관람석 1,998). 무대보강구간 도면의 무대설치구간은 30m x 18m이다. 장애인석과 엘리베이터의 위치는 공식 도면에 글자로 표시되어 있지 않아 현장 확인이 필요하다.", "The operator's rental page currently names it 'Ticketlink Live Arena (Handball Stadium)'. The seat-map table totals 5,003 seats (fixed 2,714, swivel 155, accessible 20, movable 116, retractable 1,998). The stage-zone drawing shows a 30 m x 18 m stage installation zone. Locations of accessible seats and elevators are not labelled on the official plans and need on-site check."),
 "sources": [
  {"id": "plan1f", "title": "티켓링크 라이브 아레나(핸드볼경기장) 지상 1층 평면도 (popimg_fencing_1f.jpg)", "url": DL + "popimg_fencing_1f.jpg", "retrieved": RET},
  {"id": "plan2f", "title": "티켓링크 라이브 아레나(핸드볼경기장) 지상 2층 평면도 (popimg_fencing_2f.jpg)", "url": DL + "popimg_fencing_2f.jpg", "retrieved": RET},
  {"id": "seatmap", "title": "티켓링크 라이브 아레나(핸드볼경기장) 좌석 배치도: 지상3층 및 좌석배치도 (popimg_fencing_4f.jpg)", "url": DL + "popimg_fencing_4f.jpg", "retrieved": RET},
  {"id": "stage", "title": "티켓링크 라이브 아레나(핸드볼경기장) 무대보강구간 (popimg_fencing_5f.jpg)", "url": DL + "popimg_fencing_5f.jpg", "retrieved": RET},
  {"id": "aux", "title": "티켓링크 라이브 아레나(핸드볼경기장) 지하 1층 평면도: 도면 제목은 보조경기장 평면도 (popimg_fencing_3f.jpg)", "url": DL + "popimg_fencing_3f.jpg", "retrieved": RET},
  {"id": "page", "title": "한국체육산업개발 대관&시설자료: 티켓링크 라이브 아레나", "url": URL_H, "retrieved": RET}],
 "floors": [
  {"id": "1F", "name": T("1층", "1F"), "planImage": "plan_sk_handball_1f", "planAspect": 1.25, "sourceId": "plan1f", "note": T("경기장 바닥과 수납식 관람석, 대관사무실이 있는 층. 출입문 1-1문부터 1-5문까지 표기됨. 실 이름은 번호로만 표기되어 화장실과 엘리베이터 명칭은 확인할 수 없음.", "Arena floor level with retractable seating and rental offices. Gates 1-1 to 1-5 are labelled. Rooms carry numbers only, so restroom and elevator names cannot be read.")},
  {"id": "2F", "name": T("2층", "2F"), "planImage": "plan_sk_handball_2f", "planAspect": 1.25, "sourceId": "plan2f", "note": T("출입문 2-1문부터 2-5문까지 표기된 관객 진입 층으로 보임. 화장실은 위생기구 기호로만 확인됨.", "Appears to be the audience entry level with gates 2-1 to 2-5 labelled. Restrooms are identifiable only by fixture symbols.")},
  {"id": "3F", "name": T("3층(좌석 배치도)", "3F (seat map)"), "planImage": "plan_sk_handball_3f", "planAspect": 1.25, "sourceId": "seatmap", "note": T("도면 제목은 '지상3층 및 좌석배치도'. 고정석과 수납식 관람석이 함께 그려져 있고 좌석 수 표가 있음.", "Drawing title: '3F and seat map'. Shows fixed and retractable seating with a seat-count table.")}],
 "places": v.places, "links": v.links,
 "seatZones": [
  {"id": "floor_retractable", "placeId": "seat_floor", "name": T("1층 수납식 관람석", "1F retractable seating"), "capacity": 1998, "capacityNote": N_NOWC, "verified": True, "sourceId": "seatmap"},
  {"id": "upper_fixed", "placeId": "seat_upper", "name": T("3층 고정석", "3F fixed seating"), "capacity": 2714, "capacityNote": N_NOWC, "verified": True, "sourceId": "seatmap"}],
 "evacuation": [
  {"zoneId": "floor_retractable", "exitPlaceId": "gate_1_1", "via": ["conc_1f_s"], "stepFree": None, "verified": False, "sourceId": "plan1f", "note": T("평면도만으로는 무계단 여부를 확인할 수 없음. 1-1문 바깥에 계단으로 보이는 기호가 있음. 기관 페이지에 비상대피 동영상이 있으나 이 데이터에는 반영하지 못함.", "Step-free status cannot be confirmed from the plan alone. A stair-like symbol is drawn outside Gate 1-1. The operator's page offers an evacuation video that is not reflected in this data.")},
  {"zoneId": "upper_fixed", "exitPlaceId": "gate_2_4", "via": ["conc_3f_n", "stairs_ne_3f", "stairs_ne_2f", "conc_2f_ne"], "stepFree": False, "verified": False, "sourceId": "seatmap", "note": T("계단을 이용하는 경로임. 휠체어 이용자의 무계단 대피 경로는 평면도만으로는 확인할 수 없음(화재 시 엘리베이터는 대피 경로로 안내하지 않음).", "This route uses stairs. A step-free evacuation route for wheelchair users cannot be confirmed from the plans (elevators are not offered as fire evacuation routes).")}],
}

# ---------------------------------------------------------------- Woori Art Hall
S = (721, 645); P = (1.0, 1.0)
URL_W = "https://www.ksponco.or.kr/menu.es?mid=a10405050500"
w = V()
N_SCHEM = T("좌석배치도에 글자로 표기되어 있음. 좌석배치도는 약식 안내도여서 좌표는 안내도 위의 위치이며 실제 건물 내 위치와 다를 수 있음.", "Labelled in text on the seat map. The seat map is a schematic guide, so the coordinate is the position on the guide and may differ from the real location in the building.")
N_WCSEAT = T("좌석배치도 1층 최후열(22열 뒤)에 국제 장애인 접근성 기호(휠체어 그림) 6개가 표시되어 있음. 글자 설명은 없음. 접근 경로의 단차 유무는 좌석배치도로 확인할 수 없어 현장 확인 필요.", "Six International Symbol of Access pictograms are drawn behind row 22 at the back of 1F on the seat map. There is no text caption. Step-free access cannot be confirmed from the seat map and needs on-site check.")
w.p("entrance_l", "gate", "1F", "출입구(안내도 왼쪽)", "Entrance (left on the guide)", (262, 612), S, True, "seatmap", N_SCHEM)
w.p("entrance_r", "gate", "1F", "출입구(안내도 오른쪽)", "Entrance (right on the guide)", (466, 612), S, True, "seatmap", N_SCHEM)
w.p("lobby", "concourse", "1F", "로비", "Lobby", (364, 587), S, True, "seatmap", N_SCHEM)
for n, x in [(3, 205), (4, 294), (5, 435), (6, 522)]: w.p(f"gate_{n}", "gate", "1F", f"GATE {n}", f"GATE {n}", (x, 372), S, True, "seatmap", N_SCHEM)
w.p("seat_wc_left", "seatZone", "1F", "휠체어석(GATE 3과 4 사이, A구역 뒤)", "Wheelchair spaces (between GATE 3 and 4, behind Zone A)", (250, 357), S, True, "seatmap", N_WCSEAT)
w.p("seat_wc_right", "seatZone", "1F", "휠체어석(GATE 5와 6 사이, C구역 뒤)", "Wheelchair spaces (between GATE 5 and 6, behind Zone C)", (480, 357), S, True, "seatmap", N_WCSEAT)
for z, x in [("a", 250), ("b", 364), ("c", 480)]: w.p(f"seat_{z}", "seatZone", "1F", f"{z.upper()}구역(1층)", f"Zone {z.upper()} (1F)", (x, 262), S, True, "seatmap", N_SCHEM)
w.p("restroom_l", "restroom", "1F", "화장실(안내도 왼쪽)", "Restroom (left on the guide)", (177, 252), S, True, "seatmap", N_SCHEM)
w.p("restroom_r", "restroom", "1F", "화장실(안내도 오른쪽)", "Restroom (right on the guide)", (553, 252), S, True, "seatmap", N_SCHEM)
w.p("ticket_office", "infoDesk", "1F", "매표소", "Ticket office", (177, 286), S, True, "seatmap", N_SCHEM)
w.p("cloakroom", "infoDesk", "1F", "물품보관소", "Cloakroom", (177, 320), S, True, "seatmap", T("좌석배치도에 '물품보관소'로 표기됨. 유아차나 휠체어 보관 가능 여부는 확인하지 못함. 좌표는 약식 안내도 위의 위치임.", "Labelled 'cloakroom' on the seat map. Whether strollers or wheelchairs can be stored is not confirmed. The coordinate is the position on the schematic guide."))
w.p("cafeteria", "store", "1F", "카페테리아", "Cafeteria", (553, 320), S, True, "seatmap", N_SCHEM)
for n, x in [(9, 205), (12, 522)]: w.p(f"gate_{n}", "gate", "2F", f"GATE {n}", f"GATE {n}", (x, 455), S, True, "seatmap", N_SCHEM)
for z, x in [("d", 250), ("e", 364), ("f", 480)]: w.p(f"seat_{z}", "seatZone", "2F", f"{z.upper()}구역(2층)", f"Zone {z.upper()} (2F)", (x, 490), S, True, "seatmap", N_SCHEM)
N_WL = T("좌석배치도는 약식 안내도여서 실제 동선, 거리, 단차 유무를 확인할 수 없음.", "The seat map is schematic, so the real path, distance and step-free status cannot be confirmed.")
w.l("entrance_l", "lobby", "door", "seatmap", note=N_WL); w.l("entrance_r", "lobby", "door", "seatmap", note=N_WL)
for n in (3, 4, 5, 6): w.l("lobby", f"gate_{n}", "walk", "seatmap", note=N_WL)
for a, b in [("gate_3", "seat_wc_left"), ("gate_4", "seat_wc_left"), ("gate_5", "seat_wc_right"), ("gate_6", "seat_wc_right"), ("gate_3", "seat_a"), ("gate_4", "seat_a"), ("gate_4", "seat_b"), ("gate_5", "seat_b"), ("gate_5", "seat_c"), ("gate_6", "seat_c")]:
    w.l(a, b, "walk", "seatmap", note=N_WL)
for p in ("restroom_l", "restroom_r", "ticket_office", "cloakroom", "cafeteria"): w.l("lobby", p, "walk", "seatmap", note=N_WL)
N_UP = T("1층 로비에서 2층 GATE로 올라가는 수단(계단, 엘리베이터)은 좌석배치도에 표시되어 있지 않음. 무계단 여부 미확인.", "How to get from the 1F lobby up to the 2F gates (stairs or elevator) is not shown on the seat map. Step-free status unknown.")
w.l("lobby", "gate_9", "walk", "seatmap", note=N_UP); w.l("lobby", "gate_12", "walk", "seatmap", note=N_UP)
for a, b in [("gate_9", "seat_d"), ("gate_9", "seat_e"), ("gate_12", "seat_e"), ("gate_12", "seat_f")]: w.l(a, b, "walk", "seatmap", note=N_WL)
# architectural drawings (level correspondence with the seat map is not confirmed)
N_ARCH = T("무대도면(전체평면도)에 글자로 표기되어 있음. 이 도면의 층과 좌석배치도의 1층, 2층이 어떻게 대응하는지는 확인하지 못함.", "Labelled in text on the stage drawings (overall plan). How this drawing's level corresponds to 1F/2F of the seat map is not confirmed.")
N_LIFT = T("도면에 '리프트'로 표기된 X 표시 사각형. 승객용인지 화물용인지는 도면에 적혀 있지 않음. 현장 확인 필요.", "A crossed box labelled 'lift' on the drawing. The drawing does not say whether it is for passengers or freight. Needs on-site check.")
N_E11 = T("도면에 '11인승'으로 표기된 승강기. 객석 1층 도면과 객석 2층 도면의 대응하는 위치(계단 옆)에 모두 표기되어 있음. 좌석배치도의 층과의 대응은 미확인.", "An elevator labelled '11-person' on the drawing. It is labelled at the corresponding position (next to stairs) on both the lower and upper auditorium drawings. Correspondence with the seat-map floors is not confirmed.")
w.p("gate_main", "gate", "L1", "주출입구", "Main entrance", (0.8822, 0.6659), P, True, "arch1", N_ARCH)
w.p("gate_hall", "gate", "L1", "공연장출입구", "Hall entrance", (0.9013, 0.5624), P, True, "arch1", T("무대도면에 '공연장출입구'로 표기됨. 바로 옆에 계단 기호가 있음. 관객용인지 출연자용인지는 도면에 적혀 있지 않음.", "Labelled 'hall entrance' on the stage drawing. A stair symbol is drawn right next to it. The drawing does not say whether it is for audience or performers."))
w.p("gate_sub", "gate", "L1", "부출입구", "Secondary entrance", (0.126, 0.588), P, True, "arch1", T("무대도면에 '부출입구'로 표기됨. 문 바깥에 계단 기호가 그려져 있음.", "Labelled 'secondary entrance' on the stage drawing. A stair symbol is drawn outside the door."))
w.p("elev_11_l1", "elevator", "L1", "엘리베이터(11인승)", "Elevator (11-person)", (0.3298, 0.4484), P, True, "arch1", N_E11)
w.p("lift_sub_l1", "elevator", "L1", "리프트(부출입구 옆)", "Lift (by the secondary entrance)", (0.202, 0.5933), P, True, "arch1", N_LIFT)
w.p("lift_hall_l1", "elevator", "L1", "리프트(공연장출입구 옆)", "Lift (by the hall entrance)", (0.8319, 0.557), P, True, "arch1", N_LIFT)
w.p("stairs_l1_a", "stairs", "L1", "계단(11인승 엘리베이터 옆)", "Stairs (next to the 11-person elevator)", (0.357, 0.449), P, False, "arch1", T("도면에 명칭이 없고 계단 기호로 판단함.", "No name on the drawing; identified from the stair symbol."))
w.p("elev_11_l2", "elevator", "L2", "엘리베이터(11인승)", "Elevator (11-person)", (0.5422, 0.5926), P, True, "arch2", N_E11)
w.p("stairs_2", "stairs", "L2", "계단실2", "Staircase 2", (0.3972, 0.6115), P, True, "arch2", N_ARCH)
w.p("lounge", "concourse", "L2", "라운지", "Lounge", (0.39, 0.6602), P, True, "arch2", N_ARCH)
w.p("drink_corner", "store", "L2", "음료코너", "Drinks corner", (0.4395, 0.6372), P, True, "arch2", N_ARCH)
N_RRA = T("도면에 명칭이 없고 칸막이와 위생기구 기호로 화장실로 추정함. 장애인 화장실 여부는 확인하지 못함. 현장 확인 필요.", "No name on the drawing; assumed to be a restroom from stall and fixture symbols. Whether an accessible restroom exists is not confirmed. Needs on-site check.")
w.p("restroom_l2_a", "restroom", "L2", "화장실(라운지 쪽, 추정)", "Restroom (lounge side, assumed)", (0.4635, 0.6041), P, False, "arch2", N_RRA)
w.p("restroom_l2_b", "restroom", "L2", "화장실(반대쪽, 추정)", "Restroom (opposite side, assumed)", (0.4635, 0.3147), P, False, "arch2", N_RRA)
w.p("stairs_l2_b", "stairs", "L2", "계단(반대쪽)", "Stairs (opposite side)", (0.3972, 0.3065), P, False, "arch2", T("도면에 명칭이 없고 계단 기호로 판단함.", "No name on the drawing; identified from the stair symbol."))
w.l("elev_11_l1", "elev_11_l2", "elevator", "arch2", stepFree=True, verified=True, note=T("두 도면의 대응하는 위치에 '11인승' 승강기가 표기되어 있음. 운행 여부와 운행 시간은 현장 확인 필요.", "An '11-person' elevator is labelled at the corresponding position on both drawings. Operation and hours need on-site check."))
N_AL = T("같은 도면 안에서 인접해 보이는 시설을 연결한 것으로, 실제 동선과 단차 유무는 확인하지 못함.", "Connects facilities that look adjacent on the same drawing; the real path and step-free status are not confirmed.")
for a, b in [("lounge", "elev_11_l2"), ("lounge", "stairs_2"), ("lounge", "drink_corner"), ("lounge", "restroom_l2_a"), ("elev_11_l1", "stairs_l1_a")]: w.l(a, b, "walk", "arch2" if a == "lounge" else "arch1", note=N_AL)
woori = {
 "id": "woori_art_hall",
 "name": T("우리금융아트홀", "Woori Financial Art Hall"),
 "aliases": ["우리금융아트홀", "우리금융 아트홀", "올림픽공원 우리금융아트홀", "Woori Art Hall"],
 "summary": T("공식 좌석배치도에 1층 A, B, C구역(GATE 3~6)과 2층 D, E, F구역(GATE 9, 12)이 표시되어 있고, 1층 최후열 양쪽에 휠체어 그림이 6개씩(합계 12개) 그려져 있다. 무대도면에는 '11인승' 승강기와 '리프트' 2곳, 주출입구, 부출입구가 표기되어 있다. 좌석배치도의 층과 무대도면의 층이 어떻게 대응하는지, 로비에서 휠체어석까지 단차가 없는지는 공식 자료로 확인하지 못했다.", "The official seat map shows 1F Zones A, B, C (GATE 3-6) and 2F Zones D, E, F (GATE 9, 12), with six wheelchair pictograms on each side of the last 1F row (12 in total). The stage drawings label an '11-person' elevator, two 'lifts', the main entrance and a secondary entrance. How the seat-map floors correspond to the drawing levels, and whether the path from the lobby to the wheelchair spaces is step-free, could not be confirmed from official material."),
 "sources": [
  {"id": "seatmap", "title": "우리금융아트홀 좌석배치도 (form5_12.jpg)", "url": DL + "form5_12.jpg", "retrieved": RET},
  {"id": "arch1", "title": "우리금융아트홀 무대도면 PDF: 전체평면도(객석1층), 2013-11-16, 1/300 (f09_2.zip)", "url": DL + "f09_2.zip", "retrieved": RET},
  {"id": "arch2", "title": "우리금융아트홀 무대도면 PDF: 전체평면도(객석2층), 2013-11-16, 1/280 (f09_2.zip)", "url": DL + "f09_2.zip", "retrieved": RET},
  {"id": "page", "title": "한국체육산업개발 대관&시설자료: 우리금융아트홀", "url": URL_W, "retrieved": RET}],
 "floors": [
  {"id": "1F", "name": T("객석 1층(좌석배치도)", "Auditorium 1F (seat map)"), "planImage": "plan_woori_art_hall_seatmap", "planAspect": round(721 / 645, 4), "sourceId": "seatmap", "note": T("약식 좌석 안내도. 1층과 2층이 한 장에 그려져 있으며 축척이 없음.", "Schematic seat guide. 1F and 2F are drawn on one sheet with no scale.")},
  {"id": "2F", "name": T("객석 2층(좌석배치도)", "Auditorium 2F (seat map)"), "planImage": "plan_woori_art_hall_seatmap", "planAspect": round(721 / 645, 4), "sourceId": "seatmap", "note": T("1층과 같은 약식 좌석 안내도를 사용함.", "Uses the same schematic seat guide as 1F.")},
  {"id": "L1", "name": T("무대도면: 전체평면도(객석 1층)", "Stage drawing: overall plan (auditorium lower level)"), "planImage": "plan_woori_art_hall_l1", "planAspect": round(842 / 1191, 4), "sourceId": "arch1", "note": T("무대와 분장실, 출입구가 그려진 건축 도면(2013년 11월 16일자, 축척 1/300). 좌석배치도의 층과의 대응은 확인하지 못함.", "Architectural drawing showing the stage, dressing rooms and entrances (dated 16 Nov 2013, scale 1/300). Correspondence with the seat-map floors is not confirmed.")},
  {"id": "L2", "name": T("무대도면: 전체평면도(객석 2층)", "Stage drawing: overall plan (auditorium upper level)"), "planImage": "plan_woori_art_hall_l2", "planAspect": round(842 / 1191, 4), "sourceId": "arch2", "note": T("라운지, 음료코너, 계단실2, 11인승 승강기가 표기된 건축 도면(2013년 11월 16일자, 축척 1/280). 좌석배치도의 층과의 대응은 확인하지 못함.", "Architectural drawing labelling the lounge, drinks corner, Staircase 2 and an 11-person elevator (dated 16 Nov 2013, scale 1/280). Correspondence with the seat-map floors is not confirmed.")}],
 "places": w.places, "links": w.links,
 "seatZones": [
  {"id": "wc_left", "placeId": "seat_wc_left", "name": T("휠체어석(GATE 3과 4 사이)", "Wheelchair spaces (between GATE 3 and 4)"), "capacity": 6, "capacityNote": T("좌석배치도에 그려진 휠체어 그림의 개수(6개)를 센 값임. 좌석 수가 글자로 적혀 있지는 않음.", "Counted from the wheelchair pictograms on the seat map (6). The number is not printed in text."), "verified": True, "sourceId": "seatmap"},
  {"id": "wc_right", "placeId": "seat_wc_right", "name": T("휠체어석(GATE 5와 6 사이)", "Wheelchair spaces (between GATE 5 and 6)"), "capacity": 6, "capacityNote": T("좌석배치도에 그려진 휠체어 그림의 개수(6개)를 센 값임. 좌석 수가 글자로 적혀 있지는 않음.", "Counted from the wheelchair pictograms on the seat map (6). The number is not printed in text."), "verified": True, "sourceId": "seatmap"}] +
  [{"id": f"zone_{z}", "placeId": f"seat_{z}", "name": T(f"{z.upper()}구역({fl}층)", f"Zone {z.upper()} ({fl}F)"), "capacity": None, "capacityNote": T("구역별 좌석 수는 좌석배치도에 합계로 적혀 있지 않아 기재하지 않음.", "Per-zone seat totals are not printed on the seat map, so none is given."), "verified": True, "sourceId": "seatmap"} for z, fl in [("a", 1), ("b", 1), ("c", 1), ("d", 2), ("e", 2), ("f", 2)]],
 "evacuation": [
  {"zoneId": "wc_left", "exitPlaceId": "entrance_l", "via": ["gate_3", "lobby"], "stepFree": None, "verified": False, "sourceId": "seatmap", "note": T("평면도만으로는 무계단 여부를 확인할 수 없음. 좌석배치도는 약식 안내도이며 비상구가 표시되어 있지 않음.", "Step-free status cannot be confirmed from the plan alone. The seat map is schematic and shows no emergency exits.")},
  {"zoneId": "wc_right", "exitPlaceId": "entrance_r", "via": ["gate_6", "lobby"], "stepFree": None, "verified": False, "sourceId": "seatmap", "note": T("평면도만으로는 무계단 여부를 확인할 수 없음. 좌석배치도는 약식 안내도이며 비상구가 표시되어 있지 않음.", "Step-free status cannot be confirmed from the plan alone. The seat map is schematic and shows no emergency exits.")}],
}

# ---------------------------------------------------------------- outdoor venues
URL_O = "https://www.ksponco.or.kr/menu.es?mid=a10405050600"
def outdoor(vid, ko, en, aliases, glb, zone_ko, zone_en, zone_note):
    return {
     "id": vid, "name": T(ko, en), "aliases": aliases,
     "summary": T(f"기관 대관 안내 페이지(옥외시설)에는 {ko}의 평면도, 좌석 배치도, 편의시설 위치가 게시되어 있지 않고 실감형 콘텐츠(3D 모델) 파일만 제공된다. 출입구, 화장실, 휠체어 관람 구역, 대피 경로는 공식 자료로 확인하지 못해 현장 확인이 필요하다.", f"The operator's rental page (outdoor facilities) publishes no floor plan, seat map or amenity locations for {en}; only immersive-content (3D model) files are provided. Entrances, restrooms, wheelchair viewing areas and evacuation routes could not be confirmed from official material and need on-site check."),
     "sources": [{"id": "page", "title": "한국체육산업개발 대관&시설자료: 옥외시설", "url": URL_O, "retrieved": RET}, {"id": "model", "title": f"{ko} 실감형 콘텐츠 GLB ({glb})", "url": DL + glb, "retrieved": RET}],
     "floors": [{"id": "G", "name": T("지상(야외)", "Ground (outdoor)"), "planImage": None, "planAspect": 1.0, "sourceId": "page", "note": T("공식 평면도가 없음. 3D 모델의 평면 렌더링 이미지를 연결할 자리.", "No official plan. Placeholder for a top-view render of the 3D model.")}],
     "places": [place("seat_general", "seatZone", "G", zone_ko, zone_en, None, (1, 1), False, "model", zone_note)],
     "links": [],
     "seatZones": [{"id": "general", "placeId": "seat_general", "name": T(zone_ko, zone_en), "capacity": None, "capacityNote": T("공식 평면도에 휠체어석 위치가 표시되어 있지 않음. 공식 평면도와 좌석 배치도 자체가 게시되어 있지 않아 수용 인원도 기재하지 않음.", "Wheelchair positions are not shown on any official plan. No official plan or seat map is published, so no capacity is given."), "verified": False, "sourceId": "model"}],
     "evacuation": [],
    }
lake = outdoor("lakeside_stage", "수변무대", "Lakeside Stage", ["수변무대", "88호수 수변무대", "올림픽공원 수변무대", "Lakeside Stage"], "lake_glb.zip", "관람 구역(돌의자)", "Viewing area (stone seats)", T("3D 모델의 노드 이름에 '1.Stage'와 '돌의자'가 있어 무대와 돌의자 객석이 모델에 포함된 것으로 보임. 구역 구분과 위치 좌표는 공식 자료가 없어 비워 둠.", "The 3D model has nodes named '1.Stage' and 'stone seats', so a stage and stone seating appear to be modelled. Zoning and coordinates are left empty because no official material exists."))
lawn = outdoor("lawn_88", "88잔디마당", "88 Lawn Field", ["88잔디마당", "88 잔디마당", "올림픽공원 88잔디마당", "88 Lawn Field"], "88_glb.zip", "잔디마당 관람 구역(구역 구분 자료 없음)", "Lawn viewing area (no zoning data)", T("고정 객석에 관한 공식 자료가 없음. 3D 모델의 노드 이름에서도 객석이나 무대에 해당하는 이름을 찾지 못함. 위치 좌표는 비워 둠.", "No official material on fixed seating. No node name for seating or a stage was found in the 3D model either. Coordinates are left empty."))

for obj in (sk, woori, lake, lawn):
    with open(os.path.join(VEN, f"venue_{obj['id']}.json"), "w", encoding="utf-8") as f:
        json.dump(obj, f, ensure_ascii=False, indent=2); f.write("\n")
    print("wrote", obj["id"], len(obj["places"]), "places", len(obj["links"]), "links")
