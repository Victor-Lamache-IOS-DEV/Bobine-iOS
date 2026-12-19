import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var watch: WatchState

    @State private var search = ""
    @State private var selected: Film?
    @State private var playing: Film?
    @State private var showSettings = false
    @State private var toast: String?

    private let grid = [GridItem(.adaptive(minimum: 104), spacing: 12)]

    private var filtered: [Film] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return library.films }
        return library.films.filter { library.title($0).localizedCaseInsensitiveContains(q) || $0.file.name.localizedCaseInsensitiveContains(q) }
    }

    private var onPhone: [Film] {
        library.films.filter { downloads.isLocal($0.id) || downloads.jobs[$0.id] != nil }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if let error = library.error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                    }
                    if search.isEmpty && !onPhone.isEmpty {
                        row("Sur ce téléphone", onPhone)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text(search.isEmpty ? "Tous les films" : "Résultats").font(.title3.bold())
                        if filtered.isEmpty {
                            Text(library.loading ? "Chargement du Drive…" : "Aucun film dans le dossier « \(Config.folderName) » du Drive.")
                                .foregroundStyle(Theme.secondary)
                                .padding(.vertical, 40)
                                .frame(maxWidth: .infinity)
                        } else {
                            LazyVGrid(columns: grid, spacing: 18) {
                                ForEach(filtered) { film in
                                    PosterCard(film: film).onTapGesture { selected = film }
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Color.black)
            .refreshable { await library.refresh() }
            .searchable(text: $search, prompt: "Rechercher un film")
            .navigationTitle("Bobine")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
                ToolbarItem(placement: .topBarLeading) {
                    if library.loading { ProgressView() }
                }
            }
            .sheet(item: $selected) { film in
                FilmDetailView(film: film) { toPlay in
                    selected = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { playing = toPlay }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .fullScreenCover(item: $playing) { film in
                if let url = downloads.fileURL(film.id) {
                    PlayerView(film: film, title: library.title(film), url: url,
                               subtitles: downloads.subtitleURLs(film.id)) { finished in
                        playing = nil
                        if finished && Config.deleteAfterWatching {
                            downloads.delete(film.id)
                            show("Film terminé : supprimé du téléphone, il reste sur ton Drive.")
                        }
                    }
                } else {
                    Color.black.onAppear { playing = nil }
                }
            }
            .overlay(alignment: .bottom) {
                if let toast {
                    Text(toast)
                        .font(.subheadline)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.bottom, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .task {
            if Date().timeIntervalSince(library.lastRefresh) > 60 { await library.refresh() }
        }
    }

    private func row(_ title: String, _ films: [Film]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title3.bold())
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(films) { film in
                        PosterCard(film: film).frame(width: 112).onTapGesture { selected = film }
                    }
                }
            }
        }
    }

    private func show(_ message: String) {
        withAnimation { toast = message }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            withAnimation { if toast == message { toast = nil } }
        }
    }
}

struct PosterCard: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var watch: WatchState
    let film: Film

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Poster(film: film)
                .aspectRatio(2 / 3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .topTrailing) { badge.padding(6) }
                .overlay(alignment: .bottom) {
                    if let f = watch.fraction(film.id) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(Color.white.opacity(0.25))
                                Rectangle().fill(Theme.red).frame(width: geo.size.width * f)
                            }
                        }
                        .frame(height: 3)
                        .clipShape(RoundedRectangle(cornerRadius: 2))
                        .padding(6)
                    }
                }
            Text(library.title(film))
                .font(.caption.weight(.medium))
                .lineLimit(2)
                .foregroundStyle(watch.entry(film.id).watched ? Theme.secondary : .white)
        }
    }

    @ViewBuilder private var badge: some View {
        if let job = downloads.jobs[film.id] {
            ZStack {
                Circle().stroke(Color.white.opacity(0.25), lineWidth: 3)
                Circle().trim(from: 0, to: job.fraction).stroke(job.failed == nil ? Theme.red : .orange, lineWidth: 3).rotationEffect(.degrees(-90))
            }
            .frame(width: 22, height: 22)
            .padding(3)
            .background(.black.opacity(0.6), in: Circle())
        } else if downloads.isLocal(film.id) {
            Image(systemName: "iphone")
                .font(.caption2.bold())
                .padding(6)
                .background(Theme.red, in: Circle())
        }
    }
}

struct Poster: View {
    @EnvironmentObject private var library: Library
    let film: Film
    var wide = false

    var body: some View {
        let meta = library.meta[film.id]
        let url = wide ? (meta?.backdropURL ?? film.thumbnailURL ?? meta?.posterURL) : (meta?.posterURL ?? film.thumbnailURL)
        ZStack {
            LinearGradient(colors: [Color(white: 0.2), Color(white: 0.08)], startPoint: .top, endPoint: .bottom)
            if let url {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().aspectRatio(contentMode: .fill)
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .clipped()
    }

    private var placeholder: some View {
        Text(library.title(film))
            .font(.caption.bold())
            .multilineTextAlignment(.center)
            .foregroundStyle(Theme.secondary)
            .padding(8)
    }
}
