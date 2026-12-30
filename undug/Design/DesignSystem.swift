import SwiftUI

enum Palette {
    static let charcoal = Color(red: 23 / 255, green: 25 / 255, blue: 23 / 255)
    static let ivory = Color(red: 245 / 255, green: 241 / 255, blue: 232 / 255)
    static let chartreuse = Color(red: 200 / 255, green: 240 / 255, blue: 74 / 255)
    static let charcoalSoft = Color(red: 36 / 255, green: 39 / 255, blue: 36 / 255)
    static let ivoryMuted = Color(red: 245 / 255, green: 241 / 255, blue: 232 / 255).opacity(0.72)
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
        Palette.charcoal.ignoresSafeArea()
    }
}

extension View {
    @ViewBuilder
    func undugGlass<S: Shape>(in shape: S) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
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
                .background(filled ? Palette.chartreuse : Palette.charcoalSoft)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct GenreChip: View {
    var title: String
    var selected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .foregroundStyle(selected ? Palette.charcoal : Palette.ivory)
                .background(selected ? Palette.chartreuse : Palette.charcoalSoft)
                .clipShape(Capsule())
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
