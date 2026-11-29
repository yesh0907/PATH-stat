import PATHKit
import SwiftUI

/// Saved trips; one tap selects, long-press (or the VoiceOver action) removes.
struct FavoritesSection: View {
    let favorites: [Trip]
    let current: Trip
    let select: (Trip) -> Void
    let remove: (Trip) -> Void
    var startLiveActivity: ((Trip) -> Void)?
    var stationPresets: [StationPreset] = []
    /// The destination a new preset would save.
    var destination: StationCode = .thirtyThirdStreet
    var isReachable: (StationPreset) -> Bool = { _ in true }
    var presetMessage: String?
    var selectPreset: (StationPreset) -> Void = { _ in }
    var savePreset: (String) -> Void = { _ in }
    var removePreset: (StationPreset) -> Void = { _ in }

    @State private var showingSavePreset = false
    @State private var newPresetName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Favorites")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            if favorites.isEmpty {
                Text("Tap the star next to a trip to save it here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(favorites.enumerated()), id: \.element.id) { index, trip in
                        if index > 0 { Divider().padding(.leading, 16) }
                        row(trip)
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            presetsArea
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("favorites-section")
    }

    // MARK: Station presets

    /// Named destination stations, applied to the station being viewed.
    private var presetsArea: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Station presets")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(stationPresets) { preset in
                    presetRow(preset)
                    Divider().padding(.leading, 16)
                }
                Button {
                    newPresetName = ""
                    showingSavePreset = true
                } label: {
                    Label("Save \(StationCatalog.station(destination).shortName) as preset…", systemImage: "plus.circle")
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .accessibilityIdentifier("station-preset-add")
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            if let presetMessage {
                Text(presetMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("station-preset-message")
            }
        }
        .alert("Save station preset", isPresented: $showingSavePreset) {
            TextField("Name, e.g. Work", text: $newPresetName)
                .accessibilityIdentifier("station-preset-name-field")
            Button("Cancel", role: .cancel) {}
            Button("Save") { savePreset(newPresetName) }
        } message: {
            Text("Saves \(StationCatalog.station(destination).name) so one tap uses it from the station you're viewing.")
        }
    }

    private func presetRow(_ preset: StationPreset) -> some View {
        let reachable = isReachable(preset)
        let station = StationCatalog.station(preset.destination)
        return Button { selectPreset(preset) } label: {
            HStack(spacing: 12) {
                Image(systemName: "mappin.circle.fill")
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(preset.name).foregroundStyle(.primary)
                    Text(reachable ? station.shortName : "\(station.shortName) · No direct service from here")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
            }
            .opacity(reachable ? 1 : 0.55)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) { removePreset(preset) } label: {
                Label("Remove Preset", systemImage: "trash")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(preset.name), \(station.name)" + (reachable ? "" : ", no direct service from here"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Remove Preset") { removePreset(preset) }
        .accessibilityIdentifier("station-preset-\(preset.id)")
    }

    private func row(_ trip: Trip) -> some View {
        let isCurrent = trip.sameRoute(as: current)
        return Button { select(trip) } label: {
            HStack(spacing: 12) {
                Image(systemName: "star.fill")
                    .foregroundStyle(.yellow)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(trip.title).foregroundStyle(.primary)
                    if trip.name != nil {
                        Text(Trip(origin: trip.origin, destination: trip.destination).title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if isCurrent {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let startLiveActivity {
                Button { startLiveActivity(trip) } label: {
                    Label("Start Live Activity", systemImage: "dot.radiowaves.left.and.right")
                }
            }
            Button(role: .destructive) { remove(trip) } label: {
                Label("Remove from Favorites", systemImage: "star.slash")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityTitle(trip))
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Start Live Activity") { startLiveActivity?(trip) }
        .accessibilityAction(named: "Remove from Favorites") { remove(trip) }
        .accessibilityIdentifier("favorite-\(trip.id)")
    }

    private func accessibilityTitle(_ trip: Trip) -> String {
        let route = "\(StationCatalog.station(trip.origin).name) to \(StationCatalog.station(trip.destination).name)"
        return trip.name.map { "\($0), \(route)" } ?? route
    }
}
