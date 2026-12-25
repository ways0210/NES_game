import SwiftUI
import UIKit
import Foundation

// MARK: - 手柄尺寸基准

enum PadMetrics {
    static func baseSize(_ element: PadElement) -> CGSize {
        switch element {
        case .dpad:
            return CGSize(width: 168, height: 168)
        case .a, .b:
            return CGSize(width: 76, height: 76)
        case .turboA, .turboB:
            return CGSize(width: 58, height: 58)
        case .select, .start, .fast:
            return CGSize(width: 68, height: 38)
        }
    }
}

// MARK: - 面板外框

struct PanelShell<Content: View>: View {
    let title: String
    let onClose: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            Color.black.opacity(0.92).ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Text(title)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)

                Divider().overlay(.white.opacity(0.12))

                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - 画面面板

struct ScreenPanelView: View {
    @Binding var settings: AppSettings
    let onChange: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        PanelShell(title: "画面", onClose: { dismiss() }) {
            VStack(alignment: .leading, spacing: 16) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(ScreenMode.allCases) { mode in
                            modeCard(mode)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 6)
                }

                Toggle(isOn: Binding(
                    get: { settings.smoothPixels },
                    set: { newValue in
                        settings.smoothPixels = newValue
                        onChange()
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("平滑显示").foregroundStyle(.white)
                        Text("像素游戏建议关掉，画面更锐利")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                .tint(.blue)
                .padding(.horizontal, 18)

                Text("当前：\(settings.screenMode.title)")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.horizontal, 18)

                Spacer()
            }
            .padding(.top, 16)
        }
    }

    private func modeCard(_ mode: ScreenMode) -> some View {
        let selected = settings.screenMode == mode
        return Button {
            settings.screenMode = mode
            onChange()
        } label: {
            VStack(spacing: 8) {
                AspectPreview(mode: mode)
                    .frame(width: 168, height: 96)
                Text(mode.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text(mode.detail)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .frame(height: 26)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(.white.opacity(selected ? 0.16 : 0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(selected ? Color.blue : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }
}

/// 用一个示意图表示每种画面比例。
struct AspectPreview: View {
    let mode: ScreenMode

    var body: some View {
        GeometryReader { proxy in
            let container = proxy.size
            let ratio = mode.aspectRatio.map { CGFloat($0) }
            let scale = CGFloat(mode.windowScale)

            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(.white.opacity(0.10))
                if let ratio {
                    let width = min(container.width, container.height * ratio) * scale
                    let height = width / ratio
                    RoundedRectangle(cornerRadius: 4)
                        .fill(LinearGradient(
                            colors: [Color(red: 0.2, green: 0.55, blue: 0.85), Color(red: 0.85, green: 0.4, blue: 0.3)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                        .frame(width: width, height: height)
                } else {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(LinearGradient(
                            colors: [Color(red: 0.2, green: 0.55, blue: 0.85), Color(red: 0.85, green: 0.4, blue: 0.3)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                        .padding(4)
                }
            }
        }
    }
}

// MARK: - 金手指面板

struct CheatPanelView: View {
    @ObservedObject var runtime: GameRuntime

    @Environment(\.dismiss) private var dismiss
    @State private var entries: [CheatEntry] = []
    @State private var showAddForm = false
    @State private var showLibrary = false
    @State private var draftCode = ""
    @State private var draftName = ""
    @State private var entryKind: CheatKind = .gameGenie
    @State private var manualAddress = "8000"
    @State private var manualValue = "00"
    @State private var hasCompare = false
    @State private var manualCompare = "00"
    @State private var errorText: String?

    var body: some View {
        PanelShell(title: "金手指", onClose: { dismiss() }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("只对《\(runtime.game.storedName)》生效")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.5))

                    if !availablePresets.isEmpty {
                        Text("《\(matchedGameName)》可用的现成码")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.65))
                        ForEach(availablePresets) { preset in
                            presetRow(preset)
                        }
                    }

                    if entries.isEmpty {
                        Text("还没有加进来的金手指。上面能用的码点「+」就行，也可以自己添加。")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.6))
                            .padding(.vertical, 6)
                    } else {
                        ForEach(entries) { entry in
                            row(entry)
                        }
                    }

                    HStack(spacing: 10) {
                        actionButton("内置码库", icon: "books.vertical.fill") {
                            showLibrary = true
                        }
                        actionButton(showAddForm ? "收起输入" : "自己添加", icon: showAddForm ? "chevron.up" : "plus") {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                showAddForm.toggle()
                            }
                        }
                    }
                    .padding(.top, 4)

                    if showAddForm {
                        inputCard
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    Text("⚠️ 改内存的码开关立即生效；改 ROM 的码会重新加载游戏，进度会从头开始。")
                        .font(.caption)
                        .foregroundStyle(.orange.opacity(0.9))
                        .padding(.top, 4)
                }
                .padding(18)
            }
        }
        .onAppear {
            entries = runtime.cheats
        }
        .sheet(isPresented: $showLibrary) {
            CheatPresetSheet(
                addedCodes: Set(entries.map { displayName($0) }),
                initialGame: CheatPresetLibrary.guessGame(fileName: runtime.game.storedName)
            ) { preset in
                addPreset(preset)
            }
        }
    }

    // MARK: 列表行（名字 + 右边开关）

    private func row(_ entry: CheatEntry) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.name.isEmpty ? displayName(entry) : entry.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                Text(displayName(entry))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.5))
            }

            Spacer(minLength: 8)

            Text(entry.enabled ? "开启" : "关闭")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(entry.enabled ? .green : .white.opacity(0.45))

            Toggle("", isOn: Binding(
                get: { entry.enabled },
                set: { newValue in toggle(entry, enabled: newValue) }
            ))
            .labelsHidden()
            .tint(.green)

            Menu {
                Button("删除", role: .destructive) { remove(entry) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(width: 26, height: 34)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(entry.enabled ? Color.green.opacity(0.12) : Color.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(entry.enabled ? Color.green.opacity(0.45) : Color.white.opacity(0.08), lineWidth: 1)
                )
        )
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("类型", selection: $entryKind) {
                Text("Game Genie").tag(CheatKind.gameGenie)
                Text("内存码").tag(CheatKind.ram)
                Text("手动地址").tag(CheatKind.manual)
            }
            .pickerStyle(.segmented)

            if entryKind == .manual {
                HStack(spacing: 10) {
                    TextField("地址 8000", text: $manualAddress)
                        .keyboardType(.asciiCapable)
                        .textFieldStyle(.roundedBorder)
                    TextField("数值 00", text: $manualValue)
                        .keyboardType(.asciiCapable)
                        .textFieldStyle(.roundedBorder)
                }
                Toggle("带校验字节", isOn: $hasCompare)
                    .tint(.blue)
                if hasCompare {
                    TextField("校验值 00", text: $manualCompare)
                        .keyboardType(.asciiCapable)
                        .textFieldStyle(.roundedBorder)
                }
            } else if entryKind == .ram {
                TextField("内存码，例如 0076-01-0A 或 07D0-07D7:0E", text: $draftCode)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
            } else {
                TextField("输入 6 位或 8 位码，例如 GOSSIP", text: $draftCode)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
            }

            TextField("备注名（可留空）", text: $draftName)
                .textFieldStyle(.roundedBorder)

            if let previewPatch = preview {
                Text("解码：地址 \(previewPatch.addressText)，数值 \(previewPatch.valueText)，校验 \(previewPatch.compareText)")
                    .font(.caption)
                    .foregroundStyle(.green.opacity(0.9))
            }
            if let message = errorText {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Button {
                addEntry()
            } label: {
                Text("添加")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(.blue.opacity(0.75), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(14)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
    }

    private func actionButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    // MARK: 数据

    private func displayName(_ entry: CheatEntry) -> String {
        switch entry.kind {
        case .gameGenie:
            return entry.code
        case .manual:
            return String(format: "0x%04X = 0x%02X", entry.address, entry.value)
        case .ram:
            return entry.code.isEmpty ? String(format: "0x%04X = 0x%02X", entry.address, entry.value) : entry.code
        }
    }

    /// 按游戏名匹配到的现成码（已经加进来的不重复列）。
    private var matchedGameName: String {
        CheatPresetLibrary.guessGame(fileName: runtime.game.storedName) ?? runtime.game.storedName
    }

    private var availablePresets: [CheatPreset] {
        let added = Set(entries.map { $0.code })
        return CheatPresetLibrary.matchedPresets(fileName: runtime.game.storedName)
            .filter { !added.contains($0.code) }
    }

    private func presetRow(_ preset: CheatPreset) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(preset.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Text("\(preset.code) · \(preset.kindText)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
            }
            Spacer(minLength: 6)
            Button {
                addPreset(preset)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(.blue.opacity(0.7), in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var preview: CheatPatch? {
        if entryKind == .ram { return nil }
        if entryKind == .manual {
            var entry = CheatEntry(kind: .manual)
            entry.address = Int(manualAddress, radix: 16) ?? -1
            entry.value = Int(manualValue, radix: 16) ?? -1
            entry.hasCompare = hasCompare
            entry.compare = Int(manualCompare, radix: 16) ?? -1
            return try? GameGenie.patch(for: entry)
        }
        guard !draftCode.isEmpty else { return nil }
        return try? GameGenie.decode(draftCode)
    }

    private func addEntry() {
        errorText = nil
        var entry: CheatEntry

        if entryKind == .manual {
            guard let address = Int(manualAddress, radix: 16),
                  let value = Int(manualValue, radix: 16) else {
                errorText = "地址和数值要填十六进制，比如 8000 和 00"
                return
            }
            entry = CheatEntry(kind: .manual)
            entry.address = address
            entry.value = value
            entry.hasCompare = hasCompare
            entry.compare = Int(manualCompare, radix: 16) ?? 0
        } else if entryKind == .ram {
            entry = CheatEntry(kind: .ram)
            entry.code = draftCode.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                _ = try RAMCheat.writes(from: entry.code)
            } catch {
                errorText = error.localizedDescription
                return
            }
        } else {
            entry = CheatEntry(kind: .gameGenie)
            entry.code = draftCode.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if entry.kind != .ram {
            do {
                _ = try GameGenie.patch(for: entry)
            } catch {
                errorText = error.localizedDescription
                return
            }
        }

        entry.name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.enabled = true
        entries.append(entry)
        runtime.applyCheats(entries)

        draftCode = ""
        draftName = ""
        errorText = nil
    }

    private func addPreset(_ preset: CheatPreset) {
        guard !entries.contains(where: { $0.code == preset.code }) else { return }
        var entry = CheatEntry(kind: preset.kind)
        entry.code = preset.code
        entry.name = preset.note.isEmpty ? preset.name : "\(preset.name)：\(preset.note)"
        entry.enabled = true
        switch preset.kind {
        case .ram:
            guard (try? RAMCheat.writes(from: preset.code)) != nil else { return }
        case .manual, .gameGenie:
            guard (try? GameGenie.patch(for: entry)) != nil else { return }
        }
        entries.append(entry)
        runtime.applyCheats(entries)
    }

    private func toggle(_ entry: CheatEntry, enabled: Bool) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index].enabled = enabled
        runtime.applyCheats(entries)
    }

    private func remove(_ entry: CheatEntry) {
        entries.removeAll { $0.id == entry.id }
        runtime.applyCheats(entries)
    }
}

/// 内置码库：先选游戏，只显示这个游戏的码，点一下就能加进来。
struct CheatPresetSheet: View {
    let addedCodes: Set<String>
    let initialGame: String?
    let onPick: (CheatPreset) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedGame: String = ""

    private var games: [String] { CheatPresetLibrary.games }

    private var visiblePresets: [CheatPreset] {
        selectedGame.isEmpty ? CheatPresetLibrary.all : CheatPresetLibrary.presets(for: selectedGame)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("游戏", selection: $selectedGame) {
                        Text("全部游戏").tag("")
                        ForEach(games, id: \.self) { game in
                            Text(game).tag(game)
                        }
                    }
                    .pickerStyle(.menu)
                } footer: {
                    Text("每个游戏的金手指不一样，先挑你要玩的游戏，再点右边的加号。")
                }

                Section {
                    ForEach(visiblePresets) { preset in
                        Button {
                            onPick(preset)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(preset.name)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(.primary)
                                    Text("\(preset.code) · \(preset.note)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if addedCodes.contains(preset.code) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                } else {
                                    Image(systemName: "plus.circle")
                                        .foregroundStyle(.blue)
                                }
                            }
                        }
                    }
                } header: {
                    Text(selectedGame.isEmpty ? "全部" : selectedGame)
                }

                Section {
                    Text("码库只放我核对过的经典码。你要的游戏没在里面，把码发我，我加进去，以后就只剩开关了。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("内置码库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear {
                if selectedGame.isEmpty, let initialGame {
                    selectedGame = initialGame
                }
            }
        }
    }
}

// MARK: - 摇杆与按键面板

struct LayoutPanelView: View {
    @Binding var settings: AppSettings
    @ObservedObject var runtime: GameRuntime
    let onChange: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var selected: PadElement?
    @State private var dragOrigin: PadPlacement?
    @State private var showCombos = false
    @State private var collapsed = false
    @State private var comboDragOrigin: [UUID: CGPoint] = [:]

    private var layout: PadLayout {
        get { settings.layout }
        nonmutating set { settings.layout = newValue }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black.opacity(0.82).ignoresSafeArea()

                editLayer(canvas: proxy.size)

                VStack(spacing: 0) {
                    topBar
                    adjustmentCard
                    Spacer()
                    Text("调节条放上面了，下面的按键都能直接拖着调")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                        .padding(.bottom, 8)
                        .allowsHitTesting(false)
                }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showCombos) {
            ComboEditorView(settings: $settings) { onChange() }
        }
    }

    // MARK: 顶部工具条

    private var topBar: some View {
        HStack(spacing: 8) {
            Button("完成") { dismiss() }
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.orange.opacity(0.8), in: Capsule())

            Button("恢复默认") {
                settings.layout.resetToDefaults()
                selected = nil
                onChange()
            }
            .font(.system(size: 13))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.white.opacity(0.14), in: Capsule())

            Button(settings.layout.dpadStyle == .cross ? "切换摇杆" : "切换十字键") {
                settings.layout.dpadStyle = settings.layout.dpadStyle == .cross ? .stick : .cross
                onChange()
            }
            .font(.system(size: 13))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.white.opacity(0.14), in: Capsule())

            Button("组合键") { showCombos = true }
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.white.opacity(0.14), in: Capsule())

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }

    // MARK: 编辑层

    private func editLayer(canvas: CGSize) -> some View {
        ZStack {
            ForEach(PadElement.allCases) { element in
                if settings.layout.isVisible(element) {
                    control(element, canvas: canvas)
                }
            }
            ForEach(settings.layout.combos) { combo in
                if combo.visible {
                    comboControl(combo, canvas: canvas)
                }
            }
        }
    }

    private func control(_ element: PadElement, canvas: CGSize) -> some View {
        let placement = layout.placement(for: element)
        let base = PadMetrics.baseSize(element)
        let width = base.width * placement.scale * layout.globalScale
        let height = base.height * placement.scale * layout.globalScale
        let isSelected = selected == element

        return ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(.white.opacity(isSelected ? 0.22 : 0.10))
            Text(element.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
            if isSelected {
                SelectionBrackets()
            }
        }
        .frame(width: width, height: height)
        .position(x: canvas.width * placement.x, y: canvas.height * placement.y)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if dragOrigin == nil {
                        dragOrigin = placement
                        selected = element
                    }
                    guard let origin = dragOrigin else { return }
                    var updated = origin
                    updated.x = origin.x + value.translation.width / canvas.width
                    updated.y = origin.y + value.translation.height / canvas.height
                    layout.setPlacement(updated, for: element)
                }
                .onEnded { _ in
                    dragOrigin = nil
                    onChange()
                }
        )
    }

    private func comboControl(_ combo: ComboConfig, canvas: CGSize) -> some View {
        let width = 78.0 * combo.scale * layout.globalScale
        let height = 42.0 * combo.scale * layout.globalScale

        return ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(.white.opacity(0.12))
            Text(combo.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
        }
        .frame(width: width, height: height)
        .position(x: canvas.width * combo.x, y: canvas.height * combo.y)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard let index = settings.layout.combos.firstIndex(where: { $0.id == combo.id }) else { return }
                    // 按下时只记一次起点，后面都用“起点 + 位移”，否则每帧叠加会飘着跑。
                    let origin = comboDragOrigin[combo.id] ?? CGPoint(x: combo.x, y: combo.y)
                    if comboDragOrigin[combo.id] == nil {
                        comboDragOrigin[combo.id] = origin
                    }
                    var updated = settings.layout.combos[index]
                    updated.x = min(max(origin.x + value.translation.width / canvas.width, 0.02), 0.98)
                    updated.y = min(max(origin.y + value.translation.height / canvas.height, 0.02), 0.98)
                    settings.layout.combos[index] = updated
                    selected = nil
                }
                .onEnded { _ in
                    comboDragOrigin[combo.id] = nil
                    onChange()
                }
        )
    }

    // MARK: 顶部调节卡

    /// 调节卡固定在顶部：底部整片留给按键，屏幕最下面的键也能拖。
    private var adjustmentCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if let current = selected {
                    Text("已选中：\(current.title)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    Button("取消") { self.selected = nil }
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.7))
                    Button("隐藏") {
                        var placement = layout.placement(for: current)
                        placement.visible = false
                        layout.setPlacement(placement, for: current)
                        self.selected = nil
                        onChange()
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
                } else {
                    Text("点一下按键单独调，不选则调整体")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.75))
                }

                Spacer()

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        collapsed.toggle()
                    }
                } label: {
                    Image(systemName: collapsed ? "chevron.down.circle.fill" : "chevron.up.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .buttonStyle(.plain)
            }

            if !collapsed {
                if let current = selected, current == .a || current == .b || current == .turboA || current == .turboB {
                    HStack(spacing: 12) {
                        Text("「\(current.title)」")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.8))
                        Picker("这个键", selection: Binding(
                            get: { layout.isTurbo(current) },
                            set: { newValue in
                                layout.setTurbo(newValue, for: current)
                                onChange()
                            }
                        )) {
                            Text("单发").tag(false)
                            Text("连发").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 170)
                        Text(layout.isTurbo(current) ? "按住不停发" : "按一下发一次")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.5))
                        Spacer()
                    }
                }

                if let current = selected {
                    sliderRow(
                        title: "这个键大小",
                        value: Binding(
                            get: { layout.placement(for: current).scale },
                            set: { newValue in
                                var placement = layout.placement(for: current)
                                placement.scale = newValue
                                layout.setPlacement(placement, for: current)
                            }
                        ),
                        range: 0.5...1.8
                    )
                } else {
                    sliderRow(
                        title: "整体大小",
                        value: Binding(
                            get: { layout.globalScale },
                            set: { settings.layout.globalScale = $0 }
                        ),
                        range: 0.7...1.5
                    )
                }

                sliderRow(
                    title: "透明度",
                    value: Binding(
                        get: { layout.opacity },
                        set: { settings.layout.opacity = $0 }
                    ),
                    range: 0.2...1.0
                )

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        toggleChip("连发键", isOn: layout.showTurbo) {
                            settings.layout.showTurbo.toggle()
                            onChange()
                        }
                        toggleChip("选择/开始", isOn: layout.showSelectStart) {
                            settings.layout.showSelectStart.toggle()
                            onChange()
                        }
                        toggleChip("快进", isOn: layout.showFast) {
                            settings.layout.showFast.toggle()
                            onChange()
                        }
                        menuChip
                        fastRateChip
                    }
                }
            }
        }
        .padding(14)
        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .onDisappear { onChange() }
    }

    private var fastRateChip: some View {
        Menu {
            ForEach(FastRate.allCases) { rate in
                Button(rate.title) {
                    settings.layout.fastRate = rate
                    onChange()
                }
            }
        } label: {
            Text("快进：\(layout.fastRate.title)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.white.opacity(0.14), in: Capsule())
        }
    }

    private var menuChip: some View {
        Menu {
            ForEach(TurboRate.allCases) { rate in
                Button(rate.title) {
                    settings.layout.turboRate = rate
                    onChange()
                }
            }
        } label: {
            Text("连发：\(layout.turboRate.title)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.white.opacity(0.14), in: Capsule())
        }
    }

    private func sliderRow(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>
    ) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 92, alignment: .leading)
            Slider(value: value, in: range)
                .tint(.blue)
            Text(String(format: "%.0f%%", normalized(value.wrappedValue, in: range) * 100))
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 44, alignment: .trailing)
        }
    }

    private func normalized(_ value: Double, in range: ClosedRange<Double>) -> Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return (value - range.lowerBound) / span
    }

    private func toggleChip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("\(title) \(isOn ? "开" : "关")")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isOn ? .white : .white.opacity(0.5))
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(.white.opacity(isOn ? 0.18 : 0.08), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// 选中框（模仿参考图里的四角括号）。
struct SelectionBrackets: View {
    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let arm: CGFloat = min(14, min(width, height) * 0.28)
            let line: CGFloat = 2

            Path { path in
                path.move(to: CGPoint(x: 0, y: arm))
                path.addLine(to: CGPoint(x: 0, y: 0))
                path.addLine(to: CGPoint(x: arm, y: 0))

                path.move(to: CGPoint(x: width - arm, y: 0))
                path.addLine(to: CGPoint(x: width, y: 0))
                path.addLine(to: CGPoint(x: width, y: arm))

                path.move(to: CGPoint(x: width, y: height - arm))
                path.addLine(to: CGPoint(x: width, y: height))
                path.addLine(to: CGPoint(x: width - arm, y: height))

                path.move(to: CGPoint(x: arm, y: height))
                path.addLine(to: CGPoint(x: 0, y: height))
                path.addLine(to: CGPoint(x: 0, y: height - arm))
            }
            .stroke(.white, lineWidth: line)
        }
    }
}

