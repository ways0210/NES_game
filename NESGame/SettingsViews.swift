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
                        ROMDiagnosticsView()
                    } label: {
                        Label("诊断工具", systemImage: "stethoscope")
                    }
                } footer: {
                    Text("检查已导入游戏的 ROM 文件头、Mapper、容量与 CRC32，遇到无法启动或异常画面时可导出报告。")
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


// MARK: - ROM 诊断工具

private struct ROMDiagnosticReport {
    let gameTitle: String
    let fileName: String
    let fileSize: Int
    let crc32: String
    let headerValid: Bool
    let format: String
    let mapper: Int?
    let submapper: Int
    let prgSize: Int?
    let chrSize: Int?
    let hasTrainer: Bool
    let hasBattery: Bool
    let mirroring: String
    let warnings: [String]

    static func inspect(_ data: Data, game: LocalGame) -> ROMDiagnosticReport {
        let bytes = [UInt8](data)
        let crc = crc32(bytes)
        let valid = bytes.count >= 16 &&
            Array(bytes.prefix(4)) == [0x4E, 0x45, 0x53, 0x1A]

        guard valid else {
            return ROMDiagnosticReport(
                gameTitle: game.title, fileName: game.fileName,
                fileSize: bytes.count, crc32: crc, headerValid: false,
                format: "无法识别", mapper: nil, submapper: 0,
                prgSize: nil, chrSize: nil, hasTrainer: false,
                hasBattery: false, mirroring: "未知",
                warnings: [bytes.count < 16 ? "文件不足 16 字节，缺少完整 iNES 文件头。" : "文件头魔数不正确，不是有效的 iNES/NES 2.0 文件。"]
            )
        }

        let flags6 = bytes[6]
        let flags7 = bytes[7]
        let isNES2 = (flags7 & 0x0C) == 0x08
        let mapperLow = Int(flags6 >> 4)
        let mapperHigh = Int(flags7 & 0xF0)
        let mapperExtended = isNES2 ? Int(bytes[8] & 0x0F) << 8 : 0
        let mapper = mapperLow | mapperHigh | mapperExtended
        let submapper = isNES2 ? Int(bytes[8] >> 4) : 0

        let prgUnits = Int(bytes[4])
        let chrUnits = Int(bytes[5])
        let prgSize = isNES2 && (bytes[9] & 0x0F) == 0x0F
            ? nil : (prgUnits | (isNES2 ? Int(bytes[9] & 0x0F) << 8 : 0)) * 16_384
        let chrSize = isNES2 && (bytes[9] >> 4) == 0x0F
            ? nil : (chrUnits | (isNES2 ? Int(bytes[9] >> 4) << 8 : 0)) * 8_192

        let trainer = (flags6 & 0x04) != 0
        let battery = (flags6 & 0x02) != 0
        let mirroring = (flags6 & 0x08) != 0 ? "四屏" : ((flags6 & 0x01) != 0 ? "垂直" : "水平")
        var warnings: [String] = []

        if prgUnits == 0 && (!isNES2 || (bytes[9] & 0x0F) != 0x0F) {
            warnings.append("PRG-ROM 容量为 0，文件头可能异常。")
        }
        if trainer && bytes.count < 16 + 512 {
            warnings.append("文件头声明包含 Trainer，但文件长度不足以容纳 Trainer。")
        }
        if let prgSize, let chrSize {
            let expected = 16 + (trainer ? 512 : 0) + prgSize + chrSize
            if bytes.count < expected {
                warnings.append("文件长度小于文件头声明的 ROM 数据总长度（至少 \(expected) 字节）。")
            } else if bytes.count > expected && !isNES2 {
                warnings.append("文件末尾存在额外数据；可能是文件尾附加内容或非标准格式。")
            }
        }
        if !isNES2 && bytes[12...15].contains(where: { $0 != 0 }) {
            warnings.append("iNES 保留字段不为零，可能是旧式非标准文件头。")
        }
        if mapper != 0 && ![1, 2, 3, 4, 7].contains(mapper) {
            warnings.append("当前模拟核心已知支持的 Mapper 范围有限；Mapper \(mapper) 可能无法运行。")
        }
        if warnings.isEmpty {
            warnings.append("文件头与声明容量未发现明显异常；这不代表模拟器一定兼容该游戏。")
        }

        return ROMDiagnosticReport(
            gameTitle: game.title, fileName: game.fileName,
            fileSize: bytes.count, crc32: crc, headerValid: true,
            format: isNES2 ? "NES 2.0" : "iNES 1.0",
            mapper: mapper, submapper: submapper,
            prgSize: prgSize, chrSize: chrSize,
            hasTrainer: trainer, hasBattery: battery,
            mirroring: mirroring, warnings: warnings
        )
    }

    private static func crc32(_ bytes: [UInt8]) -> String {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1
            }
        }
        return String(format: "%08X", crc ^ 0xFFFF_FFFF)
    }

    static func sizeText(_ value: Int?) -> String {
        guard let value else { return "特殊编码，暂不换算" }
        return String(format: "%.2f KB", Double(value) / 1024)
    }

    var text: String {
        var lines = [
            "NES 游戏诊断报告",
            "游戏：\(gameTitle)",
            "文件名：\(fileName)",
            "文件大小：\(fileSize) 字节",
            "文件 CRC32：\(crc32)",
            "文件头：\(headerValid ? "有效" : "无效")",
            "格式：\(format)",
            "Mapper：\(mapper.map(String.init) ?? "--")",
            "Submapper：\(submapper)",
            "PRG-ROM：\(Self.sizeText(prgSize))",
            "CHR-ROM：\(Self.sizeText(chrSize))",
            "Trainer：\(hasTrainer ? "有" : "无")",
            "电池存档：\(hasBattery ? "有" : "无")",
            "镜像模式：\(mirroring)",
            "",
            "检查结果："
        ]
        lines.append(contentsOf: warnings.map { "• \($0)" })
        lines.append("")
        lines.append("说明：本报告检查 ROM 文件结构，不会仅凭文件头判断游戏运行兼容性，也不包含 CPU/PPU 实时执行状态。")
        return lines.joined(separator: "\n")
    }
}

