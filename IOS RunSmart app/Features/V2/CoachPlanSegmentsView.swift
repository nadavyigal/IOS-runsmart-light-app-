import SwiftUI

/// P4.1: the two parts of Plan for a coach who also runs.
enum CoachPlanSegment: String, CaseIterable, Identifiable, Hashable {
    case myPlan = "My plan"
    case athletes = "Athletes"

    var id: String { rawValue }
}

/// P4.1: Plan for a coach with a plan of their own. My plan is the athlete's Plan screen,
/// unchanged; Athletes is the coach's athlete list. The pills sit above both.
struct CoachPlanSegmentsView<MyPlan: View, Athletes: View>: View {
    @Binding var selection: CoachPlanSegment
    /// P4.3: "Athletes · 14" once the roster has loaded; nil shows "Athletes".
    var athleteCount: Int? = nil
    @ViewBuilder var myPlan: () -> MyPlan
    @ViewBuilder var athletes: () -> Athletes

    var body: some View {
        VStack(spacing: 0) {
            SegmentedPillPicker(values: CoachPlanSegment.allCases, selection: $selection) { label(for: $0) }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 4)
                .accessibilityIdentifier("coach-plan-segments")
            switch selection {
            case .myPlan: myPlan()
            case .athletes: athletes()
            }
        }
    }

    private func label(for segment: CoachPlanSegment) -> String {
        guard segment == .athletes, let athleteCount else { return segment.rawValue }
        return "\(segment.rawValue) · \(athleteCount)"
    }
}
