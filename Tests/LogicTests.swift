import XCTest

final class CryptoSupportTests: XCTestCase {
    private let spkiPEM = """
    -----BEGIN PUBLIC KEY-----
    MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAsTNSbq4OsZjN+P9l+LQb
    HcMSYHCmwI/PbbqYLlqSAet8TcHbpssU5aZaj9QgNzJIxYQl26BbcA70oQSzJG/8
    MOssNSZl4g6wuvJLyhsAx0Cik1A4la3SzrBIF2thOEAxDIjpjZHN62xSHkd/1f/D
    vtsrXzafMTqoZzIQTsexxkDnvcrFc88UT77VuO+kD95/7eyhBnqufHFvqPwQkgtk
    r7e1SaXirR9gOF22ZSJ5dopMDC4rZjfG63ysQe+q50yzZ/2YsOVPuu++hSQSFQRv
    SHVrqx53OSglu2/7bxXJ4FCXzHYveqbi+F1qSEe6PfzARRDueeG/auxbCAV94lWv
    GQIDAQAB
    -----END PUBLIC KEY-----
    """

    func testHashAndHMACVectors() {
        XCTAssertEqual(CryptoSupport.md5Hex(Data("abc".utf8)), "900150983cd24fb0d6963f7d28e17f72")
        XCTAssertEqual(CryptoSupport.hmacSHA1Hex(key: "key", text: "The quick brown fox jumps over the lazy dog"),
                       "de7c9b85b8b78aa6bc8a7a36f70a90701c9db4d9")
    }

    func testAESECBVector() {
        let key = Data("0123456789abcdef".utf8)
        let plain = Data("hello cloudmusic".utf8)
        guard let out = CryptoSupport.aesECBEncrypt(plain, key: key) else {
            XCTFail("AES encrypt failed")
            return
        }
        XCTAssertEqual(CryptoSupport.hex(out),
                       "7e570a478e198315d5bff37330ea05e7377222e061a924c591cd9c27ea163ed4")
    }

    func testRSAKeyFromSPKIAndEncrypt() {
        guard let key = CryptoSupport.rsaPublicKey(pem: spkiPEM) else {
            XCTFail("SPKI public key parse failed")
            return
        }
        let secret = Data("0123456789abcdef01234567".utf8)
        guard let c1 = CryptoSupport.rsaEncryptPKCS1(secret, publicKey: key),
              let c2 = CryptoSupport.rsaEncryptPKCS1(secret, publicKey: key) else {
            XCTFail("RSA encrypt failed")
            return
        }
        XCTAssertEqual(c1.count, 256)
        XCTAssertEqual(c2.count, 256)
        // PKCS#1 v1.5 随机填充：两次密文应不相同。
        XCTAssertNotEqual(c1, c2)
    }

    func testPercentEncodeDecode() {
        XCTAssertEqual(CryptoSupport.percentEncode("云盘音乐收藏名单-20261220-103000-123.json"),
                       "%E4%BA%91%E7%9B%98%E9%9F%B3%E4%B9%90%E6%94%B6%E8%97%8F%E5%90%8D%E5%8D%95-20261220-103000-123.json")
        XCTAssertEqual(CryptoSupport.percentDecode("x-obs-acl=private%26foo%3Dbar"), "x-obs-acl=private&foo=bar")
        XCTAssertEqual(CryptoSupport.percentDecode("a+b%20c"), "a+b c")
    }
}

final class NameLogicTests: XCTestCase {
    func testCleanRemovesDownloaderSuffix() {
        XCTAssertEqual(SongName.clean("许嵩 - 摄影艺术 [mqms2].mp3"), "许嵩 - 摄影艺术.mp3")
        XCTAssertEqual(SongName.clean("许嵩 - 摄影艺术(1).mp3"), "许嵩 - 摄影艺术.mp3")
        XCTAssertEqual(SongName.clean("  A   B  .mp3 "), "A B.mp3")
    }

    func testSplitArtistTitleAndReversedTrackNumber() {
        let p = SongName.split("许嵩 - 摄影艺术.mp3")
        XCTAssertEqual(p.artist, "许嵩")
        XCTAssertEqual(p.title, "摄影艺术")

        let reversed = SongName.split("01 稻香 - 周杰伦.mp3")
        XCTAssertEqual(reversed.artist, "周杰伦")
        XCTAssertEqual(reversed.title, "稻香")

        let single = SongName.split("青狐媚.mp3")
        XCTAssertEqual(single.artist, "")
        XCTAssertEqual(single.title, "青狐媚")

        XCTAssertEqual(SongName.trackNo("01 稻香"), 1)
        XCTAssertEqual(SongName.trackNo("1984"), 0)
    }

    func testVersionBase() {
        XCTAssertEqual(SongName.versionBase("起风了 (Live)"), "起风了")
        XCTAssertEqual(SongName.versionBase("小丑面具 (2013第17届华语音乐榜中榜颁奖典礼现场)"), "小丑面具")
        XCTAssertEqual(SongName.versionBase("清明雨上 - 现场版"), "清明雨上")
        XCTAssertEqual(SongName.versionBase("演员"), "演员")
        XCTAssertEqual(SongName.versionBase("(Live)"), "(Live)")
    }

