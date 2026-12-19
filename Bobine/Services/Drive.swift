import Foundation

struct DriveFile: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let mimeType: String
    let size: String?
    let createdTime: String?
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
    /// When the film arrived on the Drive (ISO 8601 strings sort chronologically).
    var addedKey: String { createdTime ?? modifiedTime ?? "" }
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
    static let upload = "https://www.googleapis.com/upload/drive/v3"
    static let folderMime = "application/vnd.google-apps.folder"

    private struct FileList: Decodable {
        let files: [DriveFile]
        let nextPageToken: String?
    }

    private static func send(_ req: URLRequest) async throws -> Data {
        var req = req
        let token = try await GoogleAuth.shared.token()
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 30
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            if code == 401 { GoogleAuth.shared.invalidate() }
            throw DriveError.http(code, String(data: data, encoding: .utf8) ?? "")
        }
        return data
    }

    private static func get<T: Decodable>(_ path: String, _ query: [String: String]) async throws -> T {
        var c = URLComponents(string: api + path)!
        c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        return try JSONDecoder().decode(T.self, from: try await send(URLRequest(url: c.url!)))
    }

    private static func quoted(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'") + "'"
    }

    /// The folder called `name` at the top of "My Drive" (Bobine on the PC uses "Films").
    static func folderID(named name: String) async throws -> String? {
        let q = "name = \(quoted(name)) and mimeType = '\(folderMime)' and 'root' in parents and trashed = false"
        let list: FileList = try await get("/files", ["q": q, "fields": "files(id,name,mimeType)", "pageSize": "10"])
        return list.files.first?.id
    }

    static func children(of folder: String) async throws -> [DriveFile] {
        var out: [DriveFile] = []
        var page: String?
        repeat {
            var q = [
                "q": "'\(folder)' in parents and trashed = false",
                "fields": "nextPageToken,files(id,name,mimeType,size,createdTime,modifiedTime,thumbnailLink,videoMediaMetadata)",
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

    static func download(_ id: String) async throws -> Data {
        try await send(URLRequest(url: URL(string: api + "/files/\(id)?alt=media")!))
    }

    /// A folder this app created (found by its private tag), or nil.
    static func appFolder(named name: String, tag: String) async throws -> String? {
        let q = "name = \(quoted(name)) and mimeType = '\(folderMime)' and trashed = false and appProperties has { key='bobine' and value=\(quoted(tag)) }"
        let list: FileList = try await get("/files", ["q": q, "fields": "files(id,name,mimeType)", "pageSize": "10"])
        return list.files.first?.id
    }

    static func createFolder(named name: String, tag: String) async throws -> String {
        var req = URLRequest(url: URL(string: api + "/files?fields=id")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["name": name, "mimeType": folderMime, "parents": ["root"], "appProperties": ["bobine": tag]]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let json = try JSONSerialization.jsonObject(with: try await send(req)) as? [String: Any]
        guard let id = json?["id"] as? String else { throw DriveError.http(0, "no id") }
        return id
    }

    /// Creates a JSON file in `folder` and returns its id.
    static func createJSON(named name: String, in folder: String, data: Data) async throws -> String {
        let boundary = "bobine-" + UUID().uuidString
        var req = URLRequest(url: URL(string: upload + "/files?uploadType=multipart&fields=id")!)
        req.httpMethod = "POST"
        req.setValue("multipart/related; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let meta = try JSONSerialization.data(withJSONObject: ["name": name, "parents": [folder], "mimeType": "application/json"])
        var body = Data()
        body.append("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".data(using: .utf8)!)
        body.append(meta)
        body.append("\r\n--\(boundary)\r\nContent-Type: application/json\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body
        let json = try JSONSerialization.jsonObject(with: try await send(req)) as? [String: Any]
        guard let id = json?["id"] as? String else { throw DriveError.http(0, "no id") }
        return id
    }

    static func updateJSON(_ id: String, data: Data) async throws {
        var req = URLRequest(url: URL(string: upload + "/files/\(id)?uploadType=media")!)
        req.httpMethod = "PATCH"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = data
        _ = try await send(req)
    }
}

enum TMDB {
    static let images = "https://image.tmdb.org/t/p"

    private struct Search: Decodable {
        struct Movie: Decodable { let id: Int }
        let results: [Movie]
    }

    private struct Details: Decodable {
        struct Genre: Decodable { let name: String }
        struct Credits: Decodable {
            struct Cast: Decodable { let name: String; let character: String?; let profile_path: String? }
            struct Crew: Decodable { let name: String; let job: String? }
            let cast: [Cast]
            let crew: [Crew]
        }
        let id: Int
        let title: String?
        let original_title: String?
        let overview: String?
        let tagline: String?
        let release_date: String?
        let runtime: Int?
        let poster_path: String?
        let backdrop_path: String?
        let vote_average: Double?
        let genres: [Genre]?
        let credits: Credits?
    }

    static func raw(_ path: String, _ params: [String: String]) async -> Data? {
        await request(path, params)
    }

    private static func request(_ path: String, _ params: [String: String]) async -> Data? {
        let key = Config.tmdbKey
        guard !key.isEmpty else { return nil }
        var c = URLComponents(string: "https://api.themoviedb.org/3" + path)!
        var items = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        if params["language"] == nil { items.append(URLQueryItem(name: "language", value: "fr-FR")) }
        let bearer = key.hasPrefix("eyJ")
        if !bearer { items.append(URLQueryItem(name: "api_key", value: key)) }
        c.queryItems = items
        var req = URLRequest(url: c.url!)
        req.timeoutInterval = 20
        if bearer { req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        guard let result = try? await URLSession.shared.data(for: req),
              (result.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return result.0
    }

    /// Poster, summary, genres and cast for a film. nil when offline (try again later).
    static func lookup(title: String, year: Int?) async -> FilmMeta? {
        var params = ["query": title]
        if let year { params["year"] = String(year) }
        guard let data = await request("/search/movie", params),
              let search = try? JSONDecoder().decode(Search.self, from: data) else { return nil }
        guard let first = search.results.first else {
            if year != nil { return await lookup(title: title, year: nil) }
            return FilmMeta(none: true)
        }
        guard let dData = await request("/movie/\(first.id)", ["append_to_response": "credits"]),
              let d = try? JSONDecoder().decode(Details.self, from: dData) else { return nil }
        var meta = FilmMeta()
        meta.tmdbID = d.id
        meta.title = d.title
        meta.originalTitle = d.original_title
        meta.overview = d.overview
        meta.tagline = d.tagline
        meta.releaseDate = d.release_date
        meta.runtime = d.runtime
        meta.poster = d.poster_path
        meta.backdrop = d.backdrop_path
        meta.rating = d.vote_average
        meta.genres = (d.genres ?? []).map(\.name)
        meta.director = d.credits?.crew.first(where: { $0.job == "Director" })?.name
        meta.cast = (d.credits?.cast ?? []).prefix(12).map { CastMember(name: $0.name, character: $0.character, profile: $0.profile_path) }
        return meta
    }
}
