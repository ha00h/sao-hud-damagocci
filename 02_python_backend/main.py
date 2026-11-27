import os
import socket
import sys
import threading
import time

from damagocci import config
from damagocci.stage import stage


def _port_available(host: str, port: int) -> bool:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        try:
            sock.bind((host, port))
        except OSError:
            return False
    return True


def _watch_parent(pid: int) -> None:
    """실행한 앱이 죽으면 카메라와 포트를 붙잡고 남지 않도록 같이 종료한다."""
    while True:
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            try:
                stage("parent_gone")
            except OSError:
                pass  # 앱이 죽으면 출력 파이프도 닫혀 있다
            os._exit(0)
        except PermissionError:
            pass
        time.sleep(2)


if __name__ == "__main__":
    stage("boot")
    if not _port_available(config.HOST, config.PORT):
        stage("port_in_use", f"{config.HOST}:{config.PORT}")
        sys.exit(2)

    parent_pid = os.environ.get("DAMAGOCCI_PARENT_PID")
    if parent_pid:
        threading.Thread(target=_watch_parent, args=(int(parent_pid),), daemon=True).start()

    import uvicorn

    from damagocci.server.app import app  # 모델 로딩

    stage("models")
    uvicorn.run(app, host=config.HOST, port=config.PORT)
