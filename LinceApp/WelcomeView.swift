import SwiftUI
import UIKit
import LinceCore

struct WelcomeView: View {
    @ObservedObject var viewModel: LinceAppViewModel
    let onCompleteEnabled: () -> Void
    let onPreviewHome: () -> Void
    @State private var showNotEnabledAlert = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 24) {
                    // Hero Header with subtle radial glow
                    VStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(LinceBrand.primary.opacity(0.18))
                                .frame(width: 148, height: 148)
                                .blur(radius: 24)
                            LinceLogoView(size: 96, cornerRadius: 24)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                                        .stroke(Color.white.opacity(0.35), lineWidth: 1)
                                )
                                .shadow(color: LinceBrand.primary.opacity(0.28), radius: 16, x: 0, y: 8)
                        }
                        .padding(.top, 26)

                        VStack(spacing: 6) {
                            Text("欢迎使用猞猁拼音")
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                            Text("轻盈、离线、懂你习惯的 Rime 中文输入法")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }

                    // Feature Highlights Card
                    VStack(alignment: .leading, spacing: 16) {
                        WelcomeFeatureRow(
                            icon: "character.book.closed.fill",
                            color: LinceBrand.primary,
                            title: "全拼与双拼方案",
                            detail: "内置全拼、自然码与小鹤双拼，支持中英混输与原码/全拼预编辑"
                        )
                        Divider().padding(.leading, 44)
                        WelcomeFeatureRow(
                            icon: "wand.and.stars",
                            color: .blue,
                            title: "整段自动纠错",
                            detail: "智能纠正邻键误触、多打漏打与颠倒（如 mekiyou → 没有）"
                        )
                        Divider().padding(.leading, 44)
                        WelcomeFeatureRow(
                            icon: "lock.shield.fill",
                            color: .purple,
                            title: "100% 本地离线与隐私优先",
                            detail: "内置 LIPiston/rime-lince 完整词库与离线联想，密码框自动禁学"
                        )
                    }
                    .padding(18)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .padding(.horizontal, 20)

                    // Step 1: Offline Dictionary Deployment Status
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Image(systemName: viewModel.isDeployed ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath.circle.fill")
                                .font(.title3)
                                .foregroundStyle(viewModel.isDeployed ? LinceBrand.primary : .orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(viewModel.isDeployed ? "离线词库已准备就绪" : (viewModel.isDeploying ? "正在自动部署离线词库…" : "等待部署离线词库"))
                                    .font(.subheadline.weight(.semibold))
                                if viewModel.isDeployed {
                                    Text("LIPiston/rime-lince 全套词库已编译完成")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                        }
                        if viewModel.isDeploying {
                            ProgressView(value: viewModel.deployProgress)
                                .tint(LinceBrand.primary)
                            Text(viewModel.deployStatusText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if let err = viewModel.lastError {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(16)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.horizontal, 20)
                }
                .padding(.bottom, 20)
            }

            // Bottom Sticky CTA
            VStack(spacing: 10) {
                Button {
                    openKeyboardSettings()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "gearshape.fill")
                        Text("前往系统设置开启键盘")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(LinceBrand.gradient, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .foregroundStyle(.white)
                    .shadow(color: LinceBrand.primary.opacity(0.25), radius: 8, x: 0, y: 4)
                }

                Button {
                    viewModel.refreshStatus()
                    if viewModel.isKeyboardEnabled {
                        onCompleteEnabled()
                    } else {
                        showNotEnabledAlert = true
                    }
                } label: {
                    HStack(spacing: 6) {
                        if viewModel.isKeyboardEnabled {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(LinceBrand.primary)
                        }
                        Text(viewModel.isKeyboardEnabled ? "已开启键盘，进入主界面" : "我已开启，检查并进入")
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .foregroundStyle(.primary)
                    .background(Color(uiColor: .secondarySystemFill), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }

                Text("跳转后点击「键盘」并打开「猞猁拼音」开关即可开始使用")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 2)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 18)
            .background(.ultraThinMaterial)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .alert("尚未检测到已开启「猞猁拼音」键盘", isPresented: $showNotEnabledAlert) {
            Button("前往系统设置") {
                openKeyboardSettings()
            }
            Button("先浏览主界面", role: .cancel) {
                onPreviewHome()
            }
        } message: {
            Text("请在「系统设置 → 猞猁拼音 → 键盘」中打开开关后再回来，或先浏览主界面稍后开启。")
        }
    }

    private func openKeyboardSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

private struct WelcomeFeatureRow: View {
    let icon: String
    let color: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            SettingsIconBadge(systemName: icon, color: color)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
