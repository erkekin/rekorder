import AppKit
import Combine
import SwiftUI

private final class ControlCenterPanel: NSPanel {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

private final class AutoSizingHostingView<Content: View>: NSHostingView<Content> {
    var onIntrinsicSizeChange: ((NSSize) -> Void)?
    private var lastReportedSize: NSSize = .zero

    override func layout() {
        super.layout()
        let size = fittingSize
        if abs(size.width - lastReportedSize.width) > 0.5 || abs(size.height - lastReportedSize.height) > 0.5 {
            lastReportedSize = size
            onIntrinsicSizeChange?(size)
        }
    }
}

@MainActor
final class ControlCenterPanelController: NSObject, ObservableObject {
    private let coordinator: RecordingCoordinator
    private let settings: RecordingSettings
    private let deviceMonitor: AudioDeviceMonitor
    private let meetingDetector: MeetingDetector
    private let audioPlayer: AudioPlayerManager

    private let statusItem: NSStatusItem
    private var panel: ControlCenterPanel?
    private var hostingView: AutoSizingHostingView<ControlCenterView>?
    private var recordingsWindow: NSWindow?
    private var settingsWindow: NSWindow?

    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?
    private var workspaceObserver: NSObjectProtocol?
    private var cancellables = Set<AnyCancellable>()

    init(
        coordinator: RecordingCoordinator,
        settings: RecordingSettings,
        deviceMonitor: AudioDeviceMonitor,
        meetingDetector: MeetingDetector,
        audioPlayer: AudioPlayerManager
    ) {
        self.coordinator = coordinator
        self.settings = settings
        self.deviceMonitor = deviceMonitor
        self.meetingDetector = meetingDetector
        self.audioPlayer = audioPlayer
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        super.init()

        configureStatusItem()
        bindStatusItemUpdates()
    }

    deinit {
        if let globalClickMonitor { NSEvent.removeMonitor(globalClickMonitor) }
        if let localClickMonitor { NSEvent.removeMonitor(localClickMonitor) }
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
        }
    }

