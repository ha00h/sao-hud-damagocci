@echo off
chcp 65001 > nul
echo 🪟 Windows (CUDA) 환경 세팅을 시작합니다...

:: 1. 가상환경 생성
python -m venv .venv
call .venv\Scripts\activate.bat

:: 2. pip 업그레이드
python -m pip install --upgrade pip

:: 3. NVIDIA CUDA 지원 PyTorch 먼저 설치 (CUDA 12.4 기준)
echo 🚀 CUDA 지원 PyTorch 설치 중...
pip install torch torchvision --index-url https://pytorch.org

:: 4. 나머지 패키지 설치
echo 📦 requirements.txt 패키지 설치 중...
pip install -r requirements.txt

echo ✅ Windows 환경 세팅 완료!
pause
