import CoreLocation
import Foundation
import Observation
import os

/// State for the main screen: the selected trip, the latest feed snapshot, and favourite stations.
@MainActor
@Observable
public final class BoardModel {
    public typealias Fetch = @Sendable () async throws -> PATHSnapshot

    public private(set) var trip: Trip
    public private(set) var snapshot: PATHSnapshot?
    public private(set) var errorMessage: String?
    public private(set) var isLoading = false
    /// When the current `snapshot` was fetched.
    public private(set) var lastFetchAt: Date?
    public private(set) var favorites: [FavoriteStation]

    @ObservationIgnored private let fetch: Fetch
    @ObservationIgnored private let store: TripStore
    @ObservationIgnored private let scheduleRepository: ScheduleRepository?
    private var schedule: TrainSchedule?
    /// Set once the user picks a trip/station/destination this session.
    @ObservationIgnored private var hasManualSelection = false
    /// The fetch every concurrent `refresh()` caller shares.
    @ObservationIgnored private var inFlight: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(subsystem: "com.yesh0907.PATHStat", category: "feed")

    /// - Parameter initialSnapshot: shown before the first fetch (e.g. data from an earlier
    ///   session); sets `lastFetchAt` to its `fetchedAt`.
    public init(
        store: TripStore = TripStore(),
        initialSnapshot: PATHSnapshot? = nil,
        initialSchedule: TrainSchedule? = nil,
        scheduleRepository: ScheduleRepository? = nil,
        fetch: @escaping Fetch = { try await PATHClient().fetchSnapshot() }
    ) {
        store.migrateLegacyInPlaceIfNeeded()
        self.store = store
        self.fetch = fetch
        let savedFavorites = store.favoriteStations
        favorites = savedFavorites
        trip = TripPlanner.defaultTrip(location: nil, lastTrip: store.lastTrip, favorites: savedFavorites)
        snapshot = initialSnapshot
        lastFetchAt = initialSnapshot?.fetchedAt
        schedule = initialSchedule
        self.scheduleRepository = scheduleRepository
    }

    // MARK: Board

    public func board(now: Date) -> DepartureBoard? {
        board(toward: trip.destination, now: now)
    }

    public func board(toward destination: StationCode, now: Date) -> DepartureBoard? {
        snapshot?.departures(at: trip.origin, toward: destination, now: now)
    }

    public func nextScheduledDeparture(now: Date) -> Date? {
        nextScheduledDeparture(toward: trip.destination, now: now)
    }

    public func nextScheduledDeparture(toward destination: StationCode, now: Date) -> Date? {
        guard let schedule = fallbackSchedule(toward: destination, now: now) else { return nil }
        return schedule.nextDeparture(for: Trip.route(from: trip.origin, to: destination), after: now)
    }

    /// Up to two timetable trains standing in for the realtime board, matching the Live
    /// Activity: non-empty only when `nextScheduledDeparture` is (an empty realtime board, or
    /// no board after a failed fetch). The board shows two as its Next and Following cards.
    public func scheduledTrains(toward destination: StationCode, now: Date) -> [TrainArrival] {
        guard let schedule = fallbackSchedule(toward: destination, now: now) else { return [] }
        return schedule.scheduledTrains(for: Trip.route(from: trip.origin, to: destination), after: now, limit: 2)
    }

    /// The timetable when realtime has nothing to show toward `destination`, else nil.
    private func fallbackSchedule(toward destination: StationCode, now: Date) -> TrainSchedule? {
        guard let schedule else { return nil }
        let live = board(toward: destination, now: now)
        return live?.trains.isEmpty ?? (errorMessage != nil) ? schedule : nil
    }

    /// The scheduled train for the following slot when the realtime board lists exactly one
    /// train (`ScheduledFollowing`); nil with no timetable, no match, or two or more realtime trains.
    public func scheduledFollowing(toward destination: StationCode, now: Date) -> TrainArrival? {
        guard let schedule, let trains = board(toward: destination, now: now)?.trains,
              trains.count == 1, let next = trains.first else { return nil }
        let route = Trip.route(from: trip.origin, to: destination)
        return schedule.followingDeparture(for: route, after: next.arrival, now: now)
            .map { TrainArrival.scheduled(trip: route, departure: $0) }
    }

    public func refreshSchedule() async {
        guard let scheduleRepository else { return }
        if schedule == nil { schedule = await scheduleRepository.cachedSchedule() }
        schedule = await scheduleRepository.refresh()
    }

    public var destinationOptions: (termini: [DestinationOption], otherStops: [DestinationOption]) {
        StationCatalog.destinationOptions(from: trip.origin)
    }

    /// The two one-tap destinations for the direction control on the main screen.
    public var quickDestinations: [StationCode] {
        TripPlanner.quickDestinations(from: trip.origin, favorites: favorites)
    }

    /// Fetches the feed. The fetch is trip-independent, so concurrent callers (refresh loop,
    /// pull-to-refresh, Retry) share one in-flight fetch. Cancelling a caller doesn't cancel
    /// the shared fetch; its result still lands.
    public func refresh() async {
        if let inFlight {
            await inFlight.value
            return
        }
        isLoading = true
        let task = Task { @MainActor in
            await self.performFetch()
            // Cleared here, not by the caller, so only the completed fetch resets the state.
            self.inFlight = nil
            self.isLoading = false
        }
        inFlight = task
        await task.value
    }

