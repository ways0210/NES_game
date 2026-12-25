import SwiftUI
import UIKit
import CoreGraphics
import SwiftNES

// MARK: - 模拟器运行时

/// 在独立 actor 上跑 NES 内核，帧循环不阻塞界面。
actor NESGameRunner {
    private let emulator = NES()
    private var loopTask: Task<Void, Never>?
    private var romBytes: [UInt8] = []
    private var inputLog: [UInt8] = []
    private var pendingButtons: UInt8 = 0
    private var isPaused = false
    private var isFastForward = false

    /// 载入 ROM（每次都会重置内核与帧日志）。
    func load(romBytes bytes: [UInt8]) throws {
        let cartridge = try NES.Cartridge(bytes: bytes)
        self.romBytes = bytes
        emulator.load(cartridge: cartridge)
        inputLog.removeAll(keepingCapacity: true)
        pendingButtons = 0
        isPaused = false
        isFastForward = false
    }

    func setButtons(_ raw: UInt8) {
        pendingButtons = raw
    }

    func setPaused(_ value: Bool) {
        isPaused = value
    }

    func setFastForward(_ value: Bool) {
        isFastForward = value
    }

    /// 当前累计的按键日志（每帧 1 字节）。
    func snapshotLog() -> [UInt8] {
        inputLog
    }

    /// 回放一段按键日志，把内核恢复到存档瞬间。
    func replay(log: [UInt8], progress: @escaping @MainActor (Double) -> Void) async throws {
        guard !romBytes.isEmpty else { return }
        let cartridge = try NES.Cartridge(bytes: romBytes)
        emulator.load(cartridge: cartridge)
        inputLog.removeAll(keepingCapacity: true)
        isPaused = false

        let total = max(1, log.count)
        var index = 0
        for raw in log {
            try Task.checkCancellation()
            pendingButtons = raw
            emulator.setInputs(playerOne: NES.Controller.Button(rawValue: raw))
            _ = try emulator.stepFrame()
            inputLog.append(raw)
            index += 1
            if index % 240 == 0 {
                await progress(Double(index) / Double(total))
            }
        }
        await progress(1.0)
    }

    func start() throws -> AsyncThrowingStream<NES.PPU.Frame, Error> {
        if loopTask != nil {
            throw NESGameError.alreadyRunning
        }

        let (stream, continuation) = AsyncThrowingStream<NES.PPU.Frame, Error>.makeStream(
            bufferingPolicy: .bufferingNewest(1)
        )

        loopTask = Task { await self.runLoop(continuation: continuation) }

        continuation.onTermination = { _ in
            Task { await self.stop() }
        }

        return stream
    }

    func stop() async {
        guard let task = loopTask else { return }
        task.cancel()
        loopTask = nil
        await task.value
    }

    // MARK: 帧循环

    private func runLoop(continuation: AsyncThrowingStream<NES.PPU.Frame, Error>.Continuation) async {
        let clock = ContinuousClock()
        let frameDuration = Duration.seconds(1.0 / 60.0)
        var deadline = clock.now

        do {
            while !Task.isCancelled {
                if isPaused {
                    try await clock.sleep(for: .milliseconds(40))
                    deadline = clock.now
                    continue
                }

                emulator.setInputs(playerOne: NES.Controller.Button(rawValue: pendingButtons))
                let frame = try emulator.stepFrame()

                // 快进同样要记日志，否则存档回放到这一段进度就对不上了。
                if inputLog.count < 3_600_000 {
                    inputLog.append(pendingButtons)
                }

                if isFastForward {
                    await Task.yield()
                    continue
                }

                continuation.yield(frame)

                deadline = deadline.advanced(by: frameDuration)
                let now = clock.now
                if now < deadline {
                    try await clock.sleep(until: deadline, tolerance: .milliseconds(2))
                } else {
                    deadline = now
                    await Task.yield()
                }
            }
            continuation.finish()
        } catch is CancellationError {
            continuation.finish()
        } catch {
            continuation.finish(throwing: error)
        }

        loopTask = nil
    }
}

