#if DEBUG
import SwiftUI
import Photos

/// Settings → Debug → Archipic Pro trial. Where the trial starts.
struct TrialHomeView: View {
    private let model = TrialModel.shared
    @State private var period = TrialScanner.Period.month
    @State private var limit = 100
    @State private var isDeleting = false
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            Section {
                Text("This trial looks for architecture in your Photos library and keeps the right answer for each photo. Later it can score a service that recognises buildings.")
                Text("Nothing leaves this phone. Your photos and your Archipic archive are not changed.")
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)

            if model.isUnreadable {
                Section {
                    Label("The trial's file can't be read. Delete the trial data to start again.",
                          systemImage: "exclamationmark.triangle")
                }
            } else {
                scanSection
                stepsSection
                countsSection
            }
            if model.saveFailed {
                Section { Label("The last change couldn't be saved. Check that the phone has free space.",
                                systemImage: "exclamationmark.triangle") }
            }
            Section {
                Button("Delete all trial data", role: .destructive) { isDeleting = true }
            } footer: {
                Text("Removes only what this trial saved. Photos and your archive stay as they are.")
            }
        }
        .trialForm("Archipic Pro trial")
        .onAppear { model.load() }
        .onChange(of: scenePhase) { _, now in
            if now == .active { model.refreshAccess() } else { model.save() }
        }
        .alert("Delete all trial data?", isPresented: $isDeleting) {
            Button("Delete", role: .destructive) { model.deleteAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your corrections, labels and scores will be gone. This can't be undone.")
        }
    }

    // MARK: Scan

    private var scanSection: some View {
        Section {
            if model.access == .denied || model.access == .restricted {
                Text("Archipic isn't allowed to see your photos, so there is nothing to scan.")
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            } else {
                Picker("Photos from", selection: $period) {
                    ForEach(TrialScanner.Period.allCases) { Text(LocalizedStringKey($0.title)).tag($0) }
                }
                .disabled(model.isScanning)
                Picker("At most", selection: $limit) {
                    ForEach([100, 300, 1000], id: \.self) { Text("\($0) photos").tag($0) }
                }
                .disabled(model.isScanning)
                progress
            }
        } header: { TrialHeader("Scan") } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if model.access == .limited {
                    Text("Archipic only sees the photos you picked. To scan more, allow all photos in Settings.")
                }
                if let note = model.scanNote { Text(note) }
                if model.access != .denied && model.access != .restricted {
                    Text("Keep the trial open while it scans. Photos that are only in iCloud are fetched by Apple Photos first, which can be slow.")
                }
            }
        }
    }

    @ViewBuilder private var progress: some View {
        switch model.phase {
        case .idle:
            Button("Scan") { model.scan(period, limit: limit) }
        case .starting:
            HStack { ProgressView(); Text("Looking for photos…").padding(.leading, 8) }
            Button("Cancel") { model.cancelScan() }
        case .scanning(let done, let total):
            ProgressView(value: Double(done), total: Double(total)) {
                Text("\(done) of \(total)").monospacedDigit()
            }
            Button("Cancel") { model.cancelScan() }
        case .comparing:
            HStack { ProgressView(); Text("Comparing photos…").padding(.leading, 8) }
            Button("Cancel") { model.cancelScan() }
        }
    }

    // MARK: Steps

    private var stepsSection: some View {
        Section {
            NavigationLink { TrialReviewView() } label: { Text("1. Check the scan") }
                .disabled(model.photos.isEmpty)
            NavigationLink { TrialDuplicatesView() } label: { Text("2. Duplicates") }
                .disabled(model.photos.isEmpty)
            NavigationLink { TrialLabelView() } label: { Text("3. Give the right answers") }
                .disabled(model.testSet.isEmpty)
            NavigationLink { TrialRecogniserView() } label: { Text("4. Recogniser") }
            NavigationLink { TrialResultsView() } label: { Text("5. Results") }
        } header: { TrialHeader("Steps") }
    }

    private var countsSection: some View {
        Section {
            CountRow("Likely architecture", model.photos.count { $0.group == .likely })
            CountRow("Probably not", model.photos.count { $0.group == .unlikely })
            CountRow("Couldn't check", model.photos.count { $0.group == .unchecked })
            CountRow("Groups of duplicates", model.duplicates.count)
            CountRow("In the test set", model.testSet.count)
            CountRow("With a right answer", model.labelled.count)
        } header: { TrialHeader("So far") }
    }
}
#endif
