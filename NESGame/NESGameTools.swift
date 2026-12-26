import Foundation
#if canImport(Compression)
import Compression
#endif

// MARK: - 画面显示模式

/// 游戏画面的显示比例。
enum ScreenMode: String, Codable, CaseIterable, Identifiable {
    /// 256x240 像素按 8:7 显示，像素不歪。
    case pixel
    /// 传统电视 4:3。
    case tv
    /// 铺满整个可显示区域（会拉伸）。
    case stretch
    /// 居中缩小，四周留黑边。
    case window

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pixel: return "原始像素 8:7"
        case .tv: return "电视 4:3"
        case .stretch: return "全屏拉伸"
        case .window: return "小窗显示"
        }
    }

    var detail: String {
        switch self {
        case .pixel: return "像素不歪，方正原味"
        case .tv: return "老电视比例，画面更宽"
        case .stretch: return "铺满屏幕，会被拉扁"
        case .window: return "居中缩小，四周留边"
        }
    }

    /// 画面宽高比；nil 表示铺满容器（拉伸）。
    var aspectRatio: Double? {
        switch self {
        case .pixel: return 256.0 / 240.0 * 8.0 / 7.0
        case .tv: return 4.0 / 3.0
        case .stretch: return nil
        case .window: return 4.0 / 3.0
        }
    }

    /// 相对容器的尺寸系数。
    var windowScale: Double {
        switch self {
        case .window: return 0.78
        default: return 1.0
        }
    }
}

// MARK: - 手柄按键定义

/// 一个 NES 手柄按键。`mask` 与内核的 `Controller.Button.rawValue` 一致。
enum PadKey: String, Codable, CaseIterable, Identifiable {
    case a, b, select, start, up, down, left, right

    var id: String { rawValue }

    var title: String {
        switch self {
        case .a: return "A"
        case .b: return "B"
        case .select: return "选择"
        case .start: return "开始"
        case .up: return "上"
        case .down: return "下"
        case .left: return "左"
        case .right: return "右"
        }
    }

    var mask: UInt8 {
        switch self {
        case .a: return 0x01
        case .b: return 0x02
        case .select: return 0x04
        case .start: return 0x08
        case .up: return 0x10
        case .down: return 0x20
        case .left: return 0x40
        case .right: return 0x80
        }
    }
}

/// 方向键的形态。
enum DPadStyle: String, Codable, CaseIterable, Identifiable {
    /// 十字键。
    case cross
    /// 经典摇杆（圆盘 + 可拖动的杆头）。
    case stick

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cross: return "十字键"
        case .stick: return "经典摇杆"
        }
    }
}

/// 连发速度。
enum TurboRate: String, Codable, CaseIterable, Identifiable {
    case eight, fifteen, twenty

    var id: String { rawValue }

    var title: String {
        switch self {
        case .eight: return "每秒 8 次"
        case .fifteen: return "每秒 15 次"
        case .twenty: return "每秒 20 次"
        }
    }

    /// 每秒按下的次数。
    var perSecond: Double {
        switch self {
        case .eight: return 8
        case .fifteen: return 15
        case .twenty: return 20
        }
    }
}

// MARK: - 可拖动的手柄元素

/// 手柄上可以被拖动、缩放的元素。
enum PadElement: String, Codable, CaseIterable, Identifiable {
    case dpad, a, b, turboA, turboB, select, start, fast

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dpad: return "方向键"
        case .a: return "A 键"
        case .b: return "B 键"
        case .turboA: return "A 副键"
        case .turboB: return "B 副键"
        case .select: return "选择"
        case .start: return "开始"
        case .fast: return "快进"
        }
    }

    /// 是否为连发副键。
    var isTurbo: Bool {
        self == .turboA || self == .turboB
    }

    /// 默认位置与大小（坐标是相对屏幕安全区的 0...1）。
    func defaultPlacement() -> PadPlacement {
        switch self {
        case .dpad:
            return PadPlacement(x: 0.13, y: 0.62, scale: 1.0)
        case .a:
            return PadPlacement(x: 0.93, y: 0.70, scale: 1.0)
        case .b:
            return PadPlacement(x: 0.84, y: 0.76, scale: 1.0)
        case .turboA:
            return PadPlacement(x: 0.93, y: 0.47, scale: 0.82)
        case .turboB:
            return PadPlacement(x: 0.83, y: 0.53, scale: 0.82)
        case .select:
            return PadPlacement(x: 0.38, y: 0.90, scale: 0.62)
        case .start:
            return PadPlacement(x: 0.50, y: 0.90, scale: 0.62)
        case .fast:
            return PadPlacement(x: 0.62, y: 0.90, scale: 0.62)
        }
    }
}

/// 单个元素的位置、大小与可见性。
struct PadPlacement: Codable {
    /// 中心点横坐标，0...1。
    var x: Double
    /// 中心点纵坐标，0...1。
    var y: Double
    /// 尺寸系数。
    var scale: Double
    /// 是否显示。
    var visible: Bool

    init(x: Double, y: Double, scale: Double = 1.0, visible: Bool = true) {
        self.x = x
        self.y = y
        self.scale = scale
        self.visible = visible
    }

    /// 收敛到合法范围，避免拖出屏幕后找不回来。
    func clamped() -> PadPlacement {
        PadPlacement(
            x: min(max(x, 0.02), 0.98),
            y: min(max(y, 0.02), 0.98),
            scale: min(max(scale, 0.5), 2.0),
            visible: visible
        )
    }
}

/// 自定义组合键：一个按钮同时按下多个键。
struct ComboConfig: Codable, Identifiable {
    var id: UUID
    var name: String
    var keys: [PadKey]
    var x: Double
    var y: Double
    var scale: Double
    var visible: Bool
    /// true = 连发（按住不停发），false = 单发（按一下发一次）。
    var turbo: Bool

    init(
        id: UUID = UUID(),
        name: String = "组合键",
        keys: [PadKey] = [.a, .b],
        x: Double = 0.5,
        y: Double = 0.55,
        scale: Double = 0.9,
        visible: Bool = true,
        turbo: Bool = false
    ) {
        self.id = id
        self.name = name
        self.keys = keys
        self.x = x
        self.y = y
        self.scale = scale
        self.visible = visible
        self.turbo = turbo
    }

    /// 老存档里的组合键没有 turbo 字段，缺了就当单发。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = ComboConfig()
        self.id = (try? container.decodeIfPresent(UUID.self, forKey: .id)) ?? fallback.id
        self.name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? fallback.name
        self.keys = (try? container.decodeIfPresent([PadKey].self, forKey: .keys)) ?? fallback.keys
        self.x = (try? container.decodeIfPresent(Double.self, forKey: .x)) ?? fallback.x
        self.y = (try? container.decodeIfPresent(Double.self, forKey: .y)) ?? fallback.y
        self.scale = (try? container.decodeIfPresent(Double.self, forKey: .scale)) ?? fallback.scale
        self.visible = (try? container.decodeIfPresent(Bool.self, forKey: .visible)) ?? fallback.visible
        self.turbo = (try? container.decodeIfPresent(Bool.self, forKey: .turbo)) ?? fallback.turbo
    }

    /// 组合键对应的按键掩码。
    var mask: UInt8 {
        keys.reduce(UInt8(0)) { $0 | $1.mask }
    }
}

