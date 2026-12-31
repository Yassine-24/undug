import AVFoundation
import SwiftUI

struct ReviewQueueView: View {
    @Environment(AppModel.self) private var model
    @State private var submissions: [Submission] = []
    @State private var reports: [AdminReportDTO] = []
    @State private var section: QueueSection = .submissions
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var workingIDs: Set<String> = []

    private var pendingSubmissions: [Submission] {
        submissions.filter { $0.status == .pending }
    }

    private var openReports: [AdminReportDTO] {
        reports.filter { !$0.resolved }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                queueHeader
                Picker("Review queue", selection: $section) {
                    Text("Songs · \(pendingSubmissions.count)").tag(QueueSection.submissions)
                    Text("Reports · \(openReports.count)").tag(QueueSection.reports)
                }
                .pickerStyle(.segmented)

                if let errorMessage {
                    errorCard(errorMessage)
                }

                if loading && submissions.isEmpty && reports.isEmpty {
                    ProgressView("Loading review queue…")
                        .tint(Palette.warmHighlight)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 42)
                } else if section == .submissions {
                    if pendingSubmissions.isEmpty {
                        emptyState(
                            icon: "checkmark.seal",
                            title: "All caught up",
                            detail: "New artist submissions will show up here."
                        )
                    } else {
                        ForEach(pendingSubmissions) { submission in
                            ReviewSubmissionCard(
                                submission: submission,
                                artist: submission.artistProfile?.artist ?? model.artistsByID[submission.artistID],
                                busy: workingIDs.contains(submission.id),
                                onApprove: { note in decide(submission, approve: true, note: note) },
                                onReject: { reason in decide(submission, approve: false, note: reason) }
                            )
                        }
                    }
                } else if openReports.isEmpty {
                    emptyState(
                        icon: "flag",
                        title: "No open reports",
                        detail: "Listener reports will appear here for review."
                    )
                } else {
                    ForEach(openReports) { report in
                        reportCard(report)
                    }
                }
            }
            .padding(20)
            .padding(.bottom, 28)
        }
        .background { UndugBackground() }
        .navigationTitle("Review")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await loadQueue() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(Palette.ivory)
                }
                .accessibilityLabel("Refresh review queue")
                .disabled(loading)
            }
        }
        .task { await loadQueue() }
        .refreshable { await loadQueue() }
    }

    private var queueHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Review the crate")
                .font(.title2.weight(.bold))
                .foregroundStyle(Palette.ivory)
            Text("Listen to each submission, check its details, and handle reports from the pilot community.")
                .font(.subheadline)
                .foregroundStyle(Palette.ivoryMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func errorCard(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Palette.warmHighlight)
            VStack(alignment: .leading, spacing: 4) {
                Text("Queue couldn’t load")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.ivory)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(Palette.ivoryMuted)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Palette.charcoalSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func emptyState(icon: String, title: String, detail: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 27, weight: .medium))
                .foregroundStyle(Palette.chartreuse)
            Text(title)
                .font(.headline)
                .foregroundStyle(Palette.ivory)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(Palette.ivoryMuted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 18)
    }

    private func reportCard(_ report: AdminReportDTO) -> some View {
        let track = model.tracksByID[report.targetID]
        return VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "flag.fill")
                    .foregroundStyle(Palette.warmHighlight)
                    .frame(width: 34, height: 34)
                    .background(Palette.moss.opacity(0.35), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(report.kindTitle)
                        .font(.headline)
                        .foregroundStyle(Palette.ivory)
                    Text("Target · \(track?.title ?? report.targetID)")
                        .font(.caption)
                        .foregroundStyle(Palette.ivoryMuted)
                        .lineLimit(2)
                }
                Spacer(minLength: 6)
                Text(report.createdAt, style: .date)
                    .font(.caption2)
                    .foregroundStyle(Palette.sand)
            }
            Text(report.details.isEmpty ? "No additional details were provided." : report.details)
                .font(.subheadline)
                .foregroundStyle(Palette.ivory)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 9) {
                if track != nil {
                    Button(role: .destructive) {
                        handleReport(report, takeDown: true)
                    } label: {
                        actionLabel("Remove track", icon: "trash", busy: workingIDs.contains(report.id))
                    }
                    .disabled(workingIDs.contains(report.id))
                }
                Button {
                    handleReport(report, takeDown: false)
                } label: {
                    actionLabel("Resolve", icon: "checkmark", busy: workingIDs.contains(report.id))
                }
                .disabled(workingIDs.contains(report.id))
            }
        }
        .padding(15)
        .background(Palette.charcoalSoft.opacity(0.82), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
    }

    private func actionLabel(_ title: String, icon: String, busy: Bool) -> some View {
        HStack(spacing: 6) {
            if busy { ProgressView().controlSize(.small).tint(Palette.ivory) }
            else { Image(systemName: icon) }
            Text(busy ? "Working…" : title)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(Palette.ivory)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Palette.moss.opacity(0.32), in: Capsule())
    }

    private func loadQueue() async {
        loading = true
        errorMessage = nil
        do {
            async let fetchedSubmissions = APIClient.shared.reviewQueue()
            async let fetchedReports = APIClient.shared.reviewReports()
            let (newSubmissions, newReports) = try await (fetchedSubmissions, fetchedReports)
            submissions = newSubmissions
            reports = newReports
            Task { await model.refreshRemoteCatalog() }
        } catch {
            errorMessage = error.localizedDescription
        }
        loading = false
    }

    private func decide(_ submission: Submission, approve: Bool, note: String) {
        guard !workingIDs.contains(submission.id) else { return }
        workingIDs.insert(submission.id)
        Task {
            do {
                if approve {
                    try await APIClient.shared.approveSubmission(submission.id, note: note)
                } else {
                    try await APIClient.shared.rejectSubmission(submission.id, reason: note)
                }
                await loadQueue()
                await model.refreshRemoteCatalog()
            } catch {
                errorMessage = error.localizedDescription
            }
            workingIDs.remove(submission.id)
        }
    }

    private func handleReport(_ report: AdminReportDTO, takeDown: Bool) {
        guard !workingIDs.contains(report.id) else { return }
        workingIDs.insert(report.id)
        Task {
            do {
                if takeDown { try await APIClient.shared.takedownTrack(report.targetID) }
                try await APIClient.shared.resolveReviewReport(report.id)
                await loadQueue()
                if takeDown { await model.refreshRemoteCatalog() }
            } catch {
                errorMessage = error.localizedDescription
            }
            workingIDs.remove(report.id)
        }
    }

    private enum QueueSection {
        case submissions
        case reports
    }
}

