import SwiftUI
import CloudKit
import CoreData

/// Watches how the archive's iCloud sync is going, for Settings → iCloud sync.
///
/// SwiftData does the syncing by itself and posts a notification for each step:
/// setting up, downloading (import) and uploading (export). This only listens.
/// It never starts, stops or changes a sync.
///
/// It starts with the app, because most of the steps happen in the first seconds
/// after launch, long before anyone opens Settings.
@MainActor
@Observable
final class SyncMonitor {
    static let shared = SyncMonitor()

    enum Account { case checking, available, signedOut, restricted, unknown }
    enum Step: String, CaseIterable { case setup, download, upload }

    private(set) var account: Account = .checking
    /// Steps running right now.
    private(set) var running: Set<UUID> = []
    /// The latest problem per step. Kept apart so that a download that works
    /// doesn't hide an upload that keeps failing.
    private(set) var problems: [Step: String] = [:]
    /// When a download or upload last finished well. Remembered between launches.
    private(set) var lastSync: Date?

    private static let lastSyncKey = "lastCloudSync"
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private init() {
        lastSync = UserDefaults.standard.object(forKey: Self.lastSyncKey) as? Date
    }

    /// Start listening. Called before the store opens; safe to call twice.
    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event else { return }
            MainActor.assumeIsolated { self?.record(event) }
        })
        // Signing in or out of iCloud while the app is open.
        observers.append(center.addObserver(
            forName: .CKAccountChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAccount() }
        })
        refreshAccount()
    }

    private func record(_ event: NSPersistentCloudKitContainer.Event) {
        guard let ended = event.endDate else { running.insert(event.identifier); return }
        running.remove(event.identifier)
        let step: Step
        switch event.type {
        case .setup:       step = .setup
        case .import:      step = .download
        case .export:      step = .upload
        @unknown default:  return
        }
        if event.succeeded {
            problems[step] = nil
            if step != .setup {
                lastSync = ended
                UserDefaults.standard.set(ended, forKey: Self.lastSyncKey)
            }
        } else {
            problems[step] = Self.explain(event.error)
        }
    }

    /// Ask iCloud whether the owner's account can be used.
    func refreshAccount() {
        Task {
            let status = try? await CKContainer.default().accountStatus()
            switch status {
            case .available:  account = .available
            case .noAccount:  account = .signedOut
            case .restricted: account = .restricted
            default:          account = .unknown
            }
        }
    }

    /// The problem in plain words, for the ones the owner can do something about.
    private static func explain(_ error: Error?) -> String {
        switch code(of: error) {
        case .quotaExceeded:
            return "Your iCloud storage is full. New photos and tags stay on this device until there is room."
        case .networkUnavailable, .networkFailure:
            return "No connection to iCloud. Archipic tries again by itself."
        case .notAuthenticated:
            return "iCloud needs you to sign in again, in the Settings app."
        case .serviceUnavailable, .requestRateLimited, .zoneBusy, .accountTemporarilyUnavailable:
            return "iCloud is busy. Archipic tries again by itself."
        default:
            return "The last sync didn't finish. Archipic tries again by itself."
        }
    }

    /// A failed upload often arrives as one wrapper error around the real ones.
    private static func code(of error: Error?) -> CKError.Code? {
        guard let ck = error as? CKError else { return nil }
        if ck.code == .partialFailure, let inner = ck.partialErrorsByItemID?.values {
            let codes = inner.compactMap { ($0 as? CKError)?.code }
            return codes.first { $0 == .quotaExceeded }
                ?? codes.first { $0 != .batchRequestFailed } ?? ck.code
        }
        return ck.code
    }
}

/// The status line in Settings → iCloud sync.
struct SyncStatusRow: View {
    private var monitor: SyncMonitor { .shared }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: state.symbol).foregroundStyle(state.isProblem ? Palette.coral : Palette.ink2)
            VStack(alignment: .leading, spacing: 4) {
                Text(state.title)
                if let detail = state.detail {
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private struct State {
        var title: String
        var detail: String?
        var symbol: String
        var isProblem = false
    }

    private var state: State {
        switch monitor.account {
        case .signedOut:
            return State(title: "Not signed in to iCloud",
                         detail: "Your archive is only on this device. Sign in to iCloud in the Settings app to sync it.",
                         symbol: "xmark.icloud", isProblem: true)
        case .restricted:
            return State(title: "iCloud isn't allowed on this device",
                         detail: "Your archive is only on this device.",
                         symbol: "xmark.icloud", isProblem: true)
        default: break
        }
        if let step = SyncMonitor.Step.allCases.reversed().first(where: { monitor.problems[$0] != nil }) {
            return State(title: "Not synced", detail: [monitor.problems[step], lastSynced].compactMap { $0 }.joined(separator: " "),
                         symbol: "exclamationmark.icloud", isProblem: true)
        }
        if !monitor.running.isEmpty {
            return State(title: "Syncing…", detail: lastSynced, symbol: "arrow.triangle.2.circlepath.icloud")
        }
        if monitor.lastSync != nil {
            return State(title: "Synced", detail: lastSynced, symbol: "checkmark.icloud")
        }
        if monitor.account == .unknown {
            return State(title: "Can't reach iCloud right now", detail: "Archipic tries again by itself.", symbol: "icloud.slash")
        }
        return State(title: "Waiting for the first sync", symbol: "icloud")
    }

    private var lastSynced: String? {
        monitor.lastSync.map { "Last synced \($0.formatted(.relative(presentation: .named)))." }
    }
}
