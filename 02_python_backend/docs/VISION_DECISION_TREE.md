# 비전 판정 분기

책상 앞 웹캠(상반신) 기준으로, 백엔드가 프레임마다 어떻게 상태를 정하고 이벤트를 보내는지를 정리한 문서다.

관련 코드:

- [`damagocci/vision/detector.py`](../damagocci/vision/detector.py) — 프레임 분석·이벤트 후보
- [`damagocci/vision/presence.py`](../damagocci/vision/presence.py) — 존재/자세 3초 확정
- [`damagocci/vision/motion.py`](../damagocci/vision/motion.py) — HoldTimer / SwingCounter / Nod / DeskSleep / Chew 등
- [`damagocci/config.py`](../damagocci/config.py) — 임계값

이벤트 id는 Flutter `HudAction.id`와 같아야 한다.

---

## 1. 프레임마다 공통 흐름

```mermaid
flowchart TD
  Frame[카메라 프레임] --> YOLO{"frame % 3 == 0?"}
  YOLO -->|yes| Detect[YOLO 검출]
  YOLO -->|no| KeepBox[이전 boxes/target 재사용]
  Detect --> SelectTarget[_select_target person]
  KeepBox --> HasTarget{target_box 있음?}
  SelectTarget --> HasTarget
  HasTarget -->|없음| Absent[observed = absent]
  HasTarget -->|있음| Crop[대상 crop]
  Crop --> EvenOdd{"짝수 프레임?"}
  EvenOdd -->|짝수| Face[FaceLandmarker]
  EvenOdd -->|홀수| Pose[PoseLandmarker]
  Face --> EventsFace[순간 이벤트 후보]
  Pose --> EventsPose[순간 이벤트 후보 + posture]
  EventsFace --> Out[events, observed]
  EventsPose --> Out
  Absent --> Out
  Out --> Presence[PresenceTracker 3초 확정]
  Presence --> PathA[경로 A 전이 이벤트]
  Out --> PathB{state != absent?}
  PathB -->|yes| Cooldown[쿨다운 후 경로 B 전송]
  PathB -->|no| DropB[경로 B 버림]
```

| 단계 | 동작 |
|---|---|
| YOLO | 3프레임마다. `person`으로 추적 대상, `bottle` / `cup` / `cocacola` / `pepsi` / `snack`은 물·간식용 |
| 대상 | `TARGET_MODE=center_bottom`, `TARGET_ZONE`, `TARGET_MIN_AREA` → TARGET. 없으면 즉시 `absent` |
| MediaPipe | TARGET crop만 입력. Face는 짝수, Pose는 홀수 프레임 (한 프레임에 둘 다 안 돌림) |
| 좌표 | crop 랜드마크는 `to_full()`로 전체 프레임 기준 0~1로 변환 |

송신 경로 두 갈래:

- **경로 A (상태 전이)**: `sit_down` / `stand_up` / `away` / `return` — 쿨다운 없음, `PRESENCE_CONFIRM_SECONDS`(3초) 유지 후 확정
- **경로 B (순간 동작)**: 나머지 이벤트 — `presence.state == absent`면 전송 안 함. 기본 쿨다운 `COOLDOWN_SECONDS`(5초). 예외: `stretch_neck`·`stretch_waist` 0초, `drowsy_nod` 15초

공통 원칙:

- 한 프레임이 아니라 **시간 구간**으로 판정 (`time.time()` 기준; Face/Pose는 각각 2프레임에 1번)
- 거리는 어깨 너비 등으로 정규화
- 겹치는 동작은 게이트·우선순위로 정리 (아래 §5)

---

## 2. 경로 A — 존재·자세 상태

관측값 `observed` → 3초 유지 → `presence.state` 확정.

| observed | 의미 |
|---|---|
| `absent` | person TARGET 없음 |
| `present` | 사람은 있는데 sit 기준선 미확정 (캘리브 중) |
| `sitting` | 어깨 중심 y가 기준선 근처 (`rise` &lt; `STAND_SHOULDER_RISE` 0.15) |
| `standing` | `rise` ≥ 0.15. **단 `arms_up`이면 standing 금지 → sitting 유지** |

