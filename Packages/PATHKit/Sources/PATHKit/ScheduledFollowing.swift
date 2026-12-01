import Foundation

/// Fills the "following train" slot from the published timetable when the realtime feed lists
/// only one upcoming train. Pure selection logic; scheduled departures are never predictions.
public enum ScheduledFollowing {
    /// A scheduled departure within this distance of the realtime next train is treated as
    /// that same train, whether it runs early or late. PATH runs late far more often than
    /// early, and a few minutes of drift is normal; headways below ~6 minutes are rare, so
    /// ±3 minutes rarely swallows the genuine following train. If a realtime train runs more
    /// than this far from its timetable slot it is treated as an extra train, and the
    /// timetable departure that follows it is shown.
    public static let matchWindow: TimeInterval = 3 * 60
    /// A scheduled following train further than this after the realtime next train is not shown
    /// (the placeholder stays): hours later is not a useful "following" train.
    public static let horizon: TimeInterval = 60 * 60

    /// How many timetable departures to look at around the realtime next train.
    static let candidateLimit = 6

    /// The scheduled departure to show after the realtime train arriving at `realtimeNext`.
    ///
    /// 1. The realtime train's timetable counterpart is the scheduled departure nearest to
    ///    `realtimeNext` within `matchWindow` (the earlier one on a tie), if any.
    /// 2. The result is the first scheduled departure strictly after both `realtimeNext` and
    ///    that counterpart (so the same train is never shown twice), and after `now`, no more
    ///    than `horizon` after `realtimeNext`.
    ///
    /// - Parameter scheduled: timetable departures for the trip, ascending (departures before
    ///   `realtimeNext - matchWindow` may be omitted).
    public static func following(after realtimeNext: Date, scheduled: [Date], now: Date) -> Date? {
        let counterpart = scheduled
            .filter { abs($0.timeIntervalSince(realtimeNext)) <= matchWindow }
            .min { abs($0.timeIntervalSince(realtimeNext)) < abs($1.timeIntervalSince(realtimeNext)) }
        let floor = max(realtimeNext, counterpart ?? realtimeNext, now)
        return scheduled.first { $0 > floor && $0.timeIntervalSince(realtimeNext) <= horizon }
    }
}

extension TrainSchedule {
    /// Up to `limit` scheduled departures for `trip`, ascending, each strictly after `date`.
    public func departures(for trip: Trip, after date: Date, limit: Int) -> [Date] {
        var result: [Date] = []
        var cursor = date
        while result.count < limit, let next = nextDeparture(for: trip, after: cursor), next > cursor {
            result.append(next)
            cursor = next
        }
        return result
    }

    /// The scheduled departure for the following slot after the realtime train at
    /// `realtimeNext` (see `ScheduledFollowing.following`), or nil without a usable one.
    public func followingDeparture(for trip: Trip, after realtimeNext: Date, now: Date) -> Date? {
        let scheduled = departures(
            for: trip, after: realtimeNext.addingTimeInterval(-ScheduledFollowing.matchWindow - 1),
            limit: ScheduledFollowing.candidateLimit
        )
        return ScheduledFollowing.following(after: realtimeNext, scheduled: scheduled, now: now)
    }
}

extension TrainArrival {
    /// A timetable departure for `trip`, shaped like a realtime train so cards and Live
    /// Activity views can render it; `isScheduled` marks it. The timetable doesn't say which
    /// service runs, so `line` (and its colours) is set only when exactly one line serves the trip.
    /// It has no feed update time either, so `lastUpdated` is the departure itself: a stable
    /// placeholder that keeps replanned Live Activity content unchanged when nothing changed.
    public static func scheduled(trip: Trip, departure: Date) -> TrainArrival {
        let lines = StationCatalog.lines(serving: trip.origin, to: trip.destination)
        let line = lines.count == 1 ? lines[0] : nil
        let destination = StationCatalog.station(trip.destination)
        return TrainArrival(
            id: ["scheduled", trip.origin.rawValue, trip.destination.rawValue, String(departure.timeIntervalSince1970)]
                .joined(separator: "|"),
            station: trip.origin,
            direction: StationCatalog.direction(from: trip.origin, to: trip.destination) ?? .toNY,
            target: trip.destination,
            headsign: destination.name,
            line: line,
            lineColors: line?.colorHex.split(separator: ",").map(String.init) ?? [],
            arrival: departure,
            arrivalTimeMessage: "",
            lastUpdated: departure,
            isScheduled: true
        )
    }
}
