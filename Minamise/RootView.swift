import SwiftUI

@MainActor
struct RootView: View {
    @State private var selection: RootTab

    init() {
        #if DEBUG
        let startOnLibrary = ProcessInfo.processInfo.arguments.contains("-UI_TEST_LIBRARY_TAB")
        _selection = State(initialValue: startOnLibrary ? .library : .minimise)
        #else
        _selection = State(initialValue: .minimise)
        #endif
    }

    var body: some View {
        TabView(selection: $selection) {
            Tab("Minamise", systemImage: "arrow.down.circle", value: RootTab.minimise) {
                ContentView()
            }
            Tab("Library", systemImage: "photo.on.rectangle", value: RootTab.library) {
                LibraryCleanerView()
            }
        }
    }
}

private enum RootTab: Hashable {
    case minimise
    case library
}
