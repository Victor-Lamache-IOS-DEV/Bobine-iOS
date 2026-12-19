import Foundation
import Security

enum Config {
    /// Victor's Google OAuth client (type iOS). Not a secret: it only identifies the app to Google.
    private static let defaultClientID = "463421176684-fv5v5fo0d0vdm4rehm18jp6aq2i30rs2.apps.googleusercontent.com"

    private static var builtIn: String? {
        if let v = Bundle.main.object(forInfoDictionaryKey: "BobineGoogleClientID") as? String,
           v.hasSuffix(".apps.googleusercontent.com") { return v }
        return defaultClientID
    }

    /// True when the Google client ID was baked into the app at build time.
    static var hasBuiltInClientID: Bool { builtIn != nil }

    static var googleClientID: String {
        if let b = builtIn { return b }
        return (UserDefaults.standard.string(forKey: "googleClientID") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var folderName: String {
        let v = (UserDefaults.standard.string(forKey: "driveFolder") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return v.isEmpty ? "Films" : v
    }

    /// TMDB key baked in at build time from the BOBINE_TMDB_KEY secret (empty if the secret is missing).
    static var builtInTMDBKey: String {
        let v = (Bundle.main.object(forInfoDictionaryKey: "BobineTMDBKey") as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return v.isEmpty || v.hasPrefix("$") ? "" : v
    }

    /// Posters, summaries, genres. A key typed in Settings replaces the built-in one.
    static var tmdbKey: String {
        let custom = (UserDefaults.standard.string(forKey: "tmdbKey") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? builtInTMDBKey : custom
    }

    /// Name of the Drive folder (at the top of My Drive) where the PC and the iPhone share their progress.
    static let syncFolderName = "Bobine Sync"

    static var deleteAfterWatching: Bool {
        UserDefaults.standard.object(forKey: "deleteAfterWatching") as? Bool ?? true
    }
}

enum AppPaths {
    static let support: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Bobine", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    /// Downloaded films. Excluded from iCloud backups: they are already on Google Drive.
    static let films: URL = {
        var u = support.appendingPathComponent("Films", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? u.setResourceValues(values)
        return u
    }()

    static var freeSpace: Int64 {
        let v = try? support.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return v?.volumeAvailableCapacityForImportantUsage ?? 0
    }
}

enum Keychain {
    private static func base(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "bobine",
         kSecAttrAccount as String: key]
    }

    static func set(_ value: String?, for key: String) {
        SecItemDelete(base(key) as CFDictionary)
        guard let value else { return }
        var add = base(key)
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        var q = base(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

enum Format {
    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func duration(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        let h = s / 3600, m = (s % 3600) / 60
        return h > 0 ? "\(h) h \(String(format: "%02d", m))" : "\(m) min"
    }

    static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
