import Foundation
import Testing
@testable import PATHKit

@Suite("WidgetTimeline")
struct WidgetTimelineTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let grace = DepartureBoard.departedGrace
    let trip = Trip.groveTo33rd

    /// Grove St ToNY trains on Journal Square–33rd St arriving `offsets` seconds after `now`.
    func snapshot(_ offsets: [TimeInterval], fetchedAgo: TimeInterval = 0) -> PATHSnapshot {
        let trains = offsets.map { offset in
            TrainArrival(
                station: .groveStreet, direction: .toNY, target: .thirtyThirdStreet, headsign: "33rd Street",
                line: .journalSquare33rd, lineColors: ["FF9900"], arrival: now.addingTimeInterval(offset),
                arrivalTimeMessage: "", lastUpdated: now.addingTimeInterval(-fetchedAgo)
            )
        }
        return PATHSnapshot(fetchedAt: now.addingTimeInterval(-fetchedAgo), boards: [.groveStreet: [.toNY: trains]])
    }

    func entry(at offset: TimeInterval, in entries: [WidgetEntryState]) -> WidgetEntryState? {
        entries.first { $0.date == now.addingTimeInterval(offset) }
    }

    @Test func rollsToNextTrainAfterDeparture() throws {
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([120, 420]), fetchFailed: false, now: now)
        let first = try #require(entry(at: 0, in: result.entries))
        #expect(first.trains.map(\.arrival) == [now.addingTimeInterval(120), now.addingTimeInterval(420)])
        // At arrival the train is still listed (within the departed grace).
        #expect(entry(at: 120, in: result.entries)?.trains.count == 2)
        let afterFirst = try #require(entry(at: 120 + grace, in: result.entries))
        #expect(afterFirst.trains.map(\.arrival) == [now.addingTimeInterval(420)])
        #expect(entry(at: 420 + grace, in: result.entries)?.trains.isEmpty == true)
    }

    @Test func entryDatesAreExactSortedAndNotBeforeNow() {
        // One train already arrived 30 s ago (still within grace); its arrival date is < now.
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([-30, 120], fetchedAgo: 60), fetchFailed: false, now: now)
        let offsets = result.entries.map { $0.date.timeIntervalSince(now) }
        // Minute boundaries of the 120 s train (60, 0) join the original dates. The staleAt
        // entry is dropped: once every train has departed, it is visually identical to the
        // previous empty stale entry.
        #expect(offsets == [0, -30 + grace, 60, 120, 120 + grace])
        #expect(result.entries.allSatisfy { $0.date >= now })
        #expect(Set(result.entries.map(\.date)).count == result.entries.count)
    }

    @Test func departedTrainsBeforeNowAreExcluded() {
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([-300, 120]), fetchFailed: false, now: now)
        #expect(result.entries[0].trains.map(\.arrival) == [now.addingTimeInterval(120)])
    }

    @Test func capsAtMaxTrains() {
        let offsets: [TimeInterval] = [60, 180, 300, 420, 540]
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot(offsets), fetchFailed: false, now: now)
        #expect(result.entries[0].trains.count == 3)
        let two = WidgetTimeline.make(trip: trip, snapshot: snapshot(offsets), fetchFailed: false, now: now, maxTrains: 2)
        #expect(two.entries[0].trains.map(\.arrival) == [now.addingTimeInterval(60), now.addingTimeInterval(180)])
        // Entries still cover the trains beyond the cap.
        #expect(entry(at: 540 + grace, in: two.entries) != nil)
    }

    @Test func staleEntryAppears() throws {
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([60, 900], fetchedAgo: 120), fetchFailed: false, now: now)
        let staleAt = WidgetTimeline.staleAfter - 120
        #expect(result.entries.filter { $0.date.timeIntervalSince(now) < staleAt }.allSatisfy { $0.status == .live })
        let stale = try #require(entry(at: staleAt, in: result.entries))
        #expect(stale.status == .stale)
        #expect(result.entries.filter { $0.date.timeIntervalSince(now) >= staleAt }.allSatisfy { $0.status == .stale })
        #expect(stale.fetchedAt == now.addingTimeInterval(-120))
    }

    @Test func alreadyStaleSnapshotIsStaleFromNow() {
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([60], fetchedAgo: 3600), fetchFailed: false, now: now)
        #expect(result.entries.first?.date == now)
        #expect(result.entries.allSatisfy { $0.status == .stale })
    }

    @Test func offlineStatusWhenFetchFailed() {
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([60, 300]), fetchFailed: true, now: now)
        #expect(result.entries.filter { !$0.trains.isEmpty }.allSatisfy { $0.status == .offline })
        #expect(result.entries.filter { $0.trains.isEmpty }.allSatisfy { $0.status == .unavailable })
        #expect(result.entries[0].trains.count == 2)
        #expect(result.reloadAt == now.addingTimeInterval(WidgetTimeline.retryInterval))
    }

    @Test func offlineSnapshotAllDepartedIsUnavailable() {
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([-600]), fetchFailed: true, now: now)
        #expect(!result.entries.isEmpty)
        #expect(result.entries.allSatisfy { $0.status == .unavailable && $0.trains.isEmpty })
        #expect(result.entries.allSatisfy { $0.fetchedAt != nil })
    }

    @Test func offlineTurnsUnavailableOnceLastTrainDeparts() throws {
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([120]), fetchFailed: true, now: now)
        let first = try #require(entry(at: 0, in: result.entries))
        #expect(first.status == .offline)
        #expect(first.trains.count == 1)
        let tail = try #require(entry(at: 120 + grace, in: result.entries))
        #expect(tail.status == .unavailable)
        #expect(tail.trains.isEmpty)
    }

    @Test func liveTailEntryWithoutTrainsIsStale() throws {
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([120]), fetchFailed: false, now: now)
        let tail = try #require(entry(at: 120 + grace, in: result.entries))
        #expect(tail.trains.isEmpty)
        #expect(tail.status == .stale)
    }

    @Test func originallyEmptyLiveSnapshotStaysLive() {
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([]), fetchFailed: false, now: now)
        #expect(result.entries.allSatisfy { $0.status == .live || $0.date >= now.addingTimeInterval(WidgetTimeline.staleAfter) })
        let first = result.entries.first
        #expect(first?.trains.isEmpty == true)
        #expect(first?.status == .live)
    }

    @Test func unavailableWithoutSnapshot() {
        let result = WidgetTimeline.make(trip: trip, snapshot: nil, fetchFailed: true, now: now)
        #expect(result.entries == [
            WidgetEntryState(date: now, trip: trip, trains: [], fetchedAt: nil, status: .unavailable),
        ])
        #expect(result.reloadAt == now.addingTimeInterval(WidgetTimeline.retryInterval))
        #expect(WidgetTimeline.make(trip: trip, snapshot: nil, fetchFailed: false, now: now).entries[0].status == .unavailable)
    }

    @Test func filtersByTrip() {
        // A WTC-bound train at Grove St doesn't stop at 33rd St.
        let wtc = TrainArrival(
            station: .groveStreet, direction: .toNY, target: .worldTradeCenter, headsign: "World Trade Center",
            line: .newarkWTC, lineColors: ["D93A30"], arrival: now.addingTimeInterval(60),
            arrivalTimeMessage: "", lastUpdated: now
        )
        let snap = PATHSnapshot(fetchedAt: now, boards: [.groveStreet: [.toNY: [wtc]]])
        #expect(WidgetTimeline.make(trip: trip, snapshot: snap, fetchFailed: false, now: now).entries[0].trains.isEmpty)
        #expect(WidgetTimeline.make(trip: .groveToWTC, snapshot: snap, fetchFailed: false, now: now).entries[0].trains == [wtc])
    }


    // MARK: minute-boundary countdowns

    @Test func countdownRounding() {
        func check(_ remaining: TimeInterval, _ expected: MinutesCountdown) {
            #expect(WidgetTimeline.countdown(to: now.addingTimeInterval(remaining), at: now) == expected)
        }
        check(299, .minutes(4))
        check(300, .minutes(4))
        check(300.5, .minutes(5))
        check(61, .minutes(1))
        check(60, .due)
        check(1, .due)
        check(0, .now)
        check(-10, .now)
        #expect(MinutesCountdown.minutes(4).text == "in 4 min")
        #expect(MinutesCountdown.due.text == "due")
        #expect(MinutesCountdown.now.text == "now")
        #expect(MinutesCountdown.minutes(4).compactText == "4m")
        #expect(MinutesCountdown.due.compactText == "due")
        #expect(MinutesCountdown.now.compactText == "now")
    }

    @Test func minuteBoundaryEntriesTickTheCountdownDown() throws {
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([300.5]), fetchFailed: false, now: now)
        for offset in [0.5, 60.5, 120.5, 180.5, 240.5] {
            #expect(entry(at: offset, in: result.entries) != nil, "missing entry at \(offset)")
        }
        // The first train's countdown over consecutive entries before its departure.
        func rank(_ countdown: MinutesCountdown) -> Int {
            switch countdown {
            case .minutes(let minutes): minutes + 1
            case .due: 1
            case .now: 0
            }
        }
        var sequence: [Int] = []
        for entry in result.entries {
            guard let train = entry.trains.first, train.arrival == now.addingTimeInterval(300.5) else { continue }
            if train.arrival.addingTimeInterval(grace) <= entry.date { continue }
            let value = rank(entry.countdown(for: train))
            if sequence.last != value { sequence.append(value) }
        }
        #expect(sequence == [6, 5, 4, 3, 2, 1, 0])  // minutes(5)…minutes(1), due, now
    }

    @Test func nextSinceStaysStableWhileSameTrainIsNext() throws {
        let firstArrival = now.addingTimeInterval(300.5)
        let secondArrival = now.addingTimeInterval(900.5)
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([300.5, 900.5]), fetchFailed: false, now: now)
        let firstIsNext = result.entries.filter { $0.trains.first?.arrival == firstArrival }
        #expect(firstIsNext.count > 2)
        #expect(firstIsNext.allSatisfy { $0.nextSince == now })
        let rollover = try #require(result.entries.first { $0.trains.first?.arrival == secondArrival })
        #expect(rollover.nextSince == rollover.date)
    }

    @Test func distantTrainCountdownEntriesAreHorizonBounded() throws {
        let started = Date()
        let result = WidgetTimeline.make(
            trip: trip,
            snapshot: snapshot([10 * 24 * 60 * 60]),
            fetchFailed: false,
            now: now
        )
        #expect(Date().timeIntervalSince(started) < 1)
        #expect(result.entries.count <= Int(WidgetTimeline.countdownHorizon / 60) + 10)
        let train = try #require(result.entries[0].trains.first)
        var isMinutes = false
        if case .minutes = result.entries[0].countdown(for: train) {
            isMinutes = true
        }
        #expect(isMinutes)
    }

    @Test func noTwoConsecutiveEntriesAreVisuallyEqual() {
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([150, 400]), fetchFailed: false, now: now)
        for (previous, next) in zip(result.entries, result.entries.dropFirst()) {
            let same = previous.status == next.status
                && previous.trains == next.trains
                && zip(previous.trains, next.trains).allSatisfy { previous.countdown(for: $0) == next.countdown(for: $1) }
            #expect(!same, "entries at \(previous.date) and \(next.date) are visually identical")
        }
    }

    @Test func secondTrainBoundariesAppear() {
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([150, 400]), fetchFailed: false, now: now)
        for k in 1...6 {
            #expect(entry(at: 400 - TimeInterval(k) * 60, in: result.entries) != nil, "missing boundary 400-\(k)*60")
        }
    }

    @Test func countdownIsValidForEachEntrysWholeSpan() {
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([37, 95, 412, 777], fetchedAgo: 30), fetchFailed: false, now: now)
        for (index, entry) in result.entries.enumerated() {
            let spanEnd = index + 1 < result.entries.count
                ? result.entries[index + 1].date.addingTimeInterval(-0.001)
                : entry.date
            for train in entry.trains {
                let atStart = entry.countdown(for: train)
                #expect(atStart == WidgetTimeline.countdown(to: train.arrival, at: entry.date))
                #expect(atStart == WidgetTimeline.countdown(to: train.arrival, at: spanEnd),
                        "countdown of train at \(train.arrival) changes within the span starting \(entry.date)")
            }
        }
    }

    // MARK: reloadAt

    @Test func reloadIdleWithoutUpcomingTrains() {
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([]), fetchFailed: false, now: now)
        #expect(result.reloadAt == now.addingTimeInterval(WidgetTimeline.idleInterval))
        #expect(result.entries[0].trains.isEmpty)
        #expect(result.entries[0].status == .live)
    }

    @Test func reloadAtRefreshIntervalWhenTrainsOutlastIt() {
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([60, 1800]), fetchFailed: false, now: now)
        #expect(result.reloadAt == now.addingTimeInterval(WidgetTimeline.refreshInterval))
    }

    @Test func reloadWhenLastTrainDeparts() {
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([60, 480]), fetchFailed: false, now: now)
        #expect(result.reloadAt == now.addingTimeInterval(480 + grace))
    }

    @Test func reloadNoEarlierThanRetryInterval() {
        let result = WidgetTimeline.make(trip: trip, snapshot: snapshot([30]), fetchFailed: false, now: now)
        #expect(result.reloadAt == now.addingTimeInterval(WidgetTimeline.retryInterval))
    }
}