/// 快进倍速。
enum FastRate: String, Codable, CaseIterable, Identifiable {
    case x15, x2, x3, x8

    var id: String { rawValue }

    var multiplier: Double {
        switch self {
        case .x15: return 1.5
        case .x2: return 2
        case .x3: return 3
        case .x8: return 8
        }
    }

    var title: String {
        switch self {
        case .x15: return "1.5 倍"
        case .x2: return "2 倍"
        case .x3: return "3 倍"
        case .x8: return "8 倍"
        }
    }
}

// MARK: - 整套手柄布局

/// 一套完整的手柄布局，含位置、大小、透明度、方向键形态与组合键。
struct PadLayout: Codable {
    var placements: [String: PadPlacement]
    var globalScale: Double
    var opacity: Double
    var dpadStyle: DPadStyle
    var turboRate: TurboRate
    var showTurbo: Bool
    var showSelectStart: Bool
    var showFast: Bool
    var combos: [ComboConfig]
    /// 快进用几倍速。
    var fastRate: FastRate
    /// 明确设成连发的元素（PadElement.rawValue）。
    var turboKeys: [String]
    /// 明确设成单发的元素；没写在这两个数组里的，按元素默认（副键连发、A/B 单发）。
    var singleKeys: [String]

    init() {
        self.placements = [:]
        self.globalScale = 1.0
        self.opacity = 0.85
        self.dpadStyle = .cross
        self.turboRate = .fifteen
        self.showTurbo = true
        self.showSelectStart = true
        self.showFast = true
        self.combos = []
        self.fastRate = .x2
        self.turboKeys = []
        self.singleKeys = []
    }

    /// 少一个字段也别把整套调好的布局丢掉。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = PadLayout()
        self.placements = (try? container.decodeIfPresent([String: PadPlacement].self, forKey: .placements)) ?? fallback.placements
        self.globalScale = (try? container.decodeIfPresent(Double.self, forKey: .globalScale)) ?? fallback.globalScale
        self.opacity = (try? container.decodeIfPresent(Double.self, forKey: .opacity)) ?? fallback.opacity
        self.dpadStyle = (try? container.decodeIfPresent(DPadStyle.self, forKey: .dpadStyle)) ?? fallback.dpadStyle
        self.turboRate = (try? container.decodeIfPresent(TurboRate.self, forKey: .turboRate)) ?? fallback.turboRate
        self.showTurbo = (try? container.decodeIfPresent(Bool.self, forKey: .showTurbo)) ?? fallback.showTurbo
        self.showSelectStart = (try? container.decodeIfPresent(Bool.self, forKey: .showSelectStart)) ?? fallback.showSelectStart
        self.showFast = (try? container.decodeIfPresent(Bool.self, forKey: .showFast)) ?? fallback.showFast
        self.combos = (try? container.decodeIfPresent([ComboConfig].self, forKey: .combos)) ?? fallback.combos
        self.turboKeys = (try? container.decodeIfPresent([String].self, forKey: .turboKeys)) ?? fallback.turboKeys
        self.singleKeys = (try? container.decodeIfPresent([String].self, forKey: .singleKeys)) ?? fallback.singleKeys
        self.fastRate = (try? container.decodeIfPresent(FastRate.self, forKey: .fastRate)) ?? fallback.fastRate
    }

    /// 这个键现在是不是连发。
    func isTurbo(_ element: PadElement) -> Bool {
        if turboKeys.contains(element.rawValue) { return true }
        if singleKeys.contains(element.rawValue) { return false }
        // 默认：上面两个副键是连发用的，A/B 是单发。
        return element == .turboA || element == .turboB
    }

    mutating func setTurbo(_ on: Bool, for element: PadElement) {
        turboKeys.removeAll { $0 == element.rawValue }
        singleKeys.removeAll { $0 == element.rawValue }
        if on {
            turboKeys.append(element.rawValue)
        } else {
            singleKeys.append(element.rawValue)
        }
    }

    func placement(for element: PadElement) -> PadPlacement {
        placements[element.rawValue] ?? element.defaultPlacement()
    }

    mutating func setPlacement(_ placement: PadPlacement, for element: PadElement) {
        placements[element.rawValue] = placement.clamped()
    }

    /// 恢复默认布局。
    mutating func resetToDefaults() {
        placements = [:]
        turboKeys = []
        singleKeys = []
        fastRate = .x2
        globalScale = 1.0
        opacity = 0.85
        showTurbo = true
        showSelectStart = true
        showFast = true
    }

    func isVisible(_ element: PadElement) -> Bool {
        guard placement(for: element).visible else { return false }
        if element.isTurbo { return showTurbo }
        if element == .select || element == .start { return showSelectStart }
        if element == .fast { return showFast }
        return true
    }
}

// MARK: - 全局设置

/// 进入游戏时的行为。
enum LaunchAction: String, Codable, CaseIterable, Identifiable {
    /// 直接读取最近一次自动存档继续玩。
    case resume
    /// 每次从头开始。
    case restart

    var id: String { rawValue }

    var title: String {
        switch self {
        case .resume: return "直接进入存档"
        case .restart: return "重新开始"
        }
    }

    var detail: String {
        switch self {
        case .resume: return "打开游戏时自动接着上次的进度"
        case .restart: return "每次都从开机画面重新开始"
        }
    }
}

/// 自动存档时机。
enum AutoSavePolicy: String, Codable, CaseIterable, Identifiable {
    case off
    case exitOnly
    case interval

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "关闭"
        case .exitOnly: return "退出时存档"
        case .interval: return "定时 + 退出时"
        }
    }

    var detail: String {
        switch self {
        case .off: return "只手动存"
        case .exitOnly: return "正常退出或切到后台时存一次"
        case .interval: return "每隔一段时间静默存一次，意外退出也能找回"
        }
    }
}

/// App 全局设置，全部持久化在 UserDefaults。
struct AppSettings: Codable {
    var screenMode: ScreenMode
    var smoothPixels: Bool
    var layout: PadLayout
    var launchAction: LaunchAction
    var autoSavePolicy: AutoSavePolicy
    var autoSaveInterval: Double
    var hapticsEnabled: Bool
    var soundEnabled: Bool
    var showScreenOverlayHint: Bool

    init() {
        self.screenMode = .tv
        self.smoothPixels = false
        self.layout = PadLayout()
        self.launchAction = .restart
        self.autoSavePolicy = .exitOnly
        self.autoSaveInterval = 60
        self.hapticsEnabled = true
        self.soundEnabled = true
        self.showScreenOverlayHint = false
    }

    /// 老版本存下的设置里没有新字段，缺什么就补默认值，别把整份设置丢掉。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = AppSettings()
        self.screenMode = (try? container.decodeIfPresent(ScreenMode.self, forKey: .screenMode)) ?? fallback.screenMode
        self.smoothPixels = (try? container.decodeIfPresent(Bool.self, forKey: .smoothPixels)) ?? fallback.smoothPixels
        self.layout = (try? container.decodeIfPresent(PadLayout.self, forKey: .layout)) ?? fallback.layout
        self.launchAction = (try? container.decodeIfPresent(LaunchAction.self, forKey: .launchAction)) ?? fallback.launchAction
        self.autoSavePolicy = (try? container.decodeIfPresent(AutoSavePolicy.self, forKey: .autoSavePolicy)) ?? fallback.autoSavePolicy
        self.autoSaveInterval = (try? container.decodeIfPresent(Double.self, forKey: .autoSaveInterval)) ?? fallback.autoSaveInterval
        self.hapticsEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .hapticsEnabled)) ?? fallback.hapticsEnabled
        self.soundEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .soundEnabled)) ?? fallback.soundEnabled
        self.showScreenOverlayHint = (try? container.decodeIfPresent(Bool.self, forKey: .showScreenOverlayHint)) ?? fallback.showScreenOverlayHint
    }
}

