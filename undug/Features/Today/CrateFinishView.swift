import SwiftUI

struct CrateFinishView: View {
    var sleeves: [SleeveArt]
    var reduceMotion: Bool
    var onFinished: () -> Void

    @State private var stacked = false
    @State private var started = false
    @State private var finished = false

    var body: some View {
        ZStack {
            RecordCrateBack()
                .offset(y: 8)
            sleeveStack
                .offset(y: stacked ? 18 : -150)
                .scaleEffect(stacked ? 0.78 : 1)
                .opacity(stacked ? 0 : 1)
            RecordCrateFace(stamped: true)
                .offset(y: 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { finish(skipped: true) }
        .onAppear { start() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Crate finished")
        .accessibilityHint("Shows today’s dug and skipped records")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { finish(skipped: true) }
        .accessibilityIdentifier("crateFinish")
    }

    private var sleeveStack: some View {
        let shown = Array(sleeves.prefix(3))
        return ZStack {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, sleeve in
                SleeveMedia(sleeve: sleeve)
                    .frame(width: 168, height: 168)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(Color.white.opacity(0.16), lineWidth: 1)
                    )
                    .rotationEffect(.degrees(stacked ? 0 : Double(index) * -5 + 4))
                    .offset(x: stacked ? 0 : CGFloat(index) * -16, y: stacked ? CGFloat(index) * 4 : CGFloat(index) * -10)
                    .zIndex(Double(shown.count - index))
            }
        }
    }

    private func start() {
        guard !started else { return }
        started = true
        if reduceMotion {
            stacked = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
                finish(skipped: false)
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            guard !finished else { return }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                stacked = true
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.52) {
            guard !finished else { return }
            Haptics.thump()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.86) {
            finish(skipped: false)
        }
    }

    private func finish(skipped: Bool) {
        guard !finished else { return }
        finished = true
        if skipped { Haptics.thump() }
        onFinished()
    }
}
