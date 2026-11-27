import asyncio
import base64
import math
import os
import time
from collections import deque
import cv2
import torch
import mediapipe as mp
from mediapipe.tasks import python
from mediapipe.tasks.python import vision
from ultralytics import YOLO

from damagocci import config
from damagocci.server.ws_manager import ws_manager
from damagocci.stage import stage
from damagocci.vision.debug_view import DebugWindow, draw_debug
from damagocci.vision.motion import (
    ChewDetector, CoverEpisode, HoldTimer, MouthAnchor, NodDetector, SwingCounter,
    head_pitch_degrees, head_yaw_ratio, line_tilt_degrees, point_to_box_dist, torso_yaw_degrees,
)
from damagocci.vision.presence import (
    ABSENT,
    PRESENT,
    SITTING,
    SOFT_AWAY,
    SOFT_CANCEL,
    STANDING,
    TRANSITION_EVENTS,
    PresenceTracker,
)

# MediaPipe 랜드마크 인덱스
FACE_UPPER_LIP = 13
FACE_LOWER_LIP = 14
FACE_EYE_OUTER_A = 33
FACE_EYE_OUTER_B = 263
POSE_NOSE = 0
POSE_MOUTH_LEFT = 9
POSE_MOUTH_RIGHT = 10
POSE_LEFT_SHOULDER = 11
POSE_RIGHT_SHOULDER = 12
POSE_LEFT_ELBOW = 13
POSE_RIGHT_ELBOW = 14
POSE_LEFT_WRIST = 15
POSE_RIGHT_WRIST = 16
POSE_LEFT_INDEX = 19
POSE_RIGHT_INDEX = 20
POSE_HAND_POINTS = (POSE_LEFT_WRIST, POSE_RIGHT_WRIST, POSE_LEFT_INDEX, POSE_RIGHT_INDEX)
# YOLO 음식/음료 클래스 (6클래스 학습 모델: person/bottle/cup/snack/cocacola/pepsi)
YOLO_FOOD_CLASSES = ("snack",)  # 브랜드는 음료 이벤트용 — 간식 지름길에 넣지 않음
YOLO_DRINK_CLASSES = ("bottle", "cup", "cocacola", "pepsi")
# bottle/cup → 물, 브랜드 클래스 → 각자 이벤트 (merge_dataset 정의와 동일)
DRINK_EVENT_BY_CLASS = {
    "bottle": "drink_water",
    "cup": "drink_water",
    "cocacola": "drink_cocacola",
    "pepsi": "drink_pepsi",
}
DRINK_EVENT_IDS = frozenset(DRINK_EVENT_BY_CLASS.values())
DRINK_COOLDOWN_KEY = "drink"  # drink_* 공통 쿨다운 슬롯


def _iou(a, b) -> float:
    ix1, iy1 = max(a[0], b[0]), max(a[1], b[1])
    ix2, iy2 = min(a[2], b[2]), min(a[3], b[3])
    inter = max(0.0, ix2 - ix1) * max(0.0, iy2 - iy1)
    union = (a[2] - a[0]) * (a[3] - a[1]) + (b[2] - b[0]) * (b[3] - b[1]) - inter
    return inter / union if union > 0 else 0.0

