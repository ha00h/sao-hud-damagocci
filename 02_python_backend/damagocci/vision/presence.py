ABSENT = "absent"
PRESENT = "present"  # 사람은 있지만 앉은 기준선을 아직 못 잡아 자세를 모름 (처음 실행, away 이후)
SITTING = "sitting"
STANDING = "standing"

# Soft away 단계 (PresenceTracker.update 반환값의 첫 요소)
SOFT_AWAY = "soft_away"  # away_pending 시작
SOFT_CANCEL = "soft_cancel"  # 소프트 대기 중 사람 복귀 / 사용자 취소

# (이전 상태, 새 상태) → Flutter 로 보낼 이벤트들 (순서대로)
# 앱은 sit_down 을 기준으로 앉은 시간 스탯 변화를 시작하므로, 앉은 상태가 되는 모든 전이에 sit_down 을 포함한다.
# ABSENT 전이는 soft 대기 뒤 하드 확정될 때만 여기로 온다 (away).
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
    """프레임마다 관측된 상태가 confirm 시간 동안 유지돼야 상태를 확정한다.

    away 확정은 두 단계:
    1) absent 관측이 confirm 시간을 채우면 soft away (away_pending) — 상태는 아직 이전 유지
    2) soft 대기(away_prompt_seconds)가 끝나거나 사용자가 확인하면 ABSENT + away
       soft 대기 중 사람이 보이거나 away_cancel 이면 soft 취소
    """

    def __init__(
        self,
        confirm_seconds: float,
        away_from_sitting_seconds: float | None = None,
        away_prompt_seconds: float = 8.0,
    ):
        self.confirm_seconds = confirm_seconds
        self.away_from_sitting_seconds = (
            away_from_sitting_seconds if away_from_sitting_seconds is not None else confirm_seconds
        )
        self.away_prompt_seconds = away_prompt_seconds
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

        # absent 로 확정될 참이면 soft 대기로 넘긴다 (첫 확정 None→absent 포함).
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
