import SwiftUI
import AppKit
import UserNotifications

struct MeetingPromptContent {
    var systemImage: String
    var title: String
    var subtitle: String
    var secondaryTitle: String
    var primaryTitle: String
    var autoCloseAfter: TimeInterval?
}

struct MeetingPromptView: View {
    let content: MeetingPromptContent
    let onPrimary: () -> Void
    let onSecondary: () -> Void

    var body: some View {
        LiquidGlassContainer(spacing: 8) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 36, height: 36)
                    Image(systemName: content.systemImage)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color(red: 0.95, green: 0.24, blue: 0.23))
                }
                .frame(width: 36, height: 36)
                .drawingGroup()

                VStack(alignment: .leading, spacing: 2) {
                    Text(content.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(content.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 8)

                Button(action: onSecondary) {
                    Text(content.secondaryTitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(Color.white.opacity(0.16), in: Capsule())
                        .drawingGroup()
                }
                .buttonStyle(ControlCenterBounceButtonStyle())

                Button(action: onPrimary) {
                    Text(content.primaryTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(Color(red: 0.95, green: 0.24, blue: 0.23), in: Capsule())
                        .drawingGroup()
                }
                .buttonStyle(ControlCenterBounceButtonStyle())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(width: 420)
            .liquidGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(10)
        }
        .background(Color.clear)
        .environment(\.colorScheme, .dark)
    }
}

@MainActor
final class MeetingPromptPanel: NSObject {
    private static let notificationID = "rekorder.meeting.prompt"
    private static let categoryID = "rekorder.meeting.prompt.category"
    private static let primaryActionID = "rekorder.meeting.prompt.primary"
    private static let secondaryActionID = "rekorder.meeting.prompt.secondary"

    private let anchorRectProvider: (() -> NSRect?)?
    private var panel: NSPanel?
    private var activeGeneration: UInt64 = 0
    private var pendingPrimaryAction: (@MainActor () -> Void)?
    private var pendingSecondaryAction: (@MainActor () -> Void)?
    private var notificationCenterConfigured = false

    private var canUseUserNotifications: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    init(anchorRectProvider: (() -> NSRect?)? = nil) {
        self.anchorRectProvider = anchorRectProvider
        super.init()
    }

    func show(
        _ content: MeetingPromptContent,
        onPrimary: @escaping @MainActor () -> Void,
        onSecondary: @escaping @MainActor () -> Void
    ) {
        close()
        activeGeneration &+= 1
        let generation = activeGeneration
        pendingPrimaryAction = onPrimary
        pendingSecondaryAction = onSecondary

        Task { @MainActor [weak self] in
            guard let self, self.activeGeneration == generation else { return }

            if await self.postNativeNotificationIfAllowed(content, generation: generation) {
                self.scheduleAutoClose(after: content.autoCloseAfter, generation: generation)
                return
            }

            guard self.activeGeneration == generation else { return }
            self.showAnchoredGlassHint(content, onPrimary: onPrimary, onSecondary: onSecondary)
            self.scheduleAutoClose(after: content.autoCloseAfter, generation: generation)
        }
    }

    func close() {
        activeGeneration &+= 1
        pendingPrimaryAction = nil
        pendingSecondaryAction = nil
        panel?.close()
        panel = nil

        if canUseUserNotifications {
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
            center.removeDeliveredNotifications(withIdentifiers: [Self.notificationID])
        }
    }

    // MARK: - Native macOS Notification

    private func postNativeNotificationIfAllowed(
        _ content: MeetingPromptContent,
        generation: UInt64
    ) async -> Bool {
        guard canUseUserNotifications else { return false }

        let center = UNUserNotificationCenter.current()
        if !notificationCenterConfigured {
            center.delegate = self
            notificationCenterConfigured = true
        }

        var settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            let granted = (try? await center.requestAuthorization(options: [.alert])) ?? false
            guard granted, activeGeneration == generation else { return false }
            settings = await center.notificationSettings()
        }

        let isAllowed = (settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional)
            && settings.alertStyle != .none
        guard isAllowed, activeGeneration == generation else { return false }

        let primaryAction = UNNotificationAction(
            identifier: Self.primaryActionID,
            title: content.primaryTitle,
            options: [.foreground]
        )
        var actions: [UNNotificationAction] = [primaryAction]
        if content.secondaryTitle.caseInsensitiveCompare("OK") != .orderedSame {
            actions.append(
                UNNotificationAction(
                    identifier: Self.secondaryActionID,
                    title: content.secondaryTitle,
                    options: []
                )
            )
        }
        let category = UNNotificationCategory(
            identifier: Self.categoryID,
            actions: actions,
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        center.setNotificationCategories([category])

        let notificationContent = UNMutableNotificationContent()
        notificationContent.title = content.title
        notificationContent.body = content.subtitle
        notificationContent.categoryIdentifier = Self.categoryID

        let request = UNNotificationRequest(
            identifier: Self.notificationID,
            content: notificationContent,
            trigger: nil
        )

        do {
            try await center.add(request)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Fallback: Toolbar-Anchored Liquid Glass Hint

    private func showAnchoredGlassHint(
        _ content: MeetingPromptContent,
        onPrimary: @escaping @MainActor () -> Void,
        onSecondary: @escaping @MainActor () -> Void
    ) {
        let hostingView = NSHostingView(
            rootView: MeetingPromptView(
                content: content,
                onPrimary: { Task { @MainActor in onPrimary() } },
                onSecondary: { Task { @MainActor in onSecondary() } }
            )
        )
        hostingView.safeAreaRegions = []
        let size = hostingView.fittingSize

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        panel.contentView = hostingView
        panel.setContentSize(size)

        positionHintPanel(panel, size: size)

        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        self.panel = panel
    }

    private func positionHintPanel(_ panel: NSPanel, size: NSSize) {
        let anchorRect = anchorRectProvider?()
        let screen = anchorRect.flatMap { rect in
            NSScreen.screens.first(where: { $0.frame.intersects(rect) })
        } ?? NSScreen.main ?? NSScreen.screens.first

        guard let visibleFrame = screen?.visibleFrame else { return }

        let margin: CGFloat = 8
        let topOffset: CGFloat = 4

        let originX: CGFloat
        let originY: CGFloat

        if let anchorRect {
            let preferredX = anchorRect.midX - size.width / 2
            originX = min(
                max(preferredX, visibleFrame.minX + margin),
                visibleFrame.maxX - size.width - margin
            )
            originY = anchorRect.minY - topOffset - size.height
        } else {
            originX = visibleFrame.maxX - size.width - margin
            originY = visibleFrame.maxY - size.height - margin
        }

        panel.setFrameOrigin(NSPoint(x: originX, y: originY))
    }

    private func scheduleAutoClose(after delay: TimeInterval?, generation: UInt64) {
        guard let delay else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, self.activeGeneration == generation else { return }
            self.close()
        }
    }
}

extension MeetingPromptPanel: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let actionID = response.actionIdentifier
        await MainActor.run { [weak self] in
            guard let self else { return }
            let primary = self.pendingPrimaryAction
            let secondary = self.pendingSecondaryAction
            self.close()

            switch actionID {
            case Self.primaryActionID, UNNotificationDefaultActionIdentifier:
                primary?()
            case Self.secondaryActionID, UNNotificationDismissActionIdentifier:
                secondary?()
            default:
                break
            }
        }
    }
}
