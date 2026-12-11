import SwiftUI

struct HomeView: View {
    @State private var showLogin = false
    @State private var cookieNames: [String] = []

    private var versionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    private var backgroundModesText: String {
        let modes = Bundle.main.infoDictionary?["UIBackgroundModes"] as? [String] ?? []
        return modes.isEmpty ? "未配置" : modes.joined(separator: " / ")
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("版本", value: versionText)
                    LabeledContent("Bundle ID", value: Bundle.main.bundleIdentifier ?? "?")
                    LabeledContent("后台音频", value: backgroundModesText)
                } header: {
                    Text("构建信息")
                } footer: {
                    Text("后台音频显示 audio，说明 Info.plist 配置在签名后仍然保留。")
                }

                Section {
                    Button {
                        showLogin = true
                    } label: {
                        Text("打开天翼云盘网页登录")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    if cookieNames.isEmpty {
                        Text("尚未读取会话")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("已读取 \(cookieNames.count) 项 Cookie（仅显示名称）")
                        ForEach(cookieNames, id: \.self) { name in
                            Text(name)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("网盘会话")
                } footer: {
                    Text("登录完成后点右上角「读取会话」。只在本机读取 Cookie 名称，不发送任何数据。")
                }

                Section("这一版验证什么") {
                    Text("1. Windows 写的工程能在云端编译出 ipa")
                    Text("2. 轻松签签名后能正常启动")
                    Text("3. 网页登录能在 App 内完成并拿到会话")
                }
                .font(.footnote)
            }
            .navigationTitle("云盘音乐")
            .sheet(isPresented: $showLogin) {
                LoginScreen { names in
                    cookieNames = names
                }
            }
        }
    }
}