    func testUploadTimestampSuffixStripsAndMerges() {
        // 云盘同名上传自动加的时间戳：_YYYYMMDD_HHMMSS 与 _YYYYMMDD；只剥结尾、需合法日期。
        XCTAssertEqual(SongName.stripUploadTimestamp("盗将行_20190730_220150"), "盗将行")
        XCTAssertEqual(SongName.stripUploadTimestamp("盗将行_20190814_011654"), "盗将行")
        XCTAssertEqual(SongName.stripUploadTimestamp("盗将行_20190730"), "盗将行")
        XCTAssertEqual(SongName.stripUploadTimestamp("盗将行 (Live)_20190730_220150"), "盗将行 (Live)")
        XCTAssertEqual(SongName.versionBase("盗将行 (Live)_20190730_220150"), "盗将行")
        XCTAssertEqual(SongName.versionBase("盗将行_20190730_220150"), "盗将行")
        // 不误伤正常歌名 / 非日期数字
        XCTAssertEqual(SongName.stripUploadTimestamp("2002年的第一场雪"), "2002年的第一场雪")
        XCTAssertEqual(SongName.stripUploadTimestamp("1984"), "1984")
        XCTAssertEqual(SongName.stripUploadTimestamp("Track_2019"), "Track_2019")
        XCTAssertEqual(SongName.stripUploadTimestamp("Song_20241399"), "Song_20241399")

        let songs = [
            Song(id: "base", name: "花粥 马雨阳 - 盗将行.flac", size: 20_791_210,
                 artist: "花粥 马雨阳", title: "盗将行"),
            Song(id: "ts1", name: "花粥 马雨阳 - 盗将行_20190730_220150.flac", size: 20_791_210,
                 artist: "花粥 马雨阳", title: "盗将行_20190730_220150"),
            Song(id: "ts2", name: "花粥 马雨阳 - 盗将行_20190814_011654.flac", size: 20_791_210,
                 artist: "花粥 马雨阳", title: "盗将行_20190814_011654")
        ]
        XCTAssertEqual(SongName.displayTitle(songs[1], organize: true), "盗将行")
        XCTAssertEqual(LibraryOrganizer.titleKey(songs[1], organize: true),
                       LibraryOrganizer.titleKey(songs[0], organize: true))
        let mergeOn = LibraryOrganizer.buildPlan(songs: songs, favoriteIds: [], organize: true,
                                                  mergeSameName: true, sortMode: 0)
        XCTAssertEqual(mergeOn.local.count, 1)
        // 合并关闭、自动整理开：同大小差 <0.5MB 也归一组（与 Android 一致）
        let mergeOff = LibraryOrganizer.buildPlan(songs: songs, favoriteIds: [], organize: true,
                                                   mergeSameName: false, sortMode: 0)
        XCTAssertEqual(mergeOff.local.count, 1)
        // 自动整理关闭：按原始文件名保留 3 首，显示原始带时间戳标题
        XCTAssertEqual(SongName.displayTitle(songs[1], organize: false), "盗将行_20190730_220150")

        // 纯数字歌名 + _N 重复下载后缀：只剥 _N，纯数字正常歌名 / 非纯数字基数不动。
        XCTAssertEqual(SongName.stripNumericIdSuffix("211988085_2"), "211988085")
        XCTAssertEqual(SongName.stripNumericIdSuffix("230435527_2"), "230435527")
        XCTAssertEqual(SongName.stripNumericIdSuffix("9277"), "9277")
        XCTAssertEqual(SongName.stripNumericIdSuffix("9277☆免费资源微信kisslixu_3"), "9277☆免费资源微信kisslixu_3")
        XCTAssertEqual(SongName.stripNumericIdSuffix("Track_2"), "Track_2")
        XCTAssertEqual(SongName.stripNumericIdSuffix("123abc_2"), "123abc_2")
        XCTAssertEqual(SongName.versionBase("230435527_2"), "230435527")
        let numeric = Song(id: "dd1", name: "dd-230435527_2.mp3", size: 2_400_000,
                           artist: "dd", title: "230435527_2")
        XCTAssertEqual(SongName.displayTitle(numeric, organize: true), "230435527")
        XCTAssertEqual(SongName.displayTitle(numeric, organize: false), "230435527_2")
        let pureNumber = Song(id: "9277", name: "北岛诗-9277.mp3", size: 2_900_000,
                              artist: "北岛诗", title: "9277")
        XCTAssertEqual(SongName.displayTitle(pureNumber, organize: true), "9277")

        // 用户澄清：不是给 9277 特判“不整理”；像之前那样整理，只要新规则别误杀正常歌名。
        // 9277 本体（无后缀）不动；9277(1)/(2) 仍按原有 clean/同名合并去重；带广告的 _3 不因新规则被改。
        XCTAssertEqual(SongName.clean("北岛诗-9277(1).mp3"), "北岛诗-9277.mp3")
        XCTAssertEqual(SongName.displayTitle(pureNumber, organize: true), "9277")
        let adTitle = Song(id: "ad", name: "深七-9277☆免费资源微信kisslixu_3.mp3", size: 5_700_000,
                           artist: "深七", title: "9277☆免费资源微信kisslixu_3")
        XCTAssertEqual(SongName.displayTitle(adTitle, organize: true), "9277☆免费资源微信kisslixu_3")
        let stems = [
            Song(id: "9277a", name: "北岛诗-9277.mp3", size: 2_900_000, artist: "北岛诗", title: "9277"),
            Song(id: "9277b", name: "北岛诗-9277(1).mp3", size: 2_900_000, artist: "北岛诗", title: "9277"),
            Song(id: "9277c", name: "北岛诗-9277(2).mp3", size: 2_900_000, artist: "北岛诗", title: "9277")
        ]
        let stemPlan = LibraryOrganizer.buildPlan(songs: stems, favoriteIds: [], organize: true,
                                                    mergeSameName: true, sortMode: 0)
        XCTAssertEqual(stemPlan.local.count, 1)
    }

    func testNonMusic() {
        XCTAssertTrue(SongName.isNonMusic("英语听力 第3讲.mp3"))
        XCTAssertTrue(SongName.isNonMusic("睡前故事 第12集.mp3"))
        XCTAssertFalse(SongName.isNonMusic("许嵩 - 摄影艺术.mp3"))
    }

    private func song(_ id: String, _ name: String, _ mb: Double) -> Song {
        Song(id: id, name: name, size: Int64(mb * 1024 * 1024))
    }

