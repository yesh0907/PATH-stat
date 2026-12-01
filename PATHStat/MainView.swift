import CoreLocation
import PATHKit
import SwiftUI
import UIKit

/// The main screen: station header, direction control (with reachable favorites as quick picks
/// and all destinations + Edit Favorites in More), and swipeable train board.
struct MainView: View {
    let model: BoardModel
    let location: LocationService
    /// Live mode only: shares fetched snapshots with the widget.
    var widgetSync: WidgetSync?
    let liveActivities: LiveActivityController
    let feedback: FeedbackCenter
    /// Non-nil only in `Scenario.loadingThenTrains` to release the loading gate in UI tests.
    var completeLoad: (() -> Void)?
    /// True only in `Scenario.trainsThenOffline` to trigger an in-app refresh failure in UI tests.
    var showDebugRefreshButton = false

    /// Feed refresh cadence while the screen is visible and the app is active.
    static let refreshInterval: Duration = .seconds(20)

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showingStationPicker = false
    @State private var showingEditFavorites = false
    @State private var showingFeedbackSettings = false
    /// Remembers a destination picked from More when swiping right to the last quick pick,
    /// so the immediately following left swipe returns to it.
    @State private var swipeReturnDestination: StationCode?

    private struct RefreshKey: Hashable {
        let active: Bool
        let tripID: String
    }

