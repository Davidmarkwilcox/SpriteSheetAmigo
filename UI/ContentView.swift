// ContentView.swift
// SpriteSheetAmigo
//
// Purpose:
// - Main/root SwiftUI view for the SpriteSheetAmigo app.
// - For now, this is a minimal placeholder UI that compiles cleanly.
// - Future steps will add sprite sheet import, frame slicing/export, scaling, and animation preview.
//

import SwiftUI
import PhotosUI

struct ContentView: View {
    // Debug logging toggle (default OFF)
    private let debugEnabled: Bool = false

    // Import state
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var spriteSheetUIImage: UIImage? = nil

    @State private var isShowingFileImporter: Bool = false
    @State private var statusText: String = "Ready"

    // Grid + playback
    @State private var gridColumns: Int = 4
    @State private var gridRows: Int = 4

    @State private var isPlaying: Bool = false
    @State private var fps: Double = 12
    @State private var currentFrameIndex: Int = 0

    @State private var playbackTimer: Timer? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("SpriteSheetAmigo")
                        .font(.largeTitle)
                        .fontWeight(.semibold)

                    Text("Import a sprite sheet, slice into frames, export images, and preview animation.")
                        .foregroundStyle(.secondary)

                    Divider()

                    // Import controls
                    HStack(spacing: 12) {
                        PhotosPicker(
                            selection: $selectedPhotoItem,
                            matching: .images,
                            photoLibrary: .shared()
                        ) {
                            Label("Photos", systemImage: "photo")
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            isShowingFileImporter = true
                        } label: {
                            Label("Files", systemImage: "folder")
                        }
                        .buttonStyle(.bordered)

                        Button {
                            debugLog("Export button tapped")
                            statusText = "Export not wired yet"
                        } label: {
                            Label("Export Frames", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.bordered)
                        .disabled(spriteSheetUIImage == nil)
                    }

                    // Frame grid + playback controls
                    Group {
                        Divider()

                        Text("Frame Grid")
                            .font(.headline)

                        HStack(spacing: 12) {
                            Stepper(value: $gridColumns, in: 1...128) {
                                Text("Cols: \(gridColumns)")
                            }

                            Stepper(value: $gridRows, in: 1...128) {
                                Text("Rows: \(gridRows)")
                            }
                        }

                        HStack(spacing: 12) {
                            Text("FPS")
                            Slider(value: $fps, in: 1...60, step: 1)
                            Text("\(Int(fps))")
                                .monospacedDigit()
                                .frame(width: 36, alignment: .trailing)
                        }

                        HStack(spacing: 12) {
                            Button {
                                togglePlayback()
                            } label: {
                                Label(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(spriteSheetUIImage == nil)

                            Button {
                                stepFrame(by: -1)
                            } label: {
                                Label("Prev", systemImage: "chevron.left")
                            }
                            .buttonStyle(.bordered)
                            .disabled(spriteSheetUIImage == nil)

                            Button {
                                stepFrame(by: 1)
                            } label: {
                                Label("Next", systemImage: "chevron.right")
                            }
                            .buttonStyle(.bordered)
                            .disabled(spriteSheetUIImage == nil)

                            Spacer()

                            if let uiImage = spriteSheetUIImage {
                                Text(frameInfoText(for: uiImage))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }

                    // Preview
                    Group {
                        if let uiImage = spriteSheetUIImage {
                            if let frameImage = croppedFrameUIImage(from: uiImage, frameIndex: currentFrameIndex, columns: gridColumns, rows: gridRows) {
                                Image(uiImage: frameImage)
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: .infinity)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                            } else {
                                // Fallback to full sheet if crop fails
                                Image(uiImage: uiImage)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: .infinity)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        } else {
                            Text("No sprite sheet loaded")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, 8)

                    Spacer(minLength: 12)

                    Text("Status: \(statusText)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("SpriteSheetAmigo")
            .fileImporter(
                isPresented: $isShowingFileImporter,
                allowedContentTypes: [.image],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else {
                        statusText = "No file selected"
                        return
                    }
                    loadSpriteSheet(from: url)
                case .failure(let error):
                    statusText = "File import failed: \(error.localizedDescription)"
                    debugLog("File import failed: \(error)")
                }
            }
            .onChange(of: selectedPhotoItem) { _, newValue in
                guard let newValue else { return }
                Task {
                    await loadSpriteSheet(from: newValue)
                }
            }
            .onChange(of: gridColumns) { _, _ in
                resetPlayback()
            }
            .onChange(of: gridRows) { _, _ in
                resetPlayback()
            }
            .onChange(of: fps) { _, _ in
                if isPlaying {
                    restartTimer()
                }
            }
            .onDisappear {
                stopTimer()
            }
        }
    }

    // MARK: - Import Helpers
    private func loadSpriteSheet(from url: URL) {
        statusText = "Loading…"
        debugLog("Loading sprite sheet from URL: \(url)")

        // Security-scoped access for Files
        let didStartAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        do {
            let data = try Data(contentsOf: url)
            guard let uiImage = UIImage(data: data) else {
                statusText = "Unsupported image format"
                return
            }
            spriteSheetUIImage = uiImage
            stopTimer()
            isPlaying = false
            currentFrameIndex = 0
            statusText = "Loaded (\(uiImage.size.width.rounded())×\(uiImage.size.height.rounded()))"
        } catch {
            statusText = "Load failed: \(error.localizedDescription)"
            debugLog("Load failed: \(error)")
        }
    }

    private func loadSpriteSheet(from item: PhotosPickerItem) async {
        statusText = "Loading…"
        debugLog("Loading sprite sheet from PhotosPickerItem")

        do {
            // Try Data first (works broadly for images)
            if let data = try await item.loadTransferable(type: Data.self),
               let uiImage = UIImage(data: data) {
                spriteSheetUIImage = uiImage
                stopTimer()
                isPlaying = false
                currentFrameIndex = 0
                statusText = "Loaded (\(uiImage.size.width.rounded())×\(uiImage.size.height.rounded()))"
                return
            }

            statusText = "Couldn’t load image from Photos"
        } catch {
            statusText = "Photos load failed: \(error.localizedDescription)"
            debugLog("Photos load failed: \(error)")
        }
    }

    // MARK: - Playback + Cropping
    private func totalFrames() -> Int {
        max(1, gridColumns * gridRows)
    }

    private func frameInfoText(for image: UIImage) -> String {
        let cols = max(1, gridColumns)
        let rows = max(1, gridRows)
        let total = max(1, cols * rows)

        let w = Int(image.size.width.rounded())
        let h = Int(image.size.height.rounded())

        // Compute frame size in pixels using CGImage dimensions when possible
        if let cg = image.cgImage {
            let fw = cg.width / cols
            let fh = cg.height / rows
            return "Sheet \(w)×\(h)  •  Frame \(fw)×\(fh)  •  \(currentFrameIndex + 1)/\(total)"
        }

        let fw = w / cols
        let fh = h / rows
        return "Sheet \(w)×\(h)  •  Frame \(fw)×\(fh)  •  \(currentFrameIndex + 1)/\(total)"
    }

    private func togglePlayback() {
        if isPlaying {
            stopTimer()
            isPlaying = false
            statusText = "Paused"
        } else {
            guard spriteSheetUIImage != nil else { return }
            isPlaying = true
            statusText = "Playing @ \(Int(fps)) FPS"
            restartTimer()
        }
    }

    private func restartTimer() {
        stopTimer()
        let interval = 1.0 / max(1.0, fps)
        playbackTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
            advanceFrame()
        }
        // Make sure timer runs during UI interactions (scrolling, etc.)
        RunLoop.main.add(playbackTimer!, forMode: .common)
    }

    private func stopTimer() {
        playbackTimer?.invalidate()
        playbackTimer = nil
    }

    private func resetPlayback() {
        currentFrameIndex = min(currentFrameIndex, totalFrames() - 1)
        if isPlaying {
            restartTimer()
        }
    }

    private func stepFrame(by delta: Int) {
        stopTimer()
        isPlaying = false

        let total = totalFrames()
        let next = (currentFrameIndex + delta) % total
        currentFrameIndex = next < 0 ? (next + total) : next
        statusText = "Frame \(currentFrameIndex + 1)/\(total)"
    }

    private func advanceFrame() {
        let total = totalFrames()
        currentFrameIndex = (currentFrameIndex + 1) % total
    }

    private func croppedFrameUIImage(from image: UIImage, frameIndex: Int, columns: Int, rows: Int) -> UIImage? {
        guard let cg = image.cgImage else { return nil }

        let cols = max(1, columns)
        let rws = max(1, rows)
        let total = max(1, cols * rws)

        let idx = min(max(0, frameIndex), total - 1)
        let col = idx % cols
        let row = idx / cols

        // Pixel-accurate frame sizes
        let frameW = cg.width / cols
        let frameH = cg.height / rws

        // Guard against non-even division producing zero sizes
        guard frameW > 0, frameH > 0 else { return nil }

        let x = col * frameW
        let y = row * frameH
        let rect = CGRect(x: x, y: y, width: frameW, height: frameH)

        guard let cropped = cg.cropping(to: rect) else { return nil }

        // Keep original scale/orientation so UI sizing is sensible
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }

    // MARK: - Debug
    private func debugLog(_ message: String) {
        guard debugEnabled else { return }
        print("[SpriteSheetAmigo][ContentView] \(message)")
    }
}

#Preview {
    ContentView()
        .previewDisplayName("ContentView")
}

// ContentView.swift