    func testMergeSameNameOffKeepsBigVersions() {
        let songs = [
            song("a", "许嵩 - 摄影艺术.mp3", 5.0),
            song("b", "许嵩 - 摄影艺术 (Live).mp3", 5.2),
            song("c", "许嵩 - 摄影艺术.flac", 20.0),
            song("d", "许嵩 - 其他.mp3", 4.0),
            song("e", "纯音乐 - 背景.mp3", 4.5)
        ]
        let plan = LibraryOrganizer.buildPlan(songs: songs, favoriteIds: [], organize: true,
                                               mergeSameName: false, sortMode: 0)
        // 同名组内按体积从大到小（组内相邻）；20MB 的 flac 与 5MB 的两个 mp3 分属不同簇。
        XCTAssertEqual(plan.local.map { $0.id }, ["c", "b", "d", "e"])
        XCTAssertEqual(plan.favorites.count, 0)
    }

    func testMergeSameNameOnCollapsesAllVersions() {
        let songs = [
            song("a", "许嵩 - 摄影艺术.mp3", 5.0),
            song("b", "许嵩 - 摄影艺术 (Live).mp3", 5.2),
            song("c", "许嵩 - 摄影艺术.flac", 20.0),
            song("d", "许嵩 - 其他.mp3", 4.0)
        ]
        let plan = LibraryOrganizer.buildPlan(songs: songs, favoriteIds: [], organize: true,
                                               mergeSameName: true, sortMode: 0)
        XCTAssertEqual(plan.local.map { $0.id }, ["c", "d"])
    }

    func testFavoriteVersionIsPreferredAsRepresentative() {
        let songs = [
            song("a", "许嵩 - 摄影艺术.mp3", 5.0),
            song("b", "许嵩 - 摄影艺术 (Live).mp3", 5.2),
            song("c", "许嵩 - 摄影艺术.flac", 20.0),
            song("d", "许嵩 - 其他.mp3", 4.0)
        ]
        var plan = LibraryOrganizer.buildPlan(songs: songs, favoriteIds: ["a"], organize: true,
                                               mergeSameName: true, sortMode: 0)
        XCTAssertEqual(plan.local.first?.id, "a")
        XCTAssertEqual(plan.favorites.map { $0.id }, ["a"])
        XCTAssertEqual(plan.localRepByRawId["c"], "a")
        XCTAssertEqual(plan.favoriteRepByRawId["c"], "a")

        plan = LibraryOrganizer.buildPlan(songs: songs, favoriteIds: ["a"], organize: true,
                                           mergeSameName: false, sortMode: 0)
        // 合并关闭：20MB 是另一簇，仍是自己的代表；5MB 这一簇里收藏版本 a 胜出。
        XCTAssertEqual(plan.local.map { $0.id }, ["c", "a", "d"])
        XCTAssertEqual(plan.favorites.map { $0.id }, ["a"])
    }

    func testOrganizeOffShowsRawSongs() {
        let songs = [
            song("a", "英语听力 第3讲.mp3", 5.0),
            song("b", "许嵩 - 摄影艺术 (Live).mp3", 5.2)
        ]
        let plan = LibraryOrganizer.buildPlan(songs: songs, favoriteIds: [], organize: false,
                                               mergeSameName: false, sortMode: 0)
        XCTAssertEqual(plan.local.count, 2)
        let pair = SongName.of(songs[1], organize: false)
        XCTAssertEqual(pair.title, "摄影艺术 (Live)")
    }

    func testSortModes() {
        let songs = [
            song("a", "C歌手 - B歌.mp3", 5.0),
            song("b", "A歌手 - A歌.mp3", 7.0),
            song("c", "B歌手 - C歌.mp3", 3.0)
        ]
        let title = LibraryOrganizer.sortSongs(songs, mode: 1, organize: true)
        XCTAssertEqual(title.map { $0.id }, ["b", "a", "c"])
        let artist = LibraryOrganizer.sortSongs(songs, mode: 2, organize: true)
        XCTAssertEqual(artist.map { $0.id }, ["b", "c", "a"])
        let size = LibraryOrganizer.sortSongs(songs, mode: 3, organize: true)
        XCTAssertEqual(size.map { $0.id }, ["c", "a", "b"])
    }

    func testFavoritesOrderByAddedAtNewestFirst() {
        let songs = [song("a", "A - 甲.mp3", 5), song("b", "B - 乙.mp3", 5), song("c", "C - 丙.mp3", 5)]
        let ordered = LibraryOrganizer.orderFavorites(
            songs,
            addedAtByRepId: ["a": 100, "b": 300, "c": 200],
            titleKeyByRepId: ["a": "甲", "b": "乙", "c": "丙"]
        )
        XCTAssertEqual(ordered.map { $0.id }, ["b", "c", "a"])
    }

    func testFavoritesOrderZeroLastAndIdStringTieBreak() {
        let songs = [song("1000", "D - 丁.mp3", 5), song("800", "E - 戊.mp3", 5),
                     song("900", "A - 甲.mp3", 5), song("999", "X - 子.mp3", 5)]
        // ts>0: "999" 与 "900" 同为 300 → id 字符串降序；ts=0: "800" 在 "1000" 前
        // （UTF-16 字典序 "8" > "1"，不是数值比较）。
        let ordered = LibraryOrganizer.orderFavorites(
            songs,
            addedAtByRepId: ["999": 300, "900": 300],
            titleKeyByRepId: ["999": "z", "900": "a", "800": "a", "1000": "b"]
        )
        XCTAssertEqual(ordered.map { $0.id }, ["999", "900", "800", "1000"])
    }

