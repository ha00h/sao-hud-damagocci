"""SAO 느낌의 UI 효과음을 합성해 assets/sounds/*.wav 로 저장한다.

외부 라이브러리 없이 표준 라이브러리만 쓴다. 소리를 바꾸려면 아래 함수의 숫자를 고치고
`python3 tool/gen_sounds.py` 로 다시 만든다.
"""

import math
import os
import random
import struct
import wave

RATE = 44100
OUT_DIR = os.path.join(os.path.dirname(__file__), "..", "assets", "sounds")


def silence(seconds):
    return [0.0] * int(RATE * seconds)


def tone(freq, seconds, partials=((1, 1.0),), attack=0.004, decay=8.0, glide=0.0, vibrato=0.0):
    """사인 배음 합. decay 는 지수 감쇠 속도(클수록 짧다), glide 는 끝까지 오르는 주파수 비율."""
    n = int(RATE * seconds)
    out = [0.0] * n
    phases = [0.0] * len(partials)
    for i in range(n):
        t = i / RATE
        f = freq * (1 + glide * (i / n)) * (1 + vibrato * math.sin(2 * math.pi * 6 * t))
        env = min(1.0, t / attack) * math.exp(-decay * t)
        s = 0.0
        for k, (ratio, amp) in enumerate(partials):
            phases[k] += 2 * math.pi * f * ratio / RATE
            s += amp * math.sin(phases[k])
        out[i] = s * env
    return out


def mix(*tracks, offsets=None):
    offsets = offsets or [0.0] * len(tracks)
    length = max(int(o * RATE) + len(t) for t, o in zip(tracks, offsets))
    out = [0.0] * length
    for t, o in zip(tracks, offsets):
        start = int(o * RATE)
        for i, s in enumerate(t):
            out[start + i] += s
    return out


def reverb(samples, wet=0.25, tail=0.35):
    """Schroeder 식 콤 필터 몇 개로 만든 유리 같은 잔향."""
    out = samples + [0.0] * int(RATE * tail)
    dry = list(out)
    combs = [(0.0297, 0.72), (0.0371, 0.70), (0.0411, 0.68), (0.0437, 0.66)]
    acc = [0.0] * len(out)
    for delay, fb in combs:
        d = int(delay * RATE)
        buf = [0.0] * len(out)
        for i in range(len(out)):
            buf[i] = dry[i] + (fb * buf[i - d] if i >= d else 0.0)
        for i in range(len(out)):
            acc[i] += buf[i] / len(combs)
    return [dry[i] * (1 - wet) + acc[i] * wet for i in range(len(out))]


def normalize(samples, peak):
    m = max(abs(s) for s in samples) or 1.0
    fade = int(RATE * 0.01)
    out = [s / m * peak for s in samples]
    for i in range(min(fade, len(out))):
        out[-1 - i] *= i / fade
    return out


def save(name, samples):
    os.makedirs(OUT_DIR, exist_ok=True)
    path = os.path.join(OUT_DIR, f"{name}.wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s)) * 32767)) for s in samples))
    print(f"{path}  {len(samples) / RATE:.2f}s")


BELL = ((1, 1.0), (2.01, 0.35), (3.0, 0.12), (4.2, 0.06))


def hover():
    """메뉴 아이콘 위에 올렸을 때: 아주 짧고 가벼운 고음 '틱'."""
    s = tone(2637, 0.07, partials=((1, 1.0), (1.5, 0.3)), attack=0.002, decay=60)
    return normalize(reverb(s, wet=0.15, tail=0.08), 0.22)


def click():
    """클릭: 맑게 위로 살짝 올라가는 SAO 메뉴 '띵'."""
    a = tone(1760, 0.35, partials=BELL, attack=0.002, decay=14, glide=0.015)
    b = tone(2637, 0.30, partials=BELL, attack=0.002, decay=16, glide=0.015)
    return normalize(reverb(mix(a, b, offsets=[0, 0.035]), wet=0.3, tail=0.3), 0.5)


def debuff():
    """상태이상: 낮게 떨어지는 세 음 + 살짝 흔들리는 음색."""
    notes = [(1318.5, 0.0), (1046.5, 0.09), (830.6, 0.18)]
    tracks = [tone(f, 0.45, partials=BELL, decay=9, vibrato=0.004, glide=-0.02) for f, _ in notes]
    detuned = [tone(f * 1.006, 0.45, partials=BELL, decay=9, glide=-0.02) for f, _ in notes]
    s = mix(*tracks, *detuned, offsets=[o for _, o in notes] * 2)
    return normalize(reverb(s, wet=0.3, tail=0.35), 0.5)


def hp_warning():
    """HP 위험: 반음 차이로 부딪치는 두 음이 두 번 울리는 경보."""
    pulse = mix(
        tone(880, 0.16, partials=((1, 1.0), (3, 0.25), (5, 0.1)), attack=0.004, decay=6),
        tone(932.3, 0.16, partials=((1, 0.8), (3, 0.2)), attack=0.004, decay=6),
    )
    s = mix(pulse, pulse, offsets=[0, 0.24])
    return normalize(reverb(s, wet=0.2, tail=0.25), 0.55)


if __name__ == "__main__":
    random.seed(0)
    for name, fn in [("hover", hover), ("click", click), ("debuff", debuff), ("hp_warning", hp_warning)]:
        save(name, fn())
