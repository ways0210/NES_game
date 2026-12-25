import SwiftUI
import UIKit

final class NESOrientationDelegate: NSObject, UIApplicationDelegate {
    static var orientationMask: UIInterfaceOrientationMask = .portrait

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        Self.orientationMask
    }
}

enum NESOrientation {
    static func set(_ mask: UIInterfaceOrientationMask) {
        NESOrientationDelegate.orientationMask = mask
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first else { return }

        scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        let preferences = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: mask)
        scene.requestGeometryUpdate(preferences) { error in
            print("Orientation update failed: \(error.localizedDescription)")
        }
    }
}

@main
struct NESGameApp: App {
    @UIApplicationDelegateAdaptor(NESOrientationDelegate.self) private var orientationDelegate
    @State private var showingGameCenter = false

    var body: some Scene {
        WindowGroup {
            GameLibraryView()
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    HStack {
                        Button { showingGameCenter = true } label: {
                            Label("游戏中心", systemImage: "globe.asia.australia.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(Color.blue.opacity(0.92), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        Spacer()
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial)
                }
                .sheet(isPresented: $showingGameCenter) {
                    GameCenterView()
                }
                .preferredColorScheme(.dark)
                .onAppear { NESOrientation.set(.portrait) }
        }
    }
}