enum NESGameError: LocalizedError {
    case alreadyRunning
    case emptyROM

    var errorDescription: String? {
        switch self {
        case .alreadyRunning: return "游戏已经在运行了"
        case .emptyROM: return "ROM 文件读不出来"
        }
    }
}

// MARK: - 运行状态

@MainActor
final class GameRuntime: ObservableObject {
    @Published var frame: CGImage?
    @Published var errorMessage: String?
    @Published var statusMessage: String?
    @Published var isLoading = true
    @Published var isLoadingSave = false
    @Published var saveProgress: Double = 0
    @Published var isPaused = false
    @Published var isFastForward = false
    @Published var cheats: [CheatEntry] = []
    @Published var autoSaveAvailable = false

    let game: LocalGame
    let romURL: URL

    private let runner = NESGameRunner()
    private var romBytes: [UInt8] = []
    private var patchedBytes: [UInt8] = []
    private var playTask: Task<Void, Never>?
    private var ticker: Task<Void, Never>?
    private var autoSaveTask: Task<Void, Never>?

    private var heldMask: UInt8 = 0
    private var turboMask: UInt8 = 0
    private var comboMask: UInt8 = 0
    private var lastPushedMask: UInt8 = 0
    private var turboTick = 0

    init(game: LocalGame, romURL: URL) {
        self.game = game
        self.romURL = romURL
    }

    var hasPatchedROM: Bool {
        !patchedBytes.isEmpty
    }

    // MARK: 生命周期

    func begin() {
        guard romBytes.isEmpty else { return }
        guard let data = try? Data(contentsOf: romURL) else {
            errorMessage = "ROM 文件读不出来，可能被删掉了"
            isLoading = false
            return
        }
        romBytes = [UInt8](data)
        guard romBytes.count >= 16 else {
            errorMessage = "这不是有效的 NES 文件"
            isLoading = false
            return
        }

        rebuildPatchedROM()
        cheats = CheatStore.shared.cheats(for: game.storedName)
        autoSaveAvailable = SaveStateStore.shared.info(key: game.storedName, slot: SaveStateStore.autoSlot).occupied

        startTicker()
        startAutoSaveLoop()

        let settings = SettingsStore.shared.settings
        if settings.launchAction == .resume,
           let log = SaveStateStore.shared.load(
               key: game.storedName,
               slot: SaveStateStore.autoSlot,
               romHash: SaveCodec.hash(patchedBytes)
           ),
           !log.isEmpty {
            loadLog(log)
        } else {
            startStreaming()
        }
    }

    func shutdown() {
        ticker?.cancel()
        ticker = nil
        autoSaveTask?.cancel()
        autoSaveTask = nil
        playTask?.cancel()
        playTask = nil
        Task { await runner.stop() }
    }

    private func rebuildPatchedROM() {
        let patches = CheatStore.shared.patches(for: game.storedName)
        if patches.isEmpty {
            patchedBytes = romBytes
        } else {
            patchedBytes = ROMPatcher.apply(patches, to: romBytes).rom
        }
    }