    /// Ordered destinations reachable via horizontal swipe: the two quick picks, plus a third page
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
                        origin: model.trip.origin,
                        quick: model.quickDestinations,
                        favorites: model.favorites,
                        options: model.destinationOptions,
                        selected: model.trip.destination,
                        pages: visibleDestinations,
                        select: { selectDestination($0, viaSwipe: false) },
                        swipeSelect: { selectDestination($0, viaSwipe: true) },
                        editFavorites: { showingEditFavorites = true }
                    )
                }
                .padding(.horizontal)

                TimelineView(.periodic(from: .now, by: 1)) { context in
                    VStack(alignment: .leading, spacing: 12) {
                        tripHeader(now: context.date)
                            .padding(.horizontal)
                        BoardPager(
                            model: model,
                            now: context.date,
                            pages: visibleDestinations,
                            liveActivities: liveActivities,
                            selectDestination: { selectDestination($0, viaSwipe: true) },
                            startLiveActivity: startLiveActivity
                        )
                    }
                }
            }
            .padding(.vertical)
        }
        .overlay(alignment: .bottomTrailing) {
            if let completeLoad {
                Button(action: completeLoad) {
                    Color.gray.opacity(0.02)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Complete load")
                .accessibilityIdentifier("debug-complete-load")
            } else if showDebugRefreshButton {
                Button {
                    Task { await model.refresh() }
                } label: {
                    Color.gray.opacity(0.02)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Trigger refresh")
                .accessibilityIdentifier("debug-trigger-refresh")
            }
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
                }
            )
            .onAppear { feedback.currentScreen = "station picker" }
            .onDisappear { feedback.currentScreen = "main" }
        }
        .sheet(isPresented: $showingEditFavorites) {
            EditFavoritesView(
                favorites: model.favorites,
                add: { model.addFavorite($0) },
                rename: { model.renameFavorite($0, nickname: $1) },
                remove: { model.removeFavorite($0) },
                move: model.moveFavorites
            )
            .onAppear { feedback.currentScreen = "edit favorites" }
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
        VStack(alignment: .leading, spacing: 2) {
            Text(model.trip.title)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .truncationMode(.tail)
                .accessibilityIdentifier("trip-title")
                .fixedSingleLineHeight(.headline)
            tripStatusCaption(now: now)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Renders either the in-place offline refresh notice or the feed freshness line in the same
    /// single-line slot so a failed refresh never pushes the train cards downward.
    @ViewBuilder
    private func tripStatusCaption(now: Date) -> some View {
        if model.board(now: now) != nil, model.errorMessage != nil, let fetchedAt = model.lastFetchAt {
            OfflineStatusCaption(age: now.timeIntervalSince(fetchedAt))
        } else {
            FreshnessCaption(
                board: model.board(now: now),
                now: now,
                showingSchedule: model.nextScheduledDeparture(now: now) != nil,
                isOffline: model.errorMessage != nil && model.snapshot == nil
            )
        }
    }
}

// MARK: - Direction control

/// Three equal-width segments in one capsule track — two quick picks (reachable favorites first,
/// filled with smart picks) plus a More dropdown listing all destinations, unreachable favorites
/// (disabled with reason), and Edit Favorites. Segment count and widths stay fixed so switching
/// destinations or changing stations never shifts or resizes controls.
private struct DirectionControl: View {
    let origin: StationCode
    let quick: [StationCode]
    let favorites: [FavoriteStation]
    let options: (termini: [DestinationOption], otherStops: [DestinationOption])
    let selected: StationCode
    let pages: [StationCode]
    let select: (StationCode) -> Void
    let swipeSelect: (StationCode) -> Void
    let editFavorites: () -> Void

    @Namespace private var namespace
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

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
                if code == TripPlanner.homeStation && dynamicTypeSize < .accessibility3 {
                    Label(fav?.nickname ?? "Home", systemImage: "house.fill")
                } else if let nickname = fav?.nickname {
                    Text(nickname)
                } else if code == TripPlanner.homeStation {
                    Text("Home")
                } else {
                    Text(StationCatalog.station(code).shortName)
                }
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .fixedSingleLineHeight(.subheadline.weight(.semibold), alignment: .center)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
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
        if code == TripPlanner.homeStation, favorite?.nickname == nil || favorite?.nickname == "Home" {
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
            if !favorites.isEmpty {
                ForEach(favorites) { favorite in
                    favoriteMenuButton(favorite)
                }
                Divider()
            }
            ForEach(options.termini) { option in
                menuButton(option)
            }
            if !options.termini.isEmpty, !options.otherStops.isEmpty {
                Divider()
            }
            ForEach(options.otherStops) { option in
                menuButton(option)
            }
            Divider()
            Button(action: editFavorites) {
                Label("Edit Favorites…", systemImage: "star")
            }
            .accessibilityIdentifier("edit-favorites-button")
        } label: {
            HStack(spacing: 4) {
                Text(moreIsSelected ? selectedDisplay : "More")
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .fixedSingleLineHeight(.subheadline.weight(.semibold), alignment: .center)
            .foregroundStyle(moreIsSelected ? Color.white : Color.primary)
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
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

    private func menuIdentifier(for favorite: FavoriteStation) -> String {
        let isFirstForStation = favorites.first { $0.station == favorite.station }?.id == favorite.id
        return "menu-favorite-\(isFirstForStation ? favorite.station.rawValue : favorite.id)"
    }

    @ViewBuilder
    private func favoriteMenuButton(_ favorite: FavoriteStation) -> some View {
        let station = StationCatalog.station(favorite.station)
        let reachability = favorite.reachability(from: origin)
        let id = menuIdentifier(for: favorite)
        switch reachability {
        case .reachable:
            Button {
                select(favorite.station)
            } label: {
                Text(favorite.displayName)
                if favorite.nickname != nil {
                    Text(station.shortName)
                }
                Image(systemName: favorite.station == selected ? "checkmark" : "star.fill")
            }
            .accessibilityIdentifier(id)
        case .currentStation:
            Button {} label: {
                Text(favorite.displayName)
                Text(favorite.nickname != nil ? "\(station.shortName) · You're here" : "You're here")
                Image(systemName: "location.fill")
            }
            .disabled(true)
            .accessibilityIdentifier(id)
        case .noDirectTrain:
            Button {} label: {
                Text(favorite.displayName)
                Text(favorite.nickname != nil ? "\(station.shortName) · No direct train" : "No direct train")
                Image(systemName: "star")
            }
            .disabled(true)
            .accessibilityIdentifier(id)
        }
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

// MARK: - Horizontally swipeable board

/// Renders ONLY the currently selected destination page in normal layout flow so it is always
/// physically visible on-screen (never desynced on cold launch or origin changes) and off-screen
/// pages never reserve blank height. Interactive horizontal swipes peek the adjacent page in a
/// clipped overlay while a directionally-locked pan gesture keeps vertical scroll, pull-to-refresh,
/// and button taps working cleanly.
private struct BoardPager: View {
    let model: BoardModel
    let now: Date
    let pages: [StationCode]
    let liveActivities: LiveActivityController
    let selectDestination: (StationCode) -> Void
    let startLiveActivity: (Trip) -> Void

    @State private var dragOffset: CGFloat = 0
    @State private var pageWidth: CGFloat = 0

    private var activeIndex: Int? {
        pages.firstIndex(of: model.trip.destination)
    }

    private var previousDestination: StationCode? {
        guard let index = activeIndex, index > 0 else { return nil }
        return pages[index - 1]
    }

    private var nextDestination: StationCode? {
        guard let index = activeIndex, index + 1 < pages.count else { return nil }
        return pages[index + 1]
    }

    var body: some View {
        let width = max(pageWidth, 1)
        let peeking: StationCode? = if dragOffset < 0 {
            nextDestination
        } else if dragOffset > 0 {
            previousDestination
        } else {
            nil
        }
        let visualOffset = peeking != nil ? dragOffset : dragOffset * 0.25

        pageView(for: model.trip.destination, isCurrent: true)
            .offset(x: visualOffset)
            .overlay(alignment: .top) {
                if let peeking, dragOffset != 0 {
                    let sign: CGFloat = dragOffset < 0 ? 1 : -1
                    pageView(for: peeking, isCurrent: false)
                        .offset(x: visualOffset + sign * width)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
            .modifier(
                HorizontalBoardSwipeModifier(
                    onChanged: { translation in
                        dragOffset = translation
                    },
                    onEnded: { translation, velocity in
                        finishDrag(translation: translation, velocity: velocity)
                    },
                    onCancelled: {
                        withAnimation(.snappy(duration: 0.22)) {
                            dragOffset = 0
                        }
                    }
                )
            )
            .onChange(of: model.trip.origin) { _, _ in
                dragOffset = 0
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("train-board")
    }

    private func pageView(for destination: StationCode, isCurrent: Bool) -> some View {
        let pageTrip = Trip.route(from: model.trip.origin, to: destination)
        return BoardPageContent(
            model: model,
            destination: destination,
            trip: pageTrip,
            now: now,
            isCurrent: isCurrent,
            liveActivities: liveActivities,
            startLiveActivity: { startLiveActivity(pageTrip) }
        )
        .padding(.horizontal)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func finishDrag(translation: CGFloat, velocity: CGFloat) {
        let width = max(pageWidth, 320)
        let swipedLeft = translation < -width * 0.22 || velocity < -300
        let swipedRight = translation > width * 0.22 || velocity > 300

        if swipedLeft, let target = nextDestination {
            let incomingStart = translation + width
            selectDestination(target)
            dragOffset = incomingStart
            withAnimation(.snappy(duration: 0.25)) {
                dragOffset = 0
            }
        } else if swipedRight, let target = previousDestination {
            let incomingStart = translation - width
            selectDestination(target)
            dragOffset = incomingStart
            withAnimation(.snappy(duration: 0.25)) {
                dragOffset = 0
            }
        } else {
            withAnimation(.snappy(duration: 0.22)) {
                dragOffset = 0
            }
        }
    }
}

/// Attaches a directionally-locked horizontal pan gesture to the board so horizontal swipes page
/// cleanly while vertical drags pass through immediately to the outer `ScrollView` / `.refreshable`
/// and taps pass through to buttons inside the cards.
private struct HorizontalBoardSwipeModifier: ViewModifier {
    let onChanged: (CGFloat) -> Void
    let onEnded: (CGFloat, CGFloat) -> Void
    let onCancelled: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.gesture(
                HorizontalBoardPanGesture(
                    onChanged: onChanged,
                    onEnded: onEnded,
                    onCancelled: onCancelled
                )
            )
        } else {
            content.simultaneousGesture(
                DragGesture(minimumDistance: 20)
                    .onChanged { value in
                        guard abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                        onChanged(value.translation.width)
                    }
                    .onEnded { value in
                        guard abs(value.translation.width) > abs(value.translation.height) * 1.5 else {
                            onCancelled()
                            return
                        }
                        onEnded(value.translation.width, value.velocity.width)
                    }
            )
        }
    }
}

@available(iOS 18.0, *)
private struct HorizontalBoardPanGesture: UIGestureRecognizerRepresentable {
    var onChanged: (CGFloat) -> Void
    var onEnded: (CGFloat, CGFloat) -> Void
    var onCancelled: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        recognizer.maximumNumberOfTouches = 1
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let translation = recognizer.translation(in: recognizer.view).x
        let velocity = recognizer.velocity(in: recognizer.view).x
        switch recognizer.state {
        case .began, .changed:
            onChanged(translation)
        case .ended:
            onEnded(translation, velocity)
        case .cancelled, .failed:
            onCancelled()
        default:
            break
        }
    }
}

/// One destination page inside `BoardPager`: trains (next + following/placeholder), scheduled
/// fallback (two timetable trains as Next + Following, like the Live Activity; a lone one as
/// `ScheduledTrainCard`), no-trains, offline, or native redacted loading cards.
private struct BoardPageContent: View {
    let model: BoardModel
    let destination: StationCode
    let trip: Trip
    let now: Date
    let isCurrent: Bool
    let liveActivities: LiveActivityController
    let startLiveActivity: () -> Void

    var body: some View {
        let scheduled = model.scheduledTrains(toward: destination, now: now)
        Group {
            if let board = model.board(toward: destination, now: now) {
                if board.trains.isEmpty, scheduled.count >= 2 {
                    trainsLayout(next: scheduled[0], following: scheduled[1])
                } else if board.trains.isEmpty {
                    VStack(spacing: 12) {
                        stripAloneCard
                        if let scheduled = scheduled.first {
                            ScheduledTrainCard(train: scheduled, now: now)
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
                        following: board.trains.count > 1
                            ? board.trains[1]
                            : model.scheduledFollowing(toward: destination, now: now)
                    )
                }
            } else if let error = model.errorMessage {
                VStack(spacing: 12) {
                    stripAloneCard
                    if let scheduled = scheduled.first { ScheduledTrainCard(train: scheduled, now: now) }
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

    /// Next card (with the Live Activity strip) and following card: realtime, else the timetable's
    /// scheduled departure (same card, marked "Scheduled"), else the compact same-height placeholder.
    /// With an empty realtime board both cards can be timetable trains.
    private func trainsLayout(next: TrainArrival, following: TrainArrival?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 0) {
                TrainInfo(train: next, now: now, prominence: .next)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(next.spokenDescription(
                        prefix: TrainCardProminence.next.spokenPrefix(scheduled: next.isScheduled), at: now
                    ))
                    .accessibilityIdentifier(TrainCardProminence.next.identifier(scheduled: next.isScheduled))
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
    /// fills in place without moving cards.
    private var loadingLayout: some View {
        let hasLiveStrip = liveActivities.activeTrip != nil || liveActivities.errorMessage != nil
        return VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 0) {
                LoadingTrainRow(prominence: .next, showSpinner: true)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Loading next train")
                    .accessibilityIdentifier("loading-next-train")
                Divider()
                LiveActivityStrip(controller: liveActivities, trip: trip, start: startLiveActivity, recordsErrors: false)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                    .redacted(reason: hasLiveStrip ? [] : .placeholder)
                    .disabled(!hasLiveStrip)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("state-loading")

            LoadingTrainRow(prominence: .following, showSpinner: false)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Loading following train")
                .accessibilityIdentifier("loading-following-train")
        }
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

/// In-place single-line failed-refresh notice that shares the exact `.footnote` slot as
/// `FreshnessCaption` so a refresh failure never shifts the train cards at any text size.
private struct OfflineStatusCaption: View {
    let age: TimeInterval

    @Environment(FeedbackCenter.self) private var feedback: FeedbackCenter?

    var body: some View {
        let message = "Can't update — showing data from \(Format.age(age)) ago"
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: "wifi.slash")
                .font(.caption2.weight(.semibold))
                .accessibilityHidden(true)
            Text(message)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .truncationMode(.tail)
        }
        .foregroundStyle(.orange)
        .fixedSingleLineHeight(.footnote.weight(.semibold))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(message)
        .accessibilityIdentifier("offline-banner")
        .onAppear { feedback?.record("Can't update — showing old data") }
    }
}

/// Single-line feed freshness caption directly under the trip title. Keeps the same height across
/// loading, fresh, stale, and offline states so the board stays stationary while freshness remains
/// visible at a glance without scrolling.
private struct FreshnessCaption: View {
    let board: DepartureBoard?
    let now: Date
    let showingSchedule: Bool
    let isOffline: Bool

    @Environment(FeedbackCenter.self) private var feedback: FeedbackCenter?

    var body: some View {
        let isStale = board.map {
            if case .stale = $0.freshness(at: now) { return true }
            return false
        } ?? false

        Text(displayText(isStale: isStale))
            .font(.footnote)
            .foregroundStyle(isStale ? Color.orange : Color.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .truncationMode(.tail)
            .fixedSingleLineHeight(.footnote.weight(.semibold))
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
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

/// The compact Live Activity row inside the next-train card: track / on Lock Screen / switch,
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
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .truncationMode(.tail)
                            .fixedSingleLineHeight(.subheadline.weight(.semibold))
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
                Label("Track on Lock Screen", systemImage: "platter.filled.bottom.iphone")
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
