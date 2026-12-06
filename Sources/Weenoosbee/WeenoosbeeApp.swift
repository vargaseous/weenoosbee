import SwiftUI

@main
struct WeenoosbeeApp: App {
    var body: some Scene {
        WindowGroup("Weenoosbee") {
            ContentView()
                .frame(minWidth: 610, minHeight: 510)
        }
        .windowResizability(.contentSize)
    }
}
