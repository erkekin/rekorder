import Foundation
import AppKit
import RekorderCore

@MainActor
final class RemoteControl: ObservableObject {
    private let coordinator: RecordingCoordinator
    private let detector: MeetingDetector
    private var server: ControlServer?
    private var terminationObserver: NSObjectProtocol?

    init(coordinator: RecordingCoordinator, detector: MeetingDetector) {
        self.coordinator = coordinator
        self.detector = detector

        let server = ControlServer { [weak self] request in
            await self?.handle(request) ?? ControlResponse(ok: false, message: "Rekorder is shutting down.")
        }
        do {
            try server.start()
            self.server = server
        } catch {
            NSLog("Rekorder: command-line control is unavailable: %@", error.localizedDescription)
        }

        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { _ in
            server.stop()
        }
    }

    private func handle(_ request: ControlRequest) async -> ControlResponse {
        switch (request.command, coordinator.state) {
        case (.status, .idle):
            return response(ok: true, "Rekorder is idle.")
        case (.status, .recording):
            return response(ok: true, "Recording (\(RekorderCommand.formatDuration(coordinator.elapsedTime))).")
        case (.status, .paused):
            return response(ok: true, "Paused (\(RekorderCommand.formatDuration(coordinator.elapsedTime))).")

        case (.start, .recording):
            return response(ok: true, "Already recording.")
        case (.start, .paused):
            return response(ok: false, "The recording is paused. Use resume to continue it.")
        case (.start, .idle):
            await coordinator.startRecording()
            return coordinator.state == .recording
                ? response(ok: true, "Recording started.")
                : response(ok: false, coordinator.errorMessage ?? "Could not start recording.")

        case (.stop, .idle):
            return response(ok: true, "Not recording.")
        case (.stop, _):
            coordinator.stopRecording()
            return response(ok: true, "Recording stopped.")

        case (.pause, .recording):
            coordinator.pauseRecording()
            return response(ok: true, "Recording paused.")
        case (.pause, .paused):
            return response(ok: true, "Already paused.")
        case (.resume, .paused):
            coordinator.resumeRecording()
            return response(ok: true, "Recording resumed.")
        case (.resume, .recording):
            return response(ok: true, "Already recording.")
        case (.pause, .idle), (.resume, .idle):
            return response(ok: false, "Not recording.")
        }
    }

    private func response(ok: Bool, _ message: String) -> ControlResponse {
        let state: ControlResponse.State
        switch coordinator.state {
        case .idle: state = .idle
        case .recording: state = .recording
        case .paused: state = .paused
        }
        return ControlResponse(
            ok: ok,
            message: message,
            state: state,
            elapsed: coordinator.elapsedTime,
            meeting: detector.activeMeeting?.appName,
            lastRecording: coordinator.lastSavedURL?.path
        )
    }
}
