import Foundation
import Combine

final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published var songs: [Song] = []
    @Published var isScanning = false
    @Published var scannedFolders = 0
    @Published var status = ""

    private let fileURL: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true, attributes: nil)
        fileURL = support.appendingPathComponent("library.json")
        load()
    }

    func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let list = try? JSONDecoder().decode([Song].self, from: data) else {
            return
        }
        songs = list
        status = "已加载本地曲库 \(list.count) 首"
    }

    @MainActor
    func scan() async {
        guard !isScanning else { return }
        isScanning = true
        status = "正在读取网盘目录…"
        scannedFolders = 0
        var found: [Song] = []
        var seen = Set<String>()
        var queue: [(id: String, path: String)] = [("-11", "")]
        var visited = 0

        while !queue.isEmpty {
            let current = queue.removeFirst()
            visited += 1
            if visited > 2000 {
                status = "目录太多，已扫描前 2000 个"
                break
            }
            do {
                var page = 1
                while page <= 200 {
                    let result = try await Cloud189API.shared.listFolder(folderId: current.id, pageNum: page)
                    if result.files.isEmpty && result.folders.isEmpty {
                        break
                    }
                    for file in result.files where AudioSupport.isAudio(file.name) {
                        let key = String(file.id)
                        if !seen.contains(key) {
                            seen.insert(key)
                            found.append(makeSong(from: file, folderPath: current.path))
                        }
                    }
                    for folder in result.folders {
                        queue.append((id: String(folder.id), path: current.path + "/" + folder.name))
                    }
                    page += 1
                }
            } catch let error as CloudAPIError {
                if case .notLoggedIn = error {
                    status = "登录已失效，请点右上角头像重新登录"
                    isScanning = false
                    return
                }
                status = error.localizedDescription
            } catch {
                status = error.localizedDescription
            }
            scannedFolders = visited
            songs = found
            status = "已扫描 \(visited) 个目录，找到 \(found.count) 首"
            try? await Task.sleep(nanoseconds: 120_000_000)
        }

        found.sort { $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending }
        songs = found
        isScanning = false
        if found.isEmpty {
            status = "没有找到可播放的音频文件"
        } else {
            status = "扫描完成：\(found.count) 首"
        }
        save()
    }

    private func makeSong(from file: CloudFileItem, folderPath: String) -> Song {
        let parsed = NameParser.parse(file.name)
        return Song(
            id: String(file.id),
            fileName: file.name,
            size: file.size ?? 0,
            folderPath: folderPath.isEmpty ? "/" : folderPath,
            modified: file.lastOpTime ?? "",
            title: parsed.title,
            artist: parsed.artist
        )
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(songs) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
