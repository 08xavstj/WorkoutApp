import Foundation
import Testing
@testable import AppCore

/// Arms and forearms in the push / pull / legs / upper / lower week
/// (`WorkoutFocus.armLiftBonus`, `MovementSlot.forearms`).
struct ArmWorkTests {
    let planner = WorkoutPlanner(gym: .commercialKilograms, style: .muscle)

    func slots(_ plan: PlannedWorkout) -> [MovementSlot] {
        plan.exercises.compactMap { ExerciseCatalog.slot(for: $0.exerciseID) }
    }

    @Test func aFortyFiveMinuteUpperDayHasACurlAndATricepsLift() {
        for variant in 0...1 {
            let plan = planner.plan(focus: .upper, minutes: 45, recovery: 70, history: [:], variant: variant)
            #expect(slots(plan).contains(.biceps))
            #expect(slots(plan).contains(.triceps))
            #expect(WorkoutPlanner.estimatedMinutes(plan.exercises, style: .muscle) <= 45)
        }
    }

    @Test func fortyFiveMinutePushAndPullKeepTwoArmLifts() {
        let push = planner.plan(focus: .push, minutes: 45, recovery: 70, history: [:])
        #expect(slots(push).filter { $0 == .triceps }.count == 2)
        let pull = planner.plan(focus: .pull, minutes: 45, recovery: 70, history: [:])
        #expect(slots(pull).contains(.biceps))
        #expect(slots(pull).contains(.hammerCurl))
    }

    @Test func theExtraArmLiftDoesNotCostTheBigLiftsTheirSets() {
        // The small lifts pair up instead (`fit`, `pairSmallFirst`).
        let push = planner.plan(focus: .push, minutes: 45, recovery: 70, history: [:])
        let bench = push.exercises.first { $0.exerciseID == "Barbell_Bench_Press_-_Medium_Grip" }
        #expect((bench?.sets ?? 0) >= 4)
        let pull = planner.plan(focus: .pull, minutes: 45, recovery: 70, history: [:])
        #expect(pull.exercises.filter { ExerciseCatalog.slot(for: $0.exerciseID)?.isCompound == true }.allSatisfy { $0.sets >= 4 })
    }

    @Test func pullAndUpperDaysHaveAForearmLiftFromSixtyMinutes() {
        for focus in [WorkoutFocus.pull, .upper] {
            let plan = planner.plan(focus: focus, minutes: 60, recovery: 70, history: [:], bodyMassKg: 80)
            #expect(slots(plan).contains(.forearms), "\(focus)")
            let forearm = plan.exercises.first { ExerciseCatalog.slot(for: $0.exerciseID) == .forearms }
            #expect(forearm?.load != nil)
        }
        #expect(MuscleCoverage.muscles(for: .forearms).primary == .forearms)
    }

    @Test func noForearmLiftWhereTheGymHasNothingLightEnough() {
        // A barbell-only gym: an empty bar is too heavy to reverse curl, so nothing is planned.
        #expect(!(ExerciseCatalog.options[.forearms] ?? []).contains { $0.load == .barbell })
    }

    @Test func legDaysAreUnchanged() {
        #expect(WorkoutFocus.legs.armLiftBonus(minutes: 60) == 0)
        #expect(WorkoutPlanner.exerciseCount(minutes: 45, focus: .legs) == 5)
        #expect(WorkoutPlanner.exerciseCount(minutes: 30, focus: .push) == 4)
    }
}
