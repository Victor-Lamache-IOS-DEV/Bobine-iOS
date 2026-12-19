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
    private let metaURL = AppPaths.support.appendingPathComponent("meta.json")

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
            for sub in files where sub.isFolder {  // one level of sub-folders, like Film.2024.1080p/film.mkv
                files += (try? await Drive.children(of: sub.id)) ?? []
            }
            files = files.filter { !$0.isFolder }
            films = Self.build(files)
            error = nil
            lastRefresh = Date()
            if let data = try? JSONEncoder().encode(files) { try? data.write(to: cacheURL) }
            await fetchMeta()
        } catch AuthError.signedOut {
            error = AuthError.signedOut.errorDescription
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Pas de connexion : \(error.localizedDescription)"
        }
    }

    /// A new TMDB key: look the posters up again.
    @MainActor
    func resetMetaIfKeyChanged() {
        let key = Config.tmdbKey
        guard key != UserDefaults.standard.string(forKey: "tmdbKeyUsed") else { return }
        UserDefaults.standard.set(key, forKey: "tmdbKeyUsed")
        meta = meta.filter { !$0.value.none }
        if key.isEmpty { return }
        try? FileManager.default.removeItem(at: metaURL)
    }

    @MainActor
    private func fetchMeta() async {
        guard !Config.tmdbKey.isEmpty else { return }
        for film in films where meta[film.id] == nil {
            guard let m = await TMDB.lookup(title: film.parsedTitle, year: film.year) else { continue }
            meta[film.id] = m
        }
        if let data = try? JSONEncoder().encode(meta) { try? data.write(to: metaURL) }
    }

    private static func build(_ files: [DriveFile]) -> [Film] {
        let subs = files.filter(\.isSubtitle)
        return files.filter(\.isVideo)
            .map { video in
                let stem = video.stem.lowercased()
                return Film(file: video, subtitles: subs.filter { $0.name.lowercased().hasPrefix(stem) })
            }
            .sorted { ($0.file.modifiedTime ?? "") > ($1.file.modifiedTime ?? "") }
    }
}

/// Where you stopped in each film, and which ones you finished.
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

    private func persist() {
        if let data = try? JSONEncoder().encode(entries) { try? data.write(to: url) }
    }
}
