import asyncio
import base64
import math
import os
import time
from collections import deque
from datetime import datetime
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
    box_covers_point, head_pitch_degrees, head_yaw_ratio, line_tilt_degrees,
    point_to_box_dist, segment_hits_box, torso_yaw_degrees,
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
            config.STAND_CONFIRM_SECONDS,
            config.SIT_CONFIRM_SECONDS,
        )
        self.stand_rising_latched = False  # standup 확정 전 rising만 유지 (확정 후 유실→away)
        self.stand_rising_since = 0.0
        self._prev_shoulder_y = None
        self.shoulder_stable_samples = deque()  # 어깨 안정 → 앉음 재잠금
        self.resit_hold = HoldTimer()         # standing→sitting: 어깨+정면/앉은높이
        self.resit_gap_until = 0.0
        self.resit_latched = False            # 재앉기 성공 후 presence 확정까지 SITTING 고정
        self.arms_hold = HoldTimer()
        self.arms_up_latched = False       # 양팔 up 도달 후 팔꿈치 유실 시에도 up 유지
        self.yawn_hold = HoldTimer()
        # 섭취: 손–입 선분∩박스 → armed / 박스가 입 가림 → 확정 (스낵은 씹기도)
        self.drink_arm = HoldTimer()
        self.drink_mouth = HoldTimer()
        self.drink_arm_until = 0.0
        self.drink_mouth_gap_until = 0.0
        self.drink_armed = False
        self.drink_brand = None
        self.snack_arm = HoldTimer()
        self.snack_mouth = HoldTimer()
        self.snack_arm_until = 0.0
        self.snack_mouth_gap_until = 0.0
        self.snack_armed = False
        self.snack_chew = ChewDetector(
            config.SNACK_JAW_ON, config.SNACK_JAW_OFF, config.SNACK_CHEW_PULSES, config.SNACK_CHEW_WINDOW
        )
        # YOLO snack 미탐 보완: 손→입(짧게) 후 손 떼면 씹기 대기
        self.snack_hand = CoverEpisode(
            config.SNACK_HAND_MIN_SECONDS, config.SNACK_HAND_MAX_SECONDS, 0.0
        )
        self.snack_pending = False         # 손→입 또는 박스 armed 직후 씹기 대기
        self.snack_since = 0.0
        self.mouth_anchor = MouthAnchor(
            config.MOUTH_ANCHOR_ALPHA, config.MOUTH_ANCHOR_MOVE, config.MOUTH_ANCHOR_FREEZE
        )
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
            "sit_relock": None,
            "jaw_open": None,
            "yawn_held": 0.0,
            "drink_held": 0.0,
            "drink_holding": False,
            "drink_sipping": False,
            "drink_armed": False,
            "drink_cup_at_mouth": False,
            "drink_brand": None,
            "snack_held": 0.0,
            "snack_holding": False,
            "snack_armed": False,
            "snack_box_at_mouth": False,
            "snack_hand_at_mouth": False,
            "snack_sipping": False,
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
            "stand_rising": False,
            "face_frontal": False,
            "resit": None,
            "landmark_hold": False,
            "waist_blocked_by_head": False,
            "mouth_center": None,
            "shoulder_width": None,
            "mouth_points": None,
            "pose_points": None,
            "pose_named": None,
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
    # 1–2. sit_down / stand_up / away  (경로 A)
    #   sitting ──상승──► standing ──유실──► away ──복귀──► sitting(bootstrap)
    #      ▲               │
    #      │    재앉기: 어깨 보임 + 얼굴 정면(짧게) 또는 어깨 안정 N초
    #      │              → sit_down + 기준선 스냅 (허리 펴 앉기 OK)
    #      └───────────────┘
    #   - standup 확정 후 유실: sit_down 내지 않고 away
    #   - standing 중 기준선 EMA 안 함
    #
    # 11. away_pending → away / return+sit_down
    #   - standing→absent: PRESENCE_CONFIRM / sitting→absent: AWAY_FROM_SITTING
    #   - soft 대기 후 away. 복귀 시 기준선 리셋 → sit_down.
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
    # [완료] 음료·간식 섭취 (경로 B) — YOLO 박스 기하 (손↔입 거리 미사용)
    #
    # 9. 음료 drink_water / drink_cocacola / drink_pepsi  - 한 번의 마심당 1번
    #   - Stage1: 손–입 선분과 음료 박스가 교차(INGEST_ARM_SECONDS) → drink_armed + brand sticky
    #   - Stage2: armed 중 음료 박스가 입을 가림(INGEST_MOUTH_SECONDS) → drink_*
    #   - drink_* 는 run_loop 공통 쿨다운 슬롯. YOLO 박스는 최근 self.debug["boxes"] 재사용.
    #   - 한계: 입에 올린 컵을 YOLO 가 놓치면 sip 안 됨.
    #
    # 10. 간식 "eat_snack"  - 1회당 최대 1번 (쿨다운 COOLDOWN_SECONDS)
    #   - (A) YOLO: 손–입 선분∩snack → armed / 입이 snack 박스로 가림 → 확정
    #   - (B) 손→입: 손↔입 ≤ 어깨×HAND_MOUTH 를 SNACK_HAND_MIN~MAX 유지 후 손 뗌
    #         → 씹기 창 시작. 창 안 SNACK_CHEW_* 펄스 → eat_snack (YOLO snack 없어도 OK)
    #   - 음료 armed면 손→입·yawn cover block.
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

    def _latch_stand_rising(self, now: float):
        if not self.stand_rising_latched:
            self.stand_rising_latched = True
            self.stand_rising_since = now
        self.shoulder_stable_samples.clear()
        self.debug["stand_rising"] = True

    def _clear_stand_rising(self):
        self.stand_rising_latched = False
        self.stand_rising_since = 0.0
        self.debug["stand_rising"] = False

    def _stand_rising_active(self, now: float) -> bool:
        """standup 확정 전 rising만. 확정 후에는 False → 유실 시 away."""
        if not self.stand_rising_latched:
            return False
        if self.presence.state == STANDING:
            self._clear_stand_rising()
            return False
        if now - self.stand_rising_since > config.STAND_LATCH_HOLD:
            self._clear_stand_rising()
            return False
        return True

    def _push_shoulder_sample(self, shoulder_y: float, now: float):
        """긴 relock 윈도우만큼 샘플 유지. 짧은 adjust 판정은 같은 버퍼에서 슬라이스."""
        samples = self.shoulder_stable_samples
        samples.append((now, shoulder_y))
        while samples and now - samples[0][0] > config.SIT_RELOCK_SECONDS:
            samples.popleft()
        return samples

    def _shoulders_stable(
        self,
        shoulder_y: float,
        now: float,
        *,
        window: float | None = None,
        push: bool = True,
    ):
        """(안정 여부, elapsed, spread). 안정이면 기준선으로 쓸 median도 함께."""
        win = window if window is not None else config.SIT_RELOCK_SECONDS
        if push:
            self._push_shoulder_sample(shoulder_y, now)
        recent = [(t, y) for t, y in self.shoulder_stable_samples if now - t <= win]
        min_n = 3 if win <= config.SIT_ADJUST_SECONDS else config.SIT_CALIBRATION_MIN_SAMPLES
        if len(recent) < min_n:
            if window is None:
                self.debug["sit_relock"] = (0.0, None)
            return False, 0.0, None, None
        elapsed = now - recent[0][0]
        values = [y for _, y in recent]
        spread = max(values) - min(values)
        if window is None:
            self.debug["sit_relock"] = (elapsed, spread)
        if elapsed < win * 0.9 or spread > config.SIT_STABLE_RANGE:
            return False, elapsed, spread, None
        return True, elapsed, spread, sorted(values)[len(values) // 2]

    def _snap_sit_baseline(self, shoulder_y: float, *, latch_resit: bool = False):
        self.sit_shoulder_y = shoulder_y
        self.shoulder_stable_samples.clear()
        self.resit_hold.update(False, self._clock())
        self.resit_gap_until = 0.0
        if latch_resit:
            self.resit_latched = True
        self._clear_stand_rising()

    def _clear_resit_latch(self):
        self.resit_latched = False
        self.resit_gap_until = 0.0
        self.resit_hold.update(False, self._clock())

    def _face_frontal(self, now: float) -> bool:
        """최근 Face 의 head_yaw 가 작으면 카메라 정면."""
        yaw = self.debug.get("head_yaw")
        if yaw is None or self.face_last_seen <= 0:
            return False
        if now - self.face_last_seen > config.SIT_FACE_FRESH_SECONDS:
            return False
        return abs(yaw) <= config.SIT_FACE_YAW_MAX

    def _bootstrap_sitting(self, shoulder_y: float):
        """첫 등장·away 복귀: 짧게 보이면 앉음 + 기준선."""
        now = self._clock()
        samples = self.calibration_samples
        samples.append((now, shoulder_y))
        while samples and now - samples[0][0] > config.SIT_BOOTSTRAP_SECONDS:
            samples.popleft()
        values = [y for _, y in samples]
        elapsed = now - samples[0][0] if samples else 0.0
        spread = (max(values) - min(values)) if values else 0.0
        self.debug["calibration"] = (elapsed, spread)
        if elapsed >= config.SIT_BOOTSTRAP_SECONDS * 0.8 and len(samples) >= 3:
            self._snap_sit_baseline(sorted(values)[len(values) // 2])
            self.calibration_samples.clear()
            self.debug["calibration"] = None
            return SITTING
        return None

    def _classify_posture(self, points, visibility, *, block_standing: bool = False):
        """sit/stand 관측값. presence 확정은 PresenceTracker 가 담당."""
        now = self._clock()
        if min(visibility[POSE_LEFT_SHOULDER], visibility[POSE_RIGHT_SHOULDER]) < 0.5:
            self.shoulder_stable_samples.clear()
            # latch 중이면 어깨 잠깐 유실돼도 SITTING 유지 (presence 타이머 리셋 방지)
            if self.resit_latched and self.presence.state == STANDING:
                self.debug["resit"] = -1.0
                return SITTING
            # 짧은 유실은 gap 으로 버티고, gap 끝난 뒤에만 resit 리셋
            if now >= self.resit_gap_until:
                self.resit_hold.update(False, now)
                self.debug["resit"] = None
            else:
                held = self.resit_hold.update(True, now)
                self.debug["resit"] = held
            return None

        shoulder_y = (points[POSE_LEFT_SHOULDER][1] + points[POSE_RIGHT_SHOULDER][1]) / 2
        self.debug["shoulder_y"] = shoulder_y
        self.debug["stand_blocked"] = False
        face_ok = self._face_frontal(now)
        self.debug["face_frontal"] = face_ok

        # --- 1) 기준선 없음: 앉음으로 시작 ---
        if self.sit_shoulder_y is None:
            self._prev_shoulder_y = shoulder_y
            self.debug["rise"] = None
            self.debug["stand_rising"] = False
            self.debug["resit"] = None
            return self._bootstrap_sitting(shoulder_y)

        baseline = self.sit_shoulder_y
        rise = baseline - shoulder_y
        rising_th = config.STAND_SHOULDER_RISE * config.STAND_RISING_FRAC
        would_stand = rise >= config.STAND_SHOULDER_RISE
        rising = rise >= rising_th
        if self._prev_shoulder_y is not None and (self._prev_shoulder_y - shoulder_y) >= rising_th:
            rising = True
        self._prev_shoulder_y = shoulder_y
        self.debug["rise"] = rise

        state = self.presence.state
        stable, _, _, median_y = self._shoulders_stable(shoulder_y, now)
        at_sit_height = rise < rising_th  # 이미 앉은 높이 (화면 rise≈0)

        # 재앉기 latch: presence 가 SITTING 확정될 때까지 SITTING 관측 유지
        if self.resit_latched and state == STANDING and not (would_stand or rising):
            self.debug["resit"] = -1.0  # latched
            self.debug["stand_rising"] = False
            if not block_standing:
                alpha = config.SIT_BASELINE_ALPHA
                self.sit_shoulder_y = (1 - alpha) * baseline + alpha * shoulder_y
            return SITTING
        if would_stand or rising:
            self._clear_resit_latch()

        # --- 2a) standup 후 재앉기: 어깨 + (정면 또는 앉은 높이) ---
        resit_raw = (
            not block_standing
            and state == STANDING
            and (face_ok or at_sit_height)
        )
        if resit_raw:
            self.resit_gap_until = now + config.SIT_RESIT_GAP
        resit_active = resit_raw or (state == STANDING and now < self.resit_gap_until)
        resit_t = self.resit_hold.update(resit_active, now)
        self.debug["resit"] = resit_t if resit_active or resit_t > 0 else None
        if resit_active and resit_t >= config.SIT_RESIT_HOLD_SECONDS:
            self._snap_sit_baseline(shoulder_y, latch_resit=True)
            self.debug["rise"] = 0.0
            self.debug["stand_rising"] = False
            return SITTING

        # --- 2b) sitting 중 어깨 안정 → 기준선 스냅 (허리 펴기 포함)
        #     standing 중엔 금지: 서 있는 채 안정돼도 sit_down 타이머가 돌지 않게
        if state != STANDING and not block_standing and stable and median_y is not None:
            self._snap_sit_baseline(median_y)
            self.debug["rise"] = 0.0
            self.debug["stand_rising"] = False
            return SITTING

        # sitting 중 상승 직후 짧은 안정 → 허리/자세 보정 (standup 확정 레이스 방지)
        if state in (SITTING, None, PRESENT) and not block_standing and (would_stand or rising):
            adj_ok, _, _, adj_med = self._shoulders_stable(
                shoulder_y, now, window=config.SIT_ADJUST_SECONDS, push=False
            )
            if adj_ok and adj_med is not None:
                self._snap_sit_baseline(adj_med)
                self.debug["rise"] = 0.0
                self.debug["stand_rising"] = False
                return SITTING

        # --- 3) sitting → 상승하면 standing ---
        if state in (SITTING, None, PRESENT) or self._stand_rising_active(now):
            if block_standing and (would_stand or rising):
                self.debug["stand_blocked"] = True
                posture = SITTING
            elif would_stand or rising or self._stand_rising_active(now):
                if would_stand or rising:
                    self._latch_stand_rising(now)
                # 앉은 채 어깨만 올라간 직후(허리 펴기): grace 동안은 sitting 유지
                rising_age = now - self.stand_rising_since if self.stand_rising_latched else 0.0
                if (
                    state in (SITTING, None, PRESENT)
                    and rising_age < config.STAND_FROM_SIT_GRACE
                ):
                    posture = SITTING
                else:
                    posture = STANDING
            else:
                posture = SITTING
        elif state == STANDING:
            posture = STANDING
        else:
            posture = SITTING

        if posture == SITTING and not block_standing:
            alpha = config.SIT_BASELINE_ALPHA
            self.sit_shoulder_y = (1 - alpha) * baseline + alpha * shoulder_y

        self.debug["stand_rising"] = self.stand_rising_latched
        return posture

    def _reset_calibration_samples(self):
        self.calibration_samples.clear()
        self.shoulder_stable_samples.clear()
        self._clear_resit_latch()
        self.debug["calibration"] = None
        self.debug["sit_relock"] = None
        self.debug["resit"] = None
        self.debug["face_frontal"] = False

    def _reset_sitting_baseline(self):
        """away 이후: 기준선 폐기 후 다시 앉음(bootstrap)부터."""
        self.sit_shoulder_y = None
        self.posture = None
        self.debug["rise"] = None
        self._clear_resit_latch()
        self._reset_calibration_samples()
        self._clear_stand_rising()
        self._prev_shoulder_y = None
        self.nod.reset()
        self.face_last_seen = 0.0
        self.pose_last_seen = 0.0
        self.mouth_anchor.reset()
        self.drink_arm_until = 0.0
        self.drink_mouth_gap_until = 0.0
        self.drink_armed = False
        self.drink_brand = None
        self.snack_arm_until = 0.0
        self.snack_mouth_gap_until = 0.0
        self.snack_armed = False
        self.snack_pending = False
        self.snack_hand.reset()
        self.snack_chew.reset()

    def _ingest_boxes(self, classes):
        """[(class_name, xyxy), ...] for the given class set."""
        return [(name, box) for name, _, box in self.debug["boxes"] if name in classes]

    def _box_between_hand_mouth(self, hand_px, mouth_px, pad_px, classes):
        """손–입 선분과 교차하는 박스 중 입에 가장 가까운 (name, box) 또는 (None, None)."""
        if not hand_px or mouth_px is None:
            return None, None
        best_name, best_box, best_dist = None, None, float("inf")
        for name, box in self._ingest_boxes(classes):
            if not any(segment_hits_box(hp, mouth_px, box, pad_px) for hp in hand_px):
                continue
            d = point_to_box_dist(mouth_px, box)
            if d < best_dist:
                best_name, best_box, best_dist = name, box, d
        return best_name, best_box

    def _box_covering_mouth(self, mouth_px, pad_px, classes):
        """입을 가리는 박스 중 가장 가까운 (name, box) 또는 (None, None)."""
        if mouth_px is None:
            return None, None
        best_name, best_box, best_dist = None, None, float("inf")
        for name, box in self._ingest_boxes(classes):
            if not box_covers_point(box, mouth_px, pad_px):
                continue
            d = point_to_box_dist(mouth_px, box)
            if d < best_dist:
                best_name, best_box, best_dist = name, box, d
        return best_name, best_box

    @staticmethod
    def _drink_event_for_class(name: str | None) -> str:
        if not name:
            return "drink_water"
        return DRINK_EVENT_BY_CLASS.get(name, "drink_water")

    def _drink_blocks_cover(self, w: int, h: int) -> bool:
        """음료 armed 이거나 음료 박스가 입을 가리면 yawn cover 억제."""
        if self.drink_armed:
            return True
        mouth = self.debug.get("mouth_center")
        if not mouth:
            return False
        mouth_px = (mouth[0] * w, mouth[1] * h)
        pad = h * config.INGEST_BOX_PAD_FRAC
        name, _ = self._box_covering_mouth(mouth_px, pad, YOLO_DRINK_CLASSES)
        return name is not None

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

            # 6. yawn/snack-hand cover 중 음료 armed/입 가림이면 물 마시기로 보고 제외
            if self._drink_blocks_cover(w, h):
                if self.mouth_cover.start is not None:
                    self.mouth_cover.block()
                if self.snack_hand.start is not None:
                    self.snack_hand.block()

        if self.target_box is None:
            self.debug["mouth_points"] = None
            self.debug["pose_points"] = None
            self.debug["pose_named"] = None
            self.arms_up_latched = False
            self.arms_hold.update(False, now)
            self.debug["arms_up"] = False
            self.debug["arms_up_latched"] = False
            self.debug["arms_held"] = 0.0
            self.drink_arm.update(False, now)
            self.drink_mouth.update(False, now)
            self.drink_brand = None
            self.drink_armed = False
            self.snack_arm.update(False, now)
            self.snack_mouth.update(False, now)
            self.snack_armed = False
            self.snack_pending = False
            self.snack_hand.reset()
            self.snack_chew.reset()
            self.debug["drink_held"] = 0.0
            self.debug["drink_holding"] = False
            self.debug["drink_sipping"] = False
            self.debug["drink_armed"] = False
            self.debug["drink_cup_at_mouth"] = False
            self.debug["drink_brand"] = None
            self.debug["snack_held"] = 0.0
            self.debug["snack_holding"] = False
            self.debug["snack_armed"] = False
            self.debug["snack_box_at_mouth"] = False
            self.debug["snack_hand_at_mouth"] = False
            self.debug["snack_sipping"] = False
            self.debug["yawn_covering"] = False
            self.debug["snack_pending"] = False
            self.debug["snack_chewing"] = False
            # standup 확정 전 rising만 STANDING 유지. 확정 후·앉은 채 유실 → away
            if self._stand_rising_active(now) and self.presence.state in (SITTING, None, PRESENT):
                self.posture = STANDING
                self.debug["stand_rising"] = True
                return events, STANDING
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

                # 10. 간식: armed 직후 씹기 창에서 jawOpen 작은 진동을 센다
                chewing = False
                if self.snack_pending or self.snack_armed:
                    if self.snack_chew.update(jaw_open, now):
                        self.snack_pending = False
                        self.snack_armed = False
                        self.snack_chew.reset()
                        events.append("eat_snack")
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
                # 가린 하품: 입 근처이되 손이 턱 아래쪽만 있으면 제외 (얼굴을 가린 자세)
                below_slack = shoulder_width * config.YAWN_COVER_BELOW_FRAC
                yawn_covering = shoulder_width > 0 and any(
                    math.dist(hp, mouth_px_cover) <= hand_mouth_limit
                    and hp[1] <= mouth_px_cover[1] + below_slack
                    for hp in hand_px
                )
                self.debug["yawn_covering"] = yawn_covering

                # 섭취 기하: 손–입 선분 ∩ 박스 → armed / 박스가 입 가림 → 확정
                mouth_px = (mouth_center[0] * w, mouth_center[1] * h)
                pad = h * config.INGEST_BOX_PAD_FRAC

                between_drink, _ = self._box_between_hand_mouth(
                    hand_px, mouth_px, pad, YOLO_DRINK_CLASSES
                )
                drink_between = between_drink is not None
                drink_arm_t = self.drink_arm.update(drink_between, now)
                self.debug["drink_holding"] = drink_between
                self.debug["drink_held"] = drink_arm_t
                if drink_between:
                    self.drink_brand = between_drink
                    if drink_arm_t >= config.INGEST_ARM_SECONDS:
                        self.drink_armed = True
                        self.drink_arm_until = now + config.INGEST_ARM_GRACE
                drink_recent = drink_between or now < self.drink_arm_until
                if not drink_recent:
                    self.drink_armed = False
                    self.drink_brand = None
                self.debug["drink_armed"] = self.drink_armed

                mouth_drink, _ = self._box_covering_mouth(mouth_px, pad, YOLO_DRINK_CLASSES)
                drink_at_mouth = mouth_drink is not None
                self.debug["drink_cup_at_mouth"] = drink_at_mouth
                drink_sip_raw = self.drink_armed and drink_recent and drink_at_mouth
                if drink_sip_raw:
                    self.drink_mouth_gap_until = now + config.INGEST_MOUTH_GAP
                drink_sipping = drink_sip_raw or (
                    self.drink_armed and drink_recent and now < self.drink_mouth_gap_until
                )
                drink_sip_t = self.drink_mouth.update(drink_sipping, now)
                self.debug["drink_sipping"] = drink_sipping
                event_brand = mouth_drink or (between_drink if drink_between else None) or self.drink_brand
                self.debug["drink_brand"] = event_brand
                if drink_sip_t >= config.INGEST_MOUTH_SECONDS:
                    events.append(self._drink_event_for_class(event_brand))

                if self.drink_armed and drink_recent:
                    self.mouth_cover.block()

                between_snack, _ = self._box_between_hand_mouth(
                    hand_px, mouth_px, pad, YOLO_FOOD_CLASSES
                )
                snack_between = between_snack is not None
                snack_arm_t = self.snack_arm.update(snack_between, now)
                self.debug["snack_holding"] = snack_between
                self.debug["snack_held"] = snack_arm_t
                if snack_between and snack_arm_t >= config.INGEST_ARM_SECONDS:
                    was_armed = self.snack_armed
                    self.snack_armed = True
                    self.snack_arm_until = now + config.INGEST_ARM_GRACE
                    if not was_armed:
                        self.snack_pending = True
                        self.snack_since = now
                        self.snack_chew.reset()
                snack_recent = snack_between or now < self.snack_arm_until
                if not snack_recent:
                    self.snack_armed = False
                self.debug["snack_armed"] = self.snack_armed

                mouth_snack, _ = self._box_covering_mouth(mouth_px, pad, YOLO_FOOD_CLASSES)
                snack_at_mouth = mouth_snack is not None
                self.debug["snack_box_at_mouth"] = snack_at_mouth
                snack_sip_raw = self.snack_armed and snack_recent and snack_at_mouth
                if snack_sip_raw:
                    self.snack_mouth_gap_until = now + config.INGEST_MOUTH_GAP
                snack_sipping = snack_sip_raw or (
                    self.snack_armed and snack_recent and now < self.snack_mouth_gap_until
                )
                snack_sip_t = self.snack_mouth.update(snack_sipping, now)
                self.debug["snack_sipping"] = snack_sipping
                if snack_sip_t >= config.INGEST_MOUTH_SECONDS:
                    self.snack_pending = False
                    self.snack_armed = False
                    self.snack_hand.reset()
                    self.snack_chew.reset()
                    events.append("eat_snack")

                # (B) 손→입 → 손 뗌 → 씹기 대기 (YOLO snack 불필요). 음료 중이면 block
                hand_at_mouth = shoulder_width > 0 and any(
                    math.dist(hp, mouth_px) <= hand_mouth_limit for hp in hand_px
                )
                if self.drink_armed and drink_recent:
                    self.snack_hand.block()
                if self.snack_hand.update(hand_at_mouth, now):
                    self.snack_pending = True
                    self.snack_since = now
                    self.snack_chew.reset()
                elif self.snack_pending and now - self.snack_since > config.SNACK_CHEW_WINDOW:
                    self.snack_pending = False
                    self.snack_chew.reset()
                self.debug["snack_pending"] = self.snack_pending
                self.debug["snack_hand_at_mouth"] = hand_at_mouth

                cover_start = self.mouth_cover.start
                if self.mouth_cover.update(yawn_covering, now) and self.last_yawn_time < cover_start:
                    self.last_yawn_time = now
                    events.append("yawn")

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
                self.drink_arm.update(False, now)
                self.drink_mouth.update(False, now)
                self.snack_arm.update(False, now)
                self.snack_mouth.update(False, now)
                if now >= self.drink_arm_until:
                    self.drink_brand = None
                    self.drink_armed = False
                if now >= self.snack_arm_until:
                    self.snack_armed = False
                self.debug["drink_held"] = 0.0
                self.debug["drink_holding"] = False
                self.debug["drink_sipping"] = False
                self.debug["drink_armed"] = self.drink_armed
                self.debug["drink_brand"] = self.drink_brand
                self.debug["snack_held"] = 0.0
                self.debug["snack_holding"] = False
                self.debug["snack_sipping"] = False
                self.debug["snack_armed"] = self.snack_armed
                self.debug["mouth_frozen"] = self.mouth_anchor.frozen
                self.arms_up_latched = False
                self.arms_hold.update(False, now)
                self.debug["arms_up"] = False
                self.debug["arms_up_latched"] = False
                self.debug["arms_held"] = 0.0
                self.debug["stand_blocked"] = False
                # Pose 유실: 재앉기(SITTING)가 잡히지 않았을 때만 standing 유지
                if self.posture != SITTING and (
                    self._stand_rising_active(now) or self.presence.state == STANDING
                ):
                    self.posture = STANDING

        # 재앉기로 SITTING 이 나오면 그대로 전달 (예전엔 STANDING 강제라 away 후에만 sit 가능했음)
        if self.posture == SITTING:
            return events, SITTING
        if self._stand_rising_active(now) or self.presence.state == STANDING:
            return events, STANDING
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
        stamp = datetime.fromtimestamp(now).strftime("%H:%M:%S.%f")[:-3]
        print(f"📡 이벤트 전송: [{stamp}] {event}")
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
                        stamp = datetime.fromtimestamp(now).strftime("%H:%M:%S.%f")[:-3]
                        print(f"🧍 [{stamp}] soft away → away_pending")
                        await self._send_event(
                            "away_pending",
                            now,
                            timeout=config.AWAY_PROMPT_SECONDS,
                        )
                    elif kind == SOFT_CANCEL:
                        stamp = datetime.fromtimestamp(now).strftime("%H:%M:%S.%f")[:-3]
                        print(f"🧍 [{stamp}] soft away 취소")
                        await self._send_event("away_dismissed", now)
                    else:
                        stamp = datetime.fromtimestamp(now).strftime("%H:%M:%S.%f")[:-3]
                        print(f"🧍 [{stamp}] 상태 변경: {transition[0]} → {transition[1]}")
                        if transition[1] == ABSENT:
                            self._reset_sitting_baseline()
                        if transition[1] == STANDING:
                            self._clear_stand_rising()
                        if transition[1] == SITTING:
                            self._clear_resit_latch()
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
