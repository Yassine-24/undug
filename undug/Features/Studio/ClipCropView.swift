import AVFoundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ClipCropView: View {
    var sourceURL: URL
    var onCropped: (URL, Double) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var duration: Double = 30
    @State private var windowStart: Double = 0
    @State private var samples: [CGFloat] = Array(repeating: 0.2, count: 120)
    @State private var player: AVAudioPlayer?
    @State private var playing = false
    @State private var message: String?
    @State private var exporting = false
    @State private var zoom: CGFloat = 1
    @State private var lastSnapSecond: Int = -1
    @State private var previewTimer: Timer?

    private let clipLength = 30.0

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Drag the 30-second window. Only this clip uploads.")
                    .foregroundStyle(Palette.ivoryMuted)
                waveform
                    .frame(height: 132)
                    .accessibilityIdentifier("cropWaveform")
                if zoom > 1.01 {
                    magnifiedStrip
                        .frame(height: 56)
                }
                HStack {
                    Text(stamp(windowStart))
                    Spacer()
                    Text(stamp(min(duration, windowStart + clipLength)))
                }
                .font(.footnote.monospacedDigit())
                .foregroundStyle(Palette.ivory)

                HStack(spacing: 12) {
                    Button("-1s") { nudge(-1) }
                    Button("-0.1s") { nudge(-0.1) }
                    Spacer()
                    Button(playing ? "Pause" : "Play") { togglePreview() }
                    Spacer()
                    Button("+0.1s") { nudge(0.1) }
                    Button("+1s") { nudge(1) }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.warmHighlight)

                HStack {
                    Text("Zoom")
                        .foregroundStyle(Palette.ivoryMuted)
                    Slider(value: $zoom, in: 1...4)
                }

                Button(exporting ? "Saving…" : "Use this 30 seconds") {
                    Task { await exportClip() }
                }
                .disabled(exporting)
                .accessibilityIdentifier("saveCrop")

                if let message {
                    Text(message).foregroundStyle(Palette.ivoryMuted)
                }
                Spacer()
            }
            .padding(22)
            .background(Palette.charcoal.ignoresSafeArea())
            .navigationTitle("Choose 30 seconds")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task { await load() }
            .onDisappear { stopPreview() }
        }
    }

    private var waveform: some View {
        GeometryReader { geo in
            waveformCanvas(width: geo.size.width, height: geo.size.height, zoomed: false)
        }
        .padding(8)
        .background(Palette.charcoalSoft)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var magnifiedStrip: some View {
        GeometryReader { geo in
            waveformCanvas(width: geo.size.width, height: geo.size.height, zoomed: true)
        }
        .padding(6)
        .background(Palette.charcoalSoft)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func waveformCanvas(width: CGFloat, height: CGFloat, zoomed: Bool) -> some View {
        let visibleDuration = zoomed ? max(clipLength, duration / Double(zoom)) : duration
        let visibleStart = zoomed ? min(max(0, windowStart - (visibleDuration - clipLength) / 2), max(0, duration - visibleDuration)) : 0
        let windowWidth = visibleDuration > 0 ? width * CGFloat(min(clipLength, visibleDuration) / visibleDuration) : width
        let maxStart = max(0, duration - clipLength)
        let x = visibleDuration > 0 ? CGFloat((windowStart - visibleStart) / visibleDuration) * width : 0
        return ZStack(alignment: .leading) {
            HStack(alignment: .center, spacing: 2) {
                ForEach(samples.indices, id: \.self) { index in
                    Capsule()
                        .fill(Palette.ivory.opacity(0.75))
                        .frame(width: 3, height: max(8, samples[index] * (height - 16)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            RoundedRectangle(cornerRadius: 8)
                .stroke(Palette.warmHighlight, lineWidth: 3)
                .background(Palette.warmHighlight.opacity(0.12))
                .frame(width: windowWidth)
                .offset(x: min(max(0, x), max(0, width - windowWidth)))
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            guard maxStart > 0 else { return }
                            let next = windowStart + Double(value.translation.width / max(1, width)) * visibleDuration
                            setStart(next)
                        }
                )
        }
    }

    private func load() async {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessed { sourceURL.stopAccessingSecurityScopedResource() } }
        let asset = AVURLAsset(url: sourceURL)
        let loaded = (try? await asset.load(.duration).seconds) ?? 0
        guard loaded.isFinite, loaded > 0 else {
            message = "That file could not be read. Use mp3, m4a, wav, or aiff."
            return
        }
        if loaded < clipLength {
            duration = loaded
            message = "This song is shorter than 30 seconds. Choose a longer file."
            return
        }
        duration = loaded
        samples = await waveformSamples(asset: asset)
    }

    private func waveformSamples(asset: AVURLAsset) async -> [CGFloat] {
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else {
            return samples
        }
        let reader = try? AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: false
        ])
        guard let reader else { return samples }
        reader.add(output)
        reader.startReading()
        var values: [CGFloat] = []
        let step = duration > 180 ? 96 : 32
        while let buffer = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(buffer) {
            let length = CMBlockBufferGetDataLength(block)
            var data = Data(count: length)
            data.withUnsafeMutableBytes { ptr in
                if let base = ptr.baseAddress {
                    CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: base)
                }
            }
            let count = length / 2
            data.withUnsafeBytes { ptr in
                let samples16 = ptr.bindMemory(to: Int16.self)
                var peak: Int16 = 0
                for i in stride(from: 0, to: count, by: step) {
                    peak = max(peak, abs(samples16[i]))
                }
                values.append(CGFloat(peak) / CGFloat(Int16.max))
            }
        }
        if values.isEmpty { return samples }
        let bucket = max(1, values.count / 120)
        return stride(from: 0, to: values.count, by: bucket).prefix(120).map { index in
            values[index..<min(values.count, index + bucket)].max() ?? 0.2
        }
    }

    private func setStart(_ value: Double) {
        let maxStart = max(0, duration - clipLength)
        windowStart = min(maxStart, max(0, value))
        let second = Int(windowStart.rounded())
        if second != lastSnapSecond {
            lastSnapSecond = second
            Haptics.tick()
        }
        if playing {
            player?.currentTime = windowStart
        }
    }

    private func nudge(_ delta: Double) {
        setStart(windowStart + delta)
    }

    private func togglePreview() {
        if playing {
            stopPreview()
            return
        }
        do {
            let audio = try AVAudioPlayer(contentsOf: sourceURL)
            audio.currentTime = windowStart
            audio.play()
            player = audio
            playing = true
            previewTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
                guard let player else { return }
                if player.currentTime >= windowStart + clipLength || !player.isPlaying {
                    player.currentTime = windowStart
                    player.play()
                }
            }
        } catch {
            message = "Could not preview that file."
        }
    }

    private func stopPreview() {
        previewTimer?.invalidate()
        previewTimer = nil
        player?.stop()
        playing = false
    }

    private func exportClip() async {
        exporting = true
        defer { exporting = false }
        guard duration >= clipLength else {
            message = "This song is shorter than 30 seconds."
            return
        }
        let asset = AVURLAsset(url: sourceURL)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            message = "Could not trim that song. Use mp3, m4a, wav, or aiff."
            return
        }
        let output = MediaLibrary.documentsDirectory().appendingPathComponent("crop-\(UUID().uuidString).m4a")
        session.outputURL = output
        session.outputFileType = .m4a
        session.timeRange = CMTimeRange(
            start: CMTime(seconds: windowStart, preferredTimescale: 600),
            duration: CMTime(seconds: clipLength, preferredTimescale: 600)
        )
        await session.export()
        if session.status == .completed {
            onCropped(output, windowStart)
            dismiss()
        } else {
            message = session.error?.localizedDescription ?? "The 30-second clip could not be saved."
        }
    }

    private func stamp(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct SongFilePicker: UIViewControllerRepresentable {
    var onPick: (URL) -> Void
    var onError: ((String) -> Void)?

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let types: [UTType] = [.audio, .mp3, .mpeg4Audio, .wav, .aiff]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick, onError: onError) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var onPick: (URL) -> Void
        var onError: ((String) -> Void)?
        init(onPick: @escaping (URL) -> Void, onError: ((String) -> Void)?) {
            self.onPick = onPick
            self.onError = onError
        }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else {
                onError?("No file was selected.")
                return
            }
            let ext = url.pathExtension.lowercased()
            let allowed = ["mp3", "m4a", "wav", "aiff", "aif", "caf", "aac"]
            if !allowed.contains(ext) {
                onError?("Use an mp3, m4a, wav, or aiff file.")
                return
            }
            onPick(url)
        }
    }
}
