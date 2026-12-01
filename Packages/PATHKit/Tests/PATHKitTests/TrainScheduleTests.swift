import Foundation
import Testing
@testable import PATHKit

struct TrainScheduleTests {
    @Test func calendarExceptionsAndDownstreamStops() throws {
        let schedule = try TrainSchedule(files: Self.files)
        let holiday = Self.instant("2026-11-27T18:55:00Z")
        #expect(schedule.nextDeparture(for: .groveToWTC, after: holiday) == Self.instant("2026-11-27T19:07:30Z"))
        #expect(schedule.nextDeparture(for: .groveTo33rd, after: holiday) == nil)
        #expect(schedule.nextDeparture(for: .route(from: .worldTradeCenter, to: .groveStreet), after: holiday) == nil)
        #expect(schedule.nextDeparture(for: .groveToWTC, after: Self.instant("2026-11-30T19:00:00Z")) == nil)
    }

    @Test func rollsPastExactDepartureAndChecksOverlappingServiceDays() throws {
        let schedule = try TrainSchedule(files: Self.files)
        #expect(schedule.nextDeparture(for: .groveToWTC, after: Self.instant("2026-11-27T19:07:30Z"))
            == Self.instant("2026-11-28T06:20:00Z"))
        #expect(schedule.nextDeparture(for: .groveToWTC, after: Self.instant("2026-11-28T06:20:00Z"))
            == Self.instant("2026-11-28T08:00:00Z"))
    }

    @Test func usesGTFSServiceDayClockAcrossDST() throws {
        let schedule = try TrainSchedule(files: Self.files)
        #expect(schedule.nextDeparture(for: .groveToWTC, after: Self.instant("2026-11-01T04:00:00Z"))
            == Self.instant("2026-11-01T06:20:00Z"))
    }

    @Test func keepsTripHeadsignsForIntermediateDestinations() throws {
        let schedule = try TrainSchedule(files: Self.headsignFiles)
        let after = Self.instant("2026-12-02T14:00:00Z")
        let toTwentyThird = Trip.route(from: .groveStreet, to: .twentyThirdStreet)
        let departures = schedule.departures(for: toTwentyThird, after: after, limit: 4)
        #expect(departures == [
            // 09:10 — a 33rd St train stopping at 23rd St keeps its own headsign.
            ScheduledDeparture(date: Self.instant("2026-12-02T14:10:00Z"), headsign: "33rd Street"),
            // 09:20 — two trips at the same second: the smallest headsign wins, whatever the order.
            ScheduledDeparture(date: Self.instant("2026-12-02T14:20:00Z"), headsign: "33rd Street"),
            // 09:30 — an empty and a named trip together: the named one wins.
            ScheduledDeparture(date: Self.instant("2026-12-02T14:30:00Z"), headsign: "Journal Square via Hoboken"),
            // 09:40 — trip_headsign is blank: no headsign, so cards fall back to the destination.
            ScheduledDeparture(date: Self.instant("2026-12-02T14:40:00Z"), headsign: nil),
        ])
        // 09:50 — same instant on two services running that day: still the smallest headsign.
        #expect(schedule.departures(for: toTwentyThird, after: Self.instant("2026-12-02T14:45:00Z"), limit: 1)
            == [ScheduledDeparture(date: Self.instant("2026-12-02T14:50:00Z"), headsign: "33rd Street")])
        // The terminal pair has the same headsign as the intermediate one.
        #expect(schedule.departures(for: .groveTo33rd, after: after, limit: 1).first?.headsign == "33rd Street")
        let train = TrainArrival.scheduled(trip: toTwentyThird, departure: departures[0])
        #expect(train.displayHeadsign == "33rd Street")
        #expect(TrainArrival.scheduled(trip: toTwentyThird, departure: departures[3]).displayHeadsign == "23rd Street")
    }

    @Test func missingHeadsignColumnMeansNoHeadsign() throws {
        let schedule = try TrainSchedule(files: Self.files)
        let departures = schedule.departures(for: .groveToWTC, after: Self.instant("2026-11-27T18:55:00Z"), limit: 2)
        #expect(departures.count == 2 && departures.allSatisfy { $0.headsign == nil })
    }

    @Test(arguments: [
        "UEsDBBQAAAAIAAAAIQDFZ/wYGQAAABcAAAAJAAAAc3RvcHMudHh0y0jNycnXUShOzkhNKc1JTVEoKUrMzFMEAFBLAQIUAxQAAAAIAAAAIQDFZ/wYGQAAABcAAAAJAAAAAAAAAAAAAACAAQAAAABzdG9wcy50eHRQSwUGAAAAAAEAAQA3AAAAQAAAAAAA",
        "UEsDBBQAAAAAAAAAIQDFZ/wYFwAAABcAAAAJAAAAc3RvcHMudHh0aGVsbG8sIHNjaGVkdWxlZCB0cmFpbiFQSwECFAMUAAAAAAAAACEAxWf8GBcAAAAXAAAACQAAAAAAAAAAAAAAgAEAAAAAc3RvcHMudHh0UEsFBgAAAAABAAEANwAAAD4AAAAAAA==",
    ])
    func extractsZIPAndRejectsTruncation(encoded: String) throws {
        let archive = try #require(Data(base64Encoded: encoded))
        #expect(try ScheduleZIP.extract(archive, names: ["stops.txt"]) == ["stops.txt": Data("hello, scheduled train!".utf8)])
        #expect(throws: ScheduleError.self) {
            _ = try ScheduleZIP.extract(archive.dropLast(), names: ["stops.txt"])
        }
    }

    static func instant(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    static let files = [
        "stops.txt": """
        stop_id,stop_name,parent_station
        place_GRV,Grove Street,
        grv,"Grove, eastbound",place_GRV
        wtc,"World Trade Center",
        33rd,33rd Street,
        """,
        "calendar.txt": """
        service_id,monday,tuesday,wednesday,thursday,friday,saturday,sunday,start_date,end_date
        usual,0,0,0,0,1,0,0,20261127,20261127
        """,
        "calendar_dates.txt": """
        service_id,date,exception_type
        usual,20261127,2
        special,20261127,1
        special,20261128,1
        special,20261101,1
        """,
        "trips.txt": """
        trip_id,service_id
        normal,usual
        holiday,special
        overnight,special
        early,special
        skip,special
        """,
        "stop_times.txt": """
        trip_id,stop_id,stop_sequence,departure_time,pickup_type,drop_off_type
        normal,grv,1,14:01:00,,
        normal,wtc,2,14:11:00,,
        holiday,wtc,30,14:17:30,,
        holiday,grv,10,14:07:30,,
        overnight,grv,1,27:00:00,,
        overnight,wtc,2,27:10:00,,
        early,grv,1,1:20:00,,
        early,wtc,2,1:30:00,,
        skip,grv,1,14:00:00,1,
        skip,wtc,2,14:10:00,,
        skip,33rd,3,14:19:00,,1
        """,
    ].mapValues { Data($0.utf8) }

    /// Wednesday 2026-12-02 (EST): Grove St → 23rd St → 33rd St trips with assorted headsigns.
    static let headsignFiles = [
        "stops.txt": """
        stop_id,stop_name
        place_GRV,Grove Street
        place_23S,23rd Street
        place_33S,33rd Street
        """,
        "calendar.txt": """
        service_id,monday,tuesday,wednesday,thursday,friday,saturday,sunday,start_date,end_date
        weekday,1,1,1,1,1,0,0,20261201,20261231
        extra,0,0,1,0,0,0,0,20261201,20261231
        """,
        "trips.txt": """
        trip_id,route_id,service_id,trip_headsign
        a,r,weekday,33rd Street
        b1,r,weekday,Journal Square via Hoboken
        b2,r,weekday,33rd Street
        c1,r,weekday,
        c2,r,weekday,Journal Square via Hoboken
        d,r,weekday,"  "
        e1,r,weekday,Journal Square via Hoboken
        e2,r,extra,33rd Street
        """,
        "stop_times.txt": """
        trip_id,stop_id,stop_sequence,departure_time
        a,place_GRV,1,09:10:00
        a,place_23S,2,09:25:00
        a,place_33S,3,09:28:00
        b1,place_GRV,1,09:20:00
        b1,place_23S,2,09:35:00
        b2,place_GRV,1,09:20:00
        b2,place_23S,2,09:35:00
        c1,place_GRV,1,09:30:00
        c1,place_23S,2,09:45:00
        c2,place_GRV,1,09:30:00
        c2,place_23S,2,09:45:00
        d,place_GRV,1,09:40:00
        d,place_23S,2,09:55:00
        e1,place_GRV,1,09:50:00
        e1,place_23S,2,10:05:00
        e2,place_GRV,1,09:50:00
        e2,place_23S,2,10:05:00
        """,
    ].mapValues { Data($0.utf8) }
}
