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
