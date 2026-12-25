import SwiftUI
import UniformTypeIdentifiers

struct LocalGame: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String
    var fileName: String
    var storedName: String
}

@MainActor
final class GameLibrary: ObservableObject {
    @Published private(set) var games: [LocalGame] = []
    private let folderName = "Games"

    init() { loadIndex() }

    private var gamesURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent(folderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private var indexURL: URL { gamesURL.appendingPathComponent("library.json") }

    func importROM(from source: URL) throws {
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }

        guard source.pathExtension.lowercased() == "nes" else {
            throw ImportError.unsupportedFile
        }
        let data = try Data(contentsOf: source)
        guard data.count >= 16, data.prefix(4) == Data([0x4E, 0x45, 0x53, 0x1A]) else {
            throw ImportError.invalidROM
        }

        let safeName = UUID().uuidString + ".nes"
        try data.write(to: gamesURL.appendingPathComponent(safeName), options: .atomic)
        let game = LocalGame(title: source.deletingPathExtension().lastPathComponent,
                             fileName: source.lastPathComponent,
                             storedName: safeName)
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
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([LocalGame].self, from: data) else { return }
        games = decoded.filter { FileManager.default.fileExists(atPath: romURL(for: $0).path) }
    }

    private func saveIndex() {
        guard let data = try? JSONEncoder().encode(games) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }

    enum ImportError: LocalizedError {
        case unsupportedFile, invalidROM
        var errorDescription: String? {
            switch self {
            case .unsupportedFile: return "目前初版只支持 .nes 文件，ZIP 导入会在下一阶段加入。"
            case .invalidROM: return "文件不是有效的 iNES ROM，或文件已损坏。"
            }
        }
    }
}

struct GameLibraryView: View {
    @StateObject private var library = GameLibrary()
    @State private var showingImporter = false
    @State private var selectedGame: LocalGame?
    @State private var errorMessage: String?

    private let columns = [GridItem(.adaptive(minimum: 180), spacing: 16)]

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
                        Button { showingImporter = true } label: {
                            Label("导入游戏", systemImage: "plus")
                                .font(.headline)
                                .padding(.horizontal, 18).padding(.vertical, 12)
                                .background(.blue.gradient, in: Capsule())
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
                    } else {
                        ScrollView {
                            LazyVGrid(columns: columns, spacing: 16) {
                                ForEach(library.games) { game in
                                    Button { selectedGame = game } label: {
                                        VStack(alignment: .leading, spacing: 10) {
                                            ZStack {
                                                RoundedRectangle(cornerRadius: 16)
                                                    .fill(LinearGradient(colors: [.indigo.opacity(0.8), .purple.opacity(0.65)],
                                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                                                Image(systemName: "gamecontroller.fill")
                                                    .font(.system(size: 42))
                                                    .foregroundStyle(.white.opacity(0.9))
                                            }
                                            .frame(height: 110)
                                            Text(game.title).font(.headline).lineLimit(1)
                                            Text(game.fileName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                        .padding(12)
                                        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button(role: .destructive) { library.delete(game) } label: {
                                            Label("删除游戏", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(24)
            }
            .toolbar(.hidden, for: .navigationBar)
            .fileImporter(isPresented: $showingImporter,
                          allowedContentTypes: [UTType(filenameExtension: "nes") ?? .data],
                          allowsMultipleSelection: true) { result in
                do {
                    for url in try result.get() { try library.importROM(from: url) }
                } catch { errorMessage = error.localizedDescription }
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
