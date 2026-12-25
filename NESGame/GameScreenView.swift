import SwiftUI
import UIKit
import CoreGraphics
import SwiftNES

/// Runs the NES core on a dedicated actor. The frame loop remains actor-isolated,
/// avoiding the upstream SwiftNESRunner detached-task Sendable conflict.
actor NESGameRunner {
    private let emulator = NES()
    private var runningTask: Task<Void, Never>?

    func load(cartridge: NES.Cartridge) {
        guard runningTask == nil else { return }
        emulator.load(cartridge: cartridge)
    }

    func setInputs(_ buttons: NES.Controller.Button) {
        emulator.setInputs(playerOne: buttons)
    }

    func start() throws -> AsyncThrowingStream<NES.PPU.Frame, Error> {
        guard runningTask == nil else {
            throw NSError(domain: "NESGame", code: 1, userInfo: [NSLocalizedDescriptionKey: "游戏正在运行"])
        }

        let (stream, continuation) = AsyncThrowingStream<NES.PPU.Frame, Error>.makeStream(
            bufferingPolicy: .bufferingNewest(1)
        )

        runningTask = Task {
            let clock = ContinuousClock()
            var deadline = clock.now
            let frameDuration = Duration.seconds(1.0 / 60.0)

            do {
                while !Task.isCancelled {
                    let frame = try emulator.stepFrame()
                    continuation.yield(frame)
                    deadline += frameDuration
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
            runningTask = nil
        }

        continuation.onTermination = { _ in
            Task { await self.stop() }
        }
        return stream
    }

    func stop() async {
        guard let task = runningTask else { return }
        task.cancel()
        await task.value
    }
}

@MainActor
final class GameRuntime: ObservableObject {
    @Published var frame: CGImage?
    @Published var errorMessage: String?

    let runner = NESGameRunner()
    private var heldButtons: NES.Controller.Button = []
    private let romURL: URL
    private var playTask: Task<Void, Never>?

    init(romURL: URL) {
        self.romURL = romURL
    }

    func start() {
        guard playTask == nil else { return }
        playTask = Task {
            do {
                await runner.stop()
                let data = try Data(contentsOf: romURL)
                let cartridge = try NES.Cartridge(bytes: Array(data))
                await runner.load(cartridge: cartridge)
                let stream = try await runner.start()
                for try await nextFrame in stream {
                    guard !Task.isCancelled else { break }
                    frame = Self.makeImage(nextFrame)
                }
            } catch {
                errorMessage = error.localizedDescription
            }
            playTask = nil
        }
    }

    func stop() {
        playTask?.cancel()
        playTask = nil
        heldButtons = []
        Task {
            await runner.setInputs([])
            await runner.stop()
        }
    }

    func press(_ button: NES.Controller.Button) {
        heldButtons.insert(button)
        let buttons = heldButtons
        Task { await runner.setInputs(buttons) }
    }

    func release(_ button: NES.Controller.Button) {
        heldButtons.remove(button)
        let buttons = heldButtons
        Task { await runner.setInputs(buttons) }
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
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }
}

struct GameScreenView: View {
    let game: LocalGame
    let romURL: URL
    @Environment(\.dismiss) private var dismiss
    @StateObject private var runtime: GameRuntime

    init(game: LocalGame, romURL: URL) {
        self.game = game
        self.romURL = romURL
        _runtime = StateObject(wrappedValue: GameRuntime(romURL: romURL))
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 10) {
                    HStack {
                        Button {
                            runtime.stop()
                            dismiss()
                        } label: {
                            Image(systemName: "xmark.circle.fill").font(.title2)
                        }
                        Spacer()
                        Text(game.title).font(.headline).lineLimit(1)
                        Spacer()
                        Button("重启") {
                            runtime.stop()
                            runtime.start()
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)

                    Spacer(minLength: 0)
                    ZStack {
                        Rectangle().fill(Color(red: 0.08, green: 0.09, blue: 0.12))
                        if let frame = runtime.frame {
                            Image(decorative: frame, scale: 1)
                                .resizable()
                                .interpolation(.none)
                                .aspectRatio(256.0 / 240.0, contentMode: .fit)
                        } else {
                            VStack(spacing: 8) {
                                ProgressView().tint(.white)
                                Text("正在启动游戏…").font(.caption).foregroundStyle(.white.opacity(0.7))
                            }
                        }
                    }
                    .aspectRatio(256.0 / 240.0, contentMode: .fit)
                    .frame(maxWidth: proxy.size.width * 0.56)

                    Spacer(minLength: 0)
                    HStack(alignment: .center) {
                        DirectionPad(runtime: runtime)
                        Spacer(minLength: 10)
                        HStack(spacing: 14) {
                            HoldButton(title: "SELECT", color: .gray, button: .select, runtime: runtime)
                            HoldButton(title: "START", color: .gray, button: .start, runtime: runtime)
                        }
                        Spacer(minLength: 10)
                        HStack(spacing: 14) {
                            HoldButton(title: "B", color: .red, button: .b, runtime: runtime, size: 62)
                            HoldButton(title: "A", color: .red, button: .a, runtime: runtime, size: 62)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 18)
                }
                .foregroundStyle(.white)
            }
            .onAppear { runtime.start() }
            .onDisappear { runtime.stop() }
            .alert("游戏启动失败", isPresented: Binding(
                get: { runtime.errorMessage != nil },
                set: { if !$0 { runtime.errorMessage = nil } }
            )) {
                Button("好", role: .cancel) { runtime.errorMessage = nil }
            } message: {
                Text(runtime.errorMessage ?? "")
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }
}

private struct DirectionPad: View {
    @ObservedObject var runtime: GameRuntime

    var body: some View {
        VStack(spacing: 3) {
            HoldButton(title: "▲", color: .gray, button: .up, runtime: runtime, size: 38)
            HStack(spacing: 3) {
                HoldButton(title: "◀", color: .gray, button: .left, runtime: runtime, size: 38)
                Circle().fill(.white.opacity(0.12)).frame(width: 38, height: 38)
                HoldButton(title: "▶", color: .gray, button: .right, runtime: runtime, size: 38)
            }
            HoldButton(title: "▼", color: .gray, button: .down, runtime: runtime, size: 38)
        }
    }
}

private struct HoldButton: View {
    let title: String
    let color: Color
    let button: NES.Controller.Button
    @ObservedObject var runtime: GameRuntime
    var size: CGFloat = 44

    var body: some View {
        Text(title)
            .font(.system(size: title.count > 1 ? 10 : 20, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.opacity(0.78), in: Circle())
            .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 1.5))
            .contentShape(Circle())
            .onLongPressGesture(minimumDuration: 0, maximumDistance: 60, pressing: { pressing in
                if pressing { runtime.press(button) } else { runtime.release(button) }
            }, perform: {})
    }
}
