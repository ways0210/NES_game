import SwiftUI

@main
struct NESGameApp: App {
    var body: some Scene {
        WindowGroup {
            GameLibraryView()
                .preferredColorScheme(.dark)
        }
    }
}
