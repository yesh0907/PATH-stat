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
    public func departures(for trip: Trip, after date: Date, limit: Int) -> [ScheduledDeparture] {
        var result: [ScheduledDeparture] = []
        var cursor = date
        while result.count < limit, let next = next(for: trip, after: cursor), next.date > cursor {
            result.append(next)
            cursor = next.date
        }
        return result
    }

    /// The next `limit` timetable trains for `trip` after `date`, shaped as `TrainArrival`s
    /// (`TrainArrival.scheduled`): the stand-ins for an empty realtime board, shared by the main
    /// board and the Live Activity.
    public func scheduledTrains(for trip: Trip, after date: Date, limit: Int) -> [TrainArrival] {
        departures(for: trip, after: date, limit: limit).map { .scheduled(trip: trip, departure: $0) }
    }

    /// The scheduled departure for the following slot after the realtime train at
    /// `realtimeNext` (see `ScheduledFollowing.following`), or nil without a usable one.
    public func followingDeparture(for trip: Trip, after realtimeNext: Date, now: Date) -> ScheduledDeparture? {
        let scheduled = departures(
            for: trip, after: realtimeNext.addingTimeInterval(-ScheduledFollowing.matchWindow - 1),
            limit: ScheduledFollowing.candidateLimit
        )
        let date = ScheduledFollowing.following(after: realtimeNext, scheduled: scheduled.map(\.date), now: now)
        return scheduled.first { $0.date == date }
    }
}

extension TrainArrival {
    /// A timetable departure for `trip`, shaped like a realtime train so cards and Live
    /// Activity views can render it; `isScheduled` marks it.
    ///
    /// - Headsign: the GTFS trip's `trip_headsign`, so an intermediate destination still names
    ///   where the train goes (Grove St → 23rd St reads "33rd Street"); `target` is then nil, so
    ///   `displayHeadsign` derives from it like an unidentified realtime train. Without a
    ///   headsign it falls back to the trip's destination (name and `target`).
    /// - Line: the timetable doesn't say which service runs, so `line` (and its colours) is set
    ///   only when exactly one line serves the trip.
    /// - `lastUpdated`: there is no feed update time, so it is the departure itself: a stable
    ///   placeholder that keeps replanned Live Activity content unchanged when nothing changed.
    public static func scheduled(trip: Trip, departure: ScheduledDeparture) -> TrainArrival {
        let lines = StationCatalog.lines(serving: trip.origin, to: trip.destination)
        let line = lines.count == 1 ? lines[0] : nil
        let date = departure.date
        return TrainArrival(
            id: ["scheduled", trip.origin.rawValue, trip.destination.rawValue, String(date.timeIntervalSince1970)]
                .joined(separator: "|"),
            station: trip.origin,
            direction: StationCatalog.direction(from: trip.origin, to: trip.destination) ?? .toNY,
            target: departure.headsign == nil ? trip.destination : nil,
            headsign: departure.headsign ?? StationCatalog.station(trip.destination).name,
            line: line,
            lineColors: line?.colorHex.split(separator: ",").map(String.init) ?? [],
            arrival: date,
            arrivalTimeMessage: "",
            lastUpdated: date,
            isScheduled: true
        )
    }
}
