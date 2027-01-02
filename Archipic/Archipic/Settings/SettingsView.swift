import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// App settings, mirroring the old web app: Projects, Appearance, Capture flow
/// steps, Custom materials, and the How-to guide.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Photo.createdAt, order: .reverse) private var photos: [Photo]

    @AppStorage("appearance") private var appearance = "auto"
    @AppStorage("launchScreen") private var launchScreen = "camera"
    @AppStorage("customProjects") private var customProjectsRaw = ""
    @AppStorage("autoSuggestTags") private var autoSuggestTags = true
    @AppStorage("stripGPSOnExport") private var stripGPSOnExport = false
    #if DEBUG
    @AppStorage(ReferenceResolver.debugIgnoreLocalIDsKey) private var debugIgnoreLocalIDs = false
    #endif

    @State private var newProject = ""
    @State private var renamingProject: String?
    @State private var deletingProject: String?

    private var derivedProjects: [String] {
        var seen = Set<String>(); var out: [String] = []
        for p in photos { if let n = p.project, !n.isEmpty, seen.insert(n).inserted { out.append(n) } }
        return out
    }
    private var allProjects: [String] {
        (Set(derivedProjects).union(Settings.list(customProjectsRaw))).sorted()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section { launchBody } header: { header("On launch") } footer: {
                    Text("Choose what Archipic opens to.")
                }
                Section { projectsBody } header: { header("Projects") } footer: {
                    Text("Swipe a project, or touch and hold it, to rename or delete it. Deleting a project never deletes photos — it only removes the label.")
                }
                Section { appearanceBody } header: { header("Appearance") }
                Section { captureStepsBody } header: { header("Capture flow steps") }
                Section {
                    Toggle("Suggest tags from the photo", isOn: $autoSuggestTags)
                } header: { header("Smart tagging") } footer: {
                    Text("Uses on-device image recognition (Apple Vision) to suggest a Kind when you tag. Nothing leaves your device; you always confirm.")
                }
                Section {
                    Toggle("Include location in exports", isOn: Binding(
                        get: { !stripGPSOnExport }, set: { stripGPSOnExport = !$0 }))
                } header: { header("Exports") } footer: {
                    Text("Shared photos carry your tags as standard metadata (keywords, caption, title, rating) readable in Lightroom or Bridge. Turn location off to strip GPS when sharing publicly.")
                }
                Section { SyncStatusRow() } header: { header("iCloud sync") } footer: {
                    Text("Your tags, Boards and the photos kept inside Archipic sync through your own iCloud.")
                }
                // Only when some records point at the Photos library.
                if let report = ReferenceResolver.shared.report, report.total > 0 {
                    Section { PhotosLinkStatus(report: report) } header: { header("Photos library") } footer: {
                        Text("Photos you shoot or tag in Archipic stay in your Photos library. Your other devices show them once iCloud Photos has brought them there.")
                    }
                }
                #if DEBUG
                Section {
                    Toggle("Ignore local Photos IDs", isOn: $debugIgnoreLocalIDs)
                    NavigationLink { TrialHomeView() } label: { Text("Archipic Pro trial") }
                } header: { header("Debug") } footer: {
                    Text("Debug builds only. Pretends this device's own Photos links don't work, so pictures load through their cloud identifier, as on another device. Quit and reopen Archipic after switching.")
                }
                #endif
                Section {
                    NavigationLink { HowToUseView() } label: { Text("How to use Archipic") }
                    NavigationLink { AboutView() } label: { Text("About Archipic") }
                    // Two quiet rows for word of mouth: plain store links, no
                    // tracking. Styled like the rows above, with a small trailing
                    // symbol saying where each one goes.
                    Link(destination: AppStoreLink.writeReview) {
                        quietRow("Rate Archipic", symbol: "arrow.up.right")
                    }
                    .tint(.primary)      // a Form tints button rows coral; keep these ink
                    ShareLink(item: AppStoreLink.listing,
                              subject: Text("Archipic"),
                              message: Text("Archipic is a free photo journal for architects on iPhone and iPad, where each photo is tagged in two taps and stays in your own iCloud.")) {
                        quietRow("Tell a colleague", symbol: "square.and.arrow.up")
                    }
                    .tint(.primary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.paper.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(Palette.coral)
        .projectAdminDialogs(renaming: $renamingProject, deleting: $deletingProject, photos: photos)
        // Appearance is driven at the window level (Settings.applyAppearance),
        // so the sheet — and Auto — update correctly without a per-sheet
        // preferredColorScheme override.
        .onChange(of: appearance) { _, new in Settings.applyAppearance(new) }
        .onAppear {
            ReferenceResolver.shared.refresh(in: .zero)   // fresh counts for Photos library
            SyncMonitor.shared.refreshAccount()
        }
        #if DEBUG
        .onChange(of: debugIgnoreLocalIDs) { ReferenceResolver.shared.refresh(in: .zero) }
        #endif
    }

    /// A settings row that leaves the app (App Store, share sheet): plain text like
    /// the navigation rows, with a secondary symbol in place of the chevron.
    private func quietRow(_ title: LocalizedStringKey, symbol: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.primary)
            Spacer()
            Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
    }

    private func header(_ t: String) -> some View {
        Text(t).font(.caption.weight(.semibold)).tracking(1.2)
            .foregroundStyle(Palette.coral).textCase(.uppercase)
    }

    // MARK: Projects
    @ViewBuilder private var projectsBody: some View {
        if allProjects.isEmpty {
            Text("No projects yet.").foregroundStyle(.secondary)
        } else {
            ForEach(allProjects, id: \.self) { name in
                HStack {
                    Text(name)
                    Spacer()
                    Text("\(ProjectAdmin.count(name, in: photos))")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                .contentShape(Rectangle())
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) { deletingProject = name } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    Button { renamingProject = name } label: {
                        Label("Rename", systemImage: "pencil")
                    }.tint(Palette.ink)
                }
                .contextMenu {
                    Button { renamingProject = name } label: { Label("Rename", systemImage: "pencil") }
                    Button(role: .destructive) { deletingProject = name } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
        HStack {
            TextField("New project name", text: $newProject)
            Button("Add") {
                let n = newProject.trimmingCharacters(in: .whitespaces)
                guard !n.isEmpty else { return }
                var custom = Settings.list(customProjectsRaw); custom.append(n)
                customProjectsRaw = Settings.join(custom); newProject = ""
            }.disabled(newProject.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    // MARK: On launch
    private var launchBody: some View {
        Picker("On launch", selection: $launchScreen) {
            Label("Camera", systemImage: "camera.fill").tag("camera")
            Label("Gallery", systemImage: "square.grid.2x2").tag("gallery")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    // MARK: Appearance
    private var appearanceBody: some View {
        Picker("Appearance", selection: $appearance) {
            Text("Light").tag("light"); Text("Dark").tag("dark"); Text("Auto").tag("auto")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    // MARK: Capture flow steps
    private var captureStepsBody: some View {
        ForEach(TagVocab.types) { t in
            NavigationLink { FlowStepsView(flow: t.id, title: t.label) } label: { Text(LocalizedStringKey(t.label)) }
        }
    }

}

/// Small helpers for the comma-separated @AppStorage lists, plus the resolved
/// colour scheme for the chosen appearance.
enum Settings {
    static func list(_ raw: String) -> [String] {
        raw.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }
    static func join(_ items: [String]) -> String { items.joined(separator: "\n") }

    static func colorScheme(for appearance: String) -> ColorScheme? {
        switch appearance { case "light": return .light; case "dark": return .dark; default: return nil }
    }

    /// Apply the chosen appearance to every window so it takes effect app-wide
    /// (including sheets). `.unspecified` follows the system (Auto).
    static func applyAppearance(_ appearance: String) {
        let style: UIUserInterfaceStyle
        switch appearance {
        case "light": style = .light
        case "dark":  style = .dark
        default:      style = .unspecified
        }
        for scene in UIApplication.shared.connectedScenes {
            guard let ws = scene as? UIWindowScene else { continue }
            for window in ws.windows { window.overrideUserInterfaceStyle = style }
        }
    }
    static var customMaterials: [String] {
        list(UserDefaults.standard.string(forKey: "customMaterials") ?? "")
    }
    static var customProjects: [String] {
        list(UserDefaults.standard.string(forKey: "customProjects") ?? "")
    }

    // MARK: Capture flow steps

    /// (key, label) per Kind — the sections the user can show/hide.
    static func flowSteps(_ flow: String) -> [(String, String)] {
        switch flow {
        case "element": return [("element", "Element"), ("materiality", "Materiality"), ("colour", "Colour"),
                                ("authoryear", "Author & year"), ("note", "Note"), ("rating", "Rating")]
        case "graphic": return [("kind", "Kind"), ("details", "Details"), ("visual", "Visual"),
                                ("note", "Note"), ("rating", "Rating")]
        default:        return [("typology", "Typology"), ("concept", "Concept"), ("materiality", "Materiality"),
                                ("colour", "Colour"), ("authoryear", "Author & year"), ("note", "Note"), ("rating", "Rating")]
        }
    }
    /// Concept, Colour, Visual, Rating are off by default everywhere; Materiality
    /// is off by default for Buildings only (kept on for Elements). Rest on.
    static func flowDefault(_ flow: String, _ step: String) -> Bool {
        if step == "concept" || step == "colour" || step == "visual" || step == "rating" { return false }
        if step == "materiality" && flow == "building" { return false }
        return true
    }

    static func flowEnabled(_ flow: String, _ step: String) -> Bool {
        flowDict()["\(flow).\(step)"] ?? flowDefault(flow, step)
    }
    static func flowDict() -> [String: Bool] {
        let raw = UserDefaults.standard.string(forKey: "flowSteps") ?? ""
        return (try? JSONDecoder().decode([String: Bool].self, from: Data(raw.utf8))) ?? [:]
    }
}

/// Toggle which tagging sections appear for a Kind (the capture flow).
private struct FlowStepsView: View {
    let flow: String
    let title: String
    @AppStorage("flowSteps") private var raw = ""

    var body: some View {
        Form {
            Section {
                ForEach(Settings.flowSteps(flow), id: \.0) { step in
                    Toggle(step.1, isOn: binding(step.0))
                }
            } footer: {
                Text("Hidden sections are skipped while tagging. Kind/Typology/Element stay available.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.paper.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .tint(Palette.coral)
    }

    private func binding(_ step: String) -> Binding<Bool> {
        Binding(
            get: { Settings.flowEnabled(flow, step) },
            set: { newVal in
                var d = Settings.flowDict()
                d["\(flow).\(step)"] = newVal
                raw = String(data: (try? JSONEncoder().encode(d)) ?? Data(), encoding: .utf8) ?? ""
            }
        )
    }
}
