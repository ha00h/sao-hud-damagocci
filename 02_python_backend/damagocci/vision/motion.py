import math
from collections import deque


class HoldTimer:
    """조건이 연속으로 유지된 시간을 잰다. 조건이 깨지면 처음부터 다시 잰다."""

    def __init__(self):
        self.since = None

    def update(self, active: bool, now: float) -> float:
        if not active:
            self.since = None
            return 0.0
        if self.since is None:
            self.since = now
        return now - self.since


class SwingCounter:
    """값이 한쪽(+threshold 이상 또는 -threshold 이하)에 갔다가 window 초 안에 반대쪽에 가면 1회.

    좌 → 우 (또는 우 → 좌) 한 번이 1회이고, 1회를 센 뒤에는 다시 한쪽부터 시작해야 다음 회차가 된다.
    같은 쪽을 두 번 찍으면 그쪽에서 다시 시작한다.
    """

    def __init__(self, threshold: float, window: float):
        self.threshold = threshold
        self.window = window
        self.reset()

    def reset(self):
        self.current_side = 0
        self.first_side = 0
        self.first_time = 0.0

    def update(self, value: float, now: float) -> bool:
        side = 1 if value >= self.threshold else -1 if value <= -self.threshold else 0
        if side == self.current_side:
            return False
        self.current_side = side
        if side == 0:
            return False

        if self.first_side == 0 or side == self.first_side or now - self.first_time > self.window:
            self.first_side, self.first_time = side, now
            return False

        self.first_side = 0
        return True


class MouthAnchor:
    """입 위치를 추적하고, 가려져도 몸이 거의 안 움직이면 마지막 입 영역을 유지한다.

    - live=True: Face/Pose 로 입이 믿을 만할 때 EMA 로 갱신
    - live=False: 어깨가 move_limit(어깨 너비 배수) 이내면 고정, max_freeze 초 후 만료
    - 어깨가 크게 움직이면 앵커 폐기
    """

    def __init__(self, alpha: float, move_limit: float, max_freeze: float):
        self.alpha = alpha
        self.move_limit = move_limit
        self.max_freeze = max_freeze
        self.reset()

    def reset(self):
        self.mouth = None          # 정규화 (x, y)
        self.shoulder = None       # 어깨 중심 (x, y)
        self.width = None          # 어깨 너비 (정규화 거리)
        self.frozen = False
        self.freeze_since = None
        self.freeze_shoulder = None

    @property
    def position(self):
        return self.mouth

    def update(self, mouth, shoulder, shoulder_width: float, live: bool, now: float):
        if shoulder is not None:
            if live or self.shoulder is None:
                self.shoulder = shoulder
            if shoulder_width > 0:
                self.width = shoulder_width

        if live and mouth is not None:
            if self.mouth is None:
                self.mouth = mouth
            else:
                a = self.alpha
                self.mouth = ((1 - a) * self.mouth[0] + a * mouth[0],
                              (1 - a) * self.mouth[1] + a * mouth[1])
            self.frozen = False
            self.freeze_since = None
            self.freeze_shoulder = None
            return self.mouth

        # 가림: 몸 안정 시에만 마지막 입 위치 유지
        if self.mouth is None or self.shoulder is None or not self.width:
            return self.mouth

        ref = self.freeze_shoulder or self.shoulder
        move = math.dist(ref, shoulder) / self.width if shoulder is not None else 0.0
        if move > self.move_limit:
            self.reset()
            return None

        if not self.frozen:
            self.frozen = True
            self.freeze_since = now
            self.freeze_shoulder = ref
        elif now - self.freeze_since > self.max_freeze:
            self.frozen = False
            self.freeze_since = None
            # 위치는 남겨 두되 live 가 올 때까지 고정 만료 표시
        return self.mouth


def point_to_box_dist(point, box) -> float:
    """점과 xyxy 박스의 최단 거리. 점이 박스 안이면 0."""
    x, y = point
    x1, y1, x2, y2 = box
    cx = min(max(x, x1), x2)
    cy = min(max(y, y1), y2)
    return math.hypot(x - cx, y - cy)


def _pad_box(box, pad_px: float):
    x1, y1, x2, y2 = box
    return (x1 - pad_px, y1 - pad_px, x2 + pad_px, y2 + pad_px)


