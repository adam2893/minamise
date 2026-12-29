import SwiftUI

@main
struct MinamiseApp: App {
    @State private var viewModel = MinamiseViewModel()
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @State private var isShowingOnboarding = false
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Self.configureLaunchForUITestingIfNeeded()

        // Local-only crash/hang summaries via Apple MetricKit (never auto-uploaded).
        MetricKitSubscriber.shared.start()
        Diagnostics.info(
            "App launch",
            category: .app,
            metadata: [
                "version": AppInfo.shortVersion,
                "build": AppInfo.buildNumber,
            ]
        )
    }

    /// Snapshot / UI-test launch hooks (no effect for normal users).
    ///
    /// - `FASTLANE_SNAPSHOT` is injected by SnapshotHelper.
    /// - `-UI_TEST_ONBOARDING` forces the first-run sheet for that screenshot.
    /// - Demo savings make the main screen look populated in marketing shots.
    private static func configureLaunchForUITestingIfNeeded() {
        let args = ProcessInfo.processInfo.arguments
        let defaults = UserDefaults.standard
        let isSnapshot = args.contains("FASTLANE_SNAPSHOT")
            || defaults.bool(forKey: "FASTLANE_SNAPSHOT")

        guard isSnapshot || args.contains("-UI_TEST_ONBOARDING") else { return }

        if args.contains("-UI_TEST_ONBOARDING") {
            defaults.set(false, forKey: "hasSeenOnboarding")
        } else if isSnapshot {
            defaults.set(true, forKey: "hasSeenOnboarding")
        }

        // Seed plausible dashboard numbers only under snapshot (not real installs).
        if isSnapshot, !args.contains("-UI_TEST_ONBOARDING") {
            defaults.set(Int64(1_280_000_000), forKey: "minamise.totalSavedBytes")
            defaults.set(47, forKey: "minamise.totalFiles")
            defaults.set(Int64(3_900_000_000), forKey: "minamise.totalInputBytes")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(viewModel)
                .sheet(isPresented: $isShowingOnboarding) {
                    OnboardingView()
                        .onDisappear { hasSeenOnboarding = true }
                }
                .onOpenURL { url in
                    viewModel.handleOpenURL(url)
                }
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active else { return }
                    Task { await viewModel.consumePendingSharedImportIfNeeded() }
                }
                .task {
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("-UI_TEST_DEMO_JOB") {
                        viewModel.seedDemoJobForUITesting()
                    }
                    #endif
                    isShowingOnboarding = !hasSeenOnboarding
                    // Snapshot demo totals are seeded in init, after the view
                    // model read the previous values — re-read them here.
                    viewModel.refreshSavingsDisplays()
                    await viewModel.consumePendingSharedImportIfNeeded()
                }
        }
    }
}
