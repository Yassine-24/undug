import SwiftUI
import UIKit

struct TallSleeveView: View {
    var sleeve: SleeveArt
    var title: String
    var artistName: String
    var genre: String
    var releaseLabel: String?
    var explicit: Bool
    var progress: Double
    var isPlaying: Bool
    /// 0 keeps the vinyl tucked with only the rim showing. 1 slides it fully out above the sleeve.
    var vinylReveal: CGFloat
    var stampOpacity: Double
    var showsChrome: Bool
    var scrubEnabled: Bool
    var cornerRadius: CGFloat = 28
    var onArtistTap: (() -> Void)?
    var onScrub: ((Double, Bool) -> Void)?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        GeometryReader { geo in
            let vinylSize = geo.size.width * 0.90
            let reveal = min(1, max(0, vinylReveal))
            let tuckedPeek: CGFloat = 16
            let playingPeek: CGFloat = 46
            let fullPeek = vinylSize - 6
            let peek: CGFloat = {
                if reveal <= 0.55 {
                    return tuckedPeek + (playingPeek - tuckedPeek) * (reveal / 0.55)
                }
                return playingPeek + (fullPeek - playingPeek) * ((reveal - 0.55) / 0.45)
            }()

            ZStack(alignment: .top) {
                VinylDisc(label: Color(red: 0.42, green: 0.28, blue: 0.18), spinning: isPlaying && showsChrome)
                    .frame(width: vinylSize, height: vinylSize)
                    .offset(y: -peek)
                    .opacity(showsChrome ? 0.98 : 0)
                    .accessibilityHidden(true)

                card(size: geo.size)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .aspectRatio(3.0 / 4.0, contentMode: .fit)
    }

    private func card(size: CGSize) -> some View {
        let accessibility = dynamicTypeSize.isAccessibilitySize
        let image = sleeve.imageName.flatMap { MediaLibrary.artwork(named: $0) }
        let photoLayout = usesPhotoLayout(image: image)

        return ZStack(alignment: .bottomLeading) {
            if photoLayout, let image {
                TopAnchoredPhoto(image: image)
                LinearGradient(
                    colors: [.clear, .black.opacity(0.18), .black.opacity(0.78)],
                    startPoint: .center,
                    endPoint: .bottom
                )
            } else {
                coverLayout(size: size, image: image)
            }

            if showsChrome {
                metadata(accessibility: accessibility)
                progressLine
            }

            if stampOpacity > 0.02 {
                Text("DUG")
                    .font(.system(size: accessibility ? 28 : 40, weight: .black, design: .rounded))
                    .tracking(3)
                    .foregroundStyle(Palette.chartreuse)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(Palette.chartreuse, lineWidth: 4)
                    )
                    .rotationEffect(.degrees(-16))
                    .opacity(stampOpacity)
                    .padding(22)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Color.white.opacity(0.1), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 24, y: 16)
    }

    private func usesPhotoLayout(image: UIImage?) -> Bool {
        guard sleeve.profileStyled, let image else { return false }
        return !PhotoFit.usesCoverFallback(pixelSize: PhotoFit.pixelSize(of: image))
    }

    private func coverLayout(size: CGSize, image: UIImage?) -> some View {
        let tones = CoverTone.tones(for: sleeve, image: image)
        let artHeight = coverHeight(for: image, width: size.width)
        return VStack(spacing: 0) {
            coverArt(image: image)
                .frame(width: size.width, height: artHeight)
                .clipped()
            LinearGradient(
                colors: [tones.top, tones.bottom],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    /// Square covers stay square. A wide fallback photo stays uncropped and full width.
    private func coverHeight(for image: UIImage?, width: CGFloat) -> CGFloat {
        guard let image, image.size.width > 0 else { return width }
        let aspect = image.size.width / image.size.height
        if aspect >= PhotoFit.extremelyWideAspect {
            return width / aspect
        }
        return width
    }

    @ViewBuilder
    private func coverArt(image: UIImage?) -> some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.charcoal)
        } else {
            BrandedPlaceholderSleeve(seed: sleeve.seed, monogram: sleeve.monogram)
        }
    }

    private func metadata(accessibility: Bool) -> some View {
        VStack(alignment: .leading, spacing: accessibility ? 4 : 8) {
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(Palette.ivory)
                    .lineLimit(accessibility ? 3 : 2)
                    .minimumScaleFactor(0.7)
                if explicit {
                    Text("E")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Palette.ivory.opacity(0.7), lineWidth: 1))
                        .foregroundStyle(Palette.ivory)
                        .accessibilityLabel("Explicit")
                }
            }
            Button {
                onArtistTap?()
            } label: {
                Text(artistName)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Palette.ivory)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Artist \(artistName)")
            .accessibilityHint("Opens the artist profile")

