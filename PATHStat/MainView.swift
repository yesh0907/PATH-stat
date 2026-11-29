import CoreLocation
import PATHKit
import SwiftUI

/// The main screen: station, direction control, horizontally paged train board, and station favourites.
struct MainView: View {
    let model: BoardModel
    let location: LocationService
    /// Live mode only: shares fetched snapshots with the widget.
    var widgetSync: WidgetSync?
    let liveActivities: LiveActivityController
    let feedback: FeedbackCenter

    /// Feed refresh cadence while the screen is visible and the app is active.
    static let refreshInterval: Duration = .seconds(20)

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showingStationPicker = false
    @State private var showingFeedbackSettings = false
    /// Remembers a destination picked from More when swiping right to the last quick pick,
    /// so the immediately following left swipe returns to it.
    @State private var swipeReturnDestination: StationCode?

    private struct RefreshKey: Hashable {
        let active: Bool
        let tripID: String
    }

    /// Ordered destinations shown in the horizontal pager: the two quick picks, plus a third page
    /// whenever a More destination is active or remembered for swipe-back.
    private var visibleDestinations: [StationCode] {
        let quick = model.quickDestinations
        if !quick.contains(model.trip.destination) {
            return quick + [model.trip.destination]
        }
        if let extra = swipeReturnDestination, !quick.contains(extra),
           !StationCatalog.lines(serving: model.trip.origin, to: extra).isEmpty {
            return quick + [extra]
        }
        return quick
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 20) {
                    if location.authorization == .denied {
                        LocationDeniedBanner(stationName: origin.shortName) { showingStationPicker = true }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            stationHeader
                            Button { feedback.present(trigger: .button) } label: {
                                Image(systemName: "exclamationmark.bubble")
                                    .font(.title3)
                                    .frame(width: 34, height: 34)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Send feedback")
                            .accessibilityHint("Report a bug, design nit, frustration, or idea.")
                            .accessibilityIdentifier("send-feedback-button")
                        }
                        if feedback.pendingCount > 0 {
                            Button { showingFeedbackSettings = true } label: {
                                Label(
                                    feedback.pendingCount == 1 ? "1 report waiting to send" : "\(feedback.pendingCount) reports waiting to send",
                                    systemImage: "tray.and.arrow.up"
                                )
                                .font(.footnote)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("feedback-pending")
                        }
                    }
                    DirectionControl(
                        quick: model.quickDestinations,
                        favorites: model.favorites,
                        options: model.destinationOptions,
                        selected: model.trip.destination,
                        pages: visibleDestinations,
                        select: { selectDestination($0, viaSwipe: false) },
                        swipeSelect: { selectDestination($0, viaSwipe: true) }
                    )
                }
                .padding(.horizontal)

                TimelineView(.periodic(from: .now, by: 1)) { context in
                    VStack(alignment: .leading, spacing: 12) {
                        tripHeader(now: context.date)
                            .padding(.horizontal)
                        if model.board(now: context.date) != nil, model.errorMessage != nil, let fetchedAt = model.lastFetchAt {
                            OfflineBanner(age: context.date.timeIntervalSince(fetchedAt))
                                .padding(.horizontal)
                        }
                        BoardPager(
                            model: model,
                            now: context.date,
                            pages: visibleDestinations,
                            liveActivities: liveActivities,
                            selectDestination: { selectDestination($0, viaSwipe: true) },
                            startLiveActivity: startLiveActivity
                        )
                        .id(model.trip.origin)
                    }
                }

                FavoritesSection(
                    favorites: model.favorites,
                    origin: model.trip.origin,
                    destination: model.trip.destination,
                    isReachable: model.isReachable,
                    favoriteMessage: model.favoriteMessage,
                    select: { favorite in
                        swipeReturnDestination = nil
                        model.selectFavorite(favorite)
                    },
                    rename: model.renameFavorite,
                    remove: model.removeFavorite,
                    startLiveActivity: startLiveActivity
                )
                .padding(.horizontal)
            }
            .padding(.vertical)
        }
        .environment(feedback)
        .background(Color(.systemGroupedBackground))
        .refreshable { await model.refresh() }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await model.refreshSchedule()
                do {
                    try await Task.sleep(for: .seconds(900))
                } catch {
                    return
                }
            }
        }
        // Refresh now, then every 20 s; restarts when the trip changes or the app returns to
        // the foreground, and stops scheduling refreshes when inactive or hidden. A fetch
        // already in flight finishes so every caller gets its result.
        .task(id: RefreshKey(active: scenePhase == .active, tripID: model.trip.id)) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await model.refresh()
                do {
                    try await Task.sleep(for: Self.refreshInterval)
                } catch {
                    return
                }
            }
        }
        .task { location.start() }
        .task {
            feedback.contextProvider = { [model, location, liveActivities] context in
                FeedbackContextBuilder.fill(&context, model: model, location: location, liveActivities: liveActivities)
            }
            feedback.installDebugShakeButton()
            feedback.start()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                location.refresh()
                liveActivities.sync()
                feedback.sceneDidBecomeActive()
            }
            if phase == .background {
                widgetSync?.didEnterBackground()
                liveActivities.didEnterBackground()
            }
        }
        .onChange(of: model.trip.origin) { _, _ in
            swipeReturnDestination = nil
        }
        .onChange(of: model.lastFetchAt) { _, _ in
            // `lastFetchAt` only changes on a successful fetch.
            if let snapshot = model.snapshot { widgetSync?.didFetch(snapshot) }
            updateLiveActivity()
        }
        .onChange(of: model.errorMessage) { _, _ in updateLiveActivity() }
        .onChange(of: location.location, initial: true) { _, newLocation in
            model.locationDidChange(newLocation, authorization: location.authorization)
        }
        .onChange(of: location.authorization, initial: true) { _, authorization in
            model.locationDidChange(location.location, authorization: authorization)
        }
        .onOpenURL { url in
            if let trip = Trip(url: url) {
                swipeReturnDestination = nil
                model.select(trip, manual: true)
            }
        }
        .sheet(isPresented: $showingStationPicker) {
            StationPickerView(
                current: model.trip.origin,
                location: location.location,
                favorites: model.favorites,
                select: { station in
                    swipeReturnDestination = nil
                    model.selectStation(station)
                },
                toggleFavorite: model.toggleFavorite
            )
            .onAppear { feedback.currentScreen = "station picker" }
            .onDisappear { feedback.currentScreen = "main" }
        }
        .sheet(isPresented: $showingFeedbackSettings) {
            FeedbackSettingsView(center: feedback)
        }
    }

    private var origin: Station { StationCatalog.station(model.trip.origin) }

    private func selectDestination(_ destination: StationCode, viaSwipe: Bool) {
        let quick = model.quickDestinations
        let previous = model.trip.destination
        if viaSwipe {
            if !quick.contains(previous), destination == quick.last {
                swipeReturnDestination = previous
            } else if destination == swipeReturnDestination {
                swipeReturnDestination = nil
            } else {
                swipeReturnDestination = nil
            }
        } else {
            swipeReturnDestination = nil
        }
        model.selectDestination(destination)
    }

    private func startLiveActivity(_ trip: Trip) {
        Task { await liveActivities.start(trip: trip, snapshot: model.snapshot, fetchFailed: model.errorMessage != nil) }
    }

    private func updateLiveActivity() {
        Task { await liveActivities.update(snapshot: model.snapshot, fetchFailed: model.errorMessage != nil) }
    }

    // MARK: Header

    /// "nearest" / "home station" / "selected": the header's context, without any distance.
    static func stationContextWord(origin: StationCode, location: CLLocation?) -> String {
        if let location, StationCatalog.stations(nearest: location).first?.station.code == origin { return "nearest" }
        return origin == TripPlanner.homeStation ? "home station" : "selected"
    }

    private var stationContext: (text: String, spoken: String) {
        if let here = location.location,
           let nearest = StationCatalog.stations(nearest: here).first,
           nearest.station.code == origin.code {
            guard nearest.distance >= Format.nearbyThreshold else { return ("Nearest station", "nearest") }
            return (
                "Nearest station · \(Format.distance(nearest.distance))",
                "nearest, \(Format.distance(nearest.distance, wide: true))"
            )
        }
        if origin.code == TripPlanner.homeStation { return ("Home station", "home station") }
        return ("Selected station", "selected")
    }

    private var stationHeader: some View {
        let context = stationContext
        return Button { showingStationPicker = true } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(origin.name)
                        .font(.largeTitle.bold())
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.down")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Text(context.text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Station \(origin.name), \(context.spoken)")
        .accessibilityHint("Double tap to change.")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("station-header")
    }

    private func tripHeader(now: Date) -> some View {
        let destinationShort = StationCatalog.station(model.trip.destination).shortName
        let isFavorite = model.isCurrentDestinationFavorite
        return HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.trip.title)
                    .font(.headline)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    .accessibilityIdentifier("trip-title")
                FreshnessCaption(
                    board: model.board(now: now),
                    now: now,
                    showingSchedule: model.nextScheduledDeparture(now: now) != nil,
                    isOffline: model.errorMessage != nil && model.snapshot == nil
                )
            }
            Spacer(minLength: 8)
            Button(action: model.toggleCurrentDestinationFavorite) {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .font(.title3)
                    .foregroundStyle(isFavorite ? Color.yellow : Color.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isFavorite
                ? "Remove \(destinationShort) from Favorites"
                : "Add \(destinationShort) to Favorites")
            .accessibilityIdentifier("favorite-toggle")
        }
    }
}

