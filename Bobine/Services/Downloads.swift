import Foundation

/// Downloads films straight from Google Drive with a background URLSession:
/// they keep going when you leave the app or lock the phone.
final class Downloads: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = Downloads()

    struct Job {
        var received: Int64 = 0
        var total: Int64 = 0
        var speed: Double = 0 // bytes per second
        var failed: String?

        var fraction: Double { total > 0 ? min(1, Double(received) / Double(total)) : 0 }
    }

    struct LocalCopy: Codable {
        var file: String
        var subtitles: [String]
        var bytes: Int64
    }

    @Published private(set) var jobs: [String: Job] = [:]
    @Published private(set) var local: [String: LocalCopy] = [:]
    var backgroundCompletion: (() -> Void)?

    private var samples: [String: (date: Date, bytes: Int64)] = [:]
    private var resumeData: [String: Data] = [:]
    private var pendingSubtitles: [String: [String]] = [:]
    private let indexURL = AppPaths.support.appendingPathComponent("downloads.json")

    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.background(withIdentifier: "com.victorlamache.bobinedev.downloads")
        cfg.isDiscretionary = false
        cfg.sessionSendsLaunchEvents = true
        cfg.allowsCellularAccess = true
        cfg.allowsExpensiveNetworkAccess = true
        cfg.allowsConstrainedNetworkAccess = true
        cfg.timeoutIntervalForResource = 60 * 60 * 24
        return URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }()

    override init() {
        super.init()
        if let data = try? Data(contentsOf: indexURL),
           let saved = try? JSONDecoder().decode([String: LocalCopy].self, from: data) {
            local = saved.filter { FileManager.default.fileExists(atPath: AppPaths.films.appendingPathComponent($0.value.file).path) }
        }
        session.getAllTasks { tasks in
            DispatchQueue.main.async {
                for task in tasks where task.state == .running {
                    guard let id = Self.filmID(task) else { continue }
                    self.jobs[id] = Job(received: task.countOfBytesReceived, total: task.countOfBytesExpectedToReceive)
                }
            }
        }
    }

    // MARK: - Public

    func isLocal(_ id: String) -> Bool { local[id] != nil }

    func fileURL(_ id: String) -> URL? {
        local[id].map { AppPaths.films.appendingPathComponent($0.file) }
    }

    func subtitleURLs(_ id: String) -> [URL] {
        (local[id]?.subtitles ?? []).map { AppPaths.films.appendingPathComponent($0) }
    }

    var usedSpace: Int64 { local.values.reduce(0) { $0 + $1.bytes } }

    @MainActor
    func start(_ film: Film) {
        if let job = jobs[film.id], job.failed == nil { return }
        if film.file.bytes > 0, film.file.bytes > AppPaths.freeSpace {
            jobs[film.id] = Job(total: film.file.bytes, failed: "Pas assez de place sur le téléphone (\(Format.size(film.file.bytes)) nécessaires).")
            return
        }
        jobs[film.id] = Job(total: film.file.bytes)
        samples[film.id] = nil
        let saved = resumeData.removeValue(forKey: film.id)
        Task { @MainActor in
            do {
                let task: URLSessionDownloadTask
                if let saved {
                    task = session.downloadTask(withResumeData: saved)
                } else {
                    task = session.downloadTask(with: try await Drive.mediaRequest(film.id))
                }
                task.taskDescription = film.id + "|" + film.file.name
                task.resume()
                for sub in film.subtitles {
                    await downloadSubtitle(sub, filmID: film.id)
                }
            } catch {
                var job = jobs[film.id] ?? Job()
                job.failed = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                jobs[film.id] = job
            }
        }
    }

    @MainActor
    func cancel(_ id: String) {
        session.getAllTasks { tasks in
            tasks.filter { Self.filmID($0) == id }.forEach { $0.cancel() }
        }
        jobs[id] = nil
        resumeData[id] = nil
        for name in pendingSubtitles.removeValue(forKey: id) ?? [] {
            try? FileManager.default.removeItem(at: AppPaths.films.appendingPathComponent(name))
        }
    }

    /// Removes the film from the phone. It stays on Google Drive.
    @MainActor
    func delete(_ id: String) {
        guard let copy = local[id] else { return }
        for name in [copy.file] + copy.subtitles {
            try? FileManager.default.removeItem(at: AppPaths.films.appendingPathComponent(name))
        }
        local[id] = nil
        save()
    }

    @MainActor
    func deleteAll() {
        for id in Array(local.keys) { delete(id) }
    }

    // MARK: - Private

    private static func filmID(_ task: URLSessionTask) -> String? {
        task.taskDescription?.components(separatedBy: "|").first
    }

    private func save() {
        if let data = try? JSONEncoder().encode(local) { try? data.write(to: indexURL) }
    }

    @MainActor
    private func downloadSubtitle(_ file: DriveFile, filmID: String) async {
        do {
            let (tmp, resp) = try await URLSession.shared.download(for: try await Drive.mediaRequest(file.id))
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { return }
            let name = filmID + "_" + file.name
            let dest = AppPaths.films.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: tmp, to: dest)
            if var copy = local[filmID] {
                copy.subtitles.append(name)
                local[filmID] = copy
                save()
            } else {
                pendingSubtitles[filmID, default: []].append(name)
            }
        } catch {
            // A missing subtitle file never blocks the film.
        }
    }

    // MARK: - URLSessionDownloadDelegate (called on a background queue)

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = Self.filmID(downloadTask) else { return }
        DispatchQueue.main.async {
            let now = Date()
            var job = self.jobs[id] ?? Job()
            if let last = self.samples[id] {
                let dt = now.timeIntervalSince(last.date)
                guard dt >= 0.5 else { return } // refresh the screen twice a second, not on every packet
                let instant = Double(totalBytesWritten - last.bytes) / dt
                job.speed = job.speed > 0 ? job.speed * 0.6 + instant * 0.4 : instant
            }
            self.samples[id] = (now, totalBytesWritten)
            job.received = totalBytesWritten
            if totalBytesExpectedToWrite > 0 { job.total = totalBytesExpectedToWrite }
            job.failed = nil
            self.jobs[id] = job
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let parts = downloadTask.taskDescription?.components(separatedBy: "|"), parts.count >= 2 else { return }
        let id = parts[0]
        let name = parts[1...].joined(separator: "|")
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 || status == 206 else {
            DispatchQueue.main.async {
                var job = self.jobs[id] ?? Job()
                job.failed = status == 401 || status == 403
                    ? "Google Drive a refusé le téléchargement (\(status)). Réessaie."
                    : "Erreur Google Drive (\(status)). Réessaie."
                self.jobs[id] = job
                self.resumeData[id] = nil
            }
            return
        }
        // The temporary file disappears when this method returns: move it now.
        let fileName = id + "_" + name
        let dest = AppPaths.films.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.moveItem(at: location, to: dest)
        } catch {
            DispatchQueue.main.async {
                var job = self.jobs[id] ?? Job()
                job.failed = "Impossible d'enregistrer le film : \(error.localizedDescription)"
                self.jobs[id] = job
            }
            return
        }
        let bytes = (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? NSNumber)?.int64Value ?? 0
        DispatchQueue.main.async {
            self.jobs[id] = nil
            self.samples[id] = nil
            self.local[id] = LocalCopy(file: fileName, subtitles: self.pendingSubtitles.removeValue(forKey: id) ?? [], bytes: bytes)
            self.save()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let id = Self.filmID(task) else { return }
        let nsError = error as NSError
        let data = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        DispatchQueue.main.async {
            if nsError.code == NSURLErrorCancelled && data == nil {
                self.jobs[id] = nil // cancelled by the user
                return
            }
            if let data { self.resumeData[id] = data }
            var job = self.jobs[id] ?? Job()
            job.failed = "Téléchargement interrompu : \(error.localizedDescription)"
            job.speed = 0
            self.jobs[id] = job
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            self.backgroundCompletion?()
            self.backgroundCompletion = nil
        }
    }
}
