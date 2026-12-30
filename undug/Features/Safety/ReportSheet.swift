import SwiftUI

struct ReportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var kind: ReportKind
    var targetID: String
    var title: String
    @State private var selected: ReportKind
    @State private var details = ""
    @State private var submitted = false

    init(kind: ReportKind, targetID: String, title: String) {
        self.kind = kind
        self.targetID = targetID
        self.title = title
        _selected = State(initialValue: kind)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                UndugBackground()
                Form {
                    Section("Report \(title)") {
                        Picker("Reason", selection: $selected) {
                            ForEach(ReportKind.allCases) { kind in
                                Text(kind.title).tag(kind)
                            }
                        }
                        TextField("What should a reviewer know?", text: $details, axis: .vertical)
                            .lineLimit(3...6)
                    }
                    Section {
                        Text("Reports go to the pilot review queue. Rights notices and intimate-image requests are logged separately from ordinary track reports.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if submitted {
                        Text("Report received. A reviewer will look at it.")
                            .foregroundStyle(Palette.chartreuse)
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Report")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
                        model.report(kind: selected, targetID: targetID, details: details)
                        submitted = true
                    }
                    .disabled(details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

struct SupportView: View {
    @State private var kind: ReportKind = .rights
    @State private var details = ""
    @State private var sent = false
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section("Support and rights") {
                Text("This form works without an artist account. Use it for copyright notices, intimate-image requests, and pilot support.")
                Text("Pilot contact: nina.v@example.com")
                    .font(.footnote)
            }
            Section("Public request") {
                Picker("Type", selection: $kind) {
                    Text(ReportKind.rights.title).tag(ReportKind.rights)
                    Text(ReportKind.intimateImagery.title).tag(ReportKind.intimateImagery)
                    Text(ReportKind.ageConcern.title).tag(ReportKind.ageConcern)
                }
                TextField("Details", text: $details, axis: .vertical)
                Button("Submit") {
                    model.report(kind: kind, targetID: "public-form", details: details)
                    sent = true
                }
                .disabled(details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if sent {
                    Text("Request logged for review.")
                }
            }
        }
        .navigationTitle("Support")
    }
}
