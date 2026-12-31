import UIKit

enum PhotoFit {
    /// Photos shorter than this on the short side use the cover-style sleeve.
    static let minimumShortSide: CGFloat = 320
    /// Width divided by height at or above this uses the cover-style sleeve.
    static let extremelyWideAspect: CGFloat = 1.6
    /// Vertical anchor as a fraction of image height. The crop leans toward the upper third.
    static let topAnchor: CGFloat = 1.0 / 3.0
    static let cardAspect: CGFloat = 1

    static func pixelSize(of image: UIImage) -> CGSize {
        if let cgImage = image.cgImage {
            return CGSize(width: cgImage.width, height: cgImage.height)
        }
        return CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    }

    static func usesCoverFallback(pixelSize: CGSize) -> Bool {
        let shortSide = min(pixelSize.width, pixelSize.height)
        guard shortSide > 0, pixelSize.height > 0 else { return true }
        if shortSide < minimumShortSide { return true }
        return (pixelSize.width / pixelSize.height) >= extremelyWideAspect
    }

    /// Normalized window for an aspect-fill crop into `cardAspect`.
    /// Horizontal overflow stays centered. Vertical overflow is anchored toward the upper third.
    static func cropWindow(imageSize: CGSize, cardAspect: CGFloat = cardAspect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, cardAspect > 0 else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        let imageAspect = imageSize.width / imageSize.height
        if imageAspect > cardAspect + 0.001 {
            let width = cardAspect / imageAspect
            let x = (1 - width) / 2
            return CGRect(x: x, y: 0, width: width, height: 1)
        }
        if imageAspect < cardAspect - 0.001 {
            let height = min(1, imageAspect / cardAspect)
            var y = topAnchor - height / 2
            y = min(max(0, y), max(0, 1 - height))
            return CGRect(x: 0, y: y, width: 1, height: height)
        }
        return CGRect(x: 0, y: 0, width: 1, height: 1)
    }
}

enum ReleaseLabel {
    static func text(for raw: String?, now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let raw, let date = parse(raw, calendar: calendar) else { return nil }
        let today = calendar.startOfDay(for: now)
        let day = calendar.startOfDay(for: date)
        if day > today {
            return "Out \(monthDay(date, calendar: calendar))"
        }
        let age = calendar.dateComponents([.day], from: day, to: today).day ?? 0
        if age <= 14 { return "Out now" }
        return String(calendar.component(.year, from: date))
    }

    static func parse(_ raw: String, calendar: Calendar = .current) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: raw)
    }

    static func stamp(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func monthDay(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }
}

enum SleeveChoice {
    static func art(
        coverName: String?,
        coverAvailable: Bool,
        profileName: String?,
        profileAvailable: Bool,
        seed: String,
        monogram: String
    ) -> SleeveArt {
        if let coverName, !coverName.isEmpty, coverAvailable {
            return SleeveArt(fill: .image(coverName), seed: seed, monogram: monogram, profileStyled: false)
        }
        if let profileName, !profileName.isEmpty, profileAvailable {
            return SleeveArt(fill: .image(profileName), seed: seed, monogram: monogram, profileStyled: true)
        }
        return SleeveArt(fill: .placeholder, seed: seed, monogram: monogram, profileStyled: false)
    }
}

import SwiftUI
import PhotosUI

extension View {
    func squareCrop(_ selection: Binding<PhotosPickerItem?>, avatar: Bool = true,
                    save: @escaping (Data) -> Void) -> some View {
        modifier(CropPicker(selection: selection, avatar: avatar, save: save))
    }
}

private struct CropPicker: ViewModifier {
    @Binding var selection: PhotosPickerItem?
    let avatar: Bool
    let save: (Data) -> Void
    @State private var source: Source?
    @State private var failed = false

    private struct Source: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    func body(content: Content) -> some View {
        content.task(id: selection) {
            guard let selection else { return }
            let data = try? await selection.loadTransferable(type: Data.self)
            guard !Task.isCancelled else { return }
            self.selection = nil
            guard let data, let image = UIImage(data: data) else { failed = true; return }
            source = Source(image: image)
        }
        .sheet(item: $source) { photo in
            SquareEditor(image: photo.image, avatar: avatar, save: save)
        }
        .alert("Couldn’t load this photo", isPresented: $failed) { Button("OK") {} }
    }
}

private struct SquareEditor: View {
    @Environment(\.dismiss) private var dismiss
    let image: UIImage
    let avatar: Bool
    let save: (Data) -> Void
    @State private var zoom: CGFloat = 1
    @State private var offset = CGSize.zero
    @GestureState private var drag = CGSize.zero
    @GestureState private var pinch: CGFloat = 1

    // Unit coordinates keep the exported crop aligned across device sizes.
    private func bounds(_ zoom: CGFloat, _ shift: CGSize) -> CGRect {
        let scale = zoom / min(image.size.width, image.size.height)
        func start(_ length: CGFloat, _ delta: CGFloat) -> CGFloat {
            min(0, max(1 - length, (1 - length) / 2 + delta))
        }
        let w = image.size.width * scale, h = image.size.height * scale
        return CGRect(x: start(w, shift.width), y: start(h, shift.height), width: w, height: h)
    }

    private func clamp(_ next: CGFloat, _ shift: CGSize) {
        zoom = min(5, max(1, next))
        let frame = bounds(zoom, shift)
        offset = CGSize(width: frame.midX - 0.5, height: frame.midY - 0.5)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                GeometryReader { geo in
                    let side = geo.size.width
                    let frame = bounds(min(5, max(1, zoom * pinch)),
                                       CGSize(width: offset.width + drag.width / side, height: offset.height + drag.height / side))
                    Image(uiImage: image).resizable()
                        .frame(width: side * frame.width, height: side * frame.height)
                        .position(x: side * frame.midX, y: side * frame.midY)
                        .frame(width: side, height: side).clipped()
                        .overlay { if avatar { Circle().stroke(.white.opacity(0.8), lineWidth: 2) } }
                        .contentShape(Rectangle())
                        .gesture(DragGesture().updating($drag) { value, state, _ in state = value.translation }
                            .onEnded { value in
                                clamp(zoom, CGSize(width: offset.width + value.translation.width / side,
                                                   height: offset.height + value.translation.height / side))
                            })
                        .simultaneousGesture(MagnificationGesture().updating($pinch) { value, state, _ in state = value }
                            .onEnded { clamp(zoom * $0, offset) })
                }.aspectRatio(1, contentMode: .fit)
                Text("Drag to position · Pinch to zoom").font(.footnote)
                Slider(value: Binding(get: { zoom }, set: { clamp($0, offset) }), in: 1...5).accessibilityLabel("Zoom")
                Button("Reset") { clamp(1, .zero) }
            }.padding().navigationTitle("Adjust image").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Use photo") { export() } }
            }
        }
    }

    private func export() {
        let side = max(1, min(1536, floor(min(image.size.width, image.size.height) * image.scale / zoom)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let square = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        let frame = bounds(zoom, offset).applying(CGAffineTransform(scaleX: side, y: side))
        save(square.jpegData(withCompressionQuality: 0.85) { _ in image.draw(in: frame) })
        dismiss()
    }
}