/// 设置的读写入口。
final class SettingsStore {
    static let shared = SettingsStore()

    private let storageKey = "nes.settings.v1"
    private(set) var settings: AppSettings

    private init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
    }

    /// 修改并立即落盘。
    func update(_ mutate: (inout AppSettings) -> Void) {
        mutate(&settings)
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
        PadLayoutStore.shared.captureActive(settings.layout)
    }

    /// 整体覆盖。
    func replace(with newValue: AppSettings) {
        settings = newValue
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
        PadLayoutStore.shared.captureActive(settings.layout)
    }
}

// MARK: - 金手指

/// 一条金手指的类型。
enum CheatKind: String, Codable {
    /// 老式 Game Genie 码，改的是 ROM。
    case gameGenie
    /// 手动填的 ROM 地址。
    case manual
    /// 内存金手指（04C2-02-FFFF 这种），每帧往内存里写值。
    case ram

    var title: String {
        switch self {
        case .gameGenie: return "Game Genie 码"
        case .manual: return "手动地址"
        case .ram: return "内存码"
        }
    }
}

/// 用户添加的一条金手指。
struct CheatEntry: Codable, Identifiable {
    var id: UUID
    var name: String
    var kind: CheatKind
    var code: String
    var address: Int
    var value: Int
    var hasCompare: Bool
    var compare: Int
    var enabled: Bool

    init(
        id: UUID = UUID(),
        name: String = "",
        kind: CheatKind = .gameGenie,
        code: String = "",
        address: Int = 0x8000,
        value: Int = 0,
        hasCompare: Bool = false,
        compare: Int = 0,
        enabled: Bool = false
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.code = code
        self.address = address
        self.value = value
        self.hasCompare = hasCompare
        self.compare = compare
        self.enabled = enabled
    }
}

/// 解码后的补丁。
struct CheatPatch: Equatable {
    var address: UInt16
    var value: UInt8
    var compare: UInt8?

    var addressText: String {
        String(format: "0x%04X", Int(address))
    }

    var valueText: String {
        String(format: "0x%02X", Int(value))
    }

    var compareText: String {
        guard let compare else { return "不校验" }
        return String(format: "0x%02X", Int(compare))
    }
}

enum CheatError: LocalizedError, Equatable {
    case emptyCode
    case badLength
    case badCharacter(String)
    case addressOutOfRange
    case valueOutOfRange
    case badRAMFormat
    case notROMPatch

    var errorDescription: String? {
        switch self {
        case .emptyCode:
            return "金手指不能为空"
        case .badLength:
            return "Game Genie 码只能是 6 位或 8 位"
        case .badCharacter(let text):
            return "含有不认识的字符「\(text)」，只能使用 A P Z L G I T Y E O X U K S V N"
        case .addressOutOfRange:
            return "地址要在 0x8000 到 0xFFFF 之间"
        case .valueOutOfRange:
            return "数值要在 0x00 到 0xFF 之间"
        case .badRAMFormat:
            return "内存码格式不对，应该像 04C2-02-FFFF 或 0076-01-0A"
        case .notROMPatch:
            return "内存码不是 ROM 补丁"
        }
    }
}

/// 老式“改内存”金手指：04C2-02-FFFF / 0076-01-0A / 07D0-07D7:0E / 0600:04 这几种写法。
enum RAMCheat {
    struct Write: Equatable, Sendable {
        var address: UInt16
        var value: UInt8
    }

    static func writes(from code: String) throws -> [Write] {
        let raw = code.uppercased().filter { !$0.isWhitespace }
        guard !raw.isEmpty else { throw CheatError.emptyCode }

        func hex(_ text: String) -> Int? {
            Int(text, radix: 16)
        }

        var result: [Write] = []

        // 带冒号：地址:值，或者 起-止:值
        if let colon = raw.firstIndex(of: ":") {
            let left = String(raw[raw.startIndex..<colon])
            let right = String(raw[raw.index(after: colon)...])
            guard let value = hex(right), value >= 0, value <= 0xFF else { throw CheatError.badRAMFormat }

            if let dash = left.firstIndex(of: "-") {
                let startText = String(left[left.startIndex..<dash])
                let endText = String(left[left.index(after: dash)...])
                guard let start = hex(startText), let end = hex(endText),
                      start <= end, start <= 0xFFFF, end <= 0xFFFF else { throw CheatError.badRAMFormat }
                for address in start...end {
                    result.append(Write(address: UInt16(address), value: UInt8(value)))
                }
            } else {
                guard let address = hex(left), address <= 0xFFFF else { throw CheatError.badRAMFormat }
                result.append(Write(address: UInt16(address), value: UInt8(value)))
            }
            return result
        }

        // 地址-字节数-数值
        let parts = raw.split(separator: "-").map(String.init)
        guard parts.count == 3,
              let address = hex(parts[0]), address <= 0xFFFF,
              let count = hex(parts[1]), count > 0, count <= 64 else {
            throw CheatError.badRAMFormat
        }

        var valueText = parts[2]
        guard valueText.count >= 2, valueText.allSatisfy({ $0.isHexDigit }) else { throw CheatError.badRAMFormat }
        if valueText.count % 2 == 1 { valueText = "0" + valueText }

        var bytes: [UInt8] = []
        var index = valueText.startIndex
        while index < valueText.endIndex {
            let next = valueText.index(index, offsetBy: 2)
            guard let byte = hex(String(valueText[index..<next])), byte <= 0xFF else { throw CheatError.badRAMFormat }
            bytes.append(UInt8(byte))
            index = next
        }

        // 多字节按大端顺序往后写
        for (offset, byte) in bytes.prefix(count).enumerated() {
            let target = address + offset
            guard target <= 0xFFFF else { break }
            result.append(Write(address: UInt16(target), value: byte))
        }
        guard !result.isEmpty else { throw CheatError.badRAMFormat }
        return result
    }
}

/// Game Genie 码解码。
enum GameGenie {
    static let letters: [Character] = Array("APZLGITYEOXUKSVN")

    static func decode(_ raw: String) throws -> CheatPatch {
        let cleaned = raw
            .uppercased()
            .filter { !$0.isWhitespace && $0 != "-" && $0 != "_" }
        guard !cleaned.isEmpty else { throw CheatError.emptyCode }
        guard cleaned.count == 6 || cleaned.count == 8 else { throw CheatError.badLength }

        var n: [Int] = []
        n.reserveCapacity(cleaned.count)
        for character in cleaned {
            guard let index = letters.firstIndex(of: character) else {
                throw CheatError.badCharacter(String(character))
            }
            n.append(index)
        }

        let address = 0x8000
            | ((n[3] & 7) << 12)
            | ((n[5] & 7) << 8)
            | ((n[4] & 8) << 8)
            | ((n[2] & 7) << 4)
            | ((n[1] & 8) << 4)
            | (n[4] & 7)
            | (n[3] & 8)

        let last = cleaned.count == 8 ? n[7] : n[5]
        let value = ((n[1] & 7) << 4)
            | ((n[0] & 8) << 4)
            | (n[0] & 7)
            | (last & 8)

        var compare: UInt8?
        if cleaned.count == 8 {
            let raw = ((n[7] & 7) << 4)
                | ((n[6] & 8) << 4)
                | (n[6] & 7)
                | (n[5] & 8)
            compare = UInt8(raw)
        }

        return CheatPatch(
            address: UInt16(address),
            value: UInt8(value),
            compare: compare
        )
    }

