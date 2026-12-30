import SwiftUI

struct CrateHistoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var selected: CrateHistoryEntry?

    var body: some View {
        NavigationStack {
            List {
                if model.crateHistory.isEmpty {
                    Text("Past crates show up here after a day of digging.")
                        .foregroundStyle(Palette.ivoryMuted)
                }
                ForEach(model.crateHistory) { entry in
                    Button {
                        selected = entry
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Self.readableDate(entry.dateKey))
                                .font(.headline)
                                .foregroundStyle(Palette.ivory)
                            Text("\(entry.trackIDs.count) records")
                                .font(.subheadline)
                                .foregroundStyle(Palette.ivoryMuted)
                        }
                    }
                    .accessibilityIdentifier("crate-\(entry.dateKey)")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.charcoal)
            .navigationTitle("Past crates")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $selected) { entry in
                CrateHistoryDetail(entry: entry)
            }
        }
        .accessibilityIdentifier("crateHistory")
    }

    static func readableDate(_ key: String) -> String {
        let parser = DateFormatter()
        parser.calendar = Calendar(identifier: .gregorian)
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: key) else { return key }
        let formatter = DateFormatter()
        formatter.dateStyle = .full
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
}

private struct CrateHistoryDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var entry: CrateHistoryEntry

    var body: some View {
        NavigationStack {
            List(entry.trackIDs, id: \.self) { id in
                if let track = model.playableTrack(id: id) ?? model.tracksByID[id],
                   let artist = model.artist(for: track) {
                    HStack(spacing: 12) {
                        SleeveMedia(sleeve: model.sleeveArt(for: track))
                            .frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .foregroundStyle(Palette.ivory)
                            Text(artist.name)
                                .font(.caption)
                                .foregroundStyle(Palette.ivoryMuted)
                        }
                        Spacer()
                        Button {
                            model.play(track)
                        } label: {
                            Image(systemName: model.playback.currentTrackID == track.id && model.playback.isPlaying ? "pause.fill" : "play.fill")
                                .foregroundStyle(Palette.ivory)
                        }
                        .accessibilityLabel("Play \(track.title)")
                    }
                    .listRowBackground(Palette.charcoalSoft)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.charcoal)
            .navigationTitle(CrateHistoryView.readableDate(entry.dateKey))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
