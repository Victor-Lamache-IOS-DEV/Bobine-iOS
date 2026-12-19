import SwiftUI

/// Browse TMDB (trending, popular, by genre, search) and build "My list".
struct DiscoverView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var watchlist: Watchlist

    @State private var search = ""
    @State private var results: [TMDBMovie] = []
    @State private var searching = false
    struct MovieShelf: Identifiable {
        let title: String
        let movies: [TMDBMovie]
        var id: String { title }
    }

    @State private var shelves: [MovieShelf] = []
    @State private var genres: [Discover.Genre] = []
    @State private var genre: Discover.Genre?
    @State private var genreMovies: [TMDBMovie] = []
    @State private var loaded = false

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 12)]

    private var onDrive: Set<Int> {
        Set(library.films.compactMap { library.meta[$0.id]?.tmdbID })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if !search.trimmingCharacters(in: .whitespaces).isEmpty {
                        grid(results, empty: searching ? "Recherche…" : "Aucun résultat sur TMDB.")
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                Chip(title: "Pour toi", selected: genre == nil) { genre = nil }
                                ForEach(genres) { g in
                                    Chip(title: g.name, selected: genre == g) { genre = g }
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                        if let genre {
                            grid(genreMovies, empty: "Chargement de \(genre.name)…")
                        } else {
                            if !watchlist.list.isEmpty {
                                Shelf(title: "Ma liste", subtitle: "\(watchlist.list.count)") {
                                    ForEach(watchlist.list) { item in
                                        MovieCard(movie: item.movie, available: onDrive.contains(item.tmdb_id)).frame(width: 118)
                                    }
                                }
                            }
                            ForEach(shelves) { shelf in
                                Shelf(title: shelf.title) {
                                    ForEach(shelf.movies) { m in
                                        MovieCard(movie: m, available: onDrive.contains(m.id)).frame(width: 118)
                                    }
                                }
                            }
                            if shelves.isEmpty && loaded {
                                EmptyState(icon: "wifi.slash", title: "TMDB injoignable", message: "Vérifie ta connexion puis tire vers le bas pour réessayer.")
                            }
                        }
                    }
                }
                .padding(.vertical, 8)
            }
            .background(Color.black)
            .searchable(text: $search, prompt: "Chercher un film sur TMDB")
            .navigationTitle("Découvrir")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsButton() } }
            .refreshable { await load() }
            .task { if !loaded { await load() } }
            .task(id: search) {
                let q = search.trimmingCharacters(in: .whitespaces)
                guard q.count >= 2 else { results = []; return }
                searching = true
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard !Task.isCancelled else { return }
                results = await Discover.search(q)
                searching = false
            }
            .task(id: genre) {
                guard let genre else { return }
                genreMovies = []
                genreMovies = await Discover.list("/discover/movie", ["with_genres": String(genre.id), "sort_by": "popularity.desc", "vote_count.gte": "200"])
            }
        }
    }

    @ViewBuilder
    private func grid(_ movies: [TMDBMovie], empty: String) -> some View {
        if movies.isEmpty {
            Text(empty).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity).padding(.top, 40)
        } else {
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(movies) { MovieCard(movie: $0, available: onDrive.contains($0.id)) }
            }
            .padding(.horizontal, 16)
        }
    }

    @MainActor
    private func load() async {
        async let trending = Discover.list("/trending/movie/week")
        async let nowPlaying = Discover.list("/movie/now_playing", ["region": "FR"])
        async let popular = Discover.list("/movie/popular", ["region": "FR"])
        async let top = Discover.list("/movie/top_rated")
        async let g = Discover.genres()
        let all = [
            MovieShelf(title: "Tendances de la semaine", movies: await trending),
            MovieShelf(title: "Au cinéma en ce moment", movies: await nowPlaying),
            MovieShelf(title: "Populaires", movies: await popular),
            MovieShelf(title: "Les mieux notés", movies: await top),
        ]
        shelves = all.filter { !$0.movies.isEmpty }
        let fetched = await g
        if !fetched.isEmpty { genres = fetched }
        loaded = true
    }
}

