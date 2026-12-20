import SwiftUI
import UIKit

// MARK: - Support / donate overlay

struct SupportOverlay: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Color.black.opacity(0.58)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.2)) { model.closeSupport() }
                }

            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    HStack {
                        ZStack {
                            Circle().fill(C.accent.opacity(0.15)).frame(width: 48, height: 48)
                            Image(systemName: "gift.fill")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(C.accent)
                        }
                        Spacer()
                        CircleIconButton(systemName: "xmark", size: 34, iconSize: 12, tint: C.sub) {
                            Haptic.tap()
                            withAnimation(.easeInOut(duration: 0.2)) { model.closeSupport() }
                        }
                    }
                    .padding(.bottom, 12)

                    Text("打赏作者 · 为爱发电")
                        .font(.system(size: 23, weight: .bold, design: .rounded))
                        .foregroundStyle(C.text)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Text("云盘音乐是个人出于兴趣做的免费工具：不收费、无广告、无会员功能。\n如果它帮到了你，可以自愿扫码打赏；完全不影响任何功能。")
                        .font(.system(size: 13))
                        .foregroundStyle(C.sub)
                        .lineSpacing(3.5)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 8)

                    Image("SupportQR")
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(maxWidth: 242)
                        .padding(9)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(C.border.opacity(0.8), lineWidth: 0.8))
                        .shadow(color: .black.opacity(scheme == .dark ? 0.32 : 0.12), radius: 18, y: 8)
                        .padding(.top, 16)

                    Text("支付宝扫码 · 支持信用卡 / 花呗\n收款方：一家小店")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(C.text.opacity(0.86))
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)
                        .padding(.top, 14)

                    Text("感谢你的支持！请确认收款方名称，谨防受骗。")
                        .font(.system(size: 11))
                        .foregroundStyle(C.dim)
                        .padding(.top, 7)

                    PillButton(title: "关闭", filled: false, fontSize: 14.5, horizontal: 26, vertical: 11) {
                        Haptic.tap()
                        withAnimation(.easeInOut(duration: 0.2)) { model.closeSupport() }
                    }
                    .padding(.top, 16)
                }
                .padding(20)
                .background(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(C.bgElevated)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .stroke(C.border.opacity(0.9), lineWidth: 0.8)
                )
                .shadow(color: .black.opacity(0.4), radius: 30, y: 12)
                .padding(.horizontal, 22)
                .padding(.vertical, 30)
            }
        }
    }
}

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
