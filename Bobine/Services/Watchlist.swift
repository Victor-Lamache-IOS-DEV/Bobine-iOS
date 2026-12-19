import Foundation
import UserNotifications

/// A film from TMDB (Discover, search, My list).
struct TMDBMovie: Codable, Hashable, Identifiable {
    let id: Int
    let title: String?
    let release_date: String?
    let poster_path: String?
    let backdrop_path: String?
    let overview: String?
    let vote_average: Double?

    var year: String? { release_date.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil } }
    var posterURL: URL? { poster_path.flatMap { URL(string: TMDB.images + "/w342" + $0) } }
    var backdropURL: URL? { backdrop_path.flatMap { URL(string: TMDB.images + "/w1280" + $0) } }
}

/// One film of "My list", in the format shared with Bobine on the PC.
struct WatchItem: Codable, Hashable, Identifiable {
    var tmdb_id: Int
    var title: String
    var year: String?
    var overview: String?
    var poster: String?
    var backdrop: String?
    var rating: Double?
    var added: Double
    var updated: Double
    var removed: Bool?

    var id: Int { tmdb_id }
    var isRemoved: Bool { removed == true }

    var movie: TMDBMovie {
        TMDBMovie(id: tmdb_id, title: title, release_date: year, poster_path: poster, backdrop_path: backdrop,
                  overview: overview, vote_average: rating)
    }
}

/// "My list": films to watch later, shared with the PC. When one of them shows up on the
/// Drive it becomes available and the phone shows a notification.
final class Watchlist: ObservableObject {
    static let shared = Watchlist()

    @Published private(set) var items: [Int: WatchItem] = [:]
    private let url = AppPaths.support.appendingPathComponent("watchlist.json")

    init() {
        if let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode([Int: WatchItem].self, from: data) {
            items = saved
        }
    }

    /// Visible entries, most recently added first.
    var list: [WatchItem] {
        items.values.filter { !$0.isRemoved }.sorted { $0.added > $1.added }
    }

    func contains(_ id: Int) -> Bool { items[id].map { !$0.isRemoved } ?? false }

    func add(_ m: TMDBMovie) {
        let now = Date().timeIntervalSince1970
        items[m.id] = WatchItem(tmdb_id: m.id, title: m.title ?? "Sans titre", year: m.year, overview: m.overview,
                                poster: m.poster_path, backdrop: m.backdrop_path, rating: m.vote_average,
                                added: now, updated: now, removed: nil)
        persist()
        Notifier.requestPermission()
        Task { @MainActor in await Sync.shared.run() }
    }

    func remove(_ id: Int) {
        guard var item = items[id] else { return }
        item.removed = true
        item.updated = Date().timeIntervalSince1970
        items[id] = item
        persist()
        Task { @MainActor in await Sync.shared.run() }
    }

    func toggle(_ m: TMDBMovie) {
        if contains(m.id) { remove(m.id) } else { add(m) }
    }

    func export() -> [WatchItem] { Array(items.values) }

    func merge(_ remote: [WatchItem]) {
        var changed = false
        for r in remote {
            if let local = items[r.tmdb_id], local.updated >= r.updated { continue }
            items[r.tmdb_id] = r
            changed = true
        }
        if changed { persist() }
    }

    /// Library film matching a list entry, if the film is on the Drive.
    func film(for tmdbID: Int, in library: Library) -> Film? {
        library.films.first { library.meta[$0.id]?.tmdbID == tmdbID }
    }

    /// Notifies once for each list film that just arrived on the Drive.
    @MainActor
    func notifyArrivals(_ library: Library) {
        var notified = Set(UserDefaults.standard.array(forKey: "notifiedArrivals") as? [Int] ?? [])
        for item in list where !notified.contains(item.tmdb_id) {
            guard film(for: item.tmdb_id, in: library) != nil else { continue }
            notified.insert(item.tmdb_id)
            Notifier.send(title: "Disponible sur ton Drive", body: "« \(item.title) » de ta liste est prêt à être téléchargé.")
        }
        UserDefaults.standard.set(Array(notified), forKey: "notifiedArrivals")
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: url) }
    }
}

enum Notifier {
    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    static func send(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

/// TMDB browsing for the Discover tab.
enum Discover {
    struct Page: Decodable { let results: [TMDBMovie] }
    struct Genre: Decodable, Hashable, Identifiable { let id: Int; let name: String }
    private struct GenreList: Decodable { let genres: [Genre] }

    struct Provider: Decodable, Hashable, Identifiable {
        let provider_id: Int
        let provider_name: String
        let logo_path: String?
        var id: Int { provider_id }
        var logoURL: URL? { logo_path.flatMap { URL(string: TMDB.images + "/w92" + $0) } }
    }

    struct Availability: Decodable, Hashable {
        let link: String?
        let flatrate: [Provider]?
        let free: [Provider]?
        let ads: [Provider]?
        let rent: [Provider]?
        let buy: [Provider]?
    }

    private struct Providers: Decodable { let results: [String: Availability] }
    private struct Videos: Decodable {
        struct Video: Decodable { let key: String; let site: String; let type: String; let iso_639_1: String? }
        let results: [Video]
    }

    static func list(_ path: String, _ params: [String: String] = [:]) async -> [TMDBMovie] {
        guard let data = await TMDB.raw(path, params), let page = try? JSONDecoder().decode(Page.self, from: data) else { return [] }
        return page.results.filter { $0.poster_path != nil }
    }

    static func search(_ query: String) async -> [TMDBMovie] {
        await list("/search/movie", ["query": query])
    }

    static func genres() async -> [Genre] {
        guard let data = await TMDB.raw("/genre/movie/list", [:]),
              let list = try? JSONDecoder().decode(GenreList.self, from: data) else { return [] }
        return list.genres
    }

    static func availability(_ id: Int) async -> Availability? {
        guard let data = await TMDB.raw("/movie/\(id)/watch/providers", [:]),
              let p = try? JSONDecoder().decode(Providers.self, from: data) else { return nil }
        return p.results["FR"]
    }

    /// YouTube trailer, French first.
    static func trailer(_ id: Int) async -> URL? {
        for lang in ["fr-FR", "en-US"] {
            guard let data = await TMDB.raw("/movie/\(id)/videos", ["language": lang]),
                  let v = try? JSONDecoder().decode(Videos.self, from: data) else { continue }
            if let t = v.results.first(where: { $0.site == "YouTube" && $0.type == "Trailer" }) {
                return URL(string: "https://www.youtube.com/watch?v=" + t.key)
            }
        }
        return nil
    }
}