def box_covers_point(box, point, pad_px: float = 0.0) -> bool:
    """점이 xyxy 박스 안(또는 pad 확장 박스 안)이면 True."""
    if point is None or box is None:
        return False
    x, y = point
    x1, y1, x2, y2 = _pad_box(box, pad_px)
    return x1 <= x <= x2 and y1 <= y <= y2


def segment_hits_box(a, b, box, pad_px: float = 0.0) -> bool:
    """두 점 a–b 선분이 xyxy 박스(pad 확장)와 교차하거나 끝점이 박스 안이면 True."""
    if a is None or b is None or box is None:
        return False
    x1, y1, x2, y2 = _pad_box(box, pad_px)
    ax, ay = a
    bx, by = b
    if (x1 <= ax <= x2 and y1 <= ay <= y2) or (x1 <= bx <= x2 and y1 <= by <= y2):
        return True

    # Liang–Barsky style: clip segment against axis-aligned rect
    dx, dy = bx - ax, by - ay
    p = (-dx, dx, -dy, dy)
    q = (ax - x1, x2 - ax, ay - y1, y2 - ay)
    u1, u2 = 0.0, 1.0
    for pi, qi in zip(p, q):
        if abs(pi) < 1e-9:
            if qi < 0:
                return False
            continue
        t = qi / pi
        if pi < 0:
            if t > u2:
                return False
            if t > u1:
                u1 = t
        else:
            if t < u1:
                return False
            if t < u2:
                u2 = t
    return u1 <= u2


class CoverEpisode:
    """손이 입을 가린 구간 하나를 추적한다. 손이 떨어지는 순간 조건을 만족했으면 True.

    - 가린 시간이 min_seconds ~ max_seconds 사이 (짧으면 입 만지기, 길면 턱 괴기)
    - 가린 동안 눈 찡그림 최대값이 squint_threshold 이상
    - 가린 동안 block() 이 불리지 않음 (예: 컵/병이 입 근처 → 물 마시기)
    - covering 입력은 호출측에서 턱 괴기(손=입 아래)를 걸러 “얼굴 가림”만 넘기는 것을 권장
    """

    def __init__(self, min_seconds: float, max_seconds: float, squint_threshold: float):
        self.min_seconds = min_seconds
        self.max_seconds = max_seconds
        self.squint_threshold = squint_threshold
        self.reset()

    def reset(self):
        self.start = None
        self.squint_max = 0.0
        self.blocked = False

    def held(self, now: float) -> float:
        return now - self.start if self.start is not None else 0.0

    def add_squint(self, value: float):
        if self.start is not None:
            self.squint_max = max(self.squint_max, value)

    def block(self):
        if self.start is not None:
            self.blocked = True

    def update(self, covering: bool, now: float) -> bool:
        if covering:
            if self.start is None:
                self.start = now
                self.squint_max = 0.0
                self.blocked = False
            return False
        if self.start is None:
            return False
        duration = now - self.start
        matched = (self.min_seconds <= duration <= self.max_seconds
                   and self.squint_max >= self.squint_threshold and not self.blocked)
        self.reset()
        return matched


class ChewDetector:
    """jawOpen 의 작은 진동을 씹기로 센다. on 이상 올라갔다가 off 이하로 내려오면 1 펄스.

    - on/off 두 기준을 두는 히스테리시스: 경계 근처 떨림으로 같은 씹기를 여러 번 세는 것을 막는다.
    - window 초 안에 pulses 회 이상 모이면 씹는 것으로 판정 (씹는 속도는 보통 초당 1~2 회).
    """

    def __init__(self, on_threshold: float, off_threshold: float, pulses: int, window: float):
        self.on = on_threshold
        self.off = off_threshold
        self.pulses = pulses
        self.window = window
        self.pulse_times = deque()
        self.above = False

    def reset(self):
        self.pulse_times.clear()
        self.above = False

    def update(self, jaw_open: float, now: float) -> bool:
        if not self.above and jaw_open >= self.on:
            self.above = True
        elif self.above and jaw_open < self.off:
            self.above = False
            self.pulse_times.append(now)
        while self.pulse_times and now - self.pulse_times[0] > self.window:
            self.pulse_times.popleft()
        return len(self.pulse_times) >= self.pulses


