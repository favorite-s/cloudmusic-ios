import SwiftUI
import UniformTypeIdentifiers
import UIKit
import Combine

// MARK: - Logged-in root

struct LoggedInRoot: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 0) {
                // 正在播放页覆盖全屏时，底层列表 / 播放条不再留在视图树里：
                // 否则主列表、底栏扫光、迷你碟片会在背后跟着 0.1s 的 progress 一起刷新，造成掉帧。
                if !model.isPlayerPresented {
                    // 2.3.4：页面切换轻量过渡（opacity + 18pt offset，方向随前进/返回）。
                    // 只有页面内容参与过渡；PlayerBar / 抽屉 / 播放器各自独立，不把大列表拉进布局动画。
                    ZStack {
                        pageContent
                            .id(model.page)
                            .transition(model.pageTransition)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(.easeInOut(duration: 0.24), value: model.page)
                    // 2.3.2：对齐 Android（设置是独立页、无底栏）——设置页不挂 PlayerBar：
                    // 去掉 60fps 扫光 / 碟片定时器与设置页每次进度刷新，打开设置更轻。
                    if model.currentSong != nil, model.page != .settings {
                        PlayerBar()
                            .padding(.horizontal, 12)
                            .padding(.top, 2)
                            .padding(.bottom, 2)
                    }
                }
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)

            if model.isDrawerOpen {
                DrawerOverlay()
                    .transition(.move(edge: .leading))
                    .zIndex(3)
            }
            if model.isPlayerPresented {
                NowPlayingView()
                    .transition(.opacity)
                    .zIndex(6)
            }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.88), value: model.isPlayerPresented)
        .sheet(item: $model.onlineSheet) { sheet in
            switch sheet {
            case .search:
                OnlineSearchView()
            case .sources:
                OnlineSourcesView()
            }
        }
    }

    @ViewBuilder private var pageContent: some View {
        if model.page == .settings {
            SettingsView()
        } else {
            LibraryPage()
        }
    }
}

/// 退出登录 / 换号后，不登录也能听本机下载：欢迎页「本地音乐 / 已下载」进入这里。
/// 只有设备级内容：本地音乐（下载歌曲 + 歌词）与已下载（下载管理 / 文件）。
struct LocalOnlyRoot: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 0) {
                if !model.isPlayerPresented {
                    ZStack {
                        LibraryPage()
                            .id(model.page)
                            .transition(model.pageTransition)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(.easeInOut(duration: 0.24), value: model.page)
                    if model.currentSong != nil {
                        PlayerBar()
                            .padding(.horizontal, 12)
                            .padding(.top, 2)
                            .padding(.bottom, 2)
                    }
                }
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)

            if model.isPlayerPresented {
                NowPlayingView()
                    .transition(.opacity)
                    .zIndex(6)
            }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.88), value: model.isPlayerPresented)
    }
}

// MARK: - Library page

