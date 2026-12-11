import Foundation
import UIKit

final class CoverStore {
    static let shared = CoverStore()

    private var cache: [String: UIImage] = [:]
    private let lock = NSLock()

    func cached(_ key: String) -> UIImage? {
        lock.lock()
        defer { lock.unlock() }
        return cache[key]
    }

    func image(from urlString: String, key: String) async -> UIImage? {
        if let hit = cached(key) { return hit }
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        guard let image = UIImage(data: data) else { return nil }
        lock.lock()
        cache[key] = image
        lock.unlock()
        return image
    }

    func iTunesCover(title: String, artist: String, key: String) async -> UIImage? {
        if let hit = cached(key) { return hit }
        let term = "\(artist) \(title)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty,
              let encoded = term.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://itunes.apple.com/search?term=\(encoded)&entity=musicTrack&limit=1&country=cn") else {
            return nil
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let results = json["results"] as? [[String: Any]],
              let artwork = results.first?["artworkUrl100"] as? String else {
            return nil
        }
        let big = artwork.replacingOccurrences(of: "100x100", with: "600x600")
        return await image(from: big, key: key)
    }
}
