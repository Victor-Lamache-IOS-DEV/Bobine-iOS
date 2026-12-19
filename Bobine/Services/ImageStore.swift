import SwiftUI
import UIKit
import CryptoKit

/// Posters and backdrops kept on the phone, so the catalogue still looks right offline.
final class ImageStore {
    static let shared = ImageStore()

    private let memory = NSCache<NSString, UIImage>()
    private let dir: URL = {
        let u = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Images", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    init() {
        memory.countLimit = 300
    }

    private func key(_ url: URL) -> String {
        // Drive thumbnail links change every time; keep their stable part.
        let s = url.host?.contains("googleusercontent") == true ? (url.path) : url.absoluteString
        return SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func cached(_ url: URL) -> UIImage? {
        let k = key(url)
        if let img = memory.object(forKey: k as NSString) { return img }
        if let data = try? Data(contentsOf: dir.appendingPathComponent(k)), let img = UIImage(data: data) {
            memory.setObject(img, forKey: k as NSString)
            return img
        }
        return nil
    }

    func image(_ url: URL) async -> UIImage? {
        if let img = cached(url) { return img }
        guard let result = try? await URLSession.shared.data(from: url),
              (result.1 as? HTTPURLResponse)?.statusCode == 200,
              let img = UIImage(data: result.0) else { return nil }
        let data = result.0
        let k = key(url)
        try? data.write(to: dir.appendingPathComponent(k))
        memory.setObject(img, forKey: k as NSString)
        return img
    }
}

struct RemoteImage<Placeholder: View>: View {
    let url: URL?
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?

    var body: some View {
        // Color.clear takes exactly the size it is given; the picture fills it and is cropped,
        // so a wide image can never make the page wider than the screen.
        Color.clear
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    placeholder()
                }
            }
            .clipped()
        .task(id: url) {
            guard let url else { image = nil; return }
            if let hit = ImageStore.shared.cached(url) { image = hit; return }
            image = await ImageStore.shared.image(url)
        }
    }
}