    /// 把一条金手指解码成补丁。
    static func patch(for entry: CheatEntry) throws -> CheatPatch {
        switch entry.kind {
        case .gameGenie:
            return try decode(entry.code)
        case .ram:
            throw CheatError.notROMPatch
        case .manual:
            guard entry.address >= 0x8000, entry.address <= 0xFFFF else {
                throw CheatError.addressOutOfRange
            }
            guard entry.value >= 0, entry.value <= 0xFF else {
                throw CheatError.valueOutOfRange
            }
            var compare: UInt8?
            if entry.hasCompare {
                guard entry.compare >= 0, entry.compare <= 0xFF else {
                    throw CheatError.valueOutOfRange
                }
                compare = UInt8(entry.compare)
            }
            return CheatPatch(
                address: UInt16(entry.address),
                value: UInt8(entry.value),
                compare: compare
            )
        }
    }
}

/// 将 Game Genie 的 CPU 地址替换规则映射到实际 PRG-ROM 银行。
/// 这是离线预补丁实现：只修改 PRG-ROM，不触碰 iNES 头、Trainer、CHR-ROM。
/// 对每种已知 Mapper 使用其真实 PRG 银行粒度；未知 Mapper 明确跳过。
enum ROMPatcher {
    struct PRGInfo {
        var start: Int
        var size: Int
        var mapper: Int
    }

    struct Result {
        var rom: [UInt8]
        var applied: Int
        var skipped: Int
    }

    /// 严格读取 iNES 1.0 / NES 2.0 的 PRG 区间与 Mapper 编号。
    /// 不再把头部异常、ROM 截断或 NES 2.0 尺寸错误的文件猜成可补丁 ROM。
    static func prgInfo(_ rom: [UInt8]) -> PRGInfo? {
        guard rom.count >= 16,
              rom[0] == 0x4E, rom[1] == 0x45,
              rom[2] == 0x53, rom[3] == 0x1A else { return nil }

        let flags6 = rom[6]
        let flags7 = rom[7]
        let hasTrainer = (flags6 & 0x04) != 0
        let start = 16 + (hasTrainer ? 512 : 0)

        let isNES2 = (flags7 & 0x0C) == 0x08
        let size: Int
        let mapper: Int

        if isNES2 {
            let msb = rom[9] & 0x0F
            if msb == 0x0F {
                let exponent = Int(rom[4] >> 2)
                let multiplier = Int(rom[4] & 0x03) * 2 + 1
                guard exponent < Int.bitWidth - 1 else { return nil }
                let (decoded, overflow) = (1 << exponent).multipliedReportingOverflow(by: multiplier)
                guard !overflow else { return nil }
                size = decoded
            } else {
                let banks = (Int(msb) << 8) | Int(rom[4])
                let (decoded, overflow) = banks.multipliedReportingOverflow(by: 0x4000)
                guard !overflow else { return nil }
                size = decoded
            }
            mapper = (Int(rom[8] & 0x0F) << 8)
                | Int(flags7 & 0xF0)
                | Int(flags6 >> 4)
        } else {
            size = Int(rom[4]) * 0x4000
            // 与当前 SwiftNES 内核的 iNES 1.0 脏头处理保持一致。
            if (flags7 & 0x0C) == 0,
               rom[12] == 0, rom[13] == 0, rom[14] == 0, rom[15] == 0 {
                mapper = Int(flags7 & 0xF0) | Int(flags6 >> 4)
            } else {
                mapper = Int(flags6 >> 4)
            }
        }

        guard size > 0, start <= rom.count, size <= rom.count - start else { return nil }
        return PRGInfo(start: start, size: size, mapper: mapper)
    }

    /// 返回某个 CPU 地址在指定 Mapper 下可能对应的所有 PRG-ROM 偏移。
    /// MMC1 同时考虑 16KB 与 32KB 模式；MMC3 使用 8KB 银行；
    /// 不支持的 Mapper 不猜测其银行布局。
    private static func candidateOffsets(address: UInt16, info: PRGInfo) -> [Int]? {
        let cpuAddress = Int(address)
        let bankSize: Int
        switch info.mapper {
        case 0, 2, 3:
            bankSize = 0x4000
        case 1:
            var offsets: [Int] = []
            let offset16 = cpuAddress & 0x3FFF
            if info.size >= 0x4000 {
                for base in stride(from: 0, to: info.size, by: 0x4000) {
                    offsets.append(base + offset16)
                }
            }
            let offset32 = cpuAddress & 0x7FFF
            if info.size >= 0x8000 {
                for base in stride(from: 0, to: info.size, by: 0x8000) {
                    offsets.append(base + offset32)
                }
            }
            return Array(Set(offsets)).sorted()
        case 4:
            bankSize = 0x2000
        case 7:
            bankSize = 0x8000
        default:
            return nil
        }

        let offsetInBank = cpuAddress % bankSize
        return stride(from: 0, to: info.size, by: bankSize).map { $0 + offsetInBank }
    }

    /// Game Genie 码拦截 CPU 对 $8000-$FFFF 的读取。
    /// 预补丁时必须覆盖该 Mapper 所有可能映射到该 CPU 地址的 PRG 银行，
    /// 并且 8 位比较码只修改原始字节等于 compare 的位置。
    static func apply(_ patches: [CheatPatch], to rom: [UInt8]) -> Result {
        guard !patches.isEmpty else {
            return Result(rom: rom, applied: 0, skipped: 0)
        }
        guard let info = prgInfo(rom) else {
            return Result(rom: rom, applied: 0, skipped: patches.count)
        }

        var output = rom
        var applied = 0
        var skipped = 0

        for patch in patches {
            guard let offsets = candidateOffsets(address: patch.address, info: info) else {
                skipped += 1
                continue
            }

            var hit = false
            for offset in offsets where offset >= 0 && offset < info.size {
                let index = info.start + offset
                guard index >= info.start, index < info.start + info.size,
                      index < output.count else { continue }

                // 比较值必须对照 ROM 原始字节，而不是被前一条补丁改过的结果。
                let original = rom[index]
                if let compare = patch.compare, original != compare { continue }
                output[index] = patch.value
                hit = true
            }

            if hit {
                applied += 1
            } else {
                skipped += 1
            }
        }

        return Result(rom: output, applied: applied, skipped: skipped)
    }
}

/// ROM 精确指纹。目录匹配必须使用完整文件 CRC32，不以游戏标题或文件名猜版本。
enum ROMFingerprint {
    static func crc32(_ bytes: [UInt8]) -> String {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                let mask = (crc & 1) == 1 ? UInt32(0xEDB8_8320) : UInt32(0)
                crc = (crc >> 1) ^ mask
            }
        }
        return String(format: "%08X", crc ^ 0xFFFF_FFFF)
    }
}
 
