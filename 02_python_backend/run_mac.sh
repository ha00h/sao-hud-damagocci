#!/bin/bash
# Dock 에 "Damagocci" 로 표시되도록 복제한 번들 실행 파일로 main.py 를 실행한다.
cd "$(dirname "$0")"

APP_BIN="build/Damagocci.app/Contents/MacOS/Damagocci"
if [ ! -x "$APP_BIN" ]; then
    ./build_mac_app.sh || exec .venv/bin/python main.py
fi

# framework 파이썬이 venv 를 인식하게 하는 변수 (.venv/bin/python 스텁이 하는 일과 동일)
export __PYVENV_LAUNCHER__="$PWD/.venv/bin/python"
exec "$APP_BIN" main.py "$@"
