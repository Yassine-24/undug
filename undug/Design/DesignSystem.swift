import SwiftUI

enum Palette {
    /// Near-black Glass background. `charcoal` stays the token name used across the app.
    static let charcoal = Color(red: 18 / 255, green: 19 / 255, blue: 22 / 255)
    /// Cream primary text. `ivory` stays the token name used across the app.
    static let ivory = Color(red: 245 / 255, green: 228 / 255, blue: 210 / 255)
    static let chartreuse = Color(red: 200 / 255, green: 240 / 255, blue: 74 / 255)
    static let charcoalSoft = Color(red: 28 / 255, green: 30 / 255, blue: 34 / 255)
    static let sand = Color(red: 200 / 255, green: 167 / 255, blue: 126 / 255)
    static let warmHighlight = Color(red: 231 / 255, green: 199 / 255, blue: 160 / 255)
    static let sage = Color(red: 161 / 255, green: 163 / 255, blue: 141 / 255)
    static let moss = Color(red: 98 / 255, green: 104 / 255, blue: 90 / 255)
    static let ivoryMuted = sand
}

enum Haptics {
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func tick() {
        let generator = UIImpactFeedbackGenerator(style: .soft)
        generator.prepare()
        generator.impactOccurred(intensity: 0.7)
    }

    static func thump() {
        let generator = UIImpactFeedbackGenerator(style: .rigid)
        generator.prepare()
        generator.impactOccurred(intensity: 1)
    }

    static func select() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

struct WordmarkView: View {
    var light: Bool = true
    var height: CGFloat = 36

    var body: some View {
        Image(light ? "WordmarkLight" : "Wordmark")
            .resizable()
            .scaledToFit()
            .frame(maxWidth: height * 3.2, maxHeight: height)
            .accessibilityLabel("undug")
    }
}

struct UndugBackground: View {
    var body: some View {
        ZStack {
            Palette.charcoal
            RadialGradient(
                colors: [Palette.warmHighlight.opacity(0.16), Palette.charcoal.opacity(0)],
                center: .top,
                startRadius: 20,
                endRadius: 420
            )
        }
        .ignoresSafeArea()
    }
}

extension View {
    @ViewBuilder
    func undugGlass<S: Shape>(in shape: S, glow: Double = 0.55) -> some View {
        let rim = min(1, max(0, glow))
        Group {
            if #available(iOS 26.0, *) {
                self.glassEffect(.regular, in: shape)
            } else {
                self.background(.ultraThinMaterial, in: shape)
            }
        }
        .overlay {
            shape
                .stroke(
                    LinearGradient(
                        colors: [
                            Palette.ivory.opacity(0.28 + rim * 0.5),
                            Palette.sage.opacity(0.35 + rim * 0.4),
                            Palette.warmHighlight.opacity(0.3 + rim * 0.5)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.15
                )
                .shadow(color: Palette.warmHighlight.opacity(0.16 + rim * 0.42), radius: 7 + rim * 10)
                .shadow(color: Palette.sage.opacity(0.12 + rim * 0.28), radius: 12 + rim * 8)
        }
    }

    func glassRim<S: InsettableShape>(in shape: S, glow: Double = 0.5) -> some View {
        let rim = min(1, max(0, glow))
        return overlay {
            shape
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Palette.ivory.opacity(0.22 + rim * 0.55),
                            Palette.sage.opacity(0.28 + rim * 0.4),
                            Palette.warmHighlight.opacity(0.34 + rim * 0.5)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1.2 + rim * 0.8
                )
                .shadow(color: Palette.warmHighlight.opacity(0.18 + rim * 0.5), radius: 6 + rim * 12)
                .shadow(color: Palette.sage.opacity(0.12 + rim * 0.3), radius: 10 + rim * 8)
        }
    }
}

struct PrimaryButton: View {
    var title: String
    var filled: Bool = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .foregroundStyle(filled ? Palette.charcoal : Palette.ivory)
                .background(filled ? Palette.warmHighlight : Palette.charcoalSoft)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct GenreChip: View {
    var title: String
    var selected: Bool
    var action: () -> Void
    @ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 54

    var body: some View {
        Button(action: action) {
            Text(title == "alternative hip-hop" ? "Alt hip-hop" : title.prefix(1).uppercased() + title.dropFirst())
                .font(.subheadline.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity)
                .frame(height: max(48, height))
                .foregroundStyle(selected ? Palette.charcoal : Palette.ivory)
                .background(selected ? Palette.warmHighlight : Palette.charcoalSoft, in: Capsule())
                .overlay(Capsule().stroke(Palette.sand.opacity(selected ? 0 : 0.22)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SleeveImage: View {
    var artworkName: String
    var cornerRadius: CGFloat = 18
    var monogram: String = ""

    var body: some View {
        Color.clear
            .overlay {
                SleeveMedia(
                    sleeve: SleeveArt(
                        fill: artworkName.isEmpty ? .placeholder : .image(artworkName),
                        seed: artworkName.isEmpty ? monogram : artworkName,
                        monogram: monogram,
                        profileStyled: false
                    )
                )
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

enum MediaLibrary {
    static func url(for resource: String, subdirectory: String?) -> URL? {
        let name = (resource as NSString).deletingPathExtension
        let ext = (resource as NSString).pathExtension
        if let subdirectory,
           let url = Bundle.main.url(forResource: name, withExtension: ext.isEmpty ? nil : ext, subdirectory: subdirectory) {
            return url
        }
        if let url = Bundle.main.url(forResource: name, withExtension: ext.isEmpty ? nil : ext) {
            return url
        }
        if let root = Bundle.main.resourceURL {
            let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
            while let file = enumerator?.nextObject() as? URL {
                if file.lastPathComponent == resource {
                    return file
                }
            }
        }
        return nil
    }

    private static var artworkCache: [String: UIImage] = [:]

    static func artwork(named name: String) -> UIImage? {
        guard !name.isEmpty else { return nil }
        if let cached = artworkCache[name] { return cached }
        let image: UIImage?
        if let documents = artworkFromDocuments(named: name) {
            image = documents
        } else if let url = url(for: name, subdirectory: "Artwork") {
            image = UIImage(contentsOfFile: url.path)
        } else {
            image = nil
        }
        if let image {
            let ready = image.preparingForDisplay() ?? image
            artworkCache[name] = ready
            return ready
        }
        return nil
    }

    static func preloadArtwork(named names: [String]) {
        for name in names where !name.isEmpty {
            _ = artwork(named: name)
        }
    }

    static func clipURL(named name: String) -> URL? {
        let documents = documentsDirectory().appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: documents.path) {
            return documents
        }
        return url(for: name, subdirectory: "Clips")
    }

    static func catalogURL() -> URL? {
        url(for: "catalog.json", subdirectory: "Resources") ?? url(for: "catalog.json", subdirectory: nil)
    }

    static func documentsDirectory() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static func artworkFromDocuments(named name: String) -> UIImage? {
        let url = documentsDirectory().appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}
