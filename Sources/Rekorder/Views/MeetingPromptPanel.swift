import SwiftUI
import AppKit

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

                Button(content.secondaryTitle, action: onSecondary)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .controlCenterGlassButton(shape: .capsule)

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
            .frame(width: 440)
            .liquidGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(10)
        }
        .background(Color.clear)
        .environment(\.colorScheme, .dark)
    }
}

@MainActor
final class MeetingPromptPanel {
    private var panel: NSPanel?

    func show(
        _ content: MeetingPromptContent,
        onPrimary: @escaping @MainActor () -> Void,
        onSecondary: @escaping @MainActor () -> Void
    ) {
        close()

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
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        panel.contentView = hostingView
        panel.setContentSize(size)

        if let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            panel.setFrameOrigin(NSPoint(
                x: screenFrame.maxX - panel.frame.width - 16,
                y: screenFrame.maxY - panel.frame.height - 16
            ))
        }

        panel.orderFrontRegardless()
        self.panel = panel

        if let autoCloseAfter = content.autoCloseAfter {
            Task { @MainActor [weak self, weak panel] in
                try? await Task.sleep(for: .seconds(autoCloseAfter))
                if let panel, self?.panel === panel {
                    self?.close()
                }
            }
        }
    }

    func close() {
        panel?.close()
        panel = nil
    }
}
