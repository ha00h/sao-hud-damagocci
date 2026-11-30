import time

import cv2

from damagocci import config
from damagocci.desktop.app_icon import apply_window_icon
from damagocci.server.ws_manager import ws_manager

WINDOW_TITLE = "Damagocci Debug"

# 왼쪽에서 고를 수 있는 확인용 동작. 숫자키 1~9 / [ ] 로 전환.
FOCUS_ACTIONS = (
    ("presence", "sit/stand/away"),
    ("stretch_arms", "stretch_arms"),
    ("stretch_neck", "stretch_neck"),
    ("stretch_waist", "stretch_waist"),
    ("yawn", "yawn"),
    ("drowsy_nod", "drowsy_nod"),
    ("drink_water", "drink (water/cola/pepsi)"),
    ("eat_snack", "eat_snack"),
)

# 포커스별 YOLO 박스 / 랜드마크 표시
_YOLO_FOCUS = {
    "presence": {"person"},
    "drink_water": {"person", "bottle", "cup", "cocacola", "pepsi"},
    "eat_snack": {"person", "snack"},
    "yawn": {"person", "bottle", "cup", "cocacola", "pepsi"},  # 컵 있으면 하품 제외되는지 확인
}
_POSE_FOCUS = {
    "presence": {"nose", "l_shoulder", "r_shoulder"},
    "stretch_arms": {"l_shoulder", "r_shoulder", "l_elbow", "r_elbow"},
    "stretch_neck": {"l_shoulder", "r_shoulder"},
    "stretch_waist": {"l_shoulder", "r_shoulder"},
    "yawn": {"l_wrist", "r_wrist", "l_index", "r_index", "mouth"},
    "drowsy_nod": {"nose"},
    "drink_water": {"l_wrist", "r_wrist", "l_index", "r_index", "mouth"},
    "eat_snack": {"l_wrist", "r_wrist", "l_index", "r_index", "mouth"},
}


def draw_debug(detector, frame, fps: float, focus_index: int = 0):
    """detector 의 현재 판정 상태를 프레임 위에 그린 사본을 반환한다."""
    debug = detector.debug
    view = frame.copy()
    h, w = view.shape[:2]
    focus_id, focus_label = FOCUS_ACTIONS[focus_index % len(FOCUS_ACTIONS)]

    if config.TARGET_MODE == "center_bottom" and focus_id == "presence":
        zx_min, zx_max, zy_min = config.TARGET_ZONE
        cv2.rectangle(view, (int(zx_min * w), int(zy_min * h)), (int(zx_max * w), h - 1), (200, 200, 0), 1)

    frame_area = float(w * h) or 1.0
    allowed = _YOLO_FOCUS.get(focus_id)
    for name, conf, (x1, y1, x2, y2) in debug["boxes"]:
        if allowed is not None and name not in allowed:
            continue
        label = f"{name} {conf:.2f}"
        if name == "person":
            area_pct = (x2 - x1) * (y2 - y1) / frame_area * 100.0
            label = f"{name} {conf:.2f} {area_pct:.0f}%"
        cv2.rectangle(view, (int(x1), int(y1)), (int(x2), int(y2)), (0, 255, 0), 1)
        cv2.putText(view, label, (int(x1), int(y1) - 6),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.5, (0, 255, 0), 1)

    if detector.target_box is not None:
        x1, y1, x2, y2 = (int(v) for v in detector.target_box)
        area_pct = (x2 - x1) * (y2 - y1) / frame_area * 100.0
        cv2.rectangle(view, (x1, y1), (x2, y2), (0, 255, 255), 3)
        cv2.putText(
            view, f"TARGET {area_pct:.0f}% (min {config.TARGET_MIN_AREA * 100:.0f}%)",
            (x1 + 4, y2 - 8), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 255, 255), 2,
        )

    if focus_id == "presence" and detector.sit_shoulder_y is not None:
        base_y = int(detector.sit_shoulder_y * h)
        stand_y = int((detector.sit_shoulder_y - config.STAND_SHOULDER_RISE) * h)
        cv2.line(view, (0, base_y), (w, base_y), (255, 0, 255), 1)
        cv2.line(view, (0, stand_y), (w, stand_y), (255, 0, 255), 1, cv2.LINE_4)

    pose_keys = _POSE_FOCUS.get(focus_id, set())
    pose = debug.get("pose_named") or {}
    if "mouth" in pose_keys and debug["mouth_points"]:
        for x, y in debug["mouth_points"]:
            cv2.circle(view, (int(x * w), int(y * h)), 3, (0, 200, 255), -1)
    if pose:
        for key, (x, y) in pose.items():
            if key in pose_keys:
                cv2.circle(view, (int(x * w), int(y * h)), 5, (255, 100, 0), -1)

    for i, text in enumerate(_common_lines(detector, fps)):
        _put(view, text, (10, 22 + i * 20), (0, 220, 255))

    menu_y = 22 + len(_common_lines(detector, fps)) * 20 + 12
    _put(view, f"FOCUS [{focus_index + 1}] {focus_label}  (1-9/[ ])", (10, menu_y), (0, 255, 255))
    for i, (_, label) in enumerate(FOCUS_ACTIONS):
        mark = ">" if i == focus_index % len(FOCUS_ACTIONS) else " "
        color = (0, 255, 255) if i == focus_index % len(FOCUS_ACTIONS) else (160, 160, 160)
        _put(view, f"{mark}{i + 1}.{label}", (10, menu_y + 20 + i * 18), color, scale=0.45)

    detail_y = menu_y + 20 + len(FOCUS_ACTIONS) * 18 + 10
    for i, text in enumerate(_focus_lines(detector, focus_id)):
        _put(view, text, (10, detail_y + i * 20), (0, 0, 255))

    for i, text in enumerate(_live_lines(detector)):
        _put_right(view, text, 22 + i * 22, (0, 255, 0) if text.startswith("EVENT") else (80, 200, 255))

    return view


