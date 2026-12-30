import SwiftUI
import UIKit

struct ShareSleeveCard: View {
    var sleeve: SleeveArt
    var title: String
    var artistName: String
    var link: String

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SleeveMedia(sleeve: sleeve)
                .frame(width: 280, height: 280)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            Text(title)
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Palette.ivory)
                .lineLimit(2)
            Text(artistName)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.ivoryMuted)
            Spacer(minLength: 0)
            Text("dug on undug")
                .font(.headline)
                .foregroundStyle(Palette.warmHighlight)
            Text(link)
                .font(.footnote)
                .foregroundStyle(Palette.ivoryMuted)
        }
        .padding(36)
        .frame(width: 360, height: 640, alignment: .topLeading)
        .background {
            ZStack {
                Palette.charcoal
                RadialGradient(
                    colors: [Palette.warmHighlight.opacity(0.18), Palette.charcoal.opacity(0)],
                    center: .top,
                    startRadius: 10,
                    endRadius: 280
                )
            }
        }
    }
}

enum SleeveShare {
    static func link(for trackID: String) -> String {
        "https://undug.app/r/\(trackID)"
    }

    @MainActor
    static func image(sleeve: SleeveArt, title: String, artistName: String, trackID: String) -> UIImage? {
        let card = ShareSleeveCard(
            sleeve: sleeve,
            title: title,
            artistName: artistName,
            link: link(for: trackID)
        )
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        return renderer.uiImage
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ShareCardPreview: View {
    @Environment(\.dismiss) private var dismiss
    var track: Track
    var artist: Artist
    var sleeve: SleeveArt
    @State private var shareImage: UIImage?
    @State private var showSheet = false

    var body: some View {
        NavigationStack {
            ZStack {
                UndugBackground()
                ShareSleeveCard(
                    sleeve: sleeve,
                    title: track.title,
                    artistName: artist.name,
                    link: SleeveShare.link(for: track.id)
                )
                .scaleEffect(0.86)
                .accessibilityIdentifier("shareCard")
            }
            .navigationTitle("Share sleeve")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Share") {
                        shareImage = SleeveShare.image(
                            sleeve: sleeve,
                            title: track.title,
                            artistName: artist.name,
                            trackID: track.id
                        )
                        showSheet = shareImage != nil
                    }
                    .accessibilityIdentifier("shareSleeve")
                }
            }
            .sheet(isPresented: $showSheet) {
                if let shareImage {
                    ShareSheet(items: [shareImage, "dug on undug · \(SleeveShare.link(for: track.id))"])
                }
            }
        }
    }
}
