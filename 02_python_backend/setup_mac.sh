#!/bin/bash
echo "🍎 Mac 환경 세팅을 시작합니다..."

# 1. 가상환경 생성 (Python 3.11 우선 사용)
if command -v python3.11 &> /dev/null; then
    python3.11 -m venv .venv
else
    python3 -m venv .venv
fi

# 2. 가상환경 활성화 및 패키지 설치
source .venv/bin/activate
pip install --upgrade pip
pip install -r requirements.txt

# 3. Dock 에 Damagocci 이름/아이콘으로 표시되는 실행 번들 생성
./build_mac_app.sh

echo "✅ Mac 환경 세팅 완료! 실행하려면: ./run_mac.sh"