def _put(view, text, org, color, scale=0.55):
    cv2.putText(view, text, org, cv2.FONT_HERSHEY_SIMPLEX, scale, color, 2)


def _put_right(view, text, y, color, scale=0.6):
    w = view.shape[1]
    size = cv2.getTextSize(text, cv2.FONT_HERSHEY_SIMPLEX, scale, 2)[0]
    cv2.putText(view, text, (w - size[0] - 10, y), cv2.FONT_HERSHEY_SIMPLEX, scale, color, 2)


def _common_lines(detector, fps: float):
    pending = detector.presence.pending(time.time())
    pending_txt = ""
    if pending:
        cand, elapsed, needed = pending
        pending_txt = f" -> {cand} {elapsed:.1f}/{needed:.1f}s"
    return [
        f"FPS {fps:.1f}  clients {len(ws_manager.clients)}",
        f"presence {detector.presence.state or '-'}{pending_txt}",
    ]


def _focus_lines(detector, focus_id: str):
    debug = detector.debug
    now = time.time()
    if focus_id == "presence":
        rise, cal = debug["rise"], debug["calibration"]
        relock = debug.get("sit_relock")
        rising_th = config.STAND_SHOULDER_RISE * config.STAND_RISING_FRAC
        lines = [
            (f"rise {rise:.3f} (stand {config.STAND_SHOULDER_RISE:.2f} / "
             f"rising {rising_th:.2f})") if rise is not None else "rise -",
        ]
        if debug.get("stand_rising") or detector.stand_rising_latched:
            held = now - detector.stand_rising_since if detector.stand_rising_latched else 0.0
            lines.append(f"rising→standup {held:.1f}/{config.STAND_LATCH_HOLD:.0f}s")
        yaw = debug.get("head_yaw")
        face = "front" if debug.get("face_frontal") else "turn"
        lines.append(
            f"face {face}"
            + (f" yaw {yaw:+.2f}/{config.SIT_FACE_YAW_MAX:.2f}" if yaw is not None else " yaw -")
        )
        if debug.get("resit") is not None:
            if debug["resit"] < 0:
                lines.append("resit latched → wait sit_down")
            else:
                lines.append(
                    f"resit {debug['resit']:.1f}/{config.SIT_RESIT_HOLD_SECONDS:.1f}s "
                    f"(front|sit-height, gap {config.SIT_RESIT_GAP:.1f})"
                )
        if cal:
            lines.append(
                f"sit boot {cal[0]:.1f}/{config.SIT_BOOTSTRAP_SECONDS:.0f}s "
                f"spread {cal[1]:.3f}"
            )
        elif relock and relock[1] is not None:
            lines.append(
                f"sit snap {relock[0]:.1f}/{config.SIT_RELOCK_SECONDS:.0f}s "
                f"spread {relock[1]:.3f}/{config.SIT_STABLE_RANGE}"
            )
        else:
            lines.append("sit snap -")
        if debug.get("stand_blocked"):
            lines.append("arms_up -> stand blocked")
        elif debug.get("arms_up"):
            lines.append("arms_up (stand gated)")
        if debug.get("landmark_hold"):
            lines.append("Face/Pose hold (away deferred)")
        return lines

    if focus_id == "stretch_arms":
        lines = [f"arms up {debug['arms_held']:.1f}/{config.ARMS_HOLD_SECONDS:.0f}s"]
        if debug.get("arms_up_latched"):
            lines.append("latched (elbow miss OK)")
        if debug.get("stand_blocked"):
            lines.append("stand blocked while arms up")
        return lines

    if focus_id == "stretch_neck":
        tilt = debug["head_tilt"]
        return [
            (f"tilt {tilt:+.0f}deg (th {config.NECK_TILT_THRESHOLD:.0f}) "
             f"first={detector.neck_tilt_swing.first_side:+d}") if tilt is not None else "tilt -",
        ]

    if focus_id == "stretch_waist":
        torso = debug["torso_yaw"]
        head = debug.get("head_yaw")
        lines = [
            (f"torso yaw {torso:+.0f}deg (th {config.WAIST_YAW_THRESHOLD:.0f}) "
             f"first={detector.waist_swing.first_side:+d}") if torso is not None else "torso yaw -",
            (f"head yaw {head:+.2f} (block ≥{config.WAIST_MAX_HEAD_YAW:.2f})"
             if head is not None else "head yaw -"),
        ]
        if debug.get("waist_blocked_by_head"):
            lines.append("deferred: neck-only (torso < th)")
        return lines

    if focus_id == "yawn":
        jaw, cover = debug["jaw_open"], detector.mouth_cover
        lines = [
            (f"jawOpen {jaw:.2f}/{config.YAWN_JAW_OPEN} "
             f"{debug['yawn_held']:.1f}/{config.YAWN_HOLD_SECONDS}s") if jaw is not None else "jawOpen -",
        ]
        cover_tag = "face" if debug.get("yawn_covering") else "chin?"
        if cover.start is not None:
            lines.append(
                f"cover {cover_tag} {cover.held(now):.1f}s "
                f"({config.YAWN_COVER_MIN_SECONDS:.0f}~{config.YAWN_COVER_MAX_SECONDS:.0f}) "
                f"squint {cover.squint_max:.2f}/{config.YAWN_EYE_SQUINT}"
                f"{' CUP' if cover.blocked else ''}"
            )
        else:
            sq = debug["eye_squint"]
            lines.append(
                f"cover {cover_tag} -"
                + (f" squint {sq:.2f}" if sq is not None else "")
            )
        return lines

    if focus_id == "drowsy_nod":
        nod = detector.nod
        eye = debug["eye_closed"]
        return [
            (f"eyes {eye:.2f}/{config.DROWSY_EYE_CLOSED} "
             f"{nod.closed_for(now):.1f}/{config.DROWSY_EYE_CLOSED_SECONDS}s"
             f"{'' if nod.closed_with_head_up or nod.closed_since is None else ' (head down)'}"
             if eye is not None else "eyes -"),
            (f"pitch {nod.relative:+.0f}deg (th {config.NOD_DROP_DEGREES:.0f})"
             f"{' DROP' + (' ok' if nod.drop_valid else '') if nod.drop_time is not None else ''}"
             if debug["head_pitch"] is not None else "pitch -"),
        ]

    if focus_id == "drink_water":
        between = "between" if debug.get("drink_holding") else "—"
        hold = f"arm {debug['drink_held']:.1f}/{config.INGEST_ARM_SECONDS:.1f}s"
        armed = "armed" if debug.get("drink_armed") else "—"
        cup = "box@mouth" if debug.get("drink_cup_at_mouth") else "box far"
        sip = "sip" if debug.get("drink_sipping") else "—"
        brand = debug.get("drink_brand") or "—"
        return [between, hold, armed, cup, sip, f"brand {brand}"]

    if focus_id == "eat_snack":
        between = "between" if debug.get("snack_holding") else "—"
        hold = f"arm {debug.get('snack_held', 0):.1f}/{config.INGEST_ARM_SECONDS:.1f}s"
        armed = "armed" if debug.get("snack_armed") else "—"
        box = "box@mouth" if debug.get("snack_box_at_mouth") else "box far"
        hand = detector.snack_hand
        hand_line = (
            f"hand@mouth {hand.held(now):.1f}s "
            f"({config.SNACK_HAND_MIN_SECONDS}~{config.SNACK_HAND_MAX_SECONDS})"
            if hand.start is not None
            else ("hand@mouth" if debug.get("snack_hand_at_mouth") else "hand -")
        )
        return [
            between, hold, armed, box, hand_line,
            f"pending={debug['snack_pending']} chewing={debug['snack_chewing']}",
        ]

    return []