@Suite("ReloadThrottle")
struct ReloadThrottleTests {
    @Test func allowsFirstThenOncePerInterval() {
        let start = Date(timeIntervalSince1970: 1_000)
        var throttle = ReloadThrottle(minInterval: 60)
        // Offsets from `start`; measured from the last allowed reload, not the last call.
        let results = [0, 0, 59, 60, 100, 120].map { throttle.shouldReload(at: start.addingTimeInterval(TimeInterval($0))) }
        #expect(results == [true, false, false, true, false, true])
    }
}

@Suite("WidgetTripResolver")
struct WidgetTripResolverTests {
    @Test func toStation() {
        let work = WidgetTripResolver.resolve(
            .toStation(.twentyThirdStreet), location: nil, favorites: FavoriteStation.defaults
        ).trip
        #expect(work.origin == .groveStreet && work.destination == .twentyThirdStreet)
        #expect(work.title == "Grove St → Work")
        let plain = WidgetTripResolver.resolve(.toStation(.hoboken), location: nil, favorites: FavoriteStation.defaults).trip
        #expect(plain == Trip(origin: .groveStreet, destination: .hoboken))
        #expect(plain.title == "Grove St → Hoboken")
    }

    @Test func fromStation() {
        #expect(
            WidgetTripResolver.resolve(
                .fromStation(.twentyThirdStreet), location: nil, favorites: FavoriteStation.defaults
            ).trip == .goingHome
        )
        let renamed = WidgetTripResolver.resolve(
            .fromStation(.twentyThirdStreet), location: nil,
            favorites: [FavoriteStation(station: .groveStreet, nickname: "Apartment")]
        ).trip
        #expect(renamed.title == "23rd St → Apartment")
        let hoboken = WidgetTripResolver.resolve(
            .fromStation(.hoboken), location: nil, favorites: FavoriteStation.defaults
        ).trip
        #expect(hoboken.origin == .hoboken && hoboken.destination == .groveStreet)
    }

    @Test func invalidStationFallsBack() {
        for choice in [
            WidgetTripChoice.toStation(nil), .toStation(.groveStreet),
            .fromStation(nil), .fromStation(.groveStreet),
        ] {
            let trip = WidgetTripResolver.resolve(
                choice, location: nil, favorites: FavoriteStation.defaults
            ).trip
            #expect(trip.title == "Grove St → Work" && trip.destination == .twentyThirdStreet)
        }
    }

    @Test func smart() {
        let none = WidgetTripResolver.resolve(
            .smart, location: nil, favorites: FavoriteStation.defaults
        )
        #expect(none.trip.title == "Grove St → Work")
        #expect(none.trip.destination == .twentyThirdStreet)
        #expect(none.locationUnavailable)

        let near23rd = WidgetTripResolver.resolve(
            .smart,
            location: StationCatalog.station(.twentyThirdStreet).location,
            favorites: FavoriteStation.defaults
        )
        #expect(near23rd == .init(trip: .goingHome, nearestStation: .twentyThirdStreet))

        let nearGrove = WidgetTripResolver.resolve(
            .smart,
            location: StationCatalog.station(.groveStreet).location,
            favorites: FavoriteStation.defaults
        )
        #expect(nearGrove.trip.title == "Grove St → Work")
        #expect(nearGrove.locationUnavailable == false)
        #expect(nearGrove.nearestStation == .groveStreet)

        // No fix, but the app remembered a nearest station: its trip, not unavailable.
        let stored = WidgetTripResolver.resolve(
            .smart, location: nil, lastNearestStation: .hoboken, favorites: FavoriteStation.defaults
        )
        #expect(stored.trip.origin == .hoboken && stored.trip.destination == .groveStreet)
        #expect(!stored.locationUnavailable)
        // A fresh fix wins over the stored one.
        let fresh = WidgetTripResolver.resolve(
            .smart,
            location: StationCatalog.station(.twentyThirdStreet).location,
            lastNearestStation: .hoboken,
            favorites: FavoriteStation.defaults
        )
        #expect(fresh.trip == .goingHome)
    }

    @Test func smartFavoriteVariants() {
        #expect(TripPlanner.widgetSmartTrip(nearest: .groveStreet, favorites: []) == .groveTo33rd)
        #expect(TripPlanner.widgetSmartTrip(nearest: nil, favorites: [.home]) == .groveTo33rd)
        let ordered = [FavoriteStation.home, FavoriteStation(station: .hoboken, nickname: "Gym"), .work]
        #expect(TripPlanner.widgetSmartTrip(nearest: .groveStreet, favorites: ordered).title == "Grove St → Gym")
        let apartment = [FavoriteStation(station: .groveStreet, nickname: "Apartment"), .work]
        #expect(TripPlanner.widgetSmartTrip(nearest: .twentyThirdStreet, favorites: apartment).title == "23rd St → Apartment")
        #expect(TripPlanner.widgetSmartTrip(nearest: .hoboken, favorites: [.work]) == Trip(origin: .hoboken, destination: .groveStreet))
    }

    @Test func unreachableOrHomeOnlyFavoritesFallBack() {
        // Home-only and a favorite that is Grove St itself: nothing to go to → 33rd St.
        #expect(TripPlanner.widgetSmartTrip(nearest: .groveStreet, favorites: [.home]) == .groveTo33rd)
        let onlyHome = [FavoriteStation(station: .groveStreet, nickname: "Apartment")]
        #expect(TripPlanner.widgetSmartTrip(nearest: nil, favorites: onlyHome) == .groveTo33rd)
        // Home skipped, next reachable favorite wins.
        let skipped = TripPlanner.widgetSmartTrip(nearest: .groveStreet, favorites: [.home, FavoriteStation(station: .hoboken, nickname: nil)])
        #expect(skipped.destination == .hoboken)
    }

    @Test func fromStationWithoutHomeFavorite() {
        let trip = WidgetTripResolver.resolve(.fromStation(.hoboken), location: nil, favorites: [.work]).trip
        #expect(trip == Trip(origin: .hoboken, destination: .groveStreet))
        #expect(WidgetTripResolver.resolve(.fromStation(.twentyThirdStreet), location: nil, favorites: []).trip == .goingHome)
    }

    @Test func toStationFavoriteWithoutNickname() {
        let favorites = [FavoriteStation(station: .hoboken, nickname: nil)]
        let trip = WidgetTripResolver.resolve(.toStation(.hoboken), location: nil, favorites: favorites).trip
        #expect(trip.name == nil && trip.title == "Grove St → Hoboken")
    }

    @Test func stationOptions() {
        let favorites = [FavoriteStation(station: .hoboken, nickname: "Gym"), .home, .work,
                         FavoriteStation(station: .hoboken, nickname: "Dup")]
        for direction in [WidgetStationDirection.to, .from, nil] {
            let options = TripPlanner.widgetStationOptions(direction: direction, favorites: favorites)
            #expect(Array(options.prefix(2)) == [.hoboken, .twentyThirdStreet])
            #expect(!options.contains(.groveStreet))
            #expect(Set(options).count == options.count)
        }
        let to = TripPlanner.widgetStationOptions(direction: .to, favorites: [])
        #expect(to.allSatisfy { !StationCatalog.lines(serving: .groveStreet, to: $0).isEmpty })
        let from = TripPlanner.widgetStationOptions(direction: .from, favorites: [])
        #expect(from.allSatisfy { !StationCatalog.lines(serving: $0, to: .groveStreet).isEmpty })
    }

    @Test func headsignStaysFeedTruth() {
        let trip = TripPlanner.widgetSmartTrip(nearest: .groveStreet, favorites: FavoriteStation.defaults)
        #expect(trip.title == "Grove St → Work")
        #expect(trip.destination == .twentyThirdStreet)
    }
}

@Suite("Widget default trip")
struct WidgetDefaultTripTests {
    @Test func groveSmartDefaultHasSampleTrains() {
        let trip = TripPlanner.widgetSmartTrip(nearest: .groveStreet, favorites: FavoriteStation.defaults)
        let now = Date.now
        let entry = WidgetTimeline.make(trip: trip, snapshot: .sampleTrains(now: now), fetchFailed: false, now: now).entries[0]
        #expect(trip.title == "Grove St → Work")
        #expect(entry.trains.first != nil)
    }
}
