import SwiftUI

struct GameScreenView: View {
    let game: LocalGame
    let romURL: URL
    @Environment(\.dismiss) private var dismiss
    @State private var showNotice = true

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 0) {
                    HStack {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark.circle.fill").font(.title2)
                        }
                        Spacer()
                        Text(game.title).font(.headline)
                        Spacer()
                        Image(systemName: "camera").font(.title2).foregroundStyle(.white.opacity(0.7))
                    }
                    .padding(.horizontal, 24).padding(.top, 12)

                    Spacer(minLength: 8)
                    ZStack {
                        RoundedRectangle(cornerRadius: 8).fill(Color(red: 0.10, green: 0.12, blue: 0.16))
                        VStack(spacing: 8) {
                            Image(systemName: "gamecontroller.fill").font(.system(size: 44))
                            Text("模拟核心接入中").font(.title3.bold())
                            Text("ROM 已导入并通过 iNES 文件头检查")
                                .font(.caption).foregroundStyle(.white.opacity(0.55))
                        }
                        .foregroundStyle(.white.opacity(0.75))
                    }
                    .aspectRatio(256.0 / 240.0, contentMode: .fit)
                    .frame(maxWidth: proxy.size.width * 0.52)

                    Spacer(minLength: 8)
                    HStack(alignment: .center) {
                        DirectionPad()
                        Spacer(minLength: 24)
                        HStack(spacing: 18) {
                            SystemButton(title: "SELECT")
                            SystemButton(title: "START")
                        }
                        Spacer(minLength: 24)
                        HStack(spacing: 18) {
                            ActionButton(title: "B")
                            ActionButton(title: "A")
                        }
                    }
                    .padding(.horizontal, 30)
                    .padding(.bottom, 18)
                }
            }
            .foregroundStyle(.white)
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .alert("初版提示", isPresented: $showNotice) {
            Button("知道了", role: .cancel) { }
        } message: {
            Text("当前版本已完成本地 ROM 导入和横屏操作界面原型，NES 模拟核心尚未接入，暂时不能开始实际游戏。")
        }
    }
}

private struct DirectionPad: View {
    var body: some View {
        ZStack {
            Circle().fill(.white.opacity(0.08)).frame(width: 116, height: 116)
            Image(systemName: "circle.grid.cross.fill")
                .font(.system(size: 76))
                .foregroundStyle(.white.opacity(0.62))
        }
        .frame(width: 120, height: 120)
    }
}

private struct ActionButton: View {
    let title: String
    var body: some View {
        Text(title).font(.system(size: 25, weight: .black, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 66, height: 66)
            .background(Color.red.opacity(0.78), in: Circle())
            .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 2))
    }
}

private struct SystemButton: View {
    let title: String
    var body: some View {
        Text(title).font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white.opacity(0.8))
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(.white.opacity(0.17), in: Capsule())
    }
}