    func testFavoritesOrderTieFallsBackToRawNameThenSize() {
        // 极端异常：代表 id 相同（正常不会发生）时，才按 rawName → size 兜底。
        let songs = [song("same", "同名 B.mp3", 5), song("same", "同名 A.mp3", 5),
                     song("same", "同名 B.mp3", 6)]
        let ordered = LibraryOrganizer.orderFavorites(
            songs,
            addedAtByRepId: ["same": 500],
            titleKeyByRepId: ["same": "同名"]
        )
        XCTAssertEqual(ordered.map { $0.name }, ["同名 B.mp3", "同名 B.mp3", "同名 A.mp3"])
        XCTAssertEqual(ordered.map { $0.size }, [6_291_456, 5_242_880, 5_242_880])
    }

    func testFavoritesDisplayOrderMatchesThreeWayVector() {
        // 与 Android / PC 对拍过的固定向量：organize=true, mergeSameName=true。
        // 组 ts=max(组内 addedAt)，0 最后；同 ts 代表行 id 字符串 UTF-16 降序。
        let songs = [
            Song(id: "1000", name: "歌手 - 甲.mp3", size: 100),
            Song(id: "999", name: "歌手 - 乙.mp3", size: 100),
            Song(id: "900", name: "歌手 - 丙.mp3", size: 100),
            Song(id: "800", name: "歌手 - 丁.mp3", size: 100),
            Song(id: "700", name: "歌手 - 戊.mp3", size: 100),
            Song(id: "600", name: "歌手 - 己.mp3", size: 100),
            Song(id: "z0", name: "歌手 - 零.mp3", size: 100),
            Song(id: "g1", name: "歌手 - 组内版本.mp3", size: 100),
            Song(id: "g2", name: "歌手 - 组内版本.flac", size: 200),
            Song(id: "h1", name: "歌手 - 同大小版本.flac", size: 200),
            Song(id: "h2", name: "歌手 - 同大小版本.mp3", size: 200)
        ]
        let favorites = [
            FavoriteItem(songId: "1000", name: "歌手 - 甲.mp3", size: 100, addedAt: 300),
            FavoriteItem(songId: "999", name: "歌手 - 乙.mp3", size: 100, addedAt: 300),
            FavoriteItem(songId: "900", name: "歌手 - 丙.mp3", size: 100, addedAt: 300),
            FavoriteItem(songId: "800", name: "歌手 - 丁.mp3", size: 100, addedAt: 300),
            FavoriteItem(songId: "700", name: "歌手 - 戊.mp3", size: 100, addedAt: 200),
            FavoriteItem(songId: "600", name: "歌手 - 己.mp3", size: 100, addedAt: 0),
            FavoriteItem(songId: "z0", name: "歌手 - 零.mp3", size: 100, addedAt: 0),
            FavoriteItem(songId: "g1", name: "歌手 - 组内版本.mp3", size: 100, addedAt: 600),
            FavoriteItem(songId: "g2", name: "歌手 - 组内版本.flac", size: 200, addedAt: 100),
            FavoriteItem(songId: "h1", name: "歌手 - 同大小版本.flac", size: 200, addedAt: 400),
            FavoriteItem(songId: "h2", name: "歌手 - 同大小版本.mp3", size: 200, addedAt: 400)
        ]
        let favoriteIds = Set(songs.filter { song in
            favorites.contains { SyncLogic.favoriteMatched($0, song: song) }
        }.map { $0.id })
        XCTAssertEqual(favoriteIds.count, 11, "strict-id：11 条收藏都应只匹配自己的 id")
        let plan = LibraryOrganizer.buildPlan(songs: songs, favoriteIds: favoriteIds,
                                              organize: true, mergeSameName: true, sortMode: 0)
        let ordered = LibraryOrganizer.favoriteDisplaySongs(plan: plan, activeSongs: songs,
                                                             favoriteIds: favoriteIds, favorites: favorites)
        XCTAssertEqual(ordered.map { $0.id },
                       ["g2", "h1", "999", "900", "800", "1000", "700", "z0", "600"])
        // 代表行：g 组取 size 更大的 g2（即使 g1 的 addedAt 更大）；h 组同 size 取 id 较小 h1。
        XCTAssertEqual(plan.favoriteRepByRawId["g1"], "g2")
        XCTAssertEqual(plan.favoriteRepByRawId["h2"], "h1")
    }
}

final class LyricsLogicTests: XCTestCase {
    func testParseMultiTimestampAndOffset() {
        let lrc = """
        [ti:测试]
        [offset:500]
        [00:01.00]第一句
        [00:02.500][00:10.00]第二句
        [00:05.25]第三句
        [00:07.00]
        """
        let lines = LyricsLogic.parse(lrc)
        XCTAssertEqual(lines.map { $0.text }, ["第一句", "第二句", "第三句", "第二句"])
        XCTAssertEqual(lines[0].time, 1.5, accuracy: 0.001)
        XCTAssertEqual(lines[1].time, 3.0, accuracy: 0.001)
        XCTAssertEqual(lines[2].time, 5.75, accuracy: 0.001)
        XCTAssertEqual(lines[3].time, 10.5, accuracy: 0.001)
    }

    func testIndexAndSweepProgress() {
        let lines = [
            LyricLine(id: 0, time: 1.0, text: "a"),
            LyricLine(id: 1, time: 4.0, text: "b"),
            LyricLine(id: 2, time: 9.0, text: "c")
        ]
        XCTAssertEqual(LyricsLogic.index(at: 0.5, lines: lines), -1)
        XCTAssertEqual(LyricsLogic.index(at: 1.0, lines: lines), 0)
        XCTAssertEqual(LyricsLogic.index(at: 4.2, lines: lines), 1)
        XCTAssertEqual(LyricsLogic.index(at: 99, lines: lines), 2)
        XCTAssertEqual(LyricsLogic.sweepProgress(at: 2.5, index: 0, lines: lines, duration: 20), 0.5, accuracy: 0.001)
        XCTAssertEqual(LyricsLogic.sweepProgress(at: 20, index: 2, lines: lines, duration: 20), 1.0, accuracy: 0.001)
        // 2.3.5 对齐 Android：最后一句固定 4 秒扫完（不再用整首歌时长当 span）。
        XCTAssertEqual(LyricsLogic.sweepProgress(at: 11.0, index: 2, lines: lines, duration: 20), 0.5, accuracy: 0.001)
        XCTAssertEqual(LyricsLogic.sweepProgress(at: 13.0, index: 2, lines: lines, duration: 20), 1.0, accuracy: 0.001)
    }

