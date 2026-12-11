import Foundation

final class StreamURLCache {
    static let shared = StreamURLCache()

    private struct Entry {
        let url: URL
        let expires: Date
    }

    private var entries: [String: Entry] = [:]
    private let lock = NSLock()

    func url(for fileId: String) -> URL? {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = entries[fileId], entry.expires > Date() else { return nil }
        return entry.url
    }

    func store(_ url: URL, for fileId: String, ttl: TimeInterval = 600) {
        lock.lock()
        defer { lock.unlock() }
        entries[fileId] = Entry(url: url, expires: Date().addingTimeInterval(ttl))
    }
}
