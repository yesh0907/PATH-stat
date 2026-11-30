import Foundation
import PATHKit

/// Fixed widget states built with `WidgetTimeline.make` from PATHKit's sample snapshots, for
/// the app's `-WidgetGallery` mode, widget previews and placeholders.
enum WidgetSampleState: String, CaseIterable, Sendable {
    case live
    case due
    case stale
    case offline
    case unavailable
    case noTrains

    static let defaultTrip = TripPlanner.widgetSmartTrip(nearest: .groveStreet, favorites: FavoriteStation.defaults)

    /// Age of the sample snapshot's `fetchedAt` at `now`.
    var fetchedAgo: TimeInterval {
        switch self {
        case .live, .due, .noTrains, .unavailable: 4
        case .stale: 14 * 60
        case .offline: 3 * 60
        }
    }

    /// The timeline `WidgetTimeline.make` builds for this state at `now`.
    func timeline(trip: Trip = WidgetSampleState.defaultTrip, now: Date) -> (entries: [WidgetEntryState], reloadAt: Date) {
        let snapshot: PATHSnapshot?
        switch self {
        case .unavailable:
            snapshot = nil
        case .noTrains:
            snapshot = .sampleNoTrains(now: now)
        case .due:
            snapshot = dueSnapshot(trip: trip, now: now)
        case .live, .stale, .offline:
            // Upcoming trains relative to `now`, but fetched `fetchedAgo` earlier.
            snapshot = sampleSnapshot(now: now, shift: 0)
        }
        return WidgetTimeline.make(trip: trip, snapshot: snapshot, fetchFailed: self == .offline || self == .unavailable, now: now)
    }

    /// The first entry of `timeline(trip:now:)`.
    func entry(trip: Trip = WidgetSampleState.defaultTrip, now: Date) -> WidgetEntryState {
        timeline(trip: trip, now: now).entries[0]
    }

    /// Upcoming trains relative to `now - shift`, but fetched `fetchedAgo` before `now`.
    private func sampleSnapshot(now: Date, shift: TimeInterval) -> PATHSnapshot {
        PATHSnapshot(
            fetchedAt: now.addingTimeInterval(-fetchedAgo),
            boards: PATHSnapshot.sampleTrains(now: now.addingTimeInterval(-shift)).boards
        )
    }

    /// Shifts the sample board back so the train that becomes due in the unshifted timeline
    /// is already due at `now`; unshifted when no such entry exists.
    private func dueSnapshot(trip: Trip, now: Date) -> PATHSnapshot {
        let unshifted = sampleSnapshot(now: now, shift: 0)
        let entries = WidgetTimeline.make(trip: trip, snapshot: unshifted, fetchFailed: false, now: now).entries
        guard let due = entries.first(where: { entry in
            entry.trains.first.map { entry.countdown(for: $0) == .due } ?? false
        }) else {
            return unshifted
        }
        return sampleSnapshot(now: now, shift: due.date.timeIntervalSince(now))
    }
}
