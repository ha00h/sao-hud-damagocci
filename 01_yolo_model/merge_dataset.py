"""
COCO + Roboflow(브랜드) + 빼빼로 + cola-cup -> 통합 데이터셋 생성

최종 클래스:
  0 person     사람
  1 bottle     음료(콜라 아님 -> 시스템에서 '물'로 판단)
  2 cup        컵(물/음료)
  3 snack      간식(빼빼로만)
  4 cocacola   코카콜라
  5 pepsi      펩시

매핑 규칙:
  COCO:     person(0)->0, bottle(39)->1, cup(41)->2
  Roboflow(브랜드): cocacola(1)->4, Pepsi(0)->5, sevenup(2)->1, sprite(3)->1
  Roboflow(빼빼로): pepero(0)->3 (snack)
  Roboflow(cola-cup): cocacola(0)->4, cup(1)->2, pepsi(2)->5

출력: datasets/merged + merged.yaml
"""

import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parent

COCO_SRC = ROOT / "datasets" / "coco"
RF_SRC = ROOT / "brand_dataset"
PEPERO_SRC = ROOT / "pepero_dataset"
COLA_CUP_SRC = ROOT / "cola_cup_dataset"
DST = ROOT / "datasets" / "merged"
YAML_PATH = ROOT / "merged.yaml"

# ── 클래스 매핑 (수정은 여기만) ──
COCO_MAP = {0: 0, 39: 1, 41: 2}
RF_MAP = {1: 4, 0: 5, 2: 1, 3: 1}  # Pepsi->pepsi, cocacola->cocacola, sevenup/sprite->bottle
PEPERO_MAP = {0: 3}  # pepero -> snack
COLA_CUP_MAP = {0: 4, 1: 2, 2: 5}  # cocacola, cup, pepsi

NAMES = ["person", "bottle", "cup", "snack", "cocacola", "pepsi"]


def merge_coco_split(split: str, out_split: str):
    """COCO 라벨 필터링 + 이미지 심볼릭 링크"""
    src_labels = COCO_SRC / "labels" / split
    src_images = COCO_SRC / "images" / split
    if not src_images.exists() or not src_labels.exists():
        print(f"  COCO {split}: 없음, 건너뜀")
        return

    dst_labels = DST / "labels" / out_split
    dst_images = DST / "images" / out_split
    dst_labels.mkdir(parents=True, exist_ok=True)
    dst_images.mkdir(parents=True, exist_ok=True)

    kept = 0
    counts = [0] * len(NAMES)
    for txt in sorted(src_labels.glob("*.txt")):
        img = src_images / f"{txt.stem}.jpg"
        if not img.exists():
            continue

        out_lines = []
        for line in txt.read_text().splitlines():
            parts = line.split()
            if not parts:
                continue
            cls = int(float(parts[0]))
            if cls in COCO_MAP:
                counts[COCO_MAP[cls]] += 1
                parts[0] = str(COCO_MAP[cls])
                out_lines.append(" ".join(parts))

        if not out_lines:
            continue

        (dst_labels / txt.name).write_text("\n".join(out_lines) + "\n")
        link = dst_images / img.name
        if not link.exists():
            link.symlink_to(img.resolve())
        kept += 1

    dist = ", ".join(f"{n}={c:,}" for n, c in zip(NAMES, counts))
    print(f"  COCO {split} -> {out_split}: {kept:,}장 ({dist})")


def _import_yolo_folder(src_dir: Path, out_split: str, class_map: dict, prefix: str, label: str):
    """YOLO 형식 폴더(images/ + labels/)를 리매핑해 merged에 복사"""
    if not src_dir.exists():
        print(f"  {label} {src_dir.name}: 없음, 건너뜀")
        return

    dst_labels = DST / "labels" / out_split
    dst_images = DST / "images" / out_split
    dst_labels.mkdir(parents=True, exist_ok=True)
    dst_images.mkdir(parents=True, exist_ok=True)

    kept = 0
    counts = [0] * len(NAMES)
    for txt in sorted((src_dir / "labels").glob("*.txt")):
        imgs = list((src_dir / "images").glob(f"{txt.stem}.*"))
        if not imgs:
            continue
        img = imgs[0]

        out_lines = []
        for line in txt.read_text().splitlines():
            parts = line.split()
            if not parts:
                continue
            cls = int(float(parts[0]))
            if cls in class_map:
                counts[class_map[cls]] += 1
                parts[0] = str(class_map[cls])
                out_lines.append(" ".join(parts))

        (dst_labels / f"{prefix}{txt.name}").write_text("\n".join(out_lines) + ("\n" if out_lines else ""))
        shutil.copy2(img, dst_images / f"{prefix}{img.name}")
        kept += 1

    dist = ", ".join(f"{n}={c:,}" for n, c in zip(NAMES, counts))
    print(f"  {label} {src_dir.name} -> {out_split}: {kept:,}장 ({dist})")


def import_roboflow(split: str, out_split: str):
    _import_yolo_folder(RF_SRC / split, out_split, RF_MAP, "rf_", "브랜드")


def import_pepero(split: str, out_split: str):
    _import_yolo_folder(PEPERO_SRC / split, out_split, PEPERO_MAP, "pp_", "빼빼로")


def import_cola_cup(split: str, out_split: str):
    _import_yolo_folder(COLA_CUP_SRC / split, out_split, COLA_CUP_MAP, "cc_", "cola-cup")


def write_yaml():
    names_block = "\n".join(f"  - {n}" for n in NAMES)
    yaml_text = (
        f"# 통합 데이터셋 ({', '.join(NAMES)}) - merge_dataset.py 자동 생성\n"
        f"# 구성: COCO + 브랜드 + 빼빼로(snack) + cola-cup v2(cocacola/cup/pepsi)\n"
        f"path: {DST}\n"
        f"train: images/train2017\n"
        f"val: images/val2017\n"
        f"\n"
        f"nc: {len(NAMES)}\n"
        f"names:\n{names_block}\n"
    )
    YAML_PATH.write_text(yaml_text)
    print(f"  설정 파일 생성: {YAML_PATH}")


def main():
    print("통합 데이터셋 생성 시작")
    print(
        f"  소스: COCO={COCO_SRC.exists()}, 브랜드={RF_SRC.exists()}, "
        f"빼빼로={PEPERO_SRC.exists()}, cola-cup={COLA_CUP_SRC.exists()}"
    )
    merge_coco_split("train2017", "train2017")
    merge_coco_split("val2017", "val2017")
    import_roboflow("train", "train2017")
    import_roboflow("valid", "val2017")
    import_pepero("train", "train2017")
    import_pepero("valid", "val2017")
    import_cola_cup("train", "train2017")
    import_cola_cup("valid", "val2017")
    write_yaml()
    print("\n완료! 학습: python train_yolo26.py --data merged.yaml --epochs 5")


if __name__ == "__main__":
    main()
