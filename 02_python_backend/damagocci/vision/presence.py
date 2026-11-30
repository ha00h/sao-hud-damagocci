ABSENT = "absent"
PRESENT = "present"  # 레거시: 가능하면 바로 SITTING 으로 감
SITTING = "sitting"
STANDING = "standing"

# Soft away 단계 (PresenceTracker.update 반환값의 첫 요소)
SOFT_AWAY = "soft_away"  # away_pending 시작
SOFT_CANCEL = "soft_cancel"  # 소프트 대기 중 사람 복귀 / 사용자 취소

# (이전 상태, 새 상태) → Flutter 로 보낼 이벤트들 (순서대로)
# 앱은 sit_down 을 기준으로 앉은 시간 스탯 변화를 시작하므로, 앉은 상태가 되는 모든 전이에 sit_down 을 포함한다.
TRANSITION_EVENTS = {
    (None, SITTING): ["sit_down"],
    (PRESENT, SITTING): ["sit_down"],
    (SITTING, STANDING): ["stand_up"],
    (STANDING, SITTING): ["sit_down"],
    (PRESENT, ABSENT): ["away"],
    (SITTING, ABSENT): ["away"],
    (STANDING, ABSENT): ["away"],
    (ABSENT, PRESENT): ["return"],
    (ABSENT, SITTING): ["return", "sit_down"],
    (ABSENT, STANDING): ["return"],
}


class PresenceTracker:
    """관측 상태가 confirm 시간 유지되면 확정.

    - 시작/복귀/오판보정 → sitting 은 짧게
    - sitting→standing 짧게 (Front 웹캠에서 곧 Pose 유실)
    - sitting→absent 길게 / standing→absent 보통
    - absent 는 soft away(away_pending) 후 하드 away
    """

    def __init__(
        self,
        confirm_seconds: float,
        away_from_sitting_seconds: float | None = None,
        away_prompt_seconds: float = 8.0,
        stand_confirm_seconds: float | None = None,
        sit_confirm_seconds: float | None = None,
    ):
        self.confirm_seconds = confirm_seconds
        self.away_from_sitting_seconds = (
            away_from_sitting_seconds if away_from_sitting_seconds is not None else confirm_seconds
        )
        self.away_prompt_seconds = away_prompt_seconds
        self.stand_confirm_seconds = (
            stand_confirm_seconds if stand_confirm_seconds is not None else confirm_seconds
        )
        self.sit_confirm_seconds = (
            sit_confirm_seconds if sit_confirm_seconds is not None else confirm_seconds
        )
        self.state = None
        self.candidate = None
        self.candidate_since = 0.0
        self._soft_absent = False
        self._soft_absent_since = 0.0
        self._pre_absent_state = None

    @property
    def soft_absent(self) -> bool:
        return self._soft_absent

    def confirm_needed(self, observed: str) -> float:
        if observed == ABSENT and self.state == SITTING:
            return self.away_from_sitting_seconds
        if observed == STANDING and self.state == SITTING:
            return self.stand_confirm_seconds
        if observed == SITTING:
            return self.sit_confirm_seconds
        return self.confirm_seconds

    def update(self, observed: str, now: float):
        """상태 변화를 반환한다.

        - None: 변화 없음
        - (SOFT_AWAY,): soft away 시작 → away_pending
        - (SOFT_CANCEL,): soft 취소 → away_dismissed
        - (prev, new): 하드 전이
        """
        if self._soft_absent:
            if observed != ABSENT:
                self._end_soft()
                return (SOFT_CANCEL,)
            if now - self._soft_absent_since >= self.away_prompt_seconds:
                previous = self._pre_absent_state
                self.state = ABSENT
                self._end_soft()
                return previous, ABSENT
            return None

        if observed == self.state:
            self.candidate = None
            return None
        if observed != self.candidate:
            self.candidate = observed
            self.candidate_since = now
            return None
        if now - self.candidate_since < self.confirm_needed(observed):
            return None

        if observed == ABSENT:
            self._soft_absent = True
            self._soft_absent_since = now
            self._pre_absent_state = self.state
            self.candidate = None
            return (SOFT_AWAY,)

        previous, self.state, self.candidate = self.state, observed, None
        return previous, observed

    def cancel_soft_away(self) -> bool:
        """Flutter 가 '아직 자리 있음'으로 취소. soft 중일 때만 True."""
        if not self._soft_absent:
            return False
        self._end_soft()
        self.candidate = None
        return True

    def confirm_soft_away(self, now: float | None = None):
        """Flutter 가 soft 대기 중 '자리 비움' 확인. (prev, ABSENT) 또는 None."""
        if not self._soft_absent:
            return None
        previous = self._pre_absent_state
        self.state = ABSENT
        self._end_soft()
        return previous, ABSENT

    def pending(self, now: float):
        """확정 대기 중인 상태와 경과 시간·필요 시간. soft away 중이면 absent soft 정보를 돌려준다."""
        if self._soft_absent:
            return ABSENT, now - self._soft_absent_since, self.away_prompt_seconds
        if self.candidate is None:
            return None
        needed = self.confirm_needed(self.candidate)
        return self.candidate, now - self.candidate_since, needed

    def _end_soft(self):
        self._soft_absent = False
        self._soft_absent_since = 0.0
        self._pre_absent_state = None
