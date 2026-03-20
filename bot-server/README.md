# OpenOats Bot Server

A lightweight server that joins Zoom meetings as a bot participant and streams meeting audio to the OpenOats Mac app over WebSocket. The Mac app transcribes the audio locally — no audio ever leaves the user's machine via this server.

## Prerequisites

- Python 3.11+
- Docker and Docker Compose (optional, for containerized deployment)
- A [Zoom Marketplace](https://marketplace.zoom.us/) account with a Meeting SDK app

## Zoom SDK Setup

1. Go to [marketplace.zoom.us](https://marketplace.zoom.us/) and sign in
2. Click **Develop** > **Build App**
3. Choose **Meeting SDK** as the app type
4. Fill in the required app information (name, description, etc.)
5. On the **App Credentials** page, copy the **SDK Key** (Client ID) and **SDK Secret** (Client Secret)
6. Under **Scopes**, make sure the app has permission to join meetings
7. Activate the app

You will need the SDK Key and SDK Secret for the next step.

## Configuration

Copy the example environment file and fill in your credentials:

```bash
cp .env.example .env
```

Then edit `.env`:

```
ZOOM_SDK_KEY=your_zoom_sdk_key
ZOOM_SDK_SECRET=your_zoom_sdk_secret
BOT_NAME=OpenOats Notetaker
HOST=0.0.0.0
PORT=8080
```

| Variable | Description | Default |
|---|---|---|
| `ZOOM_SDK_KEY` | SDK Key from your Zoom Marketplace app | (required) |
| `ZOOM_SDK_SECRET` | SDK Secret from your Zoom Marketplace app | (required) |
| `BOT_NAME` | Display name the bot uses when joining a meeting | `OpenOats Notetaker` |
| `HOST` | Address the server binds to | `0.0.0.0` |
| `PORT` | Port the server listens on | `8080` |

## Running Locally

Install dependencies and start the server:

```bash
pip install -r requirements.txt
uvicorn app.main:app --host 0.0.0.0 --port 8080
```

Or use Docker Compose:

```bash
docker-compose up
```

The server will be available at `http://localhost:8080`.

## API Reference

### `GET /health`

Health check endpoint.

**Response:**

```json
{ "status": "ok" }
```

### `POST /join`

Tell the bot to join a Zoom meeting. Returns a session ID and a WebSocket URL for receiving audio.

**Request body:**

```json
{
  "url": "https://zoom.us/j/123456789?pwd=abc",
  "bot_name": "My Notetaker"
}
```

| Field | Type | Required | Description |
|---|---|---|---|
| `url` | string | yes | Full Zoom meeting invite link |
| `bot_name` | string | no | Override the default bot display name |

**Response (200):**

```json
{
  "session_id": "a1b2c3d4",
  "ws_url": "ws://localhost:8080/ws/a1b2c3d4"
}
```

### `POST /leave`

Tell the bot to leave a meeting and close the audio stream.

**Request body:**

```json
{
  "session_id": "a1b2c3d4"
}
```

**Response (200):**

```json
{ "status": "left" }
```

### `GET /status/{session_id}`

Check the state of an active session.

**Response (200):**

```json
{
  "session_id": "a1b2c3d4",
  "state": "connected"
}
```

Possible `state` values: `waiting`, `connected`, `disconnected`, `error`.

## WebSocket Protocol

After calling `POST /join`, connect to the `ws_url` from the response. The server sends two types of frames:

### Binary frames -- PCM audio

Raw PCM audio data with the following format:

| Property | Value |
|---|---|
| Sample rate | 16,000 Hz |
| Channels | 1 (mono) |
| Bit depth | 16-bit signed integer |
| Byte order | Little-endian |
| Chunk duration | ~20 ms (640 bytes per frame) |

The Mac app feeds these directly into the local transcription engine.

### Text frames -- JSON events

Status events sent as JSON:

```json
{ "event": "joined" }
```

| Event | Meaning |
|---|---|
| `joined` | Bot successfully joined the meeting |
| `waiting` | Bot is in the waiting room |
| `end` | The meeting ended |
| `kicked` | The bot was removed by the host |

On `end` or `kicked`, the server closes the WebSocket connection. The Mac app treats these as a signal to stop transcription.

## Deployment

The bot server is designed to run on any VPS or cloud instance that supports Docker.

```bash
docker-compose up -d
```

**Resource requirements:**

- ~256 MB RAM per active meeting session
- Minimal CPU (the server relays audio, it does not transcribe)
- Stable network connection to Zoom's servers

Make sure the server is reachable from the Mac app. If running remotely, point the OpenOats app's bot server URL (in Settings) to the public address of your server, e.g. `http://your-server:8080`.

## Current Limitations

- **Zoom SDK not yet linked** -- The server scaffolding is in place but the native Zoom Meeting SDK is not yet integrated. In the current state, audio streaming uses a test tone for development purposes.
- **Single meeting per server instance** -- The server handles one active meeting session at a time. Running multiple concurrent meetings requires multiple server instances.
- **No TLS built in** -- Put the server behind a reverse proxy (nginx, Caddy) for HTTPS and WSS in production.
- **No authentication** -- The API endpoints are unauthenticated. Add a shared secret or API key before exposing the server to the public internet.

## License

MIT -- see the root [LICENSE](../LICENSE) file.