    private func startStreaming() {
        playTask?.cancel()
        playTask = nil
        let bytes = patchedBytes
        playTask = Task { [weak self] in
            guard let self else { return }
            do {
                await self.runner.stop()
                try await self.runner.load(romBytes: bytes)
                let stream = try await self.runner.start()
                self.isLoading = false
                for try await next in stream {
                    if Task.isCancelled { break }
                    self.frame = Self.makeImage(next)
                }
            } catch {
                self.isLoading = false
                if !Task.isCancelled {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func loadLog(_ log: [UInt8]) {
        isLoading = true
        isLoadingSave = true
        saveProgress = 0
        playTask?.cancel()
        playTask = nil

        Task { [weak self] in
            guard let self else { return }
            await self.runner.stop()
            do {
                try await self.runner.load(romBytes: self.patchedBytes)
                try await self.runner.replay(log: log) { value in
                    self.saveProgress = value
                }
                self.isLoadingSave = false
                self.isLoading = false
                self.startStreamingAfterReplay()
            } catch is CancellationError {
                self.isLoadingSave = false
                self.startStreaming()
            } catch {
                self.isLoadingSave = false
                self.isLoading = false
                self.errorMessage = "读档失败：\(error.localizedDescription)"
            }
        }
    }

    /// 回放完成后直接从当前状态继续跑，不重新载入 ROM。
    private func startStreamingAfterReplay() {
        playTask?.cancel()
        playTask = Task { [weak self] in
            guard let self else { return }
            do {
                let stream = try await self.runner.start()
                for try await next in stream {
                    if Task.isCancelled { break }
                    self.frame = Self.makeImage(next)
                }
            } catch {
                if !Task.isCancelled {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func restart() {
        frame = nil
        isLoading = true
        heldMask = 0
        turboMask = 0
        comboMask = 0
        lastPushedMask = 0
        rebuildPatchedROM()
        startStreaming()
    }

    // MARK: 输入

    func press(_ key: PadKey) {
        heldMask |= key.mask
        pushButtons()
    }

    func release(_ key: PadKey) {
        heldMask &= ~key.mask
        pushButtons()
    }

    func pressTurbo(_ key: PadKey) {
        turboMask |= key.mask
    }

    func releaseTurbo(_ key: PadKey) {
        turboMask &= ~key.mask
    }

    func setComboMask(_ mask: UInt8) {
        comboMask = mask
    }

    func releaseAllKeys() {
        heldMask = 0
        turboMask = 0
        comboMask = 0
        lastPushedMask = 0
        pushButtons()
    }

    private func pushButtons() {
        let mask = heldMask | comboMask
        lastPushedMask = mask
        Task { await runner.setButtons(mask) }
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            var counter = 0
            while !Task.isCancelled {
                guard let self else { return }
                counter += 1
                let rate = SettingsStore.shared.settings.layout.turboRate.perSecond
                let period = max(2, Int((60.0 / rate).rounded()))
                let onPhase = counter % period < max(1, period / 2)
                let turbo = onPhase ? self.turboMask : 0
                let mask = self.heldMask | turbo | self.comboMask
                if mask != self.lastPushedMask {
                    self.lastPushedMask = mask
                    let value = mask
                    Task { await self.runner.setButtons(value) }
                }
                try? await Task.sleep(nanoseconds: 16_666_667)
            }
        }
    }

    // MARK: 暂停 / 快进

    func togglePause() {
        isPaused.toggle()
        releaseAllKeys()
        let value = isPaused
        Task { await runner.setPaused(value) }
    }

    func setPaused(_ value: Bool) {
        guard isPaused != value else { return }
        isPaused = value
        releaseAllKeys()
        Task { await runner.setPaused(value) }
    }

    func setFastForward(_ value: Bool) {
        guard isFastForward != value else { return }
        isFastForward = value
        Task { await runner.setFastForward(value) }
    }

    // MARK: 存档

    func quickSave(slot: Int) {
        Task { [weak self] in
            guard let self else { return }
            let log = await self.runner.snapshotLog()
            guard !log.isEmpty else {
                self.statusMessage = "刚开机还没得存，玩一下再存"
                return
            }
            let ok = SaveStateStore.shared.save(
                inputs: log,
                romHash: SaveCodec.hash(self.patchedBytes),
                key: self.game.storedName,
                slot: slot
            )
            self.autoSaveAvailable = SaveStateStore.shared.info(key: self.game.storedName, slot: SaveStateStore.autoSlot).occupied
            self.statusMessage = ok ? "已存档（\(slot) 号位）" : "存档失败，请重试"
        }
    }

    func manualSave(slot: Int) {
        quickSave(slot: slot)
    }

    func load(slot: Int) {
        guard let log = SaveStateStore.shared.load(
            key: game.storedName,
            slot: slot,
            romHash: SaveCodec.hash(patchedBytes)
        ) else {
            statusMessage = "这个存档位是空的，或者不是这个游戏的存档"
            return
        }
        guard !log.isEmpty else {
            statusMessage = "存档是空的"
            return
        }
        setPaused(false)
        loadLog(log)
    }

    func delete(slot: Int) {
        SaveStateStore.shared.delete(key: game.storedName, slot: slot)
        autoSaveAvailable = SaveStateStore.shared.info(key: game.storedName, slot: SaveStateStore.autoSlot).occupied
        statusMessage = "已删除 \(slot) 号位"
    }

    func slotInfo(slot: Int) -> SaveSlotInfo {
        SaveStateStore.shared.info(key: game.storedName, slot: slot)
    }

    private func startAutoSaveLoop() {
        autoSaveTask?.cancel()
        autoSaveTask = Task { [weak self] in
            while !Task.isCancelled {
                let settings = SettingsStore.shared.settings
                guard settings.autoSavePolicy == .interval else {
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    continue
                }
                let interval = max(15, settings.autoSaveInterval)
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                if !self.isLoading && !self.isLoadingSave {
                    self.quickSave(slot: SaveStateStore.autoSlot)
                }
            }
        }
    }

    /// 切到后台、退出前调用。
    func saveOnExitIfNeeded() {
        let settings = SettingsStore.shared.settings
        guard settings.autoSavePolicy != .off else { return }
        guard !isLoadingSave, !patchedBytes.isEmpty else { return }
        Task { [weak self] in
            guard let self else { return }
            let log = await self.runner.snapshotLog()
            guard !log.isEmpty else { return }
            SaveStateStore.shared.save(
                inputs: log,
                romHash: SaveCodec.hash(self.patchedBytes),
                key: self.game.storedName,
                slot: SaveStateStore.autoSlot
            )
            self.autoSaveAvailable = true
        }
    }

    // MARK: 金手指

    func reloadCheats() {
        cheats = CheatStore.shared.cheats(for: game.storedName)
        rebuildPatchedROM()
        restart()
    }

    func updateCheats(_ newValue: [CheatEntry], restart: Bool) {
        cheats = newValue
        CheatStore.shared.setCheats(newValue, for: game.storedName)
        if restart {
            rebuildPatchedROM()
            self.restart()
        }
    }

    // MARK: 截图

    func saveScreenshot() {
        guard let current = frame else {
            statusMessage = "画面还没出来"
            return
        }
        let image = UIImage(cgImage: current)
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        statusMessage = "截图已存到相册"
    }

    func clearStatus() {
        statusMessage = nil
    }

    func clearError() {
        errorMessage = nil
    }

    // MARK: 帧转换

    private static func makeImage(_ frame: NES.PPU.Frame) -> CGImage? {
        let pixels = frame.toARGB()
        let data = pixels.withUnsafeBufferPointer { Data(buffer: $0) }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            width: NES.PPU.Frame.width,
            height: NES.PPU.Frame.height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: NES.PPU.Frame.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(
                rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
                    | CGBitmapInfo.byteOrder32Little.rawValue
            ),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }
}

// MARK: - 面板类型

enum GamePanel: String, Identifiable {
    case screen, cheats, layout, saves

    var id: String { rawValue }

    var title: String {
        switch self {
        case .screen: return "画面"
        case .cheats: return "金手指"
        case .layout: return "摇杆与按键"
        case .saves: return "存档"
        }
    }
}

// MARK: - 游戏界面

struct GameScreenView: View {
    let game: LocalGame
    let romURL: URL

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var runtime: GameRuntime
    @State private var settings: AppSettings
    @State private var showsTools = false
    @State private var activePanel: GamePanel?
    @State private var toast: String?

    init(game: LocalGame, romURL: URL) {
        self.game = game
        self.romURL = romURL
        _runtime = StateObject(wrappedValue: GameRuntime(game: game, romURL: romURL))
        _settings = State(initialValue: SettingsStore.shared.settings)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            ScreenSurface(
                image: runtime.frame,
                mode: settings.screenMode,
                smooth: settings.smoothPixels,
                isLoading: runtime.isLoading
            )
            .ignoresSafeArea()

            PlayControls(
                runtime: runtime,
                layout: settings.layout,
                enabled: !showsTools && !runtime.isLoadingSave
            )
            .opacity(showsTools ? 0.25 : 1.0)

            cameraButton
            topRightControls
            pauseButton
            if showsTools {
                ToolsBar(
                    runtime: runtime,
                    onExit: {
                        runtime.saveOnExitIfNeeded()
                        runtime.shutdown()
                        dismiss()
                    },
                    onReload: {
                        showsTools = false
                        runtime.restart()
                    },
                    onPanel: { panel in
                        showsTools = false
                        activePanel = panel
                    }
                )
                .transition(.move(edge: .bottom))
            }
            if runtime.isLoadingSave {
                ReplayOverlay(progress: runtime.saveProgress)
            }
            if let message = toast {
                ToastView(text: message)
            }
        }
        .onAppear {
            runtime.begin()
        }
        .onDisappear {
            runtime.saveOnExitIfNeeded()
            runtime.shutdown()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                runtime.saveOnExitIfNeeded()
            }
        }
        .onChange(of: runtime.statusMessage) { _, newValue in
            guard let newValue else { return }
            showToast(newValue)
            runtime.clearStatus()
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .sheet(item: $activePanel) { panel in
            panelView(panel)
        }
        .onChange(of: activePanel) { _, newValue in
            if newValue == nil, !showsTools {
                runtime.setPaused(false)
            }
        }
        .alert("出错了", isPresented: Binding(
            get: { runtime.errorMessage != nil },
            set: { if !$0 { runtime.clearError() } }
        )) {
            Button("好", role: .cancel) { runtime.clearError() }
        } message: {
            Text(runtime.errorMessage ?? "")
        }
    }

    // MARK: 屏幕上的小按钮

    private var cameraButton: some View {
        VStack {
            HStack {
                Button {
                    runtime.saveScreenshot()
                } label: {
                    Image(systemName: "camera")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(.black.opacity(0.35), in: Circle())
                }
                Spacer()
            }
            Spacer()
        }
        .padding(.leading, 18)
        .padding(.top, 12)
    }

    private var topRightControls: some View {
        VStack {
            HStack {
                Spacer()
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        showsTools.toggle()
                    }
                    runtime.setPaused(showsTools)
                } label: {
                    Image(systemName: showsTools ? "xmark" : "slider.horizontal.3")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(.black.opacity(0.35), in: Circle())
                }
                .padding(.trailing, 18)
                .padding(.top, 12)
            }
            Spacer()
        }
    }

    private var pauseButton: some View {
        VStack {
            Spacer()
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    showsTools.toggle()
                }
                runtime.setPaused(showsTools)
            } label: {
                Image(systemName: showsTools ? "play.fill" : "pause.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 56, height: 26)
                    .background(.white.opacity(0.16), in: Capsule())
            }
            .padding(.bottom, 4)
        }
    }

    private func showToast(_ text: String) {
        withAnimation(.easeOut(duration: 0.15)) {
            toast = text
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            withAnimation(.easeIn(duration: 0.2)) {
                if toast == text { toast = nil }
            }
        }
    }

    // MARK: 面板

    @ViewBuilder
    private func panelView(_ panel: GamePanel) -> some View {
        switch panel {
        case .screen:
            ScreenPanelView(settings: $settings) { persistSettings() }
        case .cheats:
            CheatPanelView(runtime: runtime)
        case .layout:
            LayoutPanelView(settings: $settings, runtime: runtime) { persistSettings() }
        case .saves:
            SaveSlotsPanelView(runtime: runtime)
        }
    }

    private func persistSettings() {
        SettingsStore.shared.replace(with: settings)
    }
}

// MARK: - 画面

struct ScreenSurface: View {
    let image: CGImage?
    let mode: ScreenMode
    let smooth: Bool
    let isLoading: Bool

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black
                content(in: proxy.size)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    @ViewBuilder
    private func content(in size: CGSize) -> some View {
        if let image {
            let ratio: CGFloat? = mode.aspectRatio.map { CGFloat($0) }
            let contentMode: ContentMode = mode == .stretch ? .fill : .fit
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(smooth ? .high : .none)
                .aspectRatio(ratio, contentMode: contentMode)
                .frame(
                    maxWidth: size.width * CGFloat(mode.windowScale),
                    maxHeight: size.height * CGFloat(mode.windowScale)
                )
        } else if isLoading {
            ProgressView()
                .tint(.white)
        } else {
            Color.black
        }
    }
}

// MARK: - 虚拟手柄（游戏模式）

struct PlayControls: View {
    @ObservedObject var runtime: GameRuntime
    let layout: PadLayout
    let enabled: Bool

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if layout.isVisible(.dpad) {
                    dpadView(in: proxy.size)
                }
                if layout.isVisible(.a) {
                    actionButton(.a, color: Color(red: 0.85, green: 0.28, blue: 0.26), in: proxy.size)
                }
                if layout.isVisible(.b) {
                    actionButton(.b, color: Color(red: 0.20, green: 0.42, blue: 0.74), in: proxy.size)
                }
                if layout.isVisible(.turboA) {
                    turboButton(.turboA, in: proxy.size)
                }
                if layout.isVisible(.turboB) {
                    turboButton(.turboB, in: proxy.size)
                }
                if layout.isVisible(.select) {
                    pillButton(.select, in: proxy.size)
                }
                if layout.isVisible(.start) {
                    pillButton(.start, in: proxy.size)
                }
                if layout.isVisible(.fast) {
                    pillButton(.fast, in: proxy.size)
                }
                ForEach(layout.combos) { combo in
                    if combo.visible {
                        comboView(combo, in: proxy.size)
                    }
                }
            }
        }
        .allowsHitTesting(enabled)
    }

