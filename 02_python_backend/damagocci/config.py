import os

BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FACE_MODEL_PATH = os.path.join(BASE_DIR, "models", "face_landmarker.task")
POSE_MODEL_PATH = os.path.join(BASE_DIR, "models", "pose_landmarker_lite.task")
YOLO_MODEL_PATH = os.path.join(BASE_DIR, "models", "yolo26n.onnx")

# 카메라 및 서버 설정
CAMERA_INDEX = 0
CAMERA_RETRY_SECONDS = 2.0    # 카메라를 열지 못하면(권한 대기 등) 이 간격으로 다시 시도
FRAME_WIDTH = 640
FRAME_HEIGHT = 480
HOST = "127.0.0.1"
PORT = 8080

# 추론 임계값 및 쿨다운
COOLDOWN_SECONDS = 5.0
# 이벤트별 쿨다운 (없으면 COOLDOWN_SECONDS). 횟수로 세는 동작은 1회마다 보내므로 0
EVENT_COOLDOWNS = {
    "stretch_neck": 0.0,
    "stretch_waist": 0.0,
    "drowsy_nod": 15.0,
}

# 스트레칭
ARMS_HOLD_SECONDS = 1.5       # 양 팔꿈치가 어깨보다 위인 상태가 이만큼 유지되면 stretch_arms (이후 쿨다운마다 재전송)
ARMS_VIS_SHOULDER = 0.5       # 어깨 visibility — up 진입·유지 모두 필요
ARMS_VIS_ELBOW = 0.5          # 팔꿈치 visibility — 진입(엄격)에만 필요. 유실 시 latch 유지
# stretch_neck: 좌우 yaw(고개 돌리기)는 미탐이 많아 제외. 어깨 쪽으로 크게 기울일 때만 센다.
NECK_TILT_THRESHOLD = 28.0    # 머리를 어깨 쪽으로 기울인 각도(도, 어깨선 대비). 크게 기울인 경우만
WAIST_YAW_THRESHOLD = 32.0    # 상체 회전(도). 20은 앉아서 무게중심만 옮겨도 잘 넘어감 → 32로 상향
WAIST_MAX_HEAD_YAW = 0.15     # |head_yaw|≥이 값 이고 |torso|<허리임계 이면 목만 돌린 것으로 보고 waist 보류
                              # (상체가 허리 임계 이상이면 머리도 돌아가도 waist 인정)
SWING_WINDOW_SECONDS = 5.0    # 목 등: 한쪽 → 반대쪽까지 이 시간 안에 가야 1회
WAIST_SWING_WINDOW = 3.0      # 허리는 창을 더 짧게 (천천히 흔들기·자세 교정 오탐 완화)

# 하품
YAWN_JAW_OPEN = 0.5           # 입 벌림(jawOpen 0~1)이 이 값 이상이면 하품 후보
YAWN_HOLD_SECONDS = 1.5       # 그 상태가 이만큼 유지되면 yawn (입을 다물 때까지 1번만)
# 손으로 입을 가린 하품: 얼굴(입)을 가린 채 MIN~MAX 초 → 손 뗌 + 눈 찡그림
# 턱 괴기 구분: 손이 입보다 확실히 아래면 cover 아님 (Face가 가려진 입을 여전히 찍는 경우가 많아 기하로 판별)
HAND_MOUTH_DISTANCE = 0.35    # 손목·검지 끝과 입 중심 거리(어깨 너비 대비)가 이 이하면 입 근처
YAWN_COVER_BELOW_FRAC = 0.12  # 손 y > 입 y + 어깨×이 값 이면 턱 괴기로 보고 cover yawn 제외
YAWN_COVER_MIN_SECONDS = 3.0  # 짧게 입 만지기 제외 (턱 괴기와 겹치는 짧은 구간도 완화)
YAWN_COVER_MAX_SECONDS = 8.0  # 이보다 길면 턱 괴기·생각하는 자세로 보고 제외
YAWN_EYE_SQUINT = 0.4         # 가린 동안 눈 찡그림/감김(eyeSquint·eyeBlink 0~1) 최대값이 이 이상이어야 함

# 물 마시기
# hold: 음료↔손 / sip: 손↔입 + 음료↔입 (턱 괴기+책상 컵 FP 차단)
DRINK_CUP_DISTANCE = 0.65     # 음료 박스↔손 (어깨 너비 배수) — hold 무장용
DRINK_HAND_MOUTH_FRAC = 0.1   # 손↔입·음료↔입 모두 ≤ 프레임 높이×이 값 (sip 필수, 어깨 무관)
DRINK_HOLD_SECONDS = 0.35     # 이만큼 연속 hold 해야 sip 무장
DRINK_SIP_SECONDS = 0.35      # sip 조건이 이만큼 유지되면 이벤트
DRINK_HOLD_GRACE = 0.8        # hold 끊긴 뒤 sip 허용 여유
DRINK_SIP_GAP = 0.25          # sip 중 짧은 끊김 허용

# 입 앵커 (가림 시 마지막 입 위치 유지)
MOUTH_ANCHOR_ALPHA = 0.35     # live 일 때 입 위치 EMA
MOUTH_ANCHOR_MOVE = 0.12      # 어깨 이동이 어깨 너비 × 이보다 크면 앵커 폐기
MOUTH_ANCHOR_FREEZE = 3.0     # 가림 후 고정 유지 최대 초

