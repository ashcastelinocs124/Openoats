# Zoom Bot Integration Design

**Date:** 2026-03-19
**Status:** Approved

## Goal

Add a server-side Zoom bot that joins meetings as a participant, captures audio, and streams it in real-time to the Openola Mac app — enabling live transcription and suggestions without relying on OS-level system audio capture.

## Architecture

```
┌─────────────────────────────────────────────────────────┐
│                    User's Mac                           │
│                                                         │
│  ┌───────────────────────────────────────────────────┐  │
│  │              Openola Mac App                     │  │
│  │                                                   │  │
│  │  ┌─────────────┐    ┌──────────────────────────┐  │  │
│  │  │ MicCapture  │    │  ZoomBotAudioSource      │  │  │
│  │  │ (existing)  │    │  (new - WebSocket client) │  │  │
│  │  └──────┬──────┘    └────────────┬─────────────┘  │  │
│  │         │                        │                 │  │
│  │         ▼                        ▼                 │  │
│  │  ┌──────────────────────────────────────────────┐  │  │
│  │  │         TranscriptionEngine (existing)       │  │  │
│  │  │  "You" ← mic    "Them" ← bot audio stream   │  │  │
│  │  └──────────────────────┬───────────────────────┘  │  │
│  │                         ▼                          │  │
│  │  ┌──────────────────────────────────────────────┐  │  │
│  │  │   SuggestionEngine / NotesEngine (existing)  │  │  │
│  │  └──────────────────────────────────────────────┘  │  │
│  └───────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────┘
                          ▲
                          │ WebSocket (PCM audio frames)
                          │
┌─────────────────────────┼───────────────────────────────┐
│                   Bot Server                            │
│                                                         │
│  ┌─────────────┐   ┌──────────────┐   ┌─────────────┐  │
│  │  REST API   │──▶│  Zoom SDK    │──▶│  WebSocket   │  │
│  │  /join      │   │  Bot Runner  │   │  Streamer    │  │
│  │  /leave     │   │  (C++)       │   │              │  │
│  └─────────────┘   └──────────────┘   └─────────────┘  │
└─────────────────────────────────────────────────────────┘
```

## Components

### 1. Bot Server

- **Language:** Python (FastAPI) wrapping the Zoom Meeting SDK (C++ headless Linux SDK)
- **REST API:**
  - `POST /join` — accepts `{ url, bot_name }`, returns `{ session_id, ws_url }`
  - `POST /leave` — accepts `{ session_id }`, gracefully removes bot
  - `GET /status/{session_id}` — returns connection state
- **Zoom SDK Bot:** Parses meeting ID + password from URL, joins via SDK, receives mixed audio via `onMixedAudioRawDataReceived`
- **WebSocket Streamer:** Streams raw PCM frames (16kHz, mono, 16-bit LE) to connected Mac app client
- **Deployment:** Docker container, ~256MB RAM per active meeting

### 2. Mac App — ZoomBotAudioSource

- New `Audio/ZoomBotAudioSource.swift`
- WebSocket client using `URLSessionWebSocketTask`
- Receives binary PCM frames, wraps as `AVAudioPCMBuffer`
- Produces `AsyncStream<AVAudioPCMBuffer>` — same interface as `SystemAudioCapture`

### 3. Mac App — UI Changes

- `Views/BotJoinView.swift` — Meeting link text field, bot name, Join/Leave buttons, connection status
- `Views/ControlBar.swift` (modified) — Toggle between "Local Capture" and "Zoom Bot" modes
- `Settings/BotSettings.swift` — Bot server URL, default bot name, auto-reconnect

### 4. Mac App — TranscriptionEngine Changes

- New `AudioSourceMode` enum: `.systemAudio` | `.zoomBot`
- When `.zoomBot`, the "Them" stream comes from `ZoomBotAudioSource` instead of `SystemAudioCapture`
- "You" (mic) stream unchanged in both modes

## WebSocket Protocol

```
Mac App ──POST /join──▶ Bot Server
        ◀── 200 { session_id, ws_url }

Mac App ──WS connect──▶ ws_url
        ◀── binary: PCM frames (16kHz, mono, 16-bit LE)
        ◀── text: {"event":"joined"}
        ◀── text: {"event":"waiting"} (in waiting room)
        ◀── text: {"event":"end"} (meeting ended)
        ◀── text: {"event":"kicked"}

Heartbeat: ping/pong every 10s
```

## Zoom SDK Requirements

- Zoom Marketplace account + registered "Meeting SDK" app
- SDK Key + SDK Secret (JWT auth)
- Bot appears as named participant (e.g. "Openola Notetaker")
- Free tier available for development

## Error Handling

| Scenario | Behavior |
|---|---|
| Invalid meeting link | Server returns 400, app shows error |
| Meeting hasn't started | Bot enters waiting room, sends `{"event":"waiting"}` |
| Bot kicked | Server sends `{"event":"kicked"}`, app alerts user |
| WebSocket disconnect | Auto-reconnect with exponential backoff (3 attempts) |
| Meeting ends naturally | Server sends `{"event":"end"}`, app stops session |
| Server unreachable | App shows error, user can fall back to local capture |

## Privacy Considerations

- Audio transits the server but is NOT stored (stream-only, no disk writes)
- Server logs session metadata (join time, meeting ID) but no audio content
- Users self-configure their own Zoom SDK credentials
- Bot is visible as a participant (privacy positive — participants know)
- Future: end-to-end encryption on WebSocket stream

## What Stays Untouched

- `SuggestionEngine`, `KnowledgeBase`, `NotesEngine`, `TranscriptStore`, `SessionStore` — these consume transcribed text, not raw audio
- `MicCapture` — still used for "You" in both modes
- All existing local-capture functionality — Zoom bot is an additional mode, not a replacement

## Comparison

| | Local Capture (existing) | Zoom Bot (new) |
|---|---|---|
| "Them" source | macOS system audio tap | WebSocket from bot server |
| "You" source | Mac microphone | Mac microphone (same) |
| Must be in call | Yes | No |
| Visible to others | No | Yes (bot participant) |
| Platform support | Any app | Zoom only (expandable) |
| Requires server | No | Yes |
