import re
import uuid
from dataclasses import dataclass


@dataclass
class BotSession:
    session_id: str
    meeting_id: str
    password: str
    bot_name: str
    state: str = "connecting"
    participant_count: int = 0
    error: str | None = None


class SessionManager:
    def __init__(self) -> None:
        self._sessions: dict[str, BotSession] = {}

    def create_session(self, meeting_url: str, bot_name: str) -> BotSession:
        meeting_id, password = self._parse_zoom_url(meeting_url)
        session_id = str(uuid.uuid4())[:8]
        session = BotSession(
            session_id=session_id,
            meeting_id=meeting_id,
            password=password,
            bot_name=bot_name,
        )
        self._sessions[session_id] = session
        return session

    def get_session(self, session_id: str) -> BotSession | None:
        return self._sessions.get(session_id)

    def remove_session(self, session_id: str) -> None:
        self._sessions.pop(session_id, None)

    @staticmethod
    def _parse_zoom_url(url: str) -> tuple[str, str]:
        match = re.search(r"/j/(\d+)", url)
        if not match:
            raise ValueError(f"Invalid Zoom URL: could not extract meeting ID from {url}")
        meeting_id = match.group(1)
        pwd_match = re.search(r"[?&]pwd=([^&]+)", url)
        password = pwd_match.group(1) if pwd_match else ""
        return meeting_id, password
