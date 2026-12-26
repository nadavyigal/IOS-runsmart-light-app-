import Foundation

/// Decides what a tap on the start button did: a run really began, iOS is still asking for
/// location, or location was refused and only iPhone Settings can change that.
@MainActor
struct RunStartTracking {
    /// The start that waits for the answer to the system location prompt.
    private var waitingSource: String?

    mutating func start(_ recorder: RunRecorder, source: String, openSettings: () -> Void) {
        // Always ask the recorder first: it reads the current permission, which may have changed.
        let before = recorder.phase
        recorder.start()
        finishStart(before: before, after: recorder.phase, source: source, openSettings: openSettings)
    }

    mutating func finishStart(
        before: RunRecordingPhase, after: RunRecordingPhase, source: String, openSettings: () -> Void
    ) {
        waitingSource = nil
        switch after {
        case .acquiringLocation:
            Analytics.trackRunStarted(source: source)
        case .requestingPermission:
            waitingSource = source
        case .denied where before == .denied:
            // iOS shows its location prompt once. After a refusal only Settings can allow it.
            openSettings()
        default:
            break
        }
    }

    mutating func phaseChanged(to phase: RunRecordingPhase) {
        guard let source = waitingSource else { return }
        switch phase {
        case .acquiringLocation, .recording:
            waitingSource = nil
            Analytics.trackRunStarted(source: source)
        case .denied, .failed:
            waitingSource = nil
        default:
            break
        }
    }
}
