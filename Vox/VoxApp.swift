import SwiftUI

@main
struct VoxApp: App {
    var body: some Scene {
        WindowGroup("Vox") {
            ContentView()
                .frame(minWidth: 760, idealWidth: 820, minHeight: 660, idealHeight: 720)
                .background(Color.peakCream)
        }
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}