    // MARK: - Status Item

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(togglePanel)
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        updateStatusItemButton()
    }

    private func bindStatusItemUpdates() {
        coordinator.$state
            .sink { [weak self] newState in
                guard let self else { return }
                if newState == .recording {
                    self.audioPlayer.stop()
                }
                self.updateStatusItemButton(state: newState, isPlaying: self.audioPlayer.isPlaying)
            }
            .store(in: &cancellables)

        audioPlayer.$isPlaying
            .sink { [weak self] isPlaying in
                guard let self else { return }
                self.updateStatusItemButton(state: self.coordinator.state, isPlaying: isPlaying)
            }
            .store(in: &cancellables)

        coordinator.$elapsedTime
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.coordinator.state != .idle else { return }
                    self.updateStatusItemButton(state: self.coordinator.state, isPlaying: self.audioPlayer.isPlaying)
                }
            }
            .store(in: &cancellables)
    }

    private func updateStatusItemButton(
        state: RecordingState? = nil,
        isPlaying: Bool? = nil
    ) {
        guard let button = statusItem.button else { return }

        let resolvedState = state ?? coordinator.state
        let resolvedPlaying = isPlaying ?? audioPlayer.isPlaying

        let symbolName: String
        let titleText: String

        switch resolvedState {
        case .idle:
            symbolName = resolvedPlaying ? "play.circle.fill" : "waveform.circle"
            titleText = ""
        case .recording:
            symbolName = "record.circle.fill"
            titleText = " " + coordinator.formattedElapsedTime
        case .paused:
            symbolName = "pause.circle.fill"
            titleText = " " + coordinator.formattedElapsedTime
        }

        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Rekorder")?
            .withSymbolConfiguration(config)
        image?.isTemplate = (resolvedState != .recording)

        if resolvedState == .recording {
            let tinted = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Recording")?
                .withSymbolConfiguration(
                    NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
                        .applying(.init(paletteColors: [.systemRed]))
                )
            button.image = tinted ?? image
        } else {
            button.image = image
        }

        if titleText.isEmpty {
            button.attributedTitle = NSAttributedString(string: "")
        } else {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            ]
            button.attributedTitle = NSAttributedString(string: titleText, attributes: attrs)
        }
        button.imagePosition = titleText.isEmpty ? .imageOnly : .imageLeading
    }

    // MARK: - Panel Presentation

    @objc func togglePanel() {
        if let panel, panel.isVisible {
            closePanel()
        } else {
            showPanel()
        }
    }

    func showPanel() {
        let panel = ensurePanel()
        if let hostingView {
            let size = hostingView.fittingSize
            positionPanel(panel, size: size)
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.makeKey()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        installDismissMonitors()
    }

    func closePanel() {
        removeDismissMonitors()
        guard let panel, panel.isVisible else { return }
        panel.orderOut(nil)
    }

    private func ensurePanel() -> ControlCenterPanel {
        if let panel {
            return panel
        }

        let rootView = ControlCenterView(
            coordinator: coordinator,
            settings: settings,
            deviceMonitor: deviceMonitor,
            meetingDetector: meetingDetector,
            audioPlayer: audioPlayer,
            onOpenRecordings: { [weak self] in
                self?.openRecordingsWindow()
            },
            onOpenSettings: { [weak self] in
                self?.openSettingsWindow()
            },
            onQuit: { [weak self] in
                self?.quitApp()
            }
        )

        let hosting = AutoSizingHostingView(rootView: rootView)
        hosting.safeAreaRegions = []
        let initialSize = hosting.fittingSize

        let panel = ControlCenterPanel(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.level = .statusBar
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.contentView = hosting
        panel.onEscape = { [weak self] in
            self?.closePanel()
        }

        hosting.onIntrinsicSizeChange = { [weak self, weak panel] newSize in
            guard let self, let panel, panel.isVisible else { return }
            self.positionPanel(panel, size: newSize)
        }

        self.hostingView = hosting
        self.panel = panel
        return panel
    }

    private func positionPanel(_ panel: NSPanel, size: NSSize) {
        let screen = statusItem.button?.window?.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else {
            panel.setContentSize(size)
            return
        }

        let visibleFrame = screen.visibleFrame
        let margin: CGFloat = 8
        let topOffset: CGFloat = 4

        let topY: CGFloat
        let preferredX: CGFloat

        if let button = statusItem.button, let buttonWindow = button.window {
            let buttonRectInScreen = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
            topY = buttonRectInScreen.minY - topOffset
            preferredX = buttonRectInScreen.midX - size.width / 2
        } else {
            topY = visibleFrame.maxY - topOffset
            preferredX = visibleFrame.maxX - size.width - margin
        }

        let clampedX = min(
            max(preferredX, visibleFrame.minX + margin),
            visibleFrame.maxX - size.width - margin
        )
        let originY = topY - size.height

        panel.setFrame(NSRect(x: clampedX, y: originY, width: size.width, height: size.height), display: true)
    }

    // MARK: - Dismiss Monitors

    private func installDismissMonitors() {
        removeDismissMonitors()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isMouseInsideStatusItemButton() {
                    return
                }
                self.closePanel()
            }
        }

        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, let panel = self.panel, panel.isVisible else { return event }
            let eventWindow = event.window

            // Ignore clicks inside our panel, on the status bar item itself, or on popup menus
            if eventWindow === panel {
                return event
            }
            if let buttonWindow = self.statusItem.button?.window, eventWindow === buttonWindow {
                return event
            }
            if let level = eventWindow?.level, level.rawValue >= NSWindow.Level.popUpMenu.rawValue {
                return event
            }

            self.closePanel()
            return event
        }

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let activated = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if activated?.bundleIdentifier != Bundle.main.bundleIdentifier {
                Task { @MainActor [weak self] in
                    self?.closePanel()
                }
            }
        }
    }

    var statusItemScreenRect: NSRect? {
        guard let button = statusItem.button, let buttonWindow = button.window else {
            return nil
        }
        return buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
    }

    private func isMouseInsideStatusItemButton() -> Bool {
        guard let rect = statusItemScreenRect else {
            return false
        }
        return rect.contains(NSEvent.mouseLocation)
    }

    private func removeDismissMonitors() {
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
        if let localClickMonitor {
            NSEvent.removeMonitor(localClickMonitor)
            self.localClickMonitor = nil
        }
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
            self.workspaceObserver = nil
        }
    }

    // MARK: - Secondary Windows & App Actions

    func openRecordingsWindow() {
        closePanel()

        if recordingsWindow == nil {
            let controller = NSHostingController(
                rootView: RecordingsLibraryView(coordinator: coordinator, player: audioPlayer)
            )
            let window = NSWindow(contentViewController: controller)
            window.title = "Recordings"
            window.setContentSize(NSSize(width: 560, height: 440))
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            window.isReleasedWhenClosed = false
            window.center()
            recordingsWindow = window
        }

        recordingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func openSettingsWindow() {
        closePanel()

        if settingsWindow == nil {
            let controller = NSHostingController(
                rootView: SettingsView(settings: settings, meetingDetector: meetingDetector)
            )
            let window = NSWindow(contentViewController: controller)
            window.title = "Rekorder Settings"
            window.titleVisibility = .hidden
            window.toolbarStyle = .unified
            window.setContentSize(NSSize(width: 480, height: 540))
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }

        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func quitApp() {
        closePanel()
        if coordinator.state != .idle {
            coordinator.stopRecording()
        }
        NSApp.terminate(nil)
    }
}
