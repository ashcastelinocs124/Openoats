import AppKit
import SwiftUI
import os

private let detectorLog = Logger(subsystem: "com.openola", category: "MeetingDetector")

/// Polls for running meeting apps and shows a floating panel when one is detected.
@MainActor
final class MeetingDetector: NSObject, NSWindowDelegate {
    enum State {
        case idle
        case detected(String)
        case dismissed
        case recording
    }

    private(set) var state: State = .idle
    private var timer: Timer?
    private var isSessionRunning: () -> Bool = { false }
    private var onRecordRequested: () -> Void = {}
    private var panel: NSPanel?

    private static let meetingApps: [(name: String, bundleID: String)] = [
        ("Zoom", "us.zoom.xos"),
        ("Microsoft Teams", "com.microsoft.teams2"),
        ("Webex", "com.webex.meetingmanager"),
        ("FaceTime", "com.apple.FaceTime"),
    ]

    func configure(
        isSessionRunning: @escaping () -> Bool,
        onRecordRequested: @escaping () -> Void
    ) {
        self.isSessionRunning = isSessionRunning
        self.onRecordRequested = onRecordRequested
    }

    func start() {
        stop()
        state = .idle
        diagLog("[MeetingDetector] STARTED polling every 10s")
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.poll()
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func handleRecordAction() {
        state = .recording
        dismissPanel()
        onRecordRequested()
    }

    func handleDismissAction() {
        state = .dismissed
        dismissPanel()
    }

    func resetIfNoMeetingApps() {
        switch state {
        case .detected, .dismissed:
            let anyRunning = Self.meetingApps.contains { app in
                !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty
            }
            if !anyRunning {
                state = .idle
            }
        default:
            break
        }
    }

    private func poll() {
        guard case .idle = state else {
            resetIfNoMeetingApps()
            return
        }
        guard !isSessionRunning() else {
            return
        }

        for app in Self.meetingApps {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID)
            if !running.isEmpty {
                diagLog("[MeetingDetector] DETECTED \(app.name) (\(app.bundleID))")
                state = .detected(app.name)
                showPanel(appName: app.name)
                return
            }
        }
    }

    private func showPanel(appName: String) {
        dismissPanel()

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 140),
            styleMask: [.titled, .closable, .nonactivatingPanel, .hudWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = "Meeting Detected"
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false

        // Position top-right of screen
        if let screen = NSScreen.main {
            let screenFrame = screen.visibleFrame
            let x = screenFrame.maxX - 340
            let y = screenFrame.maxY - 160
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        let contentView = MeetingDetectedView(
            appName: appName,
            onRecord: { [weak self] in self?.handleRecordAction() },
            onDismiss: { [weak self] in self?.handleDismissAction() }
        )
        panel.contentView = NSHostingView(rootView: contentView)
        panel.delegate = self
        panel.orderFront(nil)
        self.panel = panel

        NSSound.beep()
        diagLog("[MeetingDetector] panel shown for \(appName)")
    }

    private func dismissPanel() {
        panel?.close()
        panel = nil
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        Task { @MainActor in
            // X button closed the panel — treat as dismiss
            self.panel = nil
            if case .detected = self.state {
                self.state = .dismissed
            }
        }
    }
}

struct MeetingDetectedView: View {
    let appName: String
    let onRecord: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Text("Meeting detected")
                    .font(.headline)
                Text("\(appName) is running — record with Openola?")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 12) {
                Button("Dismiss") {
                    onDismiss()
                }
                .keyboardShortcut(.escape)

                Button("Record") {
                    onRecord()
                }
                .keyboardShortcut(.return)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 300)
    }
}
