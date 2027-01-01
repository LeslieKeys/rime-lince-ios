import SwiftUI
import LinceCore

struct HomeView: View {
    @ObservedObject var viewModel: LinceAppViewModel
    @State private var showTypingSheet = false

    var body: some View {
        NavigationStack {
            List {
                if !viewModel.isKeyboardEnabled {
                    Section {
                        HStack(spacing: 12) {
                            SettingsIconBadge(systemName: "exclamationmark.triangle.fill", color: .orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("尚未在系统设置中开启键盘")
                                    .font(.subheadline.weight(.semibold))
                                Text("前往开启「猞猁拼音」后才能在其他应用中切换使用")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("去开启") {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(LinceBrand.primary)
                            .controlSize(.small)
                        }
                        .padding(.vertical, 2)
                    }
                }

                // Hero Status & Quick Action Card
                Section {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 14) {
                            LinceLogoView(size: 58, cornerRadius: 15)
                                .shadow(color: LinceBrand.primary.opacity(0.22), radius: 8, x: 0, y: 4)

                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 8) {
                                    Text("猞猁拼音")
                                        .font(.title3.bold())
                                    StatusPill(
                                        text: viewModel.isDeploying ? "部署中" : (viewModel.isDeployed ? "已就绪" : "待部署"),
                                        color: viewModel.isDeployed ? LinceBrand.primary : .orange
                                    )
                                }
                                Text(statusSubtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }

                        if viewModel.isDeploying {
                            VStack(alignment: .leading, spacing: 6) {
                                ProgressView(value: viewModel.deployProgress)
                                    .tint(LinceBrand.primary)
                                Text(viewModel.deployStatusText)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if let err = viewModel.lastError {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }

                        // Quick Action Buttons right on the Hero Card
                        HStack(spacing: 10) {
                            Button {
                                showTypingSheet = true
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "text.cursor")
                                    Text("试试打字")
                                        .fontWeight(.semibold)
                                }
                                .font(.subheadline)
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .background(LinceBrand.primary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)

                            Button {
                                Task { await viewModel.runDeploy(force: true) }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                    Text(viewModel.isDeploying ? "部署中…" : "重新部署")
                                        .fontWeight(.medium)
                                }
                                .font(.subheadline)
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .background(Color(uiColor: .secondarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .foregroundStyle(.primary)
                            }
                            .buttonStyle(.plain)
                            .disabled(viewModel.isDeploying)
                        }
                    }
                    .padding(.vertical, 6)
                }

                // Group 1: Input Experience
                Section("输入体验") {
                    NavigationLink {
                        SchemaSettingsView(viewModel: viewModel)
                    } label: {
                        SettingsMenuRow(
                            icon: "character.book.closed.fill",
                            color: LinceBrand.primary,
                            title: "输入方案与开关",
                            subtitle: "全拼、自然码、小鹤双拼与简繁设置",
                            trailing: LinceSchemaId(rawValue: viewModel.activeSchemaId)?.displayName ?? "全拼"
                        )
                    }

                    NavigationLink {
                        InputCorrectionView(viewModel: viewModel)
                    } label: {
                        SettingsMenuRow(
                            icon: "wand.and.stars",
                            color: .blue,
                            title: "纠错与按键手感",
                            subtitle: "26 键整段纠错与震动反馈",
                            trailing: viewModel.autocorrectionEnabled ? "已开启" : "已关闭"
                        )
                    }

                    NavigationLink {
                        IntelligenceView(viewModel: viewModel)
                    } label: {
                        SettingsMenuRow(
                            icon: "sparkles",
                            color: .purple,
                            title: "离线联想与上下文偏好",
                            subtitle: "上屏接续词与本机同音词定序",
                            trailing: viewModel.predictionEnabled ? "联想已开" : nil
                        )
                    }
                }

                // Group 2: Dictionary & Appearance
                Section("词库与外观") {
                    NavigationLink {
                        CustomDictionaryView(viewModel: viewModel)
                    } label: {
                        SettingsMenuRow(
                            icon: "text.book.closed.fill",
                            color: .indigo,
                            title: "词库管理",
                            subtitle: "默认内置词库与自定义短语导入",
                            trailing: viewModel.customDictEntries.isEmpty ? "默认词库" : "+\(viewModel.customDictEntries.count) 条"
                        )
                    }

                    NavigationLink {
                        ThemeSettingsView(viewModel: viewModel)
                    } label: {
                        SettingsMenuRow(
                            icon: "paintpalette.fill",
                            color: .orange,
                            title: "键盘主题配色",
                            subtitle: "跟随系统圆角液态玻璃或自定义配色",
                            trailing: viewModel.themeId.displayName
                        )
                    }

                    NavigationLink {
                        BackupSettingsView(viewModel: viewModel)
                    } label: {
                        SettingsMenuRow(
                            icon: "arrow.triangle.2.circlepath.circle.fill",
                            color: .teal,
                            title: "备份与恢复",
                            subtitle: "导出设置、自定义短语与用户词库快照",
                            trailing: nil
                        )
                    }
                }

                // Group 3: Help & About
                Section("帮助与关于") {
                    NavigationLink {
                        SetupGuideView()
                    } label: {
                        SettingsMenuRow(
                            icon: "gearshape.2.fill",
                            color: .gray,
                            title: "开启键盘指南",
                            subtitle: "一键跳转系统设置启用猞猁拼音",
                            trailing: nil
                        )
                    }

                    NavigationLink {
                        DiagnosticsView(viewModel: viewModel)
                    } label: {
                        SettingsMenuRow(
                            icon: "waveform.path.ecg",
                            color: .mint,
                            title: "输入诊断与性能测试",
                            subtitle: "检测引擎、App Group 与按键延迟基准",
                            trailing: nil
                        )
                    }

                    NavigationLink {
                        AboutView()
                    } label: {
                        SettingsMenuRow(
                            icon: "info.circle.fill",
                            color: LinceBrand.primary,
                            title: "关于猞猁拼音",
                            subtitle: "版本、作者、开源协议与致谢",
                            trailing: "v\(LinceConstants.appVersion)"
                        )
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("猞猁拼音")
            .sheet(isPresented: $showTypingSheet) {
                NavigationStack {
                    SandboxTypingView()
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("完成") { showTypingSheet = false }
                            }
                        }
                }
            }
        }
    }

    private var statusSubtitle: String {
        if viewModel.isDeploying { return "正在编译词库与方案…" }
        return viewModel.isDeployed
            ? "当前方案：\(LinceSchemaId(rawValue: viewModel.activeSchemaId)?.displayName ?? "全拼") · 离线运行"
            : "尚未部署，点击下方「重新部署」完成初始化"
    }
}

private struct SettingsMenuRow: View {
    let icon: String
    let color: Color
    let title: String
    let subtitle: String
    let trailing: String?

    var body: some View {
        HStack(spacing: 12) {
            SettingsIconBadge(systemName: icon, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

struct SandboxTypingView: View {
    @State private var text: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "lightbulb.fill")
                    .foregroundStyle(.orange)
                Text("试试输入「nihao」，或故意拼错「mekiyou」体验自动纠错")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            TextEditor(text: $text)
                .focused($isFocused)
                .font(.body)
                .padding(10)
                .scrollContentBackground(.hidden)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(LinceBrand.primary.opacity(isFocused ? 0.45 : 0.12), lineWidth: 1.2)
                )

            HStack {
                Text("已输入 \(text.count) 字")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if !text.isEmpty {
                    Button("清空内容", role: .destructive) {
                        text = ""
                    }
                    .font(.caption.weight(.medium))
                }
            }
        }
        .padding(16)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("输入测试")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                isFocused = true
            }
        }
    }
}
