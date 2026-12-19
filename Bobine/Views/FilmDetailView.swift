import SwiftUI

/// Page of a film from the Drive.
struct FilmDetailView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var watch: WatchState
    @EnvironmentObject private var router: Router
    @Environment(\.openURL) private var openURL
    let film: Film

    @State private var confirmDelete = false
    @State private var trailer: URL?

    private var meta: FilmMeta? { library.meta[film.id] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                VStack(alignment: .leading, spacing: 16) {
                    facts
                    actions
                    if let tagline = meta?.tagline, !tagline.isEmpty {
                        Text(tagline).font(.subheadline.italic()).foregroundStyle(Color(white: 0.75))
                    }
                    if let overview = meta?.overview, !overview.isEmpty {
                        Text(overview).foregroundStyle(Color(white: 0.88))
                    }
                    credits
                    fileInfo
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
            }
            .padding(.bottom, 30)
        }
        .background(Color.black)
        .ignoresSafeArea(edges: .top)
        .presentationDragIndicator(.visible)
        .confirmationDialog("Supprimer du téléphone ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer (\(Format.size(film.file.bytes)))", role: .destructive) { downloads.delete(film.id) }
        } message: {
            Text("Le film reste sur ton Google Drive, tu pourras le retélécharger.")
        }
        .task {
            if let id = meta?.tmdbID { trailer = await Discover.trailer(id) }
        }
    }

    private var header: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 300)
            .overlay(alignment: .top) { Poster(film: film, wide: true).frame(height: 260) }
            .overlay {
                LinearGradient(colors: [.clear, .black.opacity(0.2), .black], startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) { headerText }
            .clipped()
    }

    private var headerText: some View {
            HStack(alignment: .bottom, spacing: 14) {
                Poster(film: film)
                    .frame(width: 92, height: 138)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .shadow(radius: 10)
                VStack(alignment: .leading, spacing: 4) {
                    Text(library.title(film)).font(.title2.bold()).lineLimit(3)
                    if let original = meta?.originalTitle, original != library.title(film) {
                        Text(original).font(.footnote).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 6)
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if let y = library.year(film) { Text(String(y)) }
                if let d = library.runtime(film) { Text(Format.duration(d)) }
                if let q = film.quality { Pill(text: q) }
                if let r = meta?.rating, r > 0 {
                    Label(String(format: "%.1f", r), systemImage: "star.fill").labelStyle(.titleAndIcon)
                }
                if watch.isWatched(film.id) { Label("Vu", systemImage: "checkmark.circle.fill") }
            }
            .font(.subheadline)
            .foregroundStyle(Theme.secondary)
            if !library.genres(film).isEmpty {
                Text(library.genres(film).joined(separator: " • ")).font(.footnote).foregroundStyle(Theme.secondary)
            }
        }
    }

    @ViewBuilder private var actions: some View {
        if downloads.isLocal(film.id) {
            VStack(spacing: 10) {
                let resume = watch.resumePosition(film.id)
                Button { router.play(film) } label: {
                    Label(resume > 0 ? "Reprendre à \(Format.clock(resume))" : "Lecture", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(BigButton(primary: true))
                if let f = watch.fraction(film.id) { ProgressLine(value: f) }
                HStack(spacing: 10) {
                    if resume > 0 {
                        Button { router.play(film, fromStart: true) } label: {
                            Label("Depuis le début", systemImage: "backward.end.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(BigButton(primary: false))
                    }
                    Button { confirmDelete = true } label: {
                        Label("Supprimer", systemImage: "trash").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(BigButton(primary: false))
                }
                secondaryRow
            }
        } else if let job = downloads.jobs[film.id] {
            VStack(alignment: .leading, spacing: 10) {
                ProgressView(value: job.fraction).tint(Theme.red)
                if let failed = job.failed {
                    Text(failed).font(.footnote).foregroundStyle(.orange)
                    HStack(spacing: 10) {
                        Button { downloads.start(film) } label: {
                            Label("Réessayer", systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(BigButton(primary: true))
                        Button { downloads.cancel(film.id) } label: { Text("Annuler").frame(maxWidth: .infinity) }
                            .buttonStyle(BigButton(primary: false))
                    }
                } else {
                    DownloadStats(job: job)
                    Button { downloads.cancel(film.id) } label: {
                        Label("Annuler le téléchargement", systemImage: "xmark").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(BigButton(primary: false))
                }
                secondaryRow
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Button { downloads.start(film) } label: {
                    Label("Télécharger" + (film.file.bytes > 0 ? " · \(Format.size(film.file.bytes))" : ""),
                          systemImage: "arrow.down.circle.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(BigButton(primary: true))
                if film.file.bytes > AppPaths.freeSpace {
                    Text("Pas assez de place : \(Format.size(AppPaths.freeSpace)) libres.").font(.caption).foregroundStyle(.orange)
                }
                secondaryRow
            }
        }
    }

    private var secondaryRow: some View {
        HStack(spacing: 10) {
            Button {
                watch.setWatched(film.id, !watch.isWatched(film.id))
                Task { @MainActor in await Sync.shared.run() }
            } label: {
                Label(watch.isWatched(film.id) ? "Vu" : "Pas vu", systemImage: watch.isWatched(film.id) ? "eye.fill" : "eye")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(BigButton(primary: false))
            if let trailer {
                Button { openURL(trailer) } label: {
                    Label("Bande-annonce", systemImage: "play.rectangle").frame(maxWidth: .infinity)
                }
                .buttonStyle(BigButton(primary: false))
            }
        }
    }

    @ViewBuilder private var credits: some View {
        if let director = meta?.director {
            (Text("Réalisation  ").foregroundColor(Theme.secondary) + Text(director)).font(.subheadline)
        }
        if let cast = meta?.cast, !cast.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Casting").font(.headline)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(cast, id: \.self) { person in
                            VStack(spacing: 4) {
                                ZStack {
                                    Theme.raised
                                    RemoteImage(url: person.photoURL) {
                                        Image(systemName: "person.fill").foregroundStyle(Theme.faint)
                                    }
                                }
                                .frame(width: 72, height: 72)
                                .clipShape(Circle())
                                Text(person.name).font(.caption2.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
                                if let c = person.character, !c.isEmpty {
                                    Text(c).font(.caption2).foregroundStyle(Theme.secondary).lineLimit(1)
                                }
                            }
                            .frame(width: 84)
                        }
                    }
                }
            }
        }
    }

    private var fileInfo: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(film.file.name).textSelection(.enabled)
            HStack(spacing: 6) {
                Text(Format.size(film.file.bytes))
                if !film.subtitles.isEmpty { Text("· \(film.subtitles.count) sous-titre\(film.subtitles.count > 1 ? "s" : "") .srt") }
            }
        }
        .font(.caption2)
        .foregroundStyle(Theme.faint)
        .padding(.top, 8)
    }
}

struct DownloadStats: View {
    let job: Downloads.Job

    var body: some View {
        HStack {
            Text("\(Format.size(job.received)) sur \(Format.size(job.total))")
            Spacer()
            if job.speed > 0 {
                Text("\(Format.size(Int64(job.speed)))/s")
                if job.total > job.received {
                    Text("· \(Format.clock(Double(job.total - job.received) / job.speed))")
                }
            } else {
                Text("Démarrage…")
            }
        }
        .font(.footnote.monospacedDigit())
        .foregroundStyle(Theme.secondary)
    }
}