def _live_lines(detector):
    """오른쪽 상단: 방금 뜬 이벤트 + 지금 진행 중인 후보."""
    debug = detector.debug
    now = time.time()
    lines = []
    recent = debug.get("recent_events") or []
    for event, ts in recent:
        age = now - ts
        if age < 3.0:
            lines.append(f"EVENT {event} ({age:.1f}s)")
    if not lines and debug["last_event"] and now - debug["last_event_time"] < 3.0:
        lines.append(f"EVENT {debug['last_event']}")

    live = []
    if debug["arms_held"] >= 0.3:
        live.append(f"arms {debug['arms_held']:.1f}s")
    if debug["yawn_held"] >= 0.3:
        live.append(f"yawn {debug['yawn_held']:.1f}s")
    if detector.mouth_cover.start is not None:
        live.append(f"cover {detector.mouth_cover.held(now):.1f}s")
    elif debug.get("yawn_covering"):
        live.append("cover face")
    if debug.get("drink_armed"):
        live.append("drink armed")
    elif debug.get("drink_holding") or debug["drink_held"] >= 0.1:
        brand = debug.get("drink_brand")
        tag = f"drink {debug['drink_held']:.1f}s"
        if brand:
            tag += f"/{brand}"
        live.append(tag)
    if debug.get("drink_cup_at_mouth"):
        live.append("box@mouth")
    if debug.get("drink_sipping"):
        live.append("sip")
    if debug.get("snack_armed"):
        live.append("snack armed")
    elif debug.get("snack_holding") or debug.get("snack_held", 0) >= 0.1:
        live.append(f"snack {debug.get('snack_held', 0):.1f}s")
    if debug.get("snack_box_at_mouth"):
        live.append("snack@mouth")
    if detector.snack_hand.start is not None:
        live.append(f"hand@mouth {detector.snack_hand.held(now):.1f}s")
    if debug.get("mouth_frozen"):
        live.append("mouth⚡")
    if debug["snack_pending"] or debug["snack_chewing"]:
        live.append("snack ...")
    if detector.nod.closed_since is not None or detector.nod.drop_time is not None:
        live.append("nod ...")
    if detector.neck_tilt_swing.first_side != 0:
        live.append("neck ...")
    if detector.waist_swing.first_side != 0:
        live.append("waist ...")

    if live:
        lines.append("--- live ---")
        lines.extend(live[:6])
    elif not lines:
        lines.append("EVENT -")
    return lines


class DebugWindow:
    """OpenCV 디버그 창. 숫자키/[ ] 로 확인 동작을 고르고, 'q' 로 창만 닫는다."""

    def __init__(self, enabled: bool):
        self.enabled = enabled
        self._icon_set = False
        self.focus_index = 0

    def show(self, view):
        if not self.enabled:
            return
        cv2.imshow(WINDOW_TITLE, view)
        if not self._icon_set:
            apply_window_icon(WINDOW_TITLE)
            self._icon_set = True
        key = cv2.waitKey(1) & 0xFF
        if key == ord("q"):
            cv2.destroyWindow(WINDOW_TITLE)
            self.enabled = False
        elif ord("1") <= key <= ord("9"):
            idx = key - ord("1")
            if idx < len(FOCUS_ACTIONS):
                self.focus_index = idx
        elif key in (ord("["), ord(",")):
            self.focus_index = (self.focus_index - 1) % len(FOCUS_ACTIONS)
        elif key in (ord("]"), ord(".")):
            self.focus_index = (self.focus_index + 1) % len(FOCUS_ACTIONS)
