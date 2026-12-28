import AVFoundation
import ImageIO
import PhotosUI
import SwiftUI
import UIKit

@MainActor
enum MediaFiles {
    static func normalizedJPEG(_ bytes: Data) throws -> Data {
        guard bytes.count <= 40_000_000,
            let source = CGImageSourceCreateWithData(bytes as CFData, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 3000,
                ] as CFDictionary),
            let result = UIImage(cgImage: image).jpegData(compressionQuality: 0.88)
        else {
            throw PurlError.message("Choose a readable photo smaller than 40 MB.")
        }
        return result
    }

    /// Leaves a JPEG this app made untouched. Saving it again would lose a little detail each time.
    static func savedJPEG(_ bytes: Data) throws -> Data {
        guard bytes.starts(with: [0xFF, 0xD8]), bytes.count <= 40_000_000,
            let source = CGImageSourceCreateWithData(bytes as CFData, nil),
            CGImageSourceGetStatus(source) == .statusComplete,
            let details = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = details[kCGImagePropertyPixelWidth] as? Int, let height = details[kCGImagePropertyPixelHeight] as? Int,
            max(width, height) <= 3000, details[kCGImagePropertyOrientation] as? Int ?? 1 == 1
        else { return try normalizedJPEG(bytes) }
        return bytes
    }

    static func preview(_ filename: String, maxSize: Int = 1000) -> UIImage? {
        guard AppData.safeMediaName(filename),
            let source = CGImageSourceCreateWithURL(
                AppStore.mediaDirectory.appendingPathComponent(filename) as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxSize,
                ] as CFDictionary)
        else { return nil }
        return UIImage(cgImage: image)
    }
}

@MainActor
struct SavedPhoto: View {
    let filename: String
    var framing: CoverFraming? = nil
    var adjust: ((CoverFraming) -> Void)? = nil
    @State private var photo: UIImage?
    @GestureState private var drag = CGSize.zero

    var body: some View {
        GeometryReader { geometry in
            if let photo {
                let size = geometry.size
                let crop = framing ?? CoverFraming()
                let scale = max(size.width / photo.size.width, size.height / photo.size.height)
                    * CGFloat(min(4, max(1, crop.zoom)))
                let width = photo.size.width * scale
                let height = photo.size.height * scale
                let dx = max(0, (width - size.width) / 2)
                let dy = max(0, (height - size.height) / 2)
                let preview = Image(uiImage: photo).resizable().frame(width: width, height: height)
                    .offset(x: min(dx, max(-dx, CGFloat(crop.x) * dx + drag.width)),
                            y: min(dy, max(-dy, CGFloat(crop.y) * dy + drag.height)))
                    .frame(width: size.width, height: size.height).clipped().contentShape(Rectangle())
                if let adjust {
                    preview.gesture(DragGesture().updating($drag) { value, state, _ in
                        state = value.translation
                    }.onEnded { value in
                        var next = crop
                        if dx > 0 { next.x = min(1, max(-1, crop.x + Double(value.translation.width / dx))) }
                        if dy > 0 { next.y = min(1, max(-1, crop.y + Double(value.translation.height / dy))) }
                        adjust(next)
                    })
                } else { preview }
            } else { Rectangle().fill(PurlTheme.babyPink.opacity(0.35)) }
        }.task(id: filename) { photo = MediaFiles.preview(filename) }
    }
}

@MainActor
struct CoverEditor: View {
    let filename: String
    @State var crop: CoverFraming
    let save: (CoverFraming) -> Void
    var body: some View {
        VStack(spacing: 10) {
            Color.clear.aspectRatio(1.08, contentMode: .fit)
                .overlay {
                    SavedPhoto(filename: filename, framing: crop) { next in
                        crop = next
                        save(next)
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 16))
            HStack {
                Image(systemName: "minus.magnifyingglass")
                Slider(value: $crop.zoom, in: 1...4, onEditingChanged: { editing in
                    if !editing { save(crop) }
                }).accessibilityLabel("Cover zoom")
                Image(systemName: "plus.magnifyingglass")
            }
            Text("Zoom in and drag to frame your project card.").font(.faun(17))
            Button("Reset crop") { crop = CoverFraming(); save(crop) }.buttonStyle(.borderless)
        }
    }
}

@MainActor
struct PhotoInput: View {
    @EnvironmentObject private var store: AppStore
    var onImage: (Data) throws -> Void
    @State private var selected: PhotosPickerItem?
    @State private var showingCamera = false
    @State private var loading = false

    var body: some View {
        // Read actor-isolated state here; the PhotosPicker @Sendable label
        // captures only this immutable String, not PhotoInput or its @State.
        let photoPickerTitle = loading ? "Loading…" : "Choose photo"
        return HStack {
            PhotosPicker(selection: $selected, matching: .images) { [photoPickerTitle] in
                Label(photoPickerTitle, systemImage: "photo")
            }.disabled(loading)
            Spacer()
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button {
                    Task { @MainActor in
                        let allowed = await AVCaptureDevice.requestAccess(for: .video)
                        if allowed {
                            showingCamera = true
                        } else {
                            store.errorMessage = "Allow camera access for Maison Faun in iPhone Settings to take a photo."
                        }
                    }
                } label: {
                    Label("Take photo", systemImage: "camera")
                }
            }
        }
        .onChange(of: selected) { _, item in
            guard let item else { return }
            loading = true
            Task { @MainActor in
                defer {
                    loading = false
                    selected = nil
                }
                do {
                    guard let bytes = try await item.loadTransferable(type: Data.self) else {
                        throw PurlError.message("The photo could not be loaded.")
                    }
                    try onImage(bytes)
                } catch { store.errorMessage = error.localizedDescription }
            }
        }
        .sheet(isPresented: $showingCamera) {
            CameraCapture { bytes in
                showingCamera = false
                if let bytes { store.report { try onImage(bytes) } }
            }.ignoresSafeArea()
        }
    }
}

@MainActor
private struct CameraCapture: UIViewControllerRepresentable {
    var completion: (Data?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let completion: (Data?) -> Void
        init(completion: @escaping (Data?) -> Void) { self.completion = completion }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { completion(nil) }
        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            completion((info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.9))
        }
    }
}
