import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct LocalGame: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String
    var fileName: String
    var storedName: String
    var importedAt: Date? = Date()
    // Optional fields keep older library indexes backward-compatible.
    var isFavorite: Bool?
    var lastPlayedAt: Date?
}

enum GameSortOrder: String, CaseIterable, Identifiable {
    case newest, oldest, nameAZ, nameZA

    var id: String { rawValue }
    var title: String {
        switch self {
        case .newest: return "导入时间：新到旧"
        case .oldest: return "导入时间：旧到新"
        case .nameAZ: return "名称：A–Z"
        case .nameZA: return "名称：Z–A"
        }
    }
}

@MainActor
final class GameLibrary: ObservableObject {
    static let shared = GameLibrary()
    @Published private(set) var games: [LocalGame] = []

    init() {
        _ = gamesURL // 启动时就创建 Documents/NESGames，方便用户从「文件」App 手动放入 ROM。
        loadIndex()
    }

    func refresh() { loadIndex() }

    func toggleFavorite(_ game: LocalGame) {
        guard let index = games.firstIndex(where: { $0.id == game.id }) else { return }
        games[index].isFavorite = !(games[index].isFavorite ?? false)
        saveIndex()
    }

    func markPlayed(_ game: LocalGame) {
        guard let index = games.firstIndex(where: { $0.id == game.id }) else { return }
        games[index].lastPlayedAt = Date()
        saveIndex()
    }

    // ROM 文件放 Documents，开启文件共享后可在「文件 App → 我的 iPhone」中访问。
    private var gamesURL: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = documents.appendingPathComponent("NESGames", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    // 索引单独放 Application Support，避免把管理用 JSON 暴露在文件列表里。
    private var indexURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("nes-library.json")
    }

    /// 导入一个文件：.nes 直接收，.zip 解压后把里面的 .nes 全部收进来。
    /// - Returns: 实际导入的游戏数量。
    @discardableResult
    func importFile(from source: URL, titleHint: String? = nil) throws -> Int {
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }

        switch source.pathExtension.lowercased() {
        case "nes":
            let data = try Data(contentsOf: source)
            let hint = titleHint?.trimmingCharacters(in: .whitespacesAndNewlines)
            try importROMData(
                data,
                originalName: source.lastPathComponent,
                title: (hint?.isEmpty == false) ? hint! : source.deletingPathExtension().lastPathComponent
            )
            return 1

        case "zip":
            let data = try Data(contentsOf: source)
            let entries = try ZipReader.nesFiles(in: data)
            guard !entries.isEmpty else { throw ImportError.emptyArchive }
            // 站点的包常见是压缩包里再套压缩包，里面的 .nes 文件名还是拼音；
            // 在线下载时用游戏的中文名当标题，一个包里多个文件才加序号。
            let hint = titleHint?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            var imported = 0
            for (index, entry) in entries.enumerated() {
                let fileName = (entry.name as NSString).lastPathComponent
                let fallback = (fileName as NSString).deletingPathExtension
                let title: String
                if hint.isEmpty {
                    title = fallback
                } else if entries.count == 1 {
                    title = hint
                } else {
                    title = "\(hint) \(index + 1)"
                }
                do {
                    try importROMData(entry.data, originalName: fileName, title: title)
                    imported += 1
                } catch {
                    continue
                }
            }
            guard imported > 0 else { throw ImportError.invalidROM }
            return imported

        default:
            throw ImportError.unsupportedFile
        }
    }

    /// 校验 iNES 头后落盘。
    func importROMData(_ data: Data, originalName: String, title: String) throws {
        guard data.count >= 16, data.prefix(4) == Data([0x4E, 0x45, 0x53, 0x1A]) else {
            throw ImportError.invalidROM
        }
        let safeName = UUID().uuidString + ".nes"
        try data.write(to: gamesURL.appendingPathComponent(safeName), options: .atomic)
        let game = LocalGame(
            title: title.isEmpty ? "未命名游戏" : title,
            fileName: originalName,
            storedName: safeName,
            importedAt: Date()
        )
        games.insert(game, at: 0)
        saveIndex()
    }

    func delete(_ game: LocalGame) {
        try? FileManager.default.removeItem(at: gamesURL.appendingPathComponent(game.storedName))
        GameGroupStore.assign(game, to: nil)
        games.removeAll { $0.id == game.id }
        saveIndex()
    }

    /// 一次清空当前游戏库，并清理本地封面缓存。
    func deleteAll() {
        for game in games {
            try? FileManager.default.removeItem(at: gamesURL.appendingPathComponent(game.storedName))
        }
        games.removeAll()
        GameGroupStore.clearAssignments()
        saveIndex()
        GameCoverStore.clearCache()
    }

    func romURL(for game: LocalGame) -> URL {
        gamesURL.appendingPathComponent(game.storedName)
    }

    private func loadIndex() {
        let decoded: [LocalGame]
        if let data = try? Data(contentsOf: indexURL),
           let saved = try? JSONDecoder().decode([LocalGame].self, from: data) {
            decoded = saved
        } else {
            decoded = []
        }

        var loaded = decoded.filter { FileManager.default.fileExists(atPath: romURL(for: $0).path) }
        let knownFiles = Set(loaded.map(\.storedName))
        let files = (try? FileManager.default.contentsOfDirectory(
            at: gamesURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        // 用户也可以直接把 ROM 复制到「文件 App/NES Game/NESGames」目录；
        // 下次打开 App 时自动收录，不需要再走一次导入选择器。
        for url in files where url.pathExtension.lowercased() == "nes"
            && !knownFiles.contains(url.lastPathComponent) {
            guard let data = try? Data(contentsOf: url),
                  data.count >= 16,
                  data.prefix(4) == Data([0x4E, 0x45, 0x53, 0x1A]) else { continue }
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
            let importedAt = (attributes?[.creationDate] as? Date)
                ?? (attributes?[.modificationDate] as? Date)
                ?? Date.distantPast
            loaded.append(LocalGame(
                title: url.deletingPathExtension().lastPathComponent,
                fileName: url.lastPathComponent,
                storedName: url.lastPathComponent,
                importedAt: importedAt
            ))
        }

        // 旧版索引没有导入时间：用文件创建/修改时间补齐，避免升级后排序丢失。
        for index in loaded.indices where loaded[index].importedAt == nil {
            let url = romURL(for: loaded[index])
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
            loaded[index].importedAt = (attributes?[.creationDate] as? Date)
                ?? (attributes?[.modificationDate] as? Date)
                ?? Date.distantPast
        }
        games = loaded
        saveIndex()
    }

    func rename(_ game: LocalGame, to newTitle: String) {
        let cleaned = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, let index = games.firstIndex(where: { $0.id == game.id }) else { return }
        // 名称只保存为不带扩展名的显示标题，ROM 文件及其 .nes 后缀完全不动。
        let suffix = ".\(URL(fileURLWithPath: game.fileName).pathExtension)"
        let title = cleaned.lowercased().hasSuffix(suffix.lowercased())
            ? String(cleaned.dropLast(suffix.count))
            : cleaned
        let finalTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !finalTitle.isEmpty else { return }
        games[index].title = finalTitle
        saveIndex()
    }

    private func saveIndex() {
        guard let data = try? JSONEncoder().encode(games) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }

    enum ImportError: LocalizedError {
        case unsupportedFile, invalidROM, emptyArchive
        var errorDescription: String? {
            switch self {
            case .unsupportedFile: return "只支持 .nes 文件和 .zip 压缩包。"
            case .invalidROM: return "文件不是有效的 iNES ROM，或文件已损坏。"
            case .emptyArchive: return "这个压缩包里没有找到 .nes 游戏（有些站用的是 .7z、.rar 或加密包，暂不支持）。"
            }
        }
    }
}

// MARK: - 游戏封面：按原始文件名提取关键词，下载后缓存在本机

enum GameCoverMatcher {
    static func keyword(for game: LocalGame) -> String {
        var name = game.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { name = (game.fileName as NSString).deletingPathExtension }
        name = name
            .replacingOccurrences(of: "－", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "＿", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // 去掉开头的编号。
        name = name.replacingOccurrences(
            of: #"^\s*\d+[、.．_ -]*"#,
            with: "",
            options: .regularExpression
        )

        // 去掉常见游戏分类标签，只处理名称最前面的标签。
        let categories = [
            "动作", "射击", "冒险", "益智", "体育", "竞速", "格斗",
            "角色扮演", "策略", "休闲", "模拟", "闯关", "飞行",
            "赛车", "棋牌", "动作类", "射击类", "其他"
        ]
        for category in categories {
            let prefix = category + " "
            if name.hasPrefix(prefix) {
                name = String(name.dropFirst(prefix.count))
                break
            }
        }

        // 横杠后通常是无限命、加血版、加强版等改版说明。
        if let separator = name.firstIndex(where: { "-_（([".contains($0) }) {
            name = String(name[..<separator])
        }
        return name.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private enum GameCoverStore {
    private static var cacheDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("GameCovers", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func cacheURL(for keyword: String) -> URL {
        let key = Data(keyword.utf8).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "=", with: "")
        return cacheDirectory.appendingPathComponent(key + ".img")
    }

    static func clearCache() {
        try? FileManager.default.removeItem(at: cacheDirectory)
        _ = cacheDirectory
    }

    static func image(for keyword: String) async -> UIImage? {
        guard !keyword.isEmpty else { return nil }
        let destination = cacheURL(for: keyword)
        if let data = try? Data(contentsOf: destination), let image = UIImage(data: data) {
            return image
        }

        guard let searchURL = makeSearchURL(keyword: keyword),
              let (htmlData, _) = try? await URLSession.shared.data(from: searchURL),
              let html = String(data: htmlData, encoding: .utf8) else {
            return nil
        }

        // Bing 图片搜索结果中 murl 是原图地址；只取少量候选，避免无意义地大量下载。
        let normalizedHTML = html
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&amp;", with: "&")
        let pattern = #""murl"\s*:\s*"([^"]+)""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(normalizedHTML.startIndex..., in: normalizedHTML)
        let matches = regex.matches(in: normalizedHTML, range: range)

        for match in matches.prefix(8) {
            guard let valueRange = Range(match.range(at: 1), in: normalizedHTML) else { continue }
            let raw = String(normalizedHTML[valueRange])
                .replacingOccurrences(of: "\\/", with: "/")
                .replacingOccurrences(of: "\\u0026", with: "&")
                .replacingOccurrences(of: "\\u003d", with: "=")
            guard let imageURL = URL(string: raw),
                  let scheme = imageURL.scheme?.lowercased(),
                  scheme == "https" || scheme == "http" else { continue }

            var request = URLRequest(url: imageURL)
            request.timeoutInterval = 12
            request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
            guard let (imageData, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  imageData.count > 1_000,
                  imageData.count < 12 * 1024 * 1024,
                  let image = UIImage(data: imageData) else { continue }

            try? imageData.write(to: destination, options: .atomic)
            return image
        }
        return nil
    }

    private static func makeSearchURL(keyword: String) -> URL? {
        var components = URLComponents(string: "https://www.bing.com/images/search")
        components?.queryItems = [
            URLQueryItem(name: "q", value: "\(keyword) FC NES 游戏封面 box art"),
            URLQueryItem(name: "form", value: "HDRSC3")
        ]
        return components?.url
    }
}

private struct GameCoverView: View {
    let keyword: String
    let coverHeight: CGFloat
    let refreshToken: Int
    @State private var cover: UIImage?
    @State private var isLoading = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(
                        colors: [.indigo.opacity(0.8), .purple.opacity(0.65)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))

                if let cover {
                    Image(uiImage: cover)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                } else {
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(.white.opacity(0.9))
                    if isLoading {
                        ProgressView()
                            .tint(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                            .padding(8)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .frame(height: coverHeight)
        .frame(maxWidth: .infinity)
        .task(id: "\(keyword)-\(refreshToken)") {
            guard !keyword.isEmpty else { return }
            isLoading = true
            cover = await GameCoverStore.image(for: keyword)
            isLoading = false
        }
    }
}


// MARK: - 游戏分类与手动分组

enum GameCategory {
    static let automatic = ["角色", "格斗", "模拟", "动作", "射击", "冒险", "益智", "体育", "竞速", "策略", "其它"]

    static func name(for game: LocalGame) -> String {
        let source = "\(game.title) \(game.fileName)".lowercased()
        let rules: [(String, [String])] = [
            ("角色", ["角色", "rpg", "勇者", "最终幻想", "吞食天地", "重装机兵", "梦幻"]),
            ("格斗", ["格斗", "拳", "街头霸王", "双截龙", "忍者神龟", "功夫", "龙珠"]),
            ("模拟", ["模拟", "大富翁", "牧场", "三国志", "主题公园", "经营"]),
            ("射击", ["射击", "打飞机", "雷电", "沙罗曼蛇", "魂斗罗", "合金弹头", "1942", "1943"]),
            ("竞速", ["赛车", "竞速", "马里奥赛车", "越野", "摩托", "f1"]),
            ("体育", ["体育", "足球", "篮球", "棒球", "网球", "高尔夫", "世界杯", "奥运"]),
            ("益智", ["益智", "俄罗斯方块", "泡泡龙", "推箱子", "消除", "拼图"]),
            ("策略", ["策略", "战棋", "火焰纹章", "信长", "大战略"]),
            ("冒险", ["冒险", "塞尔达", "洛克人", "恶魔城", "银河战士", "冒险岛"]),
            ("动作", ["动作", "超级马里奥", "马里奥", "忍者", "快打", "赤影战士"])
        ]
        for (category, words) in rules where words.contains(where: { source.contains($0) }) {
            return category
        }
        return "其它"
    }
}

enum GameGroupStore {
    private static let groupsKey = "nes.gameGroups"
    private static let assignmentsKey = "nes.gameGroupAssignments"

    static var groups: [String] {
        get { UserDefaults.standard.stringArray(forKey: groupsKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: groupsKey) }
    }

    static var assignments: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: assignmentsKey) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: assignmentsKey) }
    }

    static func group(for game: LocalGame) -> String {
        assignments[game.id.uuidString] ?? "其它"
    }

    static func assign(_ game: LocalGame, to group: String?) {
        var values = assignments
        if let group { values[game.id.uuidString] = group }
        else { values.removeValue(forKey: game.id.uuidString) }
        assignments = values
    }

    static func clearAssignments() {
        assignments = [:]
    }

    static func add(_ name: String) {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, !groups.contains(cleaned), cleaned != "全部", cleaned != "其它" else { return }
        groups.append(cleaned)
    }

    static func delete(_ name: String) {
        groups.removeAll { $0 == name }
        var values = assignments
        values = values.filter { $0.value != name }
        assignments = values
    }

    static func moveGroup(from source: IndexSet, to destination: Int) {
        var values = groups
        values.move(fromOffsets: source, toOffset: destination)
        groups = values
    }
}

struct GameLibraryView: View {
    @StateObject private var library = GameLibrary.shared
    @State private var showingImporter = false
    @State private var showingSettings = false
    @State private var selectedGame: LocalGame?
    @State private var errorMessage: String?
    @State private var importToast: String?
    @State private var searchText = ""
    @State private var sortOrder: GameSortOrder = .newest
    @State private var renamingGame: LocalGame?
    @State private var coverRefreshToken = 0
    @State private var showingDeleteAllConfirmation = false
    @State private var selectedCategory = "全部"
    @State private var groupRefreshToken = 0
    @State private var directorySelection = "全部"
    @State private var showingGameCenter = false
    @State private var shareFile: ShareFile?

    @AppStorage("nes.gameLibrary.columns") private var columnCount = 2
    @AppStorage("nes.category.mode") private var categoryMode = "automatic"

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 0), spacing: 10), count: columnCount)
    }

    private var coverHeight: CGFloat {
        switch columnCount {
        case 1: return 176
        case 4: return 104
        default: return 138
        }
    }

    /// 按名字或文件名过滤。
    private var filteredGames: [LocalGame] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let directoryGames = library.games.filter { game in
            switch directorySelection {
            case "收藏": return game.isFavorite == true
            case "最近游玩": return game.lastPlayedAt != nil
            default: return true
            }
        }
        let ordered = directoryGames.sorted { lhs, rhs in
            if directorySelection == "最近游玩" {
                return (lhs.lastPlayedAt ?? .distantPast) > (rhs.lastPlayedAt ?? .distantPast)
            }
            switch sortOrder {
            case .newest:
                return (lhs.importedAt ?? .distantPast) > (rhs.importedAt ?? .distantPast)
            case .oldest:
                return (lhs.importedAt ?? .distantPast) < (rhs.importedAt ?? .distantPast)
            case .nameAZ:
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            case .nameZA:
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedDescending
            }
        }
        let categorized = ordered.filter { game in
            if selectedCategory == "全部" { return true }
            if categoryMode == "automatic" {
                return GameCategory.name(for: game) == selectedCategory
            }
            return GameGroupStore.group(for: game) == selectedCategory
        }
        guard !query.isEmpty else { return categorized }
        return categorized.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || $0.fileName.localizedCaseInsensitiveContains(query)
        }
    }

    private var categoryItems: [String] {
        categoryMode == "automatic" ? GameCategory.automatic : GameGroupStore.groups + ["其它"]
    }

    private func categoryCount(_ category: String) -> Int {
        if category == "全部" { return library.games.count }
        if categoryMode == "automatic" {
            return library.games.filter { GameCategory.name(for: $0) == category }.count
        }
        return library.games.filter { GameGroupStore.group(for: $0) == category }.count
    }

    private func categoryChip(_ category: String) -> some View {
        let count = categoryCount(category)
        return Button {
            selectedCategory = category
        } label: {
            HStack(spacing: 5) {
                Text(category)
                Text("\(count)")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(selectedCategory == category ? .white.opacity(0.85) : .white.opacity(0.55))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(selectedCategory == category ? Color.blue : Color.white.opacity(0.10), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func selectDirectory(_ directory: String) {
        directorySelection = directory
        selectedCategory = "全部"
        searchText = ""
    }

    private func exportGame(_ game: LocalGame) {
        do {
            shareFile = ShareFile(url: try GameExporter.singleFile(for: game, romURL: library.romURL(for: game)))
        } catch {
            showImportToast("导出失败：\(error.localizedDescription)")
        }
    }

    private func exportAllGames() {
        do {
            let url = try GameExporter.archive(for: library.games) { library.romURL(for: $0) }
            shareFile = ShareFile(url: url)
        } catch {
            showImportToast("导出失败：\(error.localizedDescription)")
        }
    }

    private func showImportToast(_ text: String) {
        withAnimation(.easeInOut(duration: 0.15)) { importToast = text }
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            withAnimation(.easeInOut(duration: 0.2)) { importToast = nil }
        }
    }

    var body: some View {
        let _ = groupRefreshToken
        NavigationStack {
            ZStack {
                LinearGradient(colors: [Color(red: 0.07, green: 0.09, blue: 0.14),
                                        Color(red: 0.12, green: 0.15, blue: 0.22)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()

                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .center) {
                        Text("NES·GAME")
                            .font(.system(size: 22, weight: .black, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                        Spacer(minLength: 6)
                        Menu {
                            Picker("排序方式", selection: $sortOrder) {
                                ForEach(GameSortOrder.allCases) { order in
                                    Text(order.title).tag(order)
                                }
                            }
                            Divider()
                            Picker("每行游戏数量", selection: $columnCount) {
                                Text("一列 · 大卡片").tag(1)
                                Text("两列 · 标准").tag(2)
                                Text("四列 · 紧凑").tag(4)
                            }
                            if !library.games.isEmpty {
                                Divider()
                                Button(role: .destructive) {
                                    showingDeleteAllConfirmation = true
                                } label: {
                                    Label("全部删除游戏", systemImage: "trash")
                                }
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.headline)
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 46, height: 46)
                                .background(.white.opacity(0.12), in: Circle())
                        }
                        Button { showingSettings = true } label: {
                            Image(systemName: "gearshape.fill")
                                .font(.headline)
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 46, height: 46)
                                .background(.white.opacity(0.12), in: Circle())
                        }
                        Button { showingImporter = true } label: {
                            Label("导入游戏", systemImage: "plus")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18).padding(.vertical, 12)
                                .background(Color.blue, in: Capsule())
                                .overlay(Capsule().stroke(.white.opacity(0.28), lineWidth: 1))
                        }
                    }

                    HStack(spacing: 10) {
                        Menu {
                            Button { selectDirectory("全部") } label: {
                                Label("全部（\(library.games.count)）", systemImage: "square.grid.2x2")
                            }
                            Button { selectDirectory("收藏") } label: {
                                Label("收藏（\(library.games.filter { $0.isFavorite == true }.count)）", systemImage: "star")
                            }
                            Button { selectDirectory("最近游玩") } label: {
                                Label("最近游玩（\(library.games.filter { $0.lastPlayedAt != nil }.count)）", systemImage: "clock")
                            }
                            Divider()
                            Button { showingGameCenter = true } label: {
                                Label("在线游戏中心", systemImage: "globe")
                            }
                            Divider()
                            Button {
                                exportAllGames()
                            } label: {
                                Label("导出全部游戏（打包 zip）", systemImage: "square.and.arrow.up.on.square")
                            }
                            .disabled(library.games.isEmpty)
                        } label: {
                            Label(directorySelection == "全部" ? "目录" : directorySelection,
                                  systemImage: "line.3.horizontal")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(.white.opacity(0.12), in: Capsule())
                        }
                        Spacer()
                    }

                    if !library.games.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.5))
                            TextField("搜索游戏", text: $searchText)
                                .textFieldStyle(.plain)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .submitLabel(.search)
                                .foregroundStyle(.white)
                            if !searchText.isEmpty {
                                Button {
                                    searchText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 15))
                                        .foregroundStyle(.white.opacity(0.45))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(.white.opacity(0.08), in: Capsule())
                    }

                    if !library.games.isEmpty && (directorySelection == "全部" || directorySelection == "NES") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                categoryChip("全部")
                                ForEach(categoryItems, id: \.self) { category in
                                    categoryChip(category)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    if library.games.isEmpty {
                        VStack(spacing: 14) {
                            Image(systemName: "gamecontroller")
                                .font(.system(size: 48))
                                .foregroundStyle(.secondary)
                            Text("还没有游戏")
                                .font(.title3.weight(.semibold))
                            Text("导入自己拥有的 .nes 文件，游戏会保存在本机。")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Button("选择 NES 文件") { showingImporter = true }
                                .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding()
                    } else if filteredGames.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: directorySelection == "收藏" ? "star" : directorySelection == "最近游玩" ? "clock" : "magnifyingglass")
                                .font(.system(size: 34))
                                .foregroundStyle(.secondary)
                            Text(directorySelection == "收藏" ? "还没有收藏游戏" : directorySelection == "最近游玩" ? "还没有游玩记录" : "没有找到「\(searchText)」")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVGrid(columns: columns, spacing: 12) {
                                ForEach(filteredGames) { game in
                                    Button {
                                        library.markPlayed(game)
                                        selectedGame = game
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            GameCoverView(
                                                keyword: GameCoverMatcher.keyword(for: game),
                                                coverHeight: coverHeight,
                                                refreshToken: coverRefreshToken
                                            )
                                            Text(game.title)
                                                .font(.subheadline.weight(.semibold))
                                                .lineLimit(1)
                                            Text(game.fileName)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        .padding(9)
                                        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button {
                                            library.toggleFavorite(game)
                                        } label: {
                                            Label(game.isFavorite == true ? "取消收藏" : "添加收藏",
                                                  systemImage: game.isFavorite == true ? "star.slash" : "star")
                                        }
                                        Button {
                                            renamingGame = game
                                        } label: {
                                            Label("自定义名称", systemImage: "pencil")
                                        }
                                        Button {
                                            exportGame(game)
                                        } label: {
                                            Label("导出游戏", systemImage: "square.and.arrow.up")
                                        }
                                        if PadLayoutStore.shared.hasCustomLayout(forGame: game.storedName) {
                                            Button {
                                                PadLayoutStore.shared.resetLayout(forGame: game.storedName)
                                                showImportToast("「\(game.title)」的按键布局已恢复默认")
                                            } label: {
                                                Label("按键布局恢复默认", systemImage: "arrow.counterclockwise")
                                            }
                                        }
                                        if categoryMode == "manual" {
                                            Menu {
                                                Button("移出分组") { GameGroupStore.assign(game, to: nil); groupRefreshToken += 1 }
                                                ForEach(GameGroupStore.groups, id: \.self) { group in
                                                    Button(group) {
                                                        GameGroupStore.assign(game, to: group)
                                                        groupRefreshToken += 1
                                                    }
                                                }
                                            } label: {
                                                Label("移动到分组", systemImage: "folder")
                                            }
                                        }
                                        Button(role: .destructive) { library.delete(game) } label: {
                                            Label("删除游戏", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }
                        .refreshable {
                            library.refresh()
                            coverRefreshToken += 1
                        }
                    }
                }
                .padding(18)
            }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear { library.refresh() }
            .overlay(alignment: .bottom) {
                if let importToast {
                    Text(importToast)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.black.opacity(0.72), in: Capsule())
                        .padding(.bottom, 26)
                        .transition(.opacity)
                }
            }
            .sheet(isPresented: $showingSettings, onDismiss: {
                groupRefreshToken += 1
                if !categoryItems.contains(selectedCategory) { selectedCategory = "全部" }
            }) {
                GlobalSettingsView()
            }
            .sheet(isPresented: $showingGameCenter) {
                GameCenterView()
            }
            .sheet(item: $shareFile) { file in
                ShareSheet(items: [file.url])
            }
            .sheet(item: $renamingGame) { game in
                RenameGameSheet(game: game) { newTitle in
                    library.rename(game, to: newTitle)
                }
            }
            .sheet(isPresented: $showingImporter) {
                NESDocumentPicker { urls in
                    var failures: [String] = []
                    var imported = 0
                    for url in urls {
                        do {
                            imported += try library.importFile(from: url)
                        } catch {
                            failures.append("\(url.lastPathComponent)：\(error.localizedDescription)")
                        }
                    }
                    if imported > 0 {
                        showImportToast("已导入 \(imported) 个游戏")
                    }
                    if !failures.isEmpty {
                        errorMessage = failures.joined(separator: "\n")
                    }
                }
            }
            .alert("导入失败", isPresented: Binding(get: { errorMessage != nil },
                                                       set: { if !$0 { errorMessage = nil } })) {
                Button("好", role: .cancel) { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
            .confirmationDialog(
                "确定删除全部游戏？",
                isPresented: $showingDeleteAllConfirmation,
                titleVisibility: .visible
            ) {
                Button("删除全部游戏", role: .destructive) {
                    library.deleteAll()
                    showImportToast("游戏库已清空")
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将删除游戏库中的全部 ROM 文件及封面缓存，此操作无法撤销。")
            }
            .fullScreenCover(item: $selectedGame) { game in
                GameScreenView(game: game, romURL: library.romURL(for: game))
            }
        }
    }
}

private struct RenameGameSheet: View {
    let game: LocalGame
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title: String

    init(game: LocalGame, onSave: @escaping (String) -> Void) {
        self.game = game
        self.onSave = onSave
        _title = State(initialValue: game.title)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("游戏显示名称") {
                    HStack(spacing: 6) {
                        TextField("输入名称", text: $title)
                            .textInputAutocapitalization(.never)
                        Text(".\(URL(fileURLWithPath: game.fileName).pathExtension)")
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                    Text("只修改游戏库中的显示名称，不会重命名 ROM 文件。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("自定义名称")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(title)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// 与音乐播放器一致：系统 UIDocumentPicker + asCopy，选择后把文件副本交给 App。
struct NESDocumentPicker: UIViewControllerRepresentable {
    let onPick: ([URL]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // 用 .item 放宽文件提供商的类型识别，最终由导入逻辑校验 .nes 扩展名和 ROM 文件头。
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = true
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: NESDocumentPicker
        init(_ parent: NESDocumentPicker) { self.parent = parent }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard !urls.isEmpty else { return }
            parent.onPick(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {}
    }
}
