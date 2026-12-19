import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var watch: WatchState
    @EnvironmentObject private var watchlist: Watchlist
    @EnvironmentObject private var router: Router

    private var continueWatching: [Film] {
        library.films
            .filter { watch.fraction($0.id) != nil }
            .sorted { watch.entry($0.id).updated > watch.entry($1.id).updated }
    }

    private var onPhone: [Film] {
        library.films.filter { downloads.isLocal($0.id) || downloads.jobs[$0.id] != nil }
    }

    private var unwatched: [Film] { library.films.filter { !watch.isWatched($0.id) } }

    private var featured: Film? {
        continueWatching.first ?? unwatched.first(where: { library.meta[$0.id]?.backdrop != nil }) ?? library.films.first
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if let featured {
                        Hero(film: featured)
                    }
                    if let error = library.error {
                        Label(error, systemImage: library.films.isEmpty ? "exclamationmark.triangle.fill" : "wifi.slash")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                            .padding(.horizontal, 16)
                    }
                    if !continueWatching.isEmpty {
                        Shelf(title: "Reprendre") {
                            ForEach(continueWatching) { ContinueCard(film: $0).frame(width: 220) }
                        }
                    }
                    if !onPhone.isEmpty {
                        Shelf(title: "Sur ce téléphone", subtitle: "lisibles sans connexion") {
                            ForEach(onPhone) { PosterCard(film: $0).frame(width: 118) }
                        }
                    }
                    let available = watchlist.list.compactMap { item in watchlist.film(for: item.tmdb_id, in: library) }
                    if !available.isEmpty {
                        Shelf(title: "De ta liste, sur ton Drive") {
                            ForEach(available) { PosterCard(film: $0).frame(width: 118) }
                        }
                    }
                    if !library.films.isEmpty {
                        Shelf(title: "Ajoutés récemment") {
                            ForEach(Array(library.films.prefix(15))) { PosterCard(film: $0).frame(width: 118) }
                        }
                    }
                    let waiting = watchlist.list.filter { watchlist.film(for: $0.tmdb_id, in: library) == nil }
                    if !waiting.isEmpty {
                        Shelf(title: "Ma liste", subtitle: "pas encore sur ton Drive") {
                            ForEach(waiting) { MovieCard(movie: $0.movie).frame(width: 118) }
                        }
                    }
                    ForEach(library.allGenres.prefix(8), id: \.self) { genre in
                        let films = library.films.filter { library.genres($0).contains(genre) }
                        if films.count >= 2 {
                            Shelf(title: genre) {
                                ForEach(films) { PosterCard(film: $0).frame(width: 118) }
                            }
                        }
                    }
                    let watched = library.films.filter { watch.isWatched($0.id) }
                    if !watched.isEmpty {
                        Shelf(title: "Déjà vus") {
                            ForEach(watched) { PosterCard(film: $0).frame(width: 118) }
                        }
                    }
                    if library.films.isEmpty && !library.loading {
                        EmptyState(icon: "film", title: "Aucun film pour l'instant",
                                   message: "Les films du dossier « \(Config.folderName) » de ton Google Drive apparaîtront ici.")
                    }
                }
                .padding(.bottom, 24)
            }
            .background(Color.black)
            .ignoresSafeArea(edges: .top)
            .refreshable { await library.refresh() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { SettingsButton() }
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 6) {
                        Text("BOBINE").font(.system(.title3, design: .rounded).weight(.black)).foregroundStyle(Theme.red)
                        if library.loading { ProgressView().controlSize(.small) }
                    }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
    }
}

/// Big picture at the top of the home screen.
struct Hero: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var watch: WatchState
    @EnvironmentObject private var router: Router
    let film: Film

    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 480)
            .overlay { Poster(film: film, wide: true) }
            .overlay {
                LinearGradient(colors: [.black.opacity(0.5), .clear, .black.opacity(0.6), .black],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottom) { heroText }
            .clipped()
    }

    private var heroText: some View {
            VStack(spacing: 10) {
                Text(library.title(film))
                    .font(.system(size: 32, weight: .heavy))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .shadow(radius: 8)
                Text(library.genres(film).prefix(3).joined(separator: " • "))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color(white: 0.85))
                HStack(spacing: 12) {
                    if downloads.isLocal(film.id) {
                        Button { router.play(film) } label: {
                            Label(watch.fraction(film.id) != nil ? "Reprendre" : "Lecture", systemImage: "play.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(BigButton(primary: true))
                    } else if let job = downloads.jobs[film.id] {
                        Button { router.tab = .downloads } label: {
                            Label("\(Int(job.fraction * 100)) %", systemImage: "arrow.down.circle").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(BigButton(primary: true))
                    } else {
                        Button { downloads.start(film) } label: {
                            Label("Télécharger", systemImage: "arrow.down.circle.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(BigButton(primary: true))
                    }
                    Button { router.film = film } label: {
                        Label("Infos", systemImage: "info.circle").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(BigButton(primary: false))
                }
                .padding(.horizontal, 32)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 20)
    }
}