    func testUsable() {
        XCTAssertTrue(LyricsLogic.usable("[00:01.00]a\n[00:02.00]b"))
        XCTAssertFalse(LyricsLogic.usable("没有时间标签的歌词"))
        XCTAssertFalse(LyricsLogic.usable("[00:01.00]只有一句"))
    }
}

final class AppSettingsDefaultTests: XCTestCase {
    func testMergeSameNameDefaultsTrueAndExplicitFalsePreserved() throws {
        // 三端统一默认：未保存设置时 mergeSameName=true；用户显式保存的 false 不被覆盖。
        XCTAssertTrue(AppSettings().mergeSameName)
        let missing = Data("{}".utf8)
        XCTAssertTrue(try JSONDecoder().decode(AppSettings.self, from: missing).mergeSameName)
        let explicitFalse = Data(#"{"mergeSameName":false}"#.utf8)
        XCTAssertFalse(try JSONDecoder().decode(AppSettings.self, from: explicitFalse).mergeSameName)
        let explicitTrue = Data(#"{"mergeSameName":true}"#.utf8)
        XCTAssertTrue(try JSONDecoder().decode(AppSettings.self, from: explicitTrue).mergeSameName)
    }
}

final class LyricMatchLogicTests: XCTestCase {
    func testExactStudioBeatsLiveAndWrongArtist() {
        let studio = LyricMatchLogic.score(
            targetTitle: "晴天", targetArtist: "周杰伦", targetDuration: 269,
            candidateTitle: "晴天", candidateArtist: "周杰伦",
            candidateDuration: 269, candidateEndTime: 265)
        XCTAssertEqual(studio.total, 1.0, accuracy: 0.0001)
        XCTAssertEqual(studio.title, 1.0, accuracy: 0.0001)
        XCTAssertEqual(studio.artist, 1.0, accuracy: 0.0001)
        XCTAssertEqual(studio.version, 1.0, accuracy: 0.0001)
        XCTAssertEqual(studio.duration, 1.0, accuracy: 0.0001)

        let live = LyricMatchLogic.score(
            targetTitle: "晴天", targetArtist: "周杰伦", targetDuration: 269,
            candidateTitle: "晴天 (Live)", candidateArtist: "周杰伦",
            candidateDuration: 269, candidateEndTime: 265)
        XCTAssertGreaterThan(studio.total, live.total)
        XCTAssertLessThan(live.version, 0.5)

        let wrongArtist = LyricMatchLogic.score(
            targetTitle: "晴天", targetArtist: "周杰伦", targetDuration: 269,
            candidateTitle: "晴天", candidateArtist: "翻唱歌手",
            candidateDuration: 269, candidateEndTime: 265)
        XCTAssertEqual(wrongArtist.artist, 0.12, accuracy: 0.001)
        XCTAssertGreaterThan(studio.total, wrongArtist.total)
        XCTAssertGreaterThan(studio.total, live.total)
    }

    func testTargetLivePrefersLiveVersion() {
        let targetLive = LyricMatchLogic.score(
            targetTitle: "晴天 (Live)", targetArtist: "周杰伦", targetDuration: 269,
            candidateTitle: "晴天 (Live)", candidateArtist: "周杰伦",
            candidateDuration: 269, candidateEndTime: 265)
        XCTAssertEqual(targetLive.version, 1.0, accuracy: 0.0001)
        let studio = LyricMatchLogic.score(
            targetTitle: "晴天 (Live)", targetArtist: "周杰伦", targetDuration: 269,
            candidateTitle: "晴天", candidateArtist: "周杰伦",
            candidateDuration: 269, candidateEndTime: 265)
        XCTAssertLessThan(studio.version, targetLive.version)
        XCTAssertGreaterThan(targetLive.total, studio.total)
        // 现场版 与 现场版 的不同写法视为同一版本
        XCTAssertEqual(LyricMatchLogic.versionScore(target: "晴天 (Live)", candidate: "晴天 现场版"), 1.0, accuracy: 0.0001)
    }

    func testDurationRealAndEndTimeFallback() {
        let exact = LyricMatchLogic.score(
            targetTitle: "晴天", targetArtist: "周杰伦", targetDuration: 269,
            candidateTitle: "晴天", candidateArtist: "周杰伦",
            candidateDuration: 269, candidateEndTime: 265)
        let far = LyricMatchLogic.score(
            targetTitle: "晴天", targetArtist: "周杰伦", targetDuration: 269,
            candidateTitle: "晴天", candidateArtist: "周杰伦",
            candidateDuration: 300, candidateEndTime: 295)
        XCTAssertLessThan(far.duration, 0.2)
        XCTAssertGreaterThan(exact.total, far.total)

        // 没有真实时长时退回最后一句时间：留 4 秒尾巴余量，仍应判为接近
        let endOnly = LyricMatchLogic.score(
            targetTitle: "晴天", targetArtist: "周杰伦", targetDuration: 269,
            candidateTitle: "晴天", candidateArtist: "周杰伦",
            candidateDuration: nil, candidateEndTime: 265)
        XCTAssertGreaterThan(endOnly.duration, 0.9)
        // 目标时长未知时不做惩罚
        let unknown = LyricMatchLogic.score(
            targetTitle: "晴天", targetArtist: "周杰伦", targetDuration: 0,
            candidateTitle: "晴天", candidateArtist: "周杰伦",
            candidateDuration: nil, candidateEndTime: 265)
        XCTAssertEqual(unknown.duration, 1.0, accuracy: 0.0001)
    }

    func testTitleArtistVersionHelpers() {
        XCTAssertEqual(LyricMatchLogic.titleScore(target: "晴天", candidate: "晴天 (Live)"), 1.0, accuracy: 0.0001)
        XCTAssertEqual(LyricMatchLogic.titleScore(target: "七里香", candidate: "七里香 "), 1.0, accuracy: 0.0001)
        XCTAssertGreaterThan(LyricMatchLogic.titleScore(target: "晴天", candidate: "晴天"),
                             LyricMatchLogic.titleScore(target: "晴天", candidate: "雨天"))
        XCTAssertEqual(LyricMatchLogic.artistScore(target: "金志文&汤晓菲", candidate: "金志文、汤晓菲"), 1.0, accuracy: 0.0001)
        XCTAssertGreaterThan(LyricMatchLogic.artistScore(target: "许嵩", candidate: "许嵩/周杰伦"), 0.8)
        XCTAssertEqual(LyricMatchLogic.versionTokens("晴天 (Live)"), ["live"])
        XCTAssertEqual(LyricMatchLogic.versionTokens("晴天 现场版"), ["live"])
        XCTAssertTrue(LyricMatchLogic.versionTokens("晴天 伴奏").contains("instrumental"))
    }

    func testLyricTextKeyIgnoresTimestampsAndWhitespace() {
        let a = LyricMatchLogic.lyricTextKey("[00:01.00]你 好\n[00:02.50]世界")
        let b = LyricMatchLogic.lyricTextKey("[ar:测试]\n[00:01.40]你好\n[00:03.00]世界")
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, LyricMatchLogic.lyricTextKey("[00:01.00]你好\n[00:02.00]再见"))
    }
}

final class SyncLogicTests: XCTestCase {
    private let t0: Int64 = 1_700_000_000_000