class NodDetector:
    """눈을 감은 채 고개가 툭 떨어졌다가 다시 올라오면 True (졸다가 꾸벅).

    - pitch 기준선: 눈을 뜨고 고개를 든 상태에서 천천히 따라가는 평균 (사람·카메라 각도마다 다르므로)
    - 눈 감김은 고개를 든 상태(기준선 대비 drop/2 미만)에서 시작해 eyes_closed_seconds 이상 이어져야 함
      → 키보드를 내려다볼 때 눈꺼풀이 내려와 감은 것처럼 보이는 경우를 제외
    - 그 상태에서 기준선보다 drop_degrees 이상 숙였다가 return_seconds 안에 drop/2 미만으로 돌아오면 1회
      (계속 숙이고 있으면 내려다보는 것으로 보고 세지 않음)
    """

    def __init__(self, drop_degrees: float, return_seconds: float, eyes_closed_seconds: float, baseline_alpha: float):
        self.drop_degrees = drop_degrees
        self.return_seconds = return_seconds
        self.eyes_closed_seconds = eyes_closed_seconds
        self.baseline_alpha = baseline_alpha
        self.reset()

    def reset(self):
        self.baseline = None
        self.relative = 0.0
        self.closed_since = None
        self.closed_with_head_up = False
        self.drop_time = None
        self.drop_valid = False

    def closed_for(self, now: float) -> float:
        return now - self.closed_since if self.closed_since is not None else 0.0

    def update(self, pitch: float, eyes_closed: bool, now: float) -> bool:
        if self.baseline is None:
            self.baseline = pitch
        relative = pitch - self.baseline
        self.relative = relative
        half = self.drop_degrees / 2

        if eyes_closed:
            if self.closed_since is None:
                self.closed_since = now
                self.closed_with_head_up = relative < half
        else:
            self.closed_since = None

        nodded = False
        if self.drop_time is None:
            if relative >= self.drop_degrees:
                self.drop_time = now
                self.drop_valid = (self.closed_with_head_up
                                   and self.closed_for(now) >= self.eyes_closed_seconds)
        elif relative < half:
            nodded = self.drop_valid and now - self.drop_time <= self.return_seconds
            self.drop_time = None

        if not eyes_closed and self.drop_time is None and abs(relative) < half:
            self.baseline += self.baseline_alpha * (pitch - self.baseline)
        return nodded


def head_pitch_degrees(face_landmarks, crop_width: int, crop_height: int) -> float:
    """이마(10)·턱(152)의 깊이(z) 차이로 구한 고개 숙임 각도. 숙이면 +, 들면 -.

    고개를 숙이면 이마는 카메라 쪽으로, 턱은 멀어진다 (Face z 는 작을수록 카메라에 가까움).
    z 는 x 와 같은 스케일이므로 crop 너비, y 는 crop 높이를 곱해 픽셀 단위로 맞춘다.
    """
    forehead, chin = face_landmarks[10], face_landmarks[152]
    dy = (chin.y - forehead.y) * crop_height
    dz = (chin.z - forehead.z) * crop_width
    return math.degrees(math.atan2(dz, dy))


def head_yaw_ratio(face_landmarks) -> float:
    """코끝(1)이 얼굴 좌우 끝(234, 454) 사이 어디 있는지. 정면 0, 좌우로 돌리면 -0.5 ~ +0.5 쪽으로."""
    nose, left, right = face_landmarks[1], face_landmarks[234], face_landmarks[454]
    width = right.x - left.x
    if abs(width) < 1e-6:
        return 0.0
    return (nose.x - left.x) / width - 0.5


def line_tilt_degrees(a, b) -> float:
    """두 점((x, y) 픽셀 좌표)을 이은 선이 수평에서 기운 각도. 수평 0, 시계/반시계 방향으로 ±.

    a, b 순서나 화면 좌우 반전과 상관없이 같은 값이 나오도록 왼쪽 점 기준으로 계산한다.
    """
    if a[0] > b[0]:
        a, b = b, a
    return math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))


def torso_yaw_degrees(world_landmarks) -> float:
    """Pose 3D 좌표(미터)의 양 어깨(11, 12)로 계산한 상체 회전 각도. 정면 0, 좌우 회전 시 ±."""
    left, right = world_landmarks[11], world_landmarks[12]
    return math.degrees(math.atan2(left.z - right.z, abs(left.x - right.x)))
