import PATHKit
import SwiftUI

/// Saved destination stations with optional nicknames; one tap sets the destination from the
/// station being viewed. Long-press context menu or Edit mode renames or removes entries without
/// introducing horizontal swipe actions that could conflict with board paging.
struct FavoritesSection: View {
    let favorites: [FavoriteStation]
    let origin: StationCode
    let destination: StationCode
    let isReachable: (FavoriteStation) -> Bool
    var favoriteMessage: String?
    let select: (FavoriteStation) -> Void
    let rename: (StationCode, String) -> Void
    let remove: (StationCode) -> Void
    var startLiveActivity: ((Trip) -> Void)?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var isEditing = false
    @State private var renamingStation: FavoriteStation?
    @State private var renameDraft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Favorites")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if !favorites.isEmpty {
                    Button(isEditing ? "Done" : "Edit") {
                        withAnimation(.snappy) {
                            isEditing.toggle()
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .accessibilityIdentifier("favorites-edit-button")
                }
            }
            if favorites.isEmpty {
                Text("Tap the star next to a destination or in the station list to save it here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(favorites.enumerated()), id: \.element.id) { index, favorite in
                        if index > 0 { Divider().padding(.leading, 16) }
                        row(favorite)
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            if let favoriteMessage {
                Text(favoriteMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("favorite-message")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("favorites-section")
        .onChange(of: favorites.isEmpty) { _, isEmpty in
            if isEmpty { isEditing = false }
        }
        .alert("Rename favorite", isPresented: renameAlertPresented) {
            TextField("Nickname (e.g. Work)", text: $renameDraft)
                .accessibilityIdentifier("favorite-rename-field")
            Button("Cancel", role: .cancel) {
                renamingStation = nil
            }
            Button("Save") {
                if let target = renamingStation {
                    rename(target.station, renameDraft)
                }
                renamingStation = nil
            }
        } message: {
            if let target = renamingStation {
                Text("Set a nickname for \(StationCatalog.station(target.station).name), or leave blank to use the station name.")
            }
        }
    }

    private var renameAlertPresented: Binding<Bool> {
        Binding(
            get: { renamingStation != nil },
            set: { if !$0 { renamingStation = nil } }
        )
    }

    private func beginRename(_ favorite: FavoriteStation) {
        renameDraft = favorite.nickname ?? ""
        renamingStation = favorite
    }

    @ViewBuilder
    private func row(_ favorite: FavoriteStation) -> some View {
        let station = StationCatalog.station(favorite.station)
        let isHere = favorite.station == origin
        let reachable = !isHere && isReachable(favorite)
        let isSelected = reachable && favorite.station == destination
        let subtitle = rowSubtitle(favorite: favorite, station: station, isHere: isHere, reachable: reachable)

        HStack(spacing: 12) {
            if isEditing {
                Button(role: .destructive) {
                    withAnimation(.snappy) {
                        remove(favorite.station)
                    }
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(favorite.displayName) from Favorites")
                .accessibilityIdentifier("favorite-remove-\(favorite.station.rawValue)")
            }

            Button {
                if isEditing {
                    beginRename(favorite)
                } else if !isHere {
                    select(favorite)
                }
            } label: {
                HStack(spacing: 12) {
                    if !isEditing {
                        Image(systemName: isHere ? "location.fill" : "star.fill")
                            .foregroundStyle(isHere ? Color.secondary : (reachable ? Color.yellow : Color.secondary))
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(favorite.displayName)
                            .foregroundStyle(.primary)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        if let subtitle {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        }
                    }
                    Spacer(minLength: 8)
                    if !isEditing, isSelected {
                        Image(systemName: "checkmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                .opacity((isEditing || reachable) ? 1 : 0.55)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isEditing && isHere)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel(favorite: favorite, station: station, isHere: isHere, reachable: reachable))
            .accessibilityAddTraits(accessibilityTraits(isHere: isHere, isSelected: isSelected))
            .accessibilityAction(named: "Rename Favorite") { beginRename(favorite) }
            .accessibilityAction(named: "Remove from Favorites") { remove(favorite.station) }
            .accessibilityIdentifier("favorite-\(favorite.station.rawValue)")

            if isEditing {
                Button {
                    beginRename(favorite)
                } label: {
                    Image(systemName: "pencil")
                        .font(.body)
                        .foregroundStyle(Color.accentColor)
                        .frame(minWidth: 32, minHeight: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Rename \(favorite.displayName)")
                .accessibilityIdentifier("favorite-rename-\(favorite.station.rawValue)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contextMenu {
            Button {
                beginRename(favorite)
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            if reachable, let startLiveActivity {
                Button {
                    startLiveActivity(Trip.route(from: origin, to: favorite.station))
                } label: {
                    Label("Start Live Activity", systemImage: "dot.radiowaves.left.and.right")
                }
            }
            Button(role: .destructive) {
                remove(favorite.station)
            } label: {
                Label("Remove from Favorites", systemImage: "trash")
            }
        }
    }

    private func rowSubtitle(favorite: FavoriteStation, station: Station, isHere: Bool, reachable: Bool) -> String? {
        if isHere {
            return favorite.nickname != nil ? "\(station.shortName) · You're here" : "You're here"
        }
        if !reachable {
            return favorite.nickname != nil
                ? "\(station.shortName) · No direct service from here"
                : "No direct service from here"
        }
        return favorite.nickname != nil ? station.shortName : nil
    }

    private func accessibilityLabel(favorite: FavoriteStation, station: Station, isHere: Bool, reachable: Bool) -> String {
        var parts: [String] = []
        if let nickname = favorite.nickname {
            parts.append(nickname)
        }
        parts.append(station.name)
        if isHere {
            parts.append("you're here")
        } else if !reachable {
            parts.append("no direct service from here")
        }
        return parts.joined(separator: ", ")
    }

    private func accessibilityTraits(isHere: Bool, isSelected: Bool) -> AccessibilityTraits {
        if isEditing { return .isButton }
        if isHere { return [] }
        return isSelected ? [.isButton, .isSelected] : .isButton
    }
}