    private func fav(_ id: String, _ at: Int64, name: String? = nil) -> FavoriteItem {
        FavoriteItem(songId: id, name: name ?? "song-\(id).mp3", size: 1000, addedAt: at)
    }

    private func tomb(_ id: String, _ at: Int64) -> FavoriteTombstone {
        FavoriteTombstone(songId: id, name: "song-\(id).mp3", size: 1000, removedAt: at)
    }

    func testDeletionWinsWhenTombstoneNewerThanFavorite() {
        let local = SyncLocalState(favorites: [fav("X", 500)])
        let remote = SharedSyncFile(favorites: [], favoriteRemoved: [tomb("X", 1000)], lyrics: [], offsets: [], deleted: [])
        let r = SyncLogic.merge(local: local, remote: remote, hasRemote: true, legacy: false)
        XCTAssertTrue(r.favorites.isEmpty)
        XCTAssertEqual(r.favoriteRemoved.map { $0.songId }, ["X"])
        XCTAssertTrue(r.favoritesChanged || r.removedChanged)
        XCTAssertFalse(r.needsUpload)
    }

    func testReFavoriteNewerThanTombstoneWins() {
        let local = SyncLocalState(favorites: [fav("X", 3000)], favoriteRemoved: [tomb("X", 1000)])
        let remote = SharedSyncFile(favorites: [], favoriteRemoved: [tomb("X", 1000)], lyrics: [], offsets: [], deleted: [])
        let r = SyncLogic.merge(local: local, remote: remote, hasRemote: true, legacy: false)
        XCTAssertEqual(r.favorites.map { $0.songId }, ["X"])
        XCTAssertTrue(r.favoriteRemoved.isEmpty)
        XCTAssertTrue(r.needsUpload)
    }

    func testEqualTimestampDeletionWins() {
        let local = SyncLocalState(favorites: [fav("X", 1000)])
        let remote = SharedSyncFile(favorites: [], favoriteRemoved: [tomb("X", 1000)], lyrics: [], offsets: [], deleted: [])
        let r = SyncLogic.merge(local: local, remote: remote, hasRemote: true, legacy: false)
        XCTAssertTrue(r.favorites.isEmpty)
        XCTAssertEqual(r.favoriteRemoved.count, 1)
    }

    func testRemoteAddIsPreservedWhenLocalDirtyOnlyByOffset() {
        let local = SyncLocalState(
            favorites: [fav("A", 1000)],
            lyrics: [],
            offsets: [OffsetRecord(id: "A", offset: 500, updatedAt: t0)],
            dirty: true
        )
        let remote = SharedSyncFile(favorites: [fav("A", 1000), fav("Y", 2000)], favoriteRemoved: [],
                                    lyrics: [], offsets: [], deleted: [])
        let r = SyncLogic.merge(local: local, remote: remote, hasRemote: true, legacy: false)
        XCTAssertEqual(Set(r.favorites.compactMap { $0.songId }), ["A", "Y"])
        XCTAssertTrue(r.needsUpload)
        XCTAssertEqual(r.offsets.first?.offset, 500)
    }

    func testOnlyLyricsLocalStillUploads() {
        let local = SyncLocalState(lyrics: [LyricRecord(id: "A", text: "[00:01.00]hi", updatedAt: t0)])
        let remote = SharedSyncFile()
        let r = SyncLogic.merge(local: local, remote: remote, hasRemote: true, legacy: false)
        XCTAssertTrue(r.needsUpload)
        XCTAssertEqual(r.lyrics.count, 1)
        // 只有本地有歌词：本机状态无需变化（lyricsChanged=false），但需要补传云端（needsUpload=true）。
        XCTAssertFalse(r.lyricsChanged)
    }

