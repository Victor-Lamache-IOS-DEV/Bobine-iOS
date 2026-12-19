import SwiftUI
import AVFoundation

@main
struct BobineApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var auth = GoogleAuth.shared
    @StateObject private var library = Library.shared
    @StateObject private var downloads = Downloads.shared
    @StateObject private var watch = WatchState.shared
    @StateObject private var watchlist = Watchlist.shared
    @StateObject private var sync = Sync.shared
    @StateObject private var router = Router()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(auth)
                .environmentObject(library)
                .environmentObject(downloads)
                .environmentObject(watch)
                .environmentObject(watchlist)
                .environmentObject(sync)
                .environmentObject(router)
                .preferredColorScheme(.dark)
                .tint(Theme.red)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Sound plays even with the silent switch on, like any video app.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        _ = Downloads.shared // reconnects to downloads that ran while the app was closed
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        Downloads.shared.backgroundCompletion = completionHandler
    }
}

/// What is on screen above the tabs: a film's page, a TMDB film's page, the player, a toast.
final class Router: ObservableObject {
    @Published var film: Film?
    @Published var movie: TMDBMovie?
    @Published var playing: Playback?
    @Published var toast: String?
    @Published var tab: Tab = .home

    enum Tab: Hashable { case home, films, discover, downloads }

    struct Playback: Identifiable {
        let film: Film
        let fromStart: Bool
        var id: String { film.id }
    }

    func play(_ film: Film, fromStart: Bool = false) {
        if self.film != nil || movie != nil {
            self.film = nil
            movie = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.playing = Playback(film: film, fromStart: fromStart) }
        } else {
            playing = Playback(film: film, fromStart: fromStart)
        }
    }

    func show(_ message: String) {
        withAnimation { toast = message }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            withAnimation { if self.toast == message { self.toast = nil } }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var auth: GoogleAuth

    var body: some View {
        if auth.signedIn {
            MainTabs()
        } else {
            SignInView()
        }
    }
}

struct MainTabs: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var router: Router
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $router.tab) {
            HomeView()
                .tabItem { Label("Accueil", systemImage: "house.fill") }
                .tag(Router.Tab.home)
            BrowseView()
                .tabItem { Label("Films", systemImage: "film.stack") }
                .tag(Router.Tab.films)
            DiscoverView()
                .tabItem { Label("Découvrir", systemImage: "sparkles") }
                .tag(Router.Tab.discover)
            DownloadsView()
                .tabItem { Label("Téléchargements", systemImage: "arrow.down.circle.fill") }
                .badge(downloads.jobs.isEmpty ? 0 : downloads.jobs.count)
                .tag(Router.Tab.downloads)
        }
        .sheet(item: $router.film) { film in
            FilmDetailView(film: film)
        }
        .sheet(item: $router.movie) { movie in
            MovieDetailView(movie: movie)
        }
        .fullScreenCover(item: $router.playing) { playback in
            if let url = downloads.fileURL(playback.film.id) {
                PlayerView(film: playback.film, title: library.title(playback.film), url: url,
                           subtitles: downloads.subtitleURLs(playback.film.id), fromStart: playback.fromStart) { finished in
                    router.playing = nil
                    if finished && Config.deleteAfterWatching {
                        downloads.delete(playback.film.id)
                        router.show("Film terminé : supprimé du téléphone, il reste sur ton Drive.")
                    }
                    Task { @MainActor in await Sync.shared.run() }
                }
            } else {
                Color.black.onAppear { router.playing = nil }
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = router.toast {
                Text(toast)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.horizontal, 20)
                    .padding(.bottom, 64)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .task {
            if Date().timeIntervalSince(library.lastRefresh) > 60 { await library.refresh() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { @MainActor in
                    if Date().timeIntervalSince(library.lastRefresh) > 300 { await library.refresh() } else { await Sync.shared.run() }
                }
            }
        }
    }
}

enum Theme {
    static let red = Color(red: 0.898, green: 0.035, blue: 0.078)
    static let card = Color(white: 0.11)
    static let raised = Color(white: 0.16)
    static let secondary = Color(white: 0.62)
    static let faint = Color(white: 0.4)
}
