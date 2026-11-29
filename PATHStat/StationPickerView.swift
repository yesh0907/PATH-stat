import CoreLocation
import PATHKit
import SwiftUI

/// Sheet listing every station, nearest first when location is known.
/// Also lets the rider star or unstar any station as a favourite destination.
struct StationPickerView: View {
    let current: StationCode
    let location: CLLocation?
    var favorites: [FavoriteStation] = []
    let select: (StationCode) -> Void
    var toggleFavorite: ((StationCode) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private struct Row: Identifiable {
        let station: Station
        let distance: CLLocationDistance?
        var id: StationCode { station.code }
    }

    private var rows: [Row] {
        let ordered: [Row] = if let location {
            StationCatalog.stations(nearest: location).map {
                // Closer than `Format.nearbyThreshold`, no distance is shown.
                Row(station: $0.station, distance: $0.distance >= Format.nearbyThreshold ? $0.distance : nil)
            }
        } else {
            StationCatalog.all.map { Row(station: $0, distance: nil) }
        }
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return ordered }
        return ordered.filter { row in
            let nickname = favorite(for: row.station.code)?.nickname
            let candidates = [row.station.name, row.station.shortName, row.station.code.rawValue, nickname].compactMap { $0 }
            return candidates.contains {
                $0.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
    }

    private func favorite(for code: StationCode) -> FavoriteStation? {
        favorites.first { $0.station == code }
    }

    var body: some View {
        NavigationStack {
            List(rows) { row in
                let fav = favorite(for: row.station.code)
                let isFavorite = fav != nil
                HStack(spacing: 12) {
                    Button {
                        select(row.station.code)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(row.station.name).foregroundStyle(.primary)
                                    if let nickname = fav?.nickname {
                                        Text(nickname)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                LineDots(lines: row.station.lines)
                            }
                            Spacer(minLength: 8)
                            if let distance = row.distance {
                                Text(Format.distance(distance))
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            if row.station.code == current {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(label(for: row, favorite: fav))
                    .accessibilityAddTraits(row.station.code == current ? [.isButton, .isSelected] : .isButton)
                    .accessibilityIdentifier("station-\(row.station.code.rawValue)")

                    if let toggleFavorite {
                        Button {
                            toggleFavorite(row.station.code)
                        } label: {
                            Image(systemName: isFavorite ? "star.fill" : "star")
                                .font(.body)
                                .foregroundStyle(isFavorite ? Color.yellow : Color.secondary)
                                .frame(minWidth: 32, minHeight: 32)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(isFavorite
                            ? "Remove \(row.station.shortName) from Favorites"
                            : "Add \(row.station.shortName) to Favorites")
                        .accessibilityIdentifier("station-favorite-\(row.station.code.rawValue)")
                    }
                }
                .contextMenu {
                    if let toggleFavorite {
                        Button {
                            toggleFavorite(row.station.code)
                        } label: {
                            Label(
                                isFavorite ? "Remove from Favorites" : "Add to Favorites",
                                systemImage: isFavorite ? "star.slash" : "star"
                            )
                        }
                    }
                }
            }
            .overlay {
                if rows.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search stations")
            .navigationTitle("Stations")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func label(for row: Row, favorite: FavoriteStation?) -> String {
        var parts = [row.station.name]
        if let nickname = favorite?.nickname { parts.append(nickname) }
        if let distance = row.distance { parts.append(Format.distance(distance, wide: true)) }
        parts.append(row.station.lines.map(\.displayName).joined(separator: ", "))
        return parts.joined(separator: ", ")
    }
}

#Preview("With location") {
    StationPickerView(current: .groveStreet, location: StationCatalog.station(.hoboken).location, favorites: FavoriteStation.defaults) { _ in }
}

#Preview("No location") {
    StationPickerView(current: .twentyThirdStreet, location: nil, favorites: FavoriteStation.defaults) { _ in }
}
