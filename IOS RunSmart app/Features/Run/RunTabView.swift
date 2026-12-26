import SwiftUI

struct RunTabView: View {
    @Environment(\.runSmartServices) private var services
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var recorder: RunRecorder
    @EnvironmentObject private var session: SupabaseSession
    @EnvironmentObject private var coachLinks: CoachLinkStore

    @State private var metrics: [MetricTile] = []
    @State private var finishedRun: RecordedRun?
    @State private var finishedRunOwnerScope: String?
    @State private var postActivityOutcome: PostActivityOutcome?
    @State private var isProcessingFinishedRun = false
    /// The run whose Strava auto-upload waits until the runner finishes the summary (title and notes may still change).
    @State private var heldStravaRunID: UUID?
    @ObservedObject private var weight = RunnerWeightStore.shared
    @State private var showsWeightSetup = false
    @State private var resumeAfterEndSheet = false
    @State private var isConfirmingFinish = false
    @State private var isConfirmingDiscard = false
    @State private var runStart = RunStartTracking()
    @State private var coachRouteConsent: (ownerID: UUID, linkID: UUID)?

#if DEBUG
    /// Simulator QA: `-RUNSMART_DEMO_MODE -AUTO_START_RUN -DEMO_GUIDE_INTERVALS` starts a run with a
    /// short warm-up and 6 x 400 m reps so the live guide card shows a rep without a 10 minute wait.
    /// Simulator QA: `-RUNSMART_DEMO_MODE -AUTO_START_RUN -DEMO_TARGET_PACE` starts a planned 3 km
    /// run at a 5:30 /km target, so the Live Activity shows its pace-vs-target layout.
    private static let demoTargetPaceWorkout = WorkoutSummary(
        id: UUID(), scheduledDate: Date(), planID: nil, weekday: "Thu", date: "22", kind: .tempo,
        title: "Tempo run", distance: "3 km", detail: "", isToday: true, isComplete: false,
        durationMinutes: nil, targetPaceSecondsPerKm: 330, intensity: nil, trainingPhase: nil,
        workoutStructure: nil
    )

    private static let demoIntervalWorkout = WorkoutSummary(
        id: UUID(), scheduledDate: Date(), planID: nil, weekday: "Thu", date: "22", kind: .intervals,
        title: "6 x 400 m", distance: "6 x 400m", detail: "", isToday: true, isComplete: false,
        durationMinutes: nil, targetPaceSecondsPerKm: nil, intensity: nil, trainingPhase: nil,
        workoutStructure: #"{"steps":[{"type":"warmup","duration_seconds":4},{"type":"repeat","reps_count":6,"rep_distance":"400 m","pace_seconds_per_km":270,"note":"90 s recovery"},{"type":"cooldown","duration_seconds":300}]}"#
    )
#endif