```mermaid
stateDiagram-v2
  [*] --> None
  None --> sitting: sit 캘리브 완료
  None --> present: 사람만 잡힘
  present --> sitting: 어깨 10초 안정
  present --> absent: 3초 미검출
  sitting --> standing: rise 3초
  standing --> sitting: 어깨 내려옴 3초
  sitting --> absent: 3초 미검출
  standing --> absent: 3초 미검출
  absent --> present: 복귀 후 캘리브 전
  absent --> sitting: 복귀+바로 앉음 확정
```

전이 → 이벤트 (`TRANSITION_EVENTS`):

| 전이 | 이벤트 |
|---|---|
| → `sitting` | `sit_down` (복귀면 `return` + `sit_down`) |
| `sitting` → `standing` | `stand_up` |
| → `absent` | `away` (+ sit 기준선·nod·sleep 리셋) |
| `absent` → 사람 | `return` |

sit 기준선:

- 처음 실행·`away` 이후 어깨가 `SIT_CALIBRATION_SECONDS`(10초) 동안 `SIT_STABLE_RANGE` 안에서만 움직이면 확정
- 앉아 있는 동안 EMA(`SIT_BASELINE_ALPHA`)로 천천히 보정
- **팔 들기 중(`arms_up`)에는 EMA 중지** — 변형된 어깨 높이를 앉은 자세로 학습하지 않음

알려진 한계: 서서 가만히 시작되면 서 있는 어깨를 기준선으로 잡을 수 있음 (보류).

---

## 3. 경로 B — Face 프레임 (짝수)

얼굴 검출 성공 시에만 아래를 갱신한다.

```mermaid
flowchart TD
  FaceOK[Face 성공] --> Jaw[jawOpen]
  Jaw -->|">=0.5 for 1.5s"| YawnA[yawn]
  Jaw --> Chew[씹기 펄스]
  Chew -->|pending 중 3펄스/4s| Snack[eat_snack]
  FaceOK --> Blink[eyeBlink]
  FaceOK --> Pitch[head pitch]
  Blink --> Nod[NodDetector]
  Pitch --> Nod
  Nod -->|눈감고 끄덕| Drowsy[drowsy_nod]
  FaceOK --> Yaw[head yaw]
  FaceOK --> Tilt[head tilt]
  Yaw --> NeckSwing{torso yaw < 7deg?}
  Tilt --> NeckSwing
  NeckSwing -->|왕복 1회| Neck[stretch_neck]
```

| 이벤트 | 조건 요약 |
|---|---|
| `yawn` (입 벌림) | `jawOpen` ≥ 0.5 를 1.5초 유지. 다물 때까지 1회. 얼굴이 잠깐 끊겨도 HoldTimer는 이어짐 |
| `drowsy_nod` | 고개 든 채 눈 감김 ≥1초 → 기준선 대비 숙임 ≥15° → 2초 안 복귀. 쿨다운 15초 |
| `stretch_neck` | (a) head yaw ±0.18 왕복, 단 torso yaw &lt; 7° 일 때만 / (b) head tilt ±15°(어깨선 대비) 왕복. 창 5초. 쿨다운 0 |
| `eat_snack` (씹기 확정) | Pose에서 `snack_pending`이 켜진 뒤, jawOpen 0.12↑→0.06↓ 펄스 3회 / 4초 |

얼굴 실패 시: jaw/eye/pitch/yaw 디버그는 클리어. yawn HoldTimer는 유지.

---

## 4. 경로 B — Pose 프레임 (홀수)

