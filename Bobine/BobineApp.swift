import SwiftUI
import AVFoundation

@main
struct BobineApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var auth = GoogleAuth.shared
    @StateObject private var library = Library.shared
    @StateObject private var downloads = Downloads.shared
    @StateObject private var watch = WatchState.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(auth)
                .environmentObject(library)
                .environmentObject(downloads)
                .environmentObject(watch)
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

struct RootView: View {
    @EnvironmentObject private var auth: GoogleAuth

    var body: some View {
        if auth.signedIn {
            LibraryView()
        } else {
            SignInView()
        }
    }
}

enum Theme {
    static let red = Color(red: 0.898, green: 0.035, blue: 0.078)
    static let card = Color(white: 0.11)
    static let secondary = Color(white: 0.62)
}
