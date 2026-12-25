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
        y: Double = 0.2,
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
    }

    /// 整体覆盖。
    func replace(with newValue: AppSettings) {
        settings = newValue
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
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

/// 把金手指补丁写进 ROM。
enum ROMPatcher {
    struct Result {
        var rom: [UInt8]
        var applied: Int
        var skipped: Int
    }

    /// 读取 iNES 头信息，返回 PRG 数据起点与大小。
    static func prgInfo(_ rom: [UInt8]) -> (start: Int, size: Int)? {
        guard rom.count >= 16 else { return nil }
        let hasTrainer = (rom[6] & 0x04) != 0
        let start = 16 + (hasTrainer ? 512 : 0)
        guard start < rom.count else { return nil }

        var size = Int(rom[4]) * 0x4000
        let available = rom.count - start
        if size <= 0 || size > available {
            size = available
        }
        return (start, size)
    }

    /// Game Genie 是拦截 CPU 地址总线，所以同一个地址偏移在每一个 16KB bank 上都要生效。
    static func apply(_ patches: [CheatPatch], to rom: [UInt8]) -> Result {
        guard !patches.isEmpty else { return Result(rom: rom, applied: 0, skipped: 0) }
        guard let info = prgInfo(rom) else { return Result(rom: rom, applied: 0, skipped: patches.count) }

        var output = rom
        var applied = 0
        var skipped = 0
        let bankCount = max(1, info.size / 0x4000)

        for patch in patches {
            let offsetInBank = Int(patch.address & 0x3FFF)
            var hit = false
            for bank in 0..<bankCount {
                let index = info.start + bank * 0x4000 + offsetInBank
                guard index < info.start + info.size, index < output.count else { continue }
                if let compare = patch.compare, output[index] != compare { continue }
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


// MARK: - 内置码库

/// 内置的一条示例金手指。只放能交叉核对过的码，标清楚来源，随时可删。
struct CheatPreset: Identifiable {
    let id: String
    let game: String
    /// 文件名里出现这些字样就认为对上了。
    let aliases: [String]
    let name: String
    let code: String
    let note: String

    /// 只有字母的 6/8 位是 Game Genie（改 ROM），带数字和横杠的是内存码。
    var kind: CheatKind {
        let letters = "APZLGITYEOXUKSVN"
        let trimmed = code.uppercased().trimmingCharacters(in: .whitespaces)
        if trimmed.count >= 6, trimmed.allSatisfy({ letters.contains($0) }) {
            return .gameGenie
        }
        return .ram
    }

    var kindText: String {
        kind == .gameGenie ? "改 ROM" : "改内存"
    }
}

enum CheatPresetLibrary {
    static let all: [CheatPreset] = [
        CheatPreset(
            id: "smb-0",
            game: "超级马里奥兄弟",
            aliases: ["超级马里奥兄弟", "马里奥兄弟", "马里奥", "超级玛丽", "mario bros", "mario"],
            name: "无限生命",
            code: "SXIOPO",
            note: "马里奥和路易都是无限条命"
        ),
        CheatPreset(
            id: "smb-1",
            game: "超级马里奥兄弟",
            aliases: ["超级马里奥兄弟", "马里奥兄弟", "mario bros", "mario"],
            name: "保持变大形态",
            code: "AATLGZ",
            note: "被打到也不会变小"
        ),
        CheatPreset(
            id: "smb2-0",
            game: "超级马里奥 USA",
            aliases: ["超级马里奥usa", "马里奥usa", "smb2"],
            name: "无限生命",
            code: "SZNESXVK",
            note: "美版超级马里奥 2"
        ),
        CheatPreset(
            id: "drmario-0",
            game: "Dr. Mario 俄罗斯方块医生",
            aliases: ["drmario", "玛丽医生", "俄罗斯方块医生"],
            name: "三色即可消行",
            code: "ZEXPYGLA",
            note: "一行只要三个同色就能消"
        ),
        CheatPreset(
            id: "gnc-0",
            game: "魔界村",
            aliases: ["魔界村", "ghosts", "goblins"],
            name: "开局特殊武器",
            code: "GOSSIP",
            note: "出生自带一种奇特武器"
        ),
        CheatPreset(
            id: "jackal-0",
            game: "赤色要塞",
            aliases: ["赤色要塞"],
            name: "无敌",
            code: "0052-02-FF",
            note: "关掉后恢复正常"
        ),
        CheatPreset(
            id: "contra3-0",
            game: "魂斗罗3",
            aliases: ["魂斗罗3", "魂斗罗4", "魂斗罗三代"],
            name: "1P 人数 9",
            code: "0091-01-09",
            note: ""
        ),
        CheatPreset(
            id: "contra3-1",
            game: "魂斗罗3",
            aliases: ["魂斗罗3", "魂斗罗4", "魂斗罗三代"],
            name: "1P 炸弹数 9",
            code: "0093-01-09",
            note: ""
        ),
        CheatPreset(
            id: "contra3-2",
            game: "魂斗罗3",
            aliases: ["魂斗罗3", "魂斗罗4", "魂斗罗三代"],
            name: "1P 隐身无敌",
            code: "0315-01-0C",
            note: "画面里看不见但不会死"
        ),
        CheatPreset(
            id: "contra3-3",
            game: "魂斗罗3",
            aliases: ["魂斗罗3", "魂斗罗4", "魂斗罗三代"],
            name: "1P 固定枪型",
            code: "0312-01-01",
            note: ""
        ),
        CheatPreset(
            id: "kage-0",
            game: "赤影战士",
            aliases: ["赤影战士", "水上魂斗罗"],
            name: "HP 满",
            code: "06F0-01-10",
            note: ""
        ),
        CheatPreset(
            id: "kage-1",
            game: "赤影战士",
            aliases: ["赤影战士", "水上魂斗罗"],
            name: "武器 长矛",
            code: "06B2-01-03",
            note: ""
        ),
        CheatPreset(
            id: "kage-2",
            game: "赤影战士",
            aliases: ["赤影战士", "水上魂斗罗"],
            name: "武器 最强",
            code: "0680-01-0C",
            note: ""
        ),
        CheatPreset(
            id: "kage-3",
            game: "赤影战士",
            aliases: ["赤影战士", "水上魂斗罗"],
            name: "手里剑",
            code: "0662-01-14",
            note: ""
        ),
        CheatPreset(
            id: "snowbros-0",
            game: "雪人兄弟",
            aliases: ["雪人兄弟", "雪山兄弟"],
            name: "1P 人数 10",
            code: "0076-01-0A",
            note: ""
        ),
        CheatPreset(
            id: "snowbros-1",
            game: "雪人兄弟",
            aliases: ["雪人兄弟", "雪山兄弟"],
            name: "2P 人数 10",
            code: "0077-01-0A",
            note: ""
        ),
        CheatPreset(
            id: "snowbros-2",
            game: "雪人兄弟",
            aliases: ["雪人兄弟", "雪山兄弟"],
            name: "1P 攻击力上升",
            code: "0369-01-07",
            note: ""
        ),
        CheatPreset(
            id: "snowbros-3",
            game: "雪人兄弟",
            aliases: ["雪人兄弟", "雪山兄弟"],
            name: "1P 无敌",
            code: "03D2-01-01",
            note: ""
        ),
        CheatPreset(
            id: "dd2-0",
            game: "双截龙2",
            aliases: ["双截龙2", "双截龙ii"],
            name: "人数 10",
            code: "0432:0A",
            note: ""
        ),
        CheatPreset(
            id: "dd3-0",
            game: "双截龙3",
            aliases: ["双截龙3", "双截龙iii"],
            name: "HP 满",
            code: "045D:64",
            note: ""
        ),
        CheatPreset(
            id: "dd3-1",
            game: "双截龙3",
            aliases: ["双截龙3", "双截龙iii"],
            name: "双截棍数量",
            code: "06DF:63",
            note: ""
        ),
        CheatPreset(
            id: "dd3-2",
            game: "双截龙3",
            aliases: ["双截龙3", "双截龙iii"],
            name: "飞镖数量",
            code: "06E1:63",
            note: ""
        ),
        CheatPreset(
            id: "ng1-0",
            game: "忍者龙剑传",
            aliases: ["忍者龙剑传1", "忍者龙剑传一代", "ninja gaiden 1"],
            name: "无敌",
            code: "0095-01-09",
            note: ""
        ),
        CheatPreset(
            id: "ng2-0",
            game: "忍者龙剑传2",
            aliases: ["忍者龙剑传2", "忍者龙剑传ii", "ninja gaiden 2"],
            name: "无敌",
            code: "0068-01-2F",
            note: ""
        ),
        CheatPreset(
            id: "ng3-0",
            game: "忍者龙剑传3",
            aliases: ["忍者龙剑传3", "忍者龙剑传iii", "ninja gaiden 3"],
            name: "无敌",
            code: "00AD-01-0A",
            note: ""
        ),
        CheatPreset(
            id: "ng3-1",
            game: "忍者龙剑传3",
            aliases: ["忍者龙剑传3", "忍者龙剑传iii", "ninja gaiden 3"],
            name: "时间不减",
            code: "00C7-01-09",
            note: ""
        ),
        CheatPreset(
            id: "chipdale-0",
            game: "松鼠大战",
            aliases: ["松鼠大战", "松鼠大作战"],
            name: "1P 人数不减",
            code: "05B6-01-82",
            note: ""
        ),
        CheatPreset(
            id: "chipdale-1",
            game: "松鼠大战",
            aliases: ["松鼠大战", "松鼠大作战"],
            name: "1P 闪烁无敌",
            code: "005E-01-11",
            note: ""
        ),
        CheatPreset(
            id: "chipdale2-0",
            game: "松鼠大战II",
            aliases: ["松鼠大战2", "松鼠大战ii", "松鼠大作战2"],
            name: "1P 无敌",
            code: "00D8-01-0A",
            note: ""
        ),
        CheatPreset(
            id: "chipdale2-1",
            game: "松鼠大战II",
            aliases: ["松鼠大战2", "松鼠大战ii", "松鼠大作战2"],
            name: "直接选关",
            code: "0072-01-02",
            note: ""
        ),
        CheatPreset(
            id: "tank90-0",
            game: "烟山90坦克",
            aliases: ["烟山90坦克", "90坦克", "坦克大战"],
            name: "P1 生命 100",
            code: "0051-01-64",
            note: ""
        ),
        CheatPreset(
            id: "tank90-1",
            game: "烟山90坦克",
            aliases: ["烟山90坦克", "90坦克", "坦克大战"],
            name: "P2 生命 100",
            code: "0052-01-64",
            note: ""
        ),
        CheatPreset(
            id: "tank90-2",
            game: "烟山90坦克",
            aliases: ["烟山90坦克", "90坦克", "坦克大战"],
            name: "P1 防弹罩",
            code: "0089-01-10",
            note: ""
        ),
        CheatPreset(
            id: "tank90-3",
            game: "烟山90坦克",
            aliases: ["烟山90坦克", "90坦克", "坦克大战"],
            name: "基地变钢墙",
            code: "0045-01-02",
            note: "老家打不坏"
        ),
        CheatPreset(
            id: "guerrilla-0",
            game: "古巴战士",
            aliases: ["古巴战士", "革命英雄"],
            name: "生命 99",
            code: "0028-01-63",
            note: ""
        ),
        CheatPreset(
            id: "guerrilla-1",
            game: "古巴战士",
            aliases: ["古巴战士", "革命英雄"],
            name: "坦克无限",
            code: "04C2-01-FF",
            note: ""
        ),
        CheatPreset(
            id: "guerrilla-2",
            game: "古巴战士",
            aliases: ["古巴战士", "革命英雄"],
            name: "武器强化",
            code: "0600-01-81",
            note: ""
        ),
        CheatPreset(
            id: "batman1-0",
            game: "蝙蝠侠",
            aliases: ["蝙蝠侠1", "batman"],
            name: "无限血",
            code: "00B7-04-0008",
            note: ""
        ),
        CheatPreset(
            id: "batman1-1",
            game: "蝙蝠侠",
            aliases: ["蝙蝠侠1", "batman"],
            name: "无敌",
            code: "00CC-01-B0",
            note: ""
        ),
        CheatPreset(
            id: "batman1-2",
            game: "蝙蝠侠",
            aliases: ["蝙蝠侠1", "batman"],
            name: "生命",
            code: "00BE-02-0009",
            note: ""
        ),
        CheatPreset(
            id: "batman2-0",
            game: "蝙蝠侠2",
            aliases: ["蝙蝠侠2"],
            name: "无敌",
            code: "0479-01-11",
            note: ""
        ),
        CheatPreset(
            id: "batman3-0",
            game: "蝙蝠侠3",
            aliases: ["蝙蝠侠3"],
            name: "闪烁无敌",
            code: "04C8-01-15",
            note: ""
        ),
        CheatPreset(
            id: "mito-0",
            game: "三目童子",
            aliases: ["三目童子"],
            name: "无敌",
            code: "0074-01-1B",
            note: ""
        ),
        CheatPreset(
            id: "goldaxe-0",
            game: "斧王（战斧）",
            aliases: ["斧王", "战斧", "golden axe"],
            name: "血满",
            code: "0091-01-14",
            note: ""
        ),
        CheatPreset(
            id: "goldaxe-1",
            game: "斧王（战斧）",
            aliases: ["斧王", "战斧", "golden axe"],
            name: "能量满",
            code: "0093-01-14",
            note: ""
        ),
        CheatPreset(
            id: "goldaxe-2",
            game: "斧王（战斧）",
            aliases: ["斧王", "战斧", "golden axe"],
            name: "无敌",
            code: "007D-01-11",
            note: ""
        ),
        CheatPreset(
            id: "gun smoke-0",
            game: "荒野大镖客",
            aliases: ["荒野大镖客"],
            name: "速度升级",
            code: "0078-01-04",
            note: ""
        ),
        CheatPreset(
            id: "gun smoke-1",
            game: "荒野大镖客",
            aliases: ["荒野大镖客"],
            name: "射程升级",
            code: "0079-01-04",
            note: ""
        ),
        CheatPreset(
            id: "gun smoke-2",
            game: "荒野大镖客",
            aliases: ["荒野大镖客"],
            name: "通缉令",
            code: "0049-01-01",
            note: ""
        ),
        CheatPreset(
            id: "hino-0",
            game: "火之鸟",
            aliases: ["火之鸟"],
            name: "无限血",
            code: "0412-03-9900",
            note: ""
        ),
        CheatPreset(
            id: "hino-1",
            game: "火之鸟",
            aliases: ["火之鸟"],
            name: "生命 99",
            code: "0030-02-99",
            note: ""
        ),
        CheatPreset(
            id: "wai wai world-0",
            game: "柯纳米世界",
            aliases: ["柯纳米世界", "科纳米世界", "konami world"],
            name: "弹药 3",
            code: "07DE:03",
            note: ""
        ),
        CheatPreset(
            id: "wai wai world-1",
            game: "柯纳米世界",
            aliases: ["柯纳米世界", "科纳米世界", "konami world"],
            name: "钥匙 1",
            code: "07DF:01",
            note: ""
        ),
        CheatPreset(
            id: "wai wai world-2",
            game: "柯纳米世界",
            aliases: ["柯纳米世界", "科纳米世界", "konami world"],
            name: "全道具",
            code: "07B1:0F",
            note: ""
        ),
        CheatPreset(
            id: "wai wai world-3",
            game: "柯纳米世界",
            aliases: ["柯纳米世界", "科纳米世界", "konami world"],
            name: "全副武器",
            code: "07B2:FF",
            note: ""
        ),
        CheatPreset(
            id: "ninja kid-0",
            game: "龙之忍者",
            aliases: ["龙之忍者"],
            name: "血 10",
            code: "029B-01-0A",
            note: ""
        ),
        CheatPreset(
            id: "ninja kid-1",
            game: "龙之忍者",
            aliases: ["龙之忍者"],
            name: "时间 99",
            code: "0204-01-63",
            note: ""
        ),
        CheatPreset(
            id: "powerblade2-0",
            game: "力量刀锋2（能源战士2）",
            aliases: ["力量刀锋2", "能源战士2", "power blade 2"],
            name: "血 12",
            code: "049A-01-12",
            note: ""
        ),
        CheatPreset(
            id: "powerblade2-1",
            game: "力量刀锋2（能源战士2）",
            aliases: ["力量刀锋2", "能源战士2", "power blade 2"],
            name: "能量 12",
            code: "00A0-01-12",
            note: ""
        ),
        CheatPreset(
            id: "powerblade2-2",
            game: "力量刀锋2（能源战士2）",
            aliases: ["力量刀锋2", "能源战士2", "power blade 2"],
            name: "人数 99",
            code: "009F-01-99",
            note: ""
        ),
        CheatPreset(
            id: "tmnt2-0",
            game: "忍者神龟2",
            aliases: ["忍者神龟2", "忍者龟2", "tmnt2"],
            name: "人数无限",
            code: "006A-02-99",
            note: ""
        ),
        CheatPreset(
            id: "tmnt3-0",
            game: "忍者神龟3",
            aliases: ["忍者神龟3", "忍者龟3", "tmnt3"],
            name: "人数无限",
            code: "006A-01-09",
            note: ""
        ),
        CheatPreset(
            id: "human weapon-0",
            game: "人间兵器",
            aliases: ["人间兵器"],
            name: "无敌",
            code: "06F8-01-02",
            note: ""
        ),
        CheatPreset(
            id: "salamander2-0",
            game: "沙罗曼蛇2",
            aliases: ["沙罗曼蛇2", "沙罗曼蛇ii"],
            name: "无敌",
            code: "0074-01-05",
            note: ""
        ),
        CheatPreset(
            id: "salamander2-1",
            game: "沙罗曼蛇2",
            aliases: ["沙罗曼蛇2", "沙罗曼蛇ii"],
            name: "生命数 99",
            code: "0056-01-63",
            note: ""
        ),
        CheatPreset(
            id: "salamander2-2",
            game: "沙罗曼蛇2",
            aliases: ["沙罗曼蛇2", "沙罗曼蛇ii"],
            name: "透明无敌",
            code: "0506-01-FF",
            note: ""
        ),
        CheatPreset(
            id: "kickmaster-0",
            game: "踢王",
            aliases: ["踢王", "kick master"],
            name: "无敌",
            code: "00D2-01-28",
            note: ""
        ),
        CheatPreset(
            id: "kickmaster-1",
            game: "踢王",
            aliases: ["踢王", "kick master"],
            name: "MP 满",
            code: "00EC-01-69",
            note: ""
        ),
        CheatPreset(
            id: "kickmaster-2",
            game: "踢王",
            aliases: ["踢王", "kick master"],
            name: "人数 10",
            code: "030E-01-0A",
            note: ""
        ),
        CheatPreset(
            id: "kickmaster-3",
            game: "踢王",
            aliases: ["踢王", "kick master"],
            name: "HP 满",
            code: "06B9-01-B0",
            note: ""
        ),
        CheatPreset(
            id: "p.o.w.-0",
            game: "脱狱",
            aliases: ["脱狱", "pow"],
            name: "人数 100",
            code: "043A:64",
            note: ""
        ),
        CheatPreset(
            id: "p.o.w.-1",
            game: "脱狱",
            aliases: ["脱狱", "pow"],
            name: "全能力",
            code: "0438:CA",
            note: ""
        ),
        CheatPreset(
            id: "nekketsu-0",
            game: "热血格斗",
            aliases: ["热血格斗"],
            name: "血不减",
            code: "04C2-02-FFFF",
            note: ""
        ),
        CheatPreset(
            id: "nekketsu-1",
            game: "热血格斗",
            aliases: ["热血格斗"],
            name: "最高等级",
            code: "05B2-01-1D",
            note: ""
        ),
        CheatPreset(
            id: "caveman-0",
            game: "原人",
            aliases: ["原人"],
            name: "闪烁无敌",
            code: "0482-01-05",
            note: ""
        ),
        CheatPreset(
            id: "tomjerry-0",
            game: "猫和老鼠",
            aliases: ["猫和老鼠"],
            name: "命数 9",
            code: "04A2-01-09",
            note: ""
        ),
        CheatPreset(
            id: "tomjerry-1",
            game: "猫和老鼠",
            aliases: ["猫和老鼠"],
            name: "红心 9",
            code: "04A3-01-09",
            note: ""
        ),
        CheatPreset(
            id: "sdfighter-0",
            game: "SD 快打",
            aliases: ["sd快打", "快打旋风", "final fight"],
            name: "人数 9",
            code: "003E:09",
            note: ""
        ),
    ]

    static var games: [String] {
        var seen: [String] = []
        for preset in all where !seen.contains(preset.game) {
            seen.append(preset.game)
        }
        return seen
    }

    static func presets(for game: String) -> [CheatPreset] {
        all.filter { $0.game == game }
    }

    /// 去掉点、空格、括号，避免 "Dr. Mario (U).nes" 这种拼不上。
    static func normalized(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// 按 ROM 文件名猜这个游戏属于码库里的哪一项（猜不准就让用户自己选）。
    static func guessGame(fileName: String) -> String? {
        let target = normalized(fileName)
        var best: (game: String, length: Int)?
        for game in games {
            let presets = presets(for: game)
            for preset in presets {
                for alias in preset.aliases {
                    let key = normalized(alias)
                    guard !key.isEmpty, target.contains(key) else { continue }
                    if best == nil || key.count > best!.length {
                        best = (game, key.count)
                    }
                }
            }
        }
        return best?.game
    }

    /// 这个 ROM 文件名能用到的全部内置码（按游戏名对应，不会把别的游戏码混进来）。
    static func matchedPresets(fileName: String) -> [CheatPreset] {
        guard let game = guessGame(fileName: fileName) else { return [] }
        return presets(for: game)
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
    static func nesFiles(in data: Data) throws -> [Entry] {
        try entries(in: data).filter { $0.name.lowercased().hasSuffix(".nes") }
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