    func testNoChangeDoesNotUpload() {
        let remote = SharedSyncFile(favorites: [fav("A", 1000)],
                                    favoriteRemoved: [],
                                    lyrics: [LyricRecord(id: "A", text: "[00:01.00]hi", updatedAt: t0)],
                                    offsets: [OffsetRecord(id: "A", offset: -500, updatedAt: t0)],
                                    deleted: [])
        let local = SyncLocalState(favorites: [fav("A", 1000)],
                                   lyrics: [LyricRecord(id: "A", text: "[00:01.00]hi", updatedAt: t0)],
                                   offsets: [OffsetRecord(id: "A", offset: -500, updatedAt: t0)],
                                   deleted: [], dirty: false)
        let r = SyncLogic.merge(local: local, remote: remote, hasRemote: true, legacy: false)
        XCTAssertFalse(r.needsUpload)
        XCTAssertFalse(r.lyricsChanged)
        XCTAssertFalse(r.offsetsChanged)
    }

    func testRemoteNewerLyricsWins() {
        let local = SyncLocalState(lyrics: [LyricRecord(id: "A", text: "old", updatedAt: 1000)])
        let remote = SharedSyncFile(lyrics: [LyricRecord(id: "A", text: "new", updatedAt: 2000)])
        let r = SyncLogic.merge(local: local, remote: remote, hasRemote: true, legacy: false)
        XCTAssertEqual(r.lyrics.first?.text, "new")
        XCTAssertTrue(r.lyricsChanged)
        XCTAssertFalse(r.needsUpload)
    }

    /// 歌词 / 偏移按 song id 各自合并：A 的更新 / 归零不能覆盖或清掉 B；无记录=默认（不删除）。
    func testLyricsAndOffsetsArePerSongAndResetScoped() {
        let local = SyncLocalState(
            lyrics: [LyricRecord(id: "A", text: "[00:01.00]A-new", updatedAt: 3000)],
            offsets: [OffsetRecord(id: "A", offset: 0, updatedAt: 3000),
                      OffsetRecord(id: "B", offset: -500, updatedAt: 2000)]
        )
        let remote = SharedSyncFile(
            lyrics: [LyricRecord(id: "A", text: "[00:01.00]A-old", updatedAt: 1000),
                     LyricRecord(id: "B", text: "[00:02.00]B", updatedAt: 2000)],
            offsets: [OffsetRecord(id: "A", offset: 500, updatedAt: 1000),
                      OffsetRecord(id: "B", offset: -500, updatedAt: 2000)]
        )
        let r = SyncLogic.merge(local: local, remote: remote, hasRemote: true, legacy: false)
        let lyrics = Dictionary(uniqueKeysWithValues: r.lyrics.map { ($0.id, $0) })
        let offsets = Dictionary(uniqueKeysWithValues: r.offsets.map { ($0.id, $0) })
        XCTAssertEqual(lyrics.count, 2)
        XCTAssertEqual(lyrics["A"]?.text, "[00:01.00]A-new")
        XCTAssertEqual(lyrics["B"]?.text, "[00:02.00]B")
        XCTAssertEqual(offsets.count, 2)
        XCTAssertEqual(offsets["A"]?.offset, 0)      // A 的归零（updatedAt 较新）赢过远端 +500
        XCTAssertEqual(offsets["B"]?.offset, -500)   // B 保持自己的 -500，不受 A 归零影响
        XCTAssertEqual(offsets["B"]?.updatedAt, 2000)
    }

    func testSameTimestampDifferentLyricsCountsAsLocalNewer() {
        let local = SyncLocalState(lyrics: [LyricRecord(id: "A", text: "local", updatedAt: 1000)])
        let remote = SharedSyncFile(lyrics: [LyricRecord(id: "A", text: "remote", updatedAt: 1000)])
        let r = SyncLogic.merge(local: local, remote: remote, hasRemote: true, legacy: false)
        XCTAssertEqual(r.lyrics.first?.text, "local")
        XCTAssertTrue(r.needsUpload)
    }

    func testNoRemoteFileUploadsWhenLocalHasData() {
        let local = SyncLocalState(favorites: [fav("A", 1000)])
        let r = SyncLogic.merge(local: local, remote: SharedSyncFile(), hasRemote: false, legacy: false)
        XCTAssertTrue(r.needsUpload)
        let empty = SyncLogic.merge(local: SyncLocalState(), remote: SharedSyncFile(), hasRemote: false, legacy: false)
        XCTAssertFalse(empty.needsUpload)
    }

    func testLegacyFileAlwaysUploads() {
        let remote = SharedSyncFile(favorites: [fav("A", 0)])
        let local = SyncLocalState(favorites: [fav("A", 0)])
        let r = SyncLogic.merge(local: local, remote: remote, hasRemote: true, legacy: true)
        XCTAssertTrue(r.needsUpload)
        XCTAssertEqual(r.favorites.first?.addedAt, 0)
    }

    func testDeletedEventMerge() {
        let local = SyncLocalState(deleted: [DeletedEvent(songId: "A", name: "a.mp3", size: 100, deletedAt: 1000)])
        let remote = SharedSyncFile(deleted: [DeletedEvent(songId: "A", name: "a.mp3", size: 100, restoredAt: 2000)])
        let r = SyncLogic.merge(local: local, remote: remote, hasRemote: true, legacy: false)
        XCTAssertEqual(r.deleted.count, 1)
        XCTAssertFalse(r.deleted.first!.isDeleted)
        XCTAssertTrue(r.deletedChanged)
        XCTAssertFalse(r.needsUpload)

        let local2 = SyncLocalState(deleted: [DeletedEvent(songId: "A", name: "a.mp3", size: 100, deletedAt: 3000)])
        let r2 = SyncLogic.merge(local: local2, remote: remote, hasRemote: true, legacy: false)
        XCTAssertTrue(r2.deleted.first!.isDeleted)
        XCTAssertTrue(r2.needsUpload)

        // 相同时间删除优先
        let local3 = SyncLocalState(deleted: [DeletedEvent(songId: "B", name: "b.mp3", size: 100, deletedAt: 5000)])
        let remote3 = SharedSyncFile(deleted: [DeletedEvent(songId: "B", name: "b.mp3", size: 100, restoredAt: 5000)])
        let r3 = SyncLogic.merge(local: local3, remote: remote3, hasRemote: true, legacy: false)
        XCTAssertTrue(r3.deleted.first!.isDeleted)
        XCTAssertTrue(r3.needsUpload)
    }