    private func performFetch() async {
        do {
            let result = try await fetch()
            snapshot = result
            lastFetchAt = result.fetchedAt
            errorMessage = nil
        } catch is CancellationError {
            // A cancelled fetch is not a feed error.
        } catch {
            // Keep the previous snapshot visible; the offline banner flags its age.
            let pathError = PATHError.from(error)
            logger.error("Feed fetch failed: \(String(describing: pathError), privacy: .public)")
            errorMessage = pathError.errorDescription ?? "The PATH feed is unavailable."
        }
    }

    // MARK: Trip selection

    /// Shows `trip`. Manual selections are remembered as the last trip and stop the
    /// location-based default from overriding the user's choice this session; non-manual
    /// selections never touch the stored last trip.
    public func select(_ trip: Trip, manual: Bool) {
        self.trip = trip
        if manual {
            hasManualSelection = true
            store.lastTrip = trip
        }
    }

    /// Switches origin, keeping the destination when it's still reachable on one line.
    public func selectStation(_ station: StationCode) {
        let destination = TripPlanner.defaultDestination(from: station, preferring: trip.destination)
        select(Trip.route(from: station, to: destination), manual: true)
    }

    /// Switches destination. Ignores one not reachable on a single line from the origin
    /// (including the origin itself).
    public func selectDestination(_ destination: StationCode) {
        guard !StationCatalog.lines(serving: trip.origin, to: destination).isEmpty else { return }
        select(Trip.route(from: trip.origin, to: destination), manual: true)
    }

    /// Applies the smart default for `location` / `authorization`. Re-applied on every fresh
    /// fix and authorization change until the user makes a manual choice this session. Fixes
    /// come only from one-shot `requestLocation()` calls at launch and on returning to the
    /// foreground, so the trip doesn't thrash while the screen is in use.
    public func locationDidChange(_ location: CLLocation?, authorization: LocationAuthorization) {
        // Remember the nearest station on every fresh fix, even after a manual selection:
        // the widget's smart mode reads it when it can't get a fix of its own.
        if authorization == .authorized, let location {
            store.lastNearestStation = TripPlanner.nearestStation(to: location)
        }
        guard !hasManualSelection else { return }
        switch authorization {
        case .notDetermined:
            return
        case .authorized:
            guard let location else { return }
            select(TripPlanner.defaultTrip(location: location, lastTrip: store.lastTrip, favorites: favorites), manual: false)
        case .denied:
            select(TripPlanner.defaultTrip(location: nil, lastTrip: store.lastTrip, favorites: favorites), manual: false)
        }
    }

    // MARK: Favourite stations

    public func isFavorite(_ station: StationCode) -> Bool {
        favorites.contains { $0.station == station }
    }

    public func favorite(for station: StationCode) -> FavoriteStation? {
        favorites.first { $0.station == station }
    }

    public var isCurrentDestinationFavorite: Bool {
        isFavorite(trip.destination)
    }

    /// Reachability of `favorite` from the current origin on a single PATH line.
    public func reachability(of favorite: FavoriteStation) -> FavoriteReachability {
        favorite.reachability(from: trip.origin)
    }

    /// Whether `favorite` has direct service from the current origin (and isn't the origin itself).
    public func isReachable(_ favorite: FavoriteStation) -> Bool {
        reachability(of: favorite) == .reachable
    }

    /// Adds `station` to `favorites` with an optional nickname, or updates its nickname if already saved.
    public func addFavorite(_ station: StationCode, nickname: String? = nil) {
        let entry = FavoriteStation(station: station, nickname: nickname)
        if let index = favorites.firstIndex(where: { $0.station == station }) {
            if nickname != nil {
                renameFavorite(favorites[index], nickname: nickname ?? "")
            }
            return
        }
        favorites.append(entry)
        store.favoriteStations = favorites
    }

    /// Updates the nickname for a specific saved entry (blank clears the nickname). If renaming
    /// collides with another entry that already has the same station and nickname, merges them.
    public func renameFavorite(_ favorite: FavoriteStation, nickname: String) {
        guard let index = favorites.firstIndex(where: { $0.id == favorite.id }) else { return }
        let updated = FavoriteStation(station: favorite.station, nickname: nickname)
        if let duplicateIndex = favorites.firstIndex(where: { $0.id == updated.id }), duplicateIndex != index {
            favorites.remove(at: index)
        } else {
            favorites[index] = updated
        }
        store.favoriteStations = favorites
    }

    /// Updates the nickname for the first saved entry matching `station` (blank clears the nickname).
    public func renameFavorite(_ station: StationCode, nickname: String) {
        guard let target = favorites.first(where: { $0.station == station }) else { return }
        renameFavorite(target, nickname: nickname)
    }

    /// Removes a specific saved favourite entry (preserving other distinct names for the same station).
    public func removeFavorite(_ favorite: FavoriteStation) {
        favorites.removeAll { $0.id == favorite.id }
        store.favoriteStations = favorites
    }

    public func removeFavorite(_ station: StationCode) {
        favorites.removeAll { $0.station == station }
        store.favoriteStations = favorites
    }

    /// Reorders saved favourites (used by Edit Favorites); order determines quick-pick priority.
    public func moveFavorites(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.sorted().map { favorites[$0] }
        let removedBeforeDestination = source.filter { $0 < destination }.count
        for index in source.sorted(by: >) {
            favorites.remove(at: index)
        }
        let target = max(0, min(destination - removedBeforeDestination, favorites.count))
        favorites.insert(contentsOf: moving, at: target)
        store.favoriteStations = favorites
    }
}
