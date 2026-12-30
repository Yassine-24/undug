import SwiftUI

struct BlurredArtworkBackground: View {
    var sleeve: SleeveArt?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Palette.charcoal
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
                .stroke(Palette.chartreuse.opacity(0.9), lineWidth: 3)
                .padding(6)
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
    var vinylReveal: CGFloat
    var stampOpacity: Double
    var showsChrome: Bool
    var scrubEnabled: Bool
    var cornerRadius: CGFloat = 22
    var onArtistTap: (() -> Void)?
    var onScrub: ((Double, Bool) -> Void)?

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack(alignment: .leading) {
                VinylDisc(label: Color(red: 0.42, green: 0.28, blue: 0.18), spinning: isPlaying && showsChrome)
                    .frame(width: side * 0.94, height: side * 0.94)
                    .offset(x: side * (0.28 + 0.28 * vinylReveal))
                    .opacity(showsChrome ? 0.98 : 0)

                sleeve(side: side)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(0.92, contentMode: .fit)
    }

    private func sleeve(side: CGFloat) -> some View {
        ZStack(alignment: .bottomLeading) {
            // Media well: a looping video can replace this artwork later.
            SleeveMedia(sleeve: sleeve)

            if showsChrome {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.12), .black.opacity(0.74)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        WordmarkView(light: true, height: 16)
                        Spacer()
                    }
                    Spacer()
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(title)
                            .font(.system(size: 32, weight: .bold))
                            .foregroundStyle(Palette.ivory)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                        if explicit {
                            Text("E")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Palette.ivory.opacity(0.7), lineWidth: 1))
                                .foregroundStyle(Palette.ivory)
                        }
                    }
                    HStack(spacing: 8) {
                        Button {
                            onArtistTap?()
                        } label: {
                            Text(artistName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Palette.ivory.opacity(0.92))
                        }
                        .buttonStyle(.plain)
                        Text(genre)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .overlay(Capsule().stroke(Palette.ivory.opacity(0.45), lineWidth: 1))
                            .foregroundStyle(Palette.ivory)
                    }
                }
                .padding(18)
                .padding(.bottom, 12)

                progressLine
            }

            if stampOpacity > 0.02 {
                Text("DUG")
                    .font(.system(size: 40, weight: .black, design: .rounded))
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
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Color.white.opacity(0.1), lineWidth: 1)
        )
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

struct BrandedPlaceholderSleeve: View {
    var seed: String
    var monogram: String

    var body: some View {
        let shift = Double(abs(seed.hashValue % 40))
        ZStack {
            Palette.charcoal
            LinearGradient(
                colors: [
                    Color(red: 0.18, green: 0.20, blue: 0.16),
                    Palette.charcoal,
                    Color(red: 0.12, green: 0.13, blue: 0.11)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .stroke(Palette.chartreuse.opacity(0.85), lineWidth: 10)
                .frame(width: 168, height: 168)
                .offset(x: 36 + shift * 0.4, y: -36)
            Circle()
                .stroke(Palette.ivory.opacity(0.18), lineWidth: 1)
                .frame(width: 210, height: 210)
                .offset(x: 36 + shift * 0.4, y: -36)
            Text(monogram.isEmpty ? "UD" : monogram)
                .font(.system(size: 44, weight: .bold, design: .serif))
                .foregroundStyle(Palette.ivory)
                .offset(x: 36 + shift * 0.4, y: -36)
            VStack(alignment: .leading, spacing: 10) {
                WordmarkView(light: true, height: 18)
                Spacer()
                Text("undug sleeve")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.ivoryMuted)
                    .padding(.bottom, 108)
            }
            .padding(22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}
