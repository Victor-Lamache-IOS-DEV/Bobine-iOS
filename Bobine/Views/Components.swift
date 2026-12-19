import SwiftUI

/// Poster of a Drive film: TMDB poster, else a frame from the video, else its title.
struct Poster: View {
    @EnvironmentObject private var library: Library
    let film: Film
    var wide = false

    var body: some View {
        let meta = library.meta[film.id]
        let url = wide ? (meta?.backdropURL ?? film.thumbnailURL ?? meta?.posterURL) : (meta?.posterURL ?? film.thumbnailURL)
        ZStack {
            LinearGradient(colors: [Color(white: 0.2), Color(white: 0.08)], startPoint: .top, endPoint: .bottom)
            RemoteImage(url: url) {
                Text(library.title(film))
                    .font(.caption.bold())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.secondary)
                    .padding(8)
            }
        }
        .clipped()
    }
}

/// Vertical poster card used in rows and grids.
struct PosterCard: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var watch: WatchState
    @EnvironmentObject private var router: Router
    let film: Film
    var showTitle = true

    var body: some View {
        Button { router.film = film } label: {
            VStack(alignment: .leading, spacing: 6) {
                Poster(film: film)
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(alignment: .topTrailing) { StatusBadge(film: film).padding(6) }
                    .overlay(alignment: .topLeading) {
                        if let q = film.quality, q == "4K" { Pill(text: q).padding(6) }
                    }
                    .overlay(alignment: .bottom) {
                        if let f = watch.fraction(film.id) { ProgressLine(value: f).padding(6) }
                    }
                    .opacity(watch.isWatched(film.id) ? 0.55 : 1)
                if showTitle {
                    Text(library.title(film))
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                        .foregroundStyle(watch.isWatched(film.id) ? Theme.secondary : .white)
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu { FilmMenu(film: film) }
    }
}

/// Wide card with the progress bar, for "Continue watching".
struct ContinueCard: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var watch: WatchState
    @EnvironmentObject private var router: Router
    let film: Film

    var body: some View {
        Button {
            if downloads.isLocal(film.id) { router.play(film) } else { router.film = film }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Poster(film: film, wide: true)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay {
                        Image(systemName: downloads.isLocal(film.id) ? "play.circle.fill" : "icloud.and.arrow.down")
                            .font(.system(size: 34))
                            .foregroundStyle(.white.opacity(0.9))
                            .shadow(radius: 6)
                    }
                    .overlay(alignment: .bottom) {
                        if let f = watch.fraction(film.id) { ProgressLine(value: f).padding(8) }
                    }
                Text(library.title(film)).font(.caption.weight(.medium)).lineLimit(1)
                if let e = watch.entries[film.id], e.duration > 0 {
                    Text("Reste \(Format.duration(max(0, e.duration - e.position)))")
                        .font(.caption2).foregroundStyle(Theme.secondary)
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu { FilmMenu(film: film) }
    }
}

struct FilmMenu: View {
    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var watch: WatchState
    @EnvironmentObject private var router: Router
    let film: Film

    var body: some View {
        if downloads.isLocal(film.id) {
            Button { router.play(film) } label: { Label("Lecture", systemImage: "play.fill") }
            Button(role: .destructive) { downloads.delete(film.id) } label: { Label("Supprimer du téléphone", systemImage: "trash") }
        } else if downloads.jobs[film.id] == nil {
            Button { downloads.start(film) } label: { Label("Télécharger", systemImage: "arrow.down.circle") }
        } else {
            Button(role: .destructive) { downloads.cancel(film.id) } label: { Label("Annuler le téléchargement", systemImage: "xmark") }
        }
        Button {
            watch.setWatched(film.id, !watch.isWatched(film.id))
            Task { @MainActor in await Sync.shared.run() }
        } label: {
            if watch.isWatched(film.id) {
                Label("Marquer comme non vu", systemImage: "eye.slash")
            } else {
                Label("Marquer comme vu", systemImage: "eye")
            }
        }
    }
}

/// On the phone / downloading badge.
struct StatusBadge: View {
    @EnvironmentObject private var downloads: Downloads
    let film: Film

    var body: some View {
        if let job = downloads.jobs[film.id] {
            ZStack {
                Circle().stroke(Color.white.opacity(0.25), lineWidth: 3)
                Circle().trim(from: 0, to: job.fraction)
                    .stroke(job.failed == nil ? Theme.red : .orange, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 20, height: 20)
            .padding(4)
            .background(.black.opacity(0.65), in: Circle())
        } else if downloads.isLocal(film.id) {
            Image(systemName: "iphone")
                .font(.caption2.bold())
                .foregroundStyle(.white)
                .padding(6)
                .background(Theme.red, in: Circle())
        }
    }
}

struct Pill: View {
    let text: String
    var filled = false

    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6).padding(.vertical, 3)
            .foregroundStyle(filled ? .black : .white)
            .background(filled ? Color.white : Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.white.opacity(filled ? 0 : 0.5), lineWidth: 0.5))
    }
}

struct ProgressLine: View {
    let value: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.3))
                Capsule().fill(Theme.red).frame(width: geo.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: 4)
    }
}

/// Horizontal filter chip.
struct Chip: View {
    let title: String
    var systemImage: String?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .foregroundStyle(selected ? .black : .white)
            .background(selected ? Color.white : Theme.raised, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Titled horizontal row.
struct Shelf<Content: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.title3.bold())
                if let subtitle { Text(subtitle).font(.footnote).foregroundStyle(Theme.secondary) }
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) { content() }
                    .padding(.horizontal, 16)
            }
        }
    }
}

/// Poster of a TMDB film (Discover, My list).
struct MovieCard: View {
    @EnvironmentObject private var watchlist: Watchlist
    @EnvironmentObject private var router: Router
    let movie: TMDBMovie
    var available = false

    var body: some View {
        Button { router.movie = movie } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    LinearGradient(colors: [Color(white: 0.2), Color(white: 0.08)], startPoint: .top, endPoint: .bottom)
                    RemoteImage(url: movie.posterURL) {
                        Text(movie.title ?? "").font(.caption.bold()).foregroundStyle(Theme.secondary).padding(8)
                    }
                }
                .aspectRatio(2 / 3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .topTrailing) {
                    if available {
                        Pill(text: "Sur ton Drive", filled: true).padding(6)
                    } else if watchlist.contains(movie.id) {
                        Image(systemName: "bookmark.fill")
                            .font(.caption.bold())
                            .padding(6)
                            .background(Theme.red, in: Circle())
                            .padding(6)
                    }
                }
                Text(movie.title ?? "").font(.caption.weight(.medium)).lineLimit(1)
                if let y = movie.year { Text(y).font(.caption2).foregroundStyle(Theme.secondary) }
            }
        }
        .buttonStyle(.plain)
    }
}

struct BigButton: ButtonStyle {
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.vertical, 13)
            .padding(.horizontal, 12)
            .foregroundStyle(primary ? Color.black : Color.white)
            .background(primary ? Color.white : Theme.raised, in: RoundedRectangle(cornerRadius: 10))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 40)).foregroundStyle(Theme.faint)
            Text(title).font(.headline)
            Text(message).font(.subheadline).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}

struct SettingsButton: View {
    @State private var show = false

    var body: some View {
        Button { show = true } label: { Image(systemName: "gearshape") }
            .sheet(isPresented: $show) { SettingsView() }
    }
}
