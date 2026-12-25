import SwiftUI
import Foundation

// MARK: - 在线 FC 游戏中心（目录仅保存在内存中）

struct RemoteNESGame: Identifiable, Hashable {
    let id: String
    let title: String
    let detailURL: URL
    let sourceName: String

    var category: String { GameCenterCategory.classify(title) }
}

enum GameCenterCategory {
    static let all = ["全部", "角色", "格斗", "模拟", "动作", "射击", "冒险", "益智", "体育", "竞速", "策略", "其它"]

    static func classify(_ title: String) -> String {
        let value = title.lowercased()
        let rules: [(String, [String])] = [
            ("角色", ["rpg", "角色", "勇者", "最终幻想", "吞食天地", "重装机兵", "梦幻", "龙珠z"]),
            ("格斗", ["格斗", "拳皇", "街头霸王", "双截龙", "功夫", "热血格斗", "龙珠"]),
            ("模拟", ["模拟", "大富翁", "牧场", "主题公园", "经营"]),
            ("射击", ["射击", "魂斗罗", "沙罗曼蛇", "雷电", "赤色要塞", "1942", "1943"]),
            ("竞速", ["赛车", "竞速", "摩托", "越野", "f1"]),
            ("体育", ["足球", "篮球", "棒球", "网球", "高尔夫", "体育", "世界杯", "奥运"]),
            ("益智", ["俄罗斯方块", "泡泡龙", "推箱子", "消除", "拼图", "益智"]),
            ("策略", ["策略", "战棋", "火焰纹章", "信长", "大战略", "三国志"]),
            ("冒险", ["冒险", "塞尔达", "洛克人", "恶魔城", "银河战士", "冒险岛"]),
            ("动作", ["动作", "超级马里奥", "马里奥", "忍者", "快打", "赤影战士"])
        ]
        for (category, words) in rules where words.contains(where: { value.contains($0) }) {
            return category
        }
        return "其它"
    }
}

@MainActor
final class GameCenterStore: ObservableObject {
    @Published private(set) var games: [RemoteNESGame] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasMore = true

    private let firstPage = URL(string: "https://wpwapp.com/fc/")!
    private var nextPageURL: URL?
    private var loadedPageURLs = Set<String>()

    func loadIfNeeded() async {
        guard games.isEmpty, !isLoading else { return }
        await loadFirstPage()
    }

    func loadFirstPage() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        games = []
        loadedPageURLs = []
        nextPageURL = nil
        hasMore = true
        defer { isLoading = false }

