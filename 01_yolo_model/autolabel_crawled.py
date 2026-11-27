"""
크롤링 이미지 오토라벨링
  - dataset/<폴더>/ 에 있는 라벨 없는 이미지를 yolo26n.pt(COCO 80클래스)로 검출해서
    폴더 이름에 맞는 클래스로 변환해 dataset/<폴더>/labels/<이미지명>.txt 로 저장

폴더 -> 클래스 매핑:
  코카콜라   -> 4 (cocacola): bottle(39)/cup(41) 검출을 cocacola로 기록
  펩시       -> 5 (pepsi):    bottle(39)/cup(41) 검출을 pepsi로 기록
  빼빼로(낱개) -> 3 (snack):   bottle/cup 외 전부 snack으로 기록 (임시 폴백)

사용법:
  python autolabel_crawled.py            # 전체 폴더 처리
  python autolabel_crawled.py --conf 0.4
"""

import argparse
from pathlib import Path

from ultralytics import YOLO

ROOT = Path(__file__).resolve().parent
DATA_DIR = ROOT / "dataset"

# 폴더명 -> (타겟 클래스 id, 검출에 사용할 COCO 클래스 id 목록)
FOLDER_RULES = {
    "코카콜라": (4, [39, 41]),       # bottle, cup -> cocacola
    "펩시": (5, [39, 41]),           # bottle, cup -> pepsi
    "빼빼로(낱개)": (3, None),       # COCO 80클래스 전부 -> snack (폴백)
}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--conf", type=float, default=0.35)
    args = parser.parse_args()

    model = YOLO(str(ROOT / "yolo26n.pt"))
    names = model.names  # {0: 'person', ...}

    exts = {".jpg", ".jpeg", ".png", ".webp"}
    for folder, (target_cls, src_classes) in FOLDER_RULES.items():
        img_dir = DATA_DIR / folder
        if not img_dir.exists():
            continue
        lbl_dir = img_dir / "labels"
        lbl_dir.mkdir(exist_ok=True)

        imgs = [p for p in sorted(img_dir.iterdir()) if p.suffix.lower() in exts]
        if not imgs:
            print(f"[{folder}] 이미지 없음, 건너뜀")
            continue

        n_labeled = 0
        for img in imgs:
            out = lbl_dir / (img.stem + ".txt")
            if out.exists():
                n_labeled += 1
                continue

            r = model.predict(str(img), conf=args.conf, verbose=False)[0]
            lines = []
            h, w = r.orig_shape
            for box in r.boxes:
                cls = int(box.cls.item())
                if src_classes is not None and cls not in src_classes:
                    continue
                x_c, y_c, bw, bh = box.xywhn[0].tolist()
                lines.append(f"{target_cls} {x_c:.6f} {y_c:.6f} {bw:.6f} {bh:.6f}")

            if lines:
                out.write_text("\n".join(lines) + "\n")
                det = ", ".join(sorted({names[int(b.cls.item())] for b in r.boxes}))
                print(f"[{folder}] {img.name}: {len(lines)}개 박스 ({det})")
                n_labeled += 1
            else:
                print(f"[{folder}] {img.name}: 검출 없음 -> 라벨 생략")

        print(f"[{folder}] 라벨 {n_labeled}/{len(imgs)}장 준비됨\n")


if __name__ == "__main__":
    main()
