import SwiftUI
import UIKit

extension EnvironmentValues {
    /// Archipic's own camera, when a view is shown on top of it (`CameraView`
    /// provides it; nil elsewhere). It has to be released before the system camera
    /// below can start.
    @Entry var liveCamera: CameraController? = nil
}

/// A minimal one-shot camera capture (UIImagePickerController) used for quick
/// secondary snaps like an exhibition label — distinct from the full custom
/// camera flow. Returns the captured image as JPEG `Data`.
struct ImagePicker: UIViewControllerRepresentable {
    var onCapture: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        // Fall back to the photo library on devices without a camera (e.g. the
        // Simulator), so the flow is still testable.
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: ImagePicker
        init(_ parent: ImagePicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage,
               let data = image.jpegData(compressionQuality: 0.85) {
                parent.onCapture(data)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
