import AppIntents
import Foundation

/// Opens Archipic in the camera, from the Control Centre / Lock Screen control.
///
/// This file belongs to two targets: the widget extension, which shows the
/// button, and the app. An extension isn't allowed to open the app itself; when
/// the app has the same intent, iOS opens the app and runs it there instead.
struct OpenCameraIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Camera"
    static var description = IntentDescription("Open Archipic and start capturing.")
    static var openAppWhenRun = true
    // The Shortcuts app already lists "Capture in Archipic"; don't show this twin.
    static var isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        // The same flag QuickCapture reads in the app.
        UserDefaults(suiteName: "group.com.samiabdulnour.archive")?.set(true, forKey: "pendingOpenCamera")
        NotificationCenter.default.post(name: Notification.Name("archipicCameraRequested"), object: nil)
        return .result()
    }
}