/// 每款游戏各自一份金手指列表，存成一个 JSON 文件。
final class CheatStore {
    static let shared = CheatStore()

    private let fileURL: URL
    private var cache: [String: [CheatEntry]]

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent("nes-cheats.json")
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([String: [CheatEntry]].self, from: data) {
            cache = decoded
        } else {
            cache = [:]
        }
    }

    func cheats(for key: String) -> [CheatEntry] {
        cache[key] ?? []
    }

    func setCheats(_ cheats: [CheatEntry], for key: String) {
        if cheats.isEmpty {
            cache.removeValue(forKey: key)
        } else {
            cache[key] = cheats
        }
        persist()
    }

    /// 已启用的 ROM 补丁。
    func patches(for key: String) -> [CheatPatch] {
        cheats(for: key)
            .filter { $0.enabled && $0.kind != .ram }
            .compactMap { try? GameGenie.patch(for: $0) }
    }

    /// 已启用的内存码写入。
    func ramWrites(for key: String) -> [RAMCheat.Write] {
        cheats(for: key)
            .filter { $0.enabled && $0.kind == .ram }
            .flatMap { (try? RAMCheat.writes(from: $0.code)) ?? [] }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(cache) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}


// MARK: - 内存搜索

/// 内置的一条示例金手指。只放能交叉核对过的码，标清楚来源，随时可删。
/// 内存搜索（八门神器那种）：先在游戏里看到数值，搜一次，再让数值变化、收窄范围。
enum RAMScanMode: Equatable {
    case equal(Int)
    case changed
    case unchanged
    case increased
    case decreased
}

struct MemoryScanner {
    /// 1 = 单字节，2 = 双字节（小端）。
    var width: Int
    private(set) var candidates: [UInt16] = []
    private(set) var previous: [UInt8] = []

    init(width: Int = 1) {
        self.width = max(1, min(2, width))
    }

    static func value(in ram: [UInt8], at address: UInt16, width: Int) -> Int {
        var result = 0
        for offset in 0..<width {
            let index = Int(address) + offset
            guard index >= 0, index < ram.count else { return result }
            result |= Int(ram[index]) << (8 * offset)
        }
        return result
    }

    /// 全部地址都当候选，记下当前值当基准。
    mutating func reset(with ram: [UInt8]) {
        previous = ram
        guard ram.count >= width else {
            candidates = []
            return
        }
        let last = ram.count - width
        candidates = (0...last).map { UInt16($0) }
    }

    /// 按条件收窄候选，返回剩下的数量。
    @discardableResult
    mutating func filter(_ mode: RAMScanMode, ram: [UInt8]) -> Int {
        candidates = candidates.filter { address in
            let current = Self.value(in: ram, at: address, width: width)
            let old = Self.value(in: previous, at: address, width: width)
            switch mode {
            case .equal(let target):
                return current == target
            case .changed:
                return current != old
            case .unchanged:
                return current == old
            case .increased:
                return current > old
            case .decreased:
                return current < old
            }
        }
        previous = ram
        return candidates.count
    }

    func currentValue(at address: UInt16, in ram: [UInt8]) -> Int {
        Self.value(in: ram, at: address, width: width)
    }

    /// 锁定时用的内存码文本（多字节按大端写，和 RAMCheat 的解析对上）。
    static func lockCode(address: UInt16, value: Int, width: Int) -> String {
        if width <= 1 {
            return String(format: "%04X-01-%02X", Int(address), value & 0xFF)
        }
        return String(format: "%04X-02-%04X", Int(address), value & 0xFFFF)
    }
}

// MARK: - 存档

/// 存档文件编解码：魔数 + ROM 校验 + 帧数 + RLE 压过的按键日志。
enum SaveCodec {
    static let magic: [UInt8] = Array("NESSAVE1".utf8)

    /// FNV-1a，用来确认存档和 ROM 是同一个游戏。
    static func hash(_ bytes: [UInt8]) -> UInt32 {
        var value: UInt32 = 2166136261
        for byte in bytes {
            value ^= UInt32(byte)
            value = value &* 16777619
        }
        return value
    }

    static func encode(inputs: [UInt8], romHash: UInt32) -> Data {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(inputs.count / 4 + 16)
        bytes.append(contentsOf: magic)
        appendUInt32(romHash, to: &bytes)
        appendUInt32(UInt32(inputs.count), to: &bytes)

        var index = 0
        while index < inputs.count {
            let value = inputs[index]
            var run = 1
            while index + run < inputs.count, inputs[index + run] == value, run < 255 {
                run += 1
            }
            bytes.append(value)
            bytes.append(UInt8(run))
            index += run
        }
        return Data(bytes)
    }

    static func decode(_ data: Data) -> (inputs: [UInt8], romHash: UInt32)? {
        let bytes = [UInt8](data)
        guard bytes.count >= 16 else { return nil }
        guard Array(bytes[0..<8]) == magic else { return nil }
        let hash = readUInt32(bytes, at: 8)
        let frames = Int(readUInt32(bytes, at: 12))

        var inputs: [UInt8] = []
        inputs.reserveCapacity(frames)
        var index = 16
        while index + 1 < bytes.count {
            let value = bytes[index]
            let run = Int(bytes[index + 1])
            if run > 0 {
                inputs.append(contentsOf: repeatElement(value, count: run))
            }
            index += 2
        }
        guard inputs.count >= frames else { return nil }
        if inputs.count > frames {
            inputs.removeLast(inputs.count - frames)
        }
        return (inputs, hash)
    }

    private static func appendUInt32(_ value: UInt32, to bytes: inout [UInt8]) {
        bytes.append(UInt8(value & 0xFF))
        bytes.append(UInt8((value >> 8) & 0xFF))
        bytes.append(UInt8((value >> 16) & 0xFF))
        bytes.append(UInt8((value >> 24) & 0xFF))
    }

    private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }
}

/// 一个存档位的信息。
struct SaveSlotInfo: Identifiable {
    let id: Int
    let date: Date?
    let frames: Int

    var occupied: Bool {
        date != nil
    }

