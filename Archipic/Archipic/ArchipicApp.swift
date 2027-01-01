import SwiftUI
import SwiftData
import Foundation
import UIKit

/// App-wide orientation policy. iPad reviews and composes in any orientation,
/// but the camera is a portrait-only viewfinder (its AVFoundation connections
/// are locked to portrait), so it pins the whole app to portrait while it's on
/// screen. iPhone stays portrait everywhere.
enum AppOrientation {
    /// Set while the camera is presented (see CameraView). Read on the main
    /// thread by UIKit via AppDelegate; no cross-thread access.
    static var cameraActive = false
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        if AppOrientation.cameraActive { return .portrait }
        return UIDevice.current.userInterfaceIdiom == .pad ? .allButUpsideDown : .portrait
    }
}

@main
struct ArchipicApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    // SwiftData container holding the photo archive, mirrored to the user's
    // private iCloud (CloudKit) so it syncs across their devices and is backed
    // up automatically.
    let container: ModelContainer
    /// Explains an archive that looks empty after a repair. Dismissing it clears it.
    @AppStorage(StoreRecovery.noticeKey) private var archiveWasSetAside = false

    init() {
        // Listen before the store opens, so the first sync steps aren't missed.
        SyncMonitor.shared.start()
        ShareExporter.removeOldFiles()
        let config = ModelConfiguration(cloudKitDatabase: .automatic)
        do {
            container = try Self.makeContainer(config)
        } catch {
            // The archive didn't open. If its file is damaged (say the phone died
            // mid-write), set it ASIDE, never delete it, and start a fresh one that
            // iCloud fills up again. Otherwise every launch would end here. For any
            // other cause, such as a full disk, leave the archive alone.
            guard StoreRecovery.isDamaged(config.url) else {
                fatalError("Could not open the archive: \(error)")
            }
            do {
                try StoreRecovery.setAside(config.url)
                container = try Self.makeContainer(config)
            } catch {
                fatalError("Could not open the archive after recovery: \(error)")
            }
        }
    }

    private static func makeContainer(_ config: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(for: Photo.self, Board.self, configurations: config)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .alert("Your archive was repaired", isPresented: $archiveWasSetAside) {
                    Button("OK", role: .cancel) { }
                } message: {
                    Text("The archive file on this device was damaged, so Archipic started a fresh one. Photos already in iCloud will come back as it syncs. The damaged file was kept on this device.")
                }
        }
        .modelContainer(container)
    }
}