// MARK: - Direction control

/// Three equal-width segments in one capsule track — the two quick destinations, then a menu
/// of everything else. The accent pill slides between segments with no layout shift: same
/// width, font weight and padding whether selected or not.
private struct DirectionControl: View {
    let quick: [StationCode]
    let favorites: [FavoriteStation]
    let options: (termini: [DestinationOption], otherStops: [DestinationOption])
    let selected: StationCode
    let pages: [StationCode]
    let select: (StationCode) -> Void
    let swipeSelect: (StationCode) -> Void

    @Namespace private var namespace

    /// The menu segment shows the destination when it isn't one of the quick picks.
    private var moreIsSelected: Bool { !quick.contains(selected) }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(quick, id: \.self) { code in
                quickSegment(code)
            }
            moreSegment
        }
        .padding(4)
        .background(Color(.tertiarySystemFill), in: Capsule())
        .animation(.snappy, value: selected)
        // Horizontal swipes switch between the visible destinations. The drag is high-priority:
        // it wins only after crossing the minimum distance, while plain taps still reach the
        // segment buttons and More menu.
        .highPriorityGesture(
            DragGesture(minimumDistance: 12).onEnded { value in
                let dx = value.translation.width
                guard abs(dx) > abs(value.translation.height) * 1.5 else { return }
                if let target = swipeTarget(swipedLeft: dx < 0) {
                    swipeSelect(target)
                }
            }
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("direction-control")
    }

    private func swipeTarget(swipedLeft: Bool) -> StationCode? {
        guard let index = pages.firstIndex(of: selected) else { return nil }
        let next = swipedLeft ? index + 1 : index - 1
        return pages.indices.contains(next) ? pages[next] : nil
    }

    private func favorite(for code: StationCode) -> FavoriteStation? {
        favorites.first { $0.station == code }
    }

    @ViewBuilder
    private func quickSegment(_ code: StationCode) -> some View {
        let isSelected = selected == code
        let fav = favorite(for: code)
        Button {
            select(code)
        } label: {
            Group {
                if code == TripPlanner.homeStation {
                    Label(fav?.nickname ?? "Home", systemImage: "house.fill")
                } else if let nickname = fav?.nickname {
                    Text(nickname)
                } else {
                    Text(StationCatalog.station(code).shortName)
                }
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(.vertical, 8)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .background {
                if isSelected {
                    Capsule()
                        .fill(Color.accentColor)
                        .matchedGeometryEffect(id: "selected-pill", in: namespace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityLabel(quickAccessibilityLabel(for: code, favorite: fav))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("destination-\(code.rawValue)")
    }

    private func quickAccessibilityLabel(for code: StationCode, favorite: FavoriteStation?) -> String {
        let short = StationCatalog.station(code).shortName
        if code == TripPlanner.homeStation {
            return "Destination \(short), home"
        }
        if let nickname = favorite?.nickname {
            return "Destination \(short), \(nickname)"
        }
        return "Destination \(short)"
    }

    private var moreSegment: some View {
        let selectedDisplay = favorite(for: selected)?.displayName ?? StationCatalog.station(selected).shortName
        return Menu {
            ForEach(options.termini) { option in
                menuButton(option)
            }
            if !options.termini.isEmpty, !options.otherStops.isEmpty {
                Divider()
            }
            ForEach(options.otherStops) { option in
                menuButton(option)
            }
        } label: {
            HStack(spacing: 4) {
                Text(moreIsSelected ? selectedDisplay : "More")
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(moreIsSelected ? Color.white : Color.primary)
            .padding(.vertical, 8)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .background {
                if moreIsSelected {
                    Capsule()
                        .fill(Color.accentColor)
                        .matchedGeometryEffect(id: "selected-pill", in: namespace)
                }
            }
            .contentShape(Capsule())
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel(moreIsSelected
            ? "More destinations, selected \(StationCatalog.station(selected).shortName)"
            : "More destinations")
        .accessibilityIdentifier("more-destinations")
    }

    private func menuButton(_ option: DestinationOption) -> some View {
        Button {
            select(option.destination)
        } label: {
            if option.destination == selected {
                Label(option.label, systemImage: "checkmark")
            } else {
                Text(option.label)
            }
        }
        .accessibilityIdentifier("menu-destination-\(option.destination.rawValue)")
    }
}

// MARK: - Horizontally paged board

/// Native paged horizontal scroll view for the train cards: swiping left or right anywhere on
/// the board slides between direction segments while native directional lock keeps vertical
/// scrolling and button taps working cleanly.
private struct BoardPager: View {
    let model: BoardModel
    let now: Date
    let pages: [StationCode]
    let liveActivities: LiveActivityController
    let selectDestination: (StationCode) -> Void
    let startLiveActivity: (Trip) -> Void

    @State private var scrolledDestination: StationCode?

    init(
        model: BoardModel,
        now: Date,
        pages: [StationCode],
        liveActivities: LiveActivityController,
        selectDestination: @escaping (StationCode) -> Void,
        startLiveActivity: @escaping (Trip) -> Void
    ) {
        self.model = model
        self.now = now
        self.pages = pages
        self.liveActivities = liveActivities
        self.selectDestination = selectDestination
        self.startLiveActivity = startLiveActivity
        _scrolledDestination = State(initialValue: model.trip.destination)
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(pages, id: \.self) { destination in
                    let isCurrent = destination == model.trip.destination
                    let pageTrip = Trip.route(from: model.trip.origin, to: destination)
                    BoardPageContent(
                        model: model,
                        destination: destination,
                        trip: pageTrip,
                        now: now,
                        isCurrent: isCurrent,
                        liveActivities: liveActivities,
                        startLiveActivity: { startLiveActivity(pageTrip) }
                    )
                    .padding(.horizontal)
                    .containerRelativeFrame(.horizontal)
                    .id(destination)
                    .accessibilityHidden(!isCurrent)
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $scrolledDestination)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("train-board")
        .onChange(of: model.trip.destination) { _, newDestination in
            guard scrolledDestination != newDestination else { return }
            withAnimation(.snappy) {
                scrolledDestination = newDestination
            }
        }
        .onChange(of: pages) { _, _ in
            guard scrolledDestination != model.trip.destination else { return }
            scrolledDestination = model.trip.destination
        }
        .onChange(of: scrolledDestination) { _, newValue in
            guard let destination = newValue,
                  destination != model.trip.destination,
                  pages.contains(destination) else { return }
            selectDestination(destination)
        }
    }
}

/// One destination page inside `BoardPager`: trains (next + following/placeholder), scheduled
/// fallback, no-trains, offline, or native redacted loading cards.
private struct BoardPageContent: View {
    let model: BoardModel
    let destination: StationCode
    let trip: Trip
    let now: Date
    let isCurrent: Bool
    let liveActivities: LiveActivityController
    let startLiveActivity: () -> Void

    var body: some View {
        let scheduled = model.nextScheduledDeparture(toward: destination, now: now)
        Group {
            if let board = model.board(toward: destination, now: now) {
                if board.trains.isEmpty {
                    VStack(spacing: 12) {
                        stripAloneCard
                        if let scheduled {
                            scheduledCard(scheduled)
                        } else {
                            NoTrainsState(
                                destination: StationCatalog.station(destination),
                                recordsNotice: isCurrent
                            )
                        }
                    }
                } else {
                    trainsLayout(
                        next: board.trains[0],
                        following: board.trains.count > 1 ? board.trains[1] : nil
                    )
                }
            } else if let error = model.errorMessage {
                VStack(spacing: 12) {
                    stripAloneCard
                    if let scheduled { scheduledCard(scheduled) }
                    OfflineState(message: error, isRetrying: model.isLoading, recordsNotice: isCurrent) {
                        Task { await model.refresh() }
                    }
                }
            } else {
                loadingLayout
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.snapshot != nil)
    }

    private func scheduledCard(_ departure: Date) -> some View {
        ScheduledTrainCard(destination: StationCatalog.station(destination), departure: departure, now: now)
    }

    /// Without a next card the strip is normally hidden; while an activity is active (or
    /// erroring) it still renders alone so Stop stays reachable.
    @ViewBuilder
    private var stripAloneCard: some View {
        if liveActivities.activeTrip != nil || liveActivities.errorMessage != nil {
            LiveActivityStrip(controller: liveActivities, trip: trip, start: startLiveActivity, recordsErrors: isCurrent)
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    /// Next card (with the Live Activity strip) and following card (or compact same-height placeholder).
    private func trainsLayout(next: TrainArrival, following: TrainArrival?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 0) {
                TrainInfo(train: next, now: now, prominence: .next)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(next.spokenDescription(prefix: "Next train", at: now))
                    .accessibilityIdentifier("next-train")
                Divider()
                LiveActivityStrip(controller: liveActivities, trip: trip, start: startLiveActivity, recordsErrors: isCurrent)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            if let following {
                TrainCard(train: following, now: now, prominence: .following)
            } else {
                FollowingPlaceholderCard()
            }
        }
    }

    /// Native redacted two-card placeholder matching `trainsLayout` height so loading → trains
    /// fills in place without moving Favorites.
    private var loadingLayout: some View {
        let hasLiveStrip = liveActivities.activeTrip != nil || liveActivities.errorMessage != nil
        return VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 0) {
                LoadingTrainRow(prominence: .next, showSpinner: true)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Divider()
                LiveActivityStrip(controller: liveActivities, trip: trip, start: startLiveActivity, recordsErrors: false)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                    .redacted(reason: hasLiveStrip ? [] : .placeholder)
                    .disabled(!hasLiveStrip)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            LoadingTrainRow(prominence: .following, showSpinner: false)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .accessibilityElement(children: hasLiveStrip ? .contain : .ignore)
        .accessibilityLabel("Loading trains")
        .accessibilityIdentifier("state-loading")
    }
}

private struct NoTrainsState: View {
    let destination: Station
    var recordsNotice = true

    @Environment(FeedbackCenter.self) private var feedback: FeedbackCenter?

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "tram")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("No trains to \(destination.shortName) right now")
                .font(.headline)
            Text("Service may be suspended, or it may be late at night. Pull down to refresh.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("state-no-trains")
        .onAppear {
            if recordsNotice { feedback?.record("No trains to \(destination.shortName)") }
        }
    }
}

private struct OfflineState: View {
    let message: String
    let isRetrying: Bool
    var recordsNotice = true
    let retry: () -> Void

    @Environment(FeedbackCenter.self) private var feedback: FeedbackCenter?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Can't reach PATH")
                .font(.headline)
                .accessibilityIdentifier("state-offline")
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button(action: retry) {
                if isRetrying {
                    ProgressView()
                } else {
                    Text("Retry")
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isRetrying)
            .accessibilityLabel("Retry")
            .accessibilityIdentifier("retry-button")
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onAppear {
            if recordsNotice { feedback?.record("Can't reach PATH: \(message)") }
        }
    }
}

private struct OfflineBanner: View {
    let age: TimeInterval

    @Environment(FeedbackCenter.self) private var feedback: FeedbackCenter?

    var body: some View {
        Label("Can't update — showing data from \(Format.age(age)) ago", systemImage: "wifi.slash")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("offline-banner")
            .onAppear { feedback?.record("Can't update — showing old data") }
    }
}

/// Single-line feed freshness caption directly under the trip title. Keeps the same height across
/// loading, fresh, stale, and offline states so the board and Favorites stay stationary while
/// freshness remains visible at a glance without scrolling.
private struct FreshnessCaption: View {
    let board: DepartureBoard?
    let now: Date
    let showingSchedule: Bool
    let isOffline: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(FeedbackCenter.self) private var feedback: FeedbackCenter?

    var body: some View {
        let isStale = board.map {
            if case .stale = $0.freshness(at: now) { return true }
            return false
        } ?? false

        Text(displayText(isStale: isStale))
            .font(.footnote)
            .foregroundStyle(isStale ? Color.orange : Color.secondary)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
            .truncationMode(.tail)
            .accessibilityLabel(spokenLabel(isStale: isStale))
            .accessibilityIdentifier("freshness-footer")
            .onChange(of: isStale, initial: true) { _, stale in
                if stale { feedback?.record("PATH data may be out of date") }
            }
    }

    private func displayText(isStale: Bool) -> String {
        guard let board else {
            return isOffline ? "Offline" : "Updating…"
        }
        let base: String
        if let age = board.age(at: now) {
            base = showingSchedule ? "Real-time feed updated \(Format.age(age)) ago" : "Updated \(Format.age(age)) ago"
        } else {
            base = "No update time from PATH"
        }
        return isStale ? "\(base) · May be out of date" : base
    }

    private func spokenLabel(isStale: Bool) -> String {
        guard let board else {
            return isOffline ? "Offline" : "Updating"
        }
        let base: String
        if let age = board.age(at: now) {
            base = showingSchedule ? "Real-time feed updated \(Format.age(age)) ago" : "Updated \(Format.age(age)) ago"
        } else {
            base = "No update time from PATH"
        }
        return isStale ? "\(base), PATH data may be out of date" : base
    }
}

// MARK: - Live Activity strip

/// The compact Live Activity row inside the next-train card: follow / on Lock Screen / switch,
/// or the Settings hint when activities are off.
struct LiveActivityStrip: View {
    let controller: LiveActivityController
    let trip: Trip
    let start: () -> Void
    var recordsErrors = true

    @ScaledMetric(relativeTo: .subheadline) private var rowHeight = 32
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.openURL) private var openURL
    @Environment(FeedbackCenter.self) private var feedback: FeedbackCenter?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 6) {
                        leading
                        HStack(spacing: 8) { trailing }
                    }
                } else {
                    HStack(spacing: 8) {
                        leading
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 8)
                        HStack(spacing: 6) { trailing }
                            .fixedSize()
                            .layoutPriority(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: rowHeight)
            if let error = controller.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("live-activity-error")
            }
        }
        .onChange(of: controller.errorMessage, initial: true) { _, error in
            if recordsErrors, let error { feedback?.record("Live Activity: \(error)") }
        }
    }

    @ViewBuilder
    private var leading: some View {
        if let active = controller.activeTrip {
            if active.sameRoute(as: trip) {
                statusLabel {
                    if let endsAt = controller.endsAt {
                        Text("On Lock Screen · until \(Text(endsAt, style: .time))")
                    } else {
                        Text("On Lock Screen")
                    }
                }
            } else {
                statusLabel { Text("On Lock Screen: \(active.title)") }
            }
        } else if controller.areActivitiesEnabled {
            Button(action: start) {
                Label("Follow on Lock Screen", systemImage: "platter.filled.bottom.iphone")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Color.accentColor)
            .accessibilityHint("Shows the next trains on the Lock Screen and in the Dynamic Island.")
            .accessibilityIdentifier("live-activity-button")
        } else {
            Text("Lock Screen updates are off")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("live-activity-disabled")
        }
    }

    @ViewBuilder
    private var trailing: some View {
        if let active = controller.activeTrip {
            if active.sameRoute(as: trip) {
                stopButton
            } else {
                Button(action: start) {
                    Text("Switch")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel("Switch to this trip")
                .accessibilityHint("Shows \(trip.title) on the Lock Screen instead.")
                .accessibilityIdentifier("live-activity-button")
                stopButton
            }
        } else if controller.areActivitiesEnabled {
            EmptyView()
        } else {
            Button("Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("live-activity-settings")
        }
    }

    private func statusLabel(_ text: () -> some View) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(Color.green)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            text()
                .font(.subheadline)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("live-activity-status")
    }

    private var stopButton: some View {
        Button(role: .destructive) {
            Task { await controller.stop() }
        } label: {
            Text("Stop")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .accessibilityIdentifier("live-activity-stop")
    }
}

// MARK: - Banners

private struct LocationDeniedBanner: View {
    let stationName: String
    let chooseStation: () -> Void

    @Environment(\.openURL) private var openURL
    @Environment(FeedbackCenter.self) private var feedback: FeedbackCenter?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Location is off — showing \(stationName)", systemImage: "location.slash.fill")
                .font(.subheadline.weight(.semibold))
            ViewThatFits(in: .horizontal) {
                HStack { buttons }
                VStack(alignment: .leading) { buttons }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("location-denied-banner")
        .onAppear { feedback?.record("Location is off") }
    }

    @ViewBuilder
    private var buttons: some View {
        Button("Choose station", action: chooseStation)
            .buttonStyle(.bordered)
            .accessibilityIdentifier("choose-station-button")
        Button("Open Settings") {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("open-settings-button")
    }
}

/// Fills a report's context from the main screen's state. Location is reduced to the
/// permission and the station header's context word; never coordinates or distances.
@MainActor
enum FeedbackContextBuilder {
    static func fill(_ context: inout FeedbackContext, model: BoardModel, location: LocationService, liveActivities: LiveActivityController) {
        let now = Date.now
        context.trip = FeedbackContext.tripDescription(model.trip)
        context.stationContext = MainView.stationContextWord(origin: model.trip.origin, location: location.location)
        context.locationPermission = switch location.authorization {
        case .authorized: "authorized"
        case .denied: "denied"
        case .notDetermined: "not determined"
        }
        context.feedFetchedAt = model.lastFetchAt
        context.lastFeedError = model.errorMessage
        if let board = model.board(now: now) {
            context.feedAgeSeconds = board.age(at: now).map { Int($0) }
            context.feedFreshness = switch board.freshness(at: now) {
            case .fresh: "fresh"
            case .stale: "stale"
            case .unknown: "unknown"
            }
        }
        var live: String
        if let trip = liveActivities.activeTrip {
            live = "Live: \(trip.title)"
            if let endsAt = liveActivities.endsAt {
                live += " until \(endsAt.formatted(Date.ISO8601FormatStyle()))"
            }
        } else {
            live = liveActivities.areActivitiesEnabled ? "Off" : "Disabled in Settings"
        }
        if let error = liveActivities.errorMessage { live += " (error: \(error))" }
        context.liveActivity = live
    }
}

// MARK: - Previews

#Preview("Trains") {
    let environment = Scenario.trains.makeEnvironment()
    MainView(model: environment.model, location: environment.location, liveActivities: environment.liveActivities, feedback: environment.feedback)
}

#Preview("Near 23rd St") {
    let environment = Scenario.trains.makeEnvironment(location: StationCatalog.station(.twentyThirdStreet).location)
    MainView(model: environment.model, location: environment.location, liveActivities: environment.liveActivities, feedback: environment.feedback)
}

#Preview("Loading") {
    let environment = Scenario.loading.makeEnvironment()
    MainView(model: environment.model, location: environment.location, liveActivities: environment.liveActivities, feedback: environment.feedback)
}

#Preview("No trains") {
    let environment = Scenario.noTrains.makeEnvironment()
    MainView(model: environment.model, location: environment.location, liveActivities: environment.liveActivities, feedback: environment.feedback)
}

#Preview("Offline") {
    let environment = Scenario.offline.makeEnvironment()
    MainView(model: environment.model, location: environment.location, liveActivities: environment.liveActivities, feedback: environment.feedback)
}

#Preview("Offline with data") {
    let environment = Scenario.offlineWithData.makeEnvironment()
    MainView(model: environment.model, location: environment.location, liveActivities: environment.liveActivities, feedback: environment.feedback)
}

#Preview("Location denied") {
    let environment = Scenario.locationDenied.makeEnvironment()
    MainView(model: environment.model, location: environment.location, liveActivities: environment.liveActivities, feedback: environment.feedback)
}