            HStack(spacing: 8) {
                Text(genre)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .overlay(Capsule().stroke(Palette.ivory.opacity(0.45), lineWidth: 1))
                    .foregroundStyle(Palette.ivory)
                    .lineLimit(1)
                if let releaseLabel {
                    Text(releaseLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Palette.ivory.opacity(0.82))
                        .lineLimit(1)
                        .accessibilityLabel(releaseLabel)
                }
            }
        }
        .padding(.horizontal, accessibility ? 14 : 20)
        .padding(.bottom, accessibility ? 28 : 34)
    }

    private var progressLine: some View {
        GeometryReader { geo in
            let inset: CGFloat = 18
            let trackWidth = max(1, geo.size.width - inset * 2)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.18))
                Capsule()
                    .fill(Palette.chartreuse)
                    .frame(width: max(4, trackWidth * progress))
            }
            .frame(width: trackWidth, height: 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.horizontal, inset)
            .padding(.bottom, 14)
            .contentShape(Rectangle())
            .highPriorityGesture(scrubEnabled ? scrubGesture(width: trackWidth, inset: inset) : nil)
        }
        .frame(height: 36)
        .accessibilityLabel("Clip progress")
        .accessibilityValue("\(Int(progress * 100)) percent")
        .accessibilityAdjustableAction { direction in
            let step = 0.05
            switch direction {
            case .increment: onScrub?(min(1, progress + step), false)
            case .decrement: onScrub?(max(0, progress - step), false)
            @unknown default: break
            }
        }
    }

    private func scrubGesture(width: CGFloat, inset: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let next = min(1, max(0, (value.location.x - inset) / width))
                onScrub?(next, true)
            }
            .onEnded { value in
                let next = min(1, max(0, (value.location.x - inset) / width))
                onScrub?(next, false)
            }
    }
}

struct TopAnchoredPhoto: View {
    var image: UIImage

    var body: some View {
        GeometryReader { geo in
            let window = PhotoFit.cropWindow(imageSize: PhotoFit.pixelSize(of: image))
            let scale = max(
                geo.size.width / max(1, window.width * image.size.width),
                geo.size.height / max(1, window.height * image.size.height)
            )
            let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            Image(uiImage: image)
                .resizable()
                .frame(width: drawn.width, height: drawn.height)
                .offset(
                    x: -window.minX * drawn.width,
                    y: -window.minY * drawn.height
                )
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .clipped()
        }
    }
}

enum CoverTone {
    private static var cache: [String: (Color, Color)] = [:]

    static func tones(for sleeve: SleeveArt, image: UIImage?) -> (top: Color, bottom: Color) {
        let key = sleeve.imageName ?? sleeve.seed
        if let cached = cache[key] { return cached }
        let sampled = image.flatMap(sample) ?? placeholder(seed: sleeve.seed)
        cache[key] = sampled
        return sampled
    }

    private static func placeholder(seed: String) -> (Color, Color) {
        let hash = StableSeed.hash(seed)
        let top = Color(red: 0.16, green: 0.17, blue: 0.15)
        let bottom = hash.isMultiple(of: 2)
            ? Color(red: 0.10, green: 0.11, blue: 0.10)
            : Color(red: 0.18, green: 0.16, blue: 0.12)
        return (top, bottom)
    }

    private static func sample(_ image: UIImage) -> (Color, Color)? {
        guard let cgImage = image.cgImage else { return nil }
        let width = 12
        let height = 12
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        func average(rows: Range<Int>) -> Color {
            var r = 0, g = 0, b = 0, count = 0
            for y in rows {
                for x in 0..<width {
                    let i = (y * width + x) * 4
                    r += Int(pixels[i])
                    g += Int(pixels[i + 1])
                    b += Int(pixels[i + 2])
                    count += 1
                }
            }
            guard count > 0 else { return Palette.charcoal }
            return Color(
                red: Double(r) / Double(count) / 255,
                green: Double(g) / Double(count) / 255,
                blue: Double(b) / Double(count) / 255
            )
        }

        let top = average(rows: 8..<12)
        let bottom = average(rows: 0..<4)
        return (top, darkened(bottom))
    }

    private static func darkened(_ color: Color) -> Color {
        let ui = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return Color(red: r * 0.45, green: g * 0.45, blue: b * 0.45)
    }
}
