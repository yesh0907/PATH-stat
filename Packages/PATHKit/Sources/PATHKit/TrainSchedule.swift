import Foundation

enum ScheduleError: Error {
    case invalidArchive
    case invalidTable(String)
    case emptySchedule
}

/// One timetable departure: when it leaves the origin and where the GTFS trip is headed.
public struct ScheduledDeparture: Hashable, Sendable {
    public let date: Date
    /// Where this train runs to, in this direction, shaped like a realtime headsign: e.g.
    /// "33rd Street" for a Grove St → 23rd St departure, "Journal Square via Hoboken" for a
    /// westbound via-Hoboken train. Derived from the trip's `trip_headsign` and its stop
    /// sequence (`TrainSchedule.directionalHeadsign`), not the raw route-style value; nil when
    /// neither says anything.
    public let headsign: String?

    public init(date: Date, headsign: String? = nil) {
        self.date = date
        self.headsign = headsign.flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// A published timetable. It does not predict actual service.
public struct TrainSchedule: Sendable {
    private struct Route: Hashable, Sendable {
        let from: StationCode
        let to: StationCode
    }

    private struct Service: Sendable {
        var weekdays: Set<Int> = []
        var start = 0
        var end = 0
        var exceptions: [Int: Bool] = [:]

        var firstDay: Int { min(start == 0 ? Int.max : start, exceptions.keys.min() ?? Int.max) }
        var lastDay: Int { max(end, exceptions.keys.max() ?? 0) }

        func runs(on day: Int, weekday: Int) -> Bool {
            exceptions[day] ?? (day >= start && day <= end && weekdays.contains(weekday))
        }
    }

    /// A departure time (GTFS service-day seconds) and its trip's headsign. Several trips leaving
    /// the same route at the same second on one service collapse into one slot; see `preferred`.
    private struct Slot: Sendable {
        let seconds: Int
        let headsign: String?
    }

    private struct Stop {
        let station: StationCode
        let sequence: Int
        let departure: Int?
        let canExit: Bool
    }

    private static let tables: Set<String> = ["stops.txt", "trips.txt", "stop_times.txt", "calendar.txt", "calendar_dates.txt"]
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    private let departures: [Route: [String: [Slot]]]
    private let services: [String: Service]

    private init(departures: [Route: [String: [Slot]]], services: [String: Service]) {
        self.departures = departures
        self.services = services
    }

    public init(gtfsZIP: Data) throws {
        try self.init(files: ScheduleZIP.extract(gtfsZIP, names: Self.tables))
    }

    init(files: [String: Data]) throws {
        func read(_ name: String, _ columns: [String], optional: [String] = [], required: Bool = true) throws -> [[String]] {
            guard let data = files[name] else {
                if !required { return [] }
                throw ScheduleError.invalidTable(name)
            }
            guard let text = String(data: data, encoding: .utf8) else { throw ScheduleError.invalidTable(name) }
            let lines = text.split(whereSeparator: \.isNewline)
            guard let first = lines.first else { throw ScheduleError.invalidTable(name) }
            let header = Self.fields(first).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\u{feff}")) }
            guard columns.allSatisfy(header.contains) else { throw ScheduleError.invalidTable(name) }
            let positions = (columns + optional).map { header.firstIndex(of: $0) }
            return lines.dropFirst().compactMap { line in
                let row = Self.fields(line)
                guard row.count == header.count else { return nil }
                return positions.map { $0.map { row[$0] } ?? "" }
            }
        }

        let stationNames = Dictionary(uniqueKeysWithValues: StationCatalog.all.map { ($0.name.lowercased(), $0.code) })
        let stopRows = try read("stops.txt", ["stop_id", "stop_name"], optional: ["parent_station", "stop_code"])
        var stations: [String: StationCode] = [:]
        for row in stopRows {
            stations[row[0]] = Self.placeCode(row[0]) ?? StationCode(rawValue: row[3]) ?? stationNames[row[1].lowercased()]
        }
        for row in stopRows where !row[2].isEmpty {
            stations[row[0]] = stations[row[2]] ?? stations[row[0]]
        }

        var services: [String: Service] = [:]
        let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        for row in try read("calendar.txt", ["service_id", "start_date", "end_date"] + weekdays, required: false) {
            guard let start = Self.day(row[1]), let end = Self.day(row[2]), start <= end else { continue }
            let active = Set(weekdays.indices.filter { row[$0 + 3] == "1" }.map { $0 + 1 })
            services[row[0]] = Service(weekdays: active, start: start, end: end)
        }
        for row in try read("calendar_dates.txt", ["service_id", "date", "exception_type"], required: false) {
            guard let day = Self.day(row[1]), row[2] == "1" || row[2] == "2" else { continue }
            services[row[0], default: Service()].exceptions[day] = row[2] == "1"
        }

        var tripServices: [String: String] = [:]
        var tripHeadsigns: [String: String] = [:]
        for row in try read("trips.txt", ["trip_id", "service_id"], optional: ["trip_headsign"])
        where services[row[1]] != nil {
            tripServices[row[0]] = row[1]
            if !row[2].isEmpty { tripHeadsigns[row[0]] = row[2] }
        }
        var stopsByTrip: [String: [Stop]] = [:]
        for row in try read("stop_times.txt", ["trip_id", "stop_id", "stop_sequence", "departure_time"],
                            optional: ["pickup_type", "drop_off_type"]) {
            guard tripServices[row[0]] != nil, let station = stations[row[1]], let sequence = Int(row[2]) else { continue }
            stopsByTrip[row[0], default: []].append(Stop(
                station: station, sequence: sequence, departure: row[4] == "1" ? nil : Self.seconds(row[3]),
                canExit: row[5] != "1"
            ))
        }
        var index: [Route: [String: [Int: String?]]] = [:]
        for (trip, stops) in stopsByTrip {
            guard let service = tripServices[trip] else { continue }
            let reversed = stops.sorted(by: { $0.sequence > $1.sequence })
            let headsign = Self.directionalHeadsign(
                tripHeadsigns[trip], origin: reversed.last?.station, terminal: reversed.first?.station
            )
            var downstream: Set<StationCode> = []
            for stop in reversed {
                if let time = stop.departure {
                    for destination in downstream where destination != stop.station {
                        let route = Route(from: stop.station, to: destination)
                        let existing = index[route]?[service]?[time] ?? nil
                        index[route, default: [:]][service, default: [:]][time] = Self.preferred(headsign, existing)
                    }
                }
                if stop.canExit { downstream.insert(stop.station) }
            }
        }
        guard !index.isEmpty else { throw ScheduleError.emptySchedule }
        self.init(
            departures: index.mapValues { byService in
                byService.mapValues { times in
                    times.map { Slot(seconds: $0.key, headsign: $0.value) }.sorted { $0.seconds < $1.seconds }
                }
            },
            services: services
        )
    }

    /// A trip's direction-specific headsign from its raw `trip_headsign` and the stations of its
    /// first (`origin`) and last (`terminal`) stops:
    ///
    /// - A route-style value "A - B" (hyphen, en or em dash between spaces), optionally followed
    ///   by a "via X" qualifier, names both endpoints, so it is resolved to the endpoint this trip
    ///   ends at: the one matching `terminal`, else (no terminal) the one opposite `origin`. The
    ///   qualifier is kept after it ("Journal Square via Hoboken") unless it names that endpoint.
    ///   A trip ending at neither endpoint (a short run) is named for its `terminal`.
    /// - Any other non-empty value is already a destination and is kept, trimmed.
    /// - Empty or absent: the `terminal` station's name, else nil.
    /// - Unresolvable route-style values (not exactly two sides, endpoints that aren't stations,
    ///   or no stop to match) fall back to the `terminal` name, else the trimmed raw value.
    ///
    /// Endpoints resolve to their catalog names, as on realtime cards. `direction_id` is not
    /// used: what 0 and 1 mean is up to each feed, while the stop sequence is unambiguous.
    static func directionalHeadsign(_ raw: String?, origin: StationCode?, terminal: StationCode?) -> String? {
        let trimmed = raw?.trimmingCharacters(in: .whitespaces) ?? ""
        let terminalName = terminal.map { StationCatalog.station($0).name }
        guard !trimmed.isEmpty else { return terminalName }

        var base = Substring(trimmed)
        var qualifier: Substring?
        if let via = trimmed.range(of: " via ", options: .caseInsensitive) {
            base = trimmed[..<via.lowerBound]
            qualifier = trimmed[via.lowerBound...].dropFirst()
        }
        guard let sides = Self.routeSides(base) else { return trimmed }
        guard sides.count == 2, !sides.contains(where: \.isEmpty) else { return terminalName ?? trimmed }
        let first = Self.stationCode(named: sides[0])
        let second = Self.stationCode(named: sides[1])
        guard first != nil || second != nil else { return terminalName ?? trimmed }

        let end: StationCode
        if let terminal {
            guard terminal == first || terminal == second else { return terminalName }
            end = terminal
        } else if let origin, origin == first, let second {
            end = second
        } else if let origin, origin == second, let first {
            end = first
        } else {
            return trimmed
        }
        let name = StationCatalog.station(end).name
        guard let qualifier, Self.stationCode(named: qualifier.dropFirst(4)) != end else { return name }
        return "\(name) \(qualifier)"
    }

    /// "Newark - World Trade Center" → ["Newark", "World Trade Center"], split at the first of a
    /// spaced hyphen, en dash or em dash that occurs; nil when there is none (not route-style).
    private static func routeSides(_ text: Substring) -> [Substring]? {
        for separator in [" - ", " – ", " — "] {
            let parts = text.components(separatedBy: separator)
            if parts.count > 1 { return parts.map { Substring($0.trimmingCharacters(in: .whitespaces)) } }
        }
        return nil
    }

    /// A station by catalog name, short name or code, ignoring case.
    private static func stationCode(named text: Substring) -> StationCode? {
        let key = text.trimmingCharacters(in: .whitespaces).lowercased()
        return StationCatalog.all.first {
            $0.name.lowercased() == key || $0.shortName.lowercased() == key || $0.code.rawValue.lowercased() == key
        }?.code
    }

    /// The headsign kept when trips share a departure (same route and second, on one service
    /// or on services running the same day): any headsign beats none, then the lexicographically
    /// smallest wins, so the choice never depends on file or dictionary order.
    private static func preferred(_ lhs: String?, _ rhs: String?) -> String? {
        guard let lhs else { return rhs }
        guard let rhs else { return lhs }
        return min(lhs, rhs)
    }

    public func nextDeparture(for trip: Trip, after now: Date) -> Date? {
        next(for: trip, after: now)?.date
    }

    /// The first departure strictly after `now`, with its trip's headsign. When two services
    /// run a departure at the same instant, the headsign follows `preferred`.
    func next(for trip: Trip, after now: Date) -> ScheduledDeparture? {
        guard let byService = departures[Route(from: trip.origin, to: trip.destination)] else { return nil }
        let calendar = Self.calendar
        let today = calendar.startOfDay(for: now)
        var best: Date?
        var bestHeadsign: String?
        for (id, slots) in byService {
            guard let service = services[id], let first = slots.first?.seconds, let last = slots.last?.seconds,
                  var date = calendar.date(byAdding: .day, value: -(last / 86_400 + 1), to: today)
            else { continue }
            let start = service.firstDay
            guard let firstDate = calendar.date(from: DateComponents(
                year: start / 10_000, month: start / 100 % 100, day: start % 100
            )) else { continue }
            date = max(date, firstDate)
            let end = service.lastDay
            while true {
                let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
                let day = parts.year! * 10_000 + parts.month! * 100 + parts.day!
                if day > end { break }
                // GTFS measures elapsed seconds from service-day noon minus 12 hours.
                let base = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date)!.addingTimeInterval(-43_200)
                // `>` (not `>=`) so a same-instant departure on another service can still offer its headsign.
                if let best, base.addingTimeInterval(Double(first)) > best { break }
                if service.runs(on: day, weekday: parts.weekday!),
                   let slot = Self.firstSlot(in: slots, after: now.timeIntervalSince(base)) {
                    let departure = base.addingTimeInterval(Double(slot.seconds))
                    if let current = best, departure >= current {
                        if departure == current { bestHeadsign = Self.preferred(slot.headsign, bestHeadsign) }
                    } else {
                        best = departure
                        bestHeadsign = slot.headsign
                    }
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { break }
                date = next
            }
        }
        return best.map { ScheduledDeparture(date: $0, headsign: bestHeadsign) }
    }

    private static func firstSlot(in sorted: [Slot], after cutoff: TimeInterval) -> Slot? {
        var lo = 0
        var hi = sorted.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if Double(sorted[mid].seconds) <= cutoff { lo = mid + 1 } else { hi = mid }
        }
        return lo < sorted.count ? sorted[lo] : nil
    }

    private static func day(_ value: String) -> Int? {
        guard value.count == 8, let day = Int(value), (19000101...21991231).contains(day) else { return nil }
        return day
    }

    private static func placeCode(_ id: String) -> StationCode? {
        guard id.hasPrefix("place_") else { return nil }
        return StationCode(rawValue: String(id.dropFirst(6)))
    }

    private static func seconds(_ value: String) -> Int? {
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 3, let hour = Int(parts[0]), let minute = Int(parts[1]), let second = Int(parts[2]),
              (0...99).contains(hour), (0...59).contains(minute), (0...59).contains(second)
        else { return nil }
        return hour * 3_600 + minute * 60 + second
    }

    private static func fields(_ line: Substring) -> [String] {
        if !line.contains("\"") { return line.split(separator: ",", omittingEmptySubsequences: false).map(String.init) }
        var fields: [String] = []
        var field = ""
        var quoted = false
        var index = line.startIndex
        while index < line.endIndex {
            let character = line[index]
            line.formIndex(after: &index)
            switch character {
            case "\"" where quoted && index < line.endIndex && line[index] == "\"":
                field.append(character)
                line.formIndex(after: &index)
            case "\"":
                quoted.toggle()
            case "," where !quoted:
                fields.append(field)
                field = ""
            default:
                field.append(character)
            }
        }
        fields.append(field)
        return fields
    }
}

extension TrainSchedule {
    /// A timetable for scenario mode, with one departure approximately nine minutes out.
    public static func sample(now: Date) -> TrainSchedule {
        sample(now: now, trip: .groveToWTC, offsets: [540, 1260])
    }

    /// A one-route timetable for scenarios and tests: departures `offsets` seconds after `now`
    /// (whole seconds), all on `now`'s New York service day (don't use near midnight), each with
    /// `headsign` (nil: no `trip_headsign`, so cards fall back to the trip's destination).
    public static func sample(now: Date, trip: Trip, offsets: [TimeInterval], headsign: String? = nil) -> TrainSchedule {
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now)!
        let parts = calendar.dateComponents([.year, .month, .day], from: noon)
        let day = parts.year! * 10_000 + parts.month! * 100 + parts.day!
        let base = Int(now.timeIntervalSince(noon.addingTimeInterval(-43_200)))
        let route = Route(from: trip.origin, to: trip.destination)
        return TrainSchedule(
            departures: [route: ["sample": offsets.map { Slot(seconds: base + Int($0), headsign: headsign) }
                .sorted { $0.seconds < $1.seconds }]],
            services: ["sample": Service(exceptions: [day: true])]
        )
    }
}
