import SwiftUI

struct BlurredArtworkBackground: View {
    var sleeve: SleeveArt?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Palette.charcoal
                RadialGradient(
                    colors: [Palette.warmHighlight.opacity(0.14), Palette.charcoal.opacity(0)],
                    center: .top,
                    startRadius: 16,
                    endRadius: 380
                )
                if let sleeve {
                    SleeveMedia(sleeve: sleeve)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .blur(radius: 56)
                        .scaleEffect(1.22)
                        .opacity(0.92)
                }
                LinearGradient(
                    colors: [
                        Palette.charcoal.opacity(0.18),
                        Palette.charcoal.opacity(0.52),
                        Palette.charcoal
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

struct VinylDisc: View {
    var label: Color
    var spinning: Bool
    var rimGlow: Double = 0.5
    @State private var frozenAngle = 0.0
    @State private var spinStartedAt: Date?

    var body: some View {
        TimelineView(.animation(minimumInterval: spinning ? 1.0 / 30.0 : 10, paused: !spinning)) { context in
            disc
                .rotationEffect(.degrees(angle(at: context.date)))
        }
        .onChange(of: spinning) { _, playing in
            if playing {
                spinStartedAt = Date()
            } else if let spinStartedAt {
                frozenAngle += Date().timeIntervalSince(spinStartedAt) * 48
                self.spinStartedAt = nil
            }
        }
        .onAppear {
            if spinning { spinStartedAt = Date() }
        }
    }

    private var disc: some View {
        ZStack {
            Circle().fill(Color.black)
            ForEach(0..<8, id: \.self) { ring in
                Circle()
                    .stroke(Color.white.opacity(0.09), lineWidth: 1)
                    .padding(CGFloat(8 + ring * 8))
            }
            Circle()
                .stroke(
                    LinearGradient(
                        colors: [
                            Palette.ivory.opacity(0.35 + rimGlow * 0.5),
                            Palette.sage.opacity(0.4 + rimGlow * 0.35),
                            Palette.warmHighlight.opacity(0.45 + rimGlow * 0.45)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 2.4 + rimGlow * 1.6
                )
                .padding(6)
                .shadow(color: Palette.warmHighlight.opacity(0.2 + rimGlow * 0.55), radius: 6 + rimGlow * 10)
                .shadow(color: Palette.sage.opacity(0.16 + rimGlow * 0.3), radius: 10 + rimGlow * 8)
            Circle()
                .fill(label)
                .padding(54)
            Circle()
                .fill(Palette.charcoal)
                .frame(width: 14, height: 14)
        }
    }

    private func angle(at date: Date) -> Double {
        guard spinning, let spinStartedAt else { return frozenAngle }
        return frozenAngle + date.timeIntervalSince(spinStartedAt) * 48
    }
}

struct RecordSleeveView: View {
    var sleeve: SleeveArt
    var title: String
    var artistName: String
    var genre: String
    var explicit: Bool
    var progress: Double
    var isPlaying: Bool
    /// 0 keeps the vinyl mostly tucked. 1 slides it out as far as the container allows.
    var vinylReveal: CGFloat
    var stampOpacity: Double
    var showsChrome: Bool
    var scrubEnabled: Bool
    var cornerRadius: CGFloat = 22
    var onArtistTap: (() -> Void)?
    var onScrub: ((Double, Bool) -> Void)?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width - 36, geo.size.height)
            let vinylSize = side * 0.90
            let tucked = max(0, side - vinylSize + 8)
            let full = max(tucked, geo.size.width - vinylSize - 2)
            let offset = tucked + (full - tucked) * min(1, max(0, vinylReveal))
            ZStack(alignment: .leading) {
                VinylDisc(label: Color(red: 0.42, green: 0.28, blue: 0.18), spinning: isPlaying && showsChrome, rimGlow: 0.5)
                    .frame(width: vinylSize, height: vinylSize)
                    .offset(x: offset)
                    .opacity(showsChrome ? 0.98 : 0)
                    .accessibilityHidden(true)

                sleeve(side: side)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
        }
        .aspectRatio(0.92, contentMode: .fit)
    }

    private func sleeve(side: CGFloat) -> some View {
        let accessibility = dynamicTypeSize.isAccessibilitySize
        return ZStack(alignment: .bottomLeading) {
            SleeveMedia(sleeve: sleeve)

            if showsChrome {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.12), .black.opacity(0.78)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: accessibility ? 4 : 8) {
                    Spacer(minLength: 0)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(title)
                            .font(.title.weight(.bold))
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
                    HStack(spacing: 8) {
                        Button {
                            onArtistTap?()
                        } label: {
                            Text(artistName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Palette.ivory)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Artist \(artistName)")
                        .accessibilityHint("Opens the artist profile")
                        .accessibilityAddTraits(.isButton)
                        Text(genre)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .overlay(Capsule().stroke(Palette.ivory.opacity(0.45), lineWidth: 1))
                            .foregroundStyle(Palette.ivory)
                            .lineLimit(1)
                    }
                }
                .padding(accessibility ? 12 : 18)
                .padding(.bottom, accessibility ? 8 : 12)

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
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .glassRim(in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), glow: 0.5)
        .shadow(color: .black.opacity(0.45), radius: 24, y: 16)
    }

    private var progressLine: some View {
        GeometryReader { geo in
            let inset: CGFloat = 16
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
            .padding(.bottom, 11)
            .contentShape(Rectangle())
            .highPriorityGesture(scrubEnabled ? scrubGesture(width: trackWidth, inset: inset) : nil)
        }
        .frame(height: 32)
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

struct SleeveMedia: View {
    var sleeve: SleeveArt

    var body: some View {
        Group {
            if let name = sleeve.imageName, let image = MediaLibrary.artwork(named: name) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .overlay {
                        if sleeve.profileStyled {
                            LinearGradient(
                                colors: [.black.opacity(0.08), .clear, .black.opacity(0.28)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        }
                    }
            } else {
                BrandedPlaceholderSleeve(seed: sleeve.seed, monogram: sleeve.monogram)
            }
        }
    }
}

enum StableSeed {
    static func hash(_ string: String) -> UInt64 {
        var hash: UInt64 = 5381
        for byte in string.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return hash == 0 ? 0x9E3779B97F4A7C15 : hash
    }
}

struct BrandedPlaceholderSleeve: View {
    var seed: String
    var monogram: String

    var body: some View {
        let hash = StableSeed.hash(seed)
        let palette = Self.palette(hash)
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(palette.background))
            let motif = Int(hash % 5)
            switch motif {
            case 0:
                drawRings(context: &context, size: size, hash: hash, palette: palette)
            case 1:
                drawBars(context: &context, size: size, hash: hash, palette: palette)
            case 2:
                drawArcs(context: &context, size: size, hash: hash, palette: palette)
            case 3:
                drawGrid(context: &context, size: size, hash: hash, palette: palette)
            default:
                drawWaves(context: &context, size: size, hash: hash, palette: palette)
            }
        }
        .overlay {
            Text(monogram.isEmpty ? "UD" : monogram)
                .font(.system(size: 42, weight: .bold, design: .serif))
                .foregroundStyle(Palette.ivory)
                .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
        }
        .accessibilityHidden(true)
    }

    private struct Swatch {
        var background: Color
        var primary: Color
        var secondary: Color
    }

    private static func palette(_ hash: UInt64) -> Swatch {
        let backgrounds = [
            Color(red: 0.10, green: 0.11, blue: 0.10),
            Color(red: 0.16, green: 0.14, blue: 0.12),
            Color(red: 0.12, green: 0.15, blue: 0.13),
            Color(red: 0.18, green: 0.16, blue: 0.12)
        ]
        let accents = [
            Palette.warmHighlight,
            Palette.ivory,
            Color(red: 0.72, green: 0.62, blue: 0.42),
            Color(red: 0.55, green: 0.62, blue: 0.48)
        ]
        return Swatch(
            background: backgrounds[Int(hash % 4)],
            primary: accents[Int((hash >> 3) % 4)],
            secondary: accents[Int((hash >> 7) % 4)]
        )
    }

    private func drawRings(context: inout GraphicsContext, size: CGSize, hash: UInt64, palette: Swatch) {
        let cx = size.width * (0.42 + CGFloat((hash >> 11) % 20) / 100)
        let cy = size.height * (0.34 + CGFloat((hash >> 15) % 16) / 100)
        for index in 0..<4 {
            let radius = size.width * (0.16 + CGFloat(index) * 0.09)
            let rect = CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)
            context.stroke(Path(ellipseIn: rect), with: .color((index.isMultiple(of: 2) ? palette.primary : palette.secondary).opacity(0.85)), lineWidth: index == 0 ? 8 : 2)
        }
    }

    private func drawBars(context: inout GraphicsContext, size: CGSize, hash: UInt64, palette: Swatch) {
        let count = 5 + Int(hash % 4)
        let gap = size.width / CGFloat(count + 1)
        for index in 0..<count {
            let height = size.height * (0.22 + CGFloat((hash >> (index + 2)) % 40) / 100)
            let rect = CGRect(x: gap * CGFloat(index + 1) - 7, y: size.height * 0.18, width: 10, height: height)
            context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color((index.isMultiple(of: 2) ? palette.primary : palette.secondary).opacity(0.8)))
        }
    }

    private func drawArcs(context: inout GraphicsContext, size: CGSize, hash: UInt64, palette: Swatch) {
        for index in 0..<3 {
            var path = Path()
            let y = size.height * (0.28 + CGFloat(index) * 0.16)
            path.move(to: CGPoint(x: size.width * 0.08, y: y))
            path.addQuadCurve(
                to: CGPoint(x: size.width * 0.92, y: y + CGFloat((hash >> (index * 3)) % 30) - 12),
                control: CGPoint(x: size.width * 0.5, y: y - 36 - CGFloat(index * 8))
            )
            context.stroke(path, with: .color((index == 1 ? palette.primary : palette.secondary).opacity(0.9)), lineWidth: index == 1 ? 8 : 3)
        }
    }

    private func drawGrid(context: inout GraphicsContext, size: CGSize, hash: UInt64, palette: Swatch) {
        let step = size.width / 6
        for index in 1..<6 {
            var vertical = Path()
            vertical.move(to: CGPoint(x: step * CGFloat(index), y: size.height * 0.12))
            vertical.addLine(to: CGPoint(x: step * CGFloat(index), y: size.height * 0.62))
            context.stroke(vertical, with: .color(palette.secondary.opacity(0.35)), lineWidth: 1)
        }
        let mark = CGRect(
            x: step * CGFloat(1 + hash % 3),
            y: step * CGFloat(1 + (hash >> 5) % 2),
            width: step * 1.6,
            height: step * 1.6
        )
        context.stroke(Path(ellipseIn: mark), with: .color(palette.primary.opacity(0.95)), lineWidth: 7)
    }

    private func drawWaves(context: inout GraphicsContext, size: CGSize, hash: UInt64, palette: Swatch) {
        for band in 0..<4 {
            var path = Path()
            let base = size.height * (0.22 + CGFloat(band) * 0.1)
            path.move(to: CGPoint(x: 0, y: base))
            var x: CGFloat = 0
            while x <= size.width {
                let wobble = sin((x / 28) + CGFloat(band) + CGFloat(hash % 9)) * (8 + CGFloat(band * 2))
                path.addLine(to: CGPoint(x: x, y: base + wobble))
                x += 6
            }
            context.stroke(path, with: .color((band.isMultiple(of: 2) ? palette.primary : palette.secondary).opacity(0.8)), lineWidth: band == 1 ? 5 : 2)
        }
    }
}
