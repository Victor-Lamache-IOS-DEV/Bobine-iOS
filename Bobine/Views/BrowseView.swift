import SwiftUI

/// Every film of the Drive, with search, filters and sorting.
struct BrowseView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var watch: WatchState

    enum Show: String, CaseIterable, Identifiable {
        case all = "Tous", phone = "Sur le téléphone", unwatched = "Non vus", started = "En cours", watched = "Vus", uhd = "4K"
        var id: String { rawValue }
        var icon: String? {
            switch self {
            case .phone: return "iphone"
            case .uhd: return "sparkles.tv"
            default: return nil
            }
        }
    }

    enum Sort: String, CaseIterable, Identifiable {
        case added = "Ajout récent", title = "Titre", year = "Année", rating = "Note", length = "Durée"
        var id: String { rawValue }
    }

    @State private var search = ""
    @State private var show: Show = .all
    @State private var genre: String?
    @State private var sort: Sort = .added

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 12)]

    private var results: [Film] {
        var list = library.films
        let q = search.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            list = list.filter { film in
                let meta = library.meta[film.id]
                let haystack = [library.title(film), film.file.name, meta?.originalTitle ?? "", meta?.director ?? "",
                                (meta?.cast ?? []).map(\.name).joined(separator: " ")].joined(separator: " ")
                return haystack.localizedCaseInsensitiveContains(q)
            }
        }
        switch show {
        case .all: break
        case .phone: list = list.filter { downloads.isLocal($0.id) || downloads.jobs[$0.id] != nil }
        case .unwatched: list = list.filter { !watch.isWatched($0.id) }
        case .started: list = list.filter { watch.fraction($0.id) != nil }
        case .watched: list = list.filter { watch.isWatched($0.id) }
        case .uhd: list = list.filter { $0.quality == "4K" }
        }
        if let genre { list = list.filter { library.genres($0).contains(genre) } }
        switch sort {
        case .added: break
        case .title: list.sort { library.title($0).localizedStandardCompare(library.title($1)) == .orderedAscending }
        case .year: list.sort { (library.year($0) ?? 0) > (library.year($1) ?? 0) }
        case .rating: list.sort { (library.meta[$0.id]?.rating ?? 0) > (library.meta[$1.id]?.rating ?? 0) }
        case .length: list.sort { (library.runtime($0) ?? 0) > (library.runtime($1) ?? 0) }
        }
        return list
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Show.allCases) { option in
                                Chip(title: option.rawValue, systemImage: option.icon, selected: show == option) { show = option }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    HStack {
                        Menu {
                            Button { genre = nil } label: { if genre == nil { Label("Tous les genres", systemImage: "checkmark") } else { Text("Tous les genres") } }
                            ForEach(library.allGenres, id: \.self) { g in
                                Button { genre = g } label: { if genre == g { Label(g, systemImage: "checkmark") } else { Text(g) } }
                            }
                        } label: {
                            Label(genre ?? "Genre", systemImage: "theatermasks").font(.subheadline.weight(.medium))
                        }
                        Spacer()
                        Text("\(results.count) film\(results.count > 1 ? "s" : "")").font(.footnote).foregroundStyle(Theme.secondary)
                        Spacer()
                        Menu {
                            Picker("Trier par", selection: $sort) {
                                ForEach(Sort.allCases) { Text($0.rawValue).tag($0) }
                            }
                        } label: {
                            Label(sort.rawValue, systemImage: "arrow.up.arrow.down").font(.subheadline.weight(.medium))
                        }
                    }
                    .padding(.horizontal, 16)

                    if results.isEmpty {
                        EmptyState(icon: "magnifyingglass", title: "Aucun film", message: "Change les filtres ou la recherche.")
                    } else {
                        LazyVGrid(columns: columns, spacing: 18) {
                            ForEach(results) { PosterCard(film: $0) }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.vertical, 8)
            }
            .background(Color.black)
            .refreshable { await library.refresh() }
            .searchable(text: $search, prompt: "Titre, acteur, réalisateur")
            .navigationTitle("Films")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsButton() } }
        }
    }
}
