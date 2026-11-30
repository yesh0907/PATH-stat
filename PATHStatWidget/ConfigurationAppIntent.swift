import AppIntents
import PATHKit
import WidgetKit

/// How the widget chooses its trip.
enum TripMode: String, AppEnum {
    case nearest
    case toStation
    case fromStation

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Trip" }

    static var caseDisplayRepresentations: [TripMode: DisplayRepresentation] {
        [
            .nearest: "Smart routing",
            .toStation: "To station",
            .fromStation: "From station",
        ]
    }
}

/// Configuration for the "Next PATH train" widget. The station is shown only for the
/// To / From modes (see `parameterSummary`).
struct ConfigurationAppIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Next PATH train" }
    static var description: IntentDescription { "Shows the next PATH trains for a trip." }

    @Parameter(title: "Show", default: .nearest)
    var mode: TripMode

    @Parameter(title: "Station", optionsProvider: WidgetStationOptionsProvider())
    var station: StationEntity?

    static var parameterSummary: some ParameterSummary {
        When(\.$mode, .equalTo, .nearest) {
            Summary("\(\.$mode)")
        } otherwise: {
            Summary("\(\.$mode): \(\.$station)")
        }
    }

    init() {}

    init(mode: TripMode, station: StationCode? = nil) {
        self.mode = mode
        self.station = station.map(StationEntity.init)
    }

    /// The PATHKit choice this configuration describes.
    var choice: WidgetTripChoice {
        switch mode {
        case .nearest: .smart
        case .toStation: .toStation(station?.code)
        case .fromStation: .fromStation(station?.code)
        }
    }
}

/// Favorite stations first (in favorite order), then every other station, all with a direct
/// line in the chosen direction (either direction while the mode is unavailable); Grove St is
/// left out.
struct WidgetStationOptionsProvider: DynamicOptionsProvider {
    @IntentParameterDependency<ConfigurationAppIntent>(\.$mode)
    var intent

    func results() async throws -> [StationEntity] {
        let direction: WidgetStationDirection? = switch intent?.mode {
        case .toStation: .to
        case .fromStation: .from
        default: nil
        }
        return TripPlanner.widgetStationOptions(direction: direction, favorites: TripStore.shared.favoriteStations)
            .map(StationEntity.init)
    }
}
