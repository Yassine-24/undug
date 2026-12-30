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
            peekingSleeves
                .offset(y: phase == .closed ? 28 : -86)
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
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(Color.white.opacity(0.16), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
                    .rotationEffect(.degrees(Double(index) * -4.5 + 6))
                    .offset(x: CGFloat(index) * -22 + 28, y: CGFloat(index) * 4)
                    .zIndex(Double(shown.count - index))
            }
        }
        .offset(y: -78)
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

struct RecordCrateFace: View {
    var stamped: Bool

    var body: some View {
        ZStack {
            crateSide
                .offset(x: 10, y: 8)
            VStack(spacing: 0) {
                lip
                front
            }
        }
        .frame(width: 292, height: 188)
        .shadow(color: .black.opacity(0.5), radius: 24, y: 16)
    }

    private var crateSide: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Color(red: 0.22, green: 0.16, blue: 0.12))
            .frame(width: 292, height: 176)
    }

    private var lip: some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [
                        Color(red: 0.46, green: 0.34, blue: 0.24),
                        Color(red: 0.32, green: 0.23, blue: 0.16)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 292, height: 16)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.black.opacity(0.35)).frame(height: 2)
            }
    }

    private var front: some View {
        ZStack {
            VStack(spacing: 5) {
                ForEach(0..<5, id: \.self) { index in
                    slat(index: index)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)

            HStack {
                handle
                Spacer()
                handle
            }
            .padding(.horizontal, 18)

            if stamped {
                digStamp
            }
        }
        .frame(width: 292, height: 168)
        .background(Color(red: 0.16, green: 0.12, blue: 0.09))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(Palette.ivory.opacity(0.12), lineWidth: 1)
        )
        .overlay { WoodGrain().clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous)) }
    }

    private func slat(index: Int) -> some View {
        let tone = 0.34 + Double(index % 2) * 0.05
        return RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [
                        Color(red: tone + 0.10, green: tone * 0.72, blue: tone * 0.48),
                        Color(red: tone, green: tone * 0.68, blue: tone * 0.44)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(height: 24)
            .overlay(alignment: .top) {
                Rectangle().fill(Palette.ivory.opacity(0.10)).frame(height: 1)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.black.opacity(0.28)).frame(height: 1)
            }
    }

    private var handle: some View {
        Capsule()
            .fill(Color.black.opacity(0.55))
            .frame(width: 28, height: 54)
            .overlay(
                Capsule()
                    .stroke(Palette.ivory.opacity(0.16), lineWidth: 1)
            )
            .overlay(
                Capsule()
                    .fill(Color(red: 0.10, green: 0.09, blue: 0.08))
                    .padding(5)
            )
    }

    private var digStamp: some View {
        ZStack {
            Text("dig")
                .font(.system(size: 44, weight: .heavy, design: .serif))
                .foregroundStyle(Color(red: 0.14, green: 0.08, blue: 0.05).opacity(0.96))
                .offset(x: 0.8, y: 1.4)
            Text("dig")
                .font(.system(size: 44, weight: .heavy, design: .serif))
                .foregroundStyle(Color(red: 0.42, green: 0.28, blue: 0.16).opacity(0.55))
                .offset(y: -0.6)
            Text("dig")
                .font(.system(size: 44, weight: .heavy, design: .serif))
                .foregroundStyle(Palette.ivory.opacity(0.16))
                .offset(x: -0.6, y: -1.1)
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
                context.stroke(path, with: .color(Color.black.opacity(index.isMultiple(of: 2) ? 0.10 : 0.05)), lineWidth: 1)
            }
        }
        .allowsHitTesting(false)
        .opacity(0.9)
    }
}