// MARK: - 组合键编辑

struct ComboEditorView: View {
    @Binding var settings: AppSettings
    let onChange: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        PanelShell(title: "组合键", onClose: { dismiss() }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("一个组合键可以同时按下一个或多个键，最多 3 个；下面还能选它是单发还是连发。")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))

                    ForEach(settings.layout.combos) { combo in
                        comboCard(combo)
                    }

                    if settings.layout.combos.count < 3 {
                        Button {
                            addCombo()
                        } label: {
                            Label("添加组合键", systemImage: "plus")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(.blue.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }

                    Spacer(minLength: 12)
                }
                .padding(18)
            }
        }
    }

    private func comboCard(_ combo: ComboConfig) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("名字", text: Binding(
                    get: { combo.name },
                    set: { newValue in
                        update(combo.id) { $0.name = newValue }
                    }
                ))
                .textFieldStyle(.roundedBorder)

                Button {
                    remove(combo.id)
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: 34, height: 34)
                        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                ForEach(PadKey.allCases) { key in
                    keyChip(key, combo: combo)
                }
            }

            HStack(spacing: 12) {
                Text("这个组合")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.75))
                Picker("这个组合", selection: Binding(
                    get: { combo.turbo },
                    set: { newValue in
                        update(combo.id) { $0.turbo = newValue }
                    }
                )) {
                    Text("单发").tag(false)
                    Text("连发").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 170)
                Text(combo.turbo ? "按住不停发" : "按一下发一次")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                Spacer()
            }
        }
        .padding(12)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }

    private func keyChip(_ key: PadKey, combo: ComboConfig) -> some View {
        let selected = combo.keys.contains(key)
        return Button {
            update(combo.id) { config in
                if selected {
                    config.keys.removeAll { $0 == key }
                } else {
                    config.keys.append(key)
                }
            }
        } label: {
            Text(key.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(selected ? .white : .white.opacity(0.55))
                .frame(width: 30, height: 30)
                .background(
                    Circle().fill(selected ? Color.blue.opacity(0.75) : Color.white.opacity(0.1))
                )
        }
        .buttonStyle(.plain)
    }

    private func addCombo() {
        let index = settings.layout.combos.count + 1
        settings.layout.combos.append(ComboConfig(name: "组合\(index)"))
        onChange()
    }

    private func remove(_ id: UUID) {
        settings.layout.combos.removeAll { $0.id == id }
        onChange()
    }

    private func update(_ id: UUID, mutate: (inout ComboConfig) -> Void) {
        guard let index = settings.layout.combos.firstIndex(where: { $0.id == id }) else { return }
        mutate(&settings.layout.combos[index])
        onChange()
    }
}

