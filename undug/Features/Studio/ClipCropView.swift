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
    @State private var loading = true
    @State private var sourceReady = false
    @State private var lastSnapSecond: Int = -1
    @State private var previewTimer: Timer?

    private let clipLength = 30.0

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Set your starting point")
                        .font(.headline)
                        .foregroundStyle(Palette.ivory)
                    Text("Tap the waveform or use the controls. Only the highlighted 30 seconds uploads.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.ivoryMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if loading {
                    HStack(spacing: 10) {
                        ProgressView().tint(Palette.chartreuse)
                        Text("Preparing your audio…")
                            .font(.subheadline)
                            .foregroundStyle(Palette.ivoryMuted)
                    }
                    .frame(maxWidth: .infinity, minHeight: 90)
                } else if !sourceReady {
                    Label(message ?? "That audio file could not be opened.", systemImage: "waveform.slash")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Palette.sand)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(13)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.charcoalSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else if duration < clipLength {
                    Label(message ?? "This song is shorter than 30 seconds.", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Palette.sand)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(13)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.charcoalSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if sourceReady {
                    waveform
                        .frame(height: 148)
                        .accessibilityIdentifier("cropWaveform")
                    HStack {
                        Text(stamp(windowStart))
                        Spacer()
                        Text(stamp(min(duration, windowStart + clipLength)))
                    }
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Palette.ivory)
                }

                if sourceReady && duration >= clipLength {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text("Clip start")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Palette.ivory)
                            Spacer()
                            Text(stamp(windowStart))
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(Palette.sand)
                        }
                        Slider(
                            value: Binding(get: { windowStart }, set: { setStart($0) }),
                            in: 0...max(1, duration - clipLength),
                            step: 1
                        )
                        .tint(Palette.chartreuse)
                        .disabled(duration <= clipLength)
                        .accessibilityLabel("Clip start")
                        .accessibilityValue(stamp(windowStart))
                    }

                    HStack(spacing: 8) {
                        nudgeButton("−5", accessibilityLabel: "Back five seconds", delta: -5)
                        nudgeButton("−1", accessibilityLabel: "Back one second", delta: -1)
                        Button(action: togglePreview) {
                            Image(systemName: playing ? "pause.fill" : "play.fill")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Palette.charcoal)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(Palette.warmHighlight, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(playing ? "Pause clip preview" : "Play clip preview")
                        nudgeButton("+1", accessibilityLabel: "Forward one second", delta: 1)
                        nudgeButton("+5", accessibilityLabel: "Forward five seconds", delta: 5)
                    }

                    Button(exporting ? "Saving…" : "Use this 30 seconds") {
                        Task { await exportClip() }
                    }
                    .font(.headline)
                    .foregroundStyle(Palette.charcoal)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Palette.warmHighlight, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .disabled(exporting)
                    .opacity(exporting ? 0.58 : 1)
                    .accessibilityIdentifier("saveCrop")
                }

                Spacer()
            }
            .padding(22)
            .background(Palette.charcoal.ignoresSafeArea())
            .navigationTitle("Choose 30 seconds")
            .toolbarBackground(.hidden, for: .navigationBar)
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
            let width = geo.size.width
            let height = geo.size.height
            let maxStart = max(0, duration - clipLength)
            let selectionWidth = min(width, max(26, width * CGFloat(clipLength / max(duration, clipLength))))
            let availableWidth = max(0, width - selectionWidth)
            let selectionX = maxStart > 0 ? availableWidth * CGFloat(windowStart / maxStart) : 0

            ZStack(alignment: .leading) {
                Canvas { context, size in
                    let count = max(samples.count, 1)
                    let slotWidth = size.width / CGFloat(count)
                    for index in samples.indices {
                        let barHeight = max(7, samples[index] * (size.height - 20))
                        let rect = CGRect(
                            x: CGFloat(index) * slotWidth + slotWidth * 0.24,
                            y: (size.height - barHeight) / 2,
                            width: max(1.5, slotWidth * 0.52),
                            height: barHeight
                        )
                        context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(Palette.ivory.opacity(0.68)))
                    }
                }
                .padding(.horizontal, 8)

                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Palette.warmHighlight.opacity(0.20))
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(Palette.warmHighlight, lineWidth: 2)
                    }
                    .frame(width: selectionWidth, height: height - 10)
                    .offset(x: selectionX)
                    .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { point in
                guard maxStart > 0 else { return }
                setStart(Double(min(1, max(0, point.x / max(width, 1)))) * maxStart)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Song waveform. Tap to set the clip start.")
            .accessibilityValue("\(stamp(windowStart)) to \(stamp(min(duration, windowStart + clipLength)))")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: nudge(1)
                case .decrement: nudge(-1)
                @unknown default: break
                }
            }
        }
        .padding(7)
        .background(Palette.charcoalSoft.opacity(0.88))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func nudgeButton(_ title: String, accessibilityLabel: String, delta: Double) -> some View {
        Button { nudge(delta) } label: {
            Text(title)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(Palette.ivory)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Palette.charcoalSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .disabled(duration <= clipLength)
        .opacity(duration <= clipLength ? 0.42 : 1)
    }

    private func load() async {
        defer { loading = false }
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessed { sourceURL.stopAccessingSecurityScopedResource() } }
        let asset = AVURLAsset(url: sourceURL)
        let loaded = (try? await asset.load(.duration).seconds) ?? 0
        guard loaded.isFinite, loaded > 0 else {
            message = "That file could not be read. Use mp3, m4a, wav, or aiff."
            return
        }
        sourceReady = true
        // AAC priming can make an encoded 30-second file report about 29.975s.
        // Treat that codec padding as the intended full 30-second clip.
        if loaded < clipLength - 0.05 {
            duration = loaded
            message = "This song is shorter than 30 seconds. Choose a longer file."
            return
        }
        duration = max(loaded, clipLength)
        message = nil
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
        guard let reader, reader.canAdd(output) else { return samples }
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
                var peak: Int32 = 0
                for i in stride(from: 0, to: count, by: step) {
                    peak = max(peak, abs(Int32(samples16[i])))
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
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            let audio = try AVAudioPlayer(contentsOf: sourceURL)
            audio.currentTime = windowStart
            guard audio.prepareToPlay(), audio.play() else {
                message = "Could not start audio playback."
                return
            }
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
        player?.stop()
        previewTimer?.invalidate()
        previewTimer = nil
        playing = false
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
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                let folder = FileManager.default.temporaryDirectory
                    .appendingPathComponent("UndugAudio-\(UUID().uuidString)", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let name = URL(fileURLWithPath: url.lastPathComponent).lastPathComponent
                let localCopy = folder.appendingPathComponent(name)
                try FileManager.default.copyItem(at: url, to: localCopy)
                onPick(localCopy)
            } catch {
                onError?("Couldn’t copy that audio file into Undug. Try downloading it to Files first.")
            }
        }
    }
}
