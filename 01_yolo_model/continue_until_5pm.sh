#!/bin/zsh
# 오후 5시(KST)까지 이어서 학습 → 종료 후 평가+리포트+ONNX
# - best.pt에서 추가 학습 (patience=3: 개선 없으면 조기종료)
# - 17:00 되면 학습 강제 종료 후 평가 진행
set -euo pipefail

ROOT="/Users/hayoung/Desktop/ToyProject/damagocci/yolo_model"
cd "$ROOT"
PY="$ROOT/venv/bin/python"
YOLO="$ROOT/venv/bin/yolo"
LOG_DIR="/Users/hayoung/.cursor/projects/Users-hayoung-Desktop-ToyProject-damagocci-yolo-model/terminals"
TRAIN_LOG="$ROOT/runs/continue_until_5pm_train.log"
ORCH_LOG="$ROOT/runs/continue_until_5pm_orch.log"
WEIGHTS_IN="runs/yolo26_merged_e5_pepero/weights/best.pt"
RUN_NAME="yolo26_merged_e5plus"
DEADLINE_H=17
DEADLINE_M=0

exec > >(tee -a "$ORCH_LOG") 2>&1
echo "===== $(date '+%Y-%m-%d %H:%M:%S') orchestrator start ====="
echo "deadline: today ${DEADLINE_H}:$(printf '%02d' $DEADLINE_M) KST"
echo "start weights: $WEIGHTS_IN"

# ~9시간이면 추가 7~8 epoch 여유 → epochs=10 + patience=3
# (이미 좋은 가중치에서 시작하므로 개선 없으면 빨리 멈춤)
nohup "$PY" train_yolo26.py \
  --weights "$WEIGHTS_IN" \
  --data merged.yaml \
  --epochs 10 \
  --batch 16 \
  --device mps \
  --workers 0 \
  --patience 3 \
  --name "$RUN_NAME" \
  --exist-ok \
  > "$TRAIN_LOG" 2>&1 &
TRAIN_PID=$!
echo "train PID=$TRAIN_PID log=$TRAIN_LOG"
caffeinate -dims -w "$TRAIN_PID" &
CAFFEINE_PID=$!
echo "caffeinate PID=$CAFFEINE_PID"

PREV_IT=""
STALL=0
while kill -0 "$TRAIN_PID" 2>/dev/null; do
  NOW_H=$(date +%-H)
  NOW_M=$(date +%-M)
  # 17:00 도달하면 종료
  if [ "$NOW_H" -gt "$DEADLINE_H" ] || { [ "$NOW_H" -eq "$DEADLINE_H" ] && [ "$NOW_M" -ge "$DEADLINE_M" ]; }; then
    echo "[$(date '+%H:%M:%S')] deadline reached — stopping train PID $TRAIN_PID"
    kill "$TRAIN_PID" 2>/dev/null || true
    sleep 5
    kill -9 "$TRAIN_PID" 2>/dev/null || true
    break
  fi

  # 진행 로그 깨우기
  kill -0 "$TRAIN_PID" 2>/dev/null || true
  TAIL=$(tail -c 1200 "$TRAIN_LOG" 2>/dev/null | tr '\r' '\n' | grep -E '[0-9]+/[0-9]+|EarlyStopping|학습 완료|Epoch' | tail -1 || true)
  IT=$(echo "$TAIL" | grep -oE '[0-9]+/[0-9]+' | head -1 || true)
  CPU=$(ps -p "$TRAIN_PID" -o %cpu= 2>/dev/null | tr -d ' ' || echo 0)
  echo "[wake $(date '+%H:%M:%S')] cpu=${CPU}% | ${TAIL}"
  if [ -n "$IT" ] && [ "$IT" = "$PREV_IT" ]; then
    STALL=$((STALL + 1))
    if [ "$STALL" -ge 10 ]; then
      echo "  !! stall ${STALL} (~15min) at $IT — leave running (MPS may recover); deadline still applies"
    fi
  else
    STALL=0
  fi
  PREV_IT="$IT"
  sleep 90
done

wait "$TRAIN_PID" 2>/dev/null || true
kill "$CAFFEINE_PID" 2>/dev/null || true
echo "===== $(date '+%Y-%m-%d %H:%M:%S') training finished ====="

BEST="$ROOT/runs/$RUN_NAME/weights/best.pt"
LAST="$ROOT/runs/$RUN_NAME/weights/last.pt"
# deadline kill 시 best가 아직 없으면 직전 5ep best 사용, last가 있으면 last 우선 평가 후보
EVAL_W="$BEST"
if [ ! -f "$EVAL_W" ] && [ -f "$LAST" ]; then
  EVAL_W="$LAST"
fi
if [ ! -f "$EVAL_W" ]; then
  echo "새 가중치 없음 — 기존 5ep best로 평가"
  EVAL_W="$ROOT/$WEIGHTS_IN"
fi
echo "eval weights: $EVAL_W"

# ONNX
"$YOLO" export model="$EVAL_W" format=onnx || true

# 공식 평가 + 운영 포인트 평가 (evaluate.py가 REPORT에 append)
"$PY" yolo_eval/evaluate.py --weights "$EVAL_W" --conf 0.001 --device mps || true
"$PY" yolo_eval/evaluate.py --weights "$EVAL_W" --conf 0.25 --device mps || true

# 학습 results.csv 요약도 리포트에 추가
"$PY" - <<PY
from datetime import datetime
from pathlib import Path
import csv

root = Path("$ROOT")
run = root / "runs" / "$RUN_NAME"
report = root / "yolo_eval" / "results" / "REPORT_yolo26.md"
csv_path = run / "results.csv"
lines = [
    "",
    f"## {datetime.now().strftime('%Y-%m-%d %H:%M')} — 추가 학습 종료 요약 (5pm deadline / early-stop)",
    "",
    f"- 시작 가중치: \`$WEIGHTS_IN\`",
    f"- 결과 폴더: \`runs/$RUN_NAME\`",
    f"- 평가 가중치: \`$EVAL_W\`",
    f"- 종료 시각: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}",
    "",
]
if csv_path.exists():
    rows = list(csv.DictReader(csv_path.open()))
    lines += [
        "### 추가 학습 epoch별 val",
        "",
        "| epoch | P | R | mAP50 | mAP50-95 |",
        "|---|---|---|---|---|",
    ]
    for r in rows:
        lines.append(
            f"| {r['epoch']} | {float(r['metrics/precision(B)']):.4f} | "
            f"{float(r['metrics/recall(B)']):.4f} | {float(r['metrics/mAP50(B)']):.4f} | "
            f"{float(r['metrics/mAP50-95(B)']):.4f} |"
        )
    if rows:
        best = max(rows, key=lambda r: float(r["metrics/mAP50(B)"]))
        lines += [
            "",
            f"**추가 학습 중 best mAP50**: {float(best['metrics/mAP50(B)']):.4f} "
            f"(epoch {best['epoch']})",
        ]
else:
    lines.append("_results.csv 없음 (학습이 epoch 완료 전에 종료됐을 수 있음)_")

lines += ["", "상세 지표는 바로 위 evaluate.py append 섹션 / `eval_results_*.json` 참고", "", "---", ""]
report.parent.mkdir(parents=True, exist_ok=True)
if not report.exists():
    report.write_text("# YOLO26 평가 리포트 (누적)\n\n---\n")
with report.open("a") as f:
    f.write("\n".join(lines))
print(f"report appended: {report}")
PY

echo "===== $(date '+%Y-%m-%d %H:%M:%S') all done ====="
