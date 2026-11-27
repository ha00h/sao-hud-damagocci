"""Flutter 앱(Status HUD)이 백엔드를 실행했을 때 진행 상황을 알 수 있도록 표준 출력에 남기는 표시.

형식: `[STAGE] <이름> [설명]` 한 줄.
- boot: 프로세스 시작
- models: 모델 로딩 완료 (곧 포트를 연다)
- camera: 카메라 열림
- camera_failed: 카메라를 열 수 없음
- port_in_use: 포트가 이미 사용 중이라 종료
- parent_gone: 실행한 앱이 종료되어 같이 종료
"""


def stage(name: str, detail: str = "") -> None:
    print(f"[STAGE] {name} {detail}".rstrip(), flush=True)
