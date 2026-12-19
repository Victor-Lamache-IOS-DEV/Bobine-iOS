import Foundation

struct FilmMeta: Codable, Hashable {
    var title: String?
    var overview: String?
    var poster: String?
    var backdrop: String?
    var rating: Double?
    var none: Bool = false

    var posterURL: URL? { poster.flatMap { URL(string: TMDB.images + "/w342" + $0) } }
    var backdropURL: URL? { backdrop.flatMap { URL(string: TMDB.images + "/w780" + $0) } }
}

struct Film: Identifiable, Hashable {
    let file: DriveFile
    let subtitles: [DriveFile]
    let parsedTitle: String
    let year: Int?

    var id: String { file.id }

    init(file: DriveFile, subtitles: [DriveFile]) {
        self.file = file
        self.subtitles = subtitles
        let parsed = NameParser.parse(file.name)
        parsedTitle = parsed.title
        year = parsed.year
    }

    var duration: Double? {
        guard let ms = file.videoMediaMetadata?.durationMillis, let v = Double(ms), v > 0 else { return nil }
        return v / 1000
    }

    var quality: String? {
        guard let h = file.videoMediaMetadata?.height, let w = file.videoMediaMetadata?.width else { return nil }
        if w >= 3000 || h >= 2000 { return "4K" }
        if w >= 1800 || h >= 1000 { return "HD" }
        return nil
    }

    var thumbnailURL: URL? {
        guard let t = file.thumbnailLink else { return nil }
        // Ask Google for a bigger frame than the default 220 px.
        let bigger = t.replacingOccurrences(of: #"=s\d+$"#, with: "=s640", options: .regularExpression)
        return URL(string: bigger)
    }
}

enum NameParser {
    private static let tags = #"(?i)\b(2160p|1080p|720p|480p|4k|uhd|hdr|dv|bluray|blu ray|brrip|bdrip|web ?dl|webrip|hdrip|dvdrip|remux|x264|x265|h264|h265|hevc|10bit|multi|vff|vfq|vf|vostfr|truefrench|french|subfrench|ac3|eac3|dts|aac|atmos)\b"#

    static func parse(_ filename: String) -> (title: String, year: Int?) {
        var stem = (filename as NSString).deletingPathExtension
        stem = stem.replacingOccurrences(of: "[._]", with: " ", options: .regularExpression)
        if let r = stem.range(of: #"[\(\[]?\b(19[2-9][0-9]|20[0-9]{2})\b[\)\]]?"#, options: .regularExpression) {
            let title = clean(String(stem[..<r.lowerBound]))
            if !title.isEmpty {
                return (title, Int(stem[r].filter(\.isNumber)))
            }
        }
        if let r = stem.range(of: tags, options: .regularExpression) {
            stem = String(stem[..<r.lowerBound])
        }
        let title = clean(stem)
        return (title.isEmpty ? filename : title, nil)
    }

    private static func clean(_ s: String) -> String {
        s.replacingOccurrences(of: #"[\s\-\[\(]+$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}
