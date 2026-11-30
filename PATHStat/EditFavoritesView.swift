import PATHKit
import SwiftUI

/// Sheet opened from the direction bar's More menu ("Edit Favorites…") to add, rename,
/// reorder, and remove saved destination stations.
struct EditFavoritesView: View {
    let favorites: [FavoriteStation]
    let add: (StationCode) -> Void
    let rename: (FavoriteStation, String) -> Void
    let remove: (FavoriteStation) -> Void
    let move: (IndexSet, Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var renamingStation: FavoriteStation?
    @State private var renameDraft = ""

    private var availableStations: [Station] {
        let saved = Set(favorites.map(\.station))
        return StationCatalog.all.filter { !saved.contains($0.code) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if favorites.isEmpty {
                        Text("No favorites yet. Add a station below so it appears in the direction bar when directly reachable.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(favorites) { favorite in
                            savedRow(favorite)
                        }
                        .onDelete { offsets in
                            for index in offsets.sorted(by: >) {
                                remove(favorites[index])
                            }
                        }
                        .onMove(perform: move)
                    }
                } header: {
                    Text("Saved")
                } footer: {
                    if favorites.count > 1 {
                        Text("Reachable favorites appear first in the direction bar. Tap Edit to drag and reorder.")
                    } else {
                        Text("Reachable favorites appear first in the direction bar.")
                    }
                }

                if !availableStations.isEmpty {
                    Section("Add Station") {
                        ForEach(availableStations) { station in
                            Button {
                                withAnimation(.snappy) {
                                    add(station.code)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "plus.circle.fill")
                                        .foregroundStyle(Color.accentColor)
                                        .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(station.name)
                                            .foregroundStyle(.primary)
                                        LineDots(lines: station.lines)
                                    }
                                    Spacer(minLength: 8)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Add \(station.name) to Favorites")
                            .accessibilityIdentifier("edit-favorite-add-\(station.code.rawValue)")
                        }
                    }
                }
            }
            .accessibilityIdentifier("edit-favorites-sheet")
            .navigationTitle("Favorites")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if favorites.count > 1 {
                    ToolbarItem(placement: .topBarLeading) {
                        EditButton()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("edit-favorites-done")
                }
            }
            .alert("Rename favorite", isPresented: renameAlertPresented) {
                TextField("Nickname (e.g. Work)", text: $renameDraft)
                    .accessibilityIdentifier("edit-favorite-rename-field")
                Button("Cancel", role: .cancel) {
                    renamingStation = nil
                }
                Button("Save") {
                    if let target = renamingStation {
                        rename(target, renameDraft)
                    }
                    renamingStation = nil
                }
            } message: {
                if let target = renamingStation {
                    Text("Set a nickname for \(StationCatalog.station(target.station).name), or leave blank to use the station name.")
                }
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

    private func identifierSuffix(for favorite: FavoriteStation) -> String {
        let isFirstForStation = favorites.first { $0.station == favorite.station }?.id == favorite.id
        return isFirstForStation ? favorite.station.rawValue : favorite.id
    }

    @ViewBuilder
    private func savedRow(_ favorite: FavoriteStation) -> some View {
        let station = StationCatalog.station(favorite.station)
        let suffix = identifierSuffix(for: favorite)
        HStack(spacing: 12) {
            Button {
                beginRename(favorite)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "star.fill")
                        .foregroundStyle(Color.yellow)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(favorite.displayName)
                            .foregroundStyle(.primary)
                        if favorite.nickname != nil {
                            Text(station.name)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(favorite.nickname.map { "\($0), \(station.name)" } ?? station.name)
            .accessibilityHint("Double tap to rename.")
            .accessibilityIdentifier("edit-favorite-\(suffix)")

            Button {
                beginRename(favorite)
            } label: {
                Image(systemName: "pencil")
                    .foregroundStyle(Color.accentColor)
                    .frame(minWidth: 32, minHeight: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Rename \(favorite.displayName)")
            .accessibilityIdentifier("edit-favorite-rename-\(suffix)")

            Button(role: .destructive) {
                withAnimation(.snappy) {
                    remove(favorite)
                }
            } label: {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.red)
                    .frame(minWidth: 32, minHeight: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove \(favorite.displayName) from Favorites")
            .accessibilityIdentifier("edit-favorite-remove-\(suffix)")
        }
    }
}

#Preview {
    EditFavoritesView(
        favorites: FavoriteStation.defaults,
        add: { _ in },
        rename: { _, _ in },
        remove: { _ in },
        move: { _, _ in }
    )
}
