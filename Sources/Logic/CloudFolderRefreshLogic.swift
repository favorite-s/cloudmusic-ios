import Foundation

/// 轻量 `/云盘音乐` 目录刷新用：按 fileId 合并，**不做删除**（iOS 本地扫描根是云盘根 `/`，不是 `/云盘音乐`）。
struct CloudRefreshFile: Equatable {
    let id: String
    let name: String
    let size: Int64
}

struct CloudFolderRefreshPlan: Equatable {
    let songs: [Song]
    let added: Int
    let updated: Int
}

enum CloudFolderRefreshLogic {
    static let maxFileSize: Int64 = 150 * 1024 * 1024

    /// 按 fileId 合并目录里的音频文件：
    /// - 已存在同 fileId：更新 name / size（变了才计 updated）；
    /// - 新 fileId：追加到列表末尾（计 added）；
    /// - 目录里没出现的老歌：**保留**（iOS 扫描根是 `/`，按 B 口径只有扫描根 == `/云盘音乐` 才收敛删除）；
    /// - 仅接受 AVPlayer 支持的音频后缀、大小 1B–150MB（新上传的 320k m4a 可能 <2MB，故不套用全盘扫描的 2MB 下限）。
    static func merge(songs: [Song], files: [CloudRefreshFile]) -> CloudFolderRefreshPlan {
        var result = songs
        var indexByID: [String: Int] = [:]
        for (i, s) in result.enumerated() where indexByID[s.id] == nil { indexByID[s.id] = i }
        var added = 0
        var updated = 0
        var seenNew = Set<String>()
        for f in files {
            guard AudioSupport.isSupported(f.name), f.size > 0, f.size <= maxFileSize else { continue }
            // 同一次列目录里新文件重复出现：只认第一条（不要用第二条把刚加的 name/size 改掉）。
            if seenNew.contains(f.id) { continue }
            if let i = indexByID[f.id] {
                if result[i].name != f.name || result[i].size != f.size {
                    result[i].name = f.name
                    result[i].size = f.size
                    updated += 1
                }
            } else {
                seenNew.insert(f.id)
                indexByID[f.id] = result.count
                result.append(Song(id: f.id, name: f.name, size: f.size))
                added += 1
            }
        }
        return CloudFolderRefreshPlan(songs: result, added: added, updated: updated)
    }
}
