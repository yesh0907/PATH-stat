import Foundation

/// A named destination station, e.g. `Work = 23rd St`. Applied to whichever station is being
/// viewed, so it is only usable where one line serves origin → destination.
public struct StationPreset: Codable, Hashable, Sendable, Identifiable {
    public static let maxNameLength = 20

    public let name: String
    public let destination: StationCode

    public init(name: String, destination: StationCode) {
        self.name = name
        self.destination = destination
    }

    public var id: String { name.lowercased() }

    /// The seeded default until a list has been saved.
    public static let work = StationPreset(name: "Work", destination: .twentyThirdStreet)
    public static let defaults: [StationPreset] = [.work]

    /// `name` trimmed and cut to `maxNameLength`; nil when nothing is left.
    public static func sanitized(_ name: String) -> String? {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNameLength))
            .trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Whether one line serves `origin` → this preset's destination.
    public func isReachable(from origin: StationCode) -> Bool {
        !StationCatalog.lines(serving: origin, to: destination).isEmpty
    }
}
