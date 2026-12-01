import Foundation
import Testing
@testable import PATHKit

@Suite("ScheduledFollowing")
struct ScheduledFollowingTests {
    /// 10:00:00 New York time on a fixed day, so a sample timetable stays on one service day.
    let now = TrainScheduleTests.instant("2026-12-02T15:00:00Z")
    let trip = Trip.groveToWTC

    func at(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }

    // MARK: Pure matching rule

    @Test func onTimeRealtimeTrainIsNotDuplicated() {
        let scheduled = [at(4), at(14), at(24)]
        #expect(ScheduledFollowing.following(after: at(4), scheduled: scheduled, now: now) == at(14))
    }

    @Test func lateRealtimeTrainMatchesItsEarlierTimetableSlot() {
        // Realtime 2 min behind the 4-min slot: that slot is the same train.
        #expect(ScheduledFollowing.following(after: at(6), scheduled: [at(4), at(14)], now: now) == at(14))
    }

    @Test func earlyRealtimeTrainMatchesItsLaterTimetableSlot() {
        // Realtime 2.5 min ahead of the 7-min slot: the same train, so skip the slot.
        let early = at(4.5)
        #expect(ScheduledFollowing.following(after: early, scheduled: [at(7), at(17)], now: now) == at(17))
    }

    @Test func lateRealtimeTrainPastTheNextSlotStillShowsTheLaterOne() {
        // Short headway (5 min): realtime at +3 is 2 min after slot +1 and 2 min before slot +5.
        // Nearest wins (tie → earlier = +1), so the following train is the +5 slot.
        #expect(ScheduledFollowing.following(after: at(3), scheduled: [at(1), at(5), at(10)], now: now) == at(5))
    }

    @Test func unmatchedRealtimeTrainShowsNextTimetableDepartureAfterIt() {
        // 8 min from any slot → an extra/rescheduled train; the slot after it follows.
        #expect(ScheduledFollowing.following(after: at(8), scheduled: [at(0.5), at(16)], now: now) == at(16))
        // A slot before the realtime train that is outside the window is never "following".
        #expect(ScheduledFollowing.following(after: at(8), scheduled: [at(1)], now: now) == nil)
    }

    @Test func matchWindowEdgeIsInclusive() {
        let window = ScheduledFollowing.matchWindow / 60
        #expect(ScheduledFollowing.following(after: at(10), scheduled: [at(10 - window), at(20)], now: now) == at(20))
        // Just outside the window: the earlier slot is a different train, but it's before the
        // realtime train, so still not following; the later slot is.
        #expect(ScheduledFollowing.following(after: at(10), scheduled: [at(10 - window - 0.1), at(20)], now: now) == at(20))
    }

    @Test func nothingBeyondTheHorizonOrWithoutADeparture() {
        #expect(ScheduledFollowing.following(after: at(4), scheduled: [at(4), at(4 + 61)], now: now) == nil)
        #expect(ScheduledFollowing.following(after: at(4), scheduled: [at(4)], now: now) == nil)
        #expect(ScheduledFollowing.following(after: at(4), scheduled: [], now: now) == nil)
    }

    @Test func neverReturnsADepartureInThePast() {
        let later = at(30)
        #expect(ScheduledFollowing.following(after: at(-0.5), scheduled: [at(-0.5), at(0.9)], now: later) == nil)
    }

    // MARK: Against a real TrainSchedule

    @Test func scheduleEnumeratesDepartures() {
        let schedule = TrainSchedule.sample(now: now, trip: trip, offsets: [600, 60, 1200])
        #expect(schedule.departures(for: trip, after: now, limit: 2) == [at(1), at(10)])
        #expect(schedule.departures(for: trip, after: at(1), limit: 5) == [at(10), at(20)])
        #expect(schedule.departures(for: .groveTo33rd, after: now, limit: 2).isEmpty)
    }

    @Test func followingDepartureUsesTheTimetable() {
        let schedule = TrainSchedule.sample(now: now, trip: trip, offsets: [240, 840, 1440])
        #expect(schedule.followingDeparture(for: trip, after: at(4), now: now) == at(14))
        #expect(schedule.followingDeparture(for: trip, after: at(5.5), now: now) == at(14))
        #expect(schedule.followingDeparture(for: trip, after: at(8), now: now) == at(14))
        #expect(schedule.followingDeparture(for: .groveTo33rd, after: at(4), now: now) == nil)
    }

    @Test func scheduledArrivalCarriesLineAndMarker() {
        let wtc = TrainArrival.scheduled(trip: .groveToWTC, departure: at(9), now: now)
        #expect(wtc.isScheduled)
        #expect(wtc.line == .newarkWTC)
        #expect(wtc.lineColors == ["D93A30"])
        #expect(wtc.displayHeadsign == "World Trade Center")
        #expect(wtc.arrival == at(9))
        // Two lines serve Grove St → 33rd St, so the timetable can't name one.
        let ambiguous = TrainArrival.scheduled(trip: .groveTo33rd, departure: at(9), now: now)
        #expect(ambiguous.line == nil && ambiguous.lineColors.isEmpty)
    }

    @Test func realtimeArrivalsDecodeWithoutTheScheduledFlag() throws {
        let train = TrainArrival.scheduled(trip: .groveToWTC, departure: at(9), now: now)
        let data = try JSONEncoder().encode(train)
        #expect(try JSONDecoder().decode(TrainArrival.self, from: data).isScheduled)
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["isScheduled"] = nil
        let legacy = try JSONDecoder().decode(TrainArrival.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(!legacy.isScheduled)
    }

    // MARK: BoardModel

    private func makeStore() -> TripStore {
        let suite = "PATHKitTests.ScheduledFollowing.\(UUID().uuidString)"
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        return TripStore(suiteName: suite)
    }

    @MainActor
    @Test func boardFillsFollowingSlotOnlyForExactlyOneRealtimeTrain() {
        let schedule = TrainSchedule.sample(now: now, trip: trip, offsets: [95, 700, 1300])
        let single = PATHSnapshot.sampleTrains(now: now, runsPerLine: 1)
        let model = BoardModel(store: makeStore(), initialSnapshot: single, initialSchedule: schedule)
        model.select(trip, manual: false)
        let following = model.scheduledFollowing(toward: .worldTradeCenter, now: now)
        #expect(following?.isScheduled == true)
        // Realtime next is ~91 s out, matching the 95 s slot; the following slot is +700 s.
        #expect(following?.arrival == now.addingTimeInterval(700))

        let two = BoardModel(
            store: makeStore(), initialSnapshot: .sampleTrains(now: now, runsPerLine: 2), initialSchedule: schedule
        )
        two.select(trip, manual: false)
        #expect(two.scheduledFollowing(toward: .worldTradeCenter, now: now) == nil)

        let none = BoardModel(store: makeStore(), initialSnapshot: single)
        none.select(trip, manual: false)
        #expect(none.scheduledFollowing(toward: .worldTradeCenter, now: now) == nil)
    }
}