    func testLegacyListFieldAndFileNameAlias() throws {
        let json = """
        {"app":"云盘音乐","format":1,"updatedAt":1,"list":[{"id":"A","fileName":"a.mp3","size":100}],
         "favoriteRemoved":[],"lyrics":[],"lyricOffsets":[],"deleted":[]}
        """
        let file = try JSONDecoder().decode(SharedSyncFile.self, from: Data(json.utf8))
        XCTAssertEqual(file.favorites.count, 1)
        XCTAssertEqual(file.favorites[0].name, "a.mp3")
        XCTAssertEqual(file.favorites[0].addedAt, 0)
        XCTAssertEqual(file.favorites[0].key, "i:A")
    }

    func testFavoritesFileName() {
        XCTAssertTrue(SyncLogic.isFavoritesFileName("云盘音乐收藏名单-20261220-103000-123.json"))
        XCTAssertTrue(SyncLogic.isFavoritesFileName("云音乐收藏名单-20261219-163044-587.json"))
        XCTAssertFalse(SyncLogic.isFavoritesFileName("云盘音乐收藏名单-手工备份.json"))
        XCTAssertFalse(SyncLogic.isFavoritesFileName("云盘音乐收藏名单-20261220-103000-123.json.bak"))
        let name = SyncLogic.fileName(at: Date(timeIntervalSince1970: 0))
        XCTAssertTrue(SyncLogic.isFavoritesFileName(name), name)
    }

    func testFavoriteMatchByLegacyIdOrName() {
        let song = Song(id: "new-id", name: "a.mp3", size: 1000)
        XCTAssertTrue(SyncLogic.favoriteMatched(FavoriteItem(songId: "new-id", name: "whatever", size: 0, addedAt: 1), song: song))
        XCTAssertTrue(SyncLogic.favoriteMatched(FavoriteItem(songId: nil, name: "a.mp3", size: 1000, addedAt: 1), song: song))
        XCTAssertFalse(SyncLogic.favoriteMatched(FavoriteItem(songId: "old-id", name: "a.mp3", size: 999, addedAt: 1), song: song))
        // 三端统一：有 id 的收藏严格按 id，同名同大小的其他副本不再算已收藏。
        XCTAssertFalse(SyncLogic.favoriteMatched(FavoriteItem(songId: "other-id", name: "a.mp3", size: 1000, addedAt: 1), song: song))
        // 缺 id 的旧收藏才回退到同名+同大小。
        XCTAssertFalse(SyncLogic.favoriteMatched(FavoriteItem(songId: nil, name: "a.mp3", size: 999, addedAt: 1), song: song))
    }

    func testDeletedLookup() {
        let song = Song(id: "A", name: "a.mp3", size: 100)
        XCTAssertTrue(SyncLogic.isSongDeleted(song, events: [DeletedEvent(songId: "A", name: "a.mp3", size: 100, deletedAt: 10)]))
        XCTAssertFalse(SyncLogic.isSongDeleted(song, events: [DeletedEvent(songId: "A", name: "a.mp3", size: 100, restoredAt: 20)]))
        XCTAssertTrue(SyncLogic.isSongDeleted(song, events: [DeletedEvent(songId: nil, name: "a.mp3", size: 100, deletedAt: 10)]))
    }
}

final class CloudFolderRefreshLogicTests: XCTestCase {
    func testAddsByFileIDUpdatesNameSizeAndNeverDeletes() {
        // 本地扫描根是云盘根 `/`，不是 `/云盘音乐` → 目录里没出现的老歌不能被删。
        let songs = [
            Song(id: "A", name: "旧名.flac", size: 100),
            Song(id: "B", name: "保留.mp3", size: 200)
        ]
        let files = [
            CloudRefreshFile(id: "A", name: "新名.flac", size: 120),
            CloudRefreshFile(id: "C", name: "新上传.m4a", size: 1_800_000),
            CloudRefreshFile(id: "D", name: "封面.jpg", size: 5000),
            CloudRefreshFile(id: "C", name: "重复.md5.m4a", size: 1_800_000)
        ]
        let plan = CloudFolderRefreshLogic.merge(songs: songs, files: files)
        XCTAssertEqual(plan.added, 1)
        XCTAssertEqual(plan.updated, 1)
        XCTAssertEqual(plan.songs.map(\.id), ["A", "B", "C"])
        XCTAssertEqual(plan.songs[0].name, "新名.flac")
        XCTAssertEqual(plan.songs[0].size, 120)
        XCTAssertEqual(plan.songs[1].name, "保留.mp3") // 没在目录里也保留（不收敛删除）
        XCTAssertEqual(plan.songs[2].name, "新上传.m4a")
    }

    func testSameFileIDNoChangeAndSizeFilters() {
        let songs = [Song(id: "A", name: "a.mp3", size: 100)]
        let same = CloudFolderRefreshLogic.merge(songs: songs, files: [CloudRefreshFile(id: "A", name: "a.mp3", size: 100)])
        XCTAssertEqual(same.added, 0)
        XCTAssertEqual(same.updated, 0)
        XCTAssertEqual(same.songs, songs)
        // 小文件（新上传的 320k m4a 可 <2MB）允许；>150MB 或非音频忽略。
        let plan = CloudFolderRefreshLogic.merge(songs: songs, files: [
            CloudRefreshFile(id: "S", name: "小.m4a", size: 900_000),
            CloudRefreshFile(id: "H", name: "大.flac", size: 160 * 1024 * 1024),
            CloudRefreshFile(id: "T", name: "readme.txt", size: 100)
        ])
        XCTAssertEqual(plan.added, 1)
        XCTAssertEqual(plan.songs.last?.id, "S")
    }
}