    // MARK: 方向键

    @ViewBuilder
    private func dpadView(in size: CGSize) -> some View {
        let placement = layout.placement(for: .dpad)
        let side = 168.0 * placement.scale * layout.globalScale

        Group {
            if layout.dpadStyle == .stick {
                StickPad(
                    opacity: layout.opacity,
                    onDirections: { mask in
                        applyDirections(mask)
                    }
                )
                .frame(width: side, height: side)
            } else {
                CrossPad(
                    cell: side / 3.0,
                    opacity: layout.opacity,
                    onPress: { key in press(key) },
                    onRelease: { key in release(key) }
                )
                .frame(width: side, height: side)
            }
        }
        .position(x: size.width * placement.x, y: size.height * placement.y)
    }

    private func applyDirections(_ mask: UInt8) {
        let directions: [PadKey] = [.up, .down, .left, .right]
        for key in directions {
            if mask & key.mask != 0 {
                runtime.press(key)
            } else {
                runtime.release(key)
            }
        }
    }

    // MARK: A / B

    @ViewBuilder
    private func actionButton(_ element: PadElement, color: Color, in size: CGSize) -> some View {
        let placement = layout.placement(for: element)
        let diameter = 76.0 * placement.scale * layout.globalScale
        let key: PadKey = element == .a ? .a : .b

        CircleButton(
            label: element == .a ? "A" : "B",
            color: color,
            opacity: layout.opacity,
            diameter: diameter,
            onPress: { press(key) },
            onRelease: { release(key) }
        )
        .position(x: size.width * placement.x, y: size.height * placement.y)
    }

