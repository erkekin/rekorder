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
        HStack(spacing: 12) {
            Image(systemName: content.systemImage)
                .font(.system(size: 26))
                .foregroundStyle(.red)

            VStack(alignment: .leading, spacing: 2) {
                Text(content.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(content.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            Button(content.secondaryTitle, action: onSecondary)
            Button(content.primaryTitle, action: onPrimary)
                .buttonStyle(.borderedProminent)
                .tint(.red)
        }
        .padding(14)
        .frame(width: 440)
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
            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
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