        do {
            let page = try await fetchHTML(firstPage)
            appendGames(from: page, pageURL: firstPage)
        } catch {
            errorMessage = "暂时无法读取游戏目录：\(error.localizedDescription)"
        }
    }

    func loadMore() async {
        guard !isLoadingMore, hasMore, let url = nextPageURL else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let html = try await fetchHTML(url)
            appendGames(from: html, pageURL: url)
        } catch {
            errorMessage = "加载下一页失败：\(error.localizedDescription)"
        }
    }

    func detail(for game: RemoteNESGame) async throws -> GameCenterDetail {
        let html = try await fetchHTML(game.detailURL)
        let title = HTMLText.firstCapture(
            pattern: #"<h1[^>]*>(.*?)</h1>"#,
            in: html
        ).map(HTMLText.clean) ?? game.title

        let downloadString = HTMLText.firstCapture(
            pattern: #"href\s*=\s*["']([^"']+\.zip(?:\?[^"']*)?)["']"#,
            in: html,
            options: [.caseInsensitive]
        )
        let downloadURL = downloadString.flatMap { URL(string: HTMLText.decode($0), relativeTo: game.detailURL)?.absoluteURL }

        let description = HTMLText.section(
            from: "游戏简介：",
            to: "操作指南：",
            in: html
        )
        let operation = HTMLText.section(
            from: "操作指南：",
            to: "游戏由",
            in: html
        )
        let cheat = HTMLText.firstCapture(
            pattern: #"(?:金手指|Game Genie|Cheat Code)[：:\s]*([^<\r\n]{2,240})"#,
            in: html,
            options: [.caseInsensitive]
        ).map(HTMLText.clean)

        return GameCenterDetail(
            title: title,
            description: description.isEmpty ? "网站暂未提供游戏简介。" : description,
            operation: operation,
            downloadURL: downloadURL,
            cheatNote: cheat
        )
    }

    func download(_ detail: GameCenterDetail, library: GameLibrary) async throws -> Int {
        guard let url = detail.downloadURL,
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              host == "wpwapp.com" || host.hasSuffix(".wpwapp.com") || host == "develops.cc" || host.hasSuffix(".develops.cc") else {
            throw GameCenterError.invalidDownload
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 90
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        let (temporaryURL, response) = try await URLSession.shared.download(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            try? FileManager.default.removeItem(at: temporaryURL)
            throw GameCenterError.downloadFailed
        }

        let archiveURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("NESGame-\(UUID().uuidString).zip")
        do {
            try FileManager.default.moveItem(at: temporaryURL, to: archiveURL)
            defer { try? FileManager.default.removeItem(at: archiveURL) }
            let count = try library.importFile(from: archiveURL)
            guard count > 0 else { throw GameCenterError.noROM }
            return count
        } catch {
            try? FileManager.default.removeItem(at: temporaryURL)
            try? FileManager.default.removeItem(at: archiveURL)
            throw error
        }
    }

    private func fetchHTML(_ url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            throw GameCenterError.invalidResponse
        }
        return html
    }

    private func appendGames(from html: String, pageURL: URL) {
        loadedPageURLs.insert(pageURL.absoluteString)
        let pattern = #"href\s*=\s*["']([^"']*/fc/\d+\.html(?:\?[^"']*)?)["'][^>]*>(.*?)</a>"#
        let matches = HTMLText.allCaptures(pattern: pattern, in: html, options: [.caseInsensitive, .dotMatchesLineSeparators])
        var existing = Set(games.map(\.id))
        for match in matches {
            guard match.count > 1,
                  let detailURL = URL(string: HTMLText.decode(match[0]), relativeTo: pageURL)?.absoluteURL,
                  let title = match.count > 2 ? Optional(HTMLText.clean(match[1])) : nil,
                  !title.isEmpty else { continue }
            let id = detailURL.absoluteString
            guard !existing.contains(id) else { continue }
            existing.insert(id)
            games.append(RemoteNESGame(id: id, title: title, detailURL: detailURL, sourceName: "WPW"))
        }

        let next = HTMLText.firstCapture(
            pattern: #"<a[^>]*href\s*=\s*["']([^"']+)["'][^>]*>\s*下一页\s*</a>"#,
            in: html,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        )
        if let next, let url = URL(string: HTMLText.decode(next), relativeTo: pageURL)?.absoluteURL,
           !loadedPageURLs.contains(url.absoluteString) {
            nextPageURL = url
            hasMore = true
        } else {
            nextPageURL = nil
            hasMore = false
        }
    }

    enum GameCenterError: LocalizedError {
        case invalidResponse, invalidDownload, downloadFailed, noROM
        var errorDescription: String? {
            switch self {
            case .invalidResponse: return "网站返回的数据无法读取。"
            case .invalidDownload: return "下载地址无效或不属于已验证的下载站点。"
            case .downloadFailed: return "压缩包下载失败。"
            case .noROM: return "压缩包中没有可导入的有效 NES 游戏。"
            }
        }
    }
}

struct GameCenterDetail {
    let title: String
    let description: String
    let operation: String
    let downloadURL: URL?
    let cheatNote: String?
}

private enum HTMLText {
    static func firstCapture(pattern: String, in text: String, options: NSRegularExpression.Options = []) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    static func allCaptures(pattern: String, in text: String, options: NSRegularExpression.Options = []) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (1..<match.numberOfRanges).compactMap { index in
                guard let range = Range(match.range(at: index), in: text) else { return nil }
                return String(text[range])
            }
        }
    }

    static func section(from start: String, to end: String, in html: String) -> String {
        guard let startRange = html.range(of: start, options: .caseInsensitive),
              let endRange = html.range(of: end, range: startRange.upperBound..<html.endIndex) else { return "" }
        return clean(String(html[startRange.upperBound..<endRange.lowerBound]))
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
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}