    var body: some View {
        Group {
            if let finishedRun {
                PostRunSummaryView(
                    run: postActivityOutcome?.canonicalRun ?? finishedRun,
                    outcome: postActivityOutcome,
                    isProcessing: isProcessingFinishedRun,
                    onSave: saveFinishedRun,
                    onDelete: deleteFinishedRun
                )
            } else if recorder.phase == .recording || recorder.phase == .paused {
                LiveRunView(
                    metrics: liveMetrics,
                    routePoints: recorder.displayRoutePoints,
                    completedKmSplits: recorder.completedKilometerSplits,
                    phase: recorder.phase,
                    isAutoPaused: recorder.isAutoPaused,
                    guide: recorder.workoutGuide,
                    currentPaceSeconds: recorder.currentPaceSeconds,
                    gpsStatus: gpsStatus,
                    gpsDetail: gpsDetail,
                    elapsedSeconds: recorder.movingSeconds,
                    onPauseResume: primaryRunAction,
                    onFinish: requestFinishRun,
                    onDiscard: requestFinishRun
                )
            } else {
                PreRunView(
                    metrics: metrics,
                    plannedWorkout: router.plannedWorkout,
                    selectedRoute: router.plannedRoute,
                    phase: recorder.phase,
                    gpsStatus: gpsStatus,
                    gpsDetail: gpsDetail,
                    canStartWithoutGPS: recorder.canStartWithoutFix,
                    onStart: startRun,
                    onCancelGPS: cancelGPSWait,
                    onStartWithoutGPS: startWithoutGPS,
                    onRoute: openRouteCreator,
                    onAudio: openAudioCues
                )
            }
        }
        .task {
            await reloadMetrics()
            await weight.refreshHealthWeightIfEnabled()
            if weight.shouldOfferWeightSetup, recorder.pendingRecovery == nil, finishedRun == nil, recorder.phase != .recording, recorder.phase != .paused {
                weight.markWeightSetupOffered()
                showsWeightSetup = true
            }
        }
#if DEBUG
        .onAppear {
            guard RunSmartDemoMode.isEnabled,
                  ProcessInfo.processInfo.arguments.contains("-AUTO_START_RUN"),
                  recorder.phase == .ready else { return }
            if ProcessInfo.processInfo.arguments.contains("-DEMO_GUIDE_INTERVALS"), router.plannedWorkout == nil {
                router.plannedWorkout = Self.demoIntervalWorkout
            }
            if ProcessInfo.processInfo.arguments.contains("-DEMO_TARGET_PACE"), router.plannedWorkout == nil {
                router.plannedWorkout = Self.demoTargetPaceWorkout
            }
            recorder.activeWorkoutTitle = router.plannedWorkout?.title
            recorder.activeGuideSteps = router.plannedWorkout.flatMap { StructuredWorkoutFactory.makeGuideSteps(for: $0) }
            recorder.start()
        }
#endif
        .onAppear {
            updateTabBarVisibility()
            updateRunSessionSideEffects(for: recorder.phase)
            if router.liveActivityFinishRequested { consumeLiveActivityFinishRequest() }
            if router.pendingDebriefRunStartedAt != nil { consumeDebriefRequest() }
            recorder.onRecoveredRunAutoSaved = { [services] run, owner in
                Self.processRecoveredRunSilently(run, ownerScope: owner, services: services)
            }
        }
        .onDisappear {
            router.isTabBarHidden = false
            RunScreenAwakePolicy.setRecordingActive(false)
        }
        .onReceive(NotificationCenter.default.publisher(for: .runSmartRunsDidChange)) { _ in
            refreshMetrics()
        }
        .onChange(of: finishedRun?.id) { _, _ in
            updateTabBarVisibility()
        }
        .onChange(of: recorder.phase) { oldPhase, newPhase in
            updateTabBarVisibility()
            updateRunSessionSideEffects(for: newPhase)
            runStart.phaseChanged(to: newPhase)
            switch newPhase {
            case .recording where oldPhase == .paused:
                VoiceCoachService.shared.resumeSession()
            case .recording:
                VoiceCoachService.shared.startSession()
            case .paused:
                VoiceCoachService.shared.pauseSession()
            case .idle, .ready, .denied, .failed:
                VoiceCoachService.shared.stopSession()
            default:
                break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .voiceCoachCueTimerFired)) { _ in
            guard recorder.phase == .recording else { return }
            let context = VoiceCueContext(
                elapsedMinutes: recorder.movingSeconds / 60.0,
                distanceKm: recorder.distanceMeters / 1000.0,
                currentPaceMinPerKm: recorder.distanceMeters > 0
                    ? (recorder.movingSeconds / (recorder.distanceMeters / 1000.0)) / 60.0
                    : 0.0,
                targetPaceMinPerKm: nil,
                workoutGoal: router.plannedWorkout?.title,
                heartRateBPM: nil,
                coachingStyle: CoachingToneStore.load().storedStyle
            )
            VoiceCoachService.shared.deliverCue(context: context)
        }
        .onChange(of: router.pendingDebriefRunStartedAt) { _, startedAt in
            if startedAt != nil { consumeDebriefRequest() }
        }
        .onChange(of: router.liveActivityFinishRequested) { _, requested in
            if requested { consumeLiveActivityFinishRequest() }
        }
        .sheet(isPresented: $isConfirmingFinish, onDismiss: {
            recorder.isEndDecisionPending = false
            if resumeAfterEndSheet, recorder.phase == .paused { recorder.resume() }
            resumeAfterEndSheet = false
        }) {
            VStack(spacing: 22) {
                Text("End this run?").font(.title2.bold())
                Text("\(recorder.distanceLabel) km · \(recorder.movingLabel)")
                    .font(.title3.monospacedDigit())
                Text(isVeryShortRun ? "Short activities may be saved for review without counting as meaningful training." : "Your run stays paused while you decide.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Save Run") {
                    resumeAfterEndSheet = false
                    finishRun()
                }.buttonStyle(.borderedProminent)
                Button("Resume") {
                    resumeAfterEndSheet = true
                    isConfirmingFinish = false
                }
                    .buttonStyle(.bordered)
                Button("Discard Run", role: .destructive) {
                    isConfirmingDiscard = true
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity)
            .presentationDetents([.medium, .large])
            .interactiveDismissDisabled()
            .alert("Discard this run?", isPresented: $isConfirmingDiscard) {
                Button("Discard Run", role: .destructive) {
                    resumeAfterEndSheet = false
                    isConfirmingFinish = false
                    discardRun()
                }
                Button("Keep Run", role: .cancel) {}
            } message: {
                Text("The distance, time and route of this run will be deleted. This cannot be undone.")
            }
        }
        .sheet(isPresented: $showsWeightSetup) {
            NavigationStack {
                ScrollView { RunnerWeightSettingsView().padding() }
                    .navigationTitle("Calorie estimate")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showsWeightSetup = false }
                        }
                    }
            }
        }
        // The app was killed or crashed mid-run. Every button clears
        // `pendingRecovery`, so the alert cannot be dismissed without an answer.
        .alert(
            "Unfinished run found",
            isPresented: Binding(
                get: { isRecoveryPromptVisible },
                set: { _ in }
            ),
            presenting: recorder.pendingRecovery
        ) { checkpoint in
            if recorder.canResumeRecoveredRun {
                Button("Resume Run") {
                    guard recorder.pendingRecovery == checkpoint else { return }
                    coachRouteConsent = nil
                    recorder.resumeRecoveredRun()
                }
            }
            Button("Save Run") {
                guard recorder.pendingRecovery == checkpoint else { return }
                saveRecoveredRun()
            }
            Button("Discard", role: .destructive) {
                guard recorder.pendingRecovery == checkpoint else { return }
                recorder.discardRecoveredRun()
            }
        } message: { checkpoint in
            Text(recoveryMessage(for: checkpoint))
        }
    }

    private var isRecoveryPromptVisible: Bool {
        recorder.pendingRecovery != nil
            && recorder.phase != .recording
            && recorder.phase != .paused
            && finishedRun == nil
    }

    private func recoveryMessage(for checkpoint: RunSessionCheckpoint) -> String {
        let distance = String(format: "%.2f km", checkpoint.distanceMeters / 1_000)
        let moving = RunRecorder.timeLabel(checkpoint.movingSecondsAtSave)
        let started = Calendar.current.isDateInToday(checkpoint.startedAt)
            ? checkpoint.startedAt.formatted(date: .omitted, time: .shortened)
            : checkpoint.startedAt.formatted(date: .abbreviated, time: .shortened)
        let choices = recorder.canResumeRecoveredRun
            ? "Resume it, save it, or discard it."
            : "Save it or discard it."
        return "\(distance), \(moving) moving time, started \(started). \(choices)"
    }

    private var liveMetrics: [MetricTile] {
        [
            MetricTile(title: "Distance", value: recorder.distanceLabel, unit: "km", symbol: "point.topleft.down.curvedto.point.bottomright.up", tint: .accentPrimary),
            MetricTile(title: "Moving time", value: recorder.movingLabel, unit: "", symbol: "stopwatch", tint: .textPrimary),
            MetricTile(title: "Average Pace", value: recorder.averagePaceLabel, unit: "/km", symbol: "speedometer", tint: .accentRecovery),
            MetricTile(title: "Current Pace", value: recorder.currentPaceLabel, unit: "/km", symbol: "timer", tint: .accentEnergy),
            MetricTile(title: "Calories", value: recorder.estimatedActiveKilocalories.map { String(format: "%.0f", $0) } ?? "--", unit: weight.weightKg == nil ? "Weight needed" : "kcal · est.", symbol: "flame", tint: .accentEnergy)
        ]
    }

    private var gpsStatus: String {
        switch recorder.phase {
        case .idle:
            "GPS ready to request"
        case .requestingPermission:
            "Waiting for location permission"
        case .acquiringLocation:
            "Finding GPS"
        case .ready:
            "GPS ready"
        case .recording:
            "Recording now"
        case .paused:
            "Paused"
        case .denied:
            "Location permission needed"
        case .failed:
            "GPS error"
        }
    }

    /// Once GPS is ready again, for example after allowing it in Settings, the old problem is gone.
    static func currentProblem(_ message: String?, phase: RunRecordingPhase) -> String? {
        phase == .ready ? nil : message
    }

    private var gpsDetail: String {
        if let message = Self.currentProblem(recorder.lastErrorMessage, phase: recorder.phase) {
            return message
        }
        func accuracyMessage(_ accuracy: Double) -> String {
            let meters = Int(accuracy)
            if accuracy > 50 {
                return "Weak GPS at \(meters)m. CoachRunner keeps recording, but route matching may be less precise."
            }
            if accuracy > 25 {
                return "GPS accuracy \(meters)m. Open sky helps route matching and pace settle."
            }
            return "GPS accuracy \(meters)m. Route recording looks solid."
        }

        switch recorder.phase {
        case .requestingPermission:
            return "Approve location access and the run will start automatically."
        case .acquiringLocation:
            if let accuracy = recorder.horizontalAccuracy {
                return accuracyMessage(accuracy)
            }
            return "Stand near open sky while CoachRunner gets a clean first point."
        case .recording:
            if recorder.routePoints.isEmpty {
                return "Timer running. Waiting for the first good GPS point; distance starts then."
            }
            if let accuracy = recorder.horizontalAccuracy {
                return "Timer running. \(accuracyMessage(accuracy))"
            }
            return "Timer running."
        case .paused:
            return "Resume to continue distance tracking or finish to save."
        case .denied:
            return "Enable location access in iOS Settings to record outdoor runs."
        default:
            return "Track distance, moving time, pace, and route with phone GPS."
        }
    }

    private var shouldHideTabBar: Bool {
        finishedRun != nil || recorder.phase == .recording || recorder.phase == .paused
    }

    private var isVeryShortRun: Bool {
        recorder.distanceMeters < 100 || recorder.movingSeconds < 60
    }

    private func primaryRunAction() {
        switch recorder.phase {
        case .recording:
            RunSmartHaptics.light()
            recorder.pause()
        case .paused:
            RunSmartHaptics.light()
            recorder.resume()
        default:
            recorder.start()
        }
    }

    private func startRun() {
        RunSmartHaptics.medium()
        let source = router.plannedWorkout != nil ? "planned" : "free"
        coachRouteConsent = nil
        if RouteUploadPolicy.isEnabled, RunSmartFeatures.coachModeEnabled, session.isAuthenticated,
           let ownerID = session.currentUserID, let link = coachLinks.activeLink(for: ownerID),
           CoachRouteOutbox.shared.sharing(ownerID: ownerID, linkID: link.id) {
            coachRouteConsent = (ownerID, link.id)
        }
        recorder.activeWorkoutTitle = router.plannedWorkout?.title
        recorder.activeGuideSteps = router.plannedWorkout.flatMap { StructuredWorkoutFactory.makeGuideSteps(for: $0) }
        runStart.start(recorder, source: source) {
            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
            UIApplication.shared.open(url)
        }
    }

    private func cancelGPSWait() {
        RunSmartHaptics.light()
        coachRouteConsent = nil
        recorder.cancelAcquiring()
    }

    private func startWithoutGPS() {
        RunSmartHaptics.medium()
        // run_started already fired when the GPS search began; no second event.
        recorder.startWithoutFix()
    }

    private func openRouteCreator() {
        router.open(.routeCreator)
    }

    private func openAudioCues() {
        router.open(.audioCues)
    }

    private func updateTabBarVisibility() {
        router.isTabBarHidden = shouldHideTabBar
    }

    private func requestFinishRun() {
        guard recorder.phase == .recording || recorder.phase == .paused, !isConfirmingFinish else { return }
        RunSmartHaptics.light()
        resumeAfterEndSheet = recorder.phase == .recording
        recorder.isEndDecisionPending = true
        if resumeAfterEndSheet { recorder.pause() }
        isConfirmingFinish = true
    }

    private func updateRunSessionSideEffects(for phase: RunRecordingPhase) {
        let isLiveRun = phase == .recording || phase == .paused
        RunScreenAwakePolicy.setRecordingActive(isLiveRun)
    }

    /// Finish tapped on the Live Activity: show the same confirmation as the in-app button.
    private func consumeLiveActivityFinishRequest() {
        router.liveActivityFinishRequested = false
        requestFinishRun()
    }

    /// "View debrief" on a finished Live Activity: the post-run summary, if still open, is the
    /// debrief; otherwise open the saved run's full report, the same view the activity list opens.
    private func consumeDebriefRequest() {
        guard let startedAt = router.pendingDebriefRunStartedAt else { return }
        router.pendingDebriefRunStartedAt = nil
        guard finishedRun == nil,
              let run = RunLiveActivityCoordinator.debriefRun(startedAt: startedAt, in: RunSmartLocalStore.shared.loadRuns())
        else { return }
        let store = RunSmartLocalStore.shared
        let accountRevision = recorder.accountRevision
        store.taskWithAccountPinned(to: recorder.accountScope) {
            let report = await services.runReport(for: run) ?? SupabaseRunSmartServices.reportSkeleton(for: run)
            guard store.pinnedAccountIsCurrent, recorder.accountRevision == accountRevision, !Task.isCancelled,
                  recorder.phase != .recording, recorder.phase != .paused else { return }
            router.open(.runReportDetail(report, run: run))
        }
    }

    private func reloadMetrics() async {
        metrics = await services.currentRunMetrics()
    }

    private func refreshMetrics() {
        Task { await reloadMetrics() }
    }

    private func finishRun() {
        RunSmartHaptics.medium()
        isConfirmingFinish = false
        VoiceCoachService.shared.stopSession()
        let consent = coachRouteConsent
        coachRouteConsent = nil
        let run = recorder.finish()
        if let run, let owner = recorder.lastSavedRunOwnerScope, recorder.lastSavedRunBelongsToCurrentAccount {
            if let consent, session.isAuthenticated, session.currentUserID == consent.ownerID,
               let link = coachLinks.activeLink(for: consent.ownerID), link.id == consent.linkID {
                CoachRouteOutbox.shared.stage(run, ownerID: consent.ownerID, link: link,
                                              coachModeEnabled: RunSmartFeatures.coachModeEnabled)
            }
            presentFinishedRun(run, ownerScope: owner)
        } else {
            releaseHeldStravaUpload()
            finishedRun = nil
            postActivityOutcome = nil
            isProcessingFinishedRun = false
            router.dismissPostRunSummaryIfNeeded()
        }
        updateTabBarVisibility()
    }

    /// Shared tail of finishing a live run and saving a recovered one: health export,
    /// post-run summary and activity processing.
    private func presentFinishedRun(_ run: RecordedRun, ownerScope: String) {
        let store = RunSmartLocalStore.shared
        guard store.canUseRecorderScope(ownerScope) else { return }
        router.dismissPostRunSummaryIfNeeded()
        // A summary that is being replaced no longer waits for its Done tap.
        releaseHeldStravaUpload()
        store.taskWithAccountPinned(to: ownerScope) {
            await services.saveToHealth(run, allowPermissionPrompt: true)
        }
        postActivityOutcome = nil
        isProcessingFinishedRun = true
        NotificationCenter.default.post(name: .runSmartRunsDidChange, object: nil)
        finishedRun = run
        finishedRunOwnerScope = ownerScope
        // Strava: the runner may still edit the title and notes on the summary, so the auto-upload waits
        // until they tap Done (or the summary is left some other way). See `releaseHeldStravaUpload`.
        StravaUploadCoordinator.shared.holdAutoUpload(for: run)
        heldStravaRunID = StravaUploadCoordinator.shared.isHeld(run.id) ? run.id : nil
        let accountRevision = recorder.accountRevision
        Self.processFinishedRun(store: store, ownerScope: ownerScope) {
            await services.processCompletedActivity(run, trigger: .liveRun)
        } publish: { outcome in
            guard recorder.accountRevision == accountRevision, finishedRun?.id == run.id else { return }
            postActivityOutcome = outcome
            isProcessingFinishedRun = false
            updateTabBarVisibility()
        } retry: {
            await (services as? SupabaseRunSmartServices)?.retryCoachRoutes(coachLinks: coachLinks)
        }
        updateTabBarVisibility()
    }

    @discardableResult
    static func processFinishedRun(
        store: RunSmartLocalStore,
        ownerScope: String,
        process: @escaping @MainActor () async -> PostActivityOutcome,
        publish: @escaping @MainActor (PostActivityOutcome) -> Void,
        retry: @escaping @MainActor () async -> Void
    ) -> Task<Void, Never> {
        store.taskWithAccountPinned(to: ownerScope) {
            let outcome = await process()
            guard store.pinnedAccountIsCurrent else { return }
            publish(outcome)
            await retry()
        }
    }

    /// The runner is done with the summary: send the held run to Strava with the title and notes as saved.
    /// Off the main actor, never blocks. A failure is kept for the next foreground.
    private func releaseHeldStravaUpload() {
        guard let runID = heldStravaRunID, let ownerScope = finishedRunOwnerScope else { return }
        heldStravaRunID = nil
        RunSmartLocalStore.shared.taskWithAccountPinned(to: ownerScope) {
            await StravaUploadCoordinator.shared.releaseHeldUpload(runID: runID)
        }
    }

    /// A recovered run that was saved because a new run started: same Health export and
    /// processing as any finished run, without taking over the screen the new run is using.
    private static func processRecoveredRunSilently(_ run: RecordedRun, ownerScope: String, services: any RunSmartServiceProviding) {
        NotificationCenter.default.post(name: .runSmartRunsDidChange, object: nil)
        processRecovery(store: .shared, ownerScope: ownerScope) {
            await services.saveToHealth(run, allowPermissionPrompt: false)
        } process: {
            _ = await services.processCompletedActivity(run, trigger: .recovered)
        } upload: {
            await StravaUploadCoordinator.shared.autoUploadIfEnabled(run)
        }
    }

    @discardableResult
    static func processRecovery(
        store: RunSmartLocalStore,
        ownerScope: String? = nil,
        export: @escaping () async -> Void,
        process: @escaping () async -> Void,
        upload: @escaping () async -> Void
    ) -> Task<Void, Never> {
        store.taskWithAccountPinned(to: ownerScope) {
            await export()
            guard store.pinnedAccountIsCurrent else { return }
            await process()
            guard store.pinnedAccountIsCurrent else { return }
            await upload()
        }
    }

    private func saveRecoveredRun() {
        RunSmartHaptics.medium()
        if let run = recorder.saveRecoveredRun(), let owner = recorder.lastSavedRunOwnerScope {
            presentFinishedRun(run, ownerScope: owner)
        }
    }

    private func discardRun() {
        RunSmartHaptics.medium()
        VoiceCoachService.shared.stopSession()
        Analytics.trackRunAbandoned(
            durationSeconds: Int(recorder.movingSeconds),
            distanceKm: recorder.distanceMeters / 1000
        )
        coachRouteConsent = nil
        recorder.discard()
        releaseHeldStravaUpload()
        finishedRun = nil
        postActivityOutcome = nil
        isProcessingFinishedRun = false
        router.dismissPostRunSummaryIfNeeded()
        router.clearRunContext()
        updateTabBarVisibility()
    }

    private func saveFinishedRun() {
        releaseHeldStravaUpload()
        finishedRun = nil
        postActivityOutcome = nil
        isProcessingFinishedRun = false
        router.dismissPostRunSummaryIfNeeded()
        router.clearRunContext()
        refreshMetrics()
        updateTabBarVisibility()
    }

    private func deleteFinishedRun() {
        guard let run = finishedRun, let ownerScope = finishedRunOwnerScope,
              RunSmartLocalStore.shared.canUseRecorderScope(ownerScope) else { return }
        if let heldID = heldStravaRunID {
            heldStravaRunID = nil
            StravaUploadCoordinator.shared.dropHeldUpload(runID: heldID)
        }
        let accountRevision = recorder.accountRevision
        RunSmartLocalStore.shared.taskWithAccountPinned(to: ownerScope) {
            _ = await services.removeRun(run)
            if RunSmartLocalStore.shared.pinnedAccountIsCurrent,
               recorder.accountRevision == accountRevision, finishedRun?.id == run.id {
                finishedRun = nil
                postActivityOutcome = nil
                isProcessingFinishedRun = false
                router.dismissPostRunSummaryIfNeeded()
                router.clearRunContext()
                NotificationCenter.default.post(name: .runSmartRunsDidChange, object: nil)
                updateTabBarVisibility()
            }
        }
    }
}
