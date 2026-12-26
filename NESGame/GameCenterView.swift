import SwiftUI
import Foundation

// MARK: - 在线 FC 游戏中心（数据来自几个 FC 游戏站，只取游戏数据）

struct RemoteNESGame: Identifiable, Hashable {
    let id: String
    let title: String
    let detailURL: URL?
    let directZipURL: URL?
    let sourceID: String
    let sourceName: String
    let summary: String
    let iconURL: URL?

    var category: String { GameCenterCategory.classify(title) }
}

enum GameCenterCategory {
    static let all = ["全部", "角色", "格斗", "模拟", "动作", "射击", "冒险", "益智", "体育", "竞速", "策略", "其它"]

    static func classify(_ title: String) -> String {
        let value = title.lowercased()
        let rules: [(String, [String])] = [
            ("角色", ["rpg", "角色", "勇者", "最终幻想", "吞食天地", "重装机兵", "梦幻", "龙珠z", "封神", "三国志2", "诸葛"]),
            ("格斗", ["格斗", "拳皇", "街头霸王", "双截龙", "功夫", "热血格斗", "龙珠", "幽游白书"]),
            ("模拟", ["模拟", "大富翁", "牧场", "主题公园", "经营", "三国志", "信长"]),
            ("射击", ["射击", "魂斗罗", "沙罗曼蛇", "雷电", "赤色要塞", "1942", "1943", "兵蜂", "宇宙巡航"]),
            ("竞速", ["赛车", "竞速", "摩托", "越野", "f1", "拉力"]),
            ("体育", ["足球", "篮球", "棒球", "网球", "高尔夫", "体育", "世界杯", "奥运", "台球", "保龄"]),
            ("益智", ["俄罗斯方块", "泡泡龙", "推箱子", "消除", "拼图", "益智", "麻将", "象棋", "五子棋", "连连看"]),
            ("策略", ["策略", "战棋", "火焰纹章", "信长", "大战略", "机器人大战", "机战"]),
            ("冒险", ["冒险", "塞尔达", "洛克人", "恶魔城", "银河战士", "冒险岛", "兔宝宝"]),
            ("动作", ["动作", "超级马里奥", "马里奥", "忍者", "快打", "赤影战士", "坦克大战", "松鼠大战"])
        ]
        for (category, words) in rules where words.contains(where: { value.contains($0) }) {
            return category
        }
        return "其它"
    }
}

// MARK: - 数据源

enum GameCenterSource: String, CaseIterable, Identifiable, Hashable {
    case jinyi
    case qingyi
    case mingman
    case wpw

    var id: String { rawValue }

    var title: String {
        switch self {
        case .jinyi: return "精义元游"
        case .qingyi: return "擎亿游戏"
        case .mingman: return "铭满游戏"
        case .wpw: return "WPW"
        }
    }

    var host: String {
        switch self {
        case .jinyi: return "game.hzjinyiyuan.cn"
        case .qingyi: return "blog.hnqydzkj.cn"
        case .mingman: return "share.hzmingman.cn"
        case .wpw: return "wpwapp.com"
        }
    }

    var baseURL: URL { URL(string: "https://\(host)/")! }

    /// WordPress 站点的 FC 分类编号（拿不到时用这个兜底）。
    var fallbackCategoryID: Int {
        switch self {
        case .jinyi: return 6
        case .qingyi: return 5
        case .mingman: return 5
        case .wpw: return 0
        }
    }

    var isWordPress: Bool { self != .wpw }

    /// 站点本身没有下载地址时，界面上直接说明，不让用户白点。
    var note: String? {
        self == .mingman ? "该站点目前只有目录、没挂下载地址，想要文件请切到精义元游或擎亿游戏。" : nil
    }
}

// MARK: - 数据仓库

@MainActor
final class GameCenterStore: ObservableObject {
    @Published private(set) var games: [RemoteNESGame] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasMore = false
    @Published private(set) var keyword = ""
    @Published private(set) var importedIDs = Set<String>()
    @Published private(set) var downloadingIDs = Set<String>()
    @Published var source: GameCenterSource = .jinyi

    private let pageSize = 30
    private var page = 1
    private var categoryIDs: [GameCenterSource: Int] = [:]

    var supportsServerSearch: Bool { source.isWordPress }

    // MARK: 目录

