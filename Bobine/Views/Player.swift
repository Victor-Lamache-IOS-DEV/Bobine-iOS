import SwiftUI
import UIKit
import VLCKitSPM

/// Plays a downloaded file with VLC: MKV, HEVC 10-bit, 4K HDR, AC3/DTS, embedded and .srt subtitles.
final class PlayerModel: NSObject, ObservableObject, VLCMediaPlayerDelegate {
    struct Track: Identifiable, Hashable {
        let id: Int32
        let name: String
    }

    let film: Film
    let player = VLCMediaPlayer()

    @Published var time: Double = 0
    @Published var duration: Double = 0
    @Published var isPlaying = false
    @Published var ended = false
    @Published var audioTracks: [Track] = []
    @Published var subtitleTracks: [Track] = []
    @Published var currentAudio: Int32 = -1
    @Published var currentSubtitle: Int32 = -1

    private var lastSave = Date()
    private var restoredTracks = false

    init(film: Film, url: URL, subtitles: [URL], fromStart: Bool) {
        self.film = film
        super.init()
        if let d = film.duration { duration = d }
        let media = VLCMedia(url: url)
        let start = fromStart ? 0 : WatchState.shared.resumePosition(film.id)
        if start > 0 { media.addOption(":start-time=\(Int(start))") }
        player.media = media
        player.delegate = self
        for sub in subtitles {
            player.addPlaybackSlave(sub, type: .subtitle, enforce: false)
        }
    }

    var nearEnd: Bool { duration > 0 && time / duration >= 0.93 }

    func togglePlay() {
        if player.isPlaying { player.pause() } else { player.play() }
    }

    func jump(_ seconds: Int32) {
        if seconds > 0 { player.jumpForward(seconds) } else { player.jumpBackward(-seconds) }
    }

    func seek(to seconds: Double) {
        player.time = VLCTime(int: Int32(max(0, seconds) * 1000))
        time = seconds
    }

    func setAudio(_ id: Int32) {
        player.currentAudioTrackIndex = id
        currentAudio = id
        save()
    }

    func setSubtitle(_ id: Int32) {
        player.currentVideoSubTitleIndex = id
        currentSubtitle = id
        save()
    }

    func stop() {
        save()
        player.stop()
    }

    func save() {
        guard time > 0 else { return }
        lastSave = Date()
        WatchState.shared.save(film.id, position: time, duration: duration,
                               audio: currentAudio >= 0 ? currentAudio : nil,
                               subtitle: currentSubtitle)
    }

    private func refreshTracks() {
        let audioNames = (player.audioTrackNames as? [String]) ?? []
        let audioIDs = (player.audioTrackIndexes as? [NSNumber]) ?? []
        audioTracks = zip(audioIDs, audioNames).map { Track(id: $0.int32Value, name: $1) }.filter { $0.id >= 0 }
        let subNames = (player.videoSubTitlesNames as? [String]) ?? []
        let subIDs = (player.videoSubTitlesIndexes as? [NSNumber]) ?? []
        subtitleTracks = zip(subIDs, subNames).map { Track(id: $0.int32Value, name: $1) }.filter { $0.id >= 0 }
        currentAudio = player.currentAudioTrackIndex
        currentSubtitle = player.currentVideoSubTitleIndex
    }

    /// Puts back the audio and subtitle tracks chosen last time for this film.
    private func restoreTracks() {
        let saved = WatchState.shared.entry(film.id)
        if let a = saved.audio, audioTracks.contains(where: { $0.id == a }) {
            player.currentAudioTrackIndex = a
        }
        if let s = saved.subtitle, s == -1 || subtitleTracks.contains(where: { $0.id == s }) {
            player.currentVideoSubTitleIndex = s
        }
        refreshTracks()
    }

    // MARK: VLCMediaPlayerDelegate

    func mediaPlayerTimeChanged(_ aNotification: Notification) {
        time = Double(player.time.intValue) / 1000
        if let length = player.media?.length.intValue, length > 0 { duration = Double(length) / 1000 }
        if !restoredTracks && time > 0 {
            restoredTracks = true
            refreshTracks()
            restoreTracks()
        }
        if Date().timeIntervalSince(lastSave) > 5 { save() }
    }

    func mediaPlayerStateChanged(_ aNotification: Notification) {
        isPlaying = player.isPlaying
        switch player.state {
        case .ended:
            ended = true
        case .playing:
            refreshTracks()
        default:
            break
        }
    }
}

struct VideoSurface: UIViewRepresentable {
    let player: VLCMediaPlayer

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        player.drawable = view
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

struct PlayerView: View {
    @StateObject private var model: PlayerModel
    private let title: String
    private let onClose: (_ finished: Bool) -> Void

    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var scrub: Double?
    @State private var closed = false

