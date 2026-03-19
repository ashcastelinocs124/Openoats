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
                chunk = b"\x00\x00" * SAMPLES_PER_CHUNK  # silence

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
