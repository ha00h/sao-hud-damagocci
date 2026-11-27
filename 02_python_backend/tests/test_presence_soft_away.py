"""PresenceTracker soft away (away_pending) 동작."""

from damagocci.vision.presence import (
    ABSENT,
    SITTING,
    SOFT_AWAY,
    SOFT_CANCEL,
    STANDING,
    PresenceTracker,
)


def _tracker(**kwargs):
    return PresenceTracker(
        confirm_seconds=kwargs.get("confirm", 3.0),
        away_from_sitting_seconds=kwargs.get("from_sitting", 20.0),
        away_prompt_seconds=kwargs.get("prompt", 8.0),
    )


def test_sitting_uses_long_confirm_then_soft_away():
    p = _tracker()
    assert p.update(SITTING, 0.0) is None
    assert p.update(SITTING, 3.0) == (None, SITTING)

    # absent 후보 — sitting 이라 20초 필요
    assert p.update(ABSENT, 10.0) is None
    assert p.update(ABSENT, 25.0) is None  # 15초 경과, 아직 부족
    assert p.update(ABSENT, 30.5) == (SOFT_AWAY,)
    assert p.state == SITTING
    assert p.soft_absent


def test_soft_timeout_emits_hard_away():
    p = _tracker(prompt=8.0)
    p.update(SITTING, 0.0)
    p.update(SITTING, 3.0)
    p.update(ABSENT, 10.0)
    assert p.update(ABSENT, 30.5) == (SOFT_AWAY,)
    assert p.update(ABSENT, 35.0) is None
    assert p.update(ABSENT, 38.5) == (SITTING, ABSENT)
    assert p.state == ABSENT
    assert not p.soft_absent


def test_person_return_during_soft_cancels():
    p = _tracker(prompt=8.0)
    p.update(STANDING, 0.0)
    p.update(STANDING, 3.0)
    p.update(ABSENT, 10.0)
    assert p.update(ABSENT, 13.5) == (SOFT_AWAY,)  # standing confirm 3s
    assert p.update(SITTING, 14.0) == (SOFT_CANCEL,)
    assert p.state == STANDING
    assert not p.soft_absent


def test_client_cancel_soft_away():
    p = _tracker()
    p.update(SITTING, 0.0)
    p.update(SITTING, 3.0)
    p.update(ABSENT, 10.0)
    p.update(ABSENT, 30.5)
    assert p.cancel_soft_away() is True
    assert p.state == SITTING
    assert p.cancel_soft_away() is False


def test_client_confirm_soft_away():
    p = _tracker()
    p.update(SITTING, 0.0)
    p.update(SITTING, 3.0)
    p.update(ABSENT, 10.0)
    p.update(ABSENT, 30.5)
    assert p.confirm_soft_away() == (SITTING, ABSENT)
    assert p.state == ABSENT
