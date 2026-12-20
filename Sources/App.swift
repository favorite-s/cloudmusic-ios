import SwiftUI

@main
struct CloudMusicApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(AppModel.shared)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            switch model.authState {
            case .checking:
                LaunchView()
            case .loggedOut:
                if model.isLocalOnlyMode {
                    LocalOnlyRoot()
                } else {
                    WelcomeView()
                }
            case .loggedIn:
                LoggedInRoot()
            }

            if let toast = model.toast {
                ToastView(toast: toast) { model.clearToast() }
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(100)
            }

            if model.isShowingSupport {
                SupportOverlay()
                    .transition(.opacity)
                    .zIndex(150)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: model.toast?.id)
        .animation(.easeInOut(duration: 0.2), value: model.isShowingSupport)
        .preferredColorScheme(model.themeColorScheme)
        .task { await model.bootstrap() }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                model.onAppBecameActive()
            } else if phase == .background || phase == .inactive {
                model.onAppEnteredBackground()
                model.savePlaybackOnBackground()
            }
        }
        .fullScreenCover(isPresented: $model.isShowingLogin) {
            LoginView()
        }
        .sheet(isPresented: $model.isShowingLyricSearch) {
            if let song = model.lyricSearchSong {
                LyricSearchView(song: song)
            } else {
                Text("没有正在播放的歌曲")
                    .foregroundStyle(C.sub)
                    .presentationDetents([.medium])
            }
        }
        .sheet(item: $model.exportedFile) { file in
            ExportedLogView(url: file.url)
        }
    }
}

struct LaunchView: View {
    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 18) {
                Image("Logo")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 104, height: 104)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .shadow(color: C.accent.opacity(0.35), radius: 24, y: 10)
                Text("云盘音乐")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(C.text)
                HStack(spacing: 8) {
                    ProgressView().tint(C.accent).scaleEffect(0.8)
                    Text("正在恢复登录状态…")
                        .font(.system(size: 13))
                        .foregroundStyle(C.sub)
                }
                .padding(.top, 4)
            }
        }
    }
}
