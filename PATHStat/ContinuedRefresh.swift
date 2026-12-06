import BackgroundTasks
import Foundation
import os
import PATHKit

/// iOS 26+ user-initiated refresh loop: while the user's Live Activity runs, a
/// `BGContinuedProcessingTask` keeps calling `TrainActivities.refresh()` every
/// `TrainActivityPlanner.continuedRefreshInterval` after the app is backgrounded. Finite (ends with
/// the activity) and cancellable; older systems, expired/cancelled tasks and rejected submissions
/// fall back to `BackgroundRefresh` (BGAppRefreshTask). Never ends the Live Activity itself.
/// No new `UIBackgroundModes` entry is needed (only the `BGTaskSchedulerPermittedIdentifiers` entry).
@MainActor
enum ContinuedRefresh {
    /// Also listed in Info.plist `BGTaskSchedulerPermittedIdentifiers`.
    static let identifier = "com.yesh0907.PATHStat.liveActivityRefresh"

    private static let logger = Logger(subsystem: "com.yesh0907.PATHStat", category: "liveactivity")
    private static var registrationAttempted = false
    private static var registered = false
    private static var pending = false
    /// A `Run` (type-erased: the class is iOS 26+ only).
    private static var run: AnyObject?

    /// One system task execution; `finish` is idempotent so cancel and the loop can race safely.
    @MainActor
    @available(iOS 26.0, *)
    private final class Run {
        let task: BGContinuedProcessingTask
        var loop: Task<Void, Never>?
        private var finished = false

        init(task: BGContinuedProcessingTask) { self.task = task }

        func finish(success: Bool) {
            guard !finished else { return }
            finished = true
            loop?.cancel()
            task.setTaskCompleted(success: success)
        }
    }

    /// Registers the launch handler once (a duplicate registration crashes). Call at app init.
    static func register() {
        guard BackgroundRefresh.isEnabled, !registrationAttempted else { return }
        guard #available(iOS 26.0, *) else { return }
        registrationAttempted = true
        let ok = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { @Sendable task in
            nonisolated(unsafe) let task = task
            if #available(iOS 26.0, *), let continued = task as? BGContinuedProcessingTask {
                continued.expirationHandler = {
                    Task { @MainActor in expireCurrent() }
                }
            }
            Task { @MainActor in
                guard #available(iOS 26.0, *), let continued = task as? BGContinuedProcessingTask else { return }
                begin(continued)
            }
        }
        registered = ok
        if !ok { logger.error("Continued refresh handler not registered") }
    }

    /// Submits the request (needs the app in the foreground: the user just started the activity).
    /// Failures are logged and ignored; the app-refresh fallback is already scheduled.
    static func start() async {
        guard BackgroundRefresh.isEnabled, registered else { return }
        guard #available(iOS 26.0, *) else { return }
        guard !pending, run == nil, TrainActivities.current != nil else { return }
        let request = BGContinuedProcessingTaskRequest(
            identifier: identifier, title: "PATH train updates", subtitle: "Starting…"
        )
        pending = true
        do {
            if #available(iOS 27.0, *) {
                try await BGTaskScheduler.shared.submitTaskRequest(request)
            } else {
                try BGTaskScheduler.shared.submit(request)
            }
            logger.info("Submitted continued refresh")
        } catch {
            pending = false
            logger.error("Continued refresh not submitted: \(String(describing: error), privacy: .public)")
        }
    }

    /// Cancels a pending request and completes a running task (activity stopped, replaced or over).
    static func stop() {
        guard #available(iOS 26.0, *) else { return }
        pending = false
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        (run as? Run)?.finish(success: true)
        run = nil
    }

    @available(iOS 26.0, *)
    private static func begin(_ task: BGContinuedProcessingTask) {
        pending = false
        (run as? Run)?.finish(success: false)
        guard TrainActivities.current != nil else {
            task.setTaskCompleted(success: true)
            return
        }
        let current = Run(task: task)
        run = current
        current.loop = Task { @MainActor in
            await loop(current)
        }
    }

    @available(iOS 26.0, *)
    private static func expireCurrent() {
        guard let current = run as? Run else { return }
        run = nil
        current.finish(success: false)
        logger.info("Continued refresh expired; falling back to background refresh")
        BackgroundRefresh.schedule()
    }

    @available(iOS 26.0, *)
    private static func loop(_ current: Run) async {
        let interval = TrainActivityPlanner.continuedRefreshInterval
        let endsAt = TrainActivities.current?.content.state.endsAt ?? .now
        let total = TrainActivityPlanner.continuedRefreshCycles(remaining: endsAt.timeIntervalSinceNow, interval: interval)
        current.task.progress.totalUnitCount = Int64(total)
        current.task.progress.completedUnitCount = 0
        var completed = 0
        while !Task.isCancelled {
            guard TrainActivities.current != nil else { break }
            if let endsAt = TrainActivities.current?.content.state.endsAt, Date.now >= endsAt {
                await TrainActivities.endExpired()
                break
            }
            await TrainActivities.refresh()
            completed += 1
            current.task.progress.completedUnitCount = Int64(min(completed, total))
            guard let activity = TrainActivities.current else { break }
            let state = activity.content.state
            current.task.updateTitle("PATH train updates", subtitle: "\(activity.attributes.trip.title) · refreshing every \(Int(interval)) s")
            let remaining = state.endsAt.timeIntervalSinceNow
            if remaining <= 0 {
                await TrainActivities.endExpired()
                break
            }
            do { try await Task.sleep(for: .seconds(min(interval, remaining))) } catch { break }
        }
        guard run === current else { return }
        run = nil
        if !Task.isCancelled { current.task.progress.completedUnitCount = current.task.progress.totalUnitCount }
        current.finish(success: true)
        logger.info("Continued refresh finished after \(completed) cycles")
    }
}
