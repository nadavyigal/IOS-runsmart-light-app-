import SwiftUI
import UIKit

struct FirstRunActivationContext: Identifiable, Hashable {
    let id = UUID()
    var workout: WorkoutSummary
}

struct FirstRunActivationSheet: View {
    var workout: WorkoutSummary
    var onStartNow: () -> Void
    @StateObject private var model: FirstRunActivationModel
    @Environment(\.scenePhase) private var scenePhase

    init(
        workout: WorkoutSummary,
        onStartNow: @escaping () -> Void,
        onRemindMe: @escaping () async -> FirstRunReminderResult,
        onReminderSet: @escaping () -> Void,
        onNotNow: @escaping () -> Void
    ) {
        self.workout = workout
        self.onStartNow = onStartNow
        _model = StateObject(wrappedValue: FirstRunActivationModel(
            schedule: onRemindMe,
            isAllowed: { await PushService.shared.isAllowed() },
            onScheduled: onReminderSet,
            onNotNow: onNotNow
        ))
    }

    var body: some View {
        ZStack {
            RunSmartBackground(context: .today(readiness: 82))
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(spacing: 14) {
                        RunSmartLogoMark(size: 76, filled: false)
                        Image(systemName: "figure.run")
                            .font(.system(size: 24, weight: .black))
                            .foregroundStyle(Color.onAccent)
                            .frame(width: 52, height: 52)
                            .background(Color.accentPrimary, in: Circle())
                            .shadow(color: Color.accentPrimary.opacity(0.36), radius: 18)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Your first run is ready")
                            .font(.displayMD)
                            .displayTightTracking(-0.8)
                        Text("Start \(workout.title) now, or get a calm reminder tomorrow morning.")
                            .font(.bodyLG)
                            .foregroundStyle(Color.textSecondary)
                    }

                    ContentCard {
                        VStack(alignment: .leading, spacing: 14) {
                            Label(workout.title, systemImage: "figure.run")
                                .font(.bodyMD.weight(.semibold))
                            HStack(spacing: 12) {
                                Text(workout.distance)
                                    .font(.metricSM)
                                    .foregroundStyle(Color.accentPrimary)
                                if !workout.detail.isEmpty {
                                    Text(workout.detail)
                                        .font(.caption)
                                        .foregroundStyle(Color.textSecondary)
                                        .lineLimit(2)
                                }
                            }

                            Button(action: onStartNow) {
                                Label("Start Now", systemImage: "play.fill")
                            }
                            .buttonStyle(NeonButtonStyle())

                            Button {
                                Task { await model.remindMe() }
                            } label: {
                                Label("Remind Me Tomorrow", systemImage: "bell.fill")
                                    .font(.buttonLabel)
                                    .foregroundStyle(Color.accentPrimary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 52)
                                    .background(Color.accentPrimary.opacity(0.10), in: Capsule())
                                    .overlay(Capsule().stroke(Color.accentPrimary.opacity(0.55), lineWidth: 1))
                            }
                            .buttonStyle(.plain)

                            if let problem = model.problem {
                                ReminderProblemNotice(
                                    message: problem == .notAllowed
                                        ? "Reminder not set. Notifications are off for CoachRunner. Turn them on in iPhone Settings, then tap Remind Me Tomorrow again."
                                        : "Reminder not set. Something went wrong. Tap Remind Me Tomorrow to try again.",
                                    showsSettings: problem == .notAllowed
                                )
                            }

                            Button(action: model.notNow) {
                                Text("Not now")
                                    .font(.buttonLabel)
                                    .foregroundStyle(Color.textSecondary)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Text("Reminders are local, low-frequency, and can be turned off from Profile.")
                                .font(.caption)
                                .foregroundStyle(Color.textSecondary)
                        }
                        .disabled(model.isAsking)
                    }
                }
                .foregroundStyle(Color.textPrimary)
                .padding(24)
                .padding(.top, 20)
                .padding(.bottom, 20)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.returnedToApp() } }
        }
        .onAppear {
            Analytics.trackFirstRunCTAViewed(
                workoutType: workout.kind.rawValue,
                scheduledToday: Calendar.current.isDateInToday(workout.scheduledDate)
            )
        }
    }
}

/// Says plainly that no reminder is set, with the way to fix it when iOS blocks notifications.
struct ReminderProblemNotice: View {
    var message: String
    var showsSettings: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(message, systemImage: "bell.slash.fill")
                .font(.bodyMD)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if showsSettings {
                Button("Open Settings") {
                    guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
                    UIApplication.shared.open(url)
                }
                .font(.buttonLabel)
                .foregroundStyle(Color.accentPrimary)
                .frame(minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { AccessibilityNotification.Announcement(message).post() }
    }
}