// MARK: - 存档面板

struct SaveSlotsPanelView: View {
    @ObservedObject var runtime: GameRuntime

    @Environment(\.dismiss) private var dismiss
    @State private var refreshToken = 0

    var body: some View {
        PanelShell(title: "存档", onClose: { dismiss() }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("存档记录的是从开机到现在的按键操作，读档时会重放一遍。时间越久，读档越慢。")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))

                    row(slot: SaveStateStore.autoSlot, title: "自动存档位")
                    ForEach(1...SaveStateStore.manualSlotCount, id: \.self) { index in
                        row(slot: index, title: "\(index) 号存档位")
                    }

                    Spacer(minLength: 8)
                }
                .padding(18)
                .id(refreshToken)
            }
        }
    }

    private func row(slot: Int, title: String) -> some View {
        let info = runtime.slotInfo(slot: slot)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Text(info.occupied ? "\(info.dateText) · 已玩 \(info.framesText)" : "空")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer()

            Button("存档") {
                runtime.quickSave(slot: slot)
                refreshToken += 1
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.blue.opacity(0.65), in: RoundedRectangle(cornerRadius: 9))

            Button("读档") {
                runtime.load(slot: slot)
                dismiss()
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(info.occupied ? .white : .white.opacity(0.4))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.white.opacity(info.occupied ? 0.16 : 0.07), in: RoundedRectangle(cornerRadius: 9))
            .disabled(!info.occupied)

            if info.occupied {
                Button {
                    runtime.delete(slot: slot)
                    refreshToken += 1
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 32, height: 32)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
    }
}
