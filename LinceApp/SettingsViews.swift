import SwiftUI
import UniformTypeIdentifiers
import LinceCore

// MARK: - 方案与开关

struct SchemaSettingsView: View {
    @ObservedObject var viewModel: LinceAppViewModel

    var body: some View {
        List {
            Section {
                ForEach(LinceSchemaId.allCases) { schema in
                    let isSelected = (viewModel.activeSchemaId == schema.rawValue)
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            viewModel.selectSchema(schema)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 8) {
                                    Text(schema.displayName)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text(exampleCode(for: schema))
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(isSelected ? LinceBrand.primary : .secondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background((isSelected ? LinceBrand.primary : Color.secondary).opacity(0.12), in: Capsule())
                                }
                                Text(schema.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(isSelected ? LinceBrand.primary : Color.secondary.opacity(0.4))
                        }
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("选择输入方案（26 键）")
            }

            Section {
                Toggle(isOn: Binding(
                    get: { viewModel.doublePinyinPreedit },
                    set: { viewModel.setDoublePinyinPreedit($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("双拼显示拼音编码")
                        Text("开启后将双拼原码实时解码为全拼显示")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(LinceBrand.primary)

                Toggle(isOn: Binding(
                    get: { viewModel.doublePinyinKeyHints },
                    set: { viewModel.setDoublePinyinKeyHints($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("双拼键面声韵母提示")
                        Text("在 26 键字母上方显示对应双拼韵母")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(LinceBrand.primary)

                Toggle("繁体中文输出", isOn: Binding(
                    get: { viewModel.traditionalChinese },
                    set: { viewModel.setTraditional($0) }
                ))
                .tint(LinceBrand.primary)

                Toggle("Emoji 候选联想", isOn: Binding(
                    get: { viewModel.emojiEnabled },
                    set: { viewModel.setEmoji($0) }
                ))
                .tint(LinceBrand.primary)
            } header: {
                Text("方案开关")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("输入方案与开关")
    }

    private func exampleCode(for schema: LinceSchemaId) -> String {
        switch schema {
        case .fullPinyin: return "ni hao"
        case .naturalDoublePinyin: return "ni hc"
        case .flypyDoublePinyin: return "ni hc"
        }
    }
}

// MARK: - 纠错与按键手感

struct InputCorrectionView: View {
    @ObservedObject var viewModel: LinceAppViewModel

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("26 键整段纠错强度")
                        .font(.subheadline)
                    Picker("纠错强度", selection: Binding(
                        get: { viewModel.autocorrectionStrength },
                        set: { viewModel.setAutocorrectionStrength($0) }
                    )) {
                        ForEach(AutocorrectionStrength.allCases) { level in
                            Text(level.displayName).tag(level)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.vertical, 2)
            } header: {
                Text("智能纠错")
            } footer: {
                Text("支持邻键误触、漏打、多打与相邻颠倒（如 mekiyou → 没有）。保守模式减少误纠，积极模式增强长坏串纠错。")
            }

            Section {
                Toggle(isOn: Binding(
                    get: { viewModel.swipeTypingEnabled },
                    set: { viewModel.setSwipeTyping($0) }
                )) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("滑行输入 (Swipe)")
                        Text("在 26 键上单指连续滑过字母即可拼出中文词句")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(LinceBrand.primary)

                Toggle(isOn: Binding(
                    get: { viewModel.hapticFeedbackEnabled },
                    set: { viewModel.setHaptic($0) }
                )) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("按键轻触震动反馈")
                        Text("需在系统设置中开启「允许完全访问」")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(LinceBrand.primary)
            } header: {
                Text("按键手感与滑行")
            }

            Section {
                Toggle(isOn: Binding(
                    get: { viewModel.numberRowEnabled },
                    set: { viewModel.setNumberRow($0) }
                )) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("顶部独立数字行")
                        Text("在字母键上方常驻 1–0 数字行，适合数字与中文混输")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(LinceBrand.primary)

                VStack(alignment: .leading, spacing: 8) {
                    Text("键盘高度")
                        .font(.subheadline)
                    Picker("键盘高度", selection: Binding(
                        get: { viewModel.keyboardHeightPreset },
                        set: { viewModel.setKeyboardHeight($0) }
                    )) {
                        ForEach(KeyboardHeightPreset.allCases) { preset in
                            Text(preset.displayName).tag(preset)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.vertical, 2)

                VStack(alignment: .leading, spacing: 8) {
                    Text("单手模式")
                        .font(.subheadline)
                    Picker("单手模式", selection: Binding(
                        get: { viewModel.oneHandMode },
                        set: { viewModel.setOneHandMode($0) }
                    )) {
                        ForEach(OneHandMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.vertical, 2)
            } header: {
                Text("键盘布局与尺寸")
            } footer: {
                Text("开启单手模式后，可在键盘侧边栏一键切换左右手或恢复全宽。")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("纠错与按键手感")
    }
}

// MARK: - 离线联想与上下文偏好

struct IntelligenceView: View {
    @ObservedObject var viewModel: LinceAppViewModel
    @State private var showClearConfirm = false

    var body: some View {
        List {
            Section {
                Toggle(isOn: Binding(
                    get: { viewModel.predictionEnabled },
                    set: { viewModel.setPrediction($0) }
                )) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("离线中文联想")
                        Text("中文上屏后自动推荐常用接续词")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(LinceBrand.primary)
            } header: {
                Text("词句联想")
            } footer: {
                Text("完全离线运行；按退格键可收起联想并直接删除上一个字。")
            }

            Section {
                HStack {
                    Text("已记录上下文习惯")
                    Spacer()
                    StatusPill(text: "\(viewModel.personalContextCount) 条", color: .purple)
                }
                Button(role: .destructive) {
                    showClearConfirm = true
                } label: {
                    HStack {
                        Image(systemName: "trash")
                        Text("清空个人上下文偏好")
                    }
                }
                .disabled(viewModel.personalContextCount == 0)
            } header: {
                Text("个人上下文候选定序")
            } footer: {
                Text("仅在普通非隐私全拼会话中，对同音等长候选按近期习惯做保守排序（上限 2000 条、30 天半衰期）。数据仅留存本机，不进入备份。")
            }

            Section {
                if viewModel.dislikedWords.isEmpty {
                    Text("暂无已屏蔽候选词（在键盘候选栏长按任意候选可选择「不再推荐此词」）")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.dislikedWords, id: \.self) { word in
                        HStack {
                            Text(word)
                            Spacer()
                            Button("恢复") {
                                viewModel.removeDislikedWord(word)
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(LinceBrand.primary)
                        }
                    }
                    Button(role: .destructive) {
                        viewModel.clearDislikedWords()
                    } label: {
                        Label("清空全部屏蔽词（\(viewModel.dislikedWords.count) 条）", systemImage: "trash")
                    }
                }
            } header: {
                Text("已屏蔽不推荐候选")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("离线联想与偏好")
        .confirmationDialog("确定清空所有个人上下文偏好记录？", isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button("清空", role: .destructive) {
                viewModel.clearPersonalContext()
            }
            Button("取消", role: .cancel) {}
        }
    }
}

// MARK: - 键盘主题配色（带实时迷你键盘预览）

struct ThemeSettingsView: View {
    @ObservedObject var viewModel: LinceAppViewModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        List {
            Section("实时效果预览") {
                MiniKeyboardPreview(theme: viewModel.themeId, colorScheme: colorScheme)
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
            }

            Section("选择主题") {
                ForEach(LinceThemeId.allCases) { theme in
                    let isSelected = (viewModel.themeId == theme)
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            viewModel.selectTheme(theme)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(previewColor(for: theme))
                                .frame(width: 36, height: 26)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .stroke(isSelected ? LinceBrand.primary : Color.secondary.opacity(0.25), lineWidth: isSelected ? 2 : 1)
                                )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(theme.displayName)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                Text(themeDescription(for: theme))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(LinceBrand.primary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("键盘主题配色")
    }

    private func previewColor(for theme: LinceThemeId) -> Color {
        switch theme {
        case .systemMaterial: return Color(uiColor: .systemGray5)
        case .linceForest: return Color(red: 0.14, green: 0.56, blue: 0.42)
        case .warmApricot: return Color(red: 0.90, green: 0.53, blue: 0.25)
        case .midnightInk: return Color(red: 0.11, green: 0.12, blue: 0.15)
        }
    }

    private func themeDescription(for theme: LinceThemeId) -> String {
        switch theme {
        case .systemMaterial: return "透明原生圆角液态玻璃，自动适配深浅模式"
        case .linceForest: return "猞猁专属清雅森林绿"
        case .warmApricot: return "柔和护眼暖杏橙"
        case .midnightInk: return "深邃高对比墨黑"
        }
    }
}

private struct MiniKeyboardPreview: View {
    let theme: LinceThemeId
    let colorScheme: ColorScheme

    private var colors: (bg: Color, key: Color, accent: Color, text: Color) {
        let dark = (colorScheme == .dark)
        switch theme {
        case .systemMaterial:
            return dark
                ? (Color(red: 0.16, green: 0.16, blue: 0.18), Color.white.opacity(0.22), LinceBrand.primary, .white)
                : (Color(red: 0.89, green: 0.90, blue: 0.92), .white, LinceBrand.primary, .black)
        case .linceForest:
            return dark
                ? (Color(red: 0.08, green: 0.13, blue: 0.11), Color(red: 0.16, green: 0.24, blue: 0.20), Color(red: 0.24, green: 0.68, blue: 0.50), .white)
                : (Color(red: 0.88, green: 0.93, blue: 0.90), .white, Color(red: 0.13, green: 0.53, blue: 0.38), Color(red: 0.08, green: 0.18, blue: 0.14))
        case .warmApricot:
            return dark
                ? (Color(red: 0.15, green: 0.11, blue: 0.09), Color(red: 0.25, green: 0.19, blue: 0.15), Color(red: 0.92, green: 0.54, blue: 0.24), .white)
                : (Color(red: 0.95, green: 0.89, blue: 0.84), .white, Color(red: 0.88, green: 0.48, blue: 0.18), Color(red: 0.22, green: 0.13, blue: 0.08))
        case .midnightInk:
            return (Color(red: 0.07, green: 0.08, blue: 0.10), Color(red: 0.16, green: 0.17, blue: 0.21), Color(red: 0.32, green: 0.56, blue: 0.96), .white)
        }
    }

    var body: some View {
        let c = colors
        VStack(spacing: 6) {
            HStack {
                Text("ni hao")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(c.text.opacity(0.75))
                Spacer()
                Text("你好")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(c.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(c.accent.opacity(0.16), in: Capsule())
                Text("拟好")
                    .font(.caption)
                    .foregroundStyle(c.text.opacity(0.8))
            }
            .padding(.horizontal, 8)

            HStack(spacing: 4) {
                ForEach(["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"], id: \.self) { k in
                    Text(k)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(c.text)
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .background(c.key, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }

            HStack(spacing: 4) {
                Text("123")
                    .font(.caption2)
                    .foregroundStyle(c.text)
                    .frame(width: 38, height: 26)
                    .background(c.key.opacity(0.7), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text("全拼")
                    .font(.caption2)
                    .foregroundStyle(c.text)
                    .frame(maxWidth: .infinity, minHeight: 26)
                    .background(c.key, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text("确认")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 26)
                    .background(c.accent, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .padding(10)
        .background(c.bg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - 备份与恢复

struct BackupSettingsView: View {
    @ObservedObject var viewModel: LinceAppViewModel
    @State private var backupMessage: String?
    @State private var exportedURL: URL?
    @State private var showImporter = false
    @State private var backupPassword = ""
    @State private var isBusy = false

    var body: some View {
        List {
            Section {
                SecureField("可选：AES-GCM 加密/解密密码（留空则明文）", text: $backupPassword)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(isBusy)

                Button {
                    let pwd = backupPassword.isEmpty ? nil : backupPassword
                    isBusy = true
                    backupMessage = "正在后台导出与同步用户词库…"
                    Task {
                        defer { isBusy = false }
                        do {
                            let url = try await viewModel.exportBackupAsync(password: pwd)
                            exportedURL = url
                            backupMessage = pwd == nil
                                ? "已导出：\(url.lastPathComponent)"
                                : "已加密导出 (AES-GCM)：\(url.lastPathComponent)"
                        } catch {
                            backupMessage = "导出失败：\(error.localizedDescription)"
                        }
                    }
                } label: {
                    HStack {
                        Label(backupPassword.isEmpty ? "导出设置与用户词库快照" : "加密导出备份 (AES-GCM)", systemImage: backupPassword.isEmpty ? "square.and.arrow.up.on.square" : "lock.doc.fill")
                        if isBusy {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(isBusy)

                if let exportedURL {
                    ShareLink(item: exportedURL) {
                        Label("分享最新备份文件", systemImage: "square.and.arrow.up")
                            .foregroundStyle(LinceBrand.primary)
                    }
                }

                Button {
                    showImporter = true
                } label: {
                    Label("从备份文件恢复", systemImage: "square.and.arrow.down")
                }
                .disabled(isBusy)

                if let msg = backupMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("本地备份与加密迁移")
            } footer: {
                Text("仅备份应用设置、自定义短语与 *.userdb.txt 同步快照，不导出 Rime 方案二进制；填写密码即可使用 AES-GCM 端到端本地加密，所有读写均在后台线程执行。")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("备份与恢复")
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json, .data]) { result in
            switch result {
            case .success(let url):
                let pwd = backupPassword.isEmpty ? nil : backupPassword
                isBusy = true
                backupMessage = "正在后台解密并恢复词库…"
                Task {
                    defer { isBusy = false }
                    do {
                        let res = try await viewModel.importBackupAsync(from: url, password: pwd)
                        if res.failedDicts.isEmpty {
                            backupMessage = "恢复成功（已批量合并 \(res.restoredDictCount) 个用户词库快照并重新部署）"
                        } else {
                            backupMessage = "部分恢复：成功 \(res.restoredDictCount) 个，失败 \(res.failedDicts.count) 个（\(res.failedDicts.joined(separator: ", "))）"
                        }
                    } catch {
                        backupMessage = "恢复失败：\(error.localizedDescription)"
                    }
                }
            case .failure(let error):
                backupMessage = "选择文件失败：\(error.localizedDescription)"
            }
        }
    }
}

// MARK: - 词库管理（默认内置 + 自定义导入/模板）

struct CustomDictionaryView: View {
    @ObservedObject var viewModel: LinceAppViewModel
    @State private var newWord = ""
    @State private var newCode = ""
    @State private var newWeight = "100"
    @State private var importMode: CustomDictImportMode = .merge
    @State private var showImporter = false
    @State private var statusMessage: String?
    @State private var txtTemplateURL: URL?
    @State private var yamlTemplateURL: URL?

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    SettingsIconBadge(systemName: "books.vertical.fill", color: LinceBrand.primary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("LIPiston/rime-lince")
                            .font(.subheadline.weight(.semibold))
                        Text("内置 8105 / 41448 / base / ext / cpd / medical / moegirl / minecraft-cn 与 SCOWL 英文词库")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    StatusPill(text: "已启用", color: LinceBrand.primary)
                }
                .padding(.vertical, 2)
            } header: {
                Text("默认内置词库")
            }

            Section {
                Picker("导入方式", selection: $importMode) {
                    Text("覆盖合并").tag(CustomDictImportMode.merge)
                    Text("跳过重复").tag(CustomDictImportMode.skipDuplicates)
                    Text("全部替换").tag(CustomDictImportMode.replace)
                }
                .pickerStyle(.segmented)

                Button {
                    showImporter = true
                } label: {
                    Label("导入词库文件 (.txt / .tsv / .dict.yaml)", systemImage: "square.and.arrow.down")
                        .foregroundStyle(LinceBrand.primary)
                }

                if let txtTemplateURL {
                    ShareLink(item: txtTemplateURL) {
                        Label("下载短语模板 (custom_phrase.txt)", systemImage: "doc.text")
                    }
                }
                if let yamlTemplateURL {
                    ShareLink(item: yamlTemplateURL) {
                        Label("下载 Rime 词库模板 (lince_custom.dict.yaml)", systemImage: "doc.badge.gearshape")
                    }
                }

                if let statusMessage {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("导入自定义词库与模板")
            } footer: {
                Text("每行格式为「词条<Tab>编码<Tab>权重」。导入后将自动重新部署并在全部方案生效。")
            }

            Section("快速添加单条词条") {
                TextField("词条（例如：猞猁拼音）", text: $newWord)
                TextField("拼音编码（例如：shelipinyin）", text: $newCode)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("权重（可选，默认 100）", text: $newWeight)
                    .keyboardType(.numberPad)
                Button {
                    do {
                        try viewModel.addCustomEntry(word: newWord, code: newCode, weight: Int(newWeight))
                        newWord = ""
                        newCode = ""
                        statusMessage = "已添加词条，正在自动部署使其生效…"
                        Task {
                            await viewModel.runDeploy(force: false)
                            statusMessage = viewModel.lastError == nil
                                ? "已添加并部署生效"
                                : "词条已保存，但部署失败，请点击右上角「重新部署」"
                        }
                    } catch {
                        statusMessage = error.localizedDescription
                    }
                } label: {
                    Text("添加到自定义词库")
                        .frame(maxWidth: .infinity)
                        .fontWeight(.semibold)
                }
                .disabled(newWord.trimmingCharacters(in: .whitespaces).isEmpty || newCode.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            Section {
                if viewModel.hasPendingCustomDictDeploy {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(.orange)
                        Text("自定义词库有未生效的更改，请点击右上角「重新部署」")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if viewModel.customDictEntries.isEmpty {
                    Text("暂无自定义词条，可从上方导入或下载模板编辑")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.customDictEntries) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.word)
                                    .font(.body)
                                Text(entry.code)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let w = entry.weight {
                                StatusPill(text: "权重 \(w)", color: .indigo)
                            }
                        }
                    }
                    .onDelete { indices in
                        for idx in indices {
                            try? viewModel.removeCustomEntry(viewModel.customDictEntries[idx])
                        }
                        Task { await viewModel.runDeploy(force: false) }
                    }
                }
            } header: {
                HStack {
                    Text("我的自定义词条（\(viewModel.customDictEntries.count) 条）")
                    Spacer()
                    StatusPill(
                        text: viewModel.hasPendingCustomDictDeploy ? "待部署生效" : "已同步",
                        color: viewModel.hasPendingCustomDictDeploy ? .orange : LinceBrand.primary
                    )
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("词库管理")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("重新部署") {
                    Task { await viewModel.runDeploy(force: false) }
                }
                .disabled(viewModel.isDeploying)
            }
        }
        .onAppear {
            txtTemplateURL = try? viewModel.generateTemplateFile(format: .customPhraseTxt)
            yamlTemplateURL = try? viewModel.generateTemplateFile(format: .rimeDictYaml)
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.plainText, .tabSeparatedText, .yaml, .data]
        ) { result in
            switch result {
            case .success(let url):
                do {
                    let preview = try viewModel.previewCustomDictionaryImport(from: url)
                    let res = try viewModel.importCustomDictionary(from: url, mode: importMode)
                    statusMessage = "导入完成：新增 \(preview.newCount) 条、重复 \(preview.duplicateCount) 条、覆盖 \(preview.overrideCount) 条、跳过格式错误 \(preview.malformedCount) 行（当前共 \(res.totalCount) 条，正在自动部署…）"
                    Task { await viewModel.runDeploy(force: false) }
                } catch {
                    statusMessage = "导入失败：\(error.localizedDescription)"
                }
            case .failure(let error):
                statusMessage = "选择文件失败：\(error.localizedDescription)"
            }
        }
    }
}

// MARK: - 开启键盘指南

struct SetupGuideView: View {
    var body: some View {
        List {
            Section("四步快速启用") {
                GuideStepRow(number: "1", title: "前往系统设置", detail: "点击下方按钮进入「猞猁拼音」系统设置页")
                GuideStepRow(number: "2", title: "进入「键盘」选项", detail: "打开「猞猁拼音」键盘开关")
                GuideStepRow(number: "3", title: "按需开启完全访问", detail: "如需按键震动反馈，打开「允许完全访问」")
                GuideStepRow(number: "4", title: "切换键盘开始打字", detail: "长按系统键盘左下角地球仪，选择「猞猁拼音」")
            }

            Section {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    HStack {
                        Spacer()
                        Image(systemName: "gearshape.fill")
                        Text("前往系统设置开启键盘")
                            .fontWeight(.semibold)
                        Spacer()
                    }
                    .foregroundStyle(.white)
                    .padding(.vertical, 6)
                }
                .listRowBackground(LinceBrand.primary)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("开启键盘指南")
    }
}

private struct GuideStepRow: View {
    let number: String
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 12) {
            Text(number)
                .font(.caption.bold())
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(LinceBrand.primary, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 关于页面（参照 rime-lince-android AboutFragment 设计）

struct AboutView: View {
    @State private var showPrivacySheet = false

    private var appVersion: String {
        LinceConstants.appVersion
    }

    private var buildNumber: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "4"
    }

    var body: some View {
        List {
            // Header
            Section {
                VStack(spacing: 10) {
                    LinceLogoView(size: 68, cornerRadius: 17)
                        .shadow(color: LinceBrand.primary.opacity(0.24), radius: 10, x: 0, y: 4)
                    Text("猞猁拼音 iOS")
                        .font(.title2.bold())
                    Text("基于 Rime 直连引擎的离线中文输入法，支持全拼、自然码与小鹤双拼，提供整段纠错、离线联想与自定义词库。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                    HStack(spacing: 8) {
                        StatusPill(text: "v\(appVersion)", color: LinceBrand.primary)
                        StatusPill(text: "GPL-3.0", color: .indigo)
                        StatusPill(text: "100% 离线", color: .teal)
                    }
                    .padding(.top, 2)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }

            // Engine & Author
            Section {
                AboutLinkRow(
                    icon: "cpu.fill",
                    color: LinceBrand.primary,
                    title: "Rime 输入法引擎",
                    subtitle: "librime + lua + octagram + predict",
                    urlString: "https://github.com/rime/librime"
                )
                AboutLinkRow(
                    icon: "person.crop.circle.fill",
                    color: .blue,
                    title: "作者",
                    subtitle: "LeslieKeys · 点击前往 GitHub 主页",
                    urlString: "https://github.com/LeslieKeys"
                )
            }

            // Version Info
            Section("版本信息") {
                AboutInfoRow(title: "当前版本", value: "\(appVersion) (\(buildNumber))")
                AboutInfoRow(title: "应用包名", value: LinceConstants.appBundleId)
                AboutInfoRow(title: "共享容器", value: LinceConstants.appGroupId)
                AboutInfoRow(title: "开源协议", value: "GNU GPL-3.0-or-later")
            }

            // Source Code & Privacy
            Section("源代码与许可") {
                AboutLinkRow(
                    icon: "chevron.left.forwardslash.chevron.right",
                    color: .primary,
                    title: "猞猁拼音 iOS",
                    subtitle: "LeslieKeys/rime-lince-ios · GPL-3.0-or-later",
                    urlString: "https://github.com/LeslieKeys/rime-lince-ios"
                )
                AboutLinkRow(
                    icon: "arrow.triangle.branch",
                    color: LinceBrand.primary,
                    title: "猞猁拼音 Android",
                    subtitle: "LIPiston/rime-lince-android · LGPL-2.1-or-later",
                    urlString: "https://github.com/LIPiston/rime-lince-android"
                )
                AboutLinkRow(
                    icon: "books.vertical.fill",
                    color: .indigo,
                    title: "猞猁拼音词库 / rime-lince",
                    subtitle: "LIPiston/rime-lince · GPL-3.0-only",
                    urlString: "https://github.com/LIPiston/rime-lince"
                )
                AboutLinkRow(
                    icon: "snowflake",
                    color: .cyan,
                    title: "雾凇拼音 / rime-ice",
                    subtitle: "iDvel/rime-ice · GPL-3.0-only",
                    urlString: "https://github.com/iDvel/rime-ice"
                )
                AboutLinkRow(
                    icon: "keyboard",
                    color: .purple,
                    title: "Fcitx5 for Android",
                    subtitle: "fcitx5-android/fcitx5-android · LGPL-2.1-or-later",
                    urlString: "https://github.com/fcitx5-android/fcitx5-android"
                )
                AboutLinkRow(
                    icon: "bird.fill",
                    color: .orange,
                    title: "中州鹅 / Zhongzhou-Goose",
                    subtitle: "SandyYuR/Zhongzhou-Goose · LGPL-2.1-or-later",
                    urlString: "https://github.com/SandyYuR/Zhongzhou-Goose"
                )

                NavigationLink {
                    OpenSourceLicensesView()
                } label: {
                    HStack(spacing: 12) {
                        SettingsIconBadge(systemName: "doc.text.fill", color: .teal)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("开源组件与第三方许可")
                                .font(.body)
                            Text("librime、OpenCC、LevelDB、Lua 等组件许可声明")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }

                Button {
                    showPrivacySheet = true
                } label: {
                    HStack(spacing: 12) {
                        SettingsIconBadge(systemName: "hand.raised.fill", color: .green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("隐私说明")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Text("完全离线运行，不收集或上传任何输入内容")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 2)
                }
            }

            // Credits
            Section("致谢") {
                AboutLinkRow(
                    icon: "heart.fill",
                    color: .pink,
                    title: "LIPiston",
                    subtitle: "感谢原作者维护猞猁拼音方案与 Android 直连前端",
                    urlString: "https://github.com/LIPiston"
                )
                AboutLinkRow(
                    icon: "sparkles",
                    color: .orange,
                    title: "中州鹅作者 SandyYuR",
                    subtitle: "感谢提供 Rime 直连架构与前端改进参考",
                    urlString: "https://github.com/SandyYuR/Zhongzhou-Goose"
                )
                AboutLinkRow(
                    icon: "person.3.fill",
                    color: .blue,
                    title: "所有开源社区贡献者",
                    subtitle: "感谢 Rime、Fcitx5-Android、雾凇拼音及所有社区维护者与用户",
                    urlString: "https://github.com/rime"
                )
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("关于")
        .sheet(isPresented: $showPrivacySheet) {
            NavigationStack {
                List {
                    Section("离线隐私承诺") {
                        Text("猞猁拼音 iOS 的输入引擎、词库、纠错与联想全部在本地设备上离线运行，不包含任何网络请求、统计埋点或云端同步。")
                            .font(.subheadline)
                        Text("在密码输入框中会自动关闭用户词频学习与上下文采集，保护敏感信息。")
                            .font(.subheadline)
                        Text("开启「允许完全访问」仅用于提供系统 Taptic Engine 触感反馈以及 App 与键盘扩展之间通过 App Group 共享本地词库与设置。")
                            .font(.subheadline)
                    }
                }
                .listStyle(.insetGrouped)
                .navigationTitle("隐私说明")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("完成") { showPrivacySheet = false }
                    }
                }
            }
        }
    }
}

private struct AboutInfoRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .font(.subheadline.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }
}

private struct AboutLinkRow: View {
    let icon: String
    let color: Color
    let title: String
    let subtitle: String
    let urlString: String

    var body: some View {
        if let url = URL(string: urlString) {
            Link(destination: url) {
                HStack(spacing: 12) {
                    SettingsIconBadge(systemName: icon, color: color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.body)
                            .foregroundStyle(.primary)
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 2)
            }
        }
    }
}

private struct OpenSourceLicensesView: View {
    private struct ComponentLicense: Identifiable {
        let id: String
        let name: String
        let license: String
        let url: String
    }

    private let components: [ComponentLicense] = [
        .init(id: "librime", name: "librime", license: "BSD-3-Clause", url: "https://github.com/rime/librime"),
        .init(id: "librime-lua", name: "librime-lua", license: "BSD-3-Clause", url: "https://github.com/hchunhui/librime-lua"),
        .init(id: "librime-octagram", name: "librime-octagram", license: "GPL-3.0", url: "https://github.com/lotem/librime-octagram"),
        .init(id: "librime-predict", name: "librime-predict", license: "BSD-3-Clause", url: "https://github.com/rime/librime-predict"),
        .init(id: "opencc", name: "OpenCC", license: "Apache-2.0", url: "https://github.com/BYVoid/OpenCC"),
        .init(id: "leveldb", name: "LevelDB", license: "BSD-3-Clause", url: "https://github.com/google/leveldb"),
        .init(id: "marisa", name: "marisa-trie", license: "BSD-2-Clause / LGPL-2.1", url: "https://github.com/s-yata/marisa-trie"),
        .init(id: "yaml-cpp", name: "yaml-cpp", license: "MIT", url: "https://github.com/jbeder/yaml-cpp"),
        .init(id: "lua", name: "Lua 5.4", license: "MIT", url: "https://www.lua.org/"),
        .init(id: "boost", name: "Boost Headers", license: "BSL-1.0", url: "https://www.boost.org/"),
        .init(id: "rime-lince", name: "LIPiston/rime-lince (内置词库)", license: "GPL-3.0-only", url: "https://github.com/LIPiston/rime-lince"),
    ]

    var body: some View {
        List {
            Section("本项目许可") {
                Text("猞猁拼音 iOS 基于 GNU General Public License v3.0 (GPL-3.0-or-later) 开源发布，依据上游 LGPL-2.1 转换条款并与内置 GPL-3.0 词库保持一致。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("第三方开源组件") {
                ForEach(components) { item in
                    if let url = URL(string: item.url) {
                        Link(destination: url) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                    Text(item.license)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("开源许可")
    }
}

// MARK: - 输入诊断与性能测试页面

struct DiagnosticsView: View {
    @ObservedObject var viewModel: LinceAppViewModel
    @State private var isRunning = false
    @State private var reportLines: [(label: String, value: String, ok: Bool)] = []

    var body: some View {
        List {
            Section("运行环境状态") {
                DiagRow(label: "系统版本", value: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)", ok: true)
                DiagRow(label: "设备形态", value: UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone", ok: true)
                DiagRow(label: "App Group 容器", value: viewModel.store.isUsingAppGroupContainer ? "已连接" : "回退本地", ok: viewModel.store.isUsingAppGroupContainer)
                DiagRow(label: "方案部署状态", value: viewModel.isDeployed ? "已部署" : "未部署", ok: viewModel.isDeployed)
                DiagRow(label: "系统键盘启用", value: viewModel.isKeyboardEnabled ? "已开启" : "未开启", ok: viewModel.isKeyboardEnabled)
                DiagRow(label: "当前输入方案", value: LinceSchemaId(rawValue: viewModel.activeSchemaId)?.displayName ?? viewModel.activeSchemaId, ok: true)
                DiagRow(label: "键盘布局配置", value: "\(viewModel.keyboardHeightPreset.displayName) · \(viewModel.oneHandMode.displayName)\(viewModel.numberRowEnabled ? " · 数字行" : "")", ok: true)
                DiagRow(label: "纠错强度", value: viewModel.autocorrectionStrength.displayName, ok: true)
                DiagRow(label: "自定义词条数", value: "\(viewModel.customDictEntries.count) 条", ok: true)
                DiagRow(label: "App 当前内存", value: String(format: "%.1f MB", Self.currentMemoryMB()), ok: true)
            }

            Section {
                Button {
                    Task { await runBenchmark() }
                } label: {
                    HStack {
                        Spacer()
                        if isRunning {
                            ProgressView()
                                .padding(.trailing, 6)
                            Text("正在运行端到端输入自检…")
                        } else {
                            Image(systemName: "play.fill")
                            Text("运行端到端引擎与延迟自检")
                                .fontWeight(.semibold)
                        }
                        Spacer()
                    }
                    .foregroundStyle(.white)
                    .padding(.vertical, 6)
                }
                .disabled(isRunning || !viewModel.isDeployed)
                .listRowBackground(viewModel.isDeployed ? LinceBrand.primary : Color.gray)
            }

            if !reportLines.isEmpty {
                Section("自检与性能基准报告") {
                    ForEach(Array(reportLines.enumerated()), id: \.offset) { _, row in
                        DiagRow(label: row.label, value: row.value, ok: row.ok)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("输入诊断")
    }

    private func runBenchmark() async {
        isRunning = true
        reportLines = []
        let storeRef = viewModel.store
        let settingsRef = viewModel.settings
        let lines: [(String, String, Bool)] = await Task.detached(priority: .userInitiated) {
            var out: [(String, String, Bool)] = []
            let backend = DirectRimeBackend(store: storeRef)
            let tStart = CFAbsoluteTimeGetCurrent()
            do {
                try backend.start(fullCheck: false, minLogLevel: 2)
                let startMs = (CFAbsoluteTimeGetCurrent() - tStart) * 1000.0
                out.append(("引擎冷启动耗时", String(format: "%.1f ms", startMs), startMs < 500))

                let session = LinceInputSession(backend: backend, settings: settingsRef)
                backend.resetPerformanceMetrics()
                _ = session.begin(program: "ios-diagnostics")

                // 1. Direct processKey benchmark (24-key continuous typing)
                let sample = "nihaoshijiewoxiangchifan"
                var latencies: [Double] = []
                var lastPres = RimePresentation.empty
                for ch in sample {
                    let t0 = CFAbsoluteTimeGetCurrent()
                    lastPres = session.processKey(sym: Int32(ch.unicodeScalars.first!.value), runCorrection: false)
                    latencies.append((CFAbsoluteTimeGetCurrent() - t0) * 1000.0)
                }
                let sorted = latencies.sorted()
                let avg = latencies.reduce(0, +) / Double(max(1, latencies.count))
                let p95 = sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.95))]
                let maxMs = sorted.last ?? 0
                out.append(("直连 24 键平均耗时", String(format: "%.2f ms", avg), avg < 6.0))
                out.append(("直连单键 P95 / 最大", String(format: "%.2f / %.2f ms", p95, maxMs), p95 < 10.0))
                out.append(("首选候选输出", lastPres.candidates.first?.text ?? "无", !lastPres.candidates.isEmpty))

                // 2. Real coalesced async burst pipeline benchmark (simulates fast typing)
                _ = session.clearComposition()
                backend.resetPerformanceMetrics()
                let burst = "zhongguorenmin"
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    let burstGroup = DispatchGroup()
                    for ch in burst {
                        let seq = backend.markNewInputEvent()
                        let sym = Int32(ch.unicodeScalars.first!.value)
                        burstGroup.enter()
                        backend.enqueueAsync(kind: .input) {
                            _ = session.processKeyCoalesced(sym: sym, mask: 0, expectedSeq: seq)
                            burstGroup.leave()
                        }
                    }
                    burstGroup.notify(queue: .global(qos: .userInitiated)) {
                        continuation.resume()
                    }
                }
                let perf = backend.performanceSnapshot()
                out.append(("并发管线平均 / P95", String(format: "%.2f / %.2f ms", perf.avgKeyMs, perf.p95KeyMs), perf.p95KeyMs < 10.0))
                out.append(("管线合并跳过 / 峰值队列", "\(perf.coalescedStaleCount) 次 / \(perf.maxQueueDepth)", true))

                // Test autocorrection latency
                _ = session.clearComposition()
                for ch in "mekiyou" {
                    _ = session.processKey(sym: Int32(ch.unicodeScalars.first!.value), runCorrection: false)
                }
                let tCorr = CFAbsoluteTimeGetCurrent()
                let corrPres = session.runDeferredCorrection(
                    expectedGeneration: session.currentPresentation.snapshot.generation,
                    expectedRevision: session.currentPresentation.snapshot.revision
                )
                let corrMs = (CFAbsoluteTimeGetCurrent() - tCorr) * 1000.0
                out.append(("整段纠错 (mekiyou)", "\(corrPres?.candidates.first?.text ?? "无") (\(String(format: "%.1f ms", corrMs)))", corrPres != nil))

                session.end()
                backend.stop()
            } catch {
                out.append(("引擎启动失败", error.localizedDescription, false))
            }
            return out
        }.value

        reportLines = lines
        isRunning = false
    }

    private static func currentMemoryMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size) / 4
        let kerr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard kerr == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / (1024.0 * 1024.0)
    }
}

private struct DiagRow: View {
    let label: String
    let value: String
    let ok: Bool

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .font(.subheadline.monospaced())
                .foregroundStyle(ok ? Color.secondary : Color.orange)
        }
    }
}
