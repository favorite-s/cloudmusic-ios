import Foundation

struct Song: Identifiable, Codable, Hashable {
    let id: String
    let fileName: String
    let size: Int64
    let folderPath: String
    let modified: String
    var title: String
    var artist: String

    var displayTitle: String { title.isEmpty ? fileName : title }
    var displayArtist: String { artist.isEmpty ? "未知歌手" : artist }
}

struct CloudFileItem: Decodable {
    let id: Int64
    let name: String
    let size: Int64?
    let lastOpTime: String?
}

enum NameParser {
    static func parse(_ fileName: String) -> (title: String, artist: String) {
        var base = fileName
        if let dot = base.lastIndex(of: ".") {
            let ext = String(base[base.index(after: dot)...]).lowercased()
            if ext.count <= 5 {
                base = String(base[..<dot])
            }
        }
        let spacedSeparators = [" - ", " – ", " — ", "－", "_"]
        for separator in spacedSeparators {
            let parts = base.components(separatedBy: separator)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if parts.count == 2 {
                return (title: parts[1], artist: parts[0])
            }
        }
        let hyphenParts = base.components(separatedBy: "-")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if hyphenParts.count == 2 {
            return (title: hyphenParts[1], artist: hyphenParts[0])
        }
        return (title: base.trimmingCharacters(in: .whitespaces), artist: "")
    }
}

enum AudioSupport {
    static let extensions: Set<String> = ["mp3", "flac", "m4a", "aac", "wav", "aif", "aiff", "alac", "caf"]

    static func isAudio(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        return extensions.contains(ext)
    }
}