    func reload(keyword text: String = "") async {
        keyword = text.trimmingCharacters(in: .whitespacesAndNewlines)
        isLoading = true
        errorMessage = nil
        hasMore = false
        page = 1
        games = []
        defer { isLoading = false }

        do {
            let result = try await fetchPage(source, page: 1, keyword: keyword)
            games = result.items
            hasMore = result.hasMore
            if games.isEmpty && keyword.isEmpty {
                errorMessage = source.note ?? "该站点这次没有返回游戏目录。"
            } else if games.isEmpty {
                errorMessage = "没有搜到「\(keyword)」。"
            }
        } catch {
            errorMessage = "读取「\(source.title)」失败：\(error.localizedDescription)"
        }
    }

    func loadMore() async {
        guard !isLoading, !isLoadingMore, hasMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let next = page + 1
        do {
            let result = try await fetchPage(source, page: next, keyword: keyword)
            page = next
            hasMore = result.hasMore
            let existing = Set(games.map(\.id))
            games.append(contentsOf: result.items.filter { !existing.contains($0.id) })
        } catch {
            hasMore = false
            errorMessage = "加载下一页失败：\(error.localizedDescription)"
        }
    }

    func loadMoreIfNeeded(after game: RemoteNESGame) {
        guard let index = games.firstIndex(of: game) else { return }
        if index >= games.count - 4 {
            Task { await loadMore() }
        }
    }

    // MARK: 下载

    func download(_ game: RemoteNESGame, library: GameLibrary) async throws -> Int {
        downloadingIDs.insert(game.id)
        defer { downloadingIDs.remove(game.id) }

        let zipURL = try await resolveZipURL(for: game)
        let (temporaryURL, response) = try await URLSession.shared.download(for: makeRequest(zipURL, timeout: 120))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            try? FileManager.default.removeItem(at: temporaryURL)
            throw GameCenterError.downloadFailed
        }

        let archiveURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("NESGame-\(UUID().uuidString).zip")
        try? FileManager.default.removeItem(at: archiveURL)
        try FileManager.default.moveItem(at: temporaryURL, to: archiveURL)
        defer { try? FileManager.default.removeItem(at: archiveURL) }