struct LibraryPage: View {
    @EnvironmentObject private var model: AppModel
    @Namespace private var tabNS
    @State private var pendingDelete: Song?
    @State private var showSort = false
    @State private var showImporter = false
    /// 2.3.9：搜索输入框聚焦期间**卸载重列表**（TabView/双页/1140 行）只留轻量提示，
    /// 从根上避免键盘/输入法每次文字变化牵动整个列表布局；提交或失焦后恢复（此时显示过滤结果）。
    @State private var searchEditing = false
    /// 2.3.10：由父级发信号让输入框失焦（收起键盘按钮 / 左缘右滑 / 点提示空白），不依赖系统键盘焦点是否还在。
    @State private var searchDismissSignal = 0

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.isLocalOnlyMode {
                guestTabs
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            if model.page != .settings {
                // 2.3.9：输入框只在提交/清空/失焦时改 model；编辑期间卸载重列表，打字零整页开销。
                LibrarySearchBar(initialText: model.searchText,
                                 externalText: model.searchText,
                                 dismissSignal: searchDismissSignal,
                                 onApply: { model.applySearchText($0) },
                                 onFocusChange: { editing in
                                     model.setSearchEditing(editing)
                                     searchEditing = editing
                                 })
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
            }
            if model.page == .library {
                tabs
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            if searchEditing {
                searchEditingHint
            } else if model.page == .library, !model.isLocalOnlyMode {
                // 2.3.2：对齐 Android ViewPager2 —— 两个 tab 预建双页、原生横向翻页；
                // 不再用自定义 DragGesture + rebuildDisplay + spring 动画切换（那样每次滑完都会卡一下）。
                libraryPager
            } else {
                statusRow()
                songList()
            }
        }
        .confirmationDialog(
            "从曲库删除？",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { song in
            Button("从曲库删除", role: .destructive) {
                withAnimation(.easeInOut(duration: 0.2)) { model.deleteFromLibrary(song) }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: { song in
            Text("《\(model.displayTitle(song))》会从曲库隐藏并删除本机缓存；可在「已删除」里恢复。")
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: importTypes,
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                if !urls.isEmpty { model.importLocalMusic(from: urls) }
            case .failure(let error):
                model.showToast("导入失败：\(error.localizedDescription)", isError: true)
            }
        }
        // 其余子页（最近播放 / 本地音乐 / 已下载 / 已删除）与设置一致：屏幕左缘右滑返回。
        .simultaneousGesture(libraryEdgeBack)
        .onChange(of: model.page) { _ in
            if searchEditing { searchEditing = false }
        }
    }

    /// 搜索编辑期间的轻量占位（不渲染任何歌曲行/分页容器）。
    /// 2.3.10：加明确的「收起键盘」按钮 + 点空白区域 + 左缘右滑，任何方式都能退出编辑回到列表
    /// （2.3.9 若系统把键盘收起但 TextField 仍 focused，会卡在占位页没有任何退出入口）。
    private var searchEditingHint: some View {
        ZStack {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { dismissSearchEditing() }
            VStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(C.dim)
                Text("输入歌名或歌手后点「搜索」")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(C.sub)
                Text("打字时列表暂停刷新，确认搜索后显示结果")
                    .font(.system(size: 11.5))
                    .foregroundStyle(C.dim)
                    .multilineTextAlignment(.center)
                Button {
                    Haptic.tap()
                    dismissSearchEditing()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "keyboard.chevron.compact.down")
                            .font(.system(size: 13, weight: .semibold))
                        Text("收起键盘")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(C.accent)
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(C.surface2.opacity(0.92), in: Capsule(style: .continuous))
                    .overlay(Capsule(style: .continuous).stroke(C.border.opacity(0.85), lineWidth: 0.8))
                }
                .buttonStyle(PressScaleStyle(scale: 0.95))
                .accessibilityLabel("收起键盘并显示列表")
                Text("也可以从屏幕左缘向右滑收起")
                    .font(.system(size: 10.5))
                    .foregroundStyle(C.dim.opacity(0.85))
            }
            .padding(.top, 64)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func dismissSearchEditing() {
        searchDismissSignal &+= 1
    }

    /// Android ViewPager2 等价：预建「云盘音乐 / 我喜欢的」两页，系统原生横向翻页（跟手），
    /// 滑完只更新轻量 tab 状态 & visible 引用，不 buildPlan、不重建 1000+ 行列表。
    private var libraryPager: some View {
        TabView(selection: Binding(
            get: { model.libraryTab },
            set: { newTab in
                guard newTab != model.libraryTab else { return }
                Haptic.tap()
                model.setLibraryTab(newTab)
            }
        )) {
            libraryTabPage(.local, songs: model.libraryLocalSongs,
                           subtitle: model.libraryLocalSubtitle, total: model.libraryLocalTotal)
                .tag(LibraryTab.local)
            libraryTabPage(.favorites, songs: model.libraryFavoriteSongs,
                           subtitle: model.libraryFavoriteSubtitle, total: model.libraryFavoriteTotal)
                .tag(LibraryTab.favorites)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // 被动监听拖动（不改任何 @State）：滑动 / 滚动 / 翻页期间暂停 progress 发布，
        // 避免原生分页动画与 1s 的整页重算撞在一起；松手 0.65s 后自动恢复发布。
        .simultaneousGesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .global)
                .onChanged { _ in model.noteUserDragging() }
                .onEnded { _ in model.noteUserDragEnded() }
        )
    }

    private func libraryTabPage(_ tab: LibraryTab, songs: [Song], subtitle: String, total: Int) -> some View {
        VStack(spacing: 0) {
            statusRow(tab: tab, subtitle: subtitle)
            songList(tab: tab, songs: songs, total: total, isActive: model.libraryTab == tab)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var libraryEdgeBack: some Gesture {
        DragGesture(minimumDistance: 18, coordinateSpace: .global)
            .onEnded { value in
                // 2.3.10：搜索编辑中，屏幕左缘右滑 = 收起键盘并退出编辑（回到列表/应用当前搜索词）。
                if searchEditing {
                    guard value.startLocation.x <= 36, value.translation.width > 48,
                          abs(value.translation.width) > abs(value.translation.height) * 1.4 else { return }
                    Haptic.tap()
                    dismissSearchEditing()
                    return
                }
                guard model.page != .library else { return }
                guard value.startLocation.x <= 36, value.translation.width > 64,
                      abs(value.translation.width) > abs(value.translation.height) * 1.4 else { return }
                Haptic.tap()
                withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) {
                    if model.isLocalOnlyMode {
                        model.exitLocalOnlyMode()
                    } else {
                        model.selectPage(.library, tab: model.libraryTab)
                    }
                }
            }
    }

    // MARK: Header

    private var pageTitle: String {
        switch model.page {
        case .library: return "云盘音乐"
        case .recent: return "最近播放"
        case .localMusic: return "本地音乐"
        case .downloaded: return "已下载"
        case .deleted: return "已删除"
        case .settings: return "设置"
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            if model.page == .library {
                CircleIconButton(systemName: "line.3.horizontal", size: 42, iconSize: 17) {
                    Haptic.tap()
                    model.openDrawer()
                }
            } else {
                CircleIconButton(systemName: "chevron.left", size: 42, iconSize: 16) {
                    Haptic.tap()
                    if model.isLocalOnlyMode {
                        model.exitLocalOnlyMode()
                    } else {
                        model.selectPage(.library, tab: model.libraryTab)
                    }
                }
            }
            Text(pageTitle)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(C.text)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 4)
            if model.page == .library {
                CircleIconButton(systemName: "globe", size: 40, iconSize: 15) {
                    Haptic.tap()
                    model.onlineSheet = .search
                }
                .accessibilityLabel("在线搜索（LX）")
                CircleIconButton(systemName: "arrow.up.arrow.down", size: 40, iconSize: 15) {
                    Haptic.tap()
                    showSort = true
                }
                scanButton
            } else if model.page == .localMusic {
                CircleIconButton(systemName: "arrow.up.arrow.down", size: 40, iconSize: 15) {
                    Haptic.tap()
                    showSort = true
                }
                importButton
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 2)
        .confirmationDialog("排序方式", isPresented: $showSort, titleVisibility: .visible) {
            Button(model.page == .localMusic ? "默认（下载顺序）" : "默认（扫描顺序）") { model.setSortMode(0) }
            Button("按歌名") { model.setSortMode(1) }
            Button("按歌手") { model.setSortMode(2) }
            Button("按文件大小") { model.setSortMode(3) }
            Button("取消", role: .cancel) {}
        }
    }

    private var importButton: some View {
        Button {
            Haptic.tap()
            showImporter = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 12, weight: .semibold))
                Text("导入")
                    .font(.system(size: 13.5, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(
                LinearGradient(colors: [C.accent, C.accentDeep], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: Capsule(style: .continuous)
            )
        }
        .buttonStyle(PressScaleStyle(scale: 0.95))
        .accessibilityLabel("导入本机音频")
    }

    private var importTypes: [UTType] {
        var types: [UTType] = [.audio]
        for ext in AudioSupport.extensions {
            if let t = UTType(filenameExtension: ext), !types.contains(t) { types.append(t) }
        }
        return types
    }

    private var scanButton: some View {
        Button {
            Haptic.tap()
            Task { await model.scan() }
        } label: {
            HStack(spacing: 5) {
                if model.isScanning {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(.white)
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 12, weight: .semibold))
                }
                Text(model.isScanning ? "扫描中" : "扫描")
                    .font(.system(size: 13.5, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(
                LinearGradient(colors: [C.accent, C.accentDeep], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: Capsule(style: .continuous)
            )
            .opacity(model.isScanning ? 0.75 : 1)
        }
        .buttonStyle(PressScaleStyle(scale: 0.95))
        .disabled(model.isScanning)
    }

    // MARK: Search + tabs

    private var tabs: some View {
        HStack(spacing: 0) {
            tabButton("云盘音乐", tab: .local, count: model.plan.local.count)
            tabButton("我喜欢的", tab: .favorites, count: model.plan.favorites.count)
        }
        .padding(4)
        .background(C.surface.opacity(0.92), in: Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous).stroke(C.border.opacity(0.8), lineWidth: 0.8))
    }

    /// 退出登录后的本地模式：只有 本地音乐 / 已下载（都来自设备级下载）。
    private var guestTabs: some View {
        HStack(spacing: 8) {
            guestTab("本地音乐", selected: model.page == .localMusic) { model.selectPage(.localMusic) }
            guestTab("已下载", selected: model.page == .downloaded) { model.selectPage(.downloaded) }
            Spacer(minLength: 4)
            Button {
                Haptic.tap()
                model.exitLocalOnlyMode()
            } label: {
                Text("登录 / 换号")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(C.accent)
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(C.accent.opacity(0.12), in: Capsule(style: .continuous))
            }
            .buttonStyle(PressScaleStyle(scale: 0.95))
        }
    }

    private func guestTab(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            guard !selected else { return }
            Haptic.tap()
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { action() }
        } label: {
            Text(label)
                .font(.system(size: 13.5, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? C.text : C.sub)
                .padding(.horizontal, 14)
                .frame(height: 34)
                .background(selected ? C.surface2 : C.surface.opacity(0.7), in: Capsule(style: .continuous))
                .overlay(Capsule(style: .continuous).stroke(C.border.opacity(selected ? 0.9 : 0.6), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }

    private func tabButton(_ label: String, tab: LibraryTab, count: Int) -> some View {
        let selected = model.libraryTab == tab
        return Button {
            guard !selected else { return }
            Haptic.tap()
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                model.setLibraryTab(tab)
            }
        } label: {
            HStack(spacing: 5) {
                Text(label)
                    .font(.system(size: 14, weight: selected ? .semibold : .medium))
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .opacity(0.72)
                }
            }
            .foregroundStyle(selected ? C.text : C.sub)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background {
                if selected {
                    Capsule(style: .continuous)
                        .fill(C.surface2)
                        .matchedGeometryEffect(id: "libraryTabPill", in: tabNS)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Status row

    private func statusRow(tab: LibraryTab? = nil, subtitle: String? = nil) -> some View {
        let activeTab = tab ?? model.libraryTab
        return HStack(spacing: 8) {
            if model.isScanning {
                ProgressView().scaleEffect(0.65).tint(C.accent)
                Text("正在扫描… 已发现 \(model.scanFound) 首 · \(model.scanFolders) 个文件夹")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(C.sub)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            } else {
                Text(model.scanFailed && !model.scanMessage.isEmpty ? model.scanMessage : (subtitle ?? model.visibleSubtitle))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(model.scanFailed ? C.amber : C.sub)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            Spacer(minLength: 0)
            if model.page == .library, activeTab == .local, !model.isScanning {
                // 2.3.8：云盘音乐页也显示“同步中… / 已同步 HH:mm”，点一下即可手动同步（等待可见 + 不用切到收藏页）。
                Button {
                    Haptic.tap()
                    model.requestManualSync()
                } label: {
                    HStack(spacing: 4) {
                        if model.syncInProgress {
                            ProgressView().controlSize(.mini).tint(C.accent)
                        } else {
                            Image(systemName: model.persistedSync.lastError.isEmpty
                                  ? (model.persistedSync.lastSyncAt > 0 ? "checkmark.icloud" : "arrow.triangle.2.circlepath")
                                  : "exclamationmark.icloud")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        Text(localSyncPillLabel)
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .foregroundStyle(model.persistedSync.lastError.isEmpty ? C.accent : C.amber)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(C.surface2.opacity(0.86), in: Capsule(style: .continuous))
                    .overlay(Capsule(style: .continuous).stroke(C.border.opacity(0.55), lineWidth: 0.6))
                }
                .buttonStyle(PressScaleStyle(scale: 0.95))
                .disabled(model.syncInProgress)
                .accessibilityLabel(model.syncInProgress ? "正在同步" : "同步，\(localSyncPillLabel)")
            } else if model.page == .library, activeTab == .favorites, !model.isScanning {
                Button {
                    Haptic.tap()
                    model.requestManualSync()
                } label: {
                    HStack(spacing: 4) {
                        if model.syncInProgress {
                            ProgressView().controlSize(.mini).tint(C.accent)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        Text(model.syncInProgress ? "同步中" : "同步")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(model.persistedSync.lastError.isEmpty ? C.accent : C.amber)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(C.surface2.opacity(0.86), in: Capsule(style: .continuous))
                    .overlay(Capsule(style: .continuous).stroke(C.border.opacity(0.55), lineWidth: 0.6))
                }
                .buttonStyle(PressScaleStyle(scale: 0.95))
                .disabled(model.syncInProgress)
            } else if model.page == .localMusic, !model.isScanning {
                Button {
                    Haptic.tap()
                    model.selectPage(.downloaded)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.down.to.line")
                            .font(.system(size: 10, weight: .semibold))
                        Text("下载管理")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(C.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(C.surface2.opacity(0.86), in: Capsule(style: .continuous))
                    .overlay(Capsule(style: .continuous).stroke(C.border.opacity(0.55), lineWidth: 0.6))
                }
                .buttonStyle(PressScaleStyle(scale: 0.95))
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private var localSyncPillLabel: String {
        if model.syncInProgress { return "同步中…" }
        if !model.persistedSync.lastError.isEmpty { return "同步失败" }
        if model.persistedSync.lastSyncAt > 0 {
            return "已同步 \(Format.clock(model.persistedSync.lastSyncAt))"
        }
        return "同步"
    }

    // MARK: List

    private func songList(tab: LibraryTab? = nil, songs: [Song]? = nil,
                          total: Int? = nil, isActive: Bool = true) -> some View {
        let list = songs ?? model.visibleSongs
        let count = total ?? list.count
        let activeTab = tab ?? model.libraryTab
        return ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 2) {
                    if model.page == .downloaded {
                        activeDownloadsPanel
                    }
                    if list.isEmpty {
                        emptyView(tab: activeTab)
                    } else {
                        ForEach(Array(list.enumerated()), id: \.element.id) { index, song in
                            Group {
                                if model.page == .deleted {
                                    DeletedSongRow(song: song)
                                } else {
                                    SongRow(song: song,
                                            index: model.page == .library ? index + 1 : nil,
                                            page: model.page,
                                            isCurrent: model.isCurrent(song),
                                            onPlay: { play(song, in: list) },
                                            onDelete: { pendingDelete = song })
                                }
                            }
                            .id(song.id)
                        }
                        listFooter(total: count)
                    }
                }
                .padding(.top, 2)
                .padding(.bottom, 10)
            }
            .scrollDismissesKeyboard(.immediately)
            .onChange(of: model.locateTick) { _ in
                if isActive { scrollToLocated(proxy, animated: true, songs: list) }
            }
            .onAppear {
                guard isActive else { return }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 120_000_000)
                    scrollToLocated(proxy, animated: false, songs: list)
                }
            }
        }
    }

    private func scrollToLocated(_ proxy: ScrollViewProxy, animated: Bool, songs: [Song]) {
        guard let id = model.locateTargetId,
              songs.contains(where: { $0.id == id }) else { return }
        if animated {
            withAnimation(.easeInOut(duration: 0.38)) {
                proxy.scrollTo(id, anchor: .center)
            }
        } else {
            proxy.scrollTo(id, anchor: .center)
        }
    }

    private func play(_ song: Song, in songs: [Song]? = nil) {
        Haptic.tap()
        dismissKeyboard()
        withAnimation(.spring(response: 0.42, dampingFraction: 0.88)) {
            model.playSong(song, in: songs ?? model.visibleSongs)
            model.isLyricsPage = false
            model.openPlayer()
        }
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                        to: nil, from: nil, for: nil)
    }

    @ViewBuilder private func listFooter(total: Int) -> some View {
        VStack(spacing: 5) {
            if !model.isScanning {
                Text("已显示全部 \(total) 首")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(C.dim)
            }
            if model.searchText.isEmpty, model.page == .library || model.page == .recent {
                Text("轻点歌曲播放 · 长按可下载 / 收藏 / 删除")
                    .font(.system(size: 11))
                    .foregroundStyle(C.dim.opacity(0.8))
            } else if model.searchText.isEmpty, model.page == .localMusic {
                Text("轻点播放 · 长按换歌词 / 编辑 / 移除本机文件")
                    .font(.system(size: 11))
                    .foregroundStyle(C.dim.opacity(0.8))
            } else if model.searchText.isEmpty, model.page == .downloaded {
                Text("轻点播放 · 长按管理下载 / 删除下载文件")
                    .font(.system(size: 11))
                    .foregroundStyle(C.dim.opacity(0.8))
            }
        }
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    @ViewBuilder private func emptyView(tab: LibraryTab? = nil) -> some View {
        if !model.searchText.isEmpty {
            EmptyStateView(icon: "magnifyingglass", title: "没有找到相关歌曲",
                           message: "「\(model.searchText)」没有匹配结果，换个关键词试试。",
                           actionTitle: "清空搜索", action: { model.searchText = "" })
        } else {
            switch model.page {
            case .library:
                if model.isScanning {
                    // 边扫边出：即使还没有发现任何一首歌，也显示扫描进度；一旦有结果就会直接出现在列表里。
                    VStack(spacing: 14) {
                        ProgressView().tint(C.accent)
                        Text("正在扫描云盘…")
                            .font(.system(size: 16, weight: .semibold)).foregroundStyle(C.text)
                        Text("已发现 \(model.scanFound) 首 · \(model.scanFolders) 个文件夹")
                            .font(.system(size: 12.5)).foregroundStyle(C.sub)
                        Text("发现的歌曲会实时出现在列表里")
                            .font(.system(size: 11.5)).foregroundStyle(C.dim)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 70)
                } else if (tab ?? model.libraryTab) == .local {
                    EmptyStateView(icon: "icloud.and.arrow.down", title: "曲库是空的",
                                   message: "点右上角「扫描」，读取天翼云盘根目录里的音乐文件（mp3 / flac / m4a 等）。",
                                   actionTitle: "开始扫描", action: { Task { await model.scan() } })
                } else {
                    EmptyStateView(icon: "heart", title: "还没有收藏的歌曲",
                                   message: "在歌曲列表里点小心心即可收藏；收藏会跟随天翼云盘账号自动同步到手机和电脑。")
                }
            case .recent:
                EmptyStateView(icon: "clock.arrow.circlepath", title: "还没有播放记录",
                               message: "播放过的歌曲会按最近播放时间出现在这里，最多保留 200 首。")
            case .localMusic:
                EmptyStateView(icon: "arrow.down.circle", title: "还没有本地音乐",
                               message: "在云盘音乐里点「↓」下载歌曲，或点右上角「导入」把本机音频加进来；下载 / 导入的歌曲和本机歌词都会出现在这里。",
                               actionTitle: model.isLocalOnlyMode ? nil : "去云盘音乐",
                               action: model.isLocalOnlyMode ? nil : { model.selectPage(.library, tab: .local) })
            case .downloaded:
                if model.activeDownloadCount == 0 {
                    EmptyStateView(icon: "arrow.down.circle", title: "还没有下载歌曲",
                                   message: "在歌曲列表点「↓」下载，完成后会保存到「文件」App 的「云盘音乐下载」目录，可离线播放。")
                }
            case .deleted:
                EmptyStateView(icon: "trash", title: "没有已删除的歌曲",
                               message: "从曲库删除的歌曲会先放在这里，可以随时恢复；删除记录也会随账号同步。")
            case .settings:
                EmptyView()
            }
        }
    }

    @ViewBuilder private var activeDownloadsPanel: some View {
        let active = model.downloads.filter { $0.state == .downloading || $0.state == .queued || $0.state == .paused || $0.state == .failed }
            .sorted { $0.updatedAt > $1.updatedAt }
        if !active.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("下载管理", systemImage: "arrow.down.circle")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(C.text)
                    Spacer()
                    Text("\(active.count) 个任务")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(C.dim)
                }
                ForEach(active) { rec in
                    ActiveDownloadRow(record: rec)
                }
            }
            .padding(12)
            .background(C.surface.opacity(0.9), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(C.border.opacity(0.75), lineWidth: 0.8))
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
        }
    }
}

// MARK: - Rows

struct SongRow: View {
    @EnvironmentObject private var model: AppModel
    let song: Song
    let index: Int?
    let page: AppPage
    let isCurrent: Bool
    let onPlay: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            // 用 TapGesture 而不是 Button：列表在原生分页 TabView 里横向翻页时 TapGesture 会随拖动失效，
            // 不会像 Button 那样在横向滑动结束时误触播放。
            HStack(spacing: 9) {
                if let index {
                    Text("\(index)")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(C.dim)
                        .frame(width: 24, alignment: .trailing)
                        .monospacedDigit()
                }
                SongCover(song: song, size: 46, corner: 11)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.displayTitle(song))
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(isCurrent ? C.accent : C.text)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        if isCurrent {
                            Image(systemName: "waveform")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(C.accent)
                        }
                        Text("\(model.displayArtist(song)) · \(Format.size(song.size))\(localSourceSuffix)")
                            .font(.system(size: 12))
                            .foregroundStyle(C.sub)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .onTapGesture { onPlay() }

            if page == .localMusic {
                lyricBadge
            } else {
                DownloadButton(song: song)
                HeartButton(song: song)
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isCurrent ? C.accent.opacity(0.10) : Color.clear)
        )
        .padding(.horizontal, 8)
        .contentShape(Rectangle())
        .contextMenu { contextMenu }
    }

    @ViewBuilder private var contextMenu: some View {
        if page == .localMusic {
            Button {
                Haptic.tap()
                model.openLyricSearch(for: song)
            } label: {
                Label(hasDeviceLyric ? "换歌词 / 编辑歌词" : "配歌词", systemImage: "text.quote")
            }
            Button(role: .destructive) {
                if model.isLocalImportedSong(song) {
                    model.deleteLocalSong(song)
                } else {
                    model.removeDownload(for: song, deleteFile: true)
                    model.showToast("已从本机移除")
                }
            } label: {
                Label(model.isLocalImportedSong(song) ? "删除本机导入文件" : "删除下载文件", systemImage: "trash")
            }
        } else {
            Button {
                Haptic.tap()
                model.toggleFavorite(song)
            } label: {
                Label(model.isFavorite(song) ? "取消收藏" : "收藏", systemImage: model.isFavorite(song) ? "heart.slash" : "heart")
            }
            Button {
                model.handleDownloadButton(song)
            } label: {
                Label(downloadTitle, systemImage: "arrow.down.circle")
            }
            if model.isDownloaded(song) {
                Button(role: .destructive) {
                    model.removeDownload(for: song, deleteFile: true)
                    model.showToast("已删除下载缓存")
                } label: {
                    Label("删除下载文件", systemImage: "trash")
                }
            }
            if page == .library || page == .recent || page == .downloaded {
                Divider()
                Button(role: .destructive, action: onDelete) {
                    Label("从曲库删除…", systemImage: "trash")
                }
            }
        }
    }

    private var hasDeviceLyric: Bool {
        model.deviceLyrics.chosen[song.id] != nil || model.deviceLyrics.auto[song.id] != nil
    }

    private var localSourceSuffix: String {
        guard page == .localMusic else { return "" }
        return model.isLocalImportedSong(song) ? " · 本机导入" : " · 已下载"
    }

    /// 本地音乐（下载歌曲 + 歌词）行尾：显示是否有设备歌词，点按可换歌词 / 配歌词。
    private var lyricBadge: some View {
        Button {
            Haptic.tap()
            model.openLyricSearch(for: song)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "text.quote")
                    .font(.system(size: 11, weight: .semibold))
                Text(hasDeviceLyric ? "歌词" : "配歌词")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(hasDeviceLyric ? C.accent : C.sub)
            .padding(.horizontal, 9)
            .frame(height: 32)
            .background(C.surface2.opacity(0.75), in: Capsule(style: .continuous))
        }
        .buttonStyle(PressScaleStyle(scale: 0.94))
        .accessibilityLabel(hasDeviceLyric ? "换歌词或编辑歌词" : "为这首歌配歌词")
    }

    private var downloadTitle: String {
        guard let rec = model.downloadRecord(for: song.id) else { return "下载" }
        switch rec.state {
        case .done: return "已下载"
        case .downloading, .queued: return "暂停下载"
        case .paused: return "继续下载"
        case .failed: return "重试下载"
        }
    }
}

struct DeletedSongRow: View {
    @EnvironmentObject private var model: AppModel
    let song: Song

    var body: some View {
        HStack(spacing: 10) {
            SongCover(song: song, size: 44, corner: 10)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.displayTitle(song))
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(C.text)
                    .lineLimit(1)
                Text("\(model.displayArtist(song)) · \(Format.size(song.size))")
                    .font(.system(size: 12))
                    .foregroundStyle(C.sub)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            PillButton(title: "恢复", icon: "arrow.uturn.backward", filled: false, fontSize: 12.5,
                       horizontal: 10, vertical: 7) {
                Haptic.tap()
                withAnimation(.easeInOut(duration: 0.2)) {
                    model.restoreDeleted(key: song.id)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .contextMenu {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { model.restoreDeleted(key: song.id) }
            } label: {
                Label("恢复到曲库", systemImage: "arrow.uturn.backward")
            }
        }
        .padding(.horizontal, 4)
    }
}

struct ActiveDownloadRow: View {
    @EnvironmentObject private var model: AppModel
    let record: DownloadRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: iconName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(record.state == .failed ? C.danger : C.accent)
                    .frame(width: 18)
                Text(model.displayTitle(Song(id: record.songId, name: record.name, size: record.size)))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(C.text)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(statusText)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(record.state == .failed ? C.danger : C.sub)
                Button {
                    Haptic.tap()
                    model.cancelDownload(songId: record.songId)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(C.dim)
                }
                .buttonStyle(.plain)
            }
            GeometryReader { geo in
                let frac = record.size > 0 ? min(1.0, max(0.0, Double(record.received) / Double(record.size))) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(C.surface3.opacity(0.7))
                    Capsule().fill(record.state == .failed ? C.danger : C.accent)
                        .frame(width: max(0, geo.size.width * frac))
                }
            }
            .frame(height: 4)
            HStack(spacing: 8) {
                Text("\(Format.size(record.received)) / \(Format.size(record.size))")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(C.sub)
                Spacer()
                if record.state == .downloading || record.state == .queued {
                    Button("暂停") { model.pauseDownload(songId: record.songId) }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(C.accent)
                } else {
                    Button(record.state == .failed ? "重试" : "继续") { model.resumeDownload(songId: record.songId) }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(C.accent)
                }
                if let err = record.error, record.state == .failed {
                    Text(err)
                        .font(.system(size: 10.5))
                        .foregroundStyle(C.danger)
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(C.surface2.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var iconName: String {
        switch record.state {
        case .failed: return "exclamationmark.triangle.fill"
        case .paused: return "pause.circle.fill"
        default: return "arrow.down.circle.fill"
        }
    }

    private var statusText: String {
        switch record.state {
        case .downloading, .queued:
            let pct = record.size > 0 ? Int(Double(record.received) / Double(record.size) * 100) : 0
            return "下载中 \(pct)%"
        case .paused: return "已暂停"
        case .failed: return "失败"
        case .done: return "已完成"
        }
    }
}

// MARK: - Player bar

struct PlayerBar: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme

    private var lyricColor: Color {
        LyricPalette.color(index: model.settings.lyricColorIndex, scheme: scheme)
    }

    var body: some View {
        if let song = model.currentSong {
            // 对齐 Android 底部播放条：
            // 旋转圆形封面 + 外圈进度描边 | 歌名 + 扫光歌词（无歌词回落到“歌手 · 大小”）
            // | 圆形玻璃底 上一首 36 / 主题色 播放 48 / 下一首 36。不再有顶部进度线。
            HStack(spacing: 0) {
                Button {
                    Haptic.tap()
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.88)) { model.openPlayer() }
                } label: {
                    MiniDiscCover(song: song, image: model.currentCover,
                                  isPlaying: model.isPlaying,
                                  progress: model.progress, duration: model.duration,
                                  ringColor: lyricColor)
                        .frame(width: 48, height: 48)
                        .contentShape(Circle())
                }
                .buttonStyle(PressScaleStyle(scale: 0.94))
                .padding(.trailing, 10)

                Button {
                    Haptic.tap()
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.88)) { model.openPlayer() }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.displayTitle(song))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(C.text)
                            .lineLimit(1)
                        barLyric(song)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 2)

                barControl("backward.fill", size: 36, icon: 13) { model.previous() }
                    .padding(.leading, 3)
                barControl(model.isPlaying ? "pause.fill" : "play.fill", size: 48, icon: 18, accent: true) {
                    model.togglePlay()
                }
                .padding(.leading, 4)
                .padding(.trailing, 2)
                barControl("forward.fill", size: 36, icon: 13) { model.next() }
                    .padding(.leading, 3)
            }
            .padding(.leading, 10)
            .padding(.trailing, 10)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .background(C.surface.opacity(0.72), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(C.border.opacity(0.9), lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(scheme == .dark ? 0.38 : 0.13), radius: 20, y: 8)
        }
    }

    @ViewBuilder
    private func barLyric(_ song: Song) -> some View {
        let time = model.progress + Double(model.lyricOffsetMs) / 1000.0
        if !model.lyrics.isEmpty {
            // 2.3.5：底栏当前行 + 扫光每帧自己算（不再等 1.0s 的 progress 发布才换行）。
            SmoothKaraokeLine(lines: model.lyrics, time: time, duration: model.duration,
                              isPlaying: model.isPlaying,
                              active: lyricColor, base: C.sub.opacity(0.75),
                              font: .system(size: 12, weight: .medium), lineLimit: 1)
                .minimumScaleFactor(0.78)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            // 无歌词：回落到 歌手 · 大小（Android barSub）。
            Text("\(model.displayArtist(song)) · \(Format.size(song.size))")
                .font(.system(size: 12))
                .foregroundStyle(C.sub)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func barControl(_ systemName: String, size: CGFloat, icon: CGFloat,
                            accent: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            Haptic.tap()
            action()
        } label: {
            ZStack {
                if accent {
                    Circle()
                        .fill(LinearGradient(colors: [C.accent, C.accentDeep],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: size, height: size)
                        .shadow(color: C.accent.opacity(0.32), radius: 7, y: 3)
                    if model.isPreparing {
                        ProgressView().tint(.white).scaleEffect(0.78)
                    } else {
                        Image(systemName: systemName)
                            .font(.system(size: icon, weight: .bold))
                            .foregroundStyle(.white)
                            // 不再手动右移 1.5pt：SF Symbols 自带光学对齐，之前的 Android 式偏移让 play.fill
                            // 在蓝色圆里明显偏右（pause.fill 偏移 0 时是正的）。居中交给 ZStack。
                    }
                } else {
                    Circle()
                        .fill(C.surface2.opacity(0.95))
                        .frame(width: size, height: size)
                        .overlay(Circle().stroke(C.border.opacity(0.7), lineWidth: 0.8))
                    Image(systemName: systemName)
                        .font(.system(size: icon, weight: .semibold))
                        .foregroundStyle(C.text)
                }
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle(scale: 0.9))
    }
}

/// 底部播放条左侧的迷你旋转碟片：圆形封面 + 外圈进度描边（对齐 Android DiscView）。
struct MiniDiscCover: View {
    let song: Song
    let image: UIImage?
    let isPlaying: Bool
    let progress: Double
    let duration: Double
    let ringColor: Color

    @State private var angle: Double = 0
    @State private var lastTick = Date()
    private let timer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            // 用户反馈：底栏封面大一点点（42→48）、外圈进度描边细一点点（2.5→约 1.4）。
            let stroke = max(1.4, side * 0.03)
            let outer = side / 2 - stroke / 2 - 1
            let disc = max(1, outer - stroke / 2 + 1)
            let frac = duration > 0 ? min(max(progress / duration, 0), 1) : 0
            ZStack {
                Circle()
                    .stroke(C.text.opacity(0.16), lineWidth: stroke)
                    .frame(width: outer * 2, height: outer * 2)
                Group {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        LinearGradient(colors: [C.accent.opacity(0.9), C.green.opacity(0.85)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                            .overlay(
                                Image(systemName: "music.note")
                                    .font(.system(size: side * 0.38, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.9))
                            )
                    }
                }
                .frame(width: disc * 2, height: disc * 2)
                .clipShape(Circle())
                .rotationEffect(.degrees(angle))
                if frac > 0.001 {
                    Circle()
                        .trim(from: 0, to: frac)
                        .stroke(ringColor, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: outer * 2, height: outer * 2)
                }
            }
            .frame(width: side, height: side)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
            .onReceive(timer) { now in
                // 暂停时不要每帧写 lastTick（@State 变化会让整颗迷你碟片 60Hz 重绘）；
                // 只在播放时推进角度；恢复播放时 dt 上限 0.1s，不会跳。
                guard isPlaying else { return }
                let dt = min(0.1, max(0, now.timeIntervalSince(lastTick)))
                lastTick = now
                angle = (angle + dt * 24.0).truncatingRemainder(dividingBy: 360)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - Drawer

struct DrawerOverlay: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geo in
            let width = min(332, geo.size.width * 0.86)
            ZStack(alignment: .leading) {
                Color.black.opacity(0.52)
                    .ignoresSafeArea()
                    .onTapGesture {
                        Haptic.tap()
                        model.closeDrawer()
                    }

                VStack(alignment: .leading, spacing: 0) {
                    brandHeader
                    accountCard
                        .padding(.horizontal, 14)
                        .padding(.top, 12)

                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 2) {
                            sectionLabel("音乐库")
                            // 固定顺序（用户确认，三端对齐）：云盘音乐、我喜欢的、最近播放、本地音乐、已下载、已删除。
                            navRow(icon: "music.note.list", title: "云盘音乐", count: model.plan.local.count,
                                   selected: model.page == .library && model.libraryTab == .local) {
                                Haptic.tap(); model.openLibraryTabFromDrawer(.local)
                            }
                            navRow(icon: "heart", title: "我喜欢的", count: model.plan.favorites.count,
                                   selected: model.page == .library && model.libraryTab == .favorites) {
                                Haptic.tap(); model.openLibraryTabFromDrawer(.favorites)
                            }
                            navRow(icon: "clock.arrow.circlepath", title: "最近播放", count: model.recent.count,
                                   selected: model.page == .recent) {
                                Haptic.tap(); model.selectPage(.recent)
                            }
                            navRow(icon: "arrow.down.circle", title: "本地音乐", count: model.localMediaCount,
                                   selected: model.page == .localMusic) {
                                Haptic.tap(); model.selectPage(.localMusic)
                            }
                            navRow(icon: "arrow.down.to.line", title: "已下载", count: model.doneDownloadCount + model.activeDownloadCount,
                                   selected: model.page == .downloaded) {
                                Haptic.tap(); model.selectPage(.downloaded)
                            }
                            navRow(icon: "trash", title: "已删除", count: model.currentDeletedCount,
                                   selected: model.page == .deleted) {
                                Haptic.tap(); model.selectPage(.deleted)
                            }

                            sectionLabel("其他").padding(.top, 12)
                            navRow(icon: "gearshape", title: "设置", count: nil,
                                   selected: model.page == .settings) {
                                Haptic.tap(); model.selectPage(.settings)
                            }
                            sectionLabel("外观").padding(.top, 12)
                            themeRow
                                .padding(.horizontal, 8)
                                .padding(.top, 2)
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 8)
                        .padding(.bottom, 16)
                    }

                    Text("云盘音乐 v\(AppModel.appVersion) (\(AppModel.appBuild)) · iOS 自签版")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(C.dim)
                        .padding(.horizontal, 22)
                        .padding(.bottom, 6)
                }
                .frame(width: width, alignment: .leading)
                .frame(maxHeight: .infinity, alignment: .topLeading)
                .background(C.bgElevated.ignoresSafeArea())
                .overlay(alignment: .trailing) {
                    Rectangle().fill(C.border.opacity(0.7)).frame(width: 0.8).ignoresSafeArea()
                }
                .shadow(color: .black.opacity(0.36), radius: 24, x: 8)
            }
        }
        .ignoresSafeArea(.keyboard)
    }

    private var brandHeader: some View {
        HStack(spacing: 12) {
            Image("Logo")
                .resizable()
                .scaledToFill()
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: C.accent.opacity(0.28), radius: 8, y: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text("云盘音乐")
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundStyle(C.text)
                Text("天翼云盘 · 私人音乐库")
                    .font(.system(size: 11.5))
                    .foregroundStyle(C.sub)
            }
            Spacer()
            CircleIconButton(systemName: "xmark", size: 32, iconSize: 12, tint: C.sub) {
                Haptic.tap()
                model.closeDrawer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }

    private var accountCard: some View {
        Button {
            Haptic.tap()
            model.selectPage(.settings)
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(C.accent.opacity(0.16)).frame(width: 38, height: 38)
                    Image(systemName: "cloud.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(C.accent)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.accountLabel.isEmpty ? "天翼云盘账号" : model.accountLabel)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(C.text)
                        .lineLimit(1)
                    Text(model.syncStatusShort == "自动同步未生效" ? "已登录 · 同步未生效，点此查看" : "已登录 · 点此查看账号与同步")
                        .font(.system(size: 11))
                        .foregroundStyle(C.sub)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Circle()
                    .fill(C.ok)
                    .frame(width: 7, height: 7)
                    .shadow(color: C.ok.opacity(0.6), radius: 3)
            }
            .padding(11)
            .background(C.surface.opacity(0.9), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(C.border.opacity(0.7), lineWidth: 0.8))
        }
        .buttonStyle(PressScaleStyle(scale: 0.98))
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(C.dim)
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 4)
    }

    private func navRow(icon: String, title: String, count: Int?, selected: Bool,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 15.5, weight: .medium))
                    .frame(width: 22)
                    .foregroundStyle(selected ? C.accent : C.sub)
                Text(title)
                    .font(.system(size: 15, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? C.text : C.text.opacity(0.9))
                Spacer(minLength: 0)
                if let count {
                    Text("\(count)")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(C.dim)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 43)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selected ? C.accent.opacity(0.14) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var themeRow: some View {
        HStack(spacing: 6) {
            themeChip("深色", icon: "moon.fill", mode: .dark)
            themeChip("浅色", icon: "sun.max.fill", mode: .light)
            themeChip("跟随系统", icon: "circle.lefthalf.filled", mode: .system)
        }
    }

    private func themeChip(_ title: String, icon: String, mode: ThemeMode) -> some View {
        let selected = model.settings.theme == mode
        return Button {
            Haptic.tap()
            model.settings.theme = mode
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 10.5, weight: .semibold))
                Text(title).font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(selected ? C.text : C.sub)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(selected ? C.surface2 : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(selected ? C.border.opacity(0.9) : Color.clear, lineWidth: 0.7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Library search bar (2.3.9: typing never touches model / list)

/// 2.3.9：搜索输入采用“提交式”。
/// - 打字 / 中文输入法拼音与候选选择期间：**只改本视图的 `draft`**，绝不改 `model.searchText`，
///   不触发过滤、不重建 LibraryPage/TabView、也不发 progress（编辑中 handleTick 跳过）。
///   （2.3.6 的 160ms 防抖仍会在中文候选停顿/慢速按键时触发整页过滤，导致键盘几乎打不了字。）
/// - 真正应用：键盘“搜索”（onSubmit）、新增的“搜索”胶囊按钮、清空 X、失焦（onFocusChange=false）；
///   只在这些时点 `onApply(draft)` → model.applySearchText → applySearchFilter（预建 base + 搜索索引，只做 contains）。
/// - 外部清空（切页 / 空状态按钮）通过 externalText 同步回 draft；失焦 / 消失时通知 model 恢复 progress。
struct LibrarySearchBar: View {
    let initialText: String
    let externalText: String
    let dismissSignal: Int
    let onApply: (String) -> Void
    let onFocusChange: (Bool) -> Void
    @State private var draft: String
    @FocusState private var focused: Bool

    init(initialText: String, externalText: String, dismissSignal: Int,
         onApply: @escaping (String) -> Void, onFocusChange: @escaping (Bool) -> Void) {
        self.initialText = initialText
        self.externalText = externalText
        self.dismissSignal = dismissSignal
        self.onApply = onApply
        self.onFocusChange = onFocusChange
        _draft = State(initialValue: initialText)
    }

    private var hasPendingChange: Bool { draft != externalText }

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(C.sub)
            TextField("搜索歌曲、歌手", text: $draft)
                .font(.system(size: 15))
                .foregroundStyle(C.text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($focused)
                .onSubmit {
                    applyNow()
                    focused = false
                }
            if !draft.isEmpty, hasPendingChange {
                Button {
                    Haptic.tap()
                    applyNow()
                    focused = false
                } label: {
                    Text("搜索")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(C.accent, in: Capsule(style: .continuous))
                }
                .buttonStyle(PressScaleStyle(scale: 0.95))
                .accessibilityLabel("搜索")
            }
            if !draft.isEmpty {
                Button {
                    Haptic.tap()
                    draft = ""
                    onApply("")
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(C.sub.opacity(0.8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(C.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(C.border.opacity(0.8), lineWidth: 0.8)
        )
        .onChange(of: draft) { newValue in
            // 删除到空时立刻恢复全列表（输入过程中唯一会碰 model 的情况，且只发生一次）。
            if newValue.isEmpty, externalText != "" { onApply("") }
        }
        .onChange(of: externalText) { newValue in
            if newValue != draft { draft = newValue }
        }
        .onChange(of: focused) { newValue in
            onFocusChange(newValue)
            if !newValue { applyIfNeeded() }
        }
        // 2.3.10：父级的“收起键盘”按钮 / 左缘右滑 / 点空白 → 强制失焦并应用当前草稿。
        .onChange(of: dismissSignal) { _ in
            focused = false
            onFocusChange(false)
            applyIfNeeded()
        }
        // 系统把键盘收起（下滑/隐藏键）时 TextField 可能仍保持 focused：监听键盘隐藏，直接退出编辑并显示结果，
        // 避免 2.3.9 那样卡在“提示页 + 无键盘 + 列表隐藏”的状态。
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            guard focused else { return }
            focused = false
            onFocusChange(false)
            applyIfNeeded()
        }
        .onDisappear {
            onFocusChange(false)
        }
    }

    private func applyIfNeeded() {
        if draft != externalText { onApply(draft) }
    }

    private func applyNow() {
        if draft != externalText { onApply(draft) }
    }
}
