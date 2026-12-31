import Foundation

protocol CatalogServing: AnyObject {
    func loadCatalog() throws -> CatalogFile
    func reloadFromDisk()
    func clipURL(for track: Track) -> URL?
    func submit(_ submission: Submission) throws
    func submissions() -> [Submission]
    func updateSubmission(_ submission: Submission) throws
    func reports() -> [ContentReport]
    func addReport(_ report: ContentReport) throws
    func resolveReport(id: String) throws
}

final class MockCatalogService: CatalogServing {
    private let store: LocalStore
    private var catalog: CatalogFile

    init(store: LocalStore) {
        self.store = store
        if let url = MediaLibrary.catalogURL(),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(CatalogFile.self, from: data) {
            self.catalog = decoded
        } else {
            self.catalog = CatalogFile(artists: [], tracks: [])
        }
        applyLocalOverrides()
    }

    func loadCatalog() throws -> CatalogFile {
        applyLocalOverrides()
        return catalog
    }

    func reloadFromDisk() {
        if let url = MediaLibrary.catalogURL(),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(CatalogFile.self, from: data) {
            catalog = decoded
        } else {
            catalog = CatalogFile(artists: [], tracks: [])
        }
        applyLocalOverrides()
    }

    func clipURL(for track: Track) -> URL? {
        MediaLibrary.clipURL(named: track.clip)
    }

    func submit(_ submission: Submission) throws {
        var items = store.loadSubmissions()
        items.removeAll { $0.id == submission.id }
        items.append(submission)
        store.saveSubmissions(items)
    }

    func submissions() -> [Submission] {
        store.loadSubmissions()
    }

    func updateSubmission(_ submission: Submission) throws {
        if submission.status == .withdrawn {
            var items = store.loadSubmissions()
            items.removeAll { $0.id == submission.id }
            store.saveSubmissions(items)
            withdrawPublished(submission)
            return
        }
        try submit(submission)
        if submission.status == .approved {
            publish(submission)
        }
    }

    func reports() -> [ContentReport] {
        store.loadReports()
    }

    func addReport(_ report: ContentReport) throws {
        var items = store.loadReports()
        items.append(report)
        store.saveReports(items)
    }

    func resolveReport(id: String) throws {
        var items = store.loadReports()
        if let index = items.firstIndex(where: { $0.id == id }) {
            items[index].resolved = true
            store.saveReports(items)
        }
    }

    func takedown(trackID: String) {
        var hidden = store.loadHiddenTrackIDs()
        hidden.insert(trackID)
        store.saveHiddenTrackIDs(hidden)
    }

    func restore(trackID: String) {
        var hidden = store.loadHiddenTrackIDs()
        hidden.remove(trackID)
        store.saveHiddenTrackIDs(hidden)
    }

    private func applyLocalOverrides() {
        let hidden = store.loadHiddenTrackIDs()
        catalog.tracks = catalog.tracks.map { track in
            var copy = track
            if hidden.contains(track.id) {
                copy.status = .takenDown
            }
            return copy
        }

        let published = store.loadPublishedTracks()
        for track in published where !catalog.tracks.contains(where: { $0.id == track.id }) {
            catalog.tracks.append(track)
        }
        for track in published {
            if let index = catalog.tracks.firstIndex(where: { $0.id == track.id }) {
                catalog.tracks[index] = hidden.contains(track.id) ? {
                    var copy = track
                    copy.status = .takenDown
                    return copy
                }() : track
            }
        }

        let extraArtists = store.loadPublishedArtists()
        for artist in extraArtists {
            if let index = catalog.artists.firstIndex(where: { $0.id == artist.id }) {
                if !artist.artwork.isEmpty {
                    catalog.artists[index].artwork = artist.artwork
                }
            } else {
                catalog.artists.append(artist)
            }
        }
    }

    private func publish(_ submission: Submission) {
        var artists = store.loadPublishedArtists()
        if let index = artists.firstIndex(where: { $0.id == submission.artistID }) {
            if !submission.profilePhotoFileName.isEmpty {
                artists[index].artwork = submission.profilePhotoFileName
                store.savePublishedArtists(artists)
            }
        } else if var existing = catalog.artists.first(where: { $0.id == submission.artistID }) {
            if !submission.profilePhotoFileName.isEmpty {
                existing.artwork = submission.profilePhotoFileName
                artists.append(existing)
                store.savePublishedArtists(artists)
            }
        } else {
            artists.append(
                Artist(
                    id: submission.artistID,
                    name: submission.artistID.replacingOccurrences(of: "-", with: " ").capitalized,
                    city: "Pilot",
                    bio: submission.bio,
                    genres: [submission.primaryGenre.rawValue],
                    weeklyListeners: 0,
                    verified: true,
                    artwork: submission.profilePhotoFileName
                )
            )
            store.savePublishedArtists(artists)
        }

        var tracks = store.loadPublishedTracks()
        let track = Track(
            id: submission.id,
            artistId: submission.artistID,
            title: submission.title,
            primaryGenre: submission.primaryGenre.rawValue,
            secondaryGenre: submission.secondaryGenre?.rawValue,
            descriptors: submission.descriptors,
            explicit: submission.explicit,
            unreleased: submission.unreleased,
            plannedReleaseDate: submission.plannedReleaseDate,
            releaseURL: nil,
            clip: submission.clipFileName,
            durationSeconds: 30,
            status: .approved,
            territories: ["US", "CA", "GB", "AU"],
            coverArt: submission.artworkFileName.isEmpty ? nil : submission.artworkFileName,
            excerptStartSeconds: submission.excerptStartSeconds
        )
        tracks.removeAll { $0.id == track.id }
        tracks.append(track)
        store.savePublishedTracks(tracks)
        applyLocalOverrides()
    }

    private func withdrawPublished(_ submission: Submission) {
        var tracks = store.loadPublishedTracks()
        tracks.removeAll { $0.id == submission.id }
        store.savePublishedTracks(tracks)

        var hidden = store.loadHiddenTrackIDs()
        hidden.remove(submission.id)
        store.saveHiddenTrackIDs(hidden)

        let retainedFiles = Set(
            store.loadSubmissions().flatMap { [$0.clipFileName, $0.artworkFileName] }
                + tracks.flatMap { [$0.clip, $0.coverArt ?? ""] }
        )
        for name in [submission.clipFileName, submission.artworkFileName]
        where !name.isEmpty && !retainedFiles.contains(name) {
            let file = MediaLibrary.documentsDirectory().appendingPathComponent((name as NSString).lastPathComponent)
            try? FileManager.default.removeItem(at: file)
        }
        applyLocalOverrides()
    }

    func addReleaseLink(trackID: String, url: String) {
        var tracks = store.loadPublishedTracks()
        if let index = tracks.firstIndex(where: { $0.id == trackID }) {
            tracks[index].releaseURL = url
            tracks[index].unreleased = false
            store.savePublishedTracks(tracks)
        } else if var track = catalog.tracks.first(where: { $0.id == trackID }) {
            track.releaseURL = url
            track.unreleased = false
            tracks.append(track)
            store.savePublishedTracks(tracks)
        }
        applyLocalOverrides()
    }
}
