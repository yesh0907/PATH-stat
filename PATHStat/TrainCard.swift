import PATHKit
import SwiftUI

enum TrainCardProminence {
    case next
    case following

    var title: String { self == .next ? "Next train" : "Following train" }
    var identifier: String { self == .next ? "next-train" : "following-train" }

    var headsignFont: Font {
        self == .next ? .title2.bold() : .headline
    }

    var countdownFont: Font {
        switch self {
        case .next: .system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit()
        case .following: .system(.title2, design: .rounded).weight(.semibold).monospacedDigit()
        }
    }
}

extension View {
    /// Locks a single-line row to the exact natural 1-line height of `font`, so shrinking text
    /// with `minimumScaleFactor` or varying string metrics never alters header or card height.
    func fixedSingleLineHeight(_ font: Font, alignment: Alignment = .leading) -> some View {
        Text("Ag")
            .font(font)
            .lineLimit(1)
            .hidden()
            .accessibilityHidden(true)
            .frame(maxWidth: .infinity, alignment: alignment)
            .overlay(alignment: alignment) {
                self
            }
    }
}

/// The train information rows of a card: color bars, full-width eyebrow (plus any via qualifier),
/// headsign, line, and countdown. Uses fixed single-line rows so card height never changes across
/// trains or directions at standard, XXXL, or accessibility Dynamic Type sizes.
struct TrainInfo: View {
    let train: TrainArrival
    let now: Date
    let prominence: TrainCardProminence

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let detail = train.lineDetail
        HStack(spacing: 12) {
            LineColorBars(colors: train.lineColors)
            VStack(alignment: .leading, spacing: 2) {
                eyebrow(secondary: detail.secondary)
                    .fixedSingleLineHeight(.caption.weight(.semibold))
                if stacked {
                    Text(train.displayHeadsign)
                        .font(prominence.headsignFont)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .truncationMode(.tail)
                        .fixedSingleLineHeight(prominence.headsignFont)
                    lineText(primary: detail.primary, minScale: 0.55)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSingleLineHeight(.subheadline)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(Format.countdown(train.secondsRemaining(at: now)))
                            .font(prominence.countdownFont)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                        Text("at \(Format.clock(train.arrival))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                    }
                    .fixedSingleLineHeight(prominence.countdownFont)
                    .padding(.top, 2)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(train.displayHeadsign)
                            .font(prominence.headsignFont)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .truncationMode(.tail)
                        Spacer(minLength: 8)
                        Text(Format.countdown(train.secondsRemaining(at: now)))
                            .font(prominence.countdownFont)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .fixedSingleLineHeight(prominence.countdownFont)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        lineText(primary: detail.primary, minScale: 0.75)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Text("at \(Format.clock(train.arrival))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .fixedSingleLineHeight(.subheadline)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Spans the full card width beside the line color bars so "VIA HOBOKEN" stays visible even
    /// at XXXL and keeps the exact same 1-line height across directions at accessibility sizes.
    /// A timetable train swaps "Following train" for a clock + "Following · Scheduled".
    @ViewBuilder
    private func eyebrow(secondary: String?) -> some View {
        HStack(spacing: 4) {
            if train.isScheduled {
                Image(systemName: "clock")
                    .accessibilityHidden(true)
            }
            Text(train.isScheduled ? "Following · Scheduled" : prominence.title)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .truncationMode(.tail)
            if let secondary {
                Text("·")
                    .layoutPriority(1)
                Text(secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(2)
            }
        }
        .font(.caption.weight(.semibold))
        .textCase(.uppercase)
        .foregroundStyle(.secondary)
    }

    /// The route name, with "Delayed" appended in orange so a delayed train adds no extra line.
    @ViewBuilder
    private func lineText(primary: String, minScale: CGFloat) -> some View {
        if train.isDelayed {
            // The line name shrinks/truncates first; the delay state stays fully readable.
            HStack(spacing: 4) {
                Text(primary)
                    .lineLimit(1)
                    .minimumScaleFactor(minScale)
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
                .lineLimit(1)
                .minimumScaleFactor(minScale)
                .truncationMode(.tail)
        }
    }
}

/// The following (smaller) train card. A scheduled (timetable) train keeps the exact card shape
/// and is identified as `following-train-scheduled`.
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
            .accessibilityLabel(train.spokenDescription(prefix: train.isScheduled ? "Following train, scheduled" : prominence.title, at: now))
            .accessibilityIdentifier(train.isScheduled ? "following-train-scheduled" : prominence.identifier)
    }
}

/// Shown in the following-train slot when PATH reports only one upcoming train. Uses the exact
/// same row stack and single-line font heights as `TrainCard(prominence: .following)` so the
/// following slot never changes height at standard, XXXL, or accessibility Dynamic Type sizes.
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
                    .minimumScaleFactor(0.65)
                    .fixedSingleLineHeight(.caption.weight(.semibold))
                if stacked {
                    Text("No following train listed")
                        .font(TrainCardProminence.following.headsignFont)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .truncationMode(.tail)
                        .fixedSingleLineHeight(TrainCardProminence.following.headsignFont)
                    Text("Only one train in PATH's feed right now")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .truncationMode(.tail)
                        .fixedSingleLineHeight(.subheadline)
                    Text("—")
                        .font(TrainCardProminence.following.countdownFont)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .accessibilityHidden(true)
                        .fixedSingleLineHeight(TrainCardProminence.following.countdownFont)
                        .padding(.top, 2)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("No following train listed")
                            .font(TrainCardProminence.following.headsignFont)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .truncationMode(.tail)
                        Spacer(minLength: 8)
                        Text("—")
                            .font(TrainCardProminence.following.countdownFont)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .accessibilityHidden(true)
                    }
                    .fixedSingleLineHeight(TrainCardProminence.following.countdownFont)
                    Text("Only one train in PATH's feed right now")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .truncationMode(.tail)
                        .fixedSingleLineHeight(.subheadline)
                }
            }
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
/// row stack so loading → trains fills in place without moving cards.
struct LoadingTrainRow: View {
    let prominence: TrainCardProminence
    let showSpinner: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        HStack(spacing: 12) {
            LineColorBars(colors: [])
                .opacity(0.35)
            VStack(alignment: .leading, spacing: 2) {
                Text(prominence.title)
                    .font(.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .fixedSingleLineHeight(.caption.weight(.semibold))
                if stacked {
                    Text("33rd Street")
                        .font(prominence.headsignFont)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .redacted(reason: .placeholder)
                        .fixedSingleLineHeight(prominence.headsignFont)
                    Text("Journal Square–33rd St")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .redacted(reason: .placeholder)
                        .fixedSingleLineHeight(.subheadline)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("5m")
                            .font(prominence.countdownFont)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                            .redacted(reason: .placeholder)
                        Text("at 8:42 PM")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                            .redacted(reason: .placeholder)
                    }
                    .opacity(showSpinner ? 0 : 1)
                    .overlay(alignment: .leading) {
                        if showSpinner { ProgressView() }
                    }
                    .fixedSingleLineHeight(prominence.countdownFont)
                    .padding(.top, 2)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("33rd Street")
                            .font(prominence.headsignFont)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .redacted(reason: .placeholder)
                        Spacer(minLength: 8)
                        Text("5m")
                            .font(prominence.countdownFont)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .redacted(reason: .placeholder)
                            .opacity(showSpinner ? 0 : 1)
                            .overlay {
                                if showSpinner { ProgressView() }
                            }
                    }
                    .fixedSingleLineHeight(prominence.countdownFont)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Journal Square–33rd St")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .redacted(reason: .placeholder)
                        Spacer(minLength: 8)
                        Text("at 8:42 PM")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .redacted(reason: .placeholder)
                            .opacity(showSpinner ? 0 : 1)
                    }
                    .fixedSingleLineHeight(.subheadline)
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
            line == nil && isScheduled ? "PATH" : "\(lineName) line",
            "\(isScheduled ? "departing" : "arriving") \(Format.spokenCountdown(secondsRemaining(at: now)))",
            "at \(Format.clock(arrival))",
        ]
        if isDelayed { parts.append("delayed") }
        return parts.joined(separator: ", ")
    }
}
