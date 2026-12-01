import CoreLocation
import Foundation
import PATHKit

/// One-shot gate used by `Scenario.loadingThenTrains` so UI tests can observe and measure the
/// loading cards, then deterministically complete the in-app load into live sample trains.
@MainActor
final class ScenarioLoadGate {
    private var released = false
    private var waiters: [UUID: CheckedContinuation<Void, Error>] = [:]

    func wait() async throws {
        if released { return }
        try Task.checkCancellation()
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if released {
                    continuation.resume()
                } else {
                    waiters[id] = continuation
                }
            }
        } onCancel: {
            Task { @MainActor in
                if let waiter = self.waiters.removeValue(forKey: id) {
                    waiter.resume(throwing: CancellationError())
                }
            }
        }
    }

    func release() {
        released = true
        let pending = waiters
        waiters.removeAll()
        for continuation in pending.values {
            continuation.resume()
        }
    }
}

/// Thread-safe attempt counter for `Scenario.trainsThenOffline`.
actor ScenarioFetchCounter {
    private var attempts = 0

    func nextAttempt() -> Int {
        attempts += 1
        return attempts
    }
}

/// Deterministic app states for UI tests, screenshots and previews.
///
/// Launch with `-UITestScenario <loading|loadingThenTrains|trains|singleTrain|noTrains|scheduleFallback|offline|locationDenied|offlineWithData>`
/// and optionally `-UITestLocation <lat>,<lon>`. Scenario mode uses a throwaway `TripStore`, a
/// stub feed, and fixed location state; the real `CLLocationManager` is never created.
enum Scenario: String, CaseIterable, Sendable {
    case loading
    /// Starts in the loading state and resolves to `trains` when the scenario-only
    /// `debug-complete-load` button is tapped, enabling deterministic in-app loading → trains tests.
    case loadingThenTrains
    case trains
    /// Like `trains`, but one run per line: Grove St → WTC has exactly one train,
    /// so the following-train placeholder shows.
    case singleTrain
    /// `singleTrain` plus a sample timetable, defaulting to Grove St → WTC: the following slot
    /// shows the scheduled following train instead of the placeholder.
    case singleTrainScheduled
    case noTrains
    case scheduleFallback
    case offline
    case locationDenied
    /// Starts with live trains on the first fetch, then fails subsequent refreshes so UI tests
    /// can measure an in-app fresh → failed-refresh transition in one launch.
    case trainsThenOffline
    /// Starts with a 3-minute-old snapshot and every fetch fails, so the "Can't update —
    /// showing data from … ago" status appears after the first refresh.
    case offlineWithData

    static let scenarioArgument = "-UITestScenario"
    static let locationArgument = "-UITestLocation"

