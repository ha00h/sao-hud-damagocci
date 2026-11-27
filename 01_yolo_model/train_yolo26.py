"""
YOLO26 재학습

사용법:
  python train_yolo26.py --data merged.yaml --epochs 10
  python train_yolo26.py --weights runs/.../best.pt --epochs 8 --patience 3
  python train_yolo26.py --resume runs/.../last.pt --epochs 15
  python train_yolo26.py --device cpu
"""

import argparse
from pathlib import Path

from ultralytics import YOLO

ROOT = Path(__file__).resolve().parent


def main():
    parser = argparse.ArgumentParser(description="YOLO26 재학습")
    parser.add_argument("--data", default="merged.yaml", help="데이터셋 yaml")
    parser.add_argument("--epochs", type=int, default=10)
    parser.add_argument("--batch", type=int, default=16)
    parser.add_argument("--imgsz", type=int, default=640)
    parser.add_argument("--device", default="mps", help="mps / cpu")
    parser.add_argument("--workers", type=int, default=0, help="MPS hang 완화: 0 권장")
    parser.add_argument("--patience", type=int, default=50, help="mAP 개선 없으면 조기종료 (epoch 수)")
    parser.add_argument("--lr0", type=float, default=None, help="초기 학습률 (이어학습 시 0.001 권장)")
    parser.add_argument("--weights", default="yolo26n.pt", help="시작 가중치 (best.pt 이어학습 시)")
    parser.add_argument("--resume", default=None, help="last.pt 경로 — 체크포인트에서 재개")
    parser.add_argument("--name", default=None, help="결과 폴더명")
    parser.add_argument("--exist-ok", action="store_true")
    args = parser.parse_args()

    data_path = ROOT / args.data
    if not data_path.exists():
        raise SystemExit(f"데이터셋 yaml이 없습니다: {data_path}")

    if args.resume:
        ckpt = ROOT / args.resume if not Path(args.resume).is_absolute() else Path(args.resume)
        if not ckpt.exists():
            raise SystemExit(f"체크포인트 없음: {ckpt}")
        print(f"재개 학습: {ckpt}, target epochs={args.epochs}, patience={args.patience}")
        model = YOLO(str(ckpt))
        model.train(resume=True, epochs=args.epochs, patience=args.patience)
    else:
        weights = ROOT / args.weights if not Path(args.weights).is_absolute() else Path(args.weights)
        if not weights.exists():
            # yolo26n.pt 는 루트에 있음
            weights = ROOT / args.weights
        if args.name is None:
            args.name = f"yolo26_{data_path.stem}"
        print(
            f"학습 시작: weights={weights.name}, data={args.data}, "
            f"epochs={args.epochs}, batch={args.batch}, device={args.device}, "
            f"workers={args.workers}, patience={args.patience}, lr0={args.lr0}"
        )
        model = YOLO(str(weights))
        train_kw = dict(
            data=str(data_path),
            epochs=args.epochs,
            batch=args.batch,
            imgsz=args.imgsz,
            device=args.device,
            workers=args.workers,
            patience=args.patience,
            project=str(ROOT / "runs"),
            name=args.name,
            exist_ok=args.exist_ok,
        )
        if args.lr0 is not None:
            train_kw["lr0"] = args.lr0
            train_kw["optimizer"] = "AdamW"
        model.train(**train_kw)

    print("\n학습 완료!")
    print(f"  결과 폴더: {model.trainer.save_dir}")
    print(f"  베스트 모델: {model.trainer.best}")


if __name__ == "__main__":
    main()
