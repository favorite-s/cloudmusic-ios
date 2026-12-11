import Foundation
import Combine

final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published var songs: [Song] = []
    @Published var isScanning = false
    @Published var scannedFolders = 0
    @Published var status = ""

    private let fileURL: URL

    private struct Listing {
        let id: String
        let path: String
        let files: [CloudFileItem]
        let folders: [CloudFileItem]
    }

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
        var pendingSave = 0

        while !queue.isEmpty {
            let batchSize = min(8, queue.count)
            let batch = Array(queue.prefix(batchSize))
            queue.removeFirst(batchSize)

            let listings = await withTaskGroup(of: Listing.self) { group -> [Listing] in
                for entry in batch {
                    group.addTask {
                        let result = await LibraryStore.listFolderAll(id: entry.id)
                        return Listing(id: entry.id, path: entry.path, files: result.0, folders: result.1)
                    }
                }
                var collected: [Listing] = []
                for await listing in group {
                    collected.append(listing)
                }
                return collected
            }

            for listing in listings {
                visited += 1
                for file in listing.files where AudioSupport.isAudio(file.name) {
                    let key = String(file.id)
                    if !seen.contains(key) {
                        seen.insert(key)
                        found.append(makeSong(from: file, folderPath: listing.path))
                    }
                }
                for folder in listing.folders {
                    queue.append((id: String(folder.id), path: listing.path + "/" + folder.name))
                }
            }

            scannedFolders = visited
            songs = found
            status = "已扫描 \(visited) 个目录，找到 \(found.count) 首"
            pendingSave += batchSize
            if pendingSave >= 8 {
                save()
                pendingSave = 0
            }
            if visited > 4000 {
                status = "目录太多，已扫描前 4000 个"
                break
            }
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

    private static func listFolderAll(id: String) async -> ([CloudFileItem], [CloudFileItem]) {
        var files: [CloudFileItem] = []
        var folders: [CloudFileItem] = []
        var page = 1
        while page <= 80 {
            do {
                let result = try await Cloud189API.shared.listFolder(folderId: id, pageNum: page)
                if result.files.isEmpty && result.folders.isEmpty {
                    break
                }
                files.append(contentsOf: result.files)
                folders.append(contentsOf: result.folders)
                page += 1
            } catch {
                break
            }
        }
        return (files, folders)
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