    @ViewBuilder
    private func turboButton(_ element: PadElement, in size: CGSize) -> some View {
        let placement = layout.placement(for: element)
        let diameter = 58.0 * placement.scale * layout.globalScale
        let key: PadKey = element == .turboA ? .a : .b

        CircleButton(
            label: "连发",
            color: Color(red: 0.90, green: 0.55, blue: 0.20),
            opacity: layout.opacity * 0.85,
            diameter: diameter,
            fontSize: 12,
            onPress: { runtime.pressTurbo(key) },
            onRelease: { runtime.releaseTurbo(key) }
        )
        .position(x: size.width * placement.x, y: size.height * placement.y)
    }

    @ViewBuilder
    private func pillButton(_ element: PadElement, in size: CGSize) -> some View {
        let placement = layout.placement(for: element)
        let width = 68.0 * placement.scale * layout.globalScale
        let height = 38.0 * placement.scale * layout.globalScale
        let title = element == .select ? "选择" : (element == .start ? "开始" : "快进")

        PillButton(
            title: title,
            opacity: layout.opacity,
            width: width,
            height: height,
            onPress: {
                switch element {
                case .select: press(.select)
                case .start: press(.start)
                default: runtime.setFastForward(true)
                }
            },
            onRelease: {
                switch element {
                case .select: release(.select)
                case .start: release(.start)
                default: runtime.setFastForward(false)
                }
            }
        )
        .position(x: size.width * placement.x, y: size.height * placement.y)
    }

