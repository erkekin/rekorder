import SwiftUI
import AppKit

struct MeetingPromptView: View {
    let appName: String
    let onRecord: () -> Void
    let onIgnore: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "record.circle.fill")
                .font(.system(size: 26))
                .foregroundStyle(.red)

            VStack(alignment: .leading, spacing: 2) {
                Text("\(appName) is using the microphone")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("Record this meeting?")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Button("Ignore", action: onIgnore)
            Button("Record", action: onRecord)
                .buttonStyle(.borderedProminent)
                .tint(.red)
        }
        .padding(14)
        .frame(width: 420)
    }
}

@MainActor
final class MeetingPromptPanel {
    private var panel: NSPanel?

    func show(
        appName: String,
        onRecord: @escaping @MainActor () -> Void,
        onIgnore: @escaping @MainActor () -> Void
    ) {
        close()

        let hostingView = NSHostingView(
            rootView: MeetingPromptView(
                appName: appName,
                onRecord: { Task { @MainActor in onRecord() } },
                onIgnore: { Task { @MainActor in onIgnore() } }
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
    }

    func close() {
        panel?.close()
        panel = nil
    }
}
