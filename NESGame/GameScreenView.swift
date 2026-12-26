import SwiftUI
import UIKit
import CoreGraphics
import AVFoundation
import SwiftNES


// MARK: - 声音输出

/// 极简单生产者/单消费者环形缓冲：模拟器线程写，音频回调读。
final class AudioRingBuffer: @unchecked Sendable {
    private let capacity: Int
    private var storage: [Float]
    private var readIndex = 0
    private var writeIndex = 0
    private let lock = NSLock()

    init(capacity: Int) {
        self.capacity = capacity
        self.storage = [Float](repeating: 0, count: capacity)
    }

    func write(_ samples: [Float]) {
        guard !samples.isEmpty else { return }
        lock.lock()
        var index = 0
        while index < samples.count {
            storage[writeIndex] = samples[index]
            writeIndex += 1
            if writeIndex == capacity { writeIndex = 0 }
            if writeIndex == readIndex {
                readIndex += 1
                if readIndex == capacity { readIndex = 0 }
            }
            index += 1
        }
        lock.unlock()
    }

    func read(into pointer: UnsafeMutablePointer<Float>, count: Int) {
        lock.lock()
        var available = writeIndex - readIndex
        if available < 0 { available += capacity }
        let toCopy = min(count, available)
        var index = 0
        while index < toCopy {
            pointer[index] = storage[readIndex]
            readIndex += 1
            if readIndex == capacity { readIndex = 0 }
            index += 1
        }
        while index < count {
            pointer[index] = 0
            index += 1
        }
        lock.unlock()
    }

    func clear() {
        lock.lock()
        readIndex = 0
        writeIndex = 0
        lock.unlock()
    }
}

/// 用 AVAudioEngine 把内核吐出来的 PCM 播出来。
final class AudioOutput: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let ring = AudioRingBuffer(capacity: 32_768)
    private var sourceNode: AVAudioSourceNode?
    private(set) var sampleRate: Double = NES.APU.defaultSampleRate
    private(set) var isRunning = false
    private var muted = false
    private var sessionActive = false

    func start() {
        guard !isRunning else { return }
        let session = AVAudioSession.sharedInstance()
        if !sessionActive {
            // 用 ambient：跟静音键联动，也不会打断别的 App 的音乐。
            try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try? session.setActive(true)
            sessionActive = true
        }
        let rate = session.sampleRate > 8_000 ? session.sampleRate : NES.APU.defaultSampleRate
        sampleRate = rate
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return }

        let node = AVAudioSourceNode(format: format) { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let frames = Int(frameCount)
            for buffer in buffers {
                guard let data = buffer.mData else { continue }
                let pointer = data.assumingMemoryBound(to: Float.self)
                if let self {
                    self.ring.read(into: pointer, count: frames)
                } else {
                    pointer.update(repeating: 0, count: frames)
                }
            }
            return noErr
        }

        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = muted ? 0 : 1
        do {
            try engine.start()
        } catch {
            engine.detach(node)
            return
        }
        sourceNode = node
        isRunning = true
    }

    func stop() {
        guard isRunning else { return }
        engine.stop()
        if let node = sourceNode {
            engine.detach(node)
            sourceNode = nil
        }
        ring.clear()
        isRunning = false
        if sessionActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
            sessionActive = false
        }
    }

    func setMuted(_ value: Bool) {
        muted = value
        engine.mainMixerNode.outputVolume = value ? 0 : 1
    }

    func push(_ samples: [Float]) {
        guard isRunning, !muted else { return }
        ring.write(samples)
    }
}

// MARK: - 模拟器运行时