# 간식 섭취
SNACK_HAND_MIN_SECONDS = 0.3  # 손-입 접근이 이보다 짧으면 입 만지기로 보고 무시
SNACK_HAND_MAX_SECONDS = 1.5  # 이보다 길면 입 가린 하품·턱 괴기로 보고 무시 (CoverEpisode 와 같은 구간 분석)
SNACK_CHEW_PULSES = 3         # 손이 떨어진 뒤 이만큼의 씹기 펄스(jawOpen 상승→하강)가 모이면 eat_snack
SNACK_CHEW_WINDOW = 4.0       # 씹기 펄스를 모을 시간 (씹는 속도 보통 초당 1~2 회)
SNACK_JAW_ON = 0.12           # 씹기 펄스: jawOpen 이 이 값 이상 올라갔다가
SNACK_JAW_OFF = 0.06          # 이 값 미만으로 내려오면 1 펄스 (하품 기준 0.5/1.5초에는 못 미침)

# 졸음 (눈 감고 끄덕이기)
DROWSY_EYE_CLOSED = 0.5       # 눈 감김(eyeBlink 좌우 평균 0~1)이 이 값 이상이면 감은 것
DROWSY_EYE_CLOSED_SECONDS = 1.0  # 고개를 든 채 이만큼 감고 있다가 고개가 떨어져야 졸음 (일반 깜빡임 0.1~0.3초 제외)
NOD_DROP_DEGREES = 15.0       # 평소 각도보다 이만큼(도) 숙이면 고개가 떨어진 것
NOD_RETURN_SECONDS = 2.0      # 떨어진 뒤 이 시간 안에 다시 들어야 끄덕임 (계속 숙이면 내려다보기)
NOD_BASELINE_ALPHA = 0.05     # 평소 고개 각도 기준선 갱신 속도 (눈 뜨고 고개 든 상태에서만)

# 졸음 (엎드려 자기) — 미사용. 책상 웹캠에선 화면 이탈(away)과 구분 어려워 판정하지 않음.

# Front(맥북) 책상 각도에서 person 이 0.45 아래로 자주 떨어져 away 오탐 → 다소 낮춤
YOLO_CONFIDENCE = 0.30

# 추적 대상 선택
# "largest": 화면에서 가장 큰 사람 / "center_bottom": TARGET_ZONE 안에서 중앙 아래쪽에 가장 가까운 사람
TARGET_MODE = "center_bottom"
# (x 최소, x 최대, 박스 하단 y 최소) - 프레임 대비 비율. 박스 하단 중앙점이 이 영역 안에 있어야 후보
# Front 카메라는 상반신만 잡혀 y2 가 0.6 미만인 경우가 많아 0.35 로 완화
TARGET_ZONE = (0.15, 0.85, 0.35)
TARGET_MIN_AREA = 0.03      # 프레임 대비 박스 면적이 이보다 작으면 무시 (멀리 있는 사람)
TARGET_KEEP_IOU = 0.3       # 이전 대상과 IoU 가 이 이상이면 같은 사람으로 보고 계속 추적
# YOLO 가 잠깐 person 을 놓쳐도 이 시간 동안은 이전 target 유지 (sitting→away 깜빡임 완화)
TARGET_MISS_GRACE = 2.0
# Face 또는 Pose 가 이 시간 안에 보였으면 person 미검출이어도 target/존재 판정 보류
PRESENCE_LANDMARK_HOLD = 3.0

# 존재/자세 판정
# 일반 전이·stand_up 후 away 확정에 필요한 연속 관측 시간 (Face/Pose 홀드가 끝난 뒤부터)
PRESENCE_CONFIRM_SECONDS = 3.0
# sitting 직후 away(stand_up 없이 화면 이탈): 턱 괴기·고개 숙임 오탐 완화용 긴 확정
PRESENCE_AWAY_FROM_SITTING_SECONDS = 20.0
# absent 확정 직후 Flutter 확인 팝업 대기. 취소 없으면 away 확정.
AWAY_PROMPT_SECONDS = 8.0
STAND_SHOULDER_RISE = 0.15  # 앉은 기준선보다 어깨가 이만큼(프레임 높이 비율) 올라가면 서 있음
# 처음 실행·away 이후: 어깨 높이가 이 시간 동안 SIT_STABLE_RANGE 안에서만 움직이면 앉음으로 보고 기준선 설정
SIT_CALIBRATION_SECONDS = 10.0
SIT_STABLE_RANGE = 0.05
SIT_CALIBRATION_MIN_SAMPLES = 10
SIT_BASELINE_ALPHA = 0.02   # 앉아 있을 때 어깨 기준선 갱신 속도

# 디버그 화면 / 프레임 전송
# Flutter 앱이 백엔드를 실행할 때는 DAMAGOCCI_DEBUG_VIEW=0 으로 끈다.
DEBUG_VIEW = os.environ.get("DAMAGOCCI_DEBUG_VIEW", "1") != "0"
JPEG_QUALITY = 70
