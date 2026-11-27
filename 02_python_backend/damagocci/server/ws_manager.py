import json
from fastapi import WebSocket

class WSManager:
    def __init__(self):
        self.clients = set()

    async def connect(self, websocket: WebSocket):
        await websocket.accept()
        self.clients.add(websocket)

    def disconnect(self, websocket: WebSocket):
        self.clients.discard(websocket)

    async def send_json(self, websocket: WebSocket, payload: dict):
        try:
            await websocket.send_text(json.dumps(payload))
        except Exception:
            self.disconnect(websocket)

    async def broadcast_json(self, payload: dict):
        message = json.dumps(payload)
        for client in list(self.clients):
            try:
                await client.send_text(message)
            except Exception:
                self.disconnect(client)

ws_manager = WSManager()