/// 在独立 actor 上跑 NES 内核，帧循环不阻塞界面。
actor NESGameRunner {
    private let emulator = NES()
    private let audio: AudioOutput
    private var loopTask: Task<Void, Never>?
    private var romBytes: [UInt8] = []
    private var inputLog: [UInt8] = []
    private var completedFrames: UInt64 = 0
    private var pendingButtons: UInt8 = 0
    private var isPaused = false
    private var isFastForward = false
    private var fastRate: Double = 2
    /// 内存金手指：每帧往 CPU 内存里写一遍。
    private var ramWrites: [RAMCheat.Write] = []
    private var gameGenieCodes: [GameGenieCode] = []
    /// 当前 ROM 的板子说明，灰屏提示里要用（界面线程直接读，所以不隔离）。
    private nonisolated(unsafe) var mapperSummaryText = ""

    init(audio: AudioOutput) {
        self.audio = audio
    }

    /// 载入 ROM（每次都会重置内核与帧日志）。
    func load(romBytes bytes: [UInt8]) throws {
        let cartridge = try NES.Cartridge(bytes: bytes)
        let board = cartridge.isCompatibilityMode
            ? "Mapper \(cartridge.mapperID)（未专门支持，按通用方式兼容运行）"
            : "Mapper \(cartridge.mapperID)"
        mapperSummaryText = board
        self.romBytes = bytes
        emulator.load(cartridge: cartridge)
        emulator.cpu.memoryManager.setGameGenieCodes(gameGenieCodes)
        emulator.configureAudio(sampleRate: audio.sampleRate)
        inputLog.removeAll(keepingCapacity: true)
        completedFrames = 0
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

    func setFastForward(_ value: Bool, rate: Double) {
        isFastForward = value
        fastRate = max(1.0, rate)
    }

    func setRAMWrites(_ writes: [RAMCheat.Write]) {
        ramWrites = writes
    }

    func setGameGenieCodes(_ codes: [GameGenieCode]) {
        gameGenieCodes = codes
        emulator.cpu.memoryManager.setGameGenieCodes(codes)
    }

    /// 板子信息，给灰屏提示用。
    nonisolated func mapperSummary() -> String {
        mapperSummaryText
    }

    /// 返回灰屏诊断需要的内核运行进度，不暴露 ROM 内容。
    func diagnosticSnapshot() -> String {
        "CPU累计周期：\(emulator.cpu.clockCycleCount)；模拟器已完成帧数：\(completedFrames)"
    }

    /// 读出内部 RAM（2KB），给内存搜索用。
    func readRAM() -> [UInt8] {
        let memory = emulator.cpu.memoryManager
        return (0..<0x0800).map { memory.read(from: UInt16($0)) }
    }

    /// 每帧把内存码写回去：只写内部 RAM(0x0000-0x1FFF) 和卡带 WRAM(0x6000-0x7FFF)，
    /// 免得误改 PPU/APU 寄存器把画面声音搞坏。
    private func applyRAMCheats() {
        guard !ramWrites.isEmpty else { return }
        let memory = emulator.cpu.memoryManager
        for write in ramWrites {
            let address = write.address
            guard address <= 0x1FFF || (address >= 0x6000 && address <= 0x7FFF) else { continue }
            memory.write(write.value, to: address)
        }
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
        emulator.cpu.memoryManager.setGameGenieCodes(gameGenieCodes)
        inputLog.removeAll(keepingCapacity: true)
        isPaused = false

        let total = max(1, log.count)
        var index = 0
        for raw in log {
            try Task.checkCancellation()
            pendingButtons = raw
            applyRAMCheats()
            emulator.setInputs(playerOne: NES.Controller.Button(rawValue: raw))
            _ = try emulator.stepFrame()
            completedFrames &+= 1
            _ = emulator.apu.takeAudioSamples()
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
        var fastTick = 0

        do {
            while !Task.isCancelled {
                if isPaused {
                    try await clock.sleep(for: .milliseconds(40))
                    deadline = clock.now
                    continue
                }

                applyRAMCheats()
                emulator.setInputs(playerOne: NES.Controller.Button(rawValue: pendingButtons))
                let frame = try emulator.stepFrame()
                completedFrames &+= 1

                // 把这一帧的音频丢给播放器；快进时不播（会糊成噪音），但仍然要取走。
                let samples = emulator.apu.takeAudioSamples()
                if !samples.isEmpty, !isFastForward {
                    audio.push(samples)
                }

                // 快进同样要记日志，否则存档回放到这一段进度就对不上了。
                if inputLog.count < 3_600_000 {
                    inputLog.append(pendingButtons)
                }

                if isFastForward {
                    // 快进：按设置的倍速跑，每隔几帧仍然把画面推给界面，不然看起来像卡死。
                    fastTick += 1
                    if fastTick % 2 == 0 {
                        continuation.yield(frame)
                    }
                    let interval = Duration.seconds(1.0 / (60.0 * max(1.0, fastRate)))
                    deadline = deadline.advanced(by: interval)
                    let ffNow = clock.now
                    if ffNow < deadline {
                        try await clock.sleep(until: deadline, tolerance: .milliseconds(1))
                    } else {
                        deadline = ffNow
                        await Task.yield()
                    }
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


 // MARK: - 诊断日志

/// 只保存诊断文字和 ROM 元数据，不复制或上传 ROM 内容。
@MainActor
enum NESDiagnosticLog {
    private static var logURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("nes-diagnostics.log")
    }

    private static var activeSessionURL: URL {
        logURL.deletingLastPathComponent().appendingPathComponent("nes-active-session.txt")
    }

    static func beginSession(game: String, fileName: String, bytes: [UInt8]) {
        if FileManager.default.fileExists(atPath: activeSessionURL.path) {
            append("上次游戏会话未正常结束（可能是闪退、系统终止或强制关闭）", game: game, fileName: fileName, bytes: bytes)
        }
        let marker = "\(game) | \(fileName) | \(Date())"
        try? marker.data(using: .utf8)?.write(to: activeSessionURL, options: .atomic)
        append("开始游戏会话", game: game, fileName: fileName, bytes: bytes)
    }

    static func endSession() {
        try? FileManager.default.removeItem(at: activeSessionURL)
    }

    static var historyText: String {
        (try? String(contentsOf: logURL, encoding: .utf8)) ?? "暂无诊断事件"
    }

    static var hasActiveSession: Bool {
        FileManager.default.fileExists(atPath: activeSessionURL.path)
    }

    static var settingsReport: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "未知"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "未知"
        let device = "设备：\(UIDevice.current.model) · iOS \(UIDevice.current.systemVersion)"
        let session = hasActiveSession
            ? "会话状态：存在未结束的游戏会话（如果这是重新打开 App 后看到的，可能是上次异常退出）"
            : "会话状态：正常，无未结束标记"
        return """
        NES GAME 诊断记录
        App：\(version) (\(build))
        \(device)
        \(session)

        最近事件：
        \(historyText)

        说明：记录保存在本机。分享时才会交给你选择的分享目标；报告不包含 ROM 文件内容。
        """
    }

    static func clearHistory() {
        try? FileManager.default.removeItem(at: logURL)
    }

    static func append(_ event: String, game: String, fileName: String, bytes: [UInt8], error: String? = nil) {
        let details = romDetails(bytes)
        let errorText = error.map { " | 错误：\($0)" } ?? ""
        let line = "\(ISO8601DateFormatter().string(from: Date())) | \(game) | \(fileName) | \(details) | \(event)\(errorText)\n"
        var data = (try? Data(contentsOf: logURL)) ?? Data()
        data.append(contentsOf: line.utf8)
        if data.count > 96 * 1024 {
            data = Data(data.suffix(96 * 1024))
        }
        try? data.write(to: logURL, options: .atomic)
    }

    static func report(game: String, fileName: String, bytes: [UInt8]) -> String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "未知"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "未知"
        let os = "设备：\(UIDevice.current.model) · iOS \(UIDevice.current.systemVersion)"
        let app = "App：\(version) (\(build))"
        let session = FileManager.default.fileExists(atPath: activeSessionURL.path)
            ? "会话状态：运行中（若下次启动时仍存在此标记，说明上次未正常结束）"
            : "会话状态：无未结束标记"
        let history = (try? String(contentsOf: logURL, encoding: .utf8)) ?? "暂无诊断事件"
        return """
        NES GAME 诊断报告
        游戏：\(game)
        文件：\(fileName)
        \(app)
        \(os)
        \(session)
        ROM：\(romDetails(bytes))

        最近事件：
        \(history)

        说明：报告只包含设备/App信息、ROM头信息、文件大小、CRC32和运行错误，不包含ROM文件内容。
        """
    }

    private static func romDetails(_ bytes: [UInt8]) -> String {
        guard bytes.count >= 16 else {
            return "文件长度：\(bytes.count) bytes；ROM头：不足16字节"
        }
        guard Array(bytes[0..<4]) == [0x4E, 0x45, 0x53, 0x1A] else {
            return "文件长度：\(bytes.count) bytes；ROM头：NES魔数不匹配"
        }

        let flags6 = bytes[6]
        let flags7 = bytes[7]
        let nes2 = (flags7 & 0x0C) == 0x08
        let trainer = (flags6 & 0x04) != 0
        let mapperLow = UInt16(flags6 >> 4) | UInt16(flags7 & 0xF0)
        let mapper = mapperLow | (nes2 ? UInt16(bytes[8] & 0x0F) << 8 : 0)
        let submapper = nes2 ? (bytes[8] >> 4) : 0
        let prgHigh = nes2 ? (bytes[9] & 0x0F) : 0
        let chrHigh = nes2 ? (bytes[9] >> 4) : 0
        let prgExponent = nes2 && prgHigh == 0x0F
        let chrExponent = nes2 && chrHigh == 0x0F
        let prgUnits = UInt64(bytes[4]) | (UInt64(prgHigh) << 8)
        let chrUnits = UInt64(bytes[5]) | (UInt64(chrHigh) << 8)
        let prgText = prgExponent ? "NES2指数编码" : "\(prgUnits * 16) KB"
        let chrText = chrExponent ? "NES2指数编码" : "\(chrUnits * 8) KB"
        let expected = prgExponent || chrExponent
            ? nil
            : 16 + (trainer ? 512 : 0) + Int(prgUnits * 16_384) + Int(chrUnits * 8_192)
        let lengthCheck = expected.map { bytes.count < $0 ? "疑似截断（理论至少\($0) bytes）" : (bytes.count > $0 ? "含额外尾随数据（理论\($0) bytes）" : "长度与头信息吻合") } ?? "NES2指数编码，需按指数规则核算长度"
        let crc = ROMFingerprint.crc32(bytes)
        return "格式：\(nes2 ? "NES 2.0" : "iNES")；Mapper：\(mapper)\(nes2 ? " / Submapper：\(submapper)" : "")；Trainer：\(trainer ? "有" : "无")；PRG：\(prgText)；CHR：\(chrText)；文件：\(bytes.count) bytes；\(lengthCheck)；CRC32：\(crc)"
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
    @Published private(set) var recognizedGameGenieVersion: String?
    @Published private(set) var romIdentitySummary: String?
    @Published private(set) var gameGenieRecognitionStatus = "识别流程尚未执行"
    @Published var autoSaveAvailable = false
    @Published var soundEnabled = true

    var diagnosticReport: String {
        NESDiagnosticLog.report(game: game.title, fileName: game.fileName, bytes: romBytes)
    }

    let game: LocalGame
    let romURL: URL

    private let audio: AudioOutput
    private let runner: NESGameRunner
    private var romBytes: [UInt8] = []
    private var patchedBytes: [UInt8] = []
    private var playTask: Task<Void, Never>?
    private var ticker: Task<Void, Never>?
    private var autoSaveTask: Task<Void, Never>?

    private var heldMask: UInt8 = 0
    private var turboMask: UInt8 = 0
    private var comboTurboMask: UInt8 = 0
    private var comboMask: UInt8 = 0
    private var lastPushedMask: UInt8 = 0
    private var turboTick = 0
    private var consecutiveBlankFrames = 0
    private var blankFrameWarningShown = false

    init(game: LocalGame, romURL: URL) {
        let audioOutput = AudioOutput()
        self.audio = audioOutput
        self.runner = NESGameRunner(audio: audioOutput)
        self.game = game
        self.romURL = romURL
        self.soundEnabled = SettingsStore.shared.settings.soundEnabled
    }

    func toggleSound() {
        let next = !soundEnabled
        soundEnabled = next
        SettingsStore.shared.update { $0.soundEnabled = next }
        audio.setMuted(!next)
    }

    var hasPatchedROM: Bool {
        !patchedBytes.isEmpty
    }

    // MARK: 生命周期

    func begin() {
        guard romBytes.isEmpty else { return }
        guard let data = try? Data(contentsOf: romURL) else {
            errorMessage = "ROM 文件读不出来，可能被删掉了"
            NESDiagnosticLog.append("读取ROM失败", game: game.title, fileName: game.fileName, bytes: [], error: errorMessage)
            isLoading = false
            return
        }
        romBytes = [UInt8](data)
        NESDiagnosticLog.beginSession(game: game.title, fileName: game.fileName, bytes: romBytes)
        guard romBytes.count >= 16 else {
            errorMessage = "这不是有效的 NES 文件"
            NESDiagnosticLog.append("ROM文件头校验失败", game: game.title, fileName: game.fileName, bytes: romBytes, error: errorMessage)
            NESDiagnosticLog.endSession()
            isLoading = false
            return
        }

        rebuildPatchedROM()
        loadCheatsAndRecognizedCatalog()
        pushRAMCheats()
        autoSaveAvailable = SaveStateStore.shared.info(key: game.storedName, slot: SaveStateStore.autoSlot).occupied

        startTicker()
        startAutoSaveLoop()

        let settings = SettingsStore.shared.settings
        audio.setMuted(!settings.soundEnabled)
        soundEnabled = settings.soundEnabled
        audio.start()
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
        NESDiagnosticLog.endSession()
        audio.stop()
        ticker?.cancel()
        ticker = nil
        autoSaveTask?.cancel()
        autoSaveTask = nil
        playTask?.cancel()
        playTask = nil
        Task { await runner.stop() }
    }

    private func rebuildPatchedROM() {
        // Game Genie 必须在 CPU 读取 PRG-ROM 时拦截，不能再离线改写 ROM 文件。
        patchedBytes = romBytes
        let codes = CheatStore.shared.patches(for: game.storedName).map {
            GameGenieCode(address: $0.address, replacement: $0.value, compare: $0.compare)
        }
        Task { await runner.setGameGenieCodes(codes) }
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
                    self.consumeFrame(next)
                }
            } catch {
                self.isLoading = false
                if !Task.isCancelled {
                    self.errorMessage = error.localizedDescription
                    NESDiagnosticLog.append("启动或运行失败", game: self.game.title, fileName: self.game.fileName, bytes: self.romBytes, error: error.localizedDescription)
                    NESDiagnosticLog.endSession()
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
                NESDiagnosticLog.append("存档回放失败", game: self.game.title, fileName: self.game.fileName, bytes: self.romBytes, error: error.localizedDescription)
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
                    self.consumeFrame(next)
                }
            } catch {
                if !Task.isCancelled {
                    self.errorMessage = error.localizedDescription
                    NESDiagnosticLog.append("读档后恢复运行失败", game: self.game.title, fileName: self.game.fileName, bytes: self.romBytes, error: error.localizedDescription)
                    NESDiagnosticLog.endSession()
                }
            }
        }
    }

    func restart() {
        frame = nil
        isLoading = true
        consecutiveBlankFrames = 0
        blankFrameWarningShown = false
        heldMask = 0
        turboMask = 0
        comboMask = 0
        comboTurboMask = 0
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

    func setComboTurboMask(_ mask: UInt8) {
        comboTurboMask = mask
    }

    func releaseAllKeys() {
        heldMask = 0
        turboMask = 0
        comboMask = 0
        comboTurboMask = 0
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
                let turbo = onPhase ? (self.turboMask | self.comboTurboMask) : 0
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
        let rate = SettingsStore.shared.settings.layout.fastRate.multiplier
        Task { await runner.setFastForward(value, rate: rate) }
    }

    func toggleFastForward() {
        setFastForward(!isFastForward)
        statusMessage = isFastForward ? "快进中，再点一下恢复常速" : nil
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

    /// 只按 ROM 内容校验匹配预设码；文件名相似或游戏名相同都不会触发匹配。
    private func loadCheatsAndRecognizedCatalog() {
        gameGenieRecognitionStatus = "识别流程已执行：正在解析 ROM"
        let saved = CheatStore.shared.cheats(for: game.storedName)
        guard let cartridge = try? NES.Cartridge(bytes: romBytes) else {
            recognizedGameGenieVersion = nil
            romIdentitySummary = nil
            gameGenieRecognitionStatus = "识别流程已执行：ROM 解析失败"
            cheats = saved
            return
        }

        if let identity = cartridge.romIdentity {
            romIdentitySummary = "数据 CRC32 \(String(format: "%08X", identity.crc32)) · 文件 CRC32 \(String(format: "%08X", identity.fileCRC32)) · Mapper \(identity.mapperNumber)"
        } else {
            romIdentitySummary = nil
            gameGenieRecognitionStatus = "ROM 已解析，但没有可用的身份信息"
        }

        guard let match = GameGenieCatalog.games(matching: cartridge.romIdentity).first else {
            recognizedGameGenieVersion = nil
            gameGenieRecognitionStatus = "识别完成：未匹配到预设版本"
            cheats = saved
            return
        }

        recognizedGameGenieVersion = "\(match.title) · \(match.region)"
        gameGenieRecognitionStatus = "识别完成：已精确匹配"
        let existingCodes = Set(saved
            .filter { $0.kind == .gameGenie }
            .map { $0.code.uppercased().filter { !$0.isWhitespace && $0 != "-" } })

        let recommended = match.cheats.compactMap { item -> CheatEntry? in
            let normalized = item.code.uppercased()
            guard !existingCodes.contains(normalized) else { return nil }
            return CheatEntry(
                name: item.title,
                kind: .gameGenie,
                code: item.code,
                enabled: false
            )
        }

        cheats = saved + recommended
        if !recommended.isEmpty {
            CheatStore.shared.setCheats(cheats, for: game.storedName)
        }
    }

    func reloadCheats() {
        cheats = CheatStore.shared.cheats(for: game.storedName)
        rebuildPatchedROM()
        pushRAMCheats()
        restart()
    }

    /// 改了金手指：内存码当场生效；只有改 ROM 类的码才需要重载游戏。
    func applyCheats(_ newValue: [CheatEntry]) {
        let before = romSignature(cheats)
        cheats = newValue
        CheatStore.shared.setCheats(newValue, for: game.storedName)
        pushRAMCheats()
        if romSignature(newValue) != before {
            rebuildPatchedROM()
            restart()
        }
    }

    func updateCheats(_ newValue: [CheatEntry], restart: Bool) {
        if restart {
            applyCheats(newValue)
        } else {
            cheats = newValue
            CheatStore.shared.setCheats(newValue, for: game.storedName)
            pushRAMCheats()
        }
    }

    private func romSignature(_ entries: [CheatEntry]) -> [String] {
        entries
            .filter { $0.enabled && $0.kind != .ram }
            .map { "\($0.kind.rawValue)|\($0.code)|\($0.address)|\($0.value)|\($0.hasCompare)|\($0.compare)" }
            .sorted()
    }

    /// 内存搜索要的整块 RAM 快照。
    func ramSnapshot() async -> [UInt8]? {
        let bytes = await runner.readRAM()
        return bytes.isEmpty ? nil : bytes
    }

    private func pushRAMCheats() {
        let writes = CheatStore.shared.ramWrites(for: game.storedName)
        Task { await runner.setRAMWrites(writes) }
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

    /// Detects a persistently flat output frame without treating a single
    /// startup frame or a normal static title screen as a failure.
    private func consumeFrame(_ frame: NES.PPU.Frame) {
        var sampledColors = Set<UInt32>()
        // 更密集地采样，避免原先每16个像素取1个导致漏掉小面积画面内容。
        for index in stride(from: 0, to: frame.data.count, by: 4) {
            sampledColors.insert(frame.data[index])
            if sampledColors.count > 2 { break }
        }

        if sampledColors.count <= 2 {
            consecutiveBlankFrames += 1
        } else {
            consecutiveBlankFrames = 0
        }

        if consecutiveBlankFrames >= 180 && !blankFrameWarningShown {
            blankFrameWarningShown = true
            let board = runner.mapperSummary()
            statusMessage = "检测到画面连续约 3 秒几乎只有单一颜色，可能存在 Mapper、PPU 或启动兼容问题；这不代表 ROM 文件已损坏。（\(board)）"
            Task { [weak self] in
                guard let self else { return }
                let runtime = await self.runner.diagnosticSnapshot()
                NESDiagnosticLog.append(
                    "疑似灰屏：连续180帧采样画面仅有不超过2种颜色；\(runtime)",
                    game: self.game.title,
                    fileName: self.game.fileName,
                    bytes: self.romBytes
                )
            }
        }

        self.frame = Self.makeImage(frame)
    }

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
    case screen, cheats, layout, saves, diagnostics

    var id: String { rawValue }

    var title: String {
        switch self {
        case .screen: return "画面"
        case .cheats: return "金手指"
        case .layout: return "摇杆与按键"
        case .saves: return "存档"
        case .diagnostics: return "诊断报告"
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
        // 每个游戏一套按键布局：进游戏先把这个游戏自己存过的那套拿过来。
        var initial = SettingsStore.shared.settings
        initial.layout = PadLayoutStore.shared.activate(gameKey: game.storedName)
        _settings = State(initialValue: initial)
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
            NESOrientation.set(.landscape)
            runtime.begin()
        }
        .onDisappear {
            runtime.saveOnExitIfNeeded()
            runtime.shutdown()
            NESOrientation.set(.portrait)
            finishLayoutSession()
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
        case .diagnostics:
            DiagnosticsPanelView(runtime: runtime)
        }
    }

    private func persistSettings() {
        SettingsStore.shared.replace(with: settings)
    }

    /// 退出游戏：这个游戏的布局已经存好了，设置页恢复成默认布局。
    private func finishLayoutSession() {
        PadLayoutStore.shared.deactivate()
        var restored = SettingsStore.shared.settings
        restored.layout = PadLayoutStore.shared.defaultLayout
        SettingsStore.shared.replace(with: restored)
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
                    fastButton(in: proxy.size)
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

        let isTurbo = layout.isTurbo(element)

        CircleButton(
            label: element == .a ? "A" : "B",
            color: color,
            opacity: layout.opacity,
            diameter: diameter,
            onPress: {
                if isTurbo {
                    runtime.pressTurbo(key)
                } else {
                    press(key)
                }
            },
            onRelease: {
                if isTurbo {
                    runtime.releaseTurbo(key)
                } else {
                    release(key)
                }
            }
        )
        .position(x: size.width * placement.x, y: size.height * placement.y)
    }

    @ViewBuilder
    private func turboButton(_ element: PadElement, in size: CGSize) -> some View {
        let placement = layout.placement(for: element)
        let diameter = 58.0 * placement.scale * layout.globalScale
        let key: PadKey = element == .turboA ? .a : .b
        let isTurbo = layout.isTurbo(element)
        let label = isTurbo ? "连发" : (key == .a ? "A" : "B")
        let color: Color = isTurbo
            ? Color(red: 0.90, green: 0.55, blue: 0.20)
            : (key == .a ? Color(red: 0.85, green: 0.28, blue: 0.26) : Color(red: 0.20, green: 0.42, blue: 0.74))

        CircleButton(
            label: label,
            color: color,
            opacity: layout.opacity * 0.85,
            diameter: diameter,
            fontSize: 12,
            onPress: {
                if isTurbo {
                    runtime.pressTurbo(key)
                } else {
                    press(key)
                }
            },
            onRelease: {
                if isTurbo {
                    runtime.releaseTurbo(key)
                } else {
                    release(key)
                }
            }
        )
        .position(x: size.width * placement.x, y: size.height * placement.y)
    }

    @ViewBuilder
    private func pillButton(_ element: PadElement, in size: CGSize) -> some View {
        let placement = layout.placement(for: element)
        let width = 68.0 * placement.scale * layout.globalScale
        let height = 38.0 * placement.scale * layout.globalScale
        let title = element == .select ? "选择" : "开始"

        PillButton(
            title: title,
            opacity: layout.opacity,
            width: width,
            height: height,
            onPress: {
                if element == .select {
                    press(.select)
                } else {
                    press(.start)
                }
            },
            onRelease: {
                if element == .select {
                    release(.select)
                } else {
                    release(.start)
                }
            }
        )
        .position(x: size.width * placement.x, y: size.height * placement.y)
    }

    /// 快进键：点一下就锁住加速，再点一下回到常速（长按也照样能加速）。
    @ViewBuilder
    private func fastButton(in size: CGSize) -> some View {
        let placement = layout.placement(for: .fast)
        let width = 68.0 * placement.scale * layout.globalScale
        let height = 38.0 * placement.scale * layout.globalScale

        PillButton(
            title: runtime.isFastForward ? "快进中" : "快进",
            opacity: layout.opacity,
            width: width,
            height: height,
            active: runtime.isFastForward,
            onPress: { runtime.toggleFastForward() },
            onRelease: {}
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
            onPress: {
                if combo.turbo {
                    runtime.setComboTurboMask(combo.mask)
                } else {
                    runtime.setComboMask(combo.mask)
                }
            },
            onRelease: {
                runtime.setComboMask(0)
                runtime.setComboTurboMask(0)
            }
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


 // MARK: - 诊断报告面板

struct DiagnosticsPanelView: View {
    @ObservedObject var runtime: GameRuntime
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("遇到闪退、报错或灰屏时，可以把这份报告分享出来，便于定位 ROM 解析、Mapper 或运行时问题。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    ShareLink(item: runtime.diagnosticReport) {
                        Label("分享诊断报告", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Text(runtime.diagnosticReport)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                }
                .padding()
            }
            .navigationTitle("游戏诊断")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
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
    var active: Bool = false
    let onPress: () -> Void
    let onRelease: () -> Void

    var body: some View {
        Text(title)
            .font(.system(size: max(11, height * 0.34), weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: width, height: height)
            .background(
                (active ? Color.orange : Color.white).opacity(active ? 0.55 : opacity * 0.22),
                in: Capsule()
            )
            .overlay(Capsule().stroke(.white.opacity(active ? 0.85 : 0.4), lineWidth: 1))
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
                    toolIcon(runtime.soundEnabled ? "声音开" : "声音关",
                             icon: runtime.soundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill") {
                        runtime.toggleSound()
                    }
                    toolIcon("震动", icon: "iphone.radiowaves.left.and.right") { toggleHaptics() }
                    toolIcon("诊断", icon: "waveform.path.ecg") { onPanel(.diagnostics) }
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
