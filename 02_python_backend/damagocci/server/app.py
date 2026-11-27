import asyncio
import json
import time
from contextlib import asynccontextmanager
from fastapi import FastAPI, WebSocket, WebSocketDisconnect
from fastapi.middleware.cors import CORSMiddleware

from damagocci import config
from damagocci.desktop.app_icon import set_app_icon
from damagocci.server.ws_manager import ws_manager
from damagocci.vision.detector import VisionDetector

# macOS 에서는 아이콘 설정만으로도 Dock 에 등록되므로 화면을 띄울 때만 호출
if config.DEBUG_VIEW:
    set_app_icon()

detector = VisionDetector()

@asynccontextmanager
async def lifespan(app: FastAPI):
    task = asyncio.create_task(detector.run_loop())
    yield
    task.cancel()

app = FastAPI(title="SAO HUD Python Backend", lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

async def handle_message(websocket: WebSocket, data: str):
    try:
        message = json.loads(data)
    except json.JSONDecodeError:
        print(f"Received non-JSON from Flutter: {data}")
        return
    if not isinstance(message, dict):
        return

    request_type = message.get("type")
    if request_type == "get_frame":
        image = await asyncio.to_thread(detector.get_latest_frame_base64)
        if image is None:
            await ws_manager.send_json(websocket, {"type": "error", "message": "frame_not_ready"})
            return
        payload = {
            "type": "frame",
            "format": "jpeg",
            "data": image,
            "timestamp": time.time(),
        }
        # 심층안 등: overlay=true 일 때만 YOLO/관절 좌표를 같이 보낸다.
        if message.get("overlay"):
            payload["overlay"] = detector.get_overlay()
        await ws_manager.send_json(websocket, payload)
    elif request_type == "away_cancel":
        # 확인 팝업에서 '아직 자리 있음' — soft away 취소 후 클라에도 알림
        if detector.cancel_away_pending():
            await ws_manager.broadcast_json({"type": "event", "event": "away_dismissed", "timestamp": time.time()})
            print("away_pending cancelled by client")
        else:
            print("away_cancel ignored (not pending)")
    elif request_type == "away_confirm":
        # 확인 팝업에서 '자리 비움' — soft 대기 즉시 하드 away
        transition = detector.confirm_away_pending()
        if transition:
            from damagocci.vision.presence import ABSENT, TRANSITION_EVENTS

            now = time.time()
            if transition[1] == ABSENT:
                detector._reset_sitting_baseline()
            for transition_event in TRANSITION_EVENTS.get(transition, []):
                await detector._send_event(transition_event, now)
            print("away_pending confirmed by client")
        else:
            print("away_confirm ignored (not pending)")
    elif request_type == "event":
        print(f"Event from Flutter: {message.get('event')}")
    else:
        print(f"Unknown request from Flutter: {message}")

@app.websocket("/ws")
async def websocket_endpoint(websocket: WebSocket):
    await ws_manager.connect(websocket)
    try:
        while True:
            data = await websocket.receive_text()
            await handle_message(websocket, data)
    except WebSocketDisconnect:
        pass
    except Exception as e:
        print(f"WebSocket error: {e}")
    finally:
        ws_manager.disconnect(websocket)

@app.get("/")
async def root():
    return {"message": "SAO HUD Backend - Live AI Mode", "device": detector.device}