    @State private var skipFeedback: Int32?

    init(film: Film, title: String, url: URL, subtitles: [URL], fromStart: Bool = false,
         onClose: @escaping (_ finished: Bool) -> Void) {
        _model = StateObject(wrappedValue: PlayerModel(film: film, url: url, subtitles: subtitles, fromStart: fromStart))
        self.title = title
        self.onClose = onClose
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoSurface(player: model.player)
                .ignoresSafeArea()
            Color.black.opacity(controlsVisible ? 0.35 : 0.001)
                .ignoresSafeArea()
            // Double tap on the left or right half: back or forward 10 s. Single tap: show/hide controls.
            HStack(spacing: 0) {
                tapZone(-10)
                tapZone(10)
            }
            .ignoresSafeArea()
            if let s = skipFeedback {
                Label(s > 0 ? "+10 s" : "-10 s", systemImage: s > 0 ? "goforward.10" : "gobackward.10")
                    .font(.headline)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .frame(maxWidth: .infinity, alignment: s > 0 ? .trailing : .leading)
                    .padding(.horizontal, 60)
                    .transition(.opacity)
            }
            if controlsVisible { controls.transition(.opacity) }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            Orientation.set(.landscapeRight)
            model.player.play()
            scheduleHide()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            Orientation.set(.portrait)
        }
        .onChange(of: model.ended) { _, ended in
            if ended { close(finished: true) }
        }
    }

    private var controls: some View {
        VStack {
            HStack(spacing: 18) {
                Button { close(finished: model.nearEnd) } label: {
                    Image(systemName: "xmark").font(.title3.weight(.semibold))
                }
                Text(title).font(.headline).lineLimit(1)
                Spacer()
                Menu {
                    ForEach(model.audioTracks) { track in
                        Button { model.setAudio(track.id); scheduleHide() } label: {
                            if track.id == model.currentAudio { Label(track.name, systemImage: "checkmark") } else { Text(track.name) }
                        }
                    }
                } label: {
                    Image(systemName: "speaker.wave.2.fill").font(.title3)
                }
                Menu {
                    Button { model.setSubtitle(-1); scheduleHide() } label: {
                        if model.currentSubtitle < 0 { Label("Désactivés", systemImage: "checkmark") } else { Text("Désactivés") }
                    }
                    ForEach(model.subtitleTracks) { track in
                        Button { model.setSubtitle(track.id); scheduleHide() } label: {
                            if track.id == model.currentSubtitle { Label(track.name, systemImage: "checkmark") } else { Text(track.name) }
                        }
                    }
                } label: {
                    Image(systemName: "captions.bubble.fill").font(.title3)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)

            Spacer()

            HStack(spacing: 64) {
                Button { model.jump(-10); scheduleHide() } label: {
                    Image(systemName: "gobackward.10").font(.system(size: 36))
                }
                Button { model.togglePlay(); scheduleHide() } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 52))
                }
                Button { model.jump(10); scheduleHide() } label: {
                    Image(systemName: "goforward.10").font(.system(size: 36))
                }
            }

            Spacer()

            VStack(spacing: 6) {
                Slider(value: Binding(get: { scrub ?? model.time }, set: { scrub = $0 }),
                       in: 0...max(model.duration, 1), onEditingChanged: { editing in
                    if editing {
                        hideTask?.cancel()
                    } else if let target = scrub {
                        model.seek(to: target)
                        scrub = nil
                        scheduleHide()
                    }
                })
                HStack {
                    Text(Format.clock(scrub ?? model.time))
                    Spacer()
                    Text("-" + Format.clock(max(0, model.duration - (scrub ?? model.time))))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .foregroundStyle(.white)
        .tint(Theme.red)
    }

    private func tapZone(_ seconds: Int32) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                model.jump(seconds)
                withAnimation { skipFeedback = seconds }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    withAnimation { if skipFeedback == seconds { skipFeedback = nil } }
                }
            }
            .onTapGesture(count: 1) { toggleControls() }
    }

    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.2)) { controlsVisible.toggle() }
        if controlsVisible { scheduleHide() }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled, model.isPlaying else { return }
            withAnimation(.easeInOut(duration: 0.3)) { controlsVisible = false }
        }
    }

    private func close(finished: Bool) {
        guard !closed else { return }
        closed = true
        hideTask?.cancel()
        model.stop()
        if finished { WatchState.shared.setWatched(model.film.id, true) }
        onClose(finished)
    }
}

enum Orientation {
    @MainActor
    static func set(_ mask: UIInterfaceOrientationMask) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
    }
}