        let count = try library.importFile(from: archiveURL)
        guard count > 0 else { throw GameCenterError.noROM }
        importedIDs.insert(game.id)
        return count
    }

    /// 有直链就用直链，没有就去详情页里找 ZIP。
    func resolveZipURL(for game: RemoteNESGame) async throws -> URL {
        if let direct = game.directZipURL, Self.isAllowedArchive(direct) {
            return direct
        }
        if let detail = game.detailURL {
            let html = try await fetchText(detail)
            if let zip = Self.firstArchiveURL(in: html, relativeTo: detail) {
                return zip
            }
        }
        if game.sourceID == GameCenterSource.mingman.rawValue {
            throw GameCenterError.sourceHasNoDownload
        }
        throw GameCenterError.noDownload
    }

    // MARK: 抓取

    private struct PageResult {
        let items: [RemoteNESGame]
        let hasMore: Bool
    }

    private func fetchPage(_ source: GameCenterSource, page: Int, keyword: String) async throws -> PageResult {
        if source.isWordPress {
            return try await fetchWordPressPage(source, page: page, keyword: keyword)
        }
        return try await fetchWPWPage(page: page)
    }

    private func fetchWordPressPage(_ source: GameCenterSource, page: Int, keyword: String) async throws -> PageResult {
        let categoryID = try await categoryID(for: source)
        var components = URLComponents(url: source.baseURL.appendingPathComponent("wp-json/wp/v2/posts"),
                                       resolvingAgainstBaseURL: false)!
        var items = [
            URLQueryItem(name: "categories", value: String(categoryID)),
            URLQueryItem(name: "per_page", value: String(pageSize)),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "_fields", value: "id,slug,link,title,excerpt,acf")
        ]
        if !keyword.isEmpty {
            items.append(URLQueryItem(name: "search", value: keyword))
        }
        components.queryItems = items
        guard let url = components.url else { throw GameCenterError.invalidResponse }

        let (data, http) = try await fetchData(url)
        guard let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw GameCenterError.invalidResponse
        }

        let totalPages = Int(http.value(forHTTPHeaderField: "X-WP-TotalPages") ?? "1") ?? 1
        let games = array.compactMap { item -> RemoteNESGame? in
            let title = HTMLText.clean((item["title"] as? [String: Any])?["rendered"] as? String ?? "")
            guard !title.isEmpty else { return nil }
            let link = (item["link"] as? String).flatMap { URL(string: $0) }
            let acf = item["acf"] as? [String: Any]
            let down = (acf?["down_url"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
            let icon = (acf?["game_icon"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
            let excerpt = HTMLText.clean((item["excerpt"] as? [String: Any])?["rendered"] as? String ?? "")
            let id = "\(source.rawValue)-\(item["id"] as? Int ?? 0)"
            return RemoteNESGame(
                id: id,
                title: title,
                detailURL: link,
                directZipURL: down,
                sourceID: source.rawValue,
                sourceName: source.title,
                summary: excerpt,
                iconURL: icon
            )
        }
        return PageResult(items: games, hasMore: page < totalPages)
    }

    private func fetchWPWPage(page: Int) async throws -> PageResult {
        let url = page <= 1
            ? URL(string: "https://wpwapp.com/fc/")!
            : URL(string: "https://wpwapp.com/fc/index_\(page).html")!
        let html = try await fetchText(url)

        let pattern = #"href\s*=\s*["']/fc/(\d+)\.html["'][^>]*>(.*?)</a>"#
        let matches = HTMLText.allCaptures(pattern: pattern, in: html, options: [.caseInsensitive, .dotMatchesLineSeparators])
        var games: [RemoteNESGame] = []
        var seen = Set<String>()
        for match in matches where match.count >= 2 {
            let number = match[0]
            let title = HTMLText.clean(match[1])
            guard !title.isEmpty, !title.allSatisfy({ $0.isNumber }) else { continue }
            guard let detail = URL(string: "https://wpwapp.com/fc/\(number).html") else { continue }
            let id = "wpw-\(number)"
            guard !seen.contains(id) else { continue }
            seen.insert(id)
            games.append(RemoteNESGame(
                id: id,
                title: title,
                detailURL: detail,
                directZipURL: nil,
                sourceID: GameCenterSource.wpw.rawValue,
                sourceName: GameCenterSource.wpw.title,
                summary: "",
                iconURL: nil
            ))
        }
        let hasNext = html.contains("fc/index_\(page + 1).html")
        return PageResult(items: games, hasMore: hasNext)
    }

    private func categoryID(for source: GameCenterSource) async throws -> Int {
        if let cached = categoryIDs[source] { return cached }
        var components = URLComponents(url: source.baseURL.appendingPathComponent("wp-json/wp/v2/categories"),
                                       resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "slug", value: "fc"),
            URLQueryItem(name: "_fields", value: "id")
        ]
        if let url = components.url,
           let (data, _) = try? await fetchData(url),
           let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
           let id = array.first?["id"] as? Int {
            categoryIDs[source] = id
            return id
        }
        categoryIDs[source] = source.fallbackCategoryID
        return source.fallbackCategoryID
    }

    private func fetchText(_ url: URL) async throws -> String {
        let (data, _) = try await fetchData(url)
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }

    private func fetchData(_ url: URL) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: makeRequest(url, timeout: 25))
        guard let http = response as? HTTPURLResponse else { throw GameCenterError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw GameCenterError.httpStatus(http.statusCode)
        }
        return (data, http)
    }

    private func makeRequest(_ url: URL, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36",
                         forHTTPHeaderField: "User-Agent")
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        return request
    }

    static func isAllowedArchive(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return host == "cdndl.develops.cc"
            || host.hasSuffix(".develops.cc")
            || host == "develops.cc"
            || host == "wpwapp.com"
            || host.hasSuffix(".myyx618.com")
    }

    static func firstArchiveURL(in html: String, relativeTo base: URL) -> URL? {
        let pattern = #"https?://[^"'\s<>]+\.zip"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let range = NSRange(html.startIndex..., in: html)
        for match in regex.matches(in: html, range: range) {
            guard let matchRange = Range(match.range, in: html) else { continue }
            let string = String(html[matchRange])
            if let url = URL(string: string), isAllowedArchive(url) {
                return url
            }
        }
        return nil
    }

    enum GameCenterError: LocalizedError {
        case invalidResponse
        case httpStatus(Int)
        case downloadFailed
        case noROM
        case noDownload
        case sourceHasNoDownload

        var errorDescription: String? {
            switch self {
            case .invalidResponse: return "网站返回的数据无法解析。"
            case .httpStatus(let code): return "网站返回了 HTTP \(code)。"
            case .downloadFailed: return "压缩包下载失败。"
            case .noROM: return "压缩包里没有可导入的 NES 文件。"
            case .noDownload: return "这个游戏没有找到可用的下载地址。"
            case .sourceHasNoDownload: return "铭满游戏站只挂了目录，没有下载地址；请到精义元游或擎亿游戏下载同名游戏。"
            }
        }
    }
}

// MARK: - HTML 小工具

