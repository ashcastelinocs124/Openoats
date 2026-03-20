# Memory

## Current State
- **Branch:** `zoom-bot-integration`
- **Status:** All features implemented and installed to `/Applications/Openola.app`
- **Bot server:** In `bot-server/`, functional with test-tone mode (Zoom SDK not yet linked)

## Features Built This Session
1. **Zoom Bot Integration** — server-side bot + Mac app WebSocket client
2. **OpenAI LLM Provider** — third provider option alongside OpenRouter and Ollama
3. **Granola Notes Import** — "Import Notes..." button in Settings KB section
4. **Project Folders** — organize meetings by project, scoped KB + output directories
5. **Settings gear button** — `SettingsLink` in main window header

## Architecture
- Zoom bot server is a separate Python/FastAPI service in `bot-server/`
- Streams 16kHz mono 16-bit LE PCM over WebSocket in 20ms chunks
- `ZoomBotAudioSource` produces `AsyncStream<AVAudioPCMBuffer>` — same interface as `SystemAudioCapture`
- `OpenRouterClient` is a generic OpenAI-compatible client used for all providers
- Project folders are subfolders inside `notesFolderPath`, scoped via `effectiveKBFolderURL` and `effectiveOutputDirectory`

## Known Issues
- Zoom SDK not linked — bot server only sends test tone, doesn't actually join Zoom meetings
- Generate Notes with OpenAI — user reported it doesn't summarize (needs debugging, may be API key or model config issue)
- SettingsLink button keeps getting lost during merges — always verify it's present after merge operations

## Gotchas
- AppSettings MUST use `@ObservationIgnored nonisolated(unsafe)` pattern
- `open /path/to/binary` launches `/Applications/` copy, not the debug build
- Worktree merges can create duplicate properties in AppSettings — always check for redeclarations after merging
