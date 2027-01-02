import SwiftUI
import UIKit

/// Deletes a shot just taken with Archipic's camera, from the iOS Photos library
/// as well. Used by the tag sheet and by the "Photo saved" toast.
///
/// Set `target` to start. iOS shows its own "Allow Archipic to delete this
/// photo?" question, so there is no second one from us. The exception is a shot
/// that only exists inside Archipic (saving to Photos wasn't allowed): that one
/// can't be recovered afterwards, so we ask.
///
/// The Photos copy goes first and `onDeleted` runs only when it is gone. Say no,
/// or have it fail, and the shot stays in both places.
struct DeleteShot: ViewModifier {
    @Binding var target: Photo?
    /// The shot's Photos-library write, if it is still running.
    var pendingSave: (String) -> Task<String?, Never>?
    /// Remove the record. Called on the main thread.
    var onDeleted: (Photo) -> Void

    /// What we need to ask, and about which shot.
    @State private var onlyCopy: Photo?
    @State private var problem: Photo?
    @State private var needsAccess = false
    @State private var working = false

    func body(content: Content) -> some View {
        content
            .disabled(working)
            .onChange(of: target != nil) { _, requested in
                guard requested, let photo = target else { return }
                target = nil
                guard !working else { return }
                working = true
                Task { @MainActor in
                    await delete(photo)
                    working = false
                }
            }
            .alert("Delete this shot?", isPresented: shown($onlyCopy), presenting: onlyCopy) { photo in
                Button("Delete", role: .destructive) { onDeleted(photo) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("It is only stored in Archipic, so this can't be undone.")
            }
            .alert("Still in Photos", isPresented: shown($problem), presenting: problem) { photo in
                if needsAccess {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
                Button("Remove from Archipic only", role: .destructive) { onDeleted(photo) }
                Button("Keep", role: .cancel) {}
            } message: { _ in
                Text(needsAccess
                     ? "To delete shots from Photos too, give Archipic full access to Photos in Settings."
                     : "iOS couldn't delete this shot from Photos.")
            }
    }

    @MainActor
    private func delete(_ photo: Photo) async {
        // Right after the shutter the shot may still be on its way into Photos.
        // Wait for it, or the picture would land there after the delete.
        let saved = await pendingSave(photo.id)?.value
        guard photo.modelContext != nil else { return }
        guard let localID = saved ?? photo.assetLocalID, !localID.isEmpty else {
            onlyCopy = photo
            return
        }
        switch await PhotosLibrary.delete(localID: localID) {
        case .deleted: onDeleted(photo)
        case .cancelled: break
        case .notAllowed: needsAccess = true; problem = photo
        case .failed: needsAccess = false; problem = photo
        }
    }

    private func shown(_ item: Binding<Photo?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }
}
