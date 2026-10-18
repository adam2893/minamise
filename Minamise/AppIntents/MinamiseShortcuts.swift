import AppIntents

struct MinamiseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: MinamiseFileIntent(),
            phrases: ["Minamise a file with \(.applicationName)"],
            shortTitle: "Minamise File",
            systemImageName: "arrow.down.circle"
        )
    }
}
