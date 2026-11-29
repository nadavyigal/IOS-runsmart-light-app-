import UIKit
@preconcurrency import UserNotifications

/// C7.10: the app had no delegate before. It exists for:
/// - the APNs device-token callbacks, handed to `RemotePushRegistrar`;
/// - setting the notification-center delegate before launch finishes, so a tap that cold-launches
///   the app reaches `PushService` (Apple requires the delegate by the end of launch);
/// - registering HealthKit background delivery on every launch (Stage 2).
final class RunSmartAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = PushService.shared
        // Stage 2: Health workouts arrive without opening the app. HealthKit requires the
        // observer to be registered on every launch, including background launches.
        SupabaseRunSmartServices.registerHealthBackgroundDeliveryIfConnected()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { await RemotePushRegistrar.shared.didRegister(deviceToken: deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        RemotePushRegistrar.shared.didFailToRegister(error)
    }
}
