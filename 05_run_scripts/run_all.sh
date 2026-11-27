#!/bin/bash
# SAO HUD 통합 실행 스크립트
# Python 백엔드와 Flutter 데스크톱 앱을 동시에 실행합니다.

echo "========================================="
echo "  SAO HUD 시스템 시작"
echo "========================================"
echo ""

# Python 백엔드 시작 (백그라운드)
echo ">>> Python 백엔드 시작 중..."
cd /Users/hayoung/Desktop/ToyProject/damagocci/python_backend
/Users/hayoung/Desktop/ToyProject/damagocci/python_backend/venv/bin/python main.py &
PY_PID=$!

echo "   Python 백엔드 PID: $PY_PID"
echo "   WebSocket 주소: ws://127.0.0.1:8080"
echo "   (5초 후 Flutter가 시작됩니다)"
echo ""

# 5초 대기 - Python 백엔드가 시작될 시간 부여
sleep 5

# Flutter 앱 시작
echo ">>> Flutter 데스크톱 앱 시작..."
cd /Users/hayoung/Desktop/ToyProject/damagocci/saohud_desktop
flutter run -d macos

# 앱이 종료되면 Python 백엔드도 종료
echo ""
echo ">>> Flutter 앱이 종료되었습니다."
echo ">>> Python 백엔드도 종료합니다..."
kill $PY_PID 2>/dev/null
wait $PY_PID 2>/dev/null
echo "=== SAO HUD 시스템 종료 ==="