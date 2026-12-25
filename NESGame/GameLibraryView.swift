import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct LocalGame: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String
    var fileName: String
    var storedName: String
    var importedAt: Date? = Date()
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
    @Published private(set) var games: [LocalGame] = []

    init() {
        _ = gamesURL // 启动时就创建 Documents/NESGames，方便用户从「文件」App 手动放入 ROM。
        loadIndex()
    }

    func refresh() { loadIndex() }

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
    func importFile(from source: URL) throws -> Int {
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }

        switch source.pathExtension.lowercased() {
        case "nes":
            let data = try Data(contentsOf: source)
            try importROMData(
                data,
                originalName: source.lastPathComponent,
                title: source.deletingPathExtension().lastPathComponent
            )
            return 1

        case "zip":
            let data = try Data(contentsOf: source)
            let entries = try ZipReader.nesFiles(in: data)
            guard !entries.isEmpty else { throw ImportError.emptyArchive }
            var imported = 0
            for entry in entries {
                let fileName = (entry.name as NSString).lastPathComponent
                let title = (fileName as NSString).deletingPathExtension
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
        games.removeAll { $0.id == game.id }
        saveIndex()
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
        let suffix = ".\\(URL(fileURLWithPath: game.fileName).pathExtension)"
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
            case .emptyArchive: return "这个压缩包里没有找到 .nes 游戏。"
            }
        }
    }
}

struct GameLibraryView: View {
    @StateObject private var library = GameLibrary()
    @State private var showingImporter = false
    @State private var showingSettings = false
    @State private var selectedGame: LocalGame?
    @State private var errorMessage: String?
    @State private var importToast: String?
    @State private var searchText = ""
    @State private var sortOrder: GameSortOrder = .newest
    @State private var renamingGame: LocalGame?

    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 12)]

    /// 按名字或文件名过滤。
    private var filteredGames: [LocalGame] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let ordered = library.games.sorted { lhs, rhs in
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
        guard !query.isEmpty else { return ordered }
        return ordered.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || $0.fileName.localizedCaseInsensitiveContains(query)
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
        NavigationStack {
            ZStack {
                LinearGradient(colors: [Color(red: 0.07, green: 0.09, blue: 0.14),
                                        Color(red: 0.12, green: 0.15, blue: 0.22)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()

                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("NES GAME").font(.system(size: 30, weight: .black, design: .rounded))
                            Text("离线红白机游戏厅").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Menu {
                            Picker("排序方式", selection: $sortOrder) {
                                ForEach(GameSortOrder.allCases) { order in
                                    Text(order.title).tag(order)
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
                                .font(.headline)
                                .padding(.horizontal, 18).padding(.vertical, 12)
                                .background(.blue.gradient, in: Capsule())
                        }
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
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 34))
                                .foregroundStyle(.secondary)
                            Text("没有找到「\(searchText)」")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVGrid(columns: columns, spacing: 12) {
                                ForEach(filteredGames) { game in
                                    Button { selectedGame = game } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            ZStack {
                                                RoundedRectangle(cornerRadius: 12)
                                                    .fill(LinearGradient(colors: [.indigo.opacity(0.8), .purple.opacity(0.65)],
                                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                                                Image(systemName: "gamecontroller.fill")
                                                    .font(.system(size: 26))
                                                    .foregroundStyle(.white.opacity(0.9))
                                            }
                                            .frame(height: 68)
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
                                            renamingGame = game
                                        } label: {
                                            Label("自定义名称", systemImage: "pencil")
                                        }
                                        Button(role: .destructive) { library.delete(game) } label: {
                                            Label("删除游戏", systemImage: "trash")
                                        }
                                    }
                                }
                            }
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
            .sheet(isPresented: $showingSettings) {
                GlobalSettingsView()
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
            .fullScreenCover(item: $selectedGame) { game in
                GameScreenView(game: game, romURL: library.romURL(for: game))
            }
        }
    }
}

private struct RenameGameSheet: View {
    let game: LocalGame
    let onSave: (String) -> Void
    @Environment(\\.dismiss) private var dismiss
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
                        Text(".\\(URL(fileURLWithPath: game.fileName).pathExtension)")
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