```mermaid
flowchart TD
  PoseOK[Pose 성공] --> Cover{손 at 입?}
  Cover -->|Cover 1.5~6s + squint| YawnB[yawn]
  Cover -->|Cover 0.3~1.5s| SnackPath{음식 YOLO?}
  SnackPath -->|yes| SnackFast[eat_snack]
  SnackPath -->|no| Pending[snack_pending]
  PoseOK --> Drink{컵+손+입}
  Drink -->|0.5s| DrinkEv[drink_water]
  PoseOK --> Arms[arms_up 양 팔꿈치 above 어깨]
  Arms -->|1.5s| StretchArms[stretch_arms]
  Arms --> GateStand[stand 게이트]
  PoseOK --> Torso[torso yaw 왕복]
  Torso --> Waist[stretch_waist]
  PoseOK --> Classify[_classify_posture]
  GateStand --> Classify
```

Pose 분기 **처리 순서** (의도적):

1. 손-입 커버 → cover yawn / snack 경로
2. `drink_water`
3. **`arms_up` 계산** (이후 stand 게이트에 사용)
4. `stretch_waist`
5. `_classify_posture(..., block_standing=arms_up)`

| 이벤트 | 조건 요약 |
|---|---|
| `yawn` (손 가림) | 손목·검지가 입 중심에서 어깨너비×0.35 이내, 1.5~6초 유지 후 손 떨어짐 + 그 사이 squint/blink max ≥ 0.4. 같은 구간 jawOpen yawn이 이미 나갔으면 중복 안 냄 |
| `eat_snack` | 손-입 0.3~1.5초 후 떨어짐 → (a) 접근 중 YOLO `snack` 등이 손 근처면 즉시 / (b) 아니면 `snack_pending` 후 Face 씹기 |
| `drink_water` | YOLO 음료 박스 중심이 손 근처(×0.4)이고 입 근처(×0.6), 0.5초 유지 |
| `stretch_arms` | **양팔** 팔꿈치 y &lt; 어깨 y, visibility ≥ 0.5, 1.5초 유지. 이후 쿨다운마다 재전송 |
| `sleep_on_desk` | **미판정**. 엎드리면 화면 이탈(`away`)과 구분하기 어려워 사용하지 않음 |
| `stretch_waist` | world 어깨 z로 torso yaw ±20° 왕복, 창 5초. 쿨다운 0 |

YOLO 클래스 매핑 (학습 모델 6클래스):

- 음식: `snack`, `cocacola`, `pepsi` → 간식 지름길 (`YOLO_FOOD_CLASSES`)
- 음료: `bottle`, `cup`, `cocacola`, `pepsi` → 물 마시기 / cover block (`YOLO_DRINK_CLASSES`)

---

## 5. 교차 게이트

| 상황 | 막는 것 | 이유 |
|---|---|---|
| 컵/음료가 입·손 근처 | yawn cover, snack cover | 물 마시기를 하품/간식으로 오인 방지 |
| `arms_up` | `standing` 전이, sit EMA | 팔 들기 ↔ 기립 오탐 (상반신 웹캠) |
| `ABSENT` | 경로 B 전부 전송 안 함 | 자리 비움 중 노이즈 |
| 같은 cover 구간에서 yawn 이미 전송 | cover yawn 재전송 | 중복 방지 |

---

## 6. 한 줄 요약

1. **사람 있나?** → 없으면 `away` 쪽만
2. **앉/서 기준 잡혔나?** → 잡히기 전엔 `present`, sleep 불가
3. **짝수: 얼굴 표정·고개** → yawn / nod / neck / snack 씹기
4. **홀수: 몸·손·물체** → arms / drink / snack 접근 / waist / sit·stand
5. **게이트**로 겹침 정리 후, **3초(상태) / 쿨다운(동작)** 지나야 WebSocket으로 전송

---

## 참고: 디버그 화면

[`damagocci/vision/debug_view.py`](../damagocci/vision/debug_view.py)

- 왼쪽: 공통(FPS, presence) + 확인 중인 동작(1–9 / `[` `]`)과 그 동작 관련 수치만
- 오른쪽: 최근 `EVENT` + live 진행 후보
- 추론은 포커스와 무관하게 전부 계속 돈다
