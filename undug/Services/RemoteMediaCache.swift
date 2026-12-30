import Foundation
import UIKit

enum RemoteMediaCache {
    static func localClipURL(named name: String) -> URL {
        MediaLibrary.documentsDirectory().appendingPathComponent((name as NSString).lastPathComponent)
    }

    static func ensureClip(named name: String, remote: String?) async -> URL? {
        let local = localClipURL(named: name)
        if FileManager.default.fileExists(atPath: local.path) { return local }
        if let bundled = MediaLibrary.clipURL(named: (name as NSString).lastPathComponent) { return bundled }
        guard let remote else { return nil }
        do {
            try await APIClient.shared.download(remote, to: local)
            return local
        } catch {
            return nil
        }
    }

    static func ensureArtwork(named name: String, remote: String?) async {
        guard !name.isEmpty else { return }
        if MediaLibrary.artwork(named: (name as NSString).lastPathComponent) != nil { return }
        let local = MediaLibrary.documentsDirectory().appendingPathComponent((name as NSString).lastPathComponent)
        if FileManager.default.fileExists(atPath: local.path) { return }
        guard let remote else { return }
        try? await APIClient.shared.download(remote, to: local)
    }
}
