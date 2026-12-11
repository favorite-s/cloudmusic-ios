import SwiftUI

struct WelcomeView: View {
    @ObservedObject private var session = SessionStore.shared
    @State private var showLogin = false

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "music.note.list")
                .font(.system(size: 56))
                .foregroundStyle(Color.accentColor)
            Text("云音乐")
                .font(.title2.weight(.semibold))
            Text("登录天翼云盘账号，App 会自动扫描网盘里的音乐，建立本地曲库，直接在线播放。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
            if !session.lastError.isEmpty {
                Text(session.lastError)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            Button {
                showLogin = true
            } label: {
                Text("登录天翼云盘")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal, 36)
            Spacer()
            Text("调试地址：\(DebugServer.shared.address)")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text("只读取你自己的网盘文件，不上传任何数据。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.bottom, 20)
        }
        .background(Color(.systemGroupedBackground))
        .sheet(isPresented: $showLogin) {
            LoginScreen { success in
                if success {
                    session.hasSession = true
                }
            }
        }
    }
}
