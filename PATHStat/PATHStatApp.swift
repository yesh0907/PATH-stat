import SwiftUI

@main
struct PATHStatApp: App {
    @State private var launchMode = LaunchMode.fromLaunchArguments()

    init() {
        // Installed here (not in AppEnvironment.launch) so Live Activity intents that start the
        // app process without building the main scene still schedule refreshes.
        guard BackgroundRefresh.isEnabled else { return }
        TrainActivities.didStart = {
            BackgroundRefresh.schedule()
            Task { await ContinuedRefresh.start() }
        }
        TrainActivities.didEnd = { ContinuedRefresh.stop() }
        ContinuedRefresh.register()
    }

    var body: some Scene {
        WindowGroup {
            switch launchMode {
            case .main(let environment):
                MainView(
                    model: environment.model,
                    location: environment.location,
                    widgetSync: environment.widgetSync,
                    liveActivities: environment.liveActivities,
                    feedback: environment.feedback,
                    completeLoad: environment.completeLoad,
                    showDebugRefreshButton: environment.showDebugRefreshButton
                )
            case .widgetGallery(let state):
                WidgetGalleryView(state: state)
            case .liveActivityGallery(let state):
                LiveActivityGalleryView(state: state)
            }
        }
        // Best-effort Live Activity / widget refresh; a no-op in scenario and gallery modes.
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await BackgroundRefresh.perform()
        }
    }
}