    var framesText: String {
        let total = Double(frames) / 60.0
        let minutes = Int(total) / 60
        let seconds = Int(total) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    var dateText: String {
        guard let date else { return "空存档位" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hans_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }
}

/// 存档位读写。每个游戏一个目录，默认 4 个手动位 + 1 个自动位。
final class SaveStateStore {
    static let shared = SaveStateStore()

    static let manualSlotCount = 4
    static let autoSlot = 0

    private let root: URL

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        root = base.appendingPathComponent("Saves", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private func directory(for key: String) -> URL {
        let safeKey = key.replacingOccurrences(of: "/", with: "_")
        let url = root.appendingPathComponent(safeKey, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func fileURL(for key: String, slot: Int) -> URL {
        directory(for: key).appendingPathComponent("slot\(slot).sav")
    }

    @discardableResult
    func save(inputs: [UInt8], romHash: UInt32, key: String, slot: Int) -> Bool {
        let data = SaveCodec.encode(inputs: inputs, romHash: romHash)
        do {
            try data.write(to: fileURL(for: key, slot: slot), options: .atomic)
            return true
        } catch {
            return false
        }
    }

    func load(key: String, slot: Int, romHash: UInt32) -> [UInt8]? {
        guard let data = try? Data(contentsOf: fileURL(for: key, slot: slot)) else { return nil }
        guard let decoded = SaveCodec.decode(data) else { return nil }
        guard decoded.romHash == romHash else { return nil }
        return decoded.inputs
    }

    func info(key: String, slot: Int) -> SaveSlotInfo {
        let url = fileURL(for: key, slot: slot)
        guard let data = try? Data(contentsOf: url), let decoded = SaveCodec.decode(data) else {
            return SaveSlotInfo(id: slot, date: nil, frames: 0)
        }
        let date = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? nil
        return SaveSlotInfo(id: slot, date: date, frames: decoded.inputs.count)
    }

    func delete(key: String, slot: Int) {
        try? FileManager.default.removeItem(at: fileURL(for: key, slot: slot))
    }

    var hasAutoSave: Bool {
        false
    }
}

// MARK: - ZIP 读取（导入压缩包用）

/// 极简 ZIP 解析：只做「从一个 zip 里把 .nes 取出来」这一件事。
/// 支持普通压缩（deflate）和仅存储（stored），Zip64 / 加密包会明确报错。
enum ZipReader {
    struct Entry {
        let name: String
        let data: Data
    }

    enum ZipError: LocalizedError {
        case notZip
        case unsupported
        case corrupt

        var errorDescription: String? {
            switch self {
            case .notZip: return "这不是有效的 ZIP 压缩包"
            case .unsupported: return "这个压缩包用了暂不支持的方式（加密或 Zip64）"
            case .corrupt: return "压缩包里的数据读不出来，可能已经损坏"
            }
        }
    }

    /// 取出压缩包里所有 .nes 文件。
    /// 很多下载站的包是「外层 zip 里再套一个 zip」，所以这里会往里再翻一层，最多翻三层。
    static func nesFiles(in data: Data) throws -> [Entry] {
        try nesFiles(in: data, depth: 0)
    }

    private static func nesFiles(in data: Data, depth: Int) throws -> [Entry] {
        let top = try entries(in: data)
        let direct = top.filter { $0.name.lowercased().hasSuffix(".nes") }
        if !direct.isEmpty { return direct }
        guard depth < 3 else { return direct }

        var nested: [Entry] = []
        for entry in top where entry.name.lowercased().hasSuffix(".zip") {
            if let inner = try? nesFiles(in: entry.data, depth: depth + 1) {
                // 内层文件名带上外层目录名，避免同名互相覆盖显示。
                nested.append(contentsOf: inner)
            }
        }
        return nested
    }

    static func entries(in data: Data) throws -> [Entry] {
        let bytes = [UInt8](data)
        guard bytes.count > 22 else { throw ZipError.notZip }

        // 从尾部往前找 EOCD（0x06054b50），最多找 66KB
        var eocd = -1
        let lowerBound = max(0, bytes.count - 66_000)
        var scan = bytes.count - 22
        while scan >= lowerBound {
            if bytes[scan] == 0x50, bytes[scan + 1] == 0x4B,
               bytes[scan + 2] == 0x05, bytes[scan + 3] == 0x06 {
                eocd = scan
                break
            }
            scan -= 1
        }
        guard eocd >= 0 else { throw ZipError.notZip }

        let total = Int(u16(bytes, eocd + 10))
        let directoryOffset = Int(u32(bytes, eocd + 16))
        guard directoryOffset > 0, directoryOffset < bytes.count else { throw ZipError.corrupt }

        var result: [Entry] = []
        var cursor = directoryOffset

        for _ in 0..<total {
            guard cursor + 46 <= bytes.count, u32(bytes, cursor) == 0x0201_4B50 else {
                throw ZipError.corrupt
            }
            let method = u16(bytes, cursor + 10)
            let compressedSize = Int(u32(bytes, cursor + 20))
            let uncompressedSize = Int(u32(bytes, cursor + 24))
            let nameLength = Int(u16(bytes, cursor + 28))
            let extraLength = Int(u16(bytes, cursor + 30))
            let commentLength = Int(u16(bytes, cursor + 32))
            let localOffset = Int(u32(bytes, cursor + 42))

            guard cursor + 46 + nameLength <= bytes.count else { throw ZipError.corrupt }
            let nameData = Data(bytes[(cursor + 46)..<(cursor + 46 + nameLength)])
            let name = decodeName(nameData)
            cursor += 46 + nameLength + extraLength + commentLength

            // 目录项和 macOS 的元数据跳过
            if name.hasSuffix("/") || name.contains("__MACOSX") { continue }

            guard localOffset + 30 <= bytes.count,
                  u32(bytes, localOffset) == 0x0403_4B50 else { throw ZipError.corrupt }
            let localNameLength = Int(u16(bytes, localOffset + 26))
            let localExtraLength = Int(u16(bytes, localOffset + 28))
            let dataStart = localOffset + 30 + localNameLength + localExtraLength
            guard dataStart + compressedSize <= bytes.count else { throw ZipError.corrupt }
            let payload = Data(bytes[dataStart..<(dataStart + compressedSize)])

            switch method {
            case 0:
                result.append(Entry(name: name, data: payload))
            case 8:
                #if canImport(Compression)
                result.append(Entry(name: name, data: try inflate(payload, expected: uncompressedSize)))
                #else
                throw ZipError.unsupported
                #endif
            default:
                throw ZipError.unsupported
            }
        }
        return result
    }

    /// 文件名编码：先按 UTF-8，再按 GBK（Windows 压的中文包常是 GBK）。
    private static func decodeName(_ data: Data) -> String {
        if let text = String(data: data, encoding: .utf8) { return text }
        #if os(iOS)
        let gbk = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        )
        if let text = String(data: data, encoding: String.Encoding(rawValue: gbk)) { return text }
        #endif
        return String(decoding: data, as: UTF8.self)
    }

    private static func u16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func u32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    #if canImport(Compression)
    /// raw deflate 解压；解不出来就加大缓冲区再试几次。
    private static func inflate(_ payload: Data, expected: Int) throws -> Data {
        guard !payload.isEmpty else { return Data() }
        var capacity = max(expected, max(64, payload.count * 4))
        while capacity <= 256 * 1024 * 1024 {
            var output = Data(count: capacity)
            let written = output.withUnsafeMutableBytes { destination -> Int in
                payload.withUnsafeBytes { source -> Int in
                    guard let destinationBase = destination.bindMemory(to: UInt8.self).baseAddress,
                          let sourceBase = source.bindMemory(to: UInt8.self).baseAddress else {
                        return 0
                    }
                    return compression_decode_buffer(
                        destinationBase, destination.count,
                        sourceBase, source.count,
                        nil, COMPRESSION_ZLIB
                    )
                }
            }
            if written > 0 {
                output.removeSubrange(written..<output.count)
                return output
            }
            capacity *= 4
        }
        throw ZipError.corrupt
    }
    #endif
}

// MARK: - 每个游戏各自的按键布局

/// 每个游戏一套手柄布局：按键位置、大小、透明度、单发/连发、组合键都跟着游戏走。
/// 没单独调过的游戏用「默认布局」，也就是设置页里那一套。
final class PadLayoutStore {
    static let shared = PadLayoutStore()

    private let layoutsKey = "nes.padLayouts.byGame"
    private let defaultKey = "nes.padLayouts.default"

    /// 当前正在玩的游戏（用 ROM 的 storedName 当键）；nil 表示不在游戏里，改动写进默认布局。
    private(set) var activeGameKey: String?

    private var map: [String: PadLayout] = [:]
    private var storedDefault: PadLayout?

    private init() {
        if let data = UserDefaults.standard.data(forKey: layoutsKey),
           let decoded = try? JSONDecoder().decode([String: PadLayout].self, from: data) {
            map = decoded
        }
        if let data = UserDefaults.standard.data(forKey: defaultKey),
           let decoded = try? JSONDecoder().decode(PadLayout.self, from: data) {
            storedDefault = decoded
        }
    }

    var defaultLayout: PadLayout {
        storedDefault ?? SettingsStore.shared.settings.layout
    }

    func hasCustomLayout(forGame key: String) -> Bool { map[key] != nil }

    func layout(forGame key: String) -> PadLayout? { map[key] }

    /// 进游戏时调用：把这个游戏自己的布局交给界面。
    @discardableResult
    func activate(gameKey: String) -> PadLayout {
        activeGameKey = gameKey
        return map[gameKey] ?? defaultLayout
    }

    func deactivate() {
        activeGameKey = nil
    }

    /// 单独把这个游戏的布局改回默认（不影响别的游戏）。
    func resetLayout(forGame key: String) {
        map.removeValue(forKey: key)
        save()
    }

    /// 界面里改了布局就调这里：在游戏里写进这个游戏，不在游戏里就更新默认布局。
    /// 和默认布局一模一样的就不单独存，这样以后改默认布局，没自己调过的游戏会跟着变。
    func captureActive(_ layout: PadLayout) {
        if let key = activeGameKey {
            let encoded = try? JSONEncoder().encode(layout)
            let defaultEncoded = try? JSONEncoder().encode(defaultLayout)
            if let encoded, let defaultEncoded, encoded == defaultEncoded {
                map.removeValue(forKey: key)
            } else {
                map[key] = layout
            }
        } else {
            storedDefault = layout
        }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(map) {
            UserDefaults.standard.set(data, forKey: layoutsKey)
        }
        if let data = try? JSONEncoder().encode(storedDefault) {
            UserDefaults.standard.set(data, forKey: defaultKey)
        }
    }

    // MARK: 备份用

    func exportData() -> Data? {
        struct Payload: Codable {
            var `default`: PadLayout
            var games: [String: PadLayout]
        }
        return try? JSONEncoder().encode(Payload(default: defaultLayout, games: map))
    }

    @discardableResult
    func importData(_ data: Data) -> Bool {
        struct Payload: Codable {
            var `default`: PadLayout?
            var games: [String: PadLayout]?
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return false }
        if let value = payload.default { storedDefault = value }
        if let games = payload.games { map.merge(games) { _, new in new } }
        save()
        return true
    }
}

// MARK: - 打 zip（只存不压，够快也够小）

enum ZipWriter {
    /// 把几个文件打成一个 zip。游戏文件本来就只有几十 KB，不压缩换速度。
    static func archive(_ files: [(name: String, data: Data)]) -> Data {
        var output = Data()
        var directory = Data()

        for file in files {
            let nameBytes = Array(file.name.utf8)
            let crc = crc32(file.data)
            let size = UInt32(file.data.count)
            let offset = UInt32(output.count)

            output.append(contentsOf: [0x50, 0x4B, 0x03, 0x04])
            output.appendLE16(20)
            output.appendLE16(0x0800)          // 文件名按 UTF-8
            output.appendLE16(0)               // 不压缩
            output.appendLE16(0)               // 时间
            output.appendLE16(0x21)            // 日期（1980-01-01）
            output.appendLE32(crc)
            output.appendLE32(size)
            output.appendLE32(size)
            output.appendLE16(UInt16(nameBytes.count))
            output.appendLE16(0)
            output.append(contentsOf: nameBytes)
            output.append(file.data)

            directory.append(contentsOf: [0x50, 0x4B, 0x01, 0x02])
            directory.appendLE16(20)           // 创建版本
            directory.appendLE16(20)           // 需要版本
            directory.appendLE16(0x0800)
            directory.appendLE16(0)
            directory.appendLE16(0)
            directory.appendLE16(0x21)
            directory.appendLE32(crc)
            directory.appendLE32(size)
            directory.appendLE32(size)
            directory.appendLE16(UInt16(nameBytes.count))
            directory.appendLE16(0)
            directory.appendLE16(0)
            directory.appendLE16(0)
            directory.appendLE16(0)
            directory.appendLE32(0)
            directory.appendLE32(offset)
            directory.append(contentsOf: nameBytes)
        }

        let directoryOffset = UInt32(output.count)
        output.append(directory)
        output.append(contentsOf: [0x50, 0x4B, 0x05, 0x06])
        output.appendLE16(0)
        output.appendLE16(0)
        output.appendLE16(UInt16(files.count))
        output.appendLE16(UInt16(files.count))
        output.appendLE32(UInt32(directory.count))
        output.appendLE32(directoryOffset)
        output.appendLE16(0)
        return output
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1
            }
        }
        return crc ^ 0xFFFF_FFFF
    }
}

private extension Data {
    mutating func appendLE16(_ value: UInt16) {
        append(contentsOf: [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)])
    }

    mutating func appendLE32(_ value: UInt32) {
        append(contentsOf: [
            UInt8(value & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 24) & 0xFF)
        ])
    }
}

