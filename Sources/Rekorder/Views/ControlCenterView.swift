import SwiftUI
import AppKit

struct ControlCenterView: View {
    @ObservedObject var coordinator: RecordingCoordinator
    @ObservedObject var settings: RecordingSettings
    @ObservedObject var deviceMonitor: AudioDeviceMonitor
    @ObservedObject var meetingDetector: MeetingDetector
    @ObservedObject var audioPlayer: AudioPlayerManager

    let onOpenRecordings: () -> Void
    let onOpenSettings: () -> Void
    let onQuit: () -> Void

    private let panelWidth: CGFloat = 356

    var body: some View {
        LiquidGlassContainer(spacing: 10) {
            VStack(spacing: 10) {
                topGridRow
                meetingsAndActionsRow
                levelsCard
                optionsCard
                if audioPlayer.currentURL != nil {
                    nowPlayingCard
                }
                if let error = coordinator.errorMessage {
                    errorCard(error)
                }
                bottomPillsRow
            }
            .padding(12)
            .frame(width: panelWidth)
        }
        .background(Color.clear)
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Row 1: Top 2-Column Grid (System Audio + Mic pills | Transport square)

    private var topGridRow: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 10) {
                systemAudioPill
                microphonePill
            }
            .frame(maxWidth: .infinity)

