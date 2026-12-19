import SwiftUI

struct DownloadsView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var watch: WatchState
    @EnvironmentObject private var router: Router

    private var active: [Film] { library.films.filter { downloads.jobs[$0.id] != nil } }
    private var local: [Film] { library.films.filter { downloads.isLocal($0.id) } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    StorageBar(used: downloads.usedSpace, free: AppPaths.freeSpace)
                        .listRowBackground(Theme.card)
                }
                if !active.isEmpty {
                    Section("En cours") {
                        ForEach(active) { film in
                            ActiveRow(film: film).listRowBackground(Theme.card)
                        }
                    }
                }
                Section(local.isEmpty ? "" : "Sur ce téléphone") {
                    if local.isEmpty && active.isEmpty {
                        EmptyState(icon: "arrow.down.circle", title: "Aucun film sur le téléphone",
                                   message: "Ouvre un film et touche « Télécharger ». Il sera lisible sans connexion, puis supprimé quand tu l'auras fini.")
                            .listRowBackground(Color.clear)
                    }
                    ForEach(local) { film in
                        LocalRow(film: film)
                            .listRowBackground(Theme.card)
                            .swipeActions {
                                Button(role: .destructive) { downloads.delete(film.id) } label: { Label("Supprimer", systemImage: "trash") }
                            }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.black)
            .navigationTitle("Téléchargements")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsButton() } }
        }
    }
}

struct StorageBar: View {
    let used: Int64
    let free: Int64

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                let total = max(1, Double(used + free))
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.15))
                    Capsule().fill(Theme.red).frame(width: max(4, geo.size.width * Double(used) / total))
                }
            }
            .frame(height: 8)
            HStack {
                Label("Films : \(Format.size(used))", systemImage: "film").foregroundStyle(.white)
                Spacer()
                Text("Libre : \(Format.size(free))").foregroundStyle(Theme.secondary)
            }
            .font(.footnote)
        }
        .padding(.vertical, 6)
    }
}

private struct ActiveRow: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var router: Router
    let film: Film

    var body: some View {
        if let job = downloads.jobs[film.id] {
            HStack(spacing: 12) {
                Poster(film: film).frame(width: 50, height: 75).clipShape(RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 6) {
                    Text(library.title(film)).font(.subheadline.weight(.semibold)).lineLimit(1)
                    ProgressView(value: job.fraction).tint(job.failed == nil ? Theme.red : .orange)
                    if let failed = job.failed {
                        Text(failed).font(.caption).foregroundStyle(.orange).lineLimit(2)
                    } else {
                        DownloadStats(job: job)
                    }
                }
                if job.failed != nil {
                    Button { downloads.start(film) } label: { Image(systemName: "arrow.clockwise.circle.fill").font(.title2) }
                        .buttonStyle(.plain)
                }
                Button { downloads.cancel(film.id) } label: { Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(Theme.secondary) }
                    .buttonStyle(.plain)
            }
            .contentShape(Rectangle())
            .onTapGesture { router.film = film }
        }
    }
}

private struct LocalRow: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var watch: WatchState
    @EnvironmentObject private var router: Router
    let film: Film

    private var details: String {
        var parts: [String] = []
        if let y = library.year(film) { parts.append(String(y)) }
        if let q = film.quality { parts.append(q) }
        parts.append(Format.size(downloads.local[film.id]?.bytes ?? film.file.bytes))
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Poster(film: film).frame(width: 50, height: 75).clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 4) {
                Text(library.title(film)).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(details)
                    .font(.caption).foregroundStyle(Theme.secondary)
                if let f = watch.fraction(film.id) {
                    ProgressLine(value: f).frame(width: 120)
                }
            }
            Spacer()
            Button { router.play(film) } label: { Image(systemName: "play.circle.fill").font(.system(size: 34)) }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
        }
        .contentShape(Rectangle())
        .onTapGesture { router.film = film }
    }
}
