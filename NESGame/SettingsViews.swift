import SwiftUI
import Foundation

// MARK: - 游戏库里的全局设置

struct GlobalSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var settings: AppSettings
    @AppStorage("nes.category.mode") private var categoryMode = "automatic"
    @State private var customGroups = GameGroupStore.groups
    @State private var newGroupName = ""

    init() {
        _settings = State(initialValue: SettingsStore.shared.settings)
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
                    HStack {
                        Text("版本")
                        Spacer()
                        Text("1.1")
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("本 App 不内置任何游戏 ROM，请只导入自己合法拥有的游戏文件。")
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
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