struct GameCenterView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var store = GameCenterStore()
    @State private var searchText = ""
    @State private var selectedCategory: String?
    @State private var selectedGame: RemoteNESGame?
    @State private var notice: String?

    private var matchingGames: [RemoteNESGame] {
        store.games.filter { searchText.isEmpty || $0.title.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(colors: [Color(red: 0.07, green: 0.09, blue: 0.14), Color(red: 0.12, green: 0.15, blue: 0.22)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()

                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("搜索 FC 游戏", text: $searchText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        }
                    }
                    .padding(13)
                    .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))

                    HStack {
                        Text("游戏分类").font(.title3.bold())
                        Spacer()
                        Text(store.games.isEmpty ? "在线目录" : "已读取 \(store.games.count) 款")
                            .font(.caption).foregroundStyle(.secondary)
                    }

                    if store.isLoading && store.games.isEmpty {
                        ProgressView("正在读取网站目录…").frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let error = store.errorMessage, store.games.isEmpty {
                        ContentUnavailableView(Text(error), systemImage: "wifi.exclamationmark", description: Text("请检查网络后重试。"))
                        Button("重新加载") { Task { await store.loadFirstPage() } }.frame(maxWidth: .infinity)
                    } else if !searchText.isEmpty {
                        if matchingGames.isEmpty {
                            ContentUnavailableView("没有找到匹配的游戏", systemImage: "magnifyingglass")
                        } else {
                            List(matchingGames) { game in
                                NavigationLink(value: game) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(game.title).font(.headline)
                                        Text("\(game.category) · \(game.sourceName)")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .scrollContentBackground(.hidden)
                        }
                    } else {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                            ForEach(GameCenterCategory.all, id: \.self) { category in
                                NavigationLink(value: category) {
                                    HStack(spacing: 10) {
                                        Image(systemName: category == "全部" ? "square.grid.2x2.fill" : "gamecontroller.fill")
                                            .font(.title3).foregroundStyle(.cyan)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(category).font(.headline).foregroundStyle(.white)
                                            Text(category == "全部" ? "浏览全部游戏" : "按类型浏览")
                                                .font(.caption).foregroundStyle(.white.opacity(0.55))
                                        }
                                        Spacer(minLength: 0)
                                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.white.opacity(0.35))
                                    }
                                    .padding(14)
                                    .frame(maxWidth: .infinity, minHeight: 74)
                                    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
                .padding(18)
            }
            .navigationTitle("游戏中心")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
            .navigationDestination(for: String.self) { category in
                GameCenterListView(category: category, store: store)
            }
            .navigationDestination(for: RemoteNESGame.self) { game in
                GameCenterDetailView(game: game, store: store)
            }
            .task { await store.loadIfNeeded() }
            .alert("游戏中心", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Button("好", role: .cancel) { notice = nil }
            } message: { Text(notice ?? "") }
        }
        .preferredColorScheme(.dark)
    }
}

private struct GameCenterListView: View {
    let category: String
    @ObservedObject var store: GameCenterStore
    @State private var searchText = ""
    @State private var selectedGame: RemoteNESGame?
    @State private var downloadingGameID: String?
    @State private var actionMessage: String?

    private var filtered: [RemoteNESGame] {
        store.games.filter { game in
            (category == "全部" || game.category == category)
                && (searchText.isEmpty || game.title.localizedCaseInsensitiveContains(searchText))
        }
    }

