import AppKit
import UserNotifications

/// Polls for running meeting apps and fires a notification when one is detected.
@MainActor
final class MeetingDetector {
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

    private static let meetingApps: [(name: String, bundleID: String)] = [
        ("Zoom", "us.zoom.xos"),
        ("Microsoft Teams", "com.microsoft.teams2"),
        ("Google Chrome", "com.google.Chrome"),
        ("Safari", "com.apple.Safari"),
        ("Arc", "company.thebrowser.Browser"),
        ("Firefox", "org.mozilla.firefox"),
    ]

    static let notificationCategoryID = "MEETING_DETECTED"
    static let recordActionID = "RECORD"
    static let dismissActionID = "DISMISS"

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
        onRecordRequested()
    }

    func handleDismissAction() {
        state = .dismissed
    }

    func resetIfNoMeetingApps() {
        if case .dismissed = state {
            let anyRunning = Self.meetingApps.contains { app in
                !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty
            }
            if !anyRunning {
                state = .idle
            }
        }
    }

    private func poll() {
        guard case .idle = state else {
            resetIfNoMeetingApps()
            return
        }
        guard !isSessionRunning() else { return }

        for app in Self.meetingApps {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID)
            if !running.isEmpty {
                state = .detected(app.name)
                fireNotification(appName: app.name)
                return
            }
        }
    }

    private func fireNotification(appName: String) {
        let center = UNUserNotificationCenter.current()

        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }

            let content = UNMutableNotificationContent()
            content.title = "Meeting detected"
            content.body = "\(appName) is running — record with Openola?"
            content.sound = .default
            content.categoryIdentifier = Self.notificationCategoryID

            let request = UNNotificationRequest(
                identifier: "meeting-detection-\(UUID().uuidString)",
                content: content,
                trigger: nil
            )

            center.add(request)
        }
    }

    static func registerNotificationCategory() {
        let recordAction = UNNotificationAction(
            identifier: recordActionID,
            title: "Record",
            options: [.foreground]
        )
        let dismissAction = UNNotificationAction(
            identifier: dismissActionID,
            title: "Dismiss",
            options: [.destructive]
        )
        let category = UNNotificationCategory(
            identifier: notificationCategoryID,
            actions: [recordAction, dismissAction],
            intentIdentifiers: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }
}
