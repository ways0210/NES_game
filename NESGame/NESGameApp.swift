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
            print("Orientation update failed: \\(error.localizedDescription)")
        }
    }
}

@main
struct NESGameApp: App {
    @UIApplicationDelegateAdaptor(NESOrientationDelegate.self) private var orientationDelegate

    var body: some Scene {
        WindowGroup {
            GameLibraryView()
                .preferredColorScheme(.dark)
                .onAppear { NESOrientation.set(.portrait) }
        }
    }
}