    @ViewBuilder
    private func comboView(_ combo: ComboConfig, in size: CGSize) -> some View {
        let width = 78.0 * combo.scale * layout.globalScale
        let height = 42.0 * combo.scale * layout.globalScale

        PillButton(
            title: combo.name,
            opacity: layout.opacity,
            width: width,
            height: height,
            onPress: { runtime.setComboMask(combo.mask) },
            onRelease: { runtime.setComboMask(0) }
        )
        .position(x: size.width * combo.x, y: size.height * combo.y)
    }

    private func press(_ key: PadKey) {
        if SettingsStore.shared.settings.hapticsEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        runtime.press(key)
    }

    private func release(_ key: PadKey) {
        runtime.release(key)
    }
}

// MARK: - 具体手柄零件

struct CircleButton: View {
    let label: String
    let color: Color
    let opacity: Double
    let diameter: Double
    var fontSize: Double = 22
    let onPress: () -> Void
    let onRelease: () -> Void

    var body: some View {
        Text(label)
            .font(.system(size: fontSize, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: diameter, height: diameter)
            .background(color.opacity(opacity), in: Circle())
            .overlay(Circle().stroke(.white.opacity(0.45), lineWidth: 2))
            .contentShape(Circle())
            .onLongPressGesture(minimumDuration: 0, maximumDistance: 80, pressing: { pressing in
                if pressing { onPress() } else { onRelease() }
            }, perform: {})
    }
}

struct PillButton: View {
    let title: String
    let opacity: Double
    let width: Double
    let height: Double
    let onPress: () -> Void
    let onRelease: () -> Void