private struct ReviewSubmissionCard: View {
    let submission: Submission
    let artist: Artist?
    let busy: Bool
    let onApprove: (String) -> Void
    let onReject: (String) -> Void
    @State private var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 12) {
                artwork
                VStack(alignment: .leading, spacing: 4) {
                    Text(submission.title)
                        .font(.headline)
                        .foregroundStyle(Palette.ivory)
                        .lineLimit(2)
                    Text("\(artist?.name ?? submission.artistID) · \(submission.primaryGenre.title)")
                        .font(.caption)
                        .foregroundStyle(Palette.ivoryMuted)
                        .lineLimit(2)
                    Text(submission.createdAt, style: .date)
                        .font(.caption2)
                        .foregroundStyle(Palette.sand)
                }
                Spacer(minLength: 0)
            }

            if let clipURL = submission.clipURL {
                ReviewAudioPreview(source: clipURL)
            } else {
                Label("Audio preview unavailable", systemImage: "waveform.slash")
                    .font(.caption)
                    .foregroundStyle(Palette.ivoryMuted)
            }

            HStack(spacing: 14) {
                if let artist {
                    NavigationLink {
                        ArtistProfileView(artist: artist)
                    } label: {
                        Label("Artist profile", systemImage: "person.crop.circle")
                    }
                    .accessibilityIdentifier("reviewArtistProfile-\(submission.id)")
                }
                if let url = externalProfileURL {
                    Link(destination: url) {
                        Label("Artist link", systemImage: "arrow.up.right.square")
                    }
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Palette.warmHighlight)

            HStack(spacing: 7) {
                metadataChip(submission.unreleased ? "Unreleased" : "Released", icon: "calendar")
                if submission.explicit { metadataChip("Explicit", icon: "e.square") }
                metadataChip(submission.rightsAttested ? "Rights attested" : "Rights missing", icon: submission.rightsAttested ? "checkmark.seal" : "exclamationmark.triangle")
            }
            .lineLimit(1)

            if let artist {
                detailRow("Location", value: artist.city)
                detailRow("Artist genres", value: artist.genres.joined(separator: ", "))
                detailRow("Bio", value: artist.bio)
            }
            if let link = submission.releaseURL, let url = URL(string: link), url.scheme == "https" {
                Link("Review release link", destination: url)
            }
            detailRow("Secondary genre", value: submission.secondaryGenre?.title ?? "")
            detailRow("Contributors", value: submission.contributors)
            detailRow("Samples", value: submission.sampleDisclosure)
            detailRow("Descriptors", value: submission.descriptors.joined(separator: ", "))
            detailRow("Planned release", value: submission.plannedReleaseDate ?? "")
            if !submission.bio.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                detailRow("Artist note", value: submission.bio)
            }

            TextField("Private reviewer note", text: $note, axis: .vertical)
                .lineLimit(2...4)
                .font(.subheadline)
                .foregroundStyle(Palette.ivory)
                .padding(12)
                .background(Palette.charcoal.opacity(0.72), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .accessibilityIdentifier("reviewerNote-\(submission.id)")

            HStack(spacing: 10) {
                Button {
                    onApprove(note.trimmingCharacters(in: .whitespacesAndNewlines))
                } label: {
                    HStack(spacing: 7) {
                        if busy { ProgressView().controlSize(.small).tint(Palette.charcoal) }
                        else { Image(systemName: "checkmark") }
                        Text(busy ? "Saving…" : "Approve")
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Palette.charcoal)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Palette.chartreuse, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .disabled(busy)

                Button(role: .destructive) {
                    onReject(note.trimmingCharacters(in: .whitespacesAndNewlines))
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "xmark")
                        Text("Reject")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.ivory)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Palette.moss.opacity(0.42), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .disabled(busy || note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.52 : 1)
            }
            if note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("Add a reason before rejecting a submission.")
                    .font(.caption2)
                    .foregroundStyle(Palette.ivoryMuted)
            }
        }
        .padding(15)
        .background(Palette.charcoalSoft.opacity(0.9), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var artwork: some View {
        Group {
            if let artworkURL = submission.artworkURL, let url = URL(string: artworkURL) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { artworkPlaceholder }
                }
            } else if let image = MediaLibrary.artwork(named: submission.artworkFileName) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                artworkPlaceholder
            }
        }
        .frame(width: 58, height: 58)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private var artworkPlaceholder: some View {
        ZStack {
            Palette.moss.opacity(0.35)
            Image(systemName: "opticaldisc")
                .font(.title3)
                .foregroundStyle(Palette.sand)
        }
    }

    private var externalProfileURL: URL? {
        guard let raw = artist?.links?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let normalized = raw.contains("://") ? raw : "https://\(raw)"
        guard let url = URL(string: normalized),
              let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
              url.host != nil else { return nil }
        return url
    }

    private func metadataChip(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.caption2.weight(.medium))
            .foregroundStyle(Palette.ivory)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Palette.moss.opacity(0.32), in: Capsule())
            .fixedSize()
    }

    @ViewBuilder
    private func detailRow(_ title: String, value: String) -> some View {
        if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text(title.uppercased())
                    .font(.caption2.weight(.bold))
                    .tracking(0.5)
                    .foregroundStyle(Palette.sand)
                Text(value)
                    .font(.subheadline)
                    .foregroundStyle(Palette.ivory)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct ReviewAudioPreview: View {
    let source: String
    @State private var player: AVPlayer?
    @State private var isPlaying = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var statusObservation: NSKeyValueObservation?
    @State private var endObserver: NSObjectProtocol?
    private let waveHeights: [CGFloat] = [8, 14, 11, 20, 13, 17, 9, 22, 14, 10, 18, 12, 7, 15, 20, 11, 8]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button(action: togglePlayback) {
                    Group {
                        if isLoading { ProgressView().tint(Palette.charcoal) }
                        else { Image(systemName: isPlaying ? "pause.fill" : "play.fill") }
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Palette.charcoal)
                    .frame(width: 38, height: 38)
                    .background(Palette.warmHighlight, in: Circle())
                }
                .disabled(isLoading)
                .accessibilityLabel(isLoading ? "Loading clip preview" : (isPlaying ? "Pause clip preview" : "Play clip preview"))

                VStack(alignment: .leading, spacing: 5) {
                    Text("Song preview")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.ivory)
                    HStack(alignment: .center, spacing: 3) {
                        ForEach(waveHeights.indices, id: \.self) { index in
                            Capsule()
                                .fill(Palette.sand.opacity(0.82))
                                .frame(width: 3, height: waveHeights[index])
                        }
                    }
                    .frame(height: 22)
                }
                Spacer()
                Text("30 sec")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Palette.ivoryMuted)
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(Palette.sand)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .background(Palette.charcoal.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onChange(of: source) { _, _ in resetPlayback() }
        .onDisappear { resetPlayback() }
    }

    private func togglePlayback() {
        if let player, player.currentItem?.status != .failed {
            if isPlaying {
                player.pause()
                isPlaying = false
            } else {
                player.play()
                isPlaying = true
            }
            return
        }
        guard let url = URL(string: source) else {
            errorMessage = "This clip preview link is invalid. Refresh the review queue and try again."
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            errorMessage = nil
            isLoading = true
            let item = AVPlayerItem(url: url)
            let newPlayer = AVPlayer(playerItem: item)
            player = newPlayer
            statusObservation = item.observe(\.status, options: [.initial, .new]) { observedItem, _ in
                Task { @MainActor in
                    switch observedItem.status {
                    case .readyToPlay:
                        isLoading = false
                        newPlayer.play()
                        isPlaying = true
                    case .failed:
                        isLoading = false
                        isPlaying = false
                        errorMessage = "Couldn’t load the song preview. Refresh the review queue and try again."
                    case .unknown:
                        break
                    @unknown default:
                        break
                    }
                }
            }
            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { _ in
                Task { @MainActor in
                    newPlayer.seek(to: .zero)
                    isPlaying = false
                }
            }
        } catch {
            isLoading = false
            errorMessage = "Audio playback is unavailable right now."
        }
    }

    private func resetPlayback() {
        player?.pause()
        player = nil
        statusObservation?.invalidate()
        statusObservation = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        isPlaying = false
        isLoading = false
        errorMessage = nil
    }
}

private extension AdminReportDTO {
    var kindTitle: String {
        switch kind {
        case "track": return "Track report"
        case "artist": return "Artist report"
        case "ageConcern": return "Age or safety concern"
        case "rights": return "Rights or copyright"
        case "intimateImagery": return "Intimate image concern"
        default: return kind.capitalized
        }
    }
}