    var body: some View {
        List {
            ForEach(filtered) { game in
                NavigationLink(value: game) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(game.title).font(.headline)
                        HStack {
                            Text(game.category).foregroundStyle(.cyan)
                            Text("· \(game.sourceName)").foregroundStyle(.secondary)
                        }
                        .font(.caption)
                    }
                    .padding(.vertical, 4)
                }
                .contextMenu {
                    Button {
                        selectedGame = game
                    } label: {
                        Label("查看详情", systemImage: "info.circle")
                    }
                    Button {
                        downloadingGameID = game.id
                        Task {
                            do {
                                let detail = try await store.detail(for: game)
                                let count = try await store.download(detail, library: GameLibrary.shared)
                                actionMessage = "已下载并导入 \(count) 个游戏，ZIP 压缩包已自动删除。"
                            } catch {
                                actionMessage = "下载失败：\(error.localizedDescription)"
                            }
                            downloadingGameID = nil
                        }
                    } label: {
                        Label("直接下载并导入", systemImage: "arrow.down.circle")
                    }
                    .disabled(downloadingGameID != nil)
                }
            }

            if store.hasMore {
                HStack {
                    Spacer()
                    if store.isLoadingMore {
                        ProgressView("正在加载…")
                    } else {
                        Button("加载更多游戏") { Task { await store.loadMore() } }
                    }
                    Spacer()
                }
                .listRowBackground(Color.clear)
            }
            if let error = store.errorMessage {
                Text(error).font(.caption).foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(red: 0.08, green: 0.10, blue: 0.15))
        .navigationTitle(category)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "搜索当前目录")
        .navigationDestination(for: RemoteNESGame.self) { game in
            GameCenterDetailView(game: game, store: store)
        }
        .sheet(item: $selectedGame) { game in
            NavigationStack { GameCenterDetailView(game: game, store: store) }
        }
        .alert("游戏中心", isPresented: Binding(get: { actionMessage != nil }, set: { if !$0 { actionMessage = nil } })) {
            Button("好", role: .cancel) { actionMessage = nil }
        } message: { Text(actionMessage ?? "") }
    }
}

private struct GameCenterDetailView: View {
    let game: RemoteNESGame
    @ObservedObject var store: GameCenterStore
    @State private var detail: GameCenterDetail?
    @State private var isLoading = true
    @State private var isDownloading = false
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: "gamecontroller.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(.cyan)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))

                Text(detail?.title ?? game.title).font(.title2.bold())
                if isLoading {
                    ProgressView("正在读取游戏详情…")
                } else if let detail {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("游戏简介").font(.headline)
                        Text(detail.description).foregroundStyle(.secondary)
                        if !detail.operation.isEmpty {
                            Text("操作指南").font(.headline).padding(.top, 8)
                            Text(detail.operation).foregroundStyle(.secondary)
                        }
                        Text("金手指资料").font(.headline).padding(.top, 8)
                        Text(detail.cheatNote ?? "详情页未发现明确的金手指代码；下载后还需要检查压缩包内容。")
                            .foregroundStyle(.secondary)
                    }
                }

                Button {
                    guard let detail else { return }
                    isDownloading = true
                    Task {
                        do {
                            let count = try await store.download(detail, library: GameLibrary.shared)
                            message = "下载并导入成功，共导入 \(count) 个游戏。压缩包已自动删除。"
                        } catch {
                            message = "下载或导入失败：\(error.localizedDescription)"
                        }
                        isDownloading = false
                    }
                } label: {
                    HStack {
                        if isDownloading { ProgressView().tint(.white) }
                        else { Image(systemName: "arrow.down.circle.fill") }
                        Text(isDownloading ? "正在下载并导入…" : "下载并导入主页")
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Color.blue, in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(.white)
                }
                .disabled(isLoading || isDownloading || detail?.downloadURL == nil)

                if detail?.downloadURL == nil && !isLoading {
                    Text("网站没有提供可识别的 ZIP 下载地址。")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            .padding(18)
        }
        .background(Color(red: 0.08, green: 0.10, blue: 0.15))
        .navigationTitle("游戏详情")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do { detail = try await store.detail(for: game) }
            catch { message = "读取详情失败：\(error.localizedDescription)" }
            isLoading = false
        }
        .alert("游戏中心", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好", role: .cancel) { message = nil }
        } message: { Text(message ?? "") }
    }
}
