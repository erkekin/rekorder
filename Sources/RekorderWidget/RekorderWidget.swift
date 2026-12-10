import AppIntents
import AppKit
import RekorderCore
import SwiftUI
import WidgetKit

struct RekorderWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct RekorderTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> RekorderWidgetEntry {
        RekorderWidgetEntry(
            date: Date(),
            snapshot: WidgetSnapshot(
                state: .idle,
                recordSystemAudio: true,
                recordMicrophone: true,
                recentRecordings: [
                    WidgetRecordingSummary(
                        name: "Recording 2026-12-06 at 09.30.00",
                        path: "/Users/me/Music/Rekorder/Recording.m4a",
                        duration: 184,
                        createdAt: Date()
                    )
                ]
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (RekorderWidgetEntry) -> Void) {
        let snapshot = context.isPreview ? placeholder(in: context).snapshot : WidgetStateStore.load()
        completion(RekorderWidgetEntry(date: Date(), snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RekorderWidgetEntry>) -> Void) {
        let snapshot = WidgetStateStore.load()
        let entry = RekorderWidgetEntry(date: Date(), snapshot: snapshot)
        // Host app triggers reloadTimelines(ofKind:) on every state transition;
        // periodic refresh keeps relative dates fresh while idle.
        let nextRefresh = Date().addingTimeInterval(15 * 60)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

struct RekorderWidgetActionIntent: AppIntent {
    static var title: LocalizedStringResource = "Control Rekorder"
    static var description = IntentDescription("Start, stop, pause, or open Rekorder.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Action")
    var action: String

    init() {
        self.action = "toggle"
    }

    init(action: String) {
        self.action = action
    }

    func perform() async throws -> some IntentResult {
        if let url = URL(string: "rekorder://\(action)") {
            _ = await MainActor.run {
                NSWorkspace.shared.open(url)
            }
        }
        return .result()
    }
}

struct RekorderWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: RekorderWidgetEntry

    var body: some View {
        Group {
            switch family {
            case .systemMedium:
                mediumView
            default:
                smallView
            }
        }
        .widgetURL(URL(string: "rekorder://open"))
        .containerBackground(for: .widget) {
            ZStack {
                Rectangle().fill(.thinMaterial)
                if entry.snapshot.state == .recording {
                    LinearGradient(
                        colors: [Color.red.opacity(0.24), Color.clear],
                        startPoint: .topTrailing,
                        endPoint: .bottomLeading
                    )
                } else if isShowingPlayback {
                    LinearGradient(
                        colors: [Color.blue.opacity(0.22), Color.clear],
                        startPoint: .topTrailing,
                        endPoint: .bottomLeading
                    )
                }
            }
        }
    }

    // MARK: - Small Widget

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerRow

            Spacer(minLength: 6)

            timerOrStatusBlock

            Spacer(minLength: 8)

            transportButtons
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: - Medium Widget

    private var mediumView: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                headerRow
                Spacer(minLength: 6)
                timerOrStatusBlock
                Spacer(minLength: 8)
                transportButtons
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(width: 1)
                .padding(.vertical, 2)

            recentRecordingsColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Components

    private var headerRow: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusDotColor)
                .frame(width: 8, height: 8)
                .widgetAccentable()

            Text(statusTitle)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 2)

            HStack(spacing: 4) {
                Image(systemName: "speaker.wave.2.fill")
                    .opacity(entry.snapshot.recordSystemAudio ? 0.9 : 0.25)
                Image(systemName: "mic.fill")
                    .opacity(entry.snapshot.recordMicrophone ? 0.9 : 0.25)
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var timerOrStatusBlock: some View {
        let snapshot = entry.snapshot
        VStack(alignment: .leading, spacing: 2) {
            if snapshot.state == .recording, let origin = snapshot.timerOriginDate {
                Text(origin, style: .timer)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            } else if snapshot.state == .paused {
                Text(formatDuration(snapshot.elapsedTime))
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            } else if let playingName = snapshot.playingRecordingName {
                Text(playingName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
            } else {
                Text("00:00")
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if let meeting = snapshot.activeMeeting, !isShowingPlayback {
                Label(meeting, systemImage: "video.fill")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            } else if isShowingPlayback {
                Text(snapshot.isPlayingAudio ? "Playing audio" : "Playback paused")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.blue)
                    .lineLimit(1)
            } else {
                Text(sourceSummary)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var transportButtons: some View {
        let isIdle = entry.snapshot.state == .idle
        let isPaused = entry.snapshot.state == .paused

        if isShowingPlayback {
            HStack(spacing: 6) {
                Button(intent: RekorderWidgetActionIntent(action: "stop-playback")) {
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(.white)
                            .frame(width: 8, height: 8)
                        Text("Stop")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(Color(red: 0.0, green: 0.48, blue: 1.0), in: Capsule())
                }
                .buttonStyle(.plain)

                Button(intent: RekorderWidgetActionIntent(action: "toggle-playback")) {
                    Image(systemName: entry.snapshot.isPlayingAudio ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 30, height: 30)
                        .background(Color.primary.opacity(0.14), in: Circle())
                }
                .buttonStyle(.plain)
            }
        } else {
            HStack(spacing: 6) {
                Button(intent: RekorderWidgetActionIntent(action: "toggle")) {
                    HStack(spacing: 5) {
                        if isIdle {
                            Circle()
                                .fill(.white)
                                .frame(width: 7, height: 7)
                            Text("Record")
                                .font(.system(size: 12, weight: .semibold))
                        } else {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(.white)
                                .frame(width: 8, height: 8)
                            Text("Stop")
                                .font(.system(size: 12, weight: .semibold))
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(
                        isIdle
                            ? Color(red: 0.95, green: 0.24, blue: 0.23)
                            : Color(red: 0.85, green: 0.16, blue: 0.18),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)

                if !isIdle {
                    Button(intent: RekorderWidgetActionIntent(action: "pause")) {
                        Image(systemName: isPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 30, height: 30)
                            .background(Color.primary.opacity(0.14), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var recentRecordingsColumn: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Recent")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Link(destination: URL(string: "rekorder://recordings")!) {
                    Image(systemName: "waveform.and.magnifyingglass")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            if entry.snapshot.recentRecordings.isEmpty {
                Spacer(minLength: 4)
                Text("No recordings yet")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                Spacer()
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(entry.snapshot.recentRecordings.prefix(3)) { item in
                        Link(destination: URL(string: "rekorder://recordings")!) {
                            HStack(spacing: 6) {
                                Image(systemName: "waveform")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Text(shortRecordingName(item))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 2)
                                Text(formatDuration(item.duration))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Formatting Helpers

    private var isShowingPlayback: Bool {
        entry.snapshot.state == .idle && entry.snapshot.playingRecordingName != nil
    }

    private var statusDotColor: Color {
        switch entry.snapshot.state {
        case .idle: return isShowingPlayback ? .blue : .green
        case .recording: return .red
        case .paused: return .orange
        }
    }

    private var statusTitle: String {
        switch entry.snapshot.state {
        case .idle: return isShowingPlayback ? (entry.snapshot.isPlayingAudio ? "Playing" : "Paused") : "Rekorder"
        case .recording: return "Recording"
        case .paused: return "Paused"
        }
    }

    private var sourceSummary: String {
        switch (entry.snapshot.recordSystemAudio, entry.snapshot.recordMicrophone) {
        case (true, true): return "System + Mic"
        case (true, false): return "System Audio"
        case (false, true): return "Microphone"
        case (false, false): return "No Source"
        }
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    private func shortRecordingName(_ item: WidgetRecordingSummary) -> String {
        if item.name.hasPrefix("Recording ") {
            let formatter = DateFormatter()
            if Calendar.current.isDateInToday(item.createdAt) {
                formatter.dateFormat = "'Today' HH:mm"
            } else {
                formatter.dateFormat = "d MMM, HH:mm"
            }
            return formatter.string(from: item.createdAt)
        }
        return item.name
    }
}

struct RekorderWidget: Widget {
    let kind = WidgetStateStore.widgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: RekorderTimelineProvider()) { entry in
            RekorderWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Rekorder")
        .description("Start or stop audio recording and view recent captures right from your desktop.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct RekorderWidgetBundle: WidgetBundle {
    var body: some Widget {
        RekorderWidget()
    }
}
