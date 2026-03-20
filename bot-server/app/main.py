from fastapi import FastAPI, HTTPException, WebSocket
from pydantic_settings import BaseSettings

from .audio_streamer import stream_audio
from .models import JoinRequest, JoinResponse, LeaveRequest, SessionStatus
from .session_manager import SessionManager


class Settings(BaseSettings):
    zoom_sdk_key: str = ""
    zoom_sdk_secret: str = ""
    bot_name: str = "OpenOats Notetaker"
    host: str = "0.0.0.0"
    port: int = 8080

    class Config:
        env_file = ".env"


settings = Settings()
app = FastAPI(title="OpenOats Bot Server")
session_manager = SessionManager()


@app.get("/health")
async def health():
    return {"status": "ok"}


@app.post("/join", response_model=JoinResponse)
async def join_meeting(req: JoinRequest):
    bot_name = req.bot_name or settings.bot_name
    try:
        session = session_manager.create_session(req.url, bot_name)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    ws_url = f"ws://{settings.host}:{settings.port}/ws/{session.session_id}"
    return JoinResponse(session_id=session.session_id, ws_url=ws_url)


@app.post("/leave")
async def leave_meeting(req: LeaveRequest):
    session = session_manager.get_session(req.session_id)
    if not session:
        raise HTTPException(status_code=404, detail="Session not found")
    session.state = "ended"
    session_manager.remove_session(req.session_id)
    return {"status": "left"}


@app.get("/status/{session_id}", response_model=SessionStatus)
async def session_status(session_id: str):
    session = session_manager.get_session(session_id)
    if not session:
        raise HTTPException(status_code=404, detail="Session not found")
    return SessionStatus(
        session_id=session.session_id,
        state=session.state,
        participant_count=session.participant_count,
        error=session.error,
    )


@app.websocket("/ws/{session_id}")
async def websocket_endpoint(websocket: WebSocket, session_id: str):
    session = session_manager.get_session(session_id)
    if not session:
        await websocket.close(code=4004, reason="Session not found")
        return

    await websocket.accept()
    session.state = "joined"

    try:
        await stream_audio(websocket, session_id, test_mode=True)
    finally:
        session.state = "ended"
        session_manager.remove_session(session_id)
