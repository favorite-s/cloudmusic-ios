import SwiftUI
import UIKit

// MARK: - Exported diagnostics

struct ExportedLogView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let url: URL

    private var fileSize: Int64 { AppPaths.fileSize(url) }

    var body: some View {
        NavigationStack {
            ZStack {
                C.bg.ignoresSafeArea()
                VStack(spacing: 14) {
                    ZStack {
                        Circle().fill(C.accent.opacity(0.14)).frame(width: 68, height: 68)
                        Image(systemName: "doc.text.fill")
                            .font(.system(size: 27, weight: .medium))
                            .foregroundStyle(C.accent)
                    }
                    .padding(.top, 12)

                    Text("诊断日志已导出")
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(C.text)

                    Text("\(url.lastPathComponent) · \(Format.cacheSize(fileSize))")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(C.sub)
                        .multilineTextAlignment(.center)

                    Text("「文件」App → 我的 iPhone → 云盘音乐 → 云盘音乐日志")
                        .font(.system(size: 12))
                        .foregroundStyle(C.dim)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 22)

                    VStack(spacing: 10) {
                        ShareLink(item: url) {
                            HStack(spacing: 7) {
                                Image(systemName: "square.and.arrow.up")
                                Text("分享 / 保存诊断日志").font(.system(size: 15, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(C.accent, in: Capsule(style: .continuous))
                        }
                        .buttonStyle(PressScaleStyle(scale: 0.97))

                        Button {
                            UIPasteboard.general.string = url.path
                            Haptic.success()
                            model.showToast("已复制日志路径")
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "doc.on.doc")
                                Text("复制路径").font(.system(size: 14, weight: .semibold))
                            }
                            .foregroundStyle(C.text)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(C.surface2.opacity(0.9), in: Capsule(style: .continuous))
                            .overlay(Capsule(style: .continuous).stroke(C.border.opacity(0.8), lineWidth: 0.8))
                        }
                        .buttonStyle(PressScaleStyle(scale: 0.97))
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 4)

                    Text("日志只包含关键事件与脱敏账号标识，不含 Cookie、密码和完整下载地址；最多保留 2MB + 2MB 滚动文件。")
                        .font(.system(size: 11))
                        .foregroundStyle(C.dim)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                        .padding(.horizontal, 28)
                        .padding(.top, 2)

                    Spacer(minLength: 0)

                    Button("关闭") { dismiss() }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(C.sub)
                        .padding(.bottom, 10)
                }
            }
            .navigationTitle("导出诊断日志")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