            transportCard
                .frame(width: 140, height: 138)
        }
    }

    private var systemAudioPill: some View {
        let output = deviceMonitor.defaultOutputDevice
        let isOn = settings.recordSystemAudio
        let iconName: String = {
            if output?.isAirPods == true { return "airpodspro" }
            if output?.isBluetooth == true { return "headphones" }
            return "speaker.wave.2.fill"
        }()

        return Button {
            guard coordinator.state == .idle else { return }
            settings.recordSystemAudio.toggle()
        } label: {
            HStack(spacing: 10) {
                iconBadge(
                    systemImage: iconName,
                    isActive: isOn,
                    activeTint: Color(red: 0.0, green: 0.48, blue: 1.0)
                )

                VStack(alignment: .leading, spacing: 1) {
                    Text("System Audio")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(isOn ? (output?.name ?? "System Output") : "Off")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .frame(minWidth: 0, idealWidth: 180, maxWidth: .infinity, minHeight: 54, maxHeight: 54, alignment: .leading)
        }
        .controlCenterGlassButton(shape: .capsule, interactive: coordinator.state == .idle)
        .disabled(coordinator.state != .idle)
        .opacity(coordinator.state != .idle ? 0.52 : 1.0)
        .help(coordinator.state != .idle ? "Stop recording to change sources" : (isOn ? "Disable System Audio capture" : "Enable System Audio capture"))
    }

    private var microphonePill: some View {
        let isOn = settings.recordMicrophone

        return Button {
            guard coordinator.state == .idle else { return }
            settings.recordMicrophone.toggle()
        } label: {
            HStack(spacing: 10) {
                iconBadge(
                    systemImage: isOn ? "mic.fill" : "mic.slash.fill",
                    isActive: isOn,
                    activeTint: Color(red: 0.0, green: 0.48, blue: 1.0)
                )

                VStack(alignment: .leading, spacing: 1) {
                    Text("Microphone")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(isOn ? activeMicShortName : "Off")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .frame(minWidth: 0, idealWidth: 180, maxWidth: .infinity, minHeight: 54, maxHeight: 54, alignment: .leading)
        }
        .controlCenterGlassButton(shape: .capsule, interactive: coordinator.state == .idle)
        .disabled(coordinator.state != .idle)
        .opacity(coordinator.state != .idle ? 0.52 : 1.0)
        .help(coordinator.state != .idle ? "Stop recording to change sources" : (isOn ? "Disable Microphone capture" : "Enable Microphone capture"))
    }

    private var transportCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 7, height: 7)
                Text(statusLabel)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(coordinator.state == .recording ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 2)
                Text(settings.format.rawValue.uppercased())
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.1), in: Capsule())
            }

            Spacer(minLength: 4)

            Text(coordinator.formattedElapsedTime)
                .font(.system(size: 27, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(coordinator.state == .idle ? .secondary : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Text("\(Int(settings.sampleRate / 1000)) kHz\(settings.recordSystemAudio && settings.recordMicrophone && settings.trackMode == .separate ? " · 2 tracks" : "")")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                Button {
                    coordinator.toggleRecording()
                } label: {
                    HStack(spacing: 5) {
                        if coordinator.state == .idle {
                            Circle()
                                .fill(.white)
                                .frame(width: 8, height: 8)
                            Text("Rec")
                                .font(.system(size: 12, weight: .semibold))
                        } else {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(.white)
                                .frame(width: 9, height: 9)
                            Text("Stop")
                                .font(.system(size: 12, weight: .semibold))
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .background(
                        coordinator.state == .idle
                            ? Color(red: 0.95, green: 0.24, blue: 0.23)
                            : Color(red: 0.85, green: 0.16, blue: 0.18),
                        in: Capsule()
                    )
                    .drawingGroup()
                }
                .buttonStyle(ControlCenterBounceButtonStyle())
                .disabled(coordinator.state == .idle && !coordinator.canStartRecording)
                .opacity(coordinator.state == .idle && !coordinator.canStartRecording ? 0.45 : 1.0)
                .keyboardShortcut("r", modifiers: [.command])

                if coordinator.state != .idle {
                    Button {
                        coordinator.togglePause()
                    } label: {
                        Image(systemName: coordinator.state == .paused ? "play.fill" : "pause.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 32, height: 32)
                            .background(Color.primary.opacity(0.14), in: Circle())
                    }
                    .buttonStyle(ControlCenterBounceButtonStyle())
                    .help(coordinator.state == .paused ? "Resume Recording" : "Pause Recording")
                } else if let lastURL = coordinator.lastSavedURL {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([lastURL])
                    } label: {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                            .frame(width: 32, height: 32)
                            .background(Color.primary.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(ControlCenterBounceButtonStyle())
                    .help("Show Last Recording in Finder")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .liquidGlass(
            in: RoundedRectangle(cornerRadius: 28, style: .continuous),
            tint: coordinator.state == .recording ? Color(red: 0.42, green: 0.06, blue: 0.08).opacity(0.55) : nil
        )
    }

    // MARK: - Row 2: Meetings Pill + Recordings & Settings Circles

    private var meetingsAndActionsRow: some View {
        HStack(spacing: 10) {
            meetingsPill

            Button(action: onOpenRecordings) {
                Image(systemName: "waveform.and.magnifyingglass")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 48, height: 48)
            }
            .controlCenterGlassButton(shape: .circle)
            .help("Recordings Manager")

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 48, height: 48)
            }
            .controlCenterGlassButton(shape: .circle)
            .help("Settings")
        }
    }

    private var meetingsPill: some View {
        let isOn = settings.autoDetectMeetings
        let hasActiveMeeting = meetingDetector.activeMeeting != nil

        return Button {
            settings.autoDetectMeetings.toggle()
        } label: {
            HStack(spacing: 10) {
                iconBadge(
                    systemImage: hasActiveMeeting ? "video.fill" : "person.2.wave.2.fill",
                    isActive: isOn,
                    activeTint: hasActiveMeeting
                        ? Color(red: 1.0, green: 0.58, blue: 0.0)
                        : Color(red: 0.35, green: 0.34, blue: 0.84)
                )

                VStack(alignment: .leading, spacing: 1) {
                    Text("Meetings")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(meetingsSubtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(hasActiveMeeting ? .orange : .secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .frame(minWidth: 0, idealWidth: 190, maxWidth: .infinity, minHeight: 50, maxHeight: 50, alignment: .leading)
        }
        .controlCenterGlassButton(shape: .capsule)
        .help(meetingClientsTooltip)
    }

    // MARK: - Row 3: Audio Levels Pill (Display/Sound-style horizontal bars)

    private var levelsCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Levels")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer()
                if coordinator.state == .recording {
                    Text("LIVE")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.red.opacity(0.16), in: Capsule())
                } else if deviceMonitor.defaultOutputDevice?.isBluetooth == true {
                    Text("Bluetooth Tap")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            GlassLevelBar(
                systemImage: "speaker.wave.2.fill",
                label: "System",
                level: coordinator.systemLevel,
                isEnabled: settings.recordSystemAudio,
                accentColor: .white
            )

            GlassLevelBar(
                systemImage: "mic.fill",
                label: "Mic",
                level: coordinator.micLevel,
                isEnabled: settings.recordMicrophone,
                accentColor: .white
            )
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    // MARK: - Row 4: Input & Track Options Pill

    private var optionsCard: some View {
        let isIdle = coordinator.state == .idle
        let micEnabled = isIdle && settings.recordMicrophone
        let bothEnabled = isIdle && settings.recordSystemAudio && settings.recordMicrophone

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text("Mic Input")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Menu {
                    Button {
                        settings.selectedMicUID = ""
                    } label: {
                        if settings.selectedMicUID.isEmpty {
                            Label(autoMicLabel, systemImage: "checkmark")
                        } else {
                            Text(autoMicLabel)
                        }
                    }
                    Divider()
                    ForEach(deviceMonitor.inputDevices) { device in
                        let title = device.isBluetooth ? "\(device.name) (Bluetooth)" : device.name
                        Button {
                            settings.selectedMicUID = device.uid
                        } label: {
                            if settings.selectedMicUID == device.uid {
                                Label(title, systemImage: "checkmark")
                            } else {
                                Text(title)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(selectedMicMenuTitle)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.10), in: Capsule())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(coordinator.state != .idle || !micEnabled)
            }
            .opacity(micEnabled ? 1.0 : 0.42)

            if coordinator.isAirPodsQualityWarningActive {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(.blue)
                        .font(.system(size: 11))
                    Text("AirPods mic uses hands-free quality. Pick MacBook Mic for stereo playback.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 8) {
                Text("Track Output")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Menu {
                    ForEach(TrackMode.allCases) { mode in
                        Button {
                            settings.trackMode = mode
                        } label: {
                            if settings.trackMode == mode {
                                Label(mode.displayName, systemImage: "checkmark")
                            } else {
                                Text(mode.displayName)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(settings.trackMode.displayName)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.10), in: Capsule())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(coordinator.state != .idle || !bothEnabled)
            }
            .opacity(bothEnabled ? 1.0 : 0.42)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    // MARK: - Now Playing Pill (shown while playing a recording)

    @ViewBuilder
    private var nowPlayingCard: some View {
        if let url = audioPlayer.currentURL {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 32, height: 32)
                    Image(systemName: audioPlayer.isPlaying ? "waveform" : "pause.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(red: 0.0, green: 0.48, blue: 1.0))
                }
                .frame(width: 32, height: 32)
                .drawingGroup()

                VStack(alignment: .leading, spacing: 1) {
                    Text(url.deletingPathExtension().lastPathComponent)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("\(formatPlaybackTime(audioPlayer.currentTime)) / \(formatPlaybackTime(audioPlayer.duration))")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 4)

                Button {
                    audioPlayer.togglePlay(url: url)
                } label: {
                    Image(systemName: audioPlayer.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Color.white.opacity(0.16), in: Circle())
                        .drawingGroup()
                }
                .buttonStyle(ControlCenterBounceButtonStyle())
                .help(audioPlayer.isPlaying ? "Pause Playback" : "Resume Playback")

                Button {
                    audioPlayer.stop()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Color.white.opacity(0.16), in: Circle())
                        .drawingGroup()
                }
                .buttonStyle(ControlCenterBounceButtonStyle())
                .help("Stop Playback")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .liquidGlass(in: Capsule())
        }
    }

    private func formatPlaybackTime(_ time: TimeInterval) -> String {
        let total = max(0, Int(time))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    // MARK: - Error Pill

    private func errorCard(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13))
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button {
                coordinator.errorMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .liquidGlass(
            in: RoundedRectangle(cornerRadius: 20, style: .continuous),
            tint: .orange.opacity(0.2)
        )
    }

    // MARK: - Row 5: Bottom Centered Capsules (like "Edit Controls")

    private var bottomPillsRow: some View {
        HStack(spacing: 8) {
            Button {
                coordinator.openOutputFolder()
            } label: {
                Label("Open Folder", systemImage: "folder")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.9))
                    .padding(.horizontal, 6)
                    .frame(height: 22)
            }
            .controlCenterGlassButton(shape: .capsule)

            Button(action: onQuit) {
                Text("Quit")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.9))
                    .padding(.horizontal, 6)
                    .frame(height: 22)
            }
            .controlCenterGlassButton(shape: .capsule)
            .keyboardShortcut("q")
        }
        .padding(.top, 2)
    }

    // MARK: - Shared Components & Helpers

    private func iconBadge(systemImage: String, isActive: Bool, activeTint: Color) -> some View {
        ZStack {
            Circle()
                .fill(isActive ? Color.white : Color.white.opacity(0.16))
                .frame(width: 36, height: 36)

            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isActive ? activeTint : Color.white.opacity(0.85))
        }
        .frame(width: 36, height: 36)
        .drawingGroup()
    }

    private var statusDotColor: Color {
        switch coordinator.state {
        case .idle: return .green
        case .recording: return .red
        case .paused: return .orange
        }
    }

    private var statusLabel: String {
        switch coordinator.state {
        case .idle: return "Ready"
        case .recording: return "Recording"
        case .paused: return "Paused"
        }
    }

    private var activeMicShortName: String {
        if !settings.selectedMicUID.isEmpty,
           let match = deviceMonitor.inputDevices.first(where: { $0.uid == settings.selectedMicUID }) {
            return match.name
        }
        if let recommended = deviceMonitor.recommendedMic(
            selectedUID: "",
            preferNonBluetoothWhenOnBluetoothOutput: settings.preferNonBluetoothMicForAirPods
        ) {
            return recommended.name
        }
        return "Default Mic"
    }

    private var autoMicLabel: String {
        if let recommended = deviceMonitor.recommendedMic(
            selectedUID: "",
            preferNonBluetoothWhenOnBluetoothOutput: settings.preferNonBluetoothMicForAirPods
        ) {
            return "Auto (\(recommended.name))"
        }
        return "Auto (Default Mic)"
    }

    private var selectedMicMenuTitle: String {
        if settings.selectedMicUID.isEmpty {
            return autoMicLabel
        }
        if let device = deviceMonitor.inputDevices.first(where: { $0.uid == settings.selectedMicUID }) {
            return device.name
        }
        return autoMicLabel
    }

    private var meetingsSubtitle: String {
        if let meeting = meetingDetector.activeMeeting {
            return meeting.appName
        }
        let clients = meetingDetector.micClients
        if !clients.isEmpty {
            var seen = Set<String>()
            let names = clients.map(\.name).filter { seen.insert($0).inserted }
            return "Mic: " + names.joined(separator: ", ")
        }
        return settings.autoDetectMeetings ? "Watching" : "Off"
    }

    private var meetingClientsTooltip: String {
        let clients = meetingDetector.micClients
        if clients.isEmpty {
            return settings.autoDetectMeetings
                ? "Click to pause automatic meeting detection"
                : "Click to enable automatic meeting detection"
        }
        return "Mic in use by:\n" + clients.map(\.label).joined(separator: "\n")
    }
}
