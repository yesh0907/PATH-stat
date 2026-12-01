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

    @Test func resolvesRouteStyleHeadsignsToEachDirectionsTerminal() throws {
        let schedule = try TrainSchedule(files: Self.headsignFiles)
        func first(_ from: StationCode, _ to: StationCode, after time: String) -> ScheduledDeparture? {
            schedule.departures(for: .route(from: from, to: to), after: Self.instant(time), limit: 1).first
        }
        // 09:00 EST = 14:00Z. Same raw "Newark - World Trade Center", opposite directions.
        #expect(first(.groveStreet, .worldTradeCenter, after: "2026-12-02T14:00:00Z")
            == ScheduledDeparture(date: Self.instant("2026-12-02T14:15:00Z"), headsign: "World Trade Center"))
        #expect(first(.groveStreet, .newark, after: "2026-12-02T14:00:00Z")
            == ScheduledDeparture(date: Self.instant("2026-12-02T14:08:00Z"), headsign: "Newark"))
        // "Journal Square - 33rd Street": an intermediate stop names the direction's terminal.
        #expect(first(.groveStreet, .twentyThirdStreet, after: "2026-12-02T14:00:00Z")?.headsign == "33rd Street")
        #expect(first(.twentyThirdStreet, .groveStreet, after: "2026-12-02T14:00:00Z")?.headsign == "Journal Square")
        // "… via Hoboken" keeps its qualifier after the terminal, both ways.
        #expect(first(.groveStreet, .twentyThirdStreet, after: "2026-12-02T14:30:00Z")
            == ScheduledDeparture(date: Self.instant("2026-12-02T14:35:00Z"), headsign: "33rd Street via Hoboken"))
        #expect(first(.twentyThirdStreet, .groveStreet, after: "2026-12-02T14:30:00Z")?.headsign == "Journal Square via Hoboken")
        #expect(first(.twentyThirdStreet, .hoboken, after: "2026-12-02T14:30:00Z")?.headsign == "Journal Square via Hoboken")
        // A short run ending at neither endpoint is named for where it ends.
        #expect(first(.groveStreet, .journalSquare, after: "2026-12-02T15:00:00Z")
            == ScheduledDeparture(date: Self.instant("2026-12-02T15:08:00Z"), headsign: "Journal Square"))
        // A blank trip_headsign falls back to the terminal stop.
        #expect(first(.groveStreet, .twentyThirdStreet, after: "2026-12-02T15:20:00Z")
            == ScheduledDeparture(date: Self.instant("2026-12-02T15:30:00Z"), headsign: "23rd Street"))
        // Trips at the same second (one service, then two services that day): smallest wins.
        #expect(first(.groveStreet, .twentyThirdStreet, after: "2026-12-02T15:50:00Z")
            == ScheduledDeparture(date: Self.instant("2026-12-02T16:00:00Z"), headsign: "33rd Street"))
        #expect(first(.groveStreet, .twentyThirdStreet, after: "2026-12-02T16:20:00Z")
            == ScheduledDeparture(date: Self.instant("2026-12-02T16:30:00Z"), headsign: "33rd Street"))

        // Cards show the terminal; the via qualifier stays in the full headsign.
        let via = try #require(first(.groveStreet, .twentyThirdStreet, after: "2026-12-02T14:30:00Z"))
        let train = TrainArrival.scheduled(trip: .route(from: .groveStreet, to: .twentyThirdStreet), departure: via)
        #expect(train.displayHeadsign == "33rd Street" && train.headsign == "33rd Street via Hoboken")
    }

    @Test(arguments: [
        // raw, origin, terminal, expected
        ("Newark - World Trade Center", StationCode?.some(.newark), StationCode?.some(.worldTradeCenter), "World Trade Center"),
        ("Newark - World Trade Center", .worldTradeCenter, .newark, "Newark"),
        ("  Hoboken – 33rd Street ", .thirtyThirdStreet, .hoboken, "Hoboken"),             // en dash, padding
        ("Journal Square - 33rd Street via Hoboken", .journalSquare, .thirtyThirdStreet, "33rd Street via Hoboken"),
        ("Journal Square - 33rd Street via Hoboken", .thirtyThirdStreet, .journalSquare, "Journal Square via Hoboken"),
        ("Journal Square - 33rd Street VIA Hoboken", nil, .journalSquare, "Journal Square VIA Hoboken"),
        ("Hoboken - 33rd Street via Hoboken", .thirtyThirdStreet, .hoboken, "Hoboken"),     // via its own terminal
        ("Newark - World Trade Center", .newark, nil, "World Trade Center"),                 // no terminal: opposite origin
        ("Newark - World Trade Center", .worldTradeCenter, nil, "Newark"),
        ("Newark - World Trade Center", .groveStreet, .journalSquare, "Journal Square"),     // short run
        ("33rd Street", .groveStreet, .twentyThirdStreet, "33rd Street"),                    // already a destination
        ("Journal Square via Hoboken", .thirtyThirdStreet, .journalSquare, "Journal Square via Hoboken"),
        ("Exchange Place", .groveStreet, nil, "Exchange Place"),
        ("Uptown - Downtown", .groveStreet, .worldTradeCenter, "World Trade Center"),        // unknown endpoints
        ("Uptown - Downtown", nil, nil, "Uptown - Downtown"),
        ("Newark - World Trade Center", nil, nil, "Newark - World Trade Center"),            // nothing to resolve with
        ("A - B - C", .groveStreet, .worldTradeCenter, "World Trade Center"),                // not a pair: terminal
        ("A - B - C", .groveStreet, nil, "A - B - C"),
        ("   ", .groveStreet, .twentyThirdStreet, "23rd Street"),                            // blank: terminal
    ])
    func directionalHeadsignRule(raw: String, origin: StationCode?, terminal: StationCode?, expected: String) {
        #expect(TrainSchedule.directionalHeadsign(raw, origin: origin, terminal: terminal) == expected)
    }

    @Test func directionalHeadsignWithoutAnythingIsNil() {
        #expect(TrainSchedule.directionalHeadsign(nil, origin: .groveStreet, terminal: nil) == nil)
        #expect(TrainSchedule.directionalHeadsign("", origin: nil, terminal: nil) == nil)
    }

    @Test func missingHeadsignColumnFallsBackToTheTerminalStop() throws {
        let schedule = try TrainSchedule(files: Self.files)
        let departures = schedule.departures(for: .groveToWTC, after: Self.instant("2026-11-27T18:55:00Z"), limit: 2)
        #expect(departures.count == 2 && departures.allSatisfy { $0.headsign == "World Trade Center" })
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

    /// Wednesday 2026-12-02 (EST), shaped like the Port Authority feed: numeric stop IDs with
    /// quoted names and padded coordinates, route-style quoted `trip_headsign`s whose
    /// `direction_id` 0 runs first → second endpoint and 1 runs second → first.
    static let headsignFiles = [
        "stops.txt": """
        stop_id,stop_code,stop_name,stop_desc,stop_lat,stop_lon,zone_id,stop_url,location_type,parent_station
        781720,,"Newark",,  40.734540, -74.163750,,,,
        781726,,"Journal Square",,  40.733010, -74.062890,,,,
        781728,,"Grove Street",,  40.719660, -74.042450,,,,
        781730,,"Hoboken",,  40.735730, -74.029310,,,,
        781741,,"World Trade Center",,  40.712710, -74.011930,,,,
        781738,,"23rd Street",,  40.742910, -73.992660,,,,
        781740,,"33rd Street",,  40.748850, -73.988200,,,,
        """,
        "calendar.txt": """
        service_id,monday,tuesday,wednesday,thursday,friday,saturday,sunday,start_date,end_date
        26D-AllLines-Weekday-09,1,1,1,1,1,0,0,20261201,20261231
        26D-Extra-Wednesday,0,0,1,0,0,0,0,20261201,20261231
        """,
        "trips.txt": """
        route_id,service_id,trip_id,trip_headsign,direction_id,block_id,shape_id
        RED,26D-AllLines-Weekday-09,red0,"Newark - World Trade Center",0,1,
        RED,26D-AllLines-Weekday-09,red1,"Newark - World Trade Center",1,1,
        RED,26D-AllLines-Weekday-09,redShort,"Newark - World Trade Center",1,1,
        YEL,26D-AllLines-Weekday-09,yel0,"Journal Square - 33rd Street",0,2,
        YEL,26D-AllLines-Weekday-09,yel1,"Journal Square - 33rd Street",1,2,
        ATW,26D-AllLines-Weekday-09,atw0,"Journal Square - 33rd Street via Hoboken",0,3,
        ATW,26D-AllLines-Weekday-09,atw1,"Journal Square - 33rd Street via Hoboken",1,3,
        YEL,26D-AllLines-Weekday-09,blank,"",0,4,
        YEL,26D-AllLines-Weekday-09,tieYel,"Journal Square - 33rd Street",0,5,
        ATW,26D-AllLines-Weekday-09,tieAtw,"Journal Square - 33rd Street via Hoboken",0,6,
        ATW,26D-Extra-Wednesday,crossAtw,"Journal Square - 33rd Street via Hoboken",0,7,
        YEL,26D-AllLines-Weekday-09,crossYel,"Journal Square - 33rd Street",0,8,
        """,
        "stop_times.txt": """
        trip_id,arrival_time,departure_time,stop_id,stop_sequence,pickup_type,drop_off_type
        red0,09:00:00,09:00:00,781720,1,0,0
        red0,09:14:42,09:15:00,781728,2,0,0
        red0,09:25:00,09:25:00,781741,3,0,0
        red1,09:00:00,09:00:00,781741,1,0,0
        red1,09:07:42,09:08:00,781728,2,0,0
        red1,09:25:00,09:25:00,781720,3,0,0
        redShort,10:00:00,10:00:00,781741,1,0,0
        redShort,10:08:00,10:08:00,781728,2,0,0
        redShort,10:15:00,10:15:00,781726,3,0,0
        yel0,09:00:00,09:00:00,781726,1,0,0
        yel0,09:05:00,09:05:00,781728,2,0,0
        yel0,09:20:00,09:20:00,781738,3,0,0
        yel0,09:23:00,09:23:00,781740,4,0,0
        yel1,09:00:00,09:00:00,781740,1,0,0
        yel1,09:03:00,09:03:00,781738,2,0,0
        yel1,09:20:00,09:20:00,781728,3,0,0
        yel1,09:25:00,09:25:00,781726,4,0,0
        atw0,09:30:00,09:30:00,781726,1,0,0
        atw0,09:35:00,09:35:00,781728,2,0,0
        atw0,09:42:00,09:42:00,781730,3,0,0
        atw0,09:55:00,09:55:00,781738,4,0,0
        atw0,09:58:00,09:58:00,781740,5,0,0
        atw1,09:30:00,09:30:00,781740,1,0,0
        atw1,09:33:00,09:33:00,781738,2,0,0
        atw1,09:45:00,09:45:00,781730,3,0,0
        atw1,09:55:00,09:55:00,781728,4,0,0
        atw1,10:00:00,10:00:00,781726,5,0,0
        blank,10:30:00,10:30:00,781728,1,0,0
        blank,10:45:00,10:45:00,781738,2,0,0
        tieAtw,11:00:00,11:00:00,781728,1,0,0
        tieAtw,11:25:00,11:25:00,781738,2,0,0
        tieAtw,11:28:00,11:28:00,781740,3,0,0
        tieYel,11:00:00,11:00:00,781728,1,0,0
        tieYel,11:15:00,11:15:00,781738,2,0,0
        tieYel,11:18:00,11:18:00,781740,3,0,0
        crossAtw,11:30:00,11:30:00,781728,1,0,0
        crossAtw,11:55:00,11:55:00,781738,2,0,0
        crossAtw,11:58:00,11:58:00,781740,3,0,0
        crossYel,11:30:00,11:30:00,781728,1,0,0
        crossYel,11:45:00,11:45:00,781738,2,0,0
        crossYel,11:48:00,11:48:00,781740,3,0,0
        """,
    ].mapValues { Data($0.utf8) }
}
