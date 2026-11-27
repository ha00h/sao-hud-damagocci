"""
COCO -> 3클래스 서브셋 생성 (person, bottle, cup)

- 원본 COCO 라벨(80클래스)에서 타겟 클래스만 골라 ID 리매핑
  person(0)->0, bottle(39)->1, cup(41)->2
- 타겟 클래스가 있는 이미지만 심볼릭 링크로 연결 (디스크 절약)
- 학습용 coco_subset.yaml 생성

사용법:
  python prepare_coco_subset.py

나중에 클래스를 늘릴 때:
  1. 아래 CLASS_MAP / NAMES에 클래스를 추가 (예: 과자/빵은 직접 라벨링한 데이터)
  2. COCO에서 비슷한 클래스를 더 가져올 수도 있음
     (wine glass=40, sandwich=48, donut=54, cake=55, banana=46, apple=47 등)
  3. 이 스크립트를 다시 실행
"""

from pathlib import Path

# ── 설정: 클래스를 늘릴 때는 여기만 수정하면 됩니다 ──
# (COCO 80클래스 ID 기준: person=0, bottle=39, cup=41)
CLASS_MAP = {0: 0, 39: 1, 41: 2}
NAMES = ["person", "bottle", "cup"]

ROOT = Path(__file__).resolve().parent
SRC = ROOT / "datasets" / "coco"
DST = ROOT / "datasets" / "coco_subset"
YAML_PATH = ROOT / "coco_subset.yaml"


def filter_split(split: str):
    """한 스플릿에 대해 라벨 필터링 + 이미지 심볼릭 링크"""
    src_labels = SRC / "labels" / split
    src_images = SRC / "images" / split
    if not src_images.exists():
        print(f"  {split}: 이미지 폴더 없음, 건너뜀 ({src_images})")
        return None
    if not src_labels.exists():
        print(f"  {split}: 라벨 폴더 없음, 건너뜀 ({src_labels})")
        return None

    dst_labels = DST / "labels" / split
    dst_images = DST / "images" / split
    dst_labels.mkdir(parents=True, exist_ok=True)
    dst_images.mkdir(parents=True, exist_ok=True)

    kept = 0
    counts = [0] * len(NAMES)
    for txt in sorted(src_labels.glob("*.txt")):
        img = src_images / f"{txt.stem}.jpg"
        if not img.exists():
            continue  # 이미지가 없는 라벨은 제외

        out_lines = []
        for line in txt.read_text().splitlines():
            parts = line.split()
            if not parts:
                continue
            cls = int(float(parts[0]))
            if cls in CLASS_MAP:
                counts[CLASS_MAP[cls]] += 1
                parts[0] = str(CLASS_MAP[cls])
                out_lines.append(" ".join(parts))

        if not out_lines:
            continue  # 타겟 클래스가 하나도 없는 이미지는 제외

        (dst_labels / txt.name).write_text("\n".join(out_lines) + "\n")
        link = dst_images / img.name
        if not link.exists():
            link.symlink_to(img.resolve())
        kept += 1

    dist = ", ".join(f"{n}={c:,}" for n, c in zip(NAMES, counts))
    print(f"  {split}: 이미지 {kept:,}개  |  라벨 수({dist})")
    return kept


def write_yaml():
    has_train = (DST / "images" / "train2017").exists()
    has_val = (DST / "images" / "val2017").exists()
    if not (has_train or has_val):
        raise SystemExit("서브셋이 비어 있습니다. 먼저 python download_coco.py를 실행하세요.")

    train = "images/train2017" if has_train else "images/val2017"
    val = "images/val2017" if has_val else train
    if not has_train:
        print("  * train2017이 없어 val2017으로 학습/검증합니다 (빠른 파이프라인 테스트용)")

    names_block = "\n".join(f"  - {n}" for n in NAMES)
    yaml_text = (
        f"# COCO 서브셋 ({', '.join(NAMES)}) - prepare_coco_subset.py 자동 생성\n"
        f"path: {DST}\n"
        f"train: {train}\n"
        f"val: {val}\n"
        f"\n"
        f"nc: {len(NAMES)}\n"
        f"names:\n{names_block}\n"
    )
    YAML_PATH.write_text(yaml_text)
    print(f"  설정 파일 생성: {YAML_PATH}")


def main():
    print("COCO 서브셋 생성 시작")
    for split in ("train2017", "val2017"):
        filter_split(split)
    write_yaml()
    print("\n완료! 다음 단계: python train_yolo26.py")


if __name__ == "__main__":
    main()
