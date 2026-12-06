import Foundation

/// Today's readiness, from real recovery inputs only.
///
/// A score of 0 means "no data": screens already show "--" for it. A number
/// is shown only when Garmin body battery or at least one Apple Health
/// recovery signal (sleep, HRV, resting heart rate) exists for the day.
/// Fixed thresholds stay until personal baselines land (analytics Stage 4).
enum ReadinessScore {
    static let noDataLabel = "Needs sleep or heart data"

    static func today(bodyBattery: Int?, health: HealthKitDailySnapshot?) -> (score: Int, label: String) {
        if let bodyBattery {
            let label = bodyBattery > 70 ? "Ready to train" : bodyBattery > 40 ? "Moderate energy" : "Low energy — easy day"
            return (min(100, bodyBattery), label)
        }
        if let health {
            let score = fromHealth(health)
            if score > 0 {
                let label = score > 80 ? "Ready from Health" : score > 60 ? "Moderate from Health" : "Low recovery signals"
                return (score, label)
            }
        }
        return (0, noDataLabel)
    }

    /// 0 when the snapshot has no sleep, HRV or resting heart rate.
    static func fromHealth(_ snapshot: HealthKitDailySnapshot) -> Int {
        guard snapshot.sleepSeconds != nil
            || snapshot.hrvMilliseconds != nil
            || snapshot.restingHeartRateBPM != nil
        else {
            return 0
        }

        var score = 65
        if let sleep = snapshot.sleepSeconds {
            score += sleep >= 25_200 ? 15 : sleep >= 21_600 ? 8 : -8
        }
        if let hrv = snapshot.hrvMilliseconds {
            score += hrv >= 50 ? 10 : hrv >= 35 ? 4 : -6
        }
        if let resting = snapshot.restingHeartRateBPM {
            score += resting <= 55 ? 6 : resting <= 70 ? 2 : -5
        }
        return max(20, min(95, score))
    }
}
