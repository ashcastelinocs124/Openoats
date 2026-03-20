from pydantic import BaseModel


class JoinRequest(BaseModel):
    url: str
    bot_name: str | None = None


class JoinResponse(BaseModel):
    session_id: str
    ws_url: str


class LeaveRequest(BaseModel):
    session_id: str


class SessionStatus(BaseModel):
    session_id: str
    state: str  # "connecting", "waiting", "joined", "ended", "error"
    participant_count: int = 0
    error: str | None = None
