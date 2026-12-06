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
    @ViewBuilder var myPlan: () -> MyPlan
    @ViewBuilder var athletes: () -> Athletes

    var body: some View {
        VStack(spacing: 0) {
            SegmentedPillPicker(values: CoachPlanSegment.allCases, selection: $selection) { $0.rawValue }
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
}