// MARK: - 导出与分享

/// 要分享的文件（sheet(item:) 需要 Identifiable）。
struct ShareFile: Identifiable {
    let id = UUID()
    let url: URL
}

enum GameExporter {
    /// 把游戏 ROM 复制成「游戏名.nes」，放到临时目录准备分享。
    static func singleFile(for game: LocalGame, romURL: URL) throws -> URL {
        let data = try Data(contentsOf: romURL)
        return try temporaryFile(named: safeName(game.title) + ".nes", data: data)
    }

    /// 把多个游戏打成一个 zip 分享（文件名用显示名，方便在别的设备里认出来）。
    static func archive(for games: [LocalGame], romURL: (LocalGame) -> URL) throws -> URL {
        var files: [(name: String, data: Data)] = []
        var used = Set<String>()
        for game in games {
            guard let data = try? Data(contentsOf: romURL(game)) else { continue }
            var name = safeName(game.title)
            if used.contains(name.lowercased()) { name += "-" + game.storedName.prefix(4) }
            used.insert(name.lowercased())
            files.append((name + ".nes", data))
        }
        guard !files.isEmpty else { throw BackupError.emptySelection }
        let data = ZipWriter.archive(files)
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd-HHmm"
        return try temporaryFile(named: "NES游戏-\(stamp.string(from: Date())).zip", data: data)
    }

    static func temporaryFile(named name: String, data: Data) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("NESGameExport", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: url)
        try data.write(to: url, options: .atomic)
        return url
    }

    static func safeName(_ value: String) -> String {
        let cleaned = value
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "未命名游戏" : cleaned
    }
}

enum BackupError: LocalizedError {
    case emptySelection
    case notBackup
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .emptySelection: return "没有可导出的游戏文件。"
        case .notBackup: return "这不是本 App 的备份文件（需要在设置里「备份」生成的那个 zip）。"
        case .writeFailed: return "写入失败，可能是本机空间不够。"
        }
    }
}

// MARK: - 备份与恢复

enum BackupService {
    private static var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private static var gamesDir: URL {
        documentsURL.appendingPathComponent("NESGames", isDirectory: true)
    }

