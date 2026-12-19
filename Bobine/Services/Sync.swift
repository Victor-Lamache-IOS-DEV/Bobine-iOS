import Foundation

/// Shares "where I stopped" with Bobine on the PC, through a small folder on Google Drive:
///   My Drive/Bobine Sync/iphone.json  written by this app
///   My Drive/Bobine Sync/pc.json      written by Bobine on the PC
/// Each side reads the other's file and keeps, film by film, the most recent position.
/// Everything here is best effort: without network the app simply plays and syncs later.
final class Sync: ObservableObject {
    static let shared = Sync()

    @Published private(set) var lastSync: Date?
    @Published private(set) var lastError: String?
    private var running = false

    private struct Payload: Codable {
        var device: String
        var updated: Double
        var films: [String: WatchState.SharedEntry]
        var watchlist: [WatchItem]?
    }

    @MainActor
    func run() async {
        guard !running, GoogleAuth.shared.signedIn else { return }
        running = true
        defer { running = false }
        let films = Library.shared.films
        do {
            let folder = try await folderID()
            // 1. Pull the other devices' progress.
            for file in try await Drive.children(of: folder) where file.name.hasSuffix(".json") && file.name != "iphone.json" {
                let data = try await Drive.download(file.id)
                if let payload = try? JSONDecoder().decode(Payload.self, from: data) {
                    WatchState.shared.merge(payload.films, films: films)
                    Watchlist.shared.merge(payload.watchlist ?? [])
                }
            }
            // 2. Push ours.
            let payload = Payload(device: "iphone", updated: Date().timeIntervalSince1970,
                                  films: WatchState.shared.export(films), watchlist: Watchlist.shared.export())
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(payload)
            if let id = UserDefaults.standard.string(forKey: "syncFileID") {
                do {
                    try await Drive.updateJSON(id, data: data)
                } catch DriveError.http(let code, _) where code == 404 {
                    UserDefaults.standard.set(try await Drive.createJSON(named: "iphone.json", in: folder, data: data), forKey: "syncFileID")
                }
            } else {
                UserDefaults.standard.set(try await Drive.createJSON(named: "iphone.json", in: folder, data: data), forKey: "syncFileID")
            }
            lastSync = Date()
            lastError = nil
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    @MainActor
    private func folderID() async throws -> String {
        if let id = UserDefaults.standard.string(forKey: "syncFolderID") {
            return id
        }
        let id: String
        if let existing = try await Drive.appFolder(named: Config.syncFolderName, tag: "sync") {
            id = existing
        } else {
            id = try await Drive.createFolder(named: Config.syncFolderName, tag: "sync")
        }
        UserDefaults.standard.set(id, forKey: "syncFolderID")
        return id
    }

    /// Forget the cached ids (after signing out, or if the folder was deleted).
    func reset() {
        UserDefaults.standard.removeObject(forKey: "syncFolderID")
        UserDefaults.standard.removeObject(forKey: "syncFileID")
    }
}