private enum HTMLText {
    static func allCaptures(pattern: String, in text: String, options: NSRegularExpression.Options = []) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (1..<match.numberOfRanges).compactMap { index in
                guard let range = Range(match.range(at: index), in: text) else { return nil }
                return String(text[range])
            }
        }
    }

    static func clean(_ value: String) -> String {
        let noTags = value.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        return decode(noTags)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func decode(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&#160;", with: " ")
            .replacingOccurrences(of: "&#8211;", with: "–")
            .replacingOccurrences(of: "&#8217;", with: "'")
            .replacingOccurrences(of: "&#8220;", with: "“")
            .replacingOccurrences(of: "&#8221;", with: "”")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}

// MARK: - 界面

struct GameCenterView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var store = GameCenterStore()
    @State private var searchText = ""
    @State private var selectedCategory = "全部"
    @State private var message: String?
    @State private var selectedGame: RemoteNESGame?

    private var visibleGames: [RemoteNESGame] {
        store.games.filter { selectedCategory == "全部" || $0.category == selectedCategory }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(colors: [Color(red: 0.07, green: 0.09, blue: 0.14),
                                        Color(red: 0.12, green: 0.15, blue: 0.22)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()

                VStack(spacing: 10) {
                    sourceBar
                    searchBar
                    categoryBar
                    content
                }
                .padding(.horizontal, 14)
                .padding(.top, 6)
            }
            .navigationTitle("在线游戏中心")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .task { await store.reload() }
            .onChange(of: store.source) { _, _ in
                selectedCategory = "全部"
                Task { await store.reload(keyword: store.supportsServerSearch ? searchText : "") }
            }
            .sheet(item: $selectedGame) { game in
                GameCenterDetailView(game: game, store: store) { text in message = text }
            }
            .alert("游戏中心", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("好", role: .cancel) { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
        .preferredColorScheme(.dark)
    }

    private var sourceBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(GameCenterSource.allCases) { source in
                    Button {
                        store.source = source
                    } label: {
                        VStack(spacing: 2) {
                            Text(source.title)
                                .font(.subheadline.weight(.semibold))
                            Text(source.note == nil ? "可下载" : "仅目录")
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(store.source == source ? Color.blue : Color.white.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.5))
            TextField(store.supportsServerSearch ? "搜索游戏名（在站点搜索）" : "在已加载的列表里筛选", text: $searchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { runSearch() }
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                    runSearch()
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.45))
                }
                .buttonStyle(.plain)
            }
            Button("搜索") { runSearch() }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.plain)
                .foregroundStyle(.cyan)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))
    }

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(GameCenterCategory.all, id: \.self) { category in
                    let count = category == "全部"
                        ? store.games.count
                        : store.games.filter { $0.category == category }.count
                    Button {
                        selectedCategory = category
                    } label: {
                        Text(count > 0 && category != "全部" ? "\(category) \(count)" : category)
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(selectedCategory == category ? Color.cyan.opacity(0.85) : Color.white.opacity(0.10),
                                        in: Capsule())
                            .foregroundStyle(selectedCategory == category ? .black : .white.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.isLoading && store.games.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                Text("正在读取「\(store.source.title)」的游戏目录…")
                    .font(.footnote).foregroundStyle(.white.opacity(0.6))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.games.isEmpty {
            VStack(spacing: 14) {
                Image(systemName: "wifi.exclamationmark").font(.system(size: 40)).foregroundStyle(.orange)
                Text(store.errorMessage ?? "暂时没有数据").font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.8))
                Button("重新加载") { Task { await store.reload(keyword: searchText) } }
                    .buttonStyle(.borderedProminent)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if visibleGames.isEmpty {
            VStack(spacing: 10) {
                Text("这一分类在已加载的 \(store.games.count) 款游戏里没有匹配").font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
                if store.hasMore {
                    Button("继续加载更多") { Task { await store.loadMore() } }
                        .buttonStyle(.borderedProminent)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(visibleGames) { game in
                    GameCenterRow(game: game, store: store, onTap: { selectedGame = game }) { text in
                        message = text
                    }
                    .listRowBackground(Color.white.opacity(0.05))
                    .listRowSeparator(.hidden)
                    .onAppear { store.loadMoreIfNeeded(after: game) }
                }
                if store.isLoadingMore {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowBackground(Color.clear)
                } else if store.hasMore {
                    Button("加载更多") { Task { await store.loadMore() } }
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
                if !store.keyword.isEmpty {
                    Text("搜索结果：\(store.keyword)").font(.caption2)
                        .foregroundStyle(.white.opacity(0.45))
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable { await store.reload(keyword: searchText) }
        }
    }

    private func runSearch() {
        Task { await store.reload(keyword: searchText) }
    }
}

private struct GameCenterRow: View {
    let game: RemoteNESGame
    @ObservedObject var store: GameCenterStore
    let onTap: () -> Void
    let onMessage: (String) -> Void

    private var isDownloading: Bool { store.downloadingIDs.contains(game.id) }
    private var isImported: Bool { store.importedIDs.contains(game.id) }

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 12) {
                icon
                VStack(alignment: .leading, spacing: 4) {
                    Text(game.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if !game.summary.isEmpty {
                        Text(game.summary)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Text("\(game.category) · \(game.sourceName)")
                        .font(.caption2)
                        .foregroundStyle(.cyan.opacity(0.85))
                }
                Spacer(minLength: 4)
                downloadButton
            }
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
    }

    private var icon: some View {
        Group {
            if let url = game.iconURL {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    placeholder
                }
            } else {
                placeholder
            }
        }
        .frame(width: 46, height: 46)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var placeholder: some View {
        Image(systemName: "gamecontroller.fill")
            .font(.system(size: 20))
            .foregroundStyle(.cyan.opacity(0.8))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(0.08))
    }

    @ViewBuilder
    private var downloadButton: some View {
        if isImported {
            Label("已导入", systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.green)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Color.green.opacity(0.14), in: Capsule())
        } else if isDownloading {
            ProgressView().scaleEffect(0.8).frame(width: 60)
        } else if game.sourceID == GameCenterSource.mingman.rawValue {
            Text("无下载")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.4))
                .padding(.horizontal, 10).padding(.vertical, 7)
        } else {
            Button {
                onMessage("正在下载「\(game.title)」…")
                Task {
                    do {
                        let count = try await store.download(game, library: GameLibrary.shared)
                        onMessage("已下载并自动导入 \(count) 个游戏，回到主页就能看到。")
                    } catch {
                        onMessage("下载失败：\(error.localizedDescription)")
                    }
                }
            } label: {
                Label("下载", systemImage: "arrow.down.circle.fill")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(Color.blue, in: Capsule())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
    }
}

private struct GameCenterDetailView: View {
    let game: RemoteNESGame
    @ObservedObject var store: GameCenterStore
    let onMessage: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isDownloading = false
    @State private var localMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    Text(game.title).font(.title2.bold())
                    Text("\(game.category) · \(game.sourceName)")
                        .font(.footnote).foregroundStyle(.cyan)
                    if !game.summary.isEmpty {
                        Text(game.summary).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if game.sourceID == GameCenterSource.mingman.rawValue {
                        Text("铭满游戏站只挂了目录，没有下载地址。可以关掉窗口，切到「精义元游」或「擎亿游戏」搜同名游戏下载。")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                    downloadButton
                }
                .padding(18)
            }
            .background(Color(red: 0.08, green: 0.10, blue: 0.15))
            .navigationTitle("游戏详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
            .alert("游戏中心", isPresented: Binding(get: { localMessage != nil }, set: { if !$0 { localMessage = nil } })) {
                Button("好", role: .cancel) { localMessage = nil }
            } message: {
                Text(localMessage ?? "")
            }
        }
    }

    private var header: some View {
        Group {
            if let url = game.iconURL {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: "gamecontroller.fill").font(.system(size: 40)).foregroundStyle(.cyan)
                }
            } else {
                Image(systemName: "gamecontroller.fill").font(.system(size: 40)).foregroundStyle(.cyan)
            }
        }
        .frame(height: 150)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private var downloadButton: some View {
        if store.importedIDs.contains(game.id) {
            Label("已导入到主页", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.green.opacity(0.2), in: RoundedRectangle(cornerRadius: 14))
                .foregroundStyle(.green)
        } else {
            Button {
                isDownloading = true
                Task {
                    do {
                        let count = try await store.download(game, library: GameLibrary.shared)
                        localMessage = "已下载并自动导入 \(count) 个游戏，回到主页就能看到。"
                    } catch {
                        localMessage = "下载失败：\(error.localizedDescription)"
                    }
                    isDownloading = false
                }
            } label: {
                HStack {
                    if isDownloading { ProgressView().tint(.white) }
                    else { Image(systemName: "arrow.down.circle.fill") }
                    Text(isDownloading ? "正在下载并导入…" : "下载并自动导入")
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(game.sourceID == GameCenterSource.mingman.rawValue ? Color.gray : Color.blue,
                            in: RoundedRectangle(cornerRadius: 14))
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .disabled(isDownloading || game.sourceID == GameCenterSource.mingman.rawValue)
        }
    }
}
