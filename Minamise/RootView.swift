import SwiftUI

@MainActor
struct RootView: View {
    #if DEBUG
    @State private var showsLibrary: Bool
    @State private var selection: RootTab

    init() {
        let enabled = ProcessInfo.processInfo.arguments.contains("-UI_TEST_LIBRARY_TAB")
        _showsLibrary = State(initialValue: enabled)
        _selection = State(initialValue: enabled ? .library : .minimise)
    }
    #endif

    var body: some View {
        #if DEBUG
        if showsLibrary {
            TabView(selection: $selection) {
                Tab("Minimise", systemImage: "arrow.down.circle", value: RootTab.minimise) {
                    ContentView()
                }
                Tab("Library", systemImage: "photo.on.rectangle", value: RootTab.library) {
                    LibraryCleanerView()
                }
            }
        } else {
            ContentView()
        }
        #else
        ContentView()
        #endif
    }
}

#if DEBUG
private enum RootTab: Hashable {
    case minimise
    case library
}
#endif
