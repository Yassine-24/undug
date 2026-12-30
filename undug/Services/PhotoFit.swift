import UIKit

enum PhotoFit {
    /// Photos shorter than this on the short side use the cover-style sleeve.
    static let minimumShortSide: CGFloat = 320
    /// Width divided by height at or above this uses the cover-style sleeve.
    static let extremelyWideAspect: CGFloat = 1.6
    /// Vertical anchor as a fraction of image height. The crop leans toward the upper third.
    static let topAnchor: CGFloat = 1.0 / 3.0
    static let cardAspect: CGFloat = 3.0 / 4.0

    static func pixelSize(of image: UIImage) -> CGSize {
        if let cgImage = image.cgImage {
            return CGSize(width: cgImage.width, height: cgImage.height)
        }
        return CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    }

    static func usesCoverFallback(pixelSize: CGSize) -> Bool {
        let shortSide = min(pixelSize.width, pixelSize.height)
        guard shortSide > 0, pixelSize.height > 0 else { return true }
        if shortSide < minimumShortSide { return true }
        return (pixelSize.width / pixelSize.height) >= extremelyWideAspect
    }

    /// Normalized window for an aspect-fill crop into `cardAspect`.
    /// Horizontal overflow stays centered. Vertical overflow is anchored toward the upper third.
    static func cropWindow(imageSize: CGSize, cardAspect: CGFloat = cardAspect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, cardAspect > 0 else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        let imageAspect = imageSize.width / imageSize.height
        if imageAspect > cardAspect + 0.001 {
            let width = cardAspect / imageAspect
            let x = (1 - width) / 2
            return CGRect(x: x, y: 0, width: width, height: 1)
        }
        if imageAspect < cardAspect - 0.001 {
            let height = min(1, imageAspect / cardAspect)
            var y = topAnchor - height / 2
            y = min(max(0, y), max(0, 1 - height))
            return CGRect(x: 0, y: y, width: 1, height: height)
        }
        return CGRect(x: 0, y: 0, width: 1, height: 1)
    }
}

enum ReleaseLabel {
    static func text(for raw: String?, now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let raw, let date = parse(raw, calendar: calendar) else { return nil }
        let today = calendar.startOfDay(for: now)
        let day = calendar.startOfDay(for: date)
        if day > today {
            return "Out \(monthDay(date, calendar: calendar))"
        }
        let age = calendar.dateComponents([.day], from: day, to: today).day ?? 0
        if age <= 14 { return "Out now" }
        return String(calendar.component(.year, from: date))
    }

    static func parse(_ raw: String, calendar: Calendar = .current) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: raw)
    }

    static func stamp(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func monthDay(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }
}

enum SleeveChoice {
    static func art(
        coverName: String?,
        coverAvailable: Bool,
        profileName: String?,
        profileAvailable: Bool,
        seed: String,
        monogram: String
    ) -> SleeveArt {
        if let coverName, !coverName.isEmpty, coverAvailable {
            return SleeveArt(fill: .image(coverName), seed: seed, monogram: monogram, profileStyled: false)
        }
        if let profileName, !profileName.isEmpty, profileAvailable {
            return SleeveArt(fill: .image(profileName), seed: seed, monogram: monogram, profileStyled: true)
        }
        return SleeveArt(fill: .placeholder, seed: seed, monogram: monogram, profileStyled: false)
    }
}
