@preconcurrency import AVFoundation
import Foundation
import os

private let botLog = Logger(subsystem: "com.openoats", category: "ZoomBot")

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

        nonisolated(unsafe) let b = buffer
        _ = _continuation.withLock { $0?.yield(b) }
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
