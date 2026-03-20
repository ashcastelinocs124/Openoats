# Learnings

Project-specific concepts, technical gotchas, and bug fixes worth remembering.

### 2026-03-19 — Openola / Zoom Bot Integration

- **Gotcha**: Swift 6.2 strict concurrency — `AVAudioPCMBuffer` doesn't conform to `Sendable`. Use `@preconcurrency import AVFoundation` and `nonisolated(unsafe) let b = buffer` before yielding into `AsyncStream` continuations. Same pattern used in `SystemAudioCapture.swift` and `TranscriptionEngine.swift`.
- **Pattern**: Openola `AppSettings` uses `@ObservationIgnored nonisolated(unsafe)` backing storage with manual `access(keyPath:)` / `withMutation(keyPath:)` observation tracking. All new settings properties MUST follow this exact pattern — standard `@Observable` properties crash on macOS 26 / Swift 6.2 due to `SerialExecutor.isMainExecutor` checks during SwiftUI body evaluation.
- **Pattern**: Audio sources in Openola produce `AsyncStream<AVAudioPCMBuffer>`. To add a new audio source, implement the same interface and plug it into `TranscriptionEngine` — the transcription/suggestion pipeline doesn't care where audio comes from.
- **Config**: `open /path/to/binary` on macOS launches the installed `/Applications/` version if one exists with the same bundle ID. Use the full binary path directly (e.g. `.build/arm64-apple-macosx/debug/OpenOats &`) to run debug builds.
- **Command**: Build and install Openola to /Applications: `SKIP_SIGN=1 ./scripts/build_swift_app.sh` — requires removing old app first if permissions block: `rm -rf /Applications/Openola.app`
- **Decision**: Zoom bot integration uses a two-component architecture: Python/FastAPI bot server (joins Zoom, streams PCM over WebSocket) + Swift `ZoomBotAudioSource` (WebSocket client producing `AsyncStream<AVAudioPCMBuffer>`). Server streams 16kHz mono 16-bit LE PCM in 20ms/640-byte chunks. This keeps the Mac app's local-first architecture intact while adding remote meeting support.
- **Warning**: The Zoom Meeting SDK is proprietary C++ — cannot be built without downloading from marketplace.zoom.us and registering a Meeting SDK app. The `zoom_bot.py` adapter defines the interface but requires SDK libraries to actually join meetings.

### 2026-03-20 — Openola / Granola Import & OpenAI Provider

- **Pattern**: To add a new LLM provider to Openola, you must update 6 files: `AppSettings.swift` (enum + properties + init), `NotesEngine.swift`, `SuggestionEngine.swift` (4 switch statements), `TranscriptRefinementEngine.swift`, `ContentView.swift` (activeModelRaw), and `SettingsView.swift` (UI fields). Every `switch settings.llmProvider` must be exhaustive.
- **Pattern**: `OpenRouterClient` is a generic OpenAI-compatible streaming client — it works with any provider that implements the `/v1/chat/completions` endpoint (OpenRouter, Ollama, OpenAI, etc.). Just pass a different `baseURL` and `apiKey`.
- **Gotcha**: `NSApp.sendAction(Selector(("showSettingsWindow:")))` does not work reliably on macOS 15+/26 to open Settings. Use SwiftUI's `SettingsLink` view instead — it's the native way to open the Settings scene.
- **Decision**: Granola notes import uses a simple file-copy approach: `NSOpenPanel` to pick exported `.md`/`.txt` files → copy into KB folder → auto-re-index. No direct database reading or API integration with Granola — keeps it simple and works with exports from any app.
- **Config**: Granola stores its data at `~/Library/Application Support/Granola/` in IndexedDB/LevelDB format (Electron app with Supabase backend). Notes are not stored as plain files — they must be exported as Markdown first.
