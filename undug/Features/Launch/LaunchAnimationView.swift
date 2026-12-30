import SwiftUI

struct LaunchAnimationView: View {
    @Environment(AppModel.self) private var model
    var namespace: Namespace.ID
    var reduceMotion: Bool
    var holdMidFrame: Bool
    var onFinished: () -> Void

    @State private var finished = false
    @State private var presentingFullMark = false
    @State private var settling = false
    @State private var overlayOpacity = 1.0

    private let canvas = CGSize(width: 1491, height: 492)
    private let uWidth: CGFloat = 330
    private let holdElapsed: TimeInterval = 0.61
    private let fullMarkAt: TimeInterval = 0.90

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Palette.charcoal
                    .opacity(overlayOpacity)
                    .ignoresSafeArea()

                if reduceMotion {
                    fullWordmark
                        .frame(width: min(geo.size.width - 48, 280))
                        .opacity(overlayOpacity)
                } else if presentingFullMark {
                    flyingWordmark(in: geo.size)
                        .opacity(overlayOpacity)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: finished || presentingFullMark)) { context in
                        assemblingWordmark(in: geo.size, elapsed: displayElapsed(at: context.date))
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .onTapGesture { skip() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("undug")
            .accessibilityHint("Tap to skip the launch animation")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { skip() }
            .accessibilityIdentifier("launchAnimation")
        }
        .ignoresSafeArea()
        .onAppear {
            model.beginLaunchAnimation()
        }
        .task { await runLaunch() }
    }

    private var fullWordmark: some View {
        Image("WordmarkLight")
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }

    private func flyingWordmark(in size: CGSize) -> some View {
        let scale = fullMarkScale(in: size)
        let width = canvas.width * scale
        let height = canvas.height * scale
        return fullWordmark
            .frame(width: settling ? 22 * 3.2 : width, height: settling ? 22 : height)
            .matchedGeometryEffect(
                id: "headerWordmark",
                in: namespace,
                properties: .frame,
                anchor: .center,
                isSource: !settling
            )
    }

    private func assemblingWordmark(in size: CGSize, elapsed: TimeInterval) -> some View {
        let shown = revealedWidth(elapsed: elapsed)
        let startScale = min((size.width * 0.78) / uWidth, (size.height * 0.38) / 380)
        let fitShown = (size.width - 36) / max(shown, 1)
        let scale = min(startScale, fitShown)
        let drawn = CGSize(width: canvas.width * scale, height: canvas.height * scale)
        let visibleWidth = shown * scale
        let x = (size.width - visibleWidth) / 2
        let disc = discProgress(elapsed: elapsed)

        return ZStack(alignment: .topLeading) {
            layer("LaunchU", scale: scale)
            layer("LaunchDisc", scale: scale)
                .offset(y: (1 - disc) * drawn.height * 0.42)
                .opacity(disc)
            layer("LaunchN", scale: scale).opacity(letterOpacity(0, elapsed: elapsed))
            layer("LaunchD", scale: scale).opacity(letterOpacity(1, elapsed: elapsed))
            layer("LaunchU2", scale: scale).opacity(letterOpacity(2, elapsed: elapsed))
            layer("LaunchG", scale: scale).opacity(letterOpacity(3, elapsed: elapsed))
        }
        .frame(width: drawn.width, height: drawn.height, alignment: .topLeading)
        .offset(x: x, y: (size.height - drawn.height) / 2)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func fullMarkScale(in size: CGSize) -> CGFloat {
        let startScale = min((size.width * 0.78) / uWidth, (size.height * 0.38) / 380)
        let fitShown = (size.width - 36) / canvas.width
        return min(startScale, fitShown)
    }

    private func revealedWidth(elapsed: TimeInterval) -> CGFloat {
        switch revealedCount(elapsed: elapsed) {
        case 0: return uWidth
        case 1: return 613
        case 2: return 905
        case 3: return 1210
        default: return canvas.width
        }
    }

    private func revealedCount(elapsed: TimeInterval) -> Int {
        var count = 0
        for index in 0..<4 where elapsed >= letterStart(index) {
            count = index + 1
        }
        return count
    }

    private func letterStart(_ index: Int) -> TimeInterval {
        0.40 + Double(index) * 0.12
    }

    private func letterOpacity(_ index: Int, elapsed: TimeInterval) -> Double {
        min(1, max(0, (elapsed - letterStart(index)) / 0.08))
    }

    private func discProgress(elapsed: TimeInterval) -> CGFloat {
        let t = min(1, max(0, (elapsed - 0.06) / 0.28))
        return CGFloat(t * t * (3 - 2 * t))
    }

    private func layer(_ name: String, scale: CGFloat) -> some View {
        Image(name)
            .resizable()
            .frame(width: canvas.width * scale, height: canvas.height * scale)
    }

    private func displayElapsed(at date: Date) -> TimeInterval {
        let elapsed = model.launchElapsed(at: date)
        if holdMidFrame { return min(elapsed, holdElapsed) }
        return elapsed
    }

    private func skip() {
        guard !finished, !holdMidFrame else { return }
        model.skipLaunchAnimation()
    }

    private func runLaunch() async {
        model.beginLaunchAnimation()
        if holdMidFrame { return }

        if reduceMotion {
            try? await Task.sleep(for: .milliseconds(260))
            guard !finished else { return }
            withAnimation(.easeOut(duration: 0.18)) { overlayOpacity = 0 }
            try? await Task.sleep(for: .milliseconds(180))
            finish()
            return
        }

        while !Task.isCancelled && !finished && model.launchSkipAt == nil && model.launchElapsed() < fullMarkAt {
            try? await Task.sleep(for: .milliseconds(16))
        }
        guard !finished else { return }

        presentingFullMark = true
        model.presentLaunchWordmark()
        try? await Task.sleep(for: .milliseconds(48))
        guard !finished else { return }

        let skipping = model.launchSkipAt != nil
        withAnimation(skipping ? .easeOut(duration: 0.22) : .spring(response: 0.34, dampingFraction: 0.9)) {
            settling = true
            model.landLaunchWordmark()
        }

        let settleMs = skipping ? 220 : 340
        let started = Date()
        while !Task.isCancelled && !finished && Date().timeIntervalSince(started) < Double(settleMs) / 1000 {
            if model.launchSkipAt != nil && !skipping { break }
            try? await Task.sleep(for: .milliseconds(16))
        }
        guard !finished else { return }

        withAnimation(.easeOut(duration: 0.12)) { overlayOpacity = 0 }
        try? await Task.sleep(for: .milliseconds(120))
        finish()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        onFinished()
    }
}