/// Page of a TMDB film: summary, trailer, where to watch it in France, "My list".
struct MovieDetailView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var watchlist: Watchlist
    @EnvironmentObject private var router: Router
    @Environment(\.openURL) private var openURL
    let movie: TMDBMovie

    @State private var availability: Discover.Availability?
    @State private var trailer: URL?
    @State private var loading = true

    private var driveFilm: Film? { watchlist.film(for: movie.id, in: library) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ZStack(alignment: .bottomLeading) {
                    ZStack {
                        Color(white: 0.1)
                        RemoteImage(url: movie.backdropURL ?? movie.posterURL) { Color(white: 0.1) }
                    }
                    .frame(height: 240)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    LinearGradient(colors: [.clear, .black], startPoint: .center, endPoint: .bottom)
                }
                .frame(height: 240)

                VStack(alignment: .leading, spacing: 14) {
                    Text(movie.title ?? "").font(.title.bold())
                    HStack(spacing: 10) {
                        if let y = movie.year { Text(y) }
                        if let r = movie.vote_average, r > 0 { Text(String(format: "★ %.1f", r)) }
                    }
                    .font(.subheadline).foregroundStyle(Theme.secondary)

                    if let film = driveFilm {
                        Button { router.film = nil; router.movie = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { router.film = film } } label: {
                            Label("Sur ton Drive : voir le film", systemImage: "checkmark.icloud.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(BigButton(primary: true))
                    }
                    HStack(spacing: 10) {
                        Button { watchlist.toggle(movie) } label: {
                            Label(watchlist.contains(movie.id) ? "Dans ma liste" : "Ma liste",
                                  systemImage: watchlist.contains(movie.id) ? "checkmark" : "plus")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(BigButton(primary: driveFilm == nil))
                        if let trailer {
                            Button { openURL(trailer) } label: {
                                Label("Bande-annonce", systemImage: "play.rectangle.fill").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(BigButton(primary: false))
                        }
                    }

                    if let overview = movie.overview, !overview.isEmpty {
                        Text(overview).foregroundStyle(Color(white: 0.85))
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Où le voir en France").font(.headline)
                        if loading {
                            ProgressView()
                        } else if let a = availability, !providers(a).isEmpty {
                            ForEach(providers(a)) { group in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(group.title).font(.caption).foregroundStyle(Theme.secondary)
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 10) {
                                            ForEach(group.providers) { p in
                                                VStack(spacing: 4) {
                                                    RemoteImage(url: p.logoURL) { Theme.raised }
                                                        .frame(width: 48, height: 48)
                                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                                    Text(p.provider_name).font(.caption2).lineLimit(1).frame(width: 64)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            if let link = a.link, let url = URL(string: link) {
                                Link("Toutes les offres sur TMDB", destination: url).font(.footnote)
                            }
                        } else {
                            Text("Pas disponible en streaming, location ou achat en France pour l'instant.")
                                .font(.footnote).foregroundStyle(Theme.secondary)
                        }
                    }
                    .padding(.top, 6)
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 30)
        }
        .background(Color.black)
        .ignoresSafeArea(edges: .top)
        .presentationDragIndicator(.visible)
        .task {
            async let a = Discover.availability(movie.id)
            async let t = Discover.trailer(movie.id)
            availability = await a
            trailer = await t
            loading = false
        }
    }

    struct ProviderGroup: Identifiable {
        let title: String
        let providers: [Discover.Provider]
        var id: String { title }
    }

    private func providers(_ a: Discover.Availability) -> [ProviderGroup] {
        [ProviderGroup(title: "Abonnement", providers: a.flatrate ?? []),
         ProviderGroup(title: "Gratuit", providers: (a.free ?? []) + (a.ads ?? [])),
         ProviderGroup(title: "Location", providers: a.rent ?? []),
         ProviderGroup(title: "Achat", providers: a.buy ?? [])].filter { !$0.providers.isEmpty }
    }
}
