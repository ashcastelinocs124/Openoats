# Zoom Bot Integration — Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Add a server-side Zoom bot that joins meetings via the Zoom Meeting SDK, captures mixed audio, and streams it in real-time over WebSocket to the Openola Mac app — plugging into the existing transcription pipeline as an alternative "Them" audio source.

**Architecture:** Two components: (1) a Python/FastAPI bot server that wraps the Zoom Meeting SDK to join meetings and stream raw PCM audio over WebSocket, and (2) a Swift `ZoomBotAudioSource` in the Mac app that receives the WebSocket stream and produces `AsyncStream<AVAudioPCMBuffer>` — the same interface used by `SystemAudioCapture`. The `TranscriptionEngine` gets a mode switch to choose between system audio and bot audio for the "Them" channel.

**Tech Stack:** Python 3.11+, FastAPI, Zoom Meeting SDK (C++ headless Linux), WebSocket (uvicorn), Docker. Swift 6.2, URLSessionWebSocketTask, SwiftUI.

**Design doc:** `docs/plans/2026-03-19-zoom-bot-integration-design.md`

---

## Task 1: Bot Server — Project Scaffold

Sets up the Python project structure for the bot server.

**Files:**
- Create: `bot-server/requirements.txt`
- Create: `bot-server/Dockerfile`
- Create: `bot-server/docker-compose.yml`
- Create: `bot-server/.env.example`
- Create: `bot-server/app/__init__.py`
- Create: `bot-server/app/main.py`

**Step 1: Create `bot-server/requirements.txt`**

```
fastapi==0.115.0
uvicorn[standard]==0.30.0
websockets==13.0
pydantic==2.9.0
pydantic-settings==2.5.0
python-dotenv==1.0.1
```

**Step 2: Create `bot-server/.env.example`**

```bash
ZOOM_SDK_KEY=your_zoom_sdk_key
ZOOM_SDK_SECRET=your_zoom_sdk_secret
BOT_NAME=Openola Notetaker
HOST=0.0.0.0
PORT=8080
```

**Step 3: Create `bot-server/app/main.py` — minimal FastAPI skeleton**

```python
from fastapi import FastAPI
from pydantic_settings import BaseSettings


class Settings(BaseSettings):
    zoom_sdk_key: str = ""
    zoom_sdk_secret: str = ""
    bot_name: str = "Openola Notetaker"
    host: str = "0.0.0.0"
    port: int = 8080

    class Config:
        env_file = ".env"


settings = Settings()
app = FastAPI(title="Openola Bot Server")


@app.get("/health")
async def health():
    return {"status": "ok"}
```

**Step 4: Create `bot-server/Dockerfile`**

```dockerfile
FROM python:3.11-slim

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY . .

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8080"]
```

**Step 5: Create `bot-server/docker-compose.yml`**

```yaml
services:
  bot:
    build: .
    ports:
      - "8080:8080"
    env_file: .env
    restart: unless-stopped
```

**Step 6: Verify server starts**

Run: `cd bot-server && pip install -r requirements.txt && uvicorn app.main:app --port 8080 &`
Run: `curl http://localhost:8080/health`
Expected: `{"status":"ok"}`

**Step 7: Commit**

```bash
git add bot-server/
git commit -m "feat: scaffold bot server with FastAPI skeleton"
```

---

## Task 2: Bot Server — Session Management & REST API

