import SwiftUI

struct CrateOpenView: View {
    var artworkNames: [String]
    var reduceMotion: Bool
    var onFinished: () -> Void

    @State private var opened = false
    @State private var finished = false

    var body: some View {
        ZStack {
            Palette.charcoal.ignoresSafeArea()
            VStack(spacing: 28) {
                Spacer()
                ZStack {
                    ForEach(Array(previewArt.enumerated()), id: \.offset) { index, name in
                        SleeveMedia(artworkName: name)
                            .frame(width: 168, height: 168)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
                            )
                            .offset(y: opened ? CGFloat(-78 - index * 22) : 28)
                            .opacity(opened ? 1 : 0)
                            .scaleEffect(opened ? 1 : 0.82)
                            .rotationEffect(.degrees(opened ? Double(index - 1) * 4 : 0))
                    }

                    crateBody
                }
                .frame(height: 300)

                Text(opened ? "Today’s crate" : "Tap to dig")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.ivoryMuted)
                Spacer()
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { handleTap() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Closed crate")
        .accessibilityHint("Opens today’s crate")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { handleTap() }
        .accessibilityIdentifier("closedCrate")
    }

    private var previewArt: [String] {
        let names = artworkNames.isEmpty ? ["copper-hour"] : artworkNames
        return Array(names.prefix(3))
    }

    private var crateBody: some View {
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color(red: 62 / 255, green: 48 / 255, blue: 34 / 255))
                .frame(width: 248, height: 18)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Color.black.opacity(0.25))
                        .frame(height: 2)
                }
                .offset(y: opened ? -42 : 0)
                .opacity(opened ? 0 : 1)
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 78 / 255, green: 58 / 255, blue: 40 / 255),
                                Color(red: 48 / 255, green: 36 / 255, blue: 26 / 255)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Palette.ivory.opacity(0.14), lineWidth: 1)
                VStack(spacing: 10) {
                    HStack(spacing: 5) {
                        ForEach(0..<5, id: \.self) { _ in
                            Capsule()
                                .fill(Palette.ivory.opacity(0.16))
                                .frame(width: 18, height: 4)
                        }
                    }
                    Text("dig")
                        .font(.system(size: 44, weight: .bold, design: .serif))
                        .foregroundStyle(Palette.ivory)
                }
            }
            .frame(width: 248, height: 156)
        }
        .shadow(color: .black.opacity(0.45), radius: 22, y: 14)
        .opacity(opened && !reduceMotion ? 0.35 : 1)
    }

    private func handleTap() {
        guard !finished else { return }
        if opened {
            finish()
            return
        }
        startOpen()
    }

    private func startOpen() {
        let duration = reduceMotion ? 0.22 : 0.95
        if reduceMotion {
            withAnimation(.easeOut(duration: duration)) {
                opened = true
            }
        } else {
            withAnimation(.spring(response: 0.48, dampingFraction: 0.78)) {
                opened = true
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            finish()
        }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        onFinished()
    }
}