    /// The scenario requested on the command line, if any. `-UITestLocation` or `-UITestFeedback`
    /// alone implies `.trains`.
    static func fromLaunchArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments)
        -> (scenario: Scenario, location: CLLocation?)? {
        let scenario = value(after: scenarioArgument, in: arguments).flatMap(Scenario.init(rawValue:))
        let location = value(after: locationArgument, in: arguments).flatMap(parseLocation)
        guard scenario != nil || location != nil || arguments.contains(FeedbackScenario.argument) else { return nil }
        return (scenario ?? .trains, location)
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    /// "40.7190,-74.0430" → CLLocation.
    static func parseLocation(_ text: String) -> CLLocation? {
        let parts = text.split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 2, let lat = parts[0], let lon = parts[1],
              (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        return CLLocation(latitude: lat, longitude: lon)
    }

    // MARK: Environment

    @MainActor
    func makeEnvironment(location override: CLLocation? = nil) -> AppEnvironment {
        let suite = "com.yesh0907.PATHStat.scenario.\(UUID().uuidString)"
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        let store = TripStore(suiteName: suite)

        let location: LocationService
        if self == .locationDenied {
            location = .fixed(authorization: .denied, location: nil)
        } else {
            location = .fixed(
                authorization: .authorized,
                location: override ?? StationCatalog.station(.groveStreet).location
            )
        }
        let now = Date.now
        let initialSnapshot: PATHSnapshot?
        switch self {
        case .offlineWithData: initialSnapshot = .sampleTrains(now: now.addingTimeInterval(-180))
        case .scheduleFallback: initialSnapshot = .sampleNoTrains(now: now)
        default: initialSnapshot = nil
        }
        let loadGate = self == .loadingThenTrains ? ScenarioLoadGate() : nil
        let fetchClosure: BoardModel.Fetch
        if let loadGate {
            fetchClosure = {
                try await loadGate.wait()
                return PATHSnapshot.sampleTrains(now: .now)
            }
        } else if self == .trainsThenOffline {
            let counter = ScenarioFetchCounter()
            fetchClosure = {
                if await counter.nextAttempt() == 1 {
                    return PATHSnapshot.sampleTrains(now: .now)
                }
                throw URLError(.notConnectedToInternet)
            }
        } else {
            fetchClosure = fetch
        }
        let model = BoardModel(
            store: store, initialSnapshot: initialSnapshot,
            initialSchedule: sampleSchedule(now: now), fetch: fetchClosure
        )
        if hasSampleSchedule { model.select(.groveToWTC, manual: true) }
        return AppEnvironment(
            model: model,
            location: location,
            widgetSync: nil,
            liveActivities: LiveActivityController(backend: Self.liveActivityBackend()),
            feedback: FeedbackScenario.fromLaunchArguments().makeCenter(),
            completeLoad: loadGate.map { gate in { gate.release() } },
            showDebugRefreshButton: self == .trainsThenOffline
        )
    }

    /// Whether the scenario ships the sample Grove St → WTC timetable (and opens on that trip).
    private var hasSampleSchedule: Bool { self == .scheduleFallback || self == .singleTrainScheduled }

    /// `scheduleFallback`'s first train stays about nine minutes out; `singleTrainScheduled`
    /// matches the realtime next train's slot (~95 s) so its following card exercises the normal
    /// skip-the-same-train path, not only an unmatched/extra realtime train.
    private func sampleSchedule(now: Date) -> TrainSchedule? {
        switch self {
        case .scheduleFallback:
            .sample(now: now)
        case .singleTrainScheduled:
            .sample(now: now, trip: .groveToWTC, offsets: [95, 660, 1_260])
        default:
            nil
        }
    }

    static let liveActivityBackendArgument = "-LiveActivityBackend"

    /// In-memory unless launched with `-LiveActivityBackend real` (manual ActivityKit checks).
    @MainActor
    static func liveActivityBackend(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> any LiveActivityBackend {
        value(after: liveActivityBackendArgument, in: arguments) == "real" ? ActivityKitBackend() : StubLiveActivityBackend()
    }

    var fetch: BoardModel.Fetch {
        switch self {
        case .loading, .loadingThenTrains:
            return {
                // Never returns, but stays cancellable.
                try await Task.sleep(for: .seconds(60 * 60 * 24 * 365))
                throw CancellationError()
            }
        case .trains, .trainsThenOffline, .locationDenied:
            return { PATHSnapshot.sampleTrains(now: .now) }
        case .singleTrain, .singleTrainScheduled:
            return { PATHSnapshot.sampleTrains(now: .now, runsPerLine: 1) }
        case .noTrains, .scheduleFallback:
            return { PATHSnapshot.sampleNoTrains(now: .now) }
        case .offline, .offlineWithData:
            return { throw URLError(.notConnectedToInternet) }
        }
    }
}

/// The objects the main screen needs.
@MainActor
struct AppEnvironment {
    let model: BoardModel
    let location: LocationService
    /// Shares fetched snapshots with the widget; nil in scenario mode.
    let widgetSync: WidgetSync?
    let liveActivities: LiveActivityController
    /// In-app feedback: GitHub + Keychain live; stub service + in-memory token in scenario mode.
    let feedback: FeedbackCenter
    /// Non-nil only in `Scenario.loadingThenTrains` to release the loading gate in UI tests.
    var completeLoad: (() -> Void)? = nil
    /// True only in `Scenario.trainsThenOffline` to trigger an in-app failed refresh in UI tests.
    var showDebugRefreshButton = false

    /// Scenario environment when launched with `-UITestScenario` / `-UITestLocation`, else live.
    static func launch() -> AppEnvironment {
        if let requested = Scenario.fromLaunchArguments() {
            return requested.scenario.makeEnvironment(location: requested.location)
        }
        // Favourites and the last trip live in the App Group so the widget can read them;
        // copy them over once from the pre-widget standard defaults.
        let store = TripStore.shared
        store.migrateIfNeeded(from: TripStore())
        TrainActivities.didStart = BackgroundRefresh.schedule
        let feedback = FeedbackCenter.live()
        BackgroundRefresh.feedback = feedback
        return AppEnvironment(
            model: BoardModel(store: store, scheduleRepository: .shared),
            location: LocationService(),
            widgetSync: WidgetSync(),
            liveActivities: LiveActivityController(
                backend: ActivityKitBackend(),
                scheduleBackgroundRefresh: BackgroundRefresh.schedule
            ),
            feedback: feedback
        )
    }
}

/// What the app shows at launch.
@MainActor
enum LaunchMode {
    case main(AppEnvironment)
    /// `-WidgetGallery <state>`: every widget family rendered for one fixed state.
    case widgetGallery(WidgetSampleState)
    /// `-LiveActivityGallery <state>`: the Live Activity views (Lock Screen, Dynamic Island) for
    /// one fixed sample state. Never touches ActivityKit or the caches.
    case liveActivityGallery(TrainActivitySampleState)

    nonisolated static let widgetGalleryArgument = "-WidgetGallery"
    nonisolated static let liveActivityGalleryArgument = "-LiveActivityGallery"

    static func fromLaunchArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> LaunchMode {
        if let index = arguments.firstIndex(of: widgetGalleryArgument),
           arguments.indices.contains(index + 1),
           let state = WidgetSampleState(rawValue: arguments[index + 1]) {
            return .widgetGallery(state)
        }
        if let index = arguments.firstIndex(of: liveActivityGalleryArgument),
           arguments.indices.contains(index + 1),
           let state = TrainActivitySampleState(rawValue: arguments[index + 1]) {
            return .liveActivityGallery(state)
        }
        return .main(.launch())
    }
}
