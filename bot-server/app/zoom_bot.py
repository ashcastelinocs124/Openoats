"""Zoom Meeting SDK wrapper.

The Zoom Meeting SDK is a C++ library. This module provides a Python adapter
that defines the interface for:
1. Authenticating with SDK key/secret
2. Joining a meeting by ID + password
3. Receiving raw audio via onMixedAudioRawDataReceived callback
4. Pushing audio frames into an asyncio.Queue for WebSocket streaming

IMPORTANT: To run this in production, you must:
1. Register a Meeting SDK app at https://marketplace.zoom.us/
2. Download the Linux Meeting SDK from Zoom's developer portal
3. Place SDK libraries in bot-server/zoom-sdk/
4. Set ZOOM_SDK_KEY and ZOOM_SDK_SECRET in .env

This file provides the interface. A full SDK binding requires the
proprietary Zoom SDK libraries.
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
