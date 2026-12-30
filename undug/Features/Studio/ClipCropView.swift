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
    @State private var samples: [CGFloat] = Array(repeating: 0.2, count: 80)
    @State private var player: AVAudioPlayer?
    @State private var looping = false
    @State private var message: String?
    @State private var exporting = false

    private let clipLength = 30.0

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Drag the 30-second window to the part you want listeners to hear. The full song stays on this device.")
                    .foregroundStyle(Palette.ivoryMuted)
                waveform
                    .frame(height: 120)
                    .accessibilityIdentifier("cropWaveform")
                Text("Clip starts at \(windowStart, specifier: "%.1f")s")
                    .foregroundStyle(Palette.ivory)
                HStack {
                    Button(looping ? "Stop preview" : "Preview loop") { togglePreview() }
                    Spacer()
                    Button(exporting ? "Saving…" : "Use this 30 seconds") {
                        Task { await exportClip() }
                    }
                    .disabled(exporting)
                    .accessibilityIdentifier("saveCrop")
                }
                if let message {
                    Text(message).foregroundStyle(Palette.ivoryMuted)
                }
                Spacer()
            }
            .padding(22)
            .background(Palette.charcoal.ignoresSafeArea())
            .navigationTitle("Crop clip")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task { await load() }
            .onDisappear { player?.stop() }
        }
    }

    private var waveform: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let windowWidth = duration > 0 ? width * CGFloat(min(clipLength, duration) / duration) : width
            let maxStart = max(0, duration - clipLength)
            let x = maxStart > 0 ? CGFloat(windowStart / maxStart) * (width - windowWidth) : 0
            ZStack(alignment: .leading) {
                HStack(alignment: .center, spacing: 2) {
                    ForEach(samples.indices, id: \.self) { index in
                        Capsule()
                            .fill(Palette.ivory.opacity(0.7))
                            .frame(width: 3, height: max(8, samples[index] * 100))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Palette.warmHighlight, lineWidth: 3)
                    .background(Palette.warmHighlight.opacity(0.12))
                    .frame(width: windowWidth)
                    .offset(x: x)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                guard maxStart > 0 else { return }
                                let next = Double((x + value.translation.width) / max(1, width - windowWidth)) * maxStart
                                windowStart = min(maxStart, max(0, next))
                            }
                    )
            }
        }
        .padding(8)
        .background(Palette.charcoalSoft)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func load() async {
        let asset = AVURLAsset(url: sourceURL)
        duration = (try? await asset.load(.duration).seconds) ?? 30
        if duration < clipLength { duration = clipLength }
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
                for i in stride(from: 0, to: count, by: 32) {
                    peak = max(peak, abs(samples16[i]))
                }
                values.append(CGFloat(peak) / CGFloat(Int16.max))
            }
        }
        if values.isEmpty { return samples }
        let bucket = max(1, values.count / 80)
        return stride(from: 0, to: values.count, by: bucket).prefix(80).map { index in
            values[index..<min(values.count, index + bucket)].max() ?? 0.2
        }
    }

    private func togglePreview() {
        if looping {
            player?.stop()
            looping = false
            return
        }
        do {
            let audio = try AVAudioPlayer(contentsOf: sourceURL)
            audio.currentTime = windowStart
            audio.numberOfLoops = -1
            audio.play()
            player = audio
            looping = true
            DispatchQueue.main.asyncAfter(deadline: .now() + clipLength) {
                guard looping else { return }
                audio.currentTime = windowStart
            }
        } catch {
            message = "Could not preview that file."
        }
    }

    private func exportClip() async {
        exporting = true
        defer { exporting = false }
        let asset = AVURLAsset(url: sourceURL)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            message = "Could not trim that song."
            return
        }
        let output = MediaLibrary.documentsDirectory().appendingPathComponent("crop-\(UUID().uuidString).m4a")
        session.outputURL = output
        session.outputFileType = .m4a
        let start = CMTime(seconds: windowStart, preferredTimescale: 600)
        let length = CMTime(seconds: clipLength, preferredTimescale: 600)
        session.timeRange = CMTimeRange(start: start, duration: length)
        await session.export()
        if session.status == .completed {
            onCropped(output, 0)
            dismiss()
        } else {
            message = "The 30-second clip could not be saved."
        }
    }
}

struct SongFilePicker: UIViewControllerRepresentable {
    var onPick: (URL) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.audio, .mp3, .mpeg4Audio, .wav], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var onPick: (URL) -> Void
        init(onPick: @escaping (URL) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { onPick(url) }
        }
    }
}
