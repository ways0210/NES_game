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
    @State private var showSearch = false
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

                    Text("诊断构建：1.1 (2)")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(.cyan)
                    Text(runtime.gameGenieRecognitionStatus)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))

                    if let version = runtime.recognizedGameGenieVersion {
                        Label("已精确识别：\(version)", systemImage: "checkmark.seal.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("当前 ROM 未匹配到预设版本，不会猜测或显示其他版本的码。")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.55))
                            if let identity = runtime.romIdentitySummary {
                                Text(identity)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.4))
                                    .textSelection(.enabled)
                            }
                        }
                    }

                    if entries.isEmpty {
                        Text("还没有金手指。点「内存搜索」自己在游戏里找（像八门神器那样），也能手动加现成的码。")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.6))
                            .padding(.vertical, 6)
                    } else {
                        ForEach(entries) { entry in
                            row(entry)
                        }
                    }

                    HStack(spacing: 10) {
                        actionButton("内存搜索", icon: "magnifyingglass") {
                            showSearch = true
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

                    Text("⚠️ 内存码开关立即生效；Game Genie 码会重新加载游戏。搜索时先把游戏暂停，数值才对得上。")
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
        .sheet(isPresented: $showSearch) {
            RAMSearchSheet(runtime: runtime) { address, value, width in
                lockAddress(address, value: value, width: width)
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

    /// 搜索到的地址直接锁住：加一条内存码并开启。
    private func lockAddress(_ address: UInt16, value: Int, width: Int) {
        var entry = CheatEntry(kind: .ram)
        entry.code = MemoryScanner.lockCode(address: address, value: value, width: width)
        entry.name = String(format: "锁定 0x%04X = %d", Int(address), value)
        entry.enabled = true
        guard (try? RAMCheat.writes(from: entry.code)) != nil else { return }
        guard !entries.contains(where: { $0.code == entry.code }) else { return }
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

/// 内存搜索：像八门神器那样，先搜数值，改变数值后再收窄，最后把地址锁住。
/// 内存搜索：像八门神器那样，先搜数值，改变数值后再收窄，最后把地址锁住。
struct RAMSearchSheet: View {
    @ObservedObject var runtime: GameRuntime
    let onLock: (UInt16, Int, Int) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var width = 1
    @State private var valueText = ""
    @State private var scanner = MemoryScanner()
    @State private var ram: [UInt8] = []
    @State private var scanned = false
    @State private var busy = false
    @State private var notice: String?
    @State private var lockedText: String?

    private var candidates: [UInt16] { scanner.candidates }

    private var parsedValue: Int? {
        let text = valueText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        if text.lowercased().hasPrefix("0x") {
            return Int(text.dropFirst(2), radix: 16)
        }
        return Int(text)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("类型", selection: $width) {
                        Text("单字节 0-255").tag(1)
                        Text("双字节 0-65535").tag(2)
                    }
                    .pickerStyle(.segmented)

                    TextField("游戏里看到的数值，例如 3", text: $valueText)
                        .keyboardType(.numbersAndPunctuation)

                    HStack(spacing: 8) {
                        button("首次搜索", tint: .orange) { firstSearch() }
                        button("再次搜索", tint: .blue) { narrowEqual() }
                        button("清空", tint: .gray) { clearSearch() }
                    }
                } header: {
                    Text("1. 搜数值")
                } footer: {
                    Text("先把游戏暂停，看清楚命数/血量是多少再搜。搜完回游戏让数值变化，再点下面的条件。")
                }

                Section {
                    HStack(spacing: 8) {
                        button("变了", tint: .green) { narrow(.changed) }
                        button("没变", tint: .green) { narrow(.unchanged) }
                        button("变大", tint: .teal) { narrow(.increased) }
                        button("变小", tint: .teal) { narrow(.decreased) }
                    }
                } header: {
                    Text("2. 数值怎么变化了")
                }

                Section {
                    if let notice {
                        Text(notice)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    if let lockedText {
                        Text(lockedText)
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                    if !scanned {
                        Text("还没有搜索过。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("还剩 \(candidates.count) 个地址")
                            .font(.system(size: 14, weight: .semibold))
                        if candidates.isEmpty {
                            Text("没剩下候选了，点「清空」重新搜一次。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(Array(candidates.prefix(80)), id: \.self) { address in
                                resultRow(address)
                            }
                            if candidates.count > 80 {
                                Text("只显示前 80 个，接着收窄几次就剩几个了。")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("3. 点一下就把地址锁住")
                }

                Section {
                    Text("锁住之后会出现在金手指列表里，开关一关就恢复。地址锁的是这个游戏的当前进度，退出游戏不会自己找回。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("内存搜索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
            .onChange(of: width) { _, _ in
                clearSearch()
            }
            .disabled(busy)
            .overlay {
                if busy {
                    ProgressView()
                        .padding(20)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private func resultRow(_ address: UInt16) -> some View {
        let value = scanner.currentValue(at: address, in: ram)
        return Button {
            onLock(address, value, width)
            lockedText = String(format: "已加进金手指：0x%04X = %d", Int(address), value)
        } label: {
            HStack {
                Text(String(format: "0x%04X", Int(address)))
                    .font(.system(size: 14, design: .monospaced))
                Spacer()
                Text("= \(value)")
                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                Image(systemName: "lock.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.blue)
            }
        }
    }

    private func button(_ title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(tint.opacity(0.75), in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }

    // MARK: 搜索动作

    private func firstSearch() {
        guard let value = parsedValue else {
            notice = "先填游戏里看到的数值"
            return
        }
        busy = true
        notice = nil
        lockedText = nil
        Task {
            let snapshot = await runtime.ramSnapshot()
            await MainActor.run {
                busy = false
                guard let snapshot, !snapshot.isEmpty else {
                    notice = "读不到内存，先让游戏跑起来"
                    return
                }
                scanner = MemoryScanner(width: width)
                scanner.reset(with: snapshot)
                scanner.filter(.equal(value), ram: snapshot)
                ram = snapshot
                scanned = true
                if candidates.isEmpty {
                    notice = "一个地址都没对上，换个类型（单字节/双字节）再试"
                }
            }
        }
    }

    private func narrowEqual() {
        guard let value = parsedValue else {
            notice = "先填现在的数值"
            return
        }
        narrow(.equal(value))
    }

    private func narrow(_ mode: RAMScanMode) {
        guard scanned else {
            notice = "先做一次「首次搜索」"
            return
        }
        busy = true
        notice = nil
        Task {
            let snapshot = await runtime.ramSnapshot()
            await MainActor.run {
                busy = false
                guard let snapshot, !snapshot.isEmpty else {
                    notice = "读不到内存"
                    return
                }
                let left = scanner.filter(mode, ram: snapshot)
                ram = snapshot
                if left == 0 {
                    notice = "没剩下候选了，点「清空」重新搜一次"
                }
            }
        }
    }

    private func clearSearch() {
        scanner = MemoryScanner(width: width)
        ram = []
        scanned = false
        notice = nil
        lockedText = nil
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
    /// 隐藏顶部工具条和调节卡，整块屏幕都能拖（按键被压在工具条下面时用）。
    @State private var chromeHidden = false

    private var layout: PadLayout {
        get { settings.layout }
        nonmutating set { settings.layout = newValue }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                // 使用当前游戏最后一帧作为底图；面板打开时游戏暂停，画面保持稳定。
                ScreenSurface(
                    image: runtime.frame,
                    mode: settings.screenMode,
                    smooth: settings.smoothPixels,
                    isLoading: runtime.isLoading
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)

                editLayer(canvas: proxy.size)

                if chromeHidden {
                    VStack {
                        HStack {
                            Spacer()
                            Button {
                                withAnimation(.easeInOut(duration: 0.18)) { chromeHidden = false }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "slider.horizontal.3")
                                    Text("显示工具条")
                                }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(.black.opacity(0.55), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                        Text("工具条已隐藏，任何按键都能直接拖着调")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.4))
                            .padding(.bottom, 8)
                            .allowsHitTesting(false)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                } else {
                    VStack(spacing: 0) {
                        topBar
                        adjustmentCard
                        Spacer()
                        Text("拖不动的按键，先点右上「隐藏」把工具条收起来，再拖")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.45))
                            .padding(.bottom, 8)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showCombos) {
            ComboEditorView(settings: $settings) { onChange() }
        }
        .onAppear { moveCombosOutOfChrome() }
    }

    /// 组合键以前默认生成在屏幕上方，被工具条压住就拖不出来；打开面板时先把它们挪到空位。
    private func moveCombosOutOfChrome() {
        var changed = false
        for index in settings.layout.combos.indices where settings.layout.combos[index].y < 0.42 {
            settings.layout.combos[index].y = min(0.5 + Double(index) * 0.12, 0.9)
            changed = true
        }
        if changed { onChange() }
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

            Button {
                withAnimation(.easeInOut(duration: 0.18)) { chromeHidden = true }
            } label: {
                Label("隐藏", systemImage: "eye.slash")
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.white.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)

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
        var combo = ComboConfig(name: "组合\(index)")
        // 新建的组合键放在屏幕中下部并逐个错开，别堆到顶部工具条底下拖不出来。
        let step = Double(settings.layout.combos.count % 4)
        combo.x = min(0.42 + step * 0.06, 0.9)
        combo.y = min(0.52 + step * 0.12, 0.9)
        settings.layout.combos.append(combo)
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