Adds the `/join` and `/leave` endpoints with session state tracking (no Zoom SDK yet — that's Task 3).

**Files:**
- Create: `bot-server/app/models.py`
- Create: `bot-server/app/session_manager.py`
- Modify: `bot-server/app/main.py`

**Step 1: Create `bot-server/app/models.py`**

```python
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
```

**Step 2: Create `bot-server/app/session_manager.py`**

```python
import re
import uuid
from dataclasses import dataclass, field


@dataclass
class BotSession:
    session_id: str
    meeting_id: str
    password: str
    bot_name: str
    state: str = "connecting"  # connecting, waiting, joined, ended, error
    participant_count: int = 0
    error: str | None = None


class SessionManager:
    def __init__(self) -> None:
        self._sessions: dict[str, BotSession] = {}

    def create_session(
        self, meeting_url: str, bot_name: str
    ) -> BotSession:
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
        """Extract meeting ID and password from a Zoom URL."""
        # https://zoom.us/j/98765432100?pwd=abc123
        # https://us02web.zoom.us/j/98765432100?pwd=abc123
        match = re.search(r"/j/(\d+)", url)
        if not match:
            raise ValueError(f"Invalid Zoom URL: could not extract meeting ID from {url}")
        meeting_id = match.group(1)

        pwd_match = re.search(r"[?&]pwd=([^&]+)", url)
        password = pwd_match.group(1) if pwd_match else ""

        return meeting_id, password
```

**Step 3: Update `bot-server/app/main.py` with REST endpoints**

```python
from fastapi import FastAPI, HTTPException
from pydantic_settings import BaseSettings

from .models import JoinRequest, JoinResponse, LeaveRequest, SessionStatus
from .session_manager import SessionManager


class Settings(BaseSettings):
    zoom_sdk_key: str = ""
    zoom_sdk_secret: str = ""
    bot_name: str = "Openola Notetaker"
    host: str = "0.0.0.0"
    port: int = 8080

    class Config:
        env_file = ".env"


settings = Settings()
app = FastAPI(title="Openola Bot Server")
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
```

**Step 4: Test endpoints manually**

Run: `cd bot-server && uvicorn app.main:app --port 8080 &`
Run: `curl -X POST http://localhost:8080/join -H 'Content-Type: application/json' -d '{"url":"https://zoom.us/j/98765432100?pwd=abc123"}'`
Expected: `{"session_id":"...","ws_url":"ws://..."}`

**Step 5: Commit**

```bash
git add bot-server/
git commit -m "feat: add session management and REST API endpoints"
```

---

## Task 3: Bot Server — WebSocket Audio Streaming

Adds the WebSocket endpoint that streams PCM audio to the Mac app. Initially sends synthetic silence (sine tone for testing), to be replaced with real Zoom SDK audio in Task 4.

**Files:**
- Create: `bot-server/app/audio_streamer.py`
- Modify: `bot-server/app/main.py`

**Step 1: Create `bot-server/app/audio_streamer.py`**

```python
import asyncio
import json
import math
import struct
from fastapi import WebSocket, WebSocketDisconnect


SAMPLE_RATE = 16000
CHANNELS = 1
BYTES_PER_SAMPLE = 2  # 16-bit
CHUNK_DURATION_MS = 20  # 20ms chunks
SAMPLES_PER_CHUNK = SAMPLE_RATE * CHUNK_DURATION_MS // 1000  # 320 samples


def generate_silence(num_samples: int) -> bytes:
    """Generate silent PCM frames (all zeros)."""
    return b"\x00\x00" * num_samples


def generate_test_tone(num_samples: int, freq: float = 440.0, sample_offset: int = 0) -> bytes:
    """Generate a sine wave test tone as 16-bit PCM."""
    samples = []
    for i in range(num_samples):
        t = (sample_offset + i) / SAMPLE_RATE
        value = int(0.3 * 32767 * math.sin(2 * math.pi * freq * t))
        samples.append(struct.pack("<h", value))
    return b"".join(samples)


async def stream_audio(websocket: WebSocket, session_id: str, test_mode: bool = True):
    """Stream PCM audio frames over WebSocket.

    In test mode, sends a 440Hz sine wave. In production, this will be
    replaced by audio from the Zoom SDK callback.
    """
    await websocket.send_text(json.dumps({"event": "joined", "session_id": session_id}))

    sample_offset = 0
    try:
        while True:
            if test_mode:
                chunk = generate_test_tone(SAMPLES_PER_CHUNK, sample_offset=sample_offset)
            else:
                chunk = generate_silence(SAMPLES_PER_CHUNK)

            await websocket.send_bytes(chunk)
            sample_offset += SAMPLES_PER_CHUNK
            await asyncio.sleep(CHUNK_DURATION_MS / 1000)

    except (WebSocketDisconnect, asyncio.CancelledError):
        pass
    finally:
        try:
            await websocket.send_text(json.dumps({"event": "end", "session_id": session_id}))
        except Exception:
            pass
```

**Step 2: Add WebSocket route to `bot-server/app/main.py`**

Add at the bottom of main.py, after the existing endpoints:

```python
from fastapi import WebSocket
from .audio_streamer import stream_audio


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
```

**Step 3: Test WebSocket stream**

Run: `cd bot-server && uvicorn app.main:app --port 8080 &`
Run: `python3 -c "
import asyncio, websockets, json
async def test():
    # First create a session
    import urllib.request
    req = urllib.request.Request('http://localhost:8080/join', data=json.dumps({'url':'https://zoom.us/j/123?pwd=abc'}).encode(), headers={'Content-Type':'application/json'}, method='POST')
    resp = json.loads(urllib.request.urlopen(req).read())
    print('Session:', resp)
    async with websockets.connect(resp['ws_url'].replace('0.0.0.0','localhost')) as ws:
        msg = await ws.recv()
        print('Event:', msg)
        data = await ws.recv()
        print(f'Audio chunk: {len(data)} bytes')
        await ws.close()
asyncio.run(test())
"`
Expected: Session created, event `{"event":"joined",...}`, then 640-byte audio chunks (320 samples * 2 bytes).

**Step 4: Commit**

```bash
git add bot-server/
git commit -m "feat: add WebSocket audio streaming with test tone"
```

---

## Task 4: Bot Server — Zoom Meeting SDK Integration

Integrates the actual Zoom Meeting SDK to join meetings and capture real audio. This replaces the test tone with real meeting audio.

**Files:**
- Create: `bot-server/app/zoom_bot.py`
- Modify: `bot-server/app/audio_streamer.py`
- Modify: `bot-server/app/main.py`
- Modify: `bot-server/Dockerfile`

**Step 1: Create `bot-server/app/zoom_bot.py`**

This is a placeholder/adapter that wraps the Zoom Meeting SDK. The actual SDK integration depends on Zoom's C++ Linux SDK and requires their proprietary library files.

```python
"""Zoom Meeting SDK wrapper.

The Zoom Meeting SDK is a C++ library. This module provides a Python adapter
using ctypes (or a pre-built Python binding) to:
1. Authenticate with SDK key/secret
2. Join a meeting by ID + password
3. Receive raw audio via onMixedAudioRawDataReceived callback
4. Push audio frames into an asyncio.Queue for WebSocket streaming

IMPORTANT: To run this in production, you must:
1. Register a Meeting SDK app at https://marketplace.zoom.us/
2. Download the Linux Meeting SDK from Zoom's developer portal
3. Place SDK libraries in bot-server/zoom-sdk/
4. Set ZOOM_SDK_KEY and ZOOM_SDK_SECRET in .env

This file provides the interface. A full SDK binding is beyond the scope
of this initial implementation — see docs for setup instructions.
"""

import asyncio
import logging
from dataclasses import dataclass

logger = logging.getLogger(__name__)

SAMPLE_RATE = 16000
CHUNK_SAMPLES = 320  # 20ms at 16kHz


@dataclass
class ZoomBotConfig:
    sdk_key: str
    sdk_secret: str
    meeting_id: str
    password: str
    bot_name: str


class ZoomBot:
    """Manages a single Zoom meeting bot session."""

    def __init__(self, config: ZoomBotConfig):
        self.config = config
        self.audio_queue: asyncio.Queue[bytes] = asyncio.Queue(maxsize=500)
        self._running = False
        self._task: asyncio.Task | None = None

    async def join(self) -> None:
        """Join the Zoom meeting. Starts the SDK in a background thread."""
        logger.info(
            "Joining meeting %s as '%s'",
            self.config.meeting_id,
            self.config.bot_name,
        )
        self._running = True
        # TODO: Initialize Zoom SDK, authenticate, join meeting
        # The SDK's onMixedAudioRawDataReceived callback should call
        # self._on_audio_data(pcm_bytes) to push frames into the queue.
        #
        # For now, this is a no-op. See README for SDK setup instructions.
        logger.warning("Zoom SDK not yet linked — no real audio will be captured")

    async def leave(self) -> None:
        """Leave the meeting and clean up SDK resources."""
        self._running = False
        logger.info("Leaving meeting %s", self.config.meeting_id)
        # TODO: Call SDK leave meeting, clean up

    def _on_audio_data(self, pcm_bytes: bytes) -> None:
        """Called from the Zoom SDK audio callback (on a background thread).

        Pushes raw PCM frames (16kHz, mono, 16-bit LE) into the async queue.
        """
        try:
            self.audio_queue.put_nowait(pcm_bytes)
        except asyncio.QueueFull:
            pass  # Drop oldest frames if consumer is slow

    @property
    def is_running(self) -> bool:
        return self._running
```

**Step 2: Update `bot-server/app/audio_streamer.py` to support real audio from ZoomBot**

Add a second streaming mode that reads from the ZoomBot's audio queue:

```python
async def stream_from_bot(websocket: WebSocket, session_id: str, audio_queue: asyncio.Queue):
    """Stream real audio from Zoom SDK via the bot's audio queue."""
    await websocket.send_text(json.dumps({"event": "joined", "session_id": session_id}))

    try:
        while True:
            chunk = await asyncio.wait_for(audio_queue.get(), timeout=5.0)
            await websocket.send_bytes(chunk)
    except asyncio.TimeoutError:
        await websocket.send_text(json.dumps({"event": "timeout", "session_id": session_id}))
    except (WebSocketDisconnect, asyncio.CancelledError):
        pass
    finally:
        try:
            await websocket.send_text(json.dumps({"event": "end", "session_id": session_id}))
        except Exception:
            pass
```

**Step 3: Update `bot-server/app/main.py` — wire ZoomBot into join/leave/ws**

Update the `/join` endpoint to create a `ZoomBot` and store it on the session. Update the WebSocket handler to stream from the bot's queue when available, falling back to test tone mode.

**Step 4: Update `bot-server/Dockerfile` — add SDK volume mount placeholder**

```dockerfile
# Zoom SDK libraries should be mounted at /app/zoom-sdk/
# See README for download instructions
```

**Step 5: Commit**

```bash
git add bot-server/
git commit -m "feat: add Zoom SDK adapter with audio queue interface"
```

---

## Task 5: Mac App — ZoomBotAudioSource (WebSocket Client)

The core new Swift file: a WebSocket client that receives PCM audio from the bot server and produces `AsyncStream<AVAudioPCMBuffer>`.

**Files:**
- Create: `OpenOats/Sources/OpenOats/Audio/ZoomBotAudioSource.swift`

**Step 1: Create `ZoomBotAudioSource.swift`**

```swift
import AVFoundation
import Foundation
import os

private let botLog = Logger(subsystem: "com.openola", category: "ZoomBot")

/// Receives PCM audio from the bot server over WebSocket and produces
/// an AsyncStream<AVAudioPCMBuffer> compatible with TranscriptionEngine.
final class ZoomBotAudioSource: @unchecked Sendable {
    private let serverURL: URL
    private let _audioLevel = AudioLevel()
    private var webSocketTask: URLSessionWebSocketTask?
    private let _continuation = OSAllocatedUnfairLock<AsyncStream<AVAudioPCMBuffer>.Continuation?>(
        uncheckedState: nil
    )
    private let _state = OSAllocatedUnfairLock<ConnectionState>(uncheckedState: .disconnected)

    /// 16kHz mono 16-bit — matches what the bot server sends and what
    /// StreamingTranscriber expects.
    private let pcmFormat: AVAudioFormat

    var audioLevel: Float { _audioLevel.value }

    enum ConnectionState: Sendable {
        case disconnected
        case connecting
        case connected
        case error(String)
    }

    var state: ConnectionState { _state.withLock { $0 } }

    init(serverURL: URL) {
        self.serverURL = serverURL
        self.pcmFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16000,
            channels: 1,
            interleaved: true
        )!
    }

    struct JoinRequest: Encodable {
        let url: String
        let bot_name: String?
    }

    struct JoinResponse: Decodable {
        let session_id: String
        let ws_url: String
    }

    /// Join a meeting via the bot server and return a PCM audio stream.
    func join(meetingURL: String, botName: String?) async throws -> AsyncStream<AVAudioPCMBuffer> {
        await disconnect()

        _state.withLock { $0 = .connecting }

        // 1. Call POST /join on the bot server
        let joinURL = serverURL.appendingPathComponent("join")
        var request = URLRequest(url: joinURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            JoinRequest(url: meetingURL, bot_name: botName)
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200
        else {
            let body = String(data: data, encoding: .utf8) ?? "Unknown error"
            _state.withLock { $0 = .error(body) }
            throw BotError.joinFailed(body)
        }

        let joinResponse = try JSONDecoder().decode(JoinResponse.self, from: data)
        botLog.info("Joined session \(joinResponse.session_id)")

        // 2. Connect WebSocket
        guard let wsURL = URL(string: joinResponse.ws_url) else {
            throw BotError.invalidWebSocketURL(joinResponse.ws_url)
        }

        let stream = AsyncStream<AVAudioPCMBuffer> { continuation in
            self._continuation.withLock { $0 = continuation }
        }

        let session = URLSession(configuration: .default)
        let wsTask = session.webSocketTask(with: wsURL)
        self.webSocketTask = wsTask
        wsTask.resume()

        _state.withLock { $0 = .connected }

        // 3. Start receiving messages
        Task { [weak self] in
            await self?.receiveLoop()
        }

        return stream
    }

    private func receiveLoop() async {
        guard let wsTask = webSocketTask else { return }

        while true {
            do {
                let message = try await wsTask.receive()
                switch message {
                case .data(let data):
                    handleAudioData(data)
                case .string(let text):
                    handleEvent(text)
                @unknown default:
                    break
                }
            } catch {
                botLog.error("WebSocket error: \(error.localizedDescription)")
                _state.withLock { $0 = .error(error.localizedDescription) }
                _continuation.withLock { $0?.finish(); $0 = nil }
                break
            }
        }
    }

    private func handleAudioData(_ data: Data) {
        let frameCount = AVAudioFrameCount(data.count / 2) // 16-bit = 2 bytes per sample
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: frameCount)
        else { return }

        buffer.frameLength = frameCount

        data.withUnsafeBytes { rawBuffer in
            guard let src = rawBuffer.baseAddress,
                  let dst = buffer.int16ChannelData?[0]
            else { return }
            memcpy(dst, src, data.count)
        }

        // Update audio level
        let rms = Self.rms(from: buffer)
        _audioLevel.value = min(rms * 25, 1.0)

        _ = _continuation.withLock { $0?.yield(buffer) }
    }

    private func handleEvent(_ text: String) {
        botLog.info("Bot event: \(text)")
        guard let data = text.data(using: .utf8),
              let event = try? JSONDecoder().decode(BotEvent.self, from: data)
        else { return }

        switch event.event {
        case "end", "kicked":
            _state.withLock { $0 = .disconnected }
            _continuation.withLock { $0?.finish(); $0 = nil }
        case "waiting":
            _state.withLock { $0 = .connecting }
        default:
            break
        }
    }

    func disconnect() async {
        _continuation.withLock { $0?.finish(); $0 = nil }
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
        _audioLevel.value = 0
        _state.withLock { $0 = .disconnected }
    }

    private static func rms(from buffer: AVAudioPCMBuffer) -> Float {
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0, let channelData = buffer.int16ChannelData else { return 0 }
        let scale: Float = 1 / Float(Int16.max)
        var sum: Float = 0
        for i in 0..<frameLength {
            let sample = Float(channelData[0][i]) * scale
            sum += sample * sample
        }
        return sqrt(sum / Float(frameLength))
    }

    struct BotEvent: Decodable {
        let event: String
    }

    enum BotError: LocalizedError {
        case joinFailed(String)
        case invalidWebSocketURL(String)

        var errorDescription: String? {
            switch self {
            case .joinFailed(let detail):
                return "Failed to join meeting: \(detail)"
            case .invalidWebSocketURL(let url):
                return "Invalid WebSocket URL from bot server: \(url)"
            }
        }
    }
}
```

**Step 2: Verify the file compiles**

Run: `cd /Users/ash/Desktop/Openoats/OpenOats && swift build -c debug 2>&1 | tail -5`
Expected: Build succeeds (the file references `AudioLevel` from `MicCapture.swift` which is in the same target).

**Step 3: Commit**

```bash
git add OpenOats/Sources/OpenOats/Audio/ZoomBotAudioSource.swift
git commit -m "feat: add ZoomBotAudioSource WebSocket client"
```

---

## Task 6: Mac App — Bot Settings in AppSettings

Add settings for bot server URL, default bot name, and audio source mode.

**Files:**
- Modify: `OpenOats/Sources/OpenOats/Settings/AppSettings.swift:110-418` (add new properties)

**Step 1: Add `AudioSourceMode` enum**

Add after the `EmbeddingProvider` enum (after line 108 in `AppSettings.swift`):

```swift
enum AudioSourceMode: String, CaseIterable, Identifiable {
    case systemAudio
    case zoomBot

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .systemAudio: "Local Capture"
        case .zoomBot: "Zoom Bot"
        }
    }
}
```

**Step 2: Add bot settings to `AppSettings` class**

Add after `_enableTranscriptRefinement` / `enableTranscriptRefinement` (around line 350):

```swift
    @ObservationIgnored nonisolated(unsafe) private var _audioSourceMode: AudioSourceMode
    var audioSourceMode: AudioSourceMode {
        get { access(keyPath: \.audioSourceMode); return _audioSourceMode }
        set {
            withMutation(keyPath: \.audioSourceMode) {
                _audioSourceMode = newValue
                UserDefaults.standard.set(newValue.rawValue, forKey: "audioSourceMode")
            }
        }
    }

    @ObservationIgnored nonisolated(unsafe) private var _botServerURL: String
    var botServerURL: String {
        get { access(keyPath: \.botServerURL); return _botServerURL }
        set {
            withMutation(keyPath: \.botServerURL) {
                _botServerURL = newValue
                UserDefaults.standard.set(newValue, forKey: "botServerURL")
            }
        }
    }

    @ObservationIgnored nonisolated(unsafe) private var _botDisplayName: String
    var botDisplayName: String {
        get { access(keyPath: \.botDisplayName); return _botDisplayName }
        set {
            withMutation(keyPath: \.botDisplayName) {
                _botDisplayName = newValue
                UserDefaults.standard.set(newValue, forKey: "botDisplayName")
            }
        }
    }
```

**Step 3: Initialize the new properties in `init()`**

Add to the `init()` method (around line 395, before the `// Ensure notes folder exists` comment):

```swift
        self._audioSourceMode = AudioSourceMode(
            rawValue: defaults.string(forKey: "audioSourceMode") ?? ""
        ) ?? .systemAudio
        self._botServerURL = defaults.string(forKey: "botServerURL") ?? "http://localhost:8080"
        self._botDisplayName = defaults.string(forKey: "botDisplayName") ?? "Openola Notetaker"
```

**Step 4: Verify build**

Run: `cd /Users/ash/Desktop/Openoats/OpenOats && swift build -c debug 2>&1 | tail -5`
Expected: Build succeeds.

**Step 5: Commit**

```bash
git add OpenOats/Sources/OpenOats/Settings/AppSettings.swift
git commit -m "feat: add bot server settings and AudioSourceMode to AppSettings"
```

---

## Task 7: Mac App — TranscriptionEngine Audio Source Mode

Modify `TranscriptionEngine` to support an alternative "Them" audio source via `ZoomBotAudioSource`.

**Files:**
- Modify: `OpenOats/Sources/OpenOats/Transcription/TranscriptionEngine.swift:63,111-313,408-455`

**Step 1: Add ZoomBotAudioSource as a property**

After `private let settings: AppSettings` (line 66), add:

```swift
    private var botAudioSource: ZoomBotAudioSource?
```

**Step 2: Modify `start()` to branch on audio source mode**

In the `start()` method, replace the system audio capture section (lines 257-307) with a branch:

```swift
        // 3. Start "Them" audio source — either system audio or bot
        let themStream: AsyncStream<AVAudioPCMBuffer>?
        switch settings.audioSourceMode {
        case .systemAudio:
            diagLog("[ENGINE-4] starting system audio capture...")
            do {
                let sysStreams = try await systemCapture.bufferStream()
                themStream = sysStreams.systemAudio
                diagLog("[ENGINE-5] system audio capture started OK")
            } catch {
                let msg = "Failed to start system audio: \(error.localizedDescription)"
                diagLog("[ENGINE-5-FAIL] \(msg)")
                lastError = msg
                themStream = nil
            }
        case .zoomBot:
            diagLog("[ENGINE-4] starting bot audio source...")
            guard let serverURL = URL(string: settings.botServerURL) else {
                lastError = "Invalid bot server URL: \(settings.botServerURL)"
                themStream = nil
                break
            }
            let bot = ZoomBotAudioSource(serverURL: serverURL)
            self.botAudioSource = bot
            // Bot join is deferred — user must paste a meeting URL and click Join
            // The bot stream will be connected later via connectBot()
            themStream = nil
            diagLog("[ENGINE-5] bot audio source ready (waiting for meeting URL)")
        }
```

**Step 3: Add `connectBot()` method**

Add a new method after `restartMic()`:

```swift
    /// Connect the bot to a Zoom meeting and start transcribing bot audio as "Them".
    func connectBot(meetingURL: String) async {
        guard isRunning, settings.audioSourceMode == .zoomBot else { return }
        guard let botAudioSource else {
            lastError = "Bot audio source not initialized"
            return
        }
        guard let vadManager else { return }

        // Cancel any existing bot transcription
        sysTask?.cancel()
        sysTask = nil

        do {
            var botStream = try await botAudioSource.join(
                meetingURL: meetingURL,
                botName: settings.botDisplayName
            )

            if let recorder = audioRecorder {
                botStream = Self.tappedStream(botStream) { buffer in
                    recorder.writeSysBuffer(buffer)
                }
            }

            let store = transcriptStore
            let sysTranscriber = makeTranscriber(
                locale: settings.locale,
                speaker: .them,
                vadManager: vadManager,
                onPartial: { text in
                    Task { @MainActor in store.volatileThemText = text }
                },
                onFinal: { text in
                    Task { @MainActor in
                        store.volatileThemText = ""
                        store.append(Utterance(text: text, speaker: .them))
                    }
                }
            )
            sysTask = Task.detached {
                await sysTranscriber.run(stream: botStream)
            }

            diagLog("[ENGINE-BOT] bot connected and transcribing")
        } catch {
            let msg = "Bot connection failed: \(error.localizedDescription)"
            diagLog("[ENGINE-BOT-FAIL] \(msg)")
            lastError = msg
        }
    }

    /// Disconnect the bot from the meeting.
    func disconnectBot() async {
        sysTask?.cancel()
        sysTask = nil
        await botAudioSource?.disconnect()
        botAudioSource = nil
    }
```

**Step 4: Update `finalize()` and `stop()` to clean up bot**

In `finalize()`, after `systemCapture.finishStream()` (line 418), add:

```swift
        // Also finish bot stream if active
        if settings.audioSourceMode == .zoomBot {
            await botAudioSource?.disconnect()
        }
```

In `stop()`, after `Task { await systemCapture.stop() }` (line 449), add:

```swift
        if settings.audioSourceMode == .zoomBot {
            Task { await botAudioSource?.disconnect() }
        }
        botAudioSource = nil
```

**Step 5: Verify build**

Run: `cd /Users/ash/Desktop/Openoats/OpenOats && swift build -c debug 2>&1 | tail -5`
Expected: Build succeeds.

**Step 6: Commit**

```bash
git add OpenOats/Sources/OpenOats/Transcription/TranscriptionEngine.swift
git commit -m "feat: add audio source mode branching in TranscriptionEngine"
```

---

## Task 8: Mac App — BotJoinView UI

Add a SwiftUI view for entering a Zoom meeting link and controlling the bot.

**Files:**
- Create: `OpenOats/Sources/OpenOats/Views/BotJoinView.swift`

**Step 1: Create `BotJoinView.swift`**

```swift
import SwiftUI

struct BotJoinView: View {
    let isEngineRunning: Bool
    let onJoin: (String) -> Void
    let onLeave: () -> Void

    @State private var meetingURL = ""
    @State private var isConnected = false
    @State private var connectionStatus = ""

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TextField("Zoom meeting link", text: $meetingURL)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .disabled(isConnected)

                if isConnected {
                    Button("Leave") {
                        isConnected = false
                        meetingURL = ""
                        connectionStatus = ""
                        onLeave()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(.red)
                } else {
                    Button("Join") {
                        guard !meetingURL.isEmpty else { return }
                        isConnected = true
                        connectionStatus = "Connecting..."
                        onJoin(meetingURL)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(meetingURL.isEmpty || !isEngineRunning)
                }
            }

            if !connectionStatus.isEmpty {
                HStack(spacing: 4) {
                    Circle()
                        .fill(isConnected ? Color.green : Color.orange)
                        .frame(width: 6, height: 6)
                    Text(connectionStatus)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}
```

**Step 2: Verify build**

Run: `cd /Users/ash/Desktop/Openoats/OpenOats && swift build -c debug 2>&1 | tail -5`
Expected: Build succeeds.

**Step 3: Commit**

```bash
git add OpenOats/Sources/OpenOats/Views/BotJoinView.swift
git commit -m "feat: add BotJoinView for Zoom meeting link input"
```

---

## Task 9: Mac App — Wire Bot Mode into ContentView & ControlBar

Connect the audio source mode toggle and BotJoinView into the main UI.

**Files:**
- Modify: `OpenOats/Sources/OpenOats/Views/ContentView.swift:10-31,62-218,310-337`
- Modify: `OpenOats/Sources/OpenOats/Views/ControlBar.swift:3-13,58-109`

**Step 1: Add `audioSourceMode` to `ViewState` in ContentView**

In the `ViewState` struct (around line 11), add:

```swift
        var audioSourceMode: AudioSourceMode = .systemAudio
```

**Step 2: Add mode picker in ContentView's `rootContent`**

In the `rootContent` computed property, add after the header `HStack` and its `Divider()` (around line 107):

```swift
            // Audio source mode selector
            HStack(spacing: 12) {
                Picker("", selection: Binding(
                    get: { viewState.audioSourceMode },
                    set: { settings.audioSourceMode = $0 }
                )) {
                    ForEach(AudioSourceMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 240)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)

            // Bot join controls (only shown in bot mode)
            if viewState.audioSourceMode == .zoomBot {
                BotJoinView(
                    isEngineRunning: viewState.isRunning,
                    onJoin: { url in
                        Task {
                            await transcriptionEngine?.connectBot(meetingURL: url)
                        }
                    },
                    onLeave: {
                        Task {
                            await transcriptionEngine?.disconnectBot()
                        }
                    }
                )

                Divider()
            }
```

**Step 3: Update `refreshViewState()` to include audioSourceMode**

In `refreshViewState()`, add:

```swift
        nextViewState.audioSourceMode = settings.audioSourceMode
```

**Step 4: Verify build**

Run: `cd /Users/ash/Desktop/Openoats/OpenOats && swift build -c debug 2>&1 | tail -5`
Expected: Build succeeds.

**Step 5: Commit**

```bash
git add OpenOats/Sources/OpenOats/Views/ContentView.swift OpenOats/Sources/OpenOats/Views/ControlBar.swift
git commit -m "feat: wire audio source mode toggle and BotJoinView into UI"
```

---

## Task 10: Mac App — Bot Settings in SettingsView

Add bot server configuration to the Settings panel.

**Files:**
- Modify: `OpenOats/Sources/OpenOats/Views/SettingsView.swift`

**Step 1: Add "Zoom Bot" section to SettingsView**

Find the settings form and add a new section:

```swift
            Section("Zoom Bot") {
                TextField("Bot Server URL", text: $settings.botServerURL)
                    .textFieldStyle(.roundedBorder)

                TextField("Bot Display Name", text: $settings.botDisplayName)
                    .textFieldStyle(.roundedBorder)

                Text("The bot server must be running for Zoom Bot mode to work. See docs for setup instructions.")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
```

**Step 2: Verify build**

Run: `cd /Users/ash/Desktop/Openoats/OpenOats && swift build -c debug 2>&1 | tail -5`
Expected: Build succeeds.

**Step 3: Commit**

```bash
git add OpenOats/Sources/OpenOats/Views/SettingsView.swift
git commit -m "feat: add bot server settings to SettingsView"
```

---

## Task 11: Bot Server — README & Setup Docs

Document how to set up and run the bot server.

**Files:**
- Create: `bot-server/README.md`

**Step 1: Write README**

Cover:
- Prerequisites (Python 3.11+, Docker, Zoom Marketplace account)
- How to register a Zoom Meeting SDK app
- How to configure `.env`
- How to run locally (`docker-compose up`)
- How to deploy to a VPS
- WebSocket protocol reference
- Troubleshooting

**Step 2: Commit**

```bash
git add bot-server/README.md
git commit -m "docs: add bot server setup and deployment guide"
```

---

## Task 12: Integration Testing — End-to-End

Verify the full flow works: bot server → WebSocket → Mac app → transcription.

**Step 1: Start bot server in test mode**

```bash
cd bot-server && uvicorn app.main:app --port 8080
```

**Step 2: Build and launch Mac app**

```bash
cd /Users/ash/Desktop/Openoats/OpenOats && swift build -c debug
# Launch the built binary
```

**Step 3: Manual test flow**

1. Open app → Settings → set Bot Server URL to `http://localhost:8080`
2. Switch to "Zoom Bot" mode in the main window
3. Click "Start" to begin the transcription engine
4. Paste a test Zoom URL and click "Join"
5. Verify: WebSocket connects, audio level indicator reacts to test tone
6. Verify: transcription engine processes the audio (test tone won't produce real words, but the pipeline should run without errors)
7. Click "Leave" → verify clean disconnect

**Step 4: Verify error handling**

1. Try joining with invalid URL → should show error
2. Stop the bot server → try joining → should show "server unreachable"
3. Switch back to "Local Capture" → verify system audio still works normally

**Step 5: Final commit**

```bash
git add -A
git commit -m "feat: complete Zoom bot integration — server + Mac app"
```
