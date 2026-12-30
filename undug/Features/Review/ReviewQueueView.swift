import SwiftUI

struct ReviewQueueView: View {
    @Environment(AppModel.self) private var model
    @State private var note = ""

    var body: some View {
        List {
            Section("Pending submissions") {
                let pending = model.submissions.filter { $0.status == .pending }
                if pending.isEmpty {
                    Text("Queue is clear.")
                }
                ForEach(pending) { submission in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(submission.title).font(.headline)
                        Text("\(submission.artistID) · \(submission.primaryGenre.title)")
                            .font(.subheadline)
                        Text(submission.rightsAttested ? "Rights attested" : "Rights missing")
                            .font(.caption)
                        Text("Contributors: \(submission.contributors)")
                            .font(.caption)
                        Text("Samples: \(submission.sampleDisclosure)")
                            .font(.caption)
                        TextField("Private note", text: $note)
                        HStack {
                            Button("Approve") {
                                model.review(submission, approve: true, note: note)
                                note = ""
                            }
                            Button("Reject", role: .destructive) {
                                model.review(submission, approve: false, note: note.isEmpty ? "Needs changes" : note)
                                note = ""
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }

            Section("Reports") {
                let open = model.reports.filter { !$0.resolved }
                if open.isEmpty {
                    Text("No open reports.")
                }
                ForEach(open) { report in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(report.kind.title).font(.headline)
                        Text(report.targetID).font(.caption)
                        Text(report.details)
                        HStack {
                            Button("Resolve") { model.resolveReport(report) }
                            if model.tracksByID[report.targetID] != nil {
                                Button("Takedown track", role: .destructive) {
                                    model.takedown(trackID: report.targetID)
                                    model.resolveReport(report)
                                }
                            }
                        }
                    }
                }
            }

            Section("Takedown") {
                Text("Removing a track stops it from Today, Saved, profiles, and playback in this local pilot.")
                    .font(.footnote)
                ForEach(model.catalog.tracks.filter { $0.status == .approved }.prefix(12)) { track in
                    HStack {
                        Text(track.title)
                        Spacer()
                        Button("Remove", role: .destructive) {
                            model.takedown(trackID: track.id)
                        }
                    }
                }
            }
        }
        .navigationTitle("Review queue")
    }
}