class VisionDetector:
    def __init__(self):
        self.device = self._get_best_device()
        print(f"🚀 AI 추론 디바이스 설정 완료: {self.device.upper()}")
        # 판정에 쓰는 시계. 오프라인 평가(녹화 영상 재생)에서는 가상 시계로 교체된다.
        self._clock = time.time

        self.yolo_model = YOLO(config.YOLO_MODEL_PATH)

        face_options = vision.FaceLandmarkerOptions(
            base_options=python.BaseOptions(model_asset_path=config.FACE_MODEL_PATH),
            num_faces=1,
            output_face_blendshapes=True,
            min_face_detection_confidence=0.5,
            min_tracking_confidence=0.5,
        )
        self.face_landmarker = vision.FaceLandmarker.create_from_options(face_options)

        pose_options = vision.PoseLandmarkerOptions(
            base_options=python.BaseOptions(model_asset_path=config.POSE_MODEL_PATH),
            num_poses=1,
            min_pose_detection_confidence=0.5,
            min_tracking_confidence=0.5,
        )
        self.pose_landmarker = vision.PoseLandmarker.create_from_options(pose_options)

        self.latest_frame = None
        self.target_box = None
        self.target_seen_at = 0.0          # YOLO person 을 마지막으로 확정한 시각
        self.pose_last_seen = 0.0          # Pose 마지막 성공 (away 보류용)
        self.posture = None
        self.sit_shoulder_y = None
        self.calibration_samples = deque()
        self.presence = PresenceTracker(
            config.PRESENCE_CONFIRM_SECONDS,
            config.PRESENCE_AWAY_FROM_SITTING_SECONDS,
            config.AWAY_PROMPT_SECONDS,
        )
        self.arms_hold = HoldTimer()
        self.arms_up_latched = False       # 양팔 up 도달 후 팔꿈치 유실 시에도 up 유지
        self.yawn_hold = HoldTimer()
        self.drink_hold = HoldTimer()       # 음료를 손에 든 시간
        self.drink_sip = HoldTimer()        # 컵이 입 근처에 있는 시간
        self.drink_hold_until = 0.0         # hold 끊긴 뒤 grace 만료 시각
        self.drink_sip_gap_until = 0.0      # sip 조건 끊김 허용 만료 시각
        self.drink_armed = False            # DRINK_HOLD_SECONDS 이상 든 뒤에만 sip 가능
        self.drink_brand = None             # hold 중 sticky YOLO 클래스 (bottle/cup/cocacola/pepsi)
        self.mouth_anchor = MouthAnchor(
            config.MOUTH_ANCHOR_ALPHA, config.MOUTH_ANCHOR_MOVE, config.MOUTH_ANCHOR_FREEZE
        )
        self.snack_chew = ChewDetector(config.SNACK_JAW_ON, config.SNACK_JAW_OFF, config.SNACK_CHEW_PULSES, config.SNACK_CHEW_WINDOW)
        self.snack_cover = CoverEpisode(config.SNACK_HAND_MIN_SECONDS, config.SNACK_HAND_MAX_SECONDS, 0.0)
        self.snack_pending = False         # 손-입 접근이 끝난 뒤 씹기를 기다리는 상태
        self.snack_since = 0.0             # 그 대기 시작 시각 (SNACK_CHEW_WINDOW 초과하면 취소)
        self.snack_food_seen = False       # 접근 중 손 근처에 YOLO 음식이 보였는지 (씹기 대기 없이 바로 확정)
        self.yawn_sent = False
        self.last_yawn_time = 0.0
        self.mouth_cover = CoverEpisode(
            config.YAWN_COVER_MIN_SECONDS, config.YAWN_COVER_MAX_SECONDS, config.YAWN_EYE_SQUINT
        )
        self.nod = NodDetector(
            config.NOD_DROP_DEGREES, config.NOD_RETURN_SECONDS,
            config.DROWSY_EYE_CLOSED_SECONDS, config.NOD_BASELINE_ALPHA,
        )
        self.face_last_seen = 0.0          # Face 마지막 성공 (away 보류·디버그)
        self.neck_tilt_swing = SwingCounter(config.NECK_TILT_THRESHOLD, config.SWING_WINDOW_SECONDS)
        self.waist_swing = SwingCounter(config.WAIST_YAW_THRESHOLD, config.WAIST_SWING_WINDOW)
        self.debug = {
            "boxes": [],
            "arms_held": 0.0,
            "head_yaw": None,
            "head_tilt": None,
            "shoulder_tilt": None,
            "torso_yaw": None,
            "shoulder_y": None,
            "rise": None,
            "calibration": None,
            "jaw_open": None,
            "yawn_held": 0.0,
            "drink_held": 0.0,
            "drink_holding": False,
            "drink_sipping": False,
            "drink_armed": False,
            "drink_cup_at_mouth": False,
            "drink_brand": None,
            "yawn_covering": False,
            "mouth_frozen": False,
            "snack_chewing": False,
            "snack_pending": False,
            "eye_squint": None,
            "eye_closed": None,
            "head_pitch": None,
            "arms_up": False,
            "arms_up_latched": False,
            "stand_blocked": False,
            "landmark_hold": False,
            "waist_blocked_by_head": False,
            "mouth_center": None,
            "shoulder_width": None,
            "mouth_points": None,
            "pose_points": None,
            "pose_named": None,
            "snack_food_seen": False,
            "last_event": None,
            "last_event_time": 0.0,
            "recent_events": [],  # [(event, timestamp), ...] 최근 몇 개
        }

    def _get_best_device(self) -> str:
        if torch.cuda.is_available():
            return "cuda"
        elif torch.backends.mps.is_available():
            return "mps"
        return "cpu"

    # =====================================================================
    # 동작 판정 정리 (현황 + TODO)
    # ---------------------------------------------------------------------
    # [현재 파이프라인]
    # - 프레임 스케줄: YOLO 3프레임마다(전체 프레임) / Face 짝수·Pose 홀수 프레임(대상 crop)
    # - 대상 사람: _select_target (config.TARGET_MODE) → _crop_target 으로 잘라 MediaPipe 에 입력
    #   → 랜드마크는 to_full() 로 "전체 프레임 기준 0~1 좌표"로 변환해서 사용
    # - 이벤트 송신 경로 2가지
    #   (A) 상태 전이 이벤트: presence.py PresenceTracker, 쿨다운 없음
    #       → stand_up / sit_down / away / return
    #       일반·standing→away: PRESENCE_CONFIRM_SECONDS / sitting→away: AWAY_FROM_SITTING
    #   (B) 순간 이벤트: analyze_frame 반환값, 이벤트별 COOLDOWN_SECONDS(5초), ABSENT 중에는 전송 안 함
    #       → 나머지 동작 전부
    # - 이벤트 id 는 Flutter HudAction.id 와 반드시 같아야 함 (다르면 앱에서 무시됨)
    #
    # [공통 원칙]
    # - "한 프레임"이 아니라 "일정 시간 동안의 변화"로 판정 (deque 로 최근 N초 이력 보관).
    #   Face/Pose 는 각각 2프레임에 1번만 돌아가므로 이력 시간은 프레임 수가 아니라 time.time() 기준.
    # - 거리 보정: 어깨 너비(11-12)나 얼굴 높이(10-152)로 나눠 비교.
    # - 동작 겹침(팔 들기 ↔ 일어서기, 하품 ↔ 씹기)은 현재 상태(presence.state)와 우선순위로 정리.
    # - 추가 옵션 필요 시
    #   · FaceLandmarkerOptions(output_face_blendshapes=True)               → jawOpen, eyeBlinkLeft/Right
    #   · FaceLandmarkerOptions(output_facial_transformation_matrixes=True) → 머리 yaw/pitch/roll
    #
    # [랜드마크 인덱스]
    # - Pose : 0 코, 7/8 귀, 9/10 입 좌우, 11/12 어깨, 13/14 팔꿈치, 15/16 손목, 23/24 엉덩이
    # - Face : 1 코끝, 10 이마, 152 턱, 13/14 윗/아랫입술,
    #          왼눈 33,160,158,133,153,144 / 오른눈 362,385,387,263,373,380 (EAR 계산용)
    #
    # ---------------------------------------------------------------------
    # [완료] 상태 전이 (경로 A)
    #
    # 1. 일어서기 "stand_up"  /  2. 앉기 "sit_down"
    #   - 어깨 중심 y 가 앉은 기준선보다 STAND_SHOULDER_RISE 이상 올라가면 standing.
    #   - 기준선: 처음 실행·away 이후 어깨 높이가 SIT_CALIBRATION_SECONDS 동안 안정되면 확정
    #             (그 전까지 상태는 PRESENT = 자세 모름), 앉아 있는 동안 EMA 로 천천히 보정.
    #   - 알려진 한계: 서서 가만히 있다가 시작하면 서 있는 자세를 기준선으로 잡음 (보류).
    #
    # 11. 자리 비움 "away_pending" → (확인/타임아웃) "away" / 복귀 "return"
    #   - YOLO person 미검출이어도 Face/Pose 가 PRESENCE_LANDMARK_HOLD 안에 보이면 target 유지(away 보류).
    #   - standing→absent: PRESENCE_CONFIRM_SECONDS / sitting→absent: PRESENCE_AWAY_FROM_SITTING_SECONDS.
    #   - absent 확정 직후 AWAY_PROMPT_SECONDS 동안 soft 대기(away_pending). 취소·복귀면 away 안 냄.
    #   - 다시 검출 → return. 앉은 채 복귀하면 기준선 재확정 후 sit_down 이 이어서 나감.
    #
    # ---------------------------------------------------------------------
    # [완료] 스트레칭 (경로 B, motion.py)
    #
    # 3. 목 스트레칭 "stretch_neck"  - 횟수형, 쿨다운 0
    #   - 좌우 yaw(고개 돌리기)는 미탐이 많아 제외. 어깨 쪽으로 크게 기울일 때만 센다.
    #   - 값: 눈 바깥 끝(33-263) 선의 기울기 - 어깨(11-12) 선의 기울기 (몸 전체가 기운 건 빼고 머리만).
    #   - SwingCounter: 한쪽(±NECK_TILT_THRESHOLD 도) → SWING_WINDOW_SECONDS 안 반대쪽이면 1회.
    #
    # 4. 팔 들기 "stretch_arms"  - 유지형, 쿨다운 COOLDOWN_SECONDS
    #   - 진입(엄격): 양 어깨·팔꿈치 visibility 충분 + 양 팔꿈치 y < 어깨 y → latch on
    #   - 유지(관대): latch 후 팔꿈치가 사라져도 어깨가 보이면 up 유지.
    #     팔꿈치가 다시 보이며 어깨 아래로 내려오면 / 어깨 유실 / Pose 실패 시 latch off
    #   - ARMS_HOLD_SECONDS 유지 시 전송, 계속 들면 쿨다운마다 재전송
    #
    # 5. 허리 돌리기 "stretch_waist"  - 횟수형, 쿨다운 0
    #   - 값: Pose 3D 좌표(pose_world_landmarks)의 양 어깨 z 차이로 구한 상체 회전 각도.
    #   - SwingCounter: 한쪽(±WAIST_YAW_THRESHOLD 도) → WAIST_SWING_WINDOW 안 반대쪽이면 1회.
    #   - |head_yaw|≥WAIST_MAX_HEAD_YAW 이고 |torso|<허리임계 이면 목만으로 보고 이번 프레임 무시(카운터 유지).
    #     상체가 허리 임계 이상이면 머리가 같이 돌아도 waist 인정.
    #
    # ---------------------------------------------------------------------
    # [완료] 하품 (경로 B)
    #
    # 6. 하품 "yawn"  - 1회 벌림당 1번
    #   - 값: Face blendshape jawOpen (입 벌림 0~1, 얼굴 크기·카메라 거리와 무관).
    #   - jawOpen >= YAWN_JAW_OPEN 이 YAWN_HOLD_SECONDS 이상 유지되면 전송 (말하기·웃기처럼 짧게 벌리는 것과 구분).
    #   - 입을 다물 때까지 다시 보내지 않음. 얼굴 검출이 잠깐 실패해도(고개 젖힘 등) 유지 시간은 이어서 잰다.
    #   - 손으로 입을 가린 하품 (motion.CoverEpisode)
    #     · 손↔입 ≤ 어깨×HAND_MOUTH 이고, 손이 입보다 확실히 아래가 아님(턱 괴기 제외).
    #       Face는 가려도 입 랜드마크를 찍는 경우가 많아 “입 안 보임”은 손 위치 기하로 근사.
    #     · YAWN_COVER_MIN~MAX 초 유지 후 손 뗌 + 가린 중 squint≥YAWN_EYE_SQUINT.
    #     · 음료 근처면 block. 같은 구간 jawOpen yawn 있으면 중복 스킵.
    #   - 한계: 눈을 안 찡그린 가린 하품·입 가린 기침은 오탐/미탐 가능.
    #
    # ---------------------------------------------------------------------
    # [완료] 물 섭취 (경로 B)
    #
    # 9. 음료 섭취 drink_water / drink_cocacola / drink_pepsi  - 한 번의 마심당 1번
    #   - Stage1: 손↔음료 ≤ 어깨×DRINK_CUP 가 DRINK_HOLD_SECONDS 이상 → drink_armed
    #   - Stage2: armed + 손↔입·입↔음료 모두 ≤ 프레임높이×DRINK_HAND_MOUTH_FRAC → sip
    #     턱 괴기(손만 입) + 책상 컵(가짜 hold) 조합 차단.
    #     브랜드: 입 근처 박스 > 손 근처 > sticky. drink_* 는 run_loop 공통 쿨다운 슬롯.
    #   - 판정은 Pose 프레임에서 하고, YOLO 박스는 최근 실행 결과(self.debug["boxes"])를 재사용.
    #   - 한계: 입에 올린 컵을 YOLO 가 놓치면(가림·작기·투명) sip 안 됨. 책상 컵+빨대만은 미탐.
    #
    # ---------------------------------------------------------------------
    # [완료] 졸음 (경로 B)
    #
    # 7. 졸음1 - 눈 감고 끄덕이기 "drowsy_nod"  - 쿨다운 15초 (EVENT_COOLDOWNS)
    #   - 눈 감김: blendshape eyeBlink 좌우 평균 >= DROWSY_EYE_CLOSED.
    #   - 고개 각도(pitch): 이마(10)·턱(152) z 차이로 계산 (motion.head_pitch_degrees), 숙이면 +.
    #     평소 각도는 눈 뜨고 고개 든 상태에서 EMA 로 따라가는 기준선.
    #   - motion.NodDetector: 고개를 든 채 눈을 DROWSY_EYE_CLOSED_SECONDS 이상 감고 있다가
    #     기준선보다 NOD_DROP_DEGREES 이상 숙이고, NOD_RETURN_SECONDS 안에 다시 들면 1회.
    #   - 일반 깜빡임(짧음), 키보드 내려다보기(숙인 뒤 눈이 감겨 보임 + 계속 숙이고 있음)와 구분.
    #   - 한계: 고개를 거의 안 움직이고 조는 경우는 놓침.
    #
    # ---------------------------------------------------------------------
    # [완료] 간식 섭취 (경로 B)
    #
    # 10. 간식 섭취 "eat_snack"  - 손-입 접근 1번당 1번 (쿨다운 COOLDOWN_SECONDS)
    #   - 증거 1: 손이 입 근처에 SNACK_HAND_MIN~MAX_SECONDS 머물다 떨어짐 (motion.CoverEpisode, 눈 찡그림 불필요).
    #   - 증거 2: 접근이 끝난 뒤 SNACK_CHEW_WINDOW 안에 씹기 펄스(jawOpen SNACK_JAW_ON 이상 상승 →
    #     SNACK_JAW_OFF 미만 하강)가 SNACK_CHEW_PULSES 회 이상 모임 (motion.ChewDetector).
    #     하품 기준(0.5 이상 1.5초 유지)에는 못 미치는 작은 진동이라 하품과 충돌하지 않음.
    #   - 지름길: 접근 중 YOLO 음식 클래스가 손 근처에 있으면 씹기를 기다리지 않고 바로 확정.
    #     (과자 봉지류는 COCO 에 없어서 놓칠 수 있음 → 씹기 경로가 기본. 음식 전용 모델은 추후 교체)
    #   - 같은 씹기 세션 재전송 방지: 마지막 전송 뒤 새 손-입 접근이 있어야 다시 셈.
    #   - 컵/병이 입 근처에 있으면 물 마시기로 보고 제외.
    #   - 한계: 입을 잠깐 가렸다 떼는 동작 + 대화 중 턱 움직임이 겹치면 오검출 가능.
    # =====================================================================
    def _select_target(self, persons, w: int, h: int):
        def area_ok(box):
            x1, y1, x2, y2 = box
            return (x2 - x1) * (y2 - y1) / (w * h) >= config.TARGET_MIN_AREA

        candidates = []
        for box in persons:
            if not area_ok(box):
                continue
            if config.TARGET_MODE == "center_bottom":
                x1, y1, x2, y2 = box
                zx_min, zx_max, zy_min = config.TARGET_ZONE
                if not (zx_min <= (x1 + x2) / 2 / w <= zx_max and y2 / h >= zy_min):
                    continue
            candidates.append(box)

        # zone 후보가 없어도 person 이 있으면 가장 큰 박스로 폴백 (Front 상반신 프레이밍)
        if not candidates:
            fallback = [b for b in persons if area_ok(b)]
            if not fallback:
                return None
            candidates = fallback

        if self.target_box is not None:
            best = max(candidates, key=lambda b: _iou(b, self.target_box))
            if _iou(best, self.target_box) >= config.TARGET_KEEP_IOU:
                return best

        if config.TARGET_MODE == "center_bottom" and len(candidates) > 1:
            # zone 안 후보만 있을 때 중앙·하단 우선. fallback 단독이면 그 박스.
            zx_min, zx_max, zy_min = config.TARGET_ZONE
            in_zone = [
                b for b in candidates
                if zx_min <= (b[0] + b[2]) / 2 / w <= zx_max and b[3] / h >= zy_min
            ]
            pool = in_zone or candidates
            return min(pool, key=lambda b: abs((b[0] + b[2]) / 2 / w - 0.5) + (1 - b[3] / h))
        return max(candidates, key=lambda b: (b[2] - b[0]) * (b[3] - b[1]))

    def _crop_target(self, frame):
        """대상 박스(여백 10%)를 잘라 (crop, (x0, y0, cw, ch)) 반환."""
        h, w = frame.shape[:2]
        x1, y1, x2, y2 = self.target_box
        pad_x, pad_y = (x2 - x1) * 0.1, (y2 - y1) * 0.1
        x0, y0 = max(0, int(x1 - pad_x)), max(0, int(y1 - pad_y))
        x3, y3 = min(w, int(x2 + pad_x)), min(h, int(y2 + pad_y))
        return frame[y0:y3, x0:x3], (x0, y0, x3 - x0, y3 - y0)

    def _classify_posture(self, points, visibility, *, block_standing: bool = False):
        """points/visibility: Pose 랜드마크 인덱스 → 전체 프레임 기준 (x, y) / visibility.

        block_standing: 팔 들기 등으로 어깨가 위로 밀릴 때 STANDING 전이를 막고 sit baseline EMA 도 멈춘다.
        """
        if min(visibility[POSE_LEFT_SHOULDER], visibility[POSE_RIGHT_SHOULDER]) < 0.5:
            return None

        shoulder_y = (points[POSE_LEFT_SHOULDER][1] + points[POSE_RIGHT_SHOULDER][1]) / 2
        self.debug["shoulder_y"] = shoulder_y

        if self.sit_shoulder_y is None:
            self.debug["stand_blocked"] = False
            return self._calibrate_sitting(shoulder_y)

        baseline = self.sit_shoulder_y
        rise = baseline - shoulder_y
        would_stand = rise >= config.STAND_SHOULDER_RISE
        if block_standing and would_stand:
            posture = SITTING
            self.debug["stand_blocked"] = True
        else:
            posture = STANDING if would_stand else SITTING
            self.debug["stand_blocked"] = False

        if posture == SITTING and self.presence.state == SITTING and not block_standing:
            # 팔 들기 중에는 변형된 어깨 높이를 앉은 자세로 학습하지 않게 멈춘다
            alpha = config.SIT_BASELINE_ALPHA
            self.sit_shoulder_y = (1 - alpha) * baseline + alpha * shoulder_y

        self.debug["rise"] = rise
        return posture

    def _calibrate_sitting(self, shoulder_y: float):
        """어깨 높이가 SIT_CALIBRATION_SECONDS 동안 거의 안 변하면 앉은 기준선으로 확정하고 SITTING, 아니면 None."""
        now = self._clock()
        samples = self.calibration_samples
        samples.append((now, shoulder_y))
        while samples and now - samples[0][0] > config.SIT_CALIBRATION_SECONDS:
            samples.popleft()

        values = [y for _, y in samples]
        spread = max(values) - min(values)
        if spread > config.SIT_STABLE_RANGE:
            # 크게 움직였으면 그 이전 표본은 버리고 다시 잰다
            while samples and abs(samples[0][1] - shoulder_y) > config.SIT_STABLE_RANGE:
                samples.popleft()
            values = [y for _, y in samples]
            spread = max(values) - min(values)

        elapsed = now - samples[0][0]
        self.debug["calibration"] = (elapsed, spread)
        if elapsed >= config.SIT_CALIBRATION_SECONDS * 0.9 and len(samples) >= config.SIT_CALIBRATION_MIN_SAMPLES:
            self.sit_shoulder_y = sorted(values)[len(values) // 2]
            self._reset_calibration_samples()
            return SITTING
        return None

    def _reset_calibration_samples(self):
        self.calibration_samples.clear()
        self.debug["calibration"] = None

    def _reset_sitting_baseline(self):
        """away 이후에는 자리·카메라가 바뀌었을 수 있으므로 기준선을 다시 잡는다."""
        self.sit_shoulder_y = None
        self.posture = None
        self.debug["rise"] = None
        self._reset_calibration_samples()
        self.nod.reset()
        self.face_last_seen = 0.0
        self.pose_last_seen = 0.0
        self.mouth_anchor.reset()
        self.drink_hold_until = 0.0
        self.drink_sip_gap_until = 0.0
        self.drink_armed = False
        self.drink_brand = None

    def _drink_boxes(self):
        """[(class_name, xyxy), ...]"""
        return [(name, box) for name, _, box in self.debug["boxes"] if name in YOLO_DRINK_CLASSES]

    def _nearest_drink_to_point(self, point_px):
        """점과 가장 가까운 drink 박스. (class_name, dist) 또는 (None, inf)."""
        if point_px is None:
            return None, float("inf")
        best_name, best_dist = None, float("inf")
        for name, box in self._drink_boxes():
            d = point_to_box_dist(point_px, box)
            if d < best_dist:
                best_name, best_dist = name, d
        return best_name, best_dist

    def _nearest_drink_to_hands(self, hand_px, shoulder_width_px: float):
        """손들 중 어느 한 점과도 가장 가까운 drink 박스."""
        if shoulder_width_px <= 0 or not hand_px:
            return None, float("inf")
        best_name, best_dist = None, float("inf")
        for hp in hand_px:
            name, dist = self._nearest_drink_to_point(hp)
            if dist < best_dist:
                best_name, best_dist = name, dist
        return best_name, best_dist

    def _drink_near_hands(self, hand_px, shoulder_width_px: float) -> bool:
        name, dist = self._nearest_drink_to_hands(hand_px, shoulder_width_px)
        if name is None:
            return False
        return dist <= shoulder_width_px * config.DRINK_CUP_DISTANCE

    def _drink_class_at_mouth(self, mouth_px, max_dist_px: float):
        """입 근처 drink 클래스. max_dist_px 이내만. 없으면 None."""
        if max_dist_px <= 0 or mouth_px is None:
            return None
        name, dist = self._nearest_drink_to_point(mouth_px)
        if name is None or dist > max_dist_px:
            return None
        return name

    @staticmethod
    def _drink_event_for_class(name: str | None) -> str:
        if not name:
            return "drink_water"
        return DRINK_EVENT_BY_CLASS.get(name, "drink_water")

    def _drink_blocks_cover(self, w: int, h: int) -> bool:
        """손에 음료가 있거나 입 앵커 근처에 음료가 있으면 cover yawn/snack 억제."""
        mouth = self.debug.get("mouth_center")
        sw = self.debug.get("shoulder_width")
        named = self.debug.get("pose_named") or {}
        if not sw:
            return False
        hand_px = [
            (named[k][0] * w, named[k][1] * h)
            for k in ("l_wrist", "r_wrist", "l_index", "r_index")
            if named.get(k)
        ]
        mouth_px = (mouth[0] * w, mouth[1] * h) if mouth else None
        mouth_limit = h * config.DRINK_HAND_MOUTH_FRAC
        return self._drink_near_hands(hand_px, sw) or (
            self._drink_class_at_mouth(mouth_px, mouth_limit) is not None
        )

    def analyze_frame(self, frame, frame_count: int):
        """(순간 이벤트 목록, 이번 프레임에서 관측된 존재 상태) 반환."""
        events = []
        now = self._clock()
        h, w = frame.shape[:2]

        if frame_count % 3 == 0:
            results = self.yolo_model(
                frame, verbose=False, conf=config.YOLO_CONFIDENCE, imgsz=320, device=self.device
            )[0]
            self.debug["boxes"] = [
                (self.yolo_model.names[int(box.cls)], float(box.conf), box.xyxy[0].tolist())
                for box in results.boxes
            ]
            persons = [box for name, _, box in self.debug["boxes"] if name == "person"]
            selected = self._select_target(persons, w, h)
            landmark_hold = (
                (self.face_last_seen > 0 and now - self.face_last_seen < config.PRESENCE_LANDMARK_HOLD)
                or (self.pose_last_seen > 0 and now - self.pose_last_seen < config.PRESENCE_LANDMARK_HOLD)
            )
            self.debug["landmark_hold"] = landmark_hold
            if selected is not None:
                self.target_box = selected
                self.target_seen_at = now
            elif self.target_box is not None and (
                (now - self.target_seen_at) < config.TARGET_MISS_GRACE or landmark_hold
            ):
                # YOLO person 미검출이어도 grace / Face·Pose 최근 성공이면 이전 박스 유지 (away 보류)
                pass
            else:
                self.target_box = None
            # TODO: YOLO 결과 사용처 → 1·2(person 박스), 8(person 유지), 10(음식)
            # 9(컵/병)는 Pose 프레임에서 손·입 위치와 함께 판정한다.

            # 6. 손-입 cover 중 음료가 입·손 근처면 물 마시기로 보고 yawn/snack cover 제외
            if ((self.mouth_cover.start is not None or self.snack_cover.start is not None)
                    and self._drink_blocks_cover(w, h)):
                self.mouth_cover.block()
                self.snack_cover.block()

            # 10. 간식 지름길: 손이 입을 가린 동안 손 근처에 YOLO 음식이 보이면 씹기를 기다리지 않는다
            mouth_center, shoulder_width = self.debug["mouth_center"], self.debug["shoulder_width"]
            if self.snack_cover.start is not None and mouth_center and shoulder_width:
                for name, _, (x1, y1, x2, y2) in self.debug["boxes"]:
                    if name in YOLO_FOOD_CLASSES and math.dist(
                        ((x1 + x2) / 2, (y1 + y2) / 2), (mouth_center[0] * w, mouth_center[1] * h)
                    ) <= shoulder_width * config.DRINK_CUP_DISTANCE:
                        self.snack_food_seen = True

        if self.target_box is None:
            self.debug["mouth_points"] = None
            self.debug["pose_points"] = None
            self.debug["pose_named"] = None
            self.arms_up_latched = False
            self.arms_hold.update(False, now)
            self.debug["arms_up"] = False
            self.debug["arms_up_latched"] = False
            self.debug["arms_held"] = 0.0
            self.drink_hold.update(False, now)
            self.drink_sip.update(False, now)
            self.drink_brand = None
            self.drink_armed = False
            self.debug["drink_held"] = 0.0
            self.debug["drink_holding"] = False
            self.debug["drink_sipping"] = False
            self.debug["drink_armed"] = False
            self.debug["drink_cup_at_mouth"] = False
            self.debug["drink_brand"] = None
            self.debug["yawn_covering"] = False
            self.snack_pending = False
            self.snack_food_seen = False
            self.snack_cover.update(False, now)
            self.snack_chew.reset()
            self.debug["snack_pending"] = False
            self.debug["snack_food_seen"] = False
            return events, ABSENT

        crop, (x0, y0, cw, ch) = self._crop_target(frame)

        def to_full(lm):
            return (x0 + lm.x * cw) / w, (y0 + lm.y * ch) / h

        rgb_frame = cv2.cvtColor(crop, cv2.COLOR_BGR2RGB)
        mp_image = mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb_frame)

        if frame_count % 2 == 0:
            face_result = self.face_landmarker.detect(mp_image)
            # TODO: Face 결과 사용처 → 3(머리 yaw/roll), 6(jawOpen), 7(눈 감김 + pitch),
            #       8(얼굴 미검출 지속), 9(머리 젖힘), 10(씹기 패턴), 11(미검출 보조 판정)
            if face_result.face_landmarks:
                landmarks = face_result.face_landmarks[0]
                self.face_last_seen = now
                self.target_seen_at = now  # Face 보이면 person miss 타이머 리셋 (away 보류)
                upper = to_full(landmarks[FACE_UPPER_LIP])
                lower = to_full(landmarks[FACE_LOWER_LIP])
                self.debug["mouth_points"] = [upper, lower]
                # Face 입술은 Pose 입보다 정확 — 앵커를 우선 갱신 (어깨는 직전 Pose 값)
                face_mouth = ((upper[0] + lower[0]) / 2, (upper[1] + lower[1]) / 2)
                if self.mouth_anchor.shoulder is not None and (self.mouth_anchor.width or 0) > 0:
                    self.mouth_anchor.update(
                        face_mouth, self.mouth_anchor.shoulder, self.mouth_anchor.width, True, now
                    )
                    self.debug["mouth_center"] = self.mouth_anchor.position
                    self.debug["mouth_frozen"] = False

                # 6. 하품: jawOpen 이 일정 시간 이상 유지, 입을 다물 때까지 1번만
                shapes = {}
                if face_result.face_blendshapes:
                    shapes = {c.category_name: c.score for c in face_result.face_blendshapes[0]}
                jaw_open = shapes.get("jawOpen", 0.0)
                self.debug["jaw_open"] = jaw_open
                yawn_held = self.yawn_hold.update(jaw_open >= config.YAWN_JAW_OPEN, now)
                self.debug["yawn_held"] = yawn_held
                if yawn_held == 0.0:
                    self.yawn_sent = False
                elif yawn_held >= config.YAWN_HOLD_SECONDS and not self.yawn_sent:
                    self.yawn_sent = True
                    self.last_yawn_time = now
                    events.append("yawn")

                # 10. 간식: 대기 중이면 jawOpen 작은 진동(씹기)을 센다
                chewing = False
                if self.snack_pending:
                    if self.snack_chew.update(jaw_open, now):
                        self.snack_pending = False
                        self.snack_chew.reset()
                        events.append("eat_snack")
                        chewing = False
                    else:
                        chewing = self.snack_chew.above
                self.debug["snack_chewing"] = chewing

                # 6. 입 가린 하품용 눈 찡그림 (가린 구간 동안의 최대값을 CoverEpisode 가 보관)
                eye_squint = max(
                    (shapes.get("eyeSquintLeft", 0.0) + shapes.get("eyeSquintRight", 0.0)) / 2,
                    (shapes.get("eyeBlinkLeft", 0.0) + shapes.get("eyeBlinkRight", 0.0)) / 2,
                )
                self.debug["eye_squint"] = eye_squint
                self.mouth_cover.add_squint(eye_squint)

                # 7. 졸음: 고개 든 채 눈 감김 지속 → 고개가 떨어졌다 다시 올라옴
                eye_closed = (shapes.get("eyeBlinkLeft", 0.0) + shapes.get("eyeBlinkRight", 0.0)) / 2
                head_pitch = head_pitch_degrees(landmarks, cw, ch)
                self.debug["eye_closed"] = eye_closed
                self.debug["head_pitch"] = head_pitch
                if self.nod.update(head_pitch, eye_closed >= config.DROWSY_EYE_CLOSED, now):
                    events.append("drowsy_nod")

                # waist 게이트용 (stretch_neck 에는 쓰지 않음)
                self.debug["head_yaw"] = head_yaw_ratio(landmarks)

                # 3. 목 크게 기울이기: 어깨선 대비 눈 선 기울기의 좌우 왕복
                eye_a, eye_b = to_full(landmarks[FACE_EYE_OUTER_A]), to_full(landmarks[FACE_EYE_OUTER_B])
                head_tilt = line_tilt_degrees((eye_a[0] * w, eye_a[1] * h), (eye_b[0] * w, eye_b[1] * h))
                head_tilt -= self.debug["shoulder_tilt"] or 0.0
                self.debug["head_tilt"] = head_tilt
                if self.neck_tilt_swing.update(head_tilt, now):
                    events.append("stretch_neck")
            else:
                self.debug["jaw_open"] = None
                self.debug["eye_squint"] = None
                self.debug["eye_closed"] = None
                self.debug["head_pitch"] = None
                self.debug["mouth_points"] = None
                self.debug["head_yaw"] = None
                self.debug["head_tilt"] = None
        else:
            pose_result = self.pose_landmarker.detect(mp_image)
            # TODO: Pose 결과 사용처 → 1·2(어깨/코 높이), 3(코-어깨 중심), 4(손목·팔꿈치),
            #       5(어깨 너비·z), 8(코/귀가 어깨선 아래), 9·10(손목-입 거리), 11(미검출 보조 판정)
            if pose_result.pose_landmarks:
                p_landmarks = pose_result.pose_landmarks[0]
                self.pose_last_seen = now
                self.target_seen_at = now  # Pose 보이면 person miss 타이머 리셋 (away 보류)
                points = [to_full(lm) for lm in p_landmarks]
                visibility = [lm.visibility or 0.0 for lm in p_landmarks]
                named = {
                    "nose": points[POSE_NOSE],
                    "l_shoulder": points[POSE_LEFT_SHOULDER],
                    "r_shoulder": points[POSE_RIGHT_SHOULDER],
                    "l_elbow": points[POSE_LEFT_ELBOW],
                    "r_elbow": points[POSE_RIGHT_ELBOW],
                    "l_wrist": points[POSE_LEFT_WRIST],
                    "r_wrist": points[POSE_RIGHT_WRIST],
                    "l_index": points[POSE_LEFT_INDEX],
                    "r_index": points[POSE_RIGHT_INDEX],
                    "mouth": tuple((a + b) / 2 for a, b in zip(points[POSE_MOUTH_LEFT], points[POSE_MOUTH_RIGHT])),
                }
                self.debug["pose_named"] = named
                self.debug["pose_points"] = list(named.values())

                left_shoulder, right_shoulder = points[POSE_LEFT_SHOULDER], points[POSE_RIGHT_SHOULDER]
                self.debug["shoulder_tilt"] = line_tilt_degrees(
                    (left_shoulder[0] * w, left_shoulder[1] * h), (right_shoulder[0] * w, right_shoulder[1] * h)
                )

                # 6. 입 가린 하품 / 9. 물 마시기 — MouthAnchor + 2단계 drink
                def px(p):
                    return p[0] * w, p[1] * h

                pose_mouth = tuple((a + b) / 2 for a, b in zip(points[POSE_MOUTH_LEFT], points[POSE_MOUTH_RIGHT]))
                shoulder_center = tuple(
                    (a + b) / 2 for a, b in zip(left_shoulder, right_shoulder)
                )
                shoulder_width_norm = math.dist(left_shoulder, right_shoulder)
                shoulder_width = math.dist(px(left_shoulder), px(right_shoulder))
                hand_px = [px(points[i]) for i in POSE_HAND_POINTS]

                # 손이 현재 입 추정 근처면 Pose 입은 가려진 것으로 보고 앵커 freeze
                probe = self.mouth_anchor.position or pose_mouth
                hand_near_mouth = shoulder_width > 0 and any(
                    math.dist(hp, (probe[0] * w, probe[1] * h))
                    <= shoulder_width * config.HAND_MOUTH_DISTANCE
                    for hp in hand_px
                )
                mouth_live = not hand_near_mouth
                self.mouth_anchor.update(
                    pose_mouth if mouth_live else None,
                    shoulder_center,
                    shoulder_width_norm,
                    mouth_live,
                    now,
                )
                mouth_center = self.mouth_anchor.position or pose_mouth
                self.debug["mouth_center"] = mouth_center
                self.debug["mouth_frozen"] = self.mouth_anchor.frozen
                self.debug["shoulder_width"] = shoulder_width

                mouth_px_cover = (mouth_center[0] * w, mouth_center[1] * h)
                hand_mouth_limit = shoulder_width * config.HAND_MOUTH_DISTANCE
                covering = shoulder_width > 0 and any(
                    math.dist(hp, mouth_px_cover) <= hand_mouth_limit for hp in hand_px
                )
                # 가린 하품: 입 근처이되 손이 턱 아래쪽만 있으면 제외 (얼굴을 가린 자세)
                below_slack = shoulder_width * config.YAWN_COVER_BELOW_FRAC
                yawn_covering = shoulder_width > 0 and any(
                    math.dist(hp, mouth_px_cover) <= hand_mouth_limit
                    and hp[1] <= mouth_px_cover[1] + below_slack
                    for hp in hand_px
                )
                self.debug["yawn_covering"] = yawn_covering

                # Stage 1: 음료가 손에 일정 시간 이상 → drink_armed
                # 브랜드는 "지금 손에 가장 가까운 박스"로 갱신 (화면에 있는 펩시 sticky 금지)
                nearest_name, nearest_dist = self._nearest_drink_to_hands(hand_px, shoulder_width)
                holding = (
                    nearest_name is not None
                    and nearest_dist <= shoulder_width * config.DRINK_CUP_DISTANCE
                )
                hold_t = self.drink_hold.update(holding, now)
                self.debug["drink_holding"] = holding
                self.debug["drink_held"] = hold_t
                if holding:
                    self.drink_brand = nearest_name
                    if hold_t >= config.DRINK_HOLD_SECONDS:
                        self.drink_armed = True
                        self.drink_hold_until = now + config.DRINK_HOLD_GRACE
                held_recently = holding or now < self.drink_hold_until
                if not held_recently:
                    self.drink_armed = False
                    self.drink_brand = None
                self.debug["drink_armed"] = self.drink_armed

                # Stage 2: sip = 손↔입 + 입↔음료 (둘 다 프레임높이×FRAC, 책상 컵+턱 괴기 FP 차단)
                mouth_px = (mouth_center[0] * w, mouth_center[1] * h)
                mouth_limit = h * config.DRINK_HAND_MOUTH_FRAC
                hand_at_mouth = any(math.dist(hp, mouth_px) <= mouth_limit for hp in hand_px)
                mouth_brand = self._drink_class_at_mouth(mouth_px, mouth_limit)
                cup_at_mouth = mouth_brand is not None
                self.debug["drink_cup_at_mouth"] = cup_at_mouth
                sip_raw = (
                    self.drink_armed and held_recently and hand_at_mouth and cup_at_mouth
                )
                if sip_raw:
                    self.drink_sip_gap_until = now + config.DRINK_SIP_GAP
                sipping = sip_raw or (
                    self.drink_armed and held_recently and cup_at_mouth
                    and now < self.drink_sip_gap_until
                )
                sip_t = self.drink_sip.update(sipping, now)
                self.debug["drink_sipping"] = sipping
                # 브랜드: 입 근처 음료 박스 > 손에 든 박스 > sticky
                event_brand = mouth_brand or (nearest_name if holding else None) or self.drink_brand
                self.debug["drink_brand"] = event_brand
                if sip_t >= config.DRINK_SIP_SECONDS:
                    events.append(self._drink_event_for_class(event_brand))

                if self.drink_armed and (holding or held_recently):
                    self.mouth_cover.block()
                    self.snack_cover.block()

                cover_start = self.mouth_cover.start
                if self.mouth_cover.update(yawn_covering, now) and self.last_yawn_time < cover_start:
                    self.last_yawn_time = now
                    events.append("yawn")

                # 10. 간식: 같은 covering 으로 손-입 접근 구간을 잡는다 (시간 조건만 다름)
                if covering and self.snack_cover.start is None:
                    self.snack_food_seen = False      # 새 접근마다 음식 지름길 초기화
                if self.snack_cover.update(covering, now):
                    if self.snack_food_seen:          # 손 근처에 음식이 보였으면 씹기 대기 없이 확정
                        self.snack_food_seen = False
                        events.append("eat_snack")
                    else:
                        self.snack_pending = True     # 접근 끝 → 뒤따르는 씹기를 기다린다
                        self.snack_since = now
                        self.snack_chew.reset()
                elif self.snack_pending and now - self.snack_since > config.SNACK_CHEW_WINDOW:
                    self.snack_pending = False        # 씹기가 뒤따르지 않음 → 취소
                self.debug["snack_pending"] = self.snack_pending
                self.debug["snack_food_seen"] = self.snack_food_seen

                # 4. 팔 들기: 진입은 엄격(양팔 up), 이후 팔꿈치 유실 시에도 latch 유지
                arm_pairs = (
                    (POSE_LEFT_ELBOW, POSE_LEFT_SHOULDER),
                    (POSE_RIGHT_ELBOW, POSE_RIGHT_SHOULDER),
                )
                shoulders_ok = all(
                    visibility[shoulder] >= config.ARMS_VIS_SHOULDER for _, shoulder in arm_pairs
                )
                strict_up = shoulders_ok and all(
                    visibility[elbow] >= config.ARMS_VIS_ELBOW
                    and points[elbow][1] < points[shoulder][1]
                    for elbow, shoulder in arm_pairs
                )
                elbows_lowered = any(
                    visibility[elbow] >= config.ARMS_VIS_ELBOW
                    and points[elbow][1] >= points[shoulder][1]
                    for elbow, shoulder in arm_pairs
                )
                if strict_up:
                    self.arms_up_latched = True
                    arms_up = True
                elif self.arms_up_latched and shoulders_ok and not elbows_lowered:
                    # 기준 도달 후 팔꿈치 visibility 하락 → up 유지
                    arms_up = True
                else:
                    if not shoulders_ok or elbows_lowered:
                        self.arms_up_latched = False
                    arms_up = False
                self.debug["arms_up"] = arms_up
                self.debug["arms_up_latched"] = self.arms_up_latched
                arms_held = self.arms_hold.update(arms_up, now)
                self.debug["arms_held"] = arms_held
                if arms_held >= config.ARMS_HOLD_SECONDS:
                    events.append("stretch_arms")

                # 5. 허리 돌리기: 상체 회전 — 목만 돌릴 때(머리 큼·상체 작음)만 보류
                if pose_result.pose_world_landmarks:
                    torso_yaw = torso_yaw_degrees(pose_result.pose_world_landmarks[0])
                    self.debug["torso_yaw"] = torso_yaw
                    head_yaw = self.debug.get("head_yaw")
                    # 상체가 이미 허리 임계 이상이면 실제 허리 비틀기로 보고 머리 yaw 무시
                    head_blocks_waist = (
                        head_yaw is not None
                        and abs(head_yaw) >= config.WAIST_MAX_HEAD_YAW
                        and abs(torso_yaw) < config.WAIST_YAW_THRESHOLD
                    )
                    self.debug["waist_blocked_by_head"] = head_blocks_waist
                    if head_blocks_waist:
                        pass  # 보류만: reset 하지 않음 (허리 동작 중 고개가 따라가도 진행 유지)
                    elif self.waist_swing.update(torso_yaw, now):
                        events.append("stretch_waist")
                else:
                    self.debug["waist_blocked_by_head"] = False

                posture = self._classify_posture(points, visibility, block_standing=arms_up)
                if posture is not None:
                    self.posture = posture
            else:
                self.debug["pose_points"] = None
                self.debug["pose_named"] = None
                self.debug["torso_yaw"] = None
                self.debug["shoulder_tilt"] = None
                self.debug["waist_blocked_by_head"] = False
                self.drink_hold.update(False, now)
                self.drink_sip.update(False, now)
                if now >= self.drink_hold_until:
                    self.drink_brand = None
                self.debug["drink_held"] = 0.0
                self.debug["drink_holding"] = False
                self.debug["drink_sipping"] = False
                self.debug["drink_brand"] = self.drink_brand
                self.debug["mouth_frozen"] = self.mouth_anchor.frozen
                self.arms_up_latched = False
                self.arms_hold.update(False, now)
                self.debug["arms_up"] = False
                self.debug["arms_up_latched"] = False
                self.debug["arms_held"] = 0.0
                self.debug["stand_blocked"] = False

        # Pose 가 실패해도(예: 일어서서 머리가 화면 밖) 직전 자세를 유지. 기준선을 잡기 전에는 자세 모름.
        return events, self.posture or PRESENT

    def get_latest_frame_base64(self):
        frame = self.latest_frame
        if frame is None:
            return None
        ok, buffer = cv2.imencode(".jpg", frame, [cv2.IMWRITE_JPEG_QUALITY, config.JPEG_QUALITY])
        if not ok:
            return None
        return base64.b64encode(buffer).decode("ascii")

    def get_overlay(self):
        """손거울용 심층안 오버레이. 좌표는 프레임 대비 0~1."""
        frame = self.latest_frame
        h, w = (frame.shape[0], frame.shape[1]) if frame is not None else (1, 1)

        def norm_box(xyxy):
            x1, y1, x2, y2 = xyxy
            return [x1 / w, y1 / h, x2 / w, y2 / h]

        boxes = [
            {"name": name, "conf": round(conf, 3), "xyxy": norm_box(xyxy)}
            for name, conf, xyxy in (self.debug.get("boxes") or [])
        ]
        pose = [
            {"id": key, "x": float(xy[0]), "y": float(xy[1])}
            for key, xy in (self.debug.get("pose_named") or {}).items()
        ]
        mouth = None
        if self.debug.get("mouth_points"):
            mouth = [{"x": float(x), "y": float(y)} for x, y in self.debug["mouth_points"]]
        target = norm_box(self.target_box) if self.target_box is not None else None
        return {
            "width": w,
            "height": h,
            "boxes": boxes,
            "pose": pose,
            "mouth": mouth,
            "target": target,
            "presence": self.presence.state,
        }

    async def _send_event(self, event: str, now: float, **extra):
        print(f"📡 이벤트 전송: {event}")
        payload = {"type": "event", "event": event, "timestamp": now, **extra}
        await ws_manager.broadcast_json(payload)
        self.debug["last_event"] = event
        self.debug["last_event_time"] = now
        recent = self.debug["recent_events"]
        recent.append((event, now))
        del recent[:-8]

    def cancel_away_pending(self) -> bool:
        """Flutter 확인 팝업에서 '아직 자리 있음' 취소."""
        return self.presence.cancel_soft_away()

    def confirm_away_pending(self):
        """Flutter 가 soft 대기 중 부재를 확정. (prev, ABSENT) 또는 None."""
        return self.presence.confirm_soft_away()

    @staticmethod
    def _open_camera():
        cap = cv2.VideoCapture(config.CAMERA_INDEX, cv2.CAP_DSHOW) if os.name == "nt" else cv2.VideoCapture(config.CAMERA_INDEX)
        cap.set(cv2.CAP_PROP_FRAME_WIDTH, config.FRAME_WIDTH)
        cap.set(cv2.CAP_PROP_FRAME_HEIGHT, config.FRAME_HEIGHT)
        cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
        return cap

    async def run_loop(self):
        # macOS 는 처음 카메라 권한을 물을 때 열기가 바로 실패하므로, 권한을 허용할 때까지 다시 시도한다.
        cap = await asyncio.to_thread(self._open_camera)
        if not cap.isOpened():
            print("⚠️ 웹캠을 열 수 없습니다. 카메라 권한을 확인해 주세요. 계속 다시 시도합니다.")
            stage("camera_failed")
        while not cap.isOpened():
            cap.release()
            await asyncio.sleep(config.CAMERA_RETRY_SECONDS)
            cap = await asyncio.to_thread(self._open_camera)

        last_sent_time = {}
        frame_count = 0
        debug_window = DebugWindow(config.DEBUG_VIEW)
        prev_time = time.time()
        fps = 0.0

        stage("camera")
        print("🎥 백엔드 AI 추론 루프 시작...")
        try:
            while True:
                ret, frame = cap.read()
                if not ret:
                    await asyncio.sleep(0.01)
                    continue

                self.latest_frame = frame
                frame_count += 1
                events, observed = await asyncio.to_thread(self.analyze_frame, frame, frame_count)

                now = time.time()
                transition = self.presence.update(observed, now)
                if transition:
                    kind = transition[0]
                    if kind == SOFT_AWAY:
                        print("🧍 soft away → away_pending")
                        await self._send_event(
                            "away_pending",
                            now,
                            timeout=config.AWAY_PROMPT_SECONDS,
                        )
                    elif kind == SOFT_CANCEL:
                        print("🧍 soft away 취소")
                        await self._send_event("away_dismissed", now)
                    else:
                        print(f"🧍 상태 변경: {transition[0]} → {transition[1]}")
                        if transition[1] == ABSENT:
                            self._reset_sitting_baseline()
                        for transition_event in TRANSITION_EVENTS.get(transition, []):
                            await self._send_event(transition_event, now)

                # 사람이 없는 동안(하드 ABSENT)에는 다른 이벤트를 보내지 않음. soft 대기는 전송 유지.
                if self.presence.state != ABSENT:
                    for event in events:
                        cooldown = config.EVENT_COOLDOWNS.get(event, config.COOLDOWN_SECONDS)
                        slot = DRINK_COOLDOWN_KEY if event in DRINK_EVENT_IDS else event
                        if now - last_sent_time.get(slot, 0) >= cooldown:
                            await self._send_event(event, now)
                            last_sent_time[slot] = now

                now = time.time()
                fps = 0.9 * fps + 0.1 * (1.0 / max(now - prev_time, 1e-6))
                prev_time = now

                if debug_window.enabled:
                    debug_window.show(draw_debug(self, frame, fps, debug_window.focus_index))

                await asyncio.sleep(0.001)
        finally:
            cap.release()
            cv2.destroyAllWindows()
