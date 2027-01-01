import SwiftUI
import Photos

/// The quiet line in Settings → Photos library: how many records that point at the
/// Photos library can't show their picture on this device, why, and one
/// button to fix it where there is one. Reads `ReferenceResolver.report`.
struct PhotosLinkStatus: View {
    let report: ReferenceResolver.Report

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if report.unavailable == 0 {
                Text("All photos from your Photos library show on this device.")
            } else {
                Text("^[\(report.unavailable) photo](inflect: true) can't be shown on this device.")
                ForEach(Array(reasons.enumerated()), id: \.offset) { _, reason in
                    Text(reason).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
        if report.unavailable > 0, let action {
            Button(action.title) { action.run() }
        }
        // Records with no cloud identifier whose device may be gone: offer the
        // manual date-and-place search.
        if report.notLinkedYet > 0, report.access == .authorized || report.access == .limited {
            NavigationLink("Re-link missing photos") { RelinkView() }
        }
    }

    /// One short explanation per cause.
    private var reasons: [LocalizedStringKey] {
        switch report.access {
        case .authorized, .limited:
            var out: [LocalizedStringKey] = []
            if report.access == .limited {
                out.append("Archipic can only see the photos you selected.")
            }
            if report.notFound > 0 {
                out.append("^[\(report.notFound) photo](inflect: true) may still be downloading from iCloud Photos. Archipic looks again each time it opens.")
            }
            if report.notLinkedYet > 0 {
                out.append("^[\(report.notLinkedYet) photo](inflect: true) came from a device that hasn't opened this version of Archipic yet. Open Archipic there once to fix this.")
            }
            return out
        case .notDetermined:
            return ["Archipic hasn't been allowed to see your Photos library on this device."]
        default:
            return ["Archipic isn't allowed to see your Photos library on this device. Saving photos only (“Add Photos Only”) isn't enough to show them."]
        }
    }

    private struct Action {
        let title: LocalizedStringKey
        let run: () -> Void
    }

    private var action: Action? {
        switch report.access {
        case .notDetermined:
            return Action(title: "Allow access to Photos") {
                Task { await ReferenceResolver.shared.requestAccess() }
            }
        case .limited:
            return Action(title: "Select more photos") {
                ReferenceResolver.shared.presentLimitedPicker()
            }
        case .denied, .restricted:
            return Action(title: "Open Settings") {
                if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
            }
        default:
            return nil
        }
    }
}
