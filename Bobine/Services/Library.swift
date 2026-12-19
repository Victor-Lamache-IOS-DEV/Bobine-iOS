import Foundation

/// The films in the Google Drive folder, cached on the phone so the app also works offline.
final class Library: ObservableObject {
    static let shared = Library()

    @Published private(set) var films: [Film] = []
    @Published private(set) var meta: [String: FilmMeta] = [:]
    @Published private(set) var loading = false
    @Published var error: String?
    private(set) var lastRefresh = Date.distantPast

    private let cacheURL = AppPaths.support.appendingPathComponent("library.json")
    private let metaURL = AppPaths.support.appendingPathComponent("meta-v2.json")

    init() {
        if let data = try? Data(contentsOf: cacheURL), let files = try? JSONDecoder().decode([DriveFile].self, from: data) {
            films = Self.build(files)
        }
        if let data = try? Data(contentsOf: metaURL), let m = try? JSONDecoder().decode([String: FilmMeta].self, from: data) {
            meta = m
        }
    }

    func film(_ id: String) -> Film? { films.first { $0.id == id } }

    func title(_ film: Film) -> String { meta[film.id]?.title ?? film.parsedTitle }

    func year(_ film: Film) -> Int? { film.year ?? meta[film.id]?.year }

    func genres(_ film: Film) -> [String] { meta[film.id]?.genres ?? [] }

    func runtime(_ film: Film) -> Double? {
        if let d = film.duration { return d }
        if let r = meta[film.id]?.runtime, r > 0 { return Double(r * 60) }
        return nil
    }

    /// Genres present in the library, most common first.
    var allGenres: [String] {
        var count: [String: Int] = [:]
        for film in films { for g in genres(film) { count[g, default: 0] += 1 } }
        return count.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }

    @MainActor
    func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let name = Config.folderName
            guard let folder = try await Drive.folderID(named: name) else {
                error = "Le dossier « \(name) » est introuvable à la racine de ton Google Drive."
                return
            }
            var files = try await Drive.children(of: folder)
            for sub in files where sub.isFolder && !sub.name.hasPrefix(".") {  // one level of sub-folders
                files += (try? await Drive.children(of: sub.id)) ?? []
            }
            files = files.filter { !$0.isFolder }
            films = Self.build(files)
            error = nil
            lastRefresh = Date()
            if let data = try? JSONEncoder().encode(files) { try? data.write(to: cacheURL) }
        } catch AuthError.signedOut {
            error = AuthError.signedOut.errorDescription
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Hors connexion : les films téléchargés restent disponibles."
        }
        await fetchMeta()
        await Sync.shared.run()
        Watchlist.shared.notifyArrivals(self)
    }

    @MainActor
    func reloadMeta() async {
        meta = [:]
        try? FileManager.default.removeItem(at: metaURL)
        await fetchMeta()
    }

    @MainActor
    private func fetchMeta() async {
        var changed = false
        for film in films where meta[film.id] == nil {
            guard let m = await TMDB.lookup(title: film.parsedTitle, year: film.year) else { continue }
            meta[film.id] = m
            changed = true
        }
        if changed, let data = try? JSONEncoder().encode(meta) { try? data.write(to: metaURL) }
    }

    private static func build(_ files: [DriveFile]) -> [Film] {
        let subs = files.filter(\.isSubtitle)
        return files.filter(\.isVideo)
            .map { video in
                let stem = video.stem.lowercased()
                return Film(file: video, subtitles: subs.filter { $0.name.lowercased().hasPrefix(stem) })
            }
            .sorted { $0.file.addedKey > $1.file.addedKey }
    }
}

/// Where you stopped in each film, and which ones you finished. Shared with the PC through Sync.
final class WatchState: ObservableObject {
    static let shared = WatchState()

    struct Entry: Codable {
        var position: Double = 0
        var duration: Double = 0
        var watched = false
        var audio: Int32?
        var subtitle: Int32?
        var updated = Date()
    }

    /// One film as written in the shared progress files (same format as Bobine on the PC).
    struct SharedEntry: Codable {
        var pos: Double
        var dur: Double
        var watched: Bool
        var updated: Double
    }

    @Published private(set) var entries: [String: Entry] = [:]
    private let url = AppPaths.support.appendingPathComponent("progress.json")

    init() {
        if let data = try? Data(contentsOf: url), let e = try? JSONDecoder().decode([String: Entry].self, from: data) {
            entries = e
        }
    }

    func entry(_ id: String) -> Entry { entries[id] ?? Entry() }

    /// 0...1 for films started but not finished.
    func fraction(_ id: String) -> Double? {
        guard let e = entries[id], !e.watched, e.duration > 0, e.position > 30 else { return nil }
        return min(1, e.position / e.duration)
    }

    func isWatched(_ id: String) -> Bool { entries[id]?.watched == true }

    func resumePosition(_ id: String) -> Double {
        let e = entry(id)
        return e.watched || e.position < 30 ? 0 : max(0, e.position - 5)
    }

    func save(_ id: String, position: Double, duration: Double, audio: Int32?, subtitle: Int32?) {
        var e = entry(id)
        e.position = position
        if duration > 0 { e.duration = duration }
        e.audio = audio
        e.subtitle = subtitle
        e.updated = Date()
        if position > 60 { e.watched = false }
        entries[id] = e
        persist()
    }

    func setWatched(_ id: String, _ watched: Bool) {
        var e = entry(id)
        e.watched = watched
        e.position = 0
        e.updated = Date()
        entries[id] = e
        persist()
    }

    /// Progress to share, keyed by file name.
    func export(_ films: [Film]) -> [String: SharedEntry] {
        var out: [String: SharedEntry] = [:]
        for film in films {
            guard let e = entries[film.id] else { continue }
            out[film.syncKey] = SharedEntry(pos: e.position, dur: e.duration, watched: e.watched,
                                            updated: e.updated.timeIntervalSince1970)
        }
        return out
    }

    /// Takes the other device's position for each film it watched more recently.
    @discardableResult
    func merge(_ remote: [String: SharedEntry], films: [Film]) -> Bool {
        var changed = false
        let byKey = Dictionary(films.map { ($0.syncKey, $0.id) }, uniquingKeysWith: { a, _ in a })
        for (key, r) in remote {
            guard let id = byKey[key.lowercased()] else { continue }
            var e = entry(id)
            guard r.updated > e.updated.timeIntervalSince1970 + 1 else { continue }
            e.position = r.pos
            if r.dur > 0 { e.duration = r.dur }
            e.watched = r.watched
            e.updated = Date(timeIntervalSince1970: r.updated)
            entries[id] = e
            changed = true
        }
        if changed { persist() }
        return changed
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(entries) { try? data.write(to: url) }
    }
}
