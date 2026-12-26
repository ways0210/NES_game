import SwiftUI
import Foundation
import UIKit
import UniformTypeIdentifiers

// MARK: - 游戏库里的全局设置

struct GlobalSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var settings: AppSettings
    @AppStorage("nes.category.mode") private var categoryMode = "automatic"
    @State private var customGroups = GameGroupStore.groups
    @State private var newGroupName = ""
    @State private var showingRestorePicker = false
    @State private var showingUpdate = false
    @State private var backupWorking = false
    @State private var shareFile: ShareFile?
    @State private var backupMessage: String?
    @State private var pendingRestore: URL?

    init() {
        // 设置页里调的是「默认布局」，各游戏自己调过的布局不受影响。
        var initial = SettingsStore.shared.settings
        initial.layout = PadLayoutStore.shared.defaultLayout
        _settings = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("分类方式", selection: $categoryMode) {
                        Text("按游戏属性自动分类").tag("automatic")
                        Text("手动选择分组").tag("manual")
                    }
                    Text(categoryMode == "automatic"
                         ? "根据游戏名称和关键词自动归类，无法确定的游戏放入「其它」。"
                         : "长按游戏卡片选择「移动到分组」，也可以在这里创建、删除和调整分组顺序。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("游戏分类")
                }

                if categoryMode == "manual" {
                    Section {
                        HStack {
                            TextField("新分组名称", text: $newGroupName)
                                .textInputAutocapitalization(.never)
                            Button("添加") {
                                let name = newGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !name.isEmpty else { return }
                                GameGroupStore.add(name)
                                customGroups = GameGroupStore.groups
                                newGroupName = ""
                            }
                            .disabled(newGroupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        if customGroups.isEmpty {
                            Text("还没有自定义分组，未分组的游戏会显示在「其它」。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(customGroups, id: \.self) { group in
                                HStack {
                                    Text(group)
                                    Spacer()
                                    Button(role: .destructive) {
                                        GameGroupStore.delete(group)
                                        customGroups = GameGroupStore.groups
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                            .onMove { source, destination in
                                customGroups.move(fromOffsets: source, toOffset: destination)
                                GameGroupStore.groups = customGroups
                            }
                        }
                    } header: {
                        Text("我的分组")
                    } footer: {
                        Text("点击右上角编辑，可拖动分组调整显示顺序。删除分组不会删除游戏，只会将其中的游戏移至「其它」。")
                    }
                }

                Section {
                    Picker("进入游戏时", selection: binding(\.launchAction)) {
                        ForEach(LaunchAction.allCases) { action in
                            Text(action.title).tag(action)
                        }
                    }
                    Text(settings.launchAction.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("存档与读档")
                } footer: {
                    Text("「直接进入存档」会在打开游戏时自动接着上次的自动存档继续，适合随时收尾；「重新开始」每次从开机画面进。")
                }

                Section {
                    Picker("自动存档", selection: binding(\.autoSavePolicy)) {
                        ForEach(AutoSavePolicy.allCases) { policy in
                            Text(policy.title).tag(policy)
                        }
                    }
                    if settings.autoSavePolicy == .interval {
                        VStack(alignment: .leading) {
                            Text("每 \(Int(settings.autoSaveInterval)) 秒存一次")
                                .font(.subheadline)
                            Slider(
                                value: Binding(
                                    get: { settings.autoSaveInterval },
                                    set: { newValue in
                                        settings.autoSaveInterval = newValue
                                        persist()
                                    }
                                ),
                                in: 15...300,
                                step: 15
                            )
                        }
                    }
                    Text(settings.autoSavePolicy.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("自动存档时机")
                } footer: {
                    Text("自动存档写进「自动存档位」，正常退出、切到后台都会存一次；意外被杀掉时，靠定时存档兜底。")
                }

                Section {
                    Picker("画面比例", selection: binding(\.screenMode)) {
                        ForEach(ScreenMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    Toggle("平滑显示", isOn: binding(\.smoothPixels))
                } header: {
                    Text("画面")
                } footer: {
                    Text("像素游戏建议关掉平滑显示，画面更锐利。进游戏后也可以在「画面」面板里改。")
                }

                Section {
                    VStack(alignment: .leading) {
                        Text("按键透明度 \(Int(settings.layout.opacity * 100))%")
                            .font(.subheadline)
                        Slider(
                            value: Binding(
                                get: { settings.layout.opacity },
                                set: { newValue in
                                    settings.layout.opacity = newValue
                                    persist()
                                }
                            ),
                            in: 0.2...1.0
                        )
                    }
                    VStack(alignment: .leading) {
                        Text("按键整体大小 \(Int(settings.layout.globalScale * 100))%")
                            .font(.subheadline)
                        Slider(
                            value: Binding(
                                get: { settings.layout.globalScale },
                                set: { newValue in
                                    settings.layout.globalScale = newValue
                                    persist()
                                }
                            ),
                            in: 0.7...1.5
                        )
                    }
                    Picker("方向键形态", selection: binding(\.layout.dpadStyle)) {
                        ForEach(DPadStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    Picker("快进倍速", selection: binding(\.layout.fastRate)) {
                        ForEach(FastRate.allCases) { rate in
                            Text(rate.title).tag(rate)
                        }
                    }
                    Picker("连发速度", selection: binding(\.layout.turboRate)) {
                        ForEach(TurboRate.allCases) { rate in
                            Text(rate.title).tag(rate)
                        }
                    }
                    Toggle("按键震动反馈", isOn: binding(\.hapticsEnabled))
                    Toggle("游戏声音", isOn: binding(\.soundEnabled))
                } header: {
                    Text("手柄")
                } footer: {
                    Text("每个按键的位置需要进游戏后调：点暂停 → 摇杆与按键 → 直接拖动。")
                }

                Section {
                    NavigationLink {
                        DiagnosticsHistoryView()
                    } label: {
                        Label("诊断工具", systemImage: "stethoscope")
                    }
                } footer: {
                    Text("查看游戏启动、异常退出和疑似灰屏记录，并分享诊断报告。")
                }

                Section {
                    Button {
                        runBackup()
                    } label: {
                        HStack {
                            Label("备份游戏、按键布局和存档", systemImage: "shippingbox")
                            Spacer()
                            if backupWorking { ProgressView() }
                        }
                    }
                    .disabled(backupWorking)

                    Button {
                        showingRestorePicker = true
                    } label: {
                        Label("从备份恢复", systemImage: "arrow.down.doc")
                    }
                } header: {
                    Text("备份与恢复")
                } footer: {
                    Text("备份会打包所有游戏 ROM、游戏库里的名称与顺序、全部设置、每个游戏的按键布局和所有存档位，存成一个 zip，可以放进「文件」或发给自己。恢复时只覆盖同名的游戏和存档，不会删掉现在库里多出来的游戏。")
                }

                Section {
                    Button {
                        showingUpdate = true
                    } label: {
                        HStack {
                            Label("检测更新", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            Text(UpdateChecker.currentVersionText)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("版本与更新")
                } footer: {
                    Text("本机版本 \(UpdateChecker.currentVersionText)，编译时间 \(UpdateChecker.buildDateText)。检测到新版本可以直接下载 ipa，再用分享面板发给签名工具安装。\n本 App 不内置任何游戏 ROM，请只导入自己合法拥有的游戏文件。")
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $shareFile) { file in
                ShareSheet(items: [file.url])
            }
            .sheet(isPresented: $showingUpdate) {
                UpdateCheckView()
            }
            .fileImporter(isPresented: $showingRestorePicker, allowedContentTypes: [.zip, .archive]) { result in
                switch result {
                case .success(let url):
                    pendingRestore = url
                case .failure:
                    backupMessage = "没有选中文件。"
                }
            }
            .confirmationDialog("恢复备份会覆盖同名的游戏和存档，确定吗？",
                                isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
                                titleVisibility: .visible) {
                Button("开始恢复", role: .destructive) {
                    if let url = pendingRestore { runRestore(url) }
                    pendingRestore = nil
                }
                Button("取消", role: .cancel) { pendingRestore = nil }
            }
            .alert("备份与恢复", isPresented: Binding(get: { backupMessage != nil }, set: { if !$0 { backupMessage = nil } })) {
                Button("好", role: .cancel) { backupMessage = nil }
            } message: {
                Text(backupMessage ?? "")
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if categoryMode == "manual" && !customGroups.isEmpty {
                        EditButton()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func binding<Value>(_ path: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { settings[keyPath: path] },
            set: { newValue in
                settings[keyPath: path] = newValue
                persist()
            }
        )
    }

    private func persist() {
        SettingsStore.shared.replace(with: settings)
    }

    /// 打包备份可能要几秒，放到异步里做，界面上先转圈。
    private func runBackup() {
        guard !backupWorking else { return }
        backupWorking = true
        Task { @MainActor in
            defer { backupWorking = false }
            do {
                let url = try BackupService.makeBackup()
                shareFile = ShareFile(url: url)
            } catch {
                backupMessage = "备份失败：\(error.localizedDescription)"
            }
        }
    }

    private func runRestore(_ url: URL) {
        do {
            let result = try BackupService.restore(from: url)
            backupMessage = "恢复完成：游戏 \(result.games) 个，存档 \(result.saves) 个。回主页就能看到。"
        } catch {
            backupMessage = "恢复失败：\(error.localizedDescription)"
        }
    }
}

/// 系统分享面板（把 ipa、备份 zip 发给别的 App，比如签名工具）。
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}


// MARK: - 诊断记录入口

private struct DiagnosticsHistoryView: View {
    @State private var report = NESDiagnosticLog.settingsReport
    @State private var showingClearConfirmation = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: 10) {
                    Image(systemName: NESDiagnosticLog.hasActiveSession ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(NESDiagnosticLog.hasActiveSession ? .orange : .green)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(NESDiagnosticLog.hasActiveSession ? "发现未结束的游戏会话" : "没有未结束的游戏会话")
                            .font(.subheadline.weight(.medium))
                        Text(NESDiagnosticLog.hasActiveSession
                             ? "如果这是重新打开 App 后看到的，可能与上次异常退出有关。"
                             : "游戏运行记录会自动保存在这里。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("运行状态")
            }

            Section {
                Text(report)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
            } header: {
                Text("诊断报告")
            } footer: {
                Text("记录包含 ROM 头信息、Mapper、文件长度、CRC32、启动错误、异常退出和疑似灰屏事件；不会包含 ROM 文件内容。")
            }

            Section {
                ShareLink(item: report) {
                    Label("分享诊断报告", systemImage: "square.and.arrow.up")
                }
                Button("刷新记录", systemImage: "arrow.clockwise") {
                    report = NESDiagnosticLog.settingsReport
                }
                Button("清空诊断记录", systemImage: "trash", role: .destructive) {
                    showingClearConfirmation = true
                }
            }
        }
        .navigationTitle("诊断工具")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("确定清空本机诊断记录？", isPresented: $showingClearConfirmation, titleVisibility: .visible) {
            Button("清空记录", role: .destructive) {
                NESDiagnosticLog.clearHistory()
                report = NESDiagnosticLog.settingsReport
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("清空后无法恢复，不会影响游戏文件和存档。")
        }
        .onAppear {
            report = NESDiagnosticLog.settingsReport
        }
    }
}

// MARK: - 检测更新

struct UpdateCheckView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var release: RemoteRelease?
    @State private var errorText: String?
    @State private var isLoading = true
    @State private var isDownloading = false
    @State private var progressNote = ""
    @State private var shareFile: ShareFile?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("本机版本")
                        Spacer()
                        Text(UpdateChecker.currentVersionText)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("编译时间")
                        Spacer()
                        Text(UpdateChecker.buildDateText)
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("线上版本来自 GitHub：\(UpdateChecker.repository)")
                }

                Section {
                    if isLoading {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("正在连接 GitHub…")
                                .foregroundStyle(.secondary)
                        }
                    } else if let errorText {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(errorText, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Button("重新检测") { Task { await check() } }
                        }
                    } else if let release {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(release.tag)
                                .font(.headline)
                            Text("发布时间 \(publishedText(release.publishedAt))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if UpdateChecker.isNewer(release) {
                                Text("有新版本可以装")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.green)
                            } else {
                                Text("已经是最新版本")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if !release.notes.isEmpty {
                            Text(release.notes)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Button {
                            Task { await download(release) }
                        } label: {
                            HStack {
                                if isDownloading { ProgressView() }
                                else { Image(systemName: "arrow.down.circle.fill") }
                                Text(isDownloading ? (progressNote.isEmpty ? "正在下载 ipa…" : progressNote) : "下载 ipa 并分享")
                            }
                        }
                        .disabled(isDownloading)
                    } else {
                        Text("没有可用的版本信息。")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("线上版本")
                } footer: {
                    Text("下载完会弹出系统分享面板，选你的签名工具（例如企业签、轻松签、TrollStore）就能安装。")
                }
            }
            .navigationTitle("检测更新")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .task { await check() }
            .sheet(item: $shareFile) { file in
                ShareSheet(items: [file.url])
            }
        }
        .preferredColorScheme(.dark)
    }

    private func publishedText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hans_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    private func check() async {
        isLoading = true
        errorText = nil
        do {
            release = try await UpdateChecker.fetchLatest()
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }

    private func download(_ release: RemoteRelease) async {
        isDownloading = true
        progressNote = release.size > 0 ? "正在下载 ipa（\(release.size / 1024) KB）…" : "正在下载 ipa…"
        do {
            let url = try await UpdateChecker.download(release)
            shareFile = ShareFile(url: url)
        } catch {
            errorText = error.localizedDescription
        }
        isDownloading = false
        progressNote = ""
    }
}
