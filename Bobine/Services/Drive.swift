import Foundation

struct DriveFile: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let mimeType: String
    let size: String?
    let modifiedTime: String?
    let thumbnailLink: String?
    let videoMediaMetadata: VideoMeta?

    struct VideoMeta: Codable, Hashable {
        let width: Int?
        let height: Int?
        let durationMillis: String?
    }

    var bytes: Int64 { Int64(size ?? "") ?? 0 }
    var ext: String { (name as NSString).pathExtension.lowercased() }
    var stem: String { (name as NSString).deletingPathExtension }
    var isFolder: Bool { mimeType == "application/vnd.google-apps.folder" }
    var isVideo: Bool { mimeType.hasPrefix("video/") || ["mkv", "mp4", "m4v", "avi", "mov", "ts", "m2ts", "webm", "wmv"].contains(ext) }
    var isSubtitle: Bool { ["srt", "vtt", "ass", "ssa", "sub"].contains(ext) }
}

enum DriveError: LocalizedError {
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .http(let code, _) where code == 401 || code == 403: return "Google Drive a refusé l'accès (\(code)). Reconnecte-toi."
        case .http(let code, _): return "Erreur Google Drive (\(code))."
        }
    }
}

/// The few Google Drive v3 calls Bobine needs.
enum Drive {
    static let api = "https://www.googleapis.com/drive/v3"

    private struct FileList: Decodable {
        let files: [DriveFile]
        let nextPageToken: String?
    }

    private static func get<T: Decodable>(_ path: String, _ query: [String: String]) async throws -> T {
        var c = URLComponents(string: api + path)!
        c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        var req = URLRequest(url: c.url!)
        let token = try await GoogleAuth.shared.token()
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            if code == 401 { GoogleAuth.shared.invalidate() }
            throw DriveError.http(code, String(data: data, encoding: .utf8) ?? "")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// The folder called `name` at the top of "My Drive" (Bobine on the PC uses "Films").
    static func folderID(named name: String) async throws -> String? {
        let escaped = name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
        let q = "name = '\(escaped)' and mimeType = 'application/vnd.google-apps.folder' and 'root' in parents and trashed = false"
        let list: FileList = try await get("/files", ["q": q, "fields": "files(id,name,mimeType)", "pageSize": "10"])
        return list.files.first?.id
    }

    static func children(of folder: String) async throws -> [DriveFile] {
        var out: [DriveFile] = []
        var page: String?
        repeat {
            var q = [
                "q": "'\(folder)' in parents and trashed = false",
                "fields": "nextPageToken,files(id,name,mimeType,size,modifiedTime,thumbnailLink,videoMediaMetadata)",
                "pageSize": "1000",
            ]
            if let page { q["pageToken"] = page }
            let list: FileList = try await get("/files", q)
            out += list.files
            page = list.nextPageToken
        } while page != nil
        return out
    }

    /// Request for a file's bytes, straight from Google's servers.
    static func mediaRequest(_ id: String) async throws -> URLRequest {
        var req = URLRequest(url: URL(string: api + "/files/\(id)?alt=media")!)
        let token = try await GoogleAuth.shared.token()
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        return req
    }
}

enum TMDB {
    static let images = "https://image.tmdb.org/t/p"

    private struct Search: Decodable {
        struct Movie: Decodable {
            let id: Int
            let title: String?
            let overview: String?
            let release_date: String?
            let poster_path: String?
            let backdrop_path: String?
            let vote_average: Double?
        }
        let results: [Movie]
    }

    /// Poster and summary for a film. nil when there is no key or the request failed.
    static func lookup(title: String, year: Int?) async -> FilmMeta? {
        let key = Config.tmdbKey
        guard !key.isEmpty else { return nil }
        var c = URLComponents(string: "https://api.themoviedb.org/3/search/movie")!
        var items = [URLQueryItem(name: "query", value: title), URLQueryItem(name: "language", value: "fr-FR")]
        if let year { items.append(URLQueryItem(name: "year", value: String(year))) }
        let bearer = key.hasPrefix("eyJ")
        if !bearer { items.append(URLQueryItem(name: "api_key", value: key)) }
        c.queryItems = items
        var req = URLRequest(url: c.url!)
        if bearer { req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        guard let result = try? await URLSession.shared.data(for: req),
              (result.1 as? HTTPURLResponse)?.statusCode == 200,
              let search = try? JSONDecoder().decode(Search.self, from: result.0) else { return nil }
        guard let m = search.results.first else {
            if year != nil { return await lookup(title: title, year: nil) }
            return FilmMeta(none: true)
        }
        return FilmMeta(title: m.title, overview: m.overview, poster: m.poster_path, backdrop: m.backdrop_path,
                        rating: m.vote_average, none: false)
    }
}
