import SwiftUI

struct MainRecorderView: View {
    @ObservedObject var coordinator: RecordingCoordinator
    @ObservedObject var settings: RecordingSettings
    @ObservedObject var deviceMonitor: AudioDeviceMonitor
    @ObservedObject var meetingDetector: MeetingDetector
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 16) {
            outputStatusBanner
            micActivityRow

            VStack(spacing: 10) {
                systemAudioCard
                microphoneCard
            }

            if settings.recordSystemAudio && settings.recordMicrophone {
                HStack {
                    Text("Track Output")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Track Output", selection: $settings.trackMode) {
                        ForEach(TrackMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .disabled(coordinator.state != .idle)
                }
                .padding(.horizontal, 4)
            }

            if let error = coordinator.errorMessage {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button {
                        coordinator.errorMessage = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
                .padding(10)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            Divider()

            recorderControls
        }
        .padding(18)
        .frame(width: 390)
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    openWindow(id: "recordings")
                } label: {
                    Label("Recordings", systemImage: "waveform.and.magnifyingglass")
                }
                .help("Open Recordings Manager")
            }

            ToolbarItem(placement: .automatic) {
                Button {
                    openSettings()
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .help("Open Settings")
            }
        }
    }

    // MARK: - Subviews

    private var outputStatusBanner: some View {
        HStack(spacing: 10) {
            let output = deviceMonitor.defaultOutputDevice
            let iconName: String = {
                if output?.isAirPods == true { return "airpodspro" }
                if output?.isBluetooth == true { return "headphones" }
                return "speaker.wave.2.fill"
            }()

            Image(systemName: iconName)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(output?.isBluetooth == true ? .blue : .secondary)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(output?.name ?? "System Output")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text(output?.isBluetooth == true
                     ? "Tap captures system audio natively over Bluetooth"
                     : "Core Audio Tap active — no virtual driver needed")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Circle()
                .fill(coordinator.state == .recording ? Color.red : Color.green)
                .frame(width: 8, height: 8)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var micActivityRow: some View {
        let clients = meetingDetector.micClients
        var seenNames = Set<String>()
        let names = clients.map(\.name).filter { seenNames.insert($0).inserted }
        let idleText = settings.autoDetectMeetings ? "Watching for meetings" : "No other app is using the microphone"
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: clients.isEmpty ? "mic.slash" : "mic.fill")
                .font(.caption)
                .foregroundStyle(clients.isEmpty ? Color.secondary : Color.orange)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                if let meeting = meetingDetector.activeMeeting {
                    Text("Meeting detected: \(meeting.appName)")
                        .font(.caption2.weight(.semibold))
                }
                Text(clients.isEmpty ? idleText : "Mic in use by: " + names.joined(separator: ", "))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(clients.map(\.label).joined(separator: "\n"))
            }
            Spacer()
        }
        .padding(.horizontal, 12)
    }

    private var systemAudioCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("System Audio", systemImage: "macbook.and.iphone")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Toggle("", isOn: $settings.recordSystemAudio)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .disabled(coordinator.state != .idle)
            }

            LevelMeterView(level: coordinator.systemLevel, isEnabled: settings.recordSystemAudio)
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var microphoneCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Microphone", systemImage: "mic.fill")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Toggle("", isOn: $settings.recordMicrophone)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .disabled(coordinator.state != .idle)
            }

            if settings.recordMicrophone {
                HStack(spacing: 8) {
                    Text("Input")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Picker("Microphone", selection: $settings.selectedMicUID) {
                        Text(autoMicLabel).tag("")
                        Divider()
                        ForEach(deviceMonitor.inputDevices) { device in
                            Text(device.isBluetooth ? "\(device.name) (Bluetooth)" : device.name)
                                .tag(device.uid)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .disabled(coordinator.state != .idle)
                }

                if coordinator.isAirPodsQualityWarningActive {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(.blue)
                            .font(.caption)
                        Text("Using AirPods mic switches AirPods to hands-free quality. Pick MacBook Mic to keep stereo playback.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 2)
                }
            }

            LevelMeterView(level: coordinator.micLevel, isEnabled: settings.recordMicrophone)
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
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

    private var recorderControls: some View {
        VStack(spacing: 12) {
            Text(coordinator.formattedElapsedTime)
                .font(.system(size: 30, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(coordinator.state == .idle ? .secondary : .primary)

            HStack(spacing: 14) {
                if coordinator.state != .idle {
                    Button {
                        coordinator.togglePause()
                    } label: {
                        Image(systemName: coordinator.state == .paused ? "play.fill" : "pause.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.bordered)
                    .clipShape(Circle())
                    .help(coordinator.state == .paused ? "Resume Recording" : "Pause Recording")
                }

                Button {
                    coordinator.toggleRecording()
                } label: {
                    HStack(spacing: 8) {
                        if coordinator.state == .idle {
                            Circle()
                                .fill(.white)
                                .frame(width: 10, height: 10)
                            Text("Record")
                                .fontWeight(.semibold)
                        } else {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(.white)
                                .frame(width: 11, height: 11)
                            Text("Stop")
                                .fontWeight(.semibold)
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(minWidth: 130, minHeight: 40)
                    .background(
                        coordinator.state == .idle ? Color.red : Color.red.opacity(0.85),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .disabled(coordinator.state == .idle && !coordinator.canStartRecording)
                .opacity(coordinator.state == .idle && !coordinator.canStartRecording ? 0.45 : 1.0)
                .keyboardShortcut("r", modifiers: [.command])
            }

            HStack(spacing: 6) {
                Text("\(settings.format.displayName) • \(Int(settings.sampleRate / 1000)) kHz")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if let lastURL = coordinator.lastSavedURL, coordinator.state == .idle {
                    Text("•")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Button("Show Last in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([lastURL])
                    }
                    .buttonStyle(.link)
                    .font(.caption2)
                }
            }
        }
    }
}
