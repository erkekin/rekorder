import SwiftUI

struct RecordingsLibraryView: View {
    @ObservedObject var coordinator: RecordingCoordinator
    @ObservedObject var player: AudioPlayerManager
    @State private var searchText = ""
    @State private var renamingItem: RecordingItem?
    @State private var renameText = ""

    init(coordinator: RecordingCoordinator, player: AudioPlayerManager? = nil) {
        self.coordinator = coordinator
        self.player = player ?? AudioPlayerManager()
    }

    private var filteredRecordings: [RecordingItem] {
        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return coordinator.recordings
        }
        return coordinator.recordings.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
        }
    }

    private var groupedSections: [(title: String, items: [RecordingItem])] {
        var order: [String] = []
        var dict: [String: [RecordingItem]] = [:]

        for item in filteredRecordings {
            let key = item.dateSectionTitle
            if dict[key] == nil {
                order.append(key)
                dict[key] = []
            }
            dict[key]?.append(item)
        }
        return order.map { ($0, dict[$0] ?? []) }
    }

    var body: some View {
        VStack(spacing: 0) {
            if filteredRecordings.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(groupedSections, id: \.title) { section in
                        Section(section.title) {
                            ForEach(section.items) { item in
                                recordingRow(item)
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }

            if player.currentURL != nil {
                Divider()
                playbackBar
            }
        }
        .frame(minWidth: 500, minHeight: 380)
        .searchable(text: $searchText, prompt: "Search recordings")
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    Task { await coordinator.reloadRecordings() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
            }

            ToolbarItem(placement: .automatic) {
                Button {
                    coordinator.openOutputFolder()
                } label: {
                    Label("Open Folder", systemImage: "folder")
                }
            }
        }
        .onAppear {
            Task { await coordinator.reloadRecordings() }
        }
        .onDisappear {
            player.stop()
        }
        .alert("Rename Recording", isPresented: Binding(
            get: { renamingItem != nil },
            set: { if !$0 { renamingItem = nil } }
        )) {
            TextField("File name", text: $renameText)
            Button("Cancel", role: .cancel) { renamingItem = nil }
            Button("Rename") {
                if let item = renamingItem {
                    if player.currentURL == item.url { player.stop() }
                    coordinator.renameRecording(item, to: renameText)
                }
                renamingItem = nil
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "waveform")
                .font(.system(size: 36))
                .foregroundStyle(.tertiary)
            Text(searchText.isEmpty ? "No Recordings Yet" : "No Matching Recordings")
                .font(.headline)
                .foregroundStyle(.secondary)
            Text(searchText.isEmpty
                 ? "Start a recording from the menu bar to see it here."
                 : "Try a different search term.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func recordingRow(_ item: RecordingItem) -> some View {
        let isCurrent = player.currentURL == item.url
        let isPlayingThis = isCurrent && player.isPlaying

        return HStack(spacing: 12) {
            Button {
                player.togglePlay(url: item.url)
            } label: {
                Image(systemName: isPlayingThis ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(isCurrent ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(item.formattedTime)
                    Text("•")
                    Text(item.formattedDuration)
                    Text("•")
                    Text(item.formattedSize)
                    Text("•")
                    Text(item.url.pathExtension.uppercased())
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                coordinator.revealInFinder(item)
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.borderless)
            .help("Reveal in Finder")

            Menu {
                Button("Rename…") {
                    renamingItem = item
                    renameText = item.name
                }
                Button("Reveal in Finder") {
                    coordinator.revealInFinder(item)
                }
                Divider()
                Button("Move to Trash", role: .destructive) {
                    if player.currentURL == item.url { player.stop() }
                    coordinator.deleteRecording(item)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.vertical, 4)
    }

    private var playbackBar: some View {
        HStack(spacing: 12) {
            Button {
                if let url = player.currentURL {
                    player.togglePlay(url: url)
                }
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.bordered)
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(player.currentURL?.deletingPathExtension().lastPathComponent ?? "")
                    .font(.caption.weight(.medium))
                    .lineLimit(1)

                HStack(spacing: 8) {
                    Text(formatTime(player.currentTime))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)

                    Slider(
                        value: Binding(
                            get: { player.currentTime },
                            set: { player.seek(to: $0) }
                        ),
                        in: 0...max(player.duration, 0.1)
                    )
                    .controlSize(.small)

                    Text(formatTime(player.duration))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            Button {
                player.stop()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func formatTime(_ time: TimeInterval) -> String {
        let total = Int(time.rounded())
        let m = total / 60
        let s = total % 60
        return String(format: "%02d:%02d", m, s)
    }
}