    var body: some View {
        Text(title)
            .font(.system(size: max(11, height * 0.34), weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: width, height: height)
            .background(.white.opacity(opacity * 0.22), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.4), lineWidth: 1))
            .contentShape(Capsule())
            .onLongPressGesture(minimumDuration: 0, maximumDistance: 80, pressing: { pressing in
                if pressing { onPress() } else { onRelease() }
            }, perform: {})
    }
}

/// 十字方向键。
struct CrossPad: View {
    let cell: Double
    let opacity: Double
    let onPress: (PadKey) -> Void
    let onRelease: (PadKey) -> Void

    var body: some View {
        VStack(spacing: 0) {
            arrow("▲", key: .up)
            HStack(spacing: 0) {
                arrow("◀", key: .left)
                Circle()
                    .fill(.white.opacity(opacity * 0.12))
                    .frame(width: cell, height: cell)
                arrow("▶", key: .right)
            }
            arrow("▼", key: .down)
        }
        .background(
            RoundedRectangle(cornerRadius: cell * 0.9)
                .fill(.white.opacity(opacity * 0.10))
        )
    }

    private func arrow(_ text: String, key: PadKey) -> some View {
        Text(text)
            .font(.system(size: cell * 0.4, weight: .bold))
            .foregroundStyle(.white.opacity(0.9))
            .frame(width: cell, height: cell)
            .background(.white.opacity(opacity * 0.16))
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 0, maximumDistance: 90, pressing: { pressing in
                if pressing { onPress(key) } else { onRelease(key) }
            }, perform: {})
    }
}

/// 经典摇杆：圆盘 + 可拖动的杆头，八方向 + 死区。
struct StickPad: View {
    let opacity: Double
    let onDirections: (UInt8) -> Void

    @State private var knob: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let radius = side / 2
            let knobRadius = side * 0.17
            let limit = radius - knobRadius

