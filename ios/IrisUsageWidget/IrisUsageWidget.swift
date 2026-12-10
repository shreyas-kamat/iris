// The home-screen usage widget: the snapshot the app writes (`lib/data/usage/widget_snapshot.dart`) through
// home_widget into the App Group, key `iris.usage.snapshot`, version 1. Every text arrives written; this only hides a
// run-out time that has passed and colours the "as of" stamp once the snapshot is an hour old, the same rules as the
// Android widget (`UsageWidget.kt`). The snapshot holds provider names, window labels, percentages and times only.
//
// Not compiled yet: see `docs/superpowers/plans/ios-deferred.md`, I6.

import SwiftUI
import WidgetKit

private let appGroup = "group.com.iflotech.iris"
private let snapshotKey = "iris.usage.snapshot"
private let staleAfter: TimeInterval = 3600

/// From 85% used the bar turns the needs-you hue, as on the home strip.
private let warnFraction = 0.85

// MARK: - Snapshot (v1 JSON)

struct UsageSnapshot: Decodable {
    let v: Int
    let asOf: Int64
    let asOfText: String
    let entries: [UsageEntryData]

    enum CodingKeys: String, CodingKey {
        case v
        case asOf = "as_of"
        case asOfText = "as_of_text"
        case entries
    }

    var asOfDate: Date { Date(timeIntervalSince1970: TimeInterval(asOf) / 1000) }

    /// Nil for no snapshot, another version, a damaged one, or one with nothing to show.
    static func load() -> UsageSnapshot? {
        guard let stored = UserDefaults(suiteName: appGroup)?.string(forKey: snapshotKey),
              let data = stored.data(using: .utf8),
              let snapshot = try? JSONDecoder().decode(UsageSnapshot.self, from: data),
              snapshot.v == 1,
              !snapshot.entries.isEmpty
        else { return nil }
        return snapshot
    }
}

struct UsageEntryData: Decodable {
    let name: String
    let window: String
    let fraction: Double
    let usedText: String
    let resetsText: String
    let runsOutAt: Int64?
    let runsOutText: String?

    enum CodingKeys: String, CodingKey {
        case name, window, fraction
        case usedText = "used_text"
        case resetsText = "resets_text"
        case runsOutAt = "runs_out_at"
        case runsOutText = "runs_out_text"
    }

    /// The run-out line while it is still ahead of [now]: never "runs out ~2:50" at 4:00.
    func runsOut(at now: Date) -> String? {
        guard let text = runsOutText, let at = runsOutAt,
              Date(timeIntervalSince1970: TimeInterval(at) / 1000) > now
        else { return nil }
        return text
    }
}

// MARK: - Timeline

struct UsageTimelineEntry: TimelineEntry {
    let date: Date
    let snapshot: UsageSnapshot?
}

struct UsageTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> UsageTimelineEntry {
        UsageTimelineEntry(date: Date(), snapshot: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (UsageTimelineEntry) -> Void) {
        completion(UsageTimelineEntry(date: Date(), snapshot: UsageSnapshot.load()))
    }

    /// One entry now; WidgetKit asks again in 30 minutes, so the stale colour and a passed run-out time show without a
    /// new snapshot. The app reloads the timeline whenever it writes one.
    func getTimeline(in context: Context, completion: @escaping (Timeline<UsageTimelineEntry>) -> Void) {
        let now = Date()
        let entry = UsageTimelineEntry(date: now, snapshot: UsageSnapshot.load())
        completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(30 * 60))))
    }
}

// MARK: - Colours (the Iris palette, aperture skin)

private extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

private struct Palette {
    let surface: Color
    let track: Color
    let ink: Color
    let inkMuted: Color
    let accent: Color
    let warning: Color
    let failure: Color

    static func of(_ scheme: ColorScheme) -> Palette {
        scheme == .dark
            ? Palette(
                surface: Color(hex: 0x13131A), track: Color(hex: 0x242430), ink: Color(hex: 0xECEBF2),
                inkMuted: Color(hex: 0xA9A7B8), accent: Color(hex: 0xC9C3FF), warning: Color(hex: 0xFF8A5C),
                failure: Color(hex: 0xFF6B6B)
            )
            : Palette(
                surface: Color(hex: 0xFCFBFF), track: Color(hex: 0xDFDEEA), ink: Color(hex: 0x1E1C2A),
                inkMuted: Color(hex: 0x5C5A68), accent: Color(hex: 0x7954C2), warning: Color(hex: 0xC2501C),
                failure: Color(hex: 0xD23A3A)
            )
    }
}

// MARK: - Views

private struct UsageBar: View {
    let fraction: Double
    let palette: Palette

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(palette.track)
                Capsule()
                    .fill(fraction >= warnFraction ? palette.warning : palette.accent)
                    .frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

private struct EntryView: View {
    let entry: UsageEntryData
    let now: Date
    let palette: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.name).font(.system(size: 14, weight: .semibold)).foregroundColor(palette.ink).lineLimit(1)
            Text(entry.window).font(.system(size: 12)).foregroundColor(palette.inkMuted).lineLimit(1)
            UsageBar(fraction: entry.fraction, palette: palette).padding(.vertical, 4)
            Text(entry.usedText).font(.system(size: 13)).foregroundColor(palette.ink).lineLimit(1)
            if !entry.resetsText.isEmpty {
                Text(entry.resetsText).font(.system(size: 12)).foregroundColor(palette.inkMuted).lineLimit(1)
            }
            if let runsOut = entry.runsOut(at: now) {
                Text(runsOut).font(.system(size: 12)).foregroundColor(palette.warning).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct IrisUsageWidgetView: View {
    let entry: UsageTimelineEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Palette.of(scheme)
        content(palette)
            .padding(12)
            .widgetBackground(palette.surface)
    }

    @ViewBuilder
    private func content(_ palette: Palette) -> some View {
        if let snapshot = entry.snapshot {
            let shown = Array(snapshot.entries.prefix(family == .systemMedium ? 2 : 1))
            let stale = entry.date.timeIntervalSince(snapshot.asOfDate) > staleAfter
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, item in
                        EntryView(entry: item, now: entry.date, palette: palette)
                    }
                    if family == .systemMedium && shown.count == 1 {
                        // Main only: the second column stays empty.
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
                Spacer(minLength: 0)
                Text(snapshot.asOfText)
                    .font(.system(size: 11))
                    .foregroundColor(stale ? palette.failure : palette.inkMuted)
                    .lineLimit(1)
            }
        } else {
            Text("Open Iris to load usage")
                .font(.system(size: 13))
                .foregroundColor(palette.inkMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private extension View {
    /// iOS 17 draws the widget's background itself and asks for it here; earlier versions take a plain background.
    @ViewBuilder
    func widgetBackground(_ color: Color) -> some View {
        if #available(iOS 17.0, *) {
            containerBackground(for: .widget) { color }
        } else {
            background(color)
        }
    }
}

// MARK: - Widget

struct IrisUsageWidget: Widget {
    /// What the app's `HomeWidgetSink` reloads (`HomeWidget.updateWidget(iOSName:)`).
    let kind = "IrisUsageWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: UsageTimelineProvider()) { entry in
            // No widgetURL: a tap opens the app.
            IrisUsageWidgetView(entry: entry)
        }
        .configurationDisplayName("Iris usage")
        .description("How much of your providers' usage is left.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