private struct ROMDiagnosticsView: View {
    @State private var selectedGameID = ""
    @State private var report: ROMDiagnosticReport?
    @State private var errorMessage: String?
    @State private var showingShare = false

    private var games: [LocalGame] { GameLibrary.shared.games }
    private var selectedGame: LocalGame? {
        games.first { $0.id.uuidString == selectedGameID }
    }

    var body: some View {
        Form {
            Section {
                if games.isEmpty {
                    ContentUnavailableView(
                        "游戏库为空",
                        systemImage: "gamecontroller",
                        description: Text("先导入 NES 游戏，再使用诊断工具。")
                    )
                } else {
                    Picker("选择游戏", selection: $selectedGameID) {
                        ForEach(games) { game in
                            Text(game.title).tag(game.id.uuidString)
                        }
                    }
                    Button {
                        inspectSelectedGame()
                    } label: {
                        Label("开始检查", systemImage: "waveform.path.ecg")
                    }
                    .disabled(selectedGame == nil)
                }
            } header: {
                Text("ROM 文件检查")
            } footer: {
                Text("读取本机已导入的 ROM，不会修改游戏文件或影响存档。")
            }

            if let report {
                Section("检查结果") {
                    LabeledContent("文件头", value: report.headerValid ? "有效" : "无效")
                    LabeledContent("格式", value: report.format)
                    LabeledContent("Mapper", value: report.mapper.map(String.init) ?? "--")
                    LabeledContent("Submapper", value: "\(report.submapper)")
                    LabeledContent("PRG-ROM", value: ROMDiagnosticReport.sizeText(report.prgSize))
                    LabeledContent("CHR-ROM", value: ROMDiagnosticReport.sizeText(report.chrSize))
                    LabeledContent("Trainer", value: report.hasTrainer ? "有" : "无")
                    LabeledContent("电池存档", value: report.hasBattery ? "有" : "无")
                    LabeledContent("镜像模式", value: report.mirroring)
                    LabeledContent("文件大小", value: "\(report.fileSize) 字节")
                    LabeledContent("CRC32", value: report.crc32)
                }

                Section("诊断提示") {
                    ForEach(Array(report.warnings.enumerated()), id: \.offset) { _, warning in
                        Label(warning, systemImage: "info.circle")
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Section {
                    ShareLink(item: report.text) {
                        Label("导出 / 分享诊断报告", systemImage: "square.and.arrow.up")
                    }
                }
            }

            if let errorMessage {
                Section("检查失败") {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("诊断工具")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if selectedGameID.isEmpty {
                selectedGameID = games.first?.id.uuidString ?? ""
            }
        }
    }

    private func inspectSelectedGame() {
        guard let game = selectedGame else { return }
        do {
            let data = try Data(contentsOf: GameLibrary.shared.romURL(for: game))
            report = ROMDiagnosticReport.inspect(data, game: game)
            errorMessage = nil
        } catch {
            report = nil
            errorMessage = "无法读取 ROM 文件：\(error.localizedDescription)"
        }
    }
}
