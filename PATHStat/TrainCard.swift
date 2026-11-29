import PATHKit
import SwiftUI

enum TrainCardProminence {
    case next
    case following

    var title: String { self == .next ? "Next train" : "Following train" }
    var identifier: String { self == .next ? "next-train" : "following-train" }
}

/// The train information rows of a card: color bars, eyebrow (plus any via qualifier), headsign,
/// line, and countdown. Uses fixed single-line truncation at standard text sizes so card height
/// never changes across trains or directions; wraps cleanly at accessibility Dynamic Type sizes.
struct TrainInfo: View {
    let train: TrainArrival
    let now: Date
    let prominence: TrainCardProminence

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let detail = train.lineDetail
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        HStack(spacing: 12) {
            LineColorBars(colors: train.lineColors)
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    eyebrow(secondary: detail.secondary, stacked: stacked)
                    Text(train.displayHeadsign)
                        .font(prominence == .next ? .title2.bold() : .headline)
                        .lineLimit(stacked ? 3 : 1)
                        .truncationMode(.tail)
                    lineText(primary: detail.primary, stacked: stacked)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if !stacked { Spacer(minLength: 8) }
                VStack(alignment: stacked ? .leading : .trailing, spacing: 2) {
                    Text(Format.countdown(train.secondsRemaining(at: now)))
                        .font(countdownFont)
                        .lineLimit(1)
                    Text("at \(Format.clock(train.arrival))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .fixedSize(horizontal: !stacked, vertical: false)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func eyebrow(secondary: String?, stacked: Bool) -> some View {
        Group {
            if let secondary {
                Text("\(prominence.title) · \(secondary)")
            } else {
                Text(prominence.title)
            }
        }
        .font(.caption.weight(.semibold))
        .textCase(.uppercase)
        .foregroundStyle(.secondary)
        .lineLimit(stacked ? 2 : 1)
        .truncationMode(.tail)
    }

    /// The route name, with "Delayed" appended in orange so a delayed train adds no extra line.
    @ViewBuilder
    private func lineText(primary: String, stacked: Bool) -> some View {
        if train.isDelayed {
            // The line name truncates first; the delay state stays fully readable.
            HStack(spacing: 4) {
                Text(primary)
                    .lineLimit(stacked ? 3 : 1)
                    .truncationMode(.tail)
                Text("·")
                    .layoutPriority(1)
                Text("Delayed")
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(2)
            }
        } else {
            Text(primary)
                .lineLimit(stacked ? 3 : 1)
                .truncationMode(.tail)
        }
    }

    private var countdownFont: Font {
        switch prominence {
        case .next: .system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit()
        case .following: .system(.title2, design: .rounded).weight(.semibold).monospacedDigit()
        }
    }
}

/// The following (smaller) train card.
struct TrainCard: View {
    typealias Prominence = TrainCardProminence

    let train: TrainArrival
    let now: Date
    let prominence: Prominence

    var body: some View {
        TrainInfo(train: train, now: now, prominence: prominence)
            .padding(prominence == .next ? 16 : 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(train.spokenDescription(prefix: prominence.title, at: now))
            .accessibilityIdentifier(prominence.identifier)
    }
}

/// Shown in the following-train slot when PATH reports only one upcoming train. Uses the same
/// three-line typography stack and padding as `TrainCard(prominence: .following)` so switching
/// between 1 and 2+ trains keeps Favorites stationary without any hidden reservation.
struct FollowingPlaceholderCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        HStack(spacing: 12) {
            LineColorBars(colors: [])
                .opacity(0.35)
            VStack(alignment: .leading, spacing: 2) {
                Text(TrainCardProminence.following.title)
                    .font(.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("No following train listed")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .lineLimit(stacked ? 3 : 1)
                    .truncationMode(.tail)
                Text("Only one train in PATH's feed right now")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(stacked ? 3 : 1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("following-train-placeholder")
    }
}

/// Native redacted placeholder row for the initial loading state, matching `TrainInfo`'s exact
/// typography stack so loading → trains transitions in place without moving Favorites.
struct LoadingTrainRow: View {
    let prominence: TrainCardProminence
    let showSpinner: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        HStack(spacing: 12) {
            LineColorBars(colors: [])
                .opacity(0.35)
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(prominence.title)
                        .font(.caption.weight(.semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text("33rd Street")
                        .font(prominence == .next ? .title2.bold() : .headline)
                        .lineLimit(1)
                        .redacted(reason: .placeholder)
                    Text("Journal Square–33rd St")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .redacted(reason: .placeholder)
                }
                if !stacked { Spacer(minLength: 8) }
                VStack(alignment: stacked ? .leading : .trailing, spacing: 2) {
                    Text("5m")
                        .font(prominence == .next
                            ? .system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit()
                            : .system(.title2, design: .rounded).weight(.semibold).monospacedDigit())
                        .lineLimit(1)
                        .redacted(reason: .placeholder)
                    Text("at 8:42 PM")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .redacted(reason: .placeholder)
                }
                .opacity(showSpinner ? 0 : 1)
                .fixedSize(horizontal: !stacked, vertical: false)
                .overlay(alignment: stacked ? .leading : .center) {
                    if showSpinner {
                        ProgressView()
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct ScheduledTrainCard: View {
    let destination: Station
    let departure: Date
    let now: Date

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        let remaining = departure.timeIntervalSince(now)
        VStack(alignment: .leading, spacing: 10) {
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Scheduled", systemImage: "clock")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(destination.name)
                        .font(.headline)
                }
                if !stacked { Spacer(minLength: 8) }
                VStack(alignment: stacked ? .leading : .trailing, spacing: 2) {
                    Text(Format.countdown(remaining))
                        .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                        .lineLimit(1)
                    Text("at \(Format.clock(departure))")
                        .font(.subheadline)
                }
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: !stacked, vertical: false)
            }
            Text("No real-time status reported")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Scheduled train to \(destination.name), \(Format.spokenCountdown(remaining)), at \(Format.clock(departure)). No real-time status reported.")
        .accessibilityIdentifier("next-train-scheduled")
    }
}

extension TrainArrival {
    var lineName: String { line?.displayName ?? "PATH" }

    var isDelayed: Bool {
        arrivalTimeMessage.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare("Delayed") == .orderedSame
    }

    /// "Next train to 33rd Street, Journal Square–33rd St line, arriving in 4 minutes, 12 seconds, at 8:42 PM".
    func spokenDescription(prefix: String, at now: Date) -> String {
        var parts = [
            "\(prefix) to \(headsign.isEmpty ? "unknown destination" : headsign)",
            "\(lineName) line",
            "arriving \(Format.spokenCountdown(secondsRemaining(at: now)))",
            "at \(Format.clock(arrival))",
        ]
        if isDelayed { parts.append("delayed") }
        return parts.joined(separator: ", ")
    }
}
