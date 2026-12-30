import SwiftUI

struct CrateOpenView: View {
    var sleeves: [SleeveArt]
    var reduceMotion: Bool
    var sleevesHidden: Bool
    var onRiseFinished: () -> Void
    var onSkip: () -> Void

    @State private var phase: Phase = .closed
    @State private var finished = false

    private enum Phase {
        case closed, rising
    }

    var body: some View {
        ZStack {
            RecordCrateBack()
                .offset(y: phase == .rising ? 18 : 8)

            peekingSleeves
                .offset(y: phase == .closed ? -8 : -92)
                .opacity(sleevesHidden ? 0 : 1)

            RecordCrateFace(stamped: true)
                .offset(y: phase == .rising ? 18 : 8)

            VStack(spacing: 6) {
                Spacer()
                Text("Dig deeper")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Palette.ivory)
                Text("Tap to dig")
                    .font(.subheadline)
                    .foregroundStyle(Palette.ivoryMuted)
            }
            .padding(.bottom, 8)
            .opacity(phase == .closed ? 1 : 0)
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { handleTap() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Closed crate")
        .accessibilityHint("Opens today’s crate")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { handleTap() }
        .accessibilityIdentifier("closedCrate")
    }

    private var peekingSleeves: some View {
        let shown = Array(sleeves.prefix(4))
        return ZStack {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, sleeve in
                SleeveMedia(sleeve: sleeve)
                    .frame(width: 168, height: 168)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(Color.white.opacity(0.16), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.45), radius: 6, y: 3)
                    .rotationEffect(.degrees(Double(index) * -6 + 8))
                    .offset(x: CGFloat(index) * -26 + 22, y: CGFloat(index) * 8)
                    .zIndex(Double(shown.count - index))
            }
        }
        .offset(y: -86)
    }

    private func handleTap() {
        guard !finished else { return }
        if phase != .closed {
            finished = true
            onSkip()
            return
        }
        startOpen()
    }

    private func startOpen() {
        if reduceMotion {
            finished = true
            onSkip()
            return
        }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
            phase = .rising
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            guard !finished, phase == .rising else { return }
            finished = true
            onRiseFinished()
        }
    }
}

struct RecordCrateBack: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color(red: 0.14, green: 0.10, blue: 0.08))
            .frame(width: 300, height: 176)
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.black.opacity(0.35), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.35), radius: 10, y: 8)
    }
}

struct RecordCrateFace: View {
    var stamped: Bool

    var body: some View {
        ZStack {
            crateSide
                .offset(x: 12, y: 10)
            VStack(spacing: 0) {
                lip
                front
            }
        }
        .frame(width: 300, height: 196)
        .shadow(color: .black.opacity(0.55), radius: 26, y: 18)
    }

    private var crateSide: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [
                        Color(red: 0.28, green: 0.20, blue: 0.14),
                        Color(red: 0.16, green: 0.11, blue: 0.08)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: 300, height: 180)
    }

    private var lip: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [
                        Color(red: 0.52, green: 0.38, blue: 0.26),
                        Color(red: 0.30, green: 0.21, blue: 0.14)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 300, height: 18)
            .overlay(alignment: .top) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Palette.ivory.opacity(0.18), lineWidth: 1)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.black.opacity(0.45)).frame(height: 3)
            }
            .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
    }

    private var front: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(red: 0.12, green: 0.09, blue: 0.07))

            VStack(spacing: 7) {
                ForEach(0..<5, id: \.self) { index in
                    slat(index: index)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)

            HStack {
                handle
                Spacer()
                handle
            }
            .padding(.horizontal, 20)

            if stamped {
                digStamp
            }
        }
        .frame(width: 300, height: 174)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [Palette.ivory.opacity(0.22), Color.black.opacity(0.35)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1.5
                )
        )
        .overlay { WoodGrain().clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)) }
    }

    private func slat(index: Int) -> some View {
        let tone = 0.36 + Double(index % 2) * 0.05
        return RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [
                        Color(red: tone + 0.14, green: tone * 0.74, blue: tone * 0.48),
                        Color(red: tone, green: tone * 0.66, blue: tone * 0.42),
                        Color(red: tone - 0.06, green: tone * 0.58, blue: tone * 0.36)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(height: 24)
            .overlay(alignment: .top) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(Palette.ivory.opacity(0.16), lineWidth: 1)
                    .padding(.bottom, 18)
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.black.opacity(0.42))
                    .frame(height: 2)
                    .padding(.horizontal, 4)
            }
            .shadow(color: .black.opacity(0.55), radius: 2, y: 3)
    }

    private var handle: some View {
        Capsule()
            .fill(Color.black.opacity(0.62))
            .frame(width: 28, height: 54)
            .overlay(
                Capsule()
                    .stroke(Palette.ivory.opacity(0.2), lineWidth: 1)
            )
            .overlay(
                Capsule()
                    .fill(Color(red: 0.08, green: 0.07, blue: 0.06))
                    .padding(5)
            )
            .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
    }

    private var digStamp: some View {
        ZStack {
            Text("dig")
                .font(.system(size: 46, weight: .heavy, design: .serif))
                .foregroundStyle(Color.black.opacity(0.72))
                .offset(x: 1.2, y: 1.8)
            Text("dig")
                .font(.system(size: 46, weight: .heavy, design: .serif))
                .foregroundStyle(Color(red: 0.96, green: 0.90, blue: 0.74))
            Text("dig")
                .font(.system(size: 46, weight: .heavy, design: .serif))
                .foregroundStyle(Color(red: 0.18, green: 0.10, blue: 0.06).opacity(0.35))
                .offset(y: 0.6)
        }
        .accessibilityHidden(true)
    }
}

private struct WoodGrain: View {
    var body: some View {
        Canvas { context, size in
            for index in 0..<18 {
                var path = Path()
                let y = CGFloat(index) * (size.height / 17)
                path.move(to: CGPoint(x: 0, y: y))
                var x: CGFloat = 0
                while x <= size.width {
                    let wobble = sin((x / 28) + CGFloat(index) * 0.7) * 1.6
                    path.addLine(to: CGPoint(x: x, y: y + wobble))
                    x += 8
                }
                context.stroke(path, with: .color(Color.black.opacity(index.isMultiple(of: 2) ? 0.12 : 0.06)), lineWidth: 1)
            }
        }
        .allowsHitTesting(false)
        .opacity(0.9)
    }
}