            ZStack {
                Circle()
                    .fill(.white.opacity(opacity * 0.12))
                    .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 2))
                Circle()
                    .fill(.white.opacity(opacity * 0.06))
                    .frame(width: side * 0.55, height: side * 0.55)
                Circle()
                    .fill(.white.opacity(min(1.0, opacity + 0.1)))
                    .frame(width: knobRadius * 2, height: knobRadius * 2)
                    .offset(knob)
            }
            .frame(width: side, height: side)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        var offset = CGSize(
                            width: value.translation.width,
                            height: value.translation.height
                        )
                        let length = sqrt(offset.width * offset.width + offset.height * offset.height)
                        if length > limit, length > 0 {
                            let scale = limit / length
                            offset = CGSize(width: offset.width * scale, height: offset.height * scale)
                        }
                        knob = offset
                        onDirections(Self.mask(for: offset, deadZone: limit * 0.22))
                    }
                    .onEnded { _ in
                        knob = .zero
                        onDirections(0)
                    }
            )
        }
    }

    static func mask(for offset: CGSize, deadZone: CGFloat) -> UInt8 {
        let x = Double(offset.width)
        let y = Double(offset.height)
        let distance = sqrt(x * x + y * y)
        guard distance > Double(deadZone) else { return 0 }

        var mask: UInt8 = 0
        let threshold = 0.42
        if x / distance < -threshold { mask |= PadKey.left.mask }
        if x / distance > threshold { mask |= PadKey.right.mask }
        if y / distance < -threshold { mask |= PadKey.up.mask }
        if y / distance > threshold { mask |= PadKey.down.mask }
        if mask == 0 {
            if abs(x) > abs(y) {
                mask |= x < 0 ? PadKey.left.mask : PadKey.right.mask
            } else {
                mask |= y < 0 ? PadKey.up.mask : PadKey.down.mask
            }
        }
        return mask
    }
}

// MARK: - 工具栏

struct ToolsBar: View {
    @ObservedObject var runtime: GameRuntime
    let onExit: () -> Void
    let onReload: () -> Void
    let onPanel: (GamePanel) -> Void

    var body: some View {
        VStack {
            Spacer()
            VStack(spacing: 12) {
                HStack(spacing: 26) {
                    toolIcon("快速读档", icon: "square.and.arrow.up") { runtime.load(slot: 1) }
                    toolIcon("快速存档", icon: "square.and.arrow.down") { runtime.quickSave(slot: 1) }
                    toolIcon("重新加载", icon: "arrow.clockwise", action: onReload)
                    toolIcon("震动", icon: "iphone.radiowaves.left.and.right") { toggleHaptics() }
                    toolIcon("退出", icon: "power", action: onExit)
                }
                .padding(.top, 14)

                HStack(spacing: 10) {
                    panelButton("存档") { onPanel(.saves) }
                    panelButton("金手指") { onPanel(.cheats) }
                    panelButton("画面") { onPanel(.screen) }
                    panelButton("摇杆与按键") { onPanel(.layout) }
                }
                .padding(.bottom, 12)
            }
            .frame(maxWidth: .infinity)
            .background(.black.opacity(0.82))
        }
        .ignoresSafeArea(edges: .bottom)
    }

    private func toggleHaptics() {
        SettingsStore.shared.update { $0.hapticsEnabled.toggle() }
    }

    private func toolIcon(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 40)
                    .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
        .buttonStyle(.plain)
    }

    private func panelButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}

struct ReplayOverlay: View {
    let progress: Double

    var body: some View {
        ZStack {
            Color.black.opacity(0.72).ignoresSafeArea()
            VStack(spacing: 14) {
                Text("正在读取存档…")
                    .font(.headline)
                    .foregroundStyle(.white)
                ProgressView(value: min(max(progress, 0), 1))
                    .tint(.white)
                    .frame(width: 220)
                Text("回放按键 \(Int(min(max(progress, 0), 1) * 100))%")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .padding(24)
            .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 18))
        }
    }
}

struct ToastView: View {
    let text: String

    var body: some View {
        VStack {
            Spacer()
            Text(text)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(.black.opacity(0.75), in: Capsule())
                .padding(.bottom, 90)
        }
        .allowsHitTesting(false)
    }
}