    private static var supportURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    private static var savesDir: URL {
        supportURL.appendingPathComponent("Saves", isDirectory: true)
    }

    /// 打一个备份包：游戏 ROM + 游戏库索引 + 全部设置 + 每个游戏的按键布局 + 所有存档。
    static func makeBackup() throws -> URL {
        var files: [(name: String, data: Data)] = []
        let manager = FileManager.default

        // 1. 游戏 ROM
        let roms = (try? manager.contentsOfDirectory(at: gamesDir, includingPropertiesForKeys: nil)) ?? []
        var gameCount = 0
        for url in roms where url.pathExtension.lowercased() == "nes" {
            guard let data = try? Data(contentsOf: url) else { continue }
            files.append(("games/" + url.lastPathComponent, data))
            gameCount += 1
        }

        // 2. 游戏库索引
        if let data = try? Data(contentsOf: supportURL.appendingPathComponent("nes-library.json")) {
            files.append(("library.json", data))
        }

        // 3. 设置
        if let data = try? JSONEncoder().encode(SettingsStore.shared.settings) {
            files.append(("settings.json", data))
        }

        // 4. 每个游戏的按键布局
        if let data = PadLayoutStore.shared.exportData() {
            files.append(("layouts.json", data))
        }

        // 5. 存档（每个游戏一个目录）
        let saveKeys = (try? manager.contentsOfDirectory(at: savesDir, includingPropertiesForKeys: nil)) ?? []
        var saveCount = 0
        for keyDir in saveKeys {
            let slots = (try? manager.contentsOfDirectory(at: keyDir, includingPropertiesForKeys: nil)) ?? []
            for slot in slots where slot.pathExtension.lowercased() == "sav" {
                guard let data = try? Data(contentsOf: slot) else { continue }
                files.append(("saves/" + keyDir.lastPathComponent + "/" + slot.lastPathComponent, data))
                saveCount += 1
            }
        }

        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd-HHmm"
        let readme = """
        NES Game 备份
        备份时间：\(Date())
        游戏：\(gameCount) 个
        存档：\(saveCount) 个
        内容：games/（游戏 ROM）、library.json（游戏库索引）、settings.json（设置）、layouts.json（每个游戏的按键布局）、saves/（存档）

        恢复方法：打开 App → 设置 → 备份与恢复 → 从备份恢复，选中这个 zip。
        """
        files.append(("readme.txt", Data(readme.utf8)))

        guard gameCount > 0 || saveCount > 0 else { throw BackupError.emptySelection }
        let data = ZipWriter.archive(files)
        return try GameExporter.temporaryFile(named: "NESGame备份-\(stamp.string(from: Date())).zip", data: data)
    }

    /// 从备份包恢复；只覆盖同名的游戏和存档，不会删掉现在库里多出来的东西。
    @MainActor
    @discardableResult
    static func restore(from url: URL) throws -> (games: Int, saves: Int) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: url)
        let entries = try ZipReader.entries(in: data)
        guard entries.contains(where: { $0.name.hasSuffix("readme.txt") || $0.name == "library.json" }) else {
            throw BackupError.notBackup
        }

        let manager = FileManager.default
        try? manager.createDirectory(at: gamesDir, withIntermediateDirectories: true)
        try? manager.createDirectory(at: savesDir, withIntermediateDirectories: true)

        var games = 0
        var saves = 0
        for entry in entries {
            let name = entry.name
            if name.hasPrefix("games/") && name.lowercased().hasSuffix(".nes") {
                let fileName = (name as NSString).lastPathComponent
                guard !fileName.isEmpty else { continue }
                try? entry.data.write(to: gamesDir.appendingPathComponent(fileName), options: .atomic)
                games += 1
            } else if name.hasPrefix("saves/") && name.lowercased().hasSuffix(".sav") {
                let parts = name.split(separator: "/").map(String.init)
                guard parts.count == 3 else { continue }
                let folder = savesDir.appendingPathComponent(parts[1], isDirectory: true)
                try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
                try? entry.data.write(to: folder.appendingPathComponent(parts[2]), options: .atomic)
                saves += 1
            } else if name == "library.json" {
                try? entry.data.write(to: supportURL.appendingPathComponent("nes-library.json"), options: .atomic)
            } else if name == "settings.json" {
                if let settings = try? JSONDecoder().decode(AppSettings.self, from: entry.data) {
                    SettingsStore.shared.replace(with: settings)
                }
            } else if name == "layouts.json" {
                PadLayoutStore.shared.importData(entry.data)
            }
        }

        GameLibrary.shared.refresh()
        return (games, saves)
    }
}

// MARK: - 检测更新（读 GitHub Releases）

struct RemoteRelease {
    let tag: String
    let notes: String
    let assetURL: URL
    let publishedAt: Date
    let size: Int
}

enum UpdateChecker {
    static let repository = "ways0210/NES_game"

    static var currentVersionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(version)（build \(build)）"
    }

    /// 这个 App 的编译时间（= 本机安装的版本时间），用可执行文件时间当参考。
    static var buildDate: Date? {
        guard let executable = Bundle.main.executableURL else { return nil }
        let attributes = try? FileManager.default.attributesOfItem(atPath: executable.path)
        return attributes?[.modificationDate] as? Date
    }

    static var buildDateText: String {
        guard let date = buildDate else { return "未知" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hans_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    static func fetchLatest() async throws -> RemoteRelease {
        guard let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else {
            throw UpdateError.badResponse
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("NESGame/\(currentVersionText)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw UpdateError.badResponse
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UpdateError.badResponse
        }
        let tag = json["tag_name"] as? String ?? ""
        let notes = (json["body"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let published = (json["published_at"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) } ?? Date()
        let assets = json["assets"] as? [[String: Any]] ?? []
        guard let asset = assets.first(where: { ($0["name"] as? String)?.lowercased().hasSuffix(".ipa") == true })
                ?? assets.first,
              let link = asset["browser_download_url"] as? String,
              let assetURL = URL(string: link) else {
            throw UpdateError.noAsset
        }
        let size = asset["size"] as? Int ?? 0
        return RemoteRelease(
            tag: tag,
            notes: String(notes.prefix(900)),
            assetURL: assetURL,
            publishedAt: published,
            size: size
        )
    }

    /// 线上版本比本机装的新吗（发布晚于本机编译时间就算新版本）。
    static func isNewer(_ release: RemoteRelease) -> Bool {
        guard let build = buildDate else { return false }
        return release.publishedAt.timeIntervalSince(build) > 120
    }

    static func download(_ release: RemoteRelease) async throws -> URL {
        var request = URLRequest(url: release.assetURL)
        request.timeoutInterval = 300
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        let (temporary, response) = try await URLSession.shared.download(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            try? FileManager.default.removeItem(at: temporary)
            throw UpdateError.downloadFailed
        }
        let name = "NESGame-\(release.tag).ipa"
        let target = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: temporary, to: target)
        return target
    }

    enum UpdateError: LocalizedError {
        case badResponse
        case noAsset
        case downloadFailed

        var errorDescription: String? {
            switch self {
            case .badResponse: return "连不上 GitHub，检查下网络或稍后再试。"
            case .noAsset: return "这个版本里没找到 ipa 文件。"
            case .downloadFailed: return "ipa 下载失败，再试一次。"
            }
        }
    }
}
