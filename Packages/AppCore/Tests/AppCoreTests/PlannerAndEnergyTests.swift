import Foundation
import Testing
@testable import AppCore

struct EquipmentTests {
    let gym = GymProfile.commercialPounds

    @Test func barbellLoadsUseRealPlates() {
        let loads = gym.achievableLoads(for: .barbell)
        #expect(loads.first == 45)
        #expect(loads.contains(50))      // 2.5 per side
        #expect(loads.contains(135))     // 45 per side
        #expect(!loads.contains(47.5))   // no 1.25 plates
    }

    @Test func roundsDownToLoadableWeight() {
        #expect(gym.load(atMost: 188, on: .barbell) == 185)
        #expect(gym.load(atMost: 33, on: .dumbbell) == 30)
        #expect(gym.load(atMost: 2, on: .dumbbell) == 5) // lighter than the smallest: use the smallest
    }

    @Test func smallestJumpDependsOnEquipment() {
        #expect(gym.smallestJump(from: 185, on: .barbell) == 5)
        #expect(gym.smallestJump(from: 30, on: .dumbbell) == 5)
        #expect(gym.smallestJump(from: 50, on: .cable) == 10)
        let home = GymProfile.homeDumbbells
        #expect(home.smallestJump(from: 30, on: .dumbbell) == 2.5)
    }

    @Test func plateBreakdownRespectsInventory() {
        #expect(gym.plateBreakdown(total: 225, on: .barbell) == [45, 45])
        #expect(gym.plateBreakdown(total: 185, on: .barbell) == [45, 25])
        #expect(gym.plateBreakdown(total: 45, on: .barbell) == [])
        #expect(gym.plateBreakdown(total: 275, on: .barbell) == [45, 45, 25])
        // Only one pair of 45s here, so 105 per side needs the 35 and a 25.
        var small = gym
        small.plates = [PlateCount(weight: 45, pairs: 1), PlateCount(weight: 35, pairs: 1), PlateCount(weight: 25, pairs: 2)]
        #expect(small.plateBreakdown(total: 255, on: .barbell) == [45, 35, 25])
        #expect(small.plateBreakdown(total: 345, on: .barbell) == nil)
        #expect(gym.plateBreakdown(total: 47, on: .barbell) == nil)
    }

    @Test func kilogramGymUsesSmallPlates() {
        let kg = GymProfile.commercialKilograms
        #expect(kg.smallestJump(from: 60, on: .barbell) == 2.5) // 1.25 per side
    }
}

struct StrainPlannerTests {
    let planner = StrainPlanner()

    @Test func statusAgainstTarget() {
        #expect(planner.status(current: 11.4, target: 14...18) == .below(remaining: 2.6))
        #expect(planner.status(current: 15, target: 14...18) == .inRange)
        #expect(planner.status(current: 19, target: 14...18) == .above)
    }

    @Test func gainsShrinkAsStrainRises() {
        let load = planner.liftingLoad(minutes: 45, rpe: 8)
        #expect(planner.strainGain(current: 24, addedLoad: load) > planner.strainGain(current: 71, addedLoad: load))
    }

    @Test func rankingPrefersOptionsThatLandInRange() {
        let options = [
            StrainPlanner.Option(id: "short", kind: .strength, title: "Short", detail: "", minutes: 15, load: planner.liftingLoad(minutes: 15, rpe: 6)),
            StrainPlanner.Option(id: "push45", kind: .strength, title: "Push", detail: "", minutes: 45, load: planner.liftingLoad(minutes: 45, rpe: 8)),
            StrainPlanner.Option(id: "huge", kind: .strength, title: "Huge", detail: "", minutes: 180, load: planner.liftingLoad(minutes: 180, rpe: 10))
        ]
        // Strain is a percentage; these match 11.4 and 14-18 on the old 0-21 scale.
        let scale = 100.0 / 21
        let target = (14 * scale)...(18 * scale)
        let ranked = planner.rank(options, current: 11.4 * scale, target: target)
        #expect(ranked.first?.id == "push45")
        #expect(ranked.last?.id == "huge")
        #expect(target.contains(ranked[0].landsAt))
    }
}

struct WorkoutPlannerTests {
    @Test func picksExercisesTheGymCanDo() {
        let planner = WorkoutPlanner(gym: .homeDumbbells)
        let plan = planner.plan(focus: .push, minutes: 45, recovery: 80, history: [:])
        // Five, and the second triceps lift (`WorkoutFocus.armLiftBonus`).
        #expect(plan.exercises.count == 6)
        #expect(plan.exercises.allSatisfy { $0.loadKind == nil || $0.loadKind == .dumbbell })
        #expect(plan.exercises.first?.exerciseID == "Dumbbell_Bench_Press")
    }

    @Test func shorterSessionsHaveFewerExercises() {
        let planner = WorkoutPlanner(gym: .commercialPounds)
        // 30 min: squat, Romanian deadlift, leg extension and leg curl (the two small lifts at two sets).
        #expect(planner.plan(focus: .legs, minutes: 30, recovery: nil, history: [:]).exercises.count == 4)
        #expect(planner.plan(focus: .legs, minutes: 60, recovery: nil, history: [:]).exercises.count == 6)
    }

    @Test func suggestedLoadIsLoadableAndProgresses() {
        let planner = WorkoutPlanner(gym: .commercialPounds)
        // 185 x 8 at RPE 7 last time: e1RM ≈ 234.
        let history = ExerciseHistory(bestEstimatedOneRepMax: 234, lastWeight: 185, lastReps: 8, lastRPE: 7, lastDate: .now)
        let load = planner.suggestedLoad(history: history, reps: 6...8, rpe: 8, kind: .barbell)
        #expect(load == 190) // beat the range at an easier effort → next 5 lb jump
        let plan = planner.plan(focus: .push, minutes: 45, recovery: 80, history: ["Barbell_Bench_Press_-_Medium_Grip": history])
        #expect(plan.exercises.first?.load == 190)
        #expect(plan.exercises.first?.note == "45 + 25 + 2.5 lb per side")
    }

    @Test func focusRotatesAwayFromWhatWasJustTrained() {
        #expect(WorkoutPlanner.suggestedFocus(recentExerciseIDs: []) == .push)
        #expect(WorkoutPlanner.suggestedFocus(recentExerciseIDs: ["Barbell_Bench_Press_-_Medium_Grip"]) == .pull)
        #expect(WorkoutPlanner.suggestedFocus(recentExerciseIDs: ["Pullups", "Barbell_Bench_Press_-_Medium_Grip"]) == .legs)
    }

    @Test func recoverySetsEffort() {
        #expect(WorkoutPlanner.targetRPE(recovery: 20) < WorkoutPlanner.targetRPE(recovery: 90))
    }
}

struct TrainingLoadTests {
    @Test func calibratesWithLittleHistory() {
        let result = TrainingLoadCalculator().evaluate(dailyLoads: [50, 60])
        #expect(result.status == .calibrating)
    }

    @Test func steadyTrainingIsSteady() {
        let result = TrainingLoadCalculator().evaluate(dailyLoads: Array(repeating: 80, count: 28))
        #expect(result.status == .steady)
        #expect(result.usual.contains(result.value))
    }

    @Test func suddenJumpIsASpike() {
        let loads = Array(repeating: 40.0, count: 21) + Array(repeating: 150.0, count: 7)
        #expect(TrainingLoadCalculator().evaluate(dailyLoads: loads).status == .spike)
    }

    @Test func easyWeekIsLighter() {
        let loads = Array(repeating: 80.0, count: 21) + Array(repeating: 20.0, count: 7)
        #expect(TrainingLoadCalculator().evaluate(dailyLoads: loads).status == .lighter)
    }

    @Test func usualLeavesOutThisWeek() {
        // 40% more than the 3 weeks before. With this week inside the 4-week
        // average (coupled), the ratio would read 1.27 and look "steady".
        let loads = Array(repeating: 40.0, count: 21) + Array(repeating: 56.0, count: 7)
        let result = TrainingLoadCalculator().evaluate(dailyLoads: loads)
        #expect(abs((result.ratio ?? 0) - 1.4) < 1e-9)
        #expect(result.status == .building)
    }

    @Test func uncoupledRatioIsNotCapped() {
        // Coupled ratios can't pass 2 with 14 days of data; uncoupled ones can.
        let loads = Array(repeating: 20.0, count: 7) + Array(repeating: 80.0, count: 7)
        let result = TrainingLoadCalculator().evaluate(dailyLoads: loads)
        #expect(abs((result.ratio ?? 0) - 4) < 1e-9)
        #expect(result.status == .spike)
    }

    @Test func trendDirection() {
        #expect(Biomarkers.trend([170, 169, 168, 167, 166]) == .decreasing)
        #expect(Biomarkers.trend([50, 52, 55, 57, 60]) == .increasing)
        #expect(Biomarkers.trend([60, 60.1, 59.9, 60]) == .stable)
    }
}

struct EnergyTests {
    @Test func watchRestingCaloriesReplaceTheFormula() {
        let body = EnergyCalculator.Body(weightKg: 80, heightCm: 180, age: 30, sex: .male)
        let profile = HeartRateProfile(age: 30, sex: .male, restingHeartRate: 60)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let noon = start.addingTimeInterval(12 * 3600)
        let calculator = EnergyCalculator()
        let measured = calculator.estimate(body: body, profile: profile, heartRate: [], strengthSessions: [],
                                           stepsOutsideWorkouts: 0, intake: nil, dayStart: start, now: noon,
                                           measuredRestingPerDay: 1700)
        #expect(measured.restingFullDay == 1700)
        #expect(abs(measured.restingSoFar - 850) < 0.001)
        let implausible = calculator.estimate(body: body, profile: profile, heartRate: [], strengthSessions: [],
                                              stepsOutsideWorkouts: 0, intake: nil, dayStart: start, now: noon,
                                              measuredRestingPerDay: 200)
        #expect(implausible.restingFullDay == calculator.bmr(body).kcal)
    }

    let calc = EnergyCalculator()
    let body = EnergyCalculator.Body(weightKg: 74.3, heightCm: 180, age: 30, sex: .male)

    @Test func mifflinStJeor() {
        // 10*74.3 + 6.25*180 - 5*30 + 5 = 1723
        #expect(abs(calc.bmr(body).kcal - 1723) < 0.5)
    }

    @Test func katchMcArdleOnlyWithClinicalBodyFat() {
        // A smart-scale body-fat reading (±5-8 points) doesn't switch the equation.
        var scale = body
        scale.bodyFatPercent = 13.3
        #expect(calc.bmr(scale).method == "Mifflin-St Jeor")
        #expect(abs(calc.bmr(scale).kcal - 1723) < 0.5)
        // DXA or clinic body fat does.
        var clinic = scale
        clinic.bodyFatIsClinical = true
        let result = calc.bmr(clinic)
        #expect(result.method == "Katch-McArdle")
        #expect(abs(result.kcal - (370 + 21.6 * 74.3 * 0.867)) < 0.5)
    }

    @Test func stepCaloriesFollowTheACSMWalkingEquation() {
        #expect(calc.kcalPerStepPerKg == 0.00042)
        // 8,000 everyday steps at 74.3 kg ≈ 250 kcal (was ≈ 339 at the old 0.00057).
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let result = calc.estimate(body: body, profile: HeartRateProfile(age: 30, sex: .male, restingHeartRate: 55),
                                   heartRate: [], strengthSessions: [], stepsOutsideWorkouts: 8000, intake: nil,
                                   dayStart: start, now: start.addingTimeInterval(3600))
        #expect(abs(result.everydayMovement - 8000 * 0.00042 * 74.3) < 0.01)
    }

    @Test func digestionFromMacrosWhenLogged() {
        // Westerterp 2004: 25% of protein kcal, 7.5% of carb kcal, 2% of fat kcal.
        let macros = EnergyCalculator.Macros(proteinGrams: 180, carbsGrams: 240, fatGrams: 80) // 720 + 960 + 720 = 2400 kcal
        #expect(abs(calc.digestion(intake: 2400, macros: macros) - (180 + 72 + 14.4)) < 0.001)
        // Calories the macros don't explain (alcohol, say) get the 10% rule.
        #expect(abs(calc.digestion(intake: 2600, macros: macros) - (266.4 + 20)) < 0.001)
        // No macros: 10% of intake.
        #expect(calc.digestion(intake: 2400, macros: nil) == 240)
        #expect(calc.digestion(intake: nil, macros: nil) == 0)
        // From a logged day; nil when nothing but calories was logged.
        let day = NutritionDay(date: Date(timeIntervalSince1970: 1_800_000_000), calories: 2400, proteinGrams: 180, carbsGrams: 240, fatGrams: 80)
        #expect(EnergyCalculator.Macros(day) == macros)
        #expect(EnergyCalculator.Macros(NutritionDay(date: day.date, calories: 2400)) == nil)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let result = calc.estimate(body: body, profile: HeartRateProfile(age: 30, sex: .male, restingHeartRate: 55),
                                   heartRate: [], strengthSessions: [], stepsOutsideWorkouts: 0, intake: 2400, macros: macros,
                                   dayStart: start, now: start.addingTimeInterval(3600))
        #expect(result.digestionFromMacros)
        #expect(abs(result.digestion - 266.4) < 0.001)
        #expect(EnergyCalculator.accuracyNote.contains("±15-25%"))
    }

    @Test func keytelRisesWithHeartRate() {
        #expect(calc.keytelKcalPerMinute(bpm: 160, body: body) > calc.keytelKcalPerMinute(bpm: 120, body: body))
        // About 14 kcal/min at 150 bpm for this person.
        #expect((10...15).contains(calc.keytelKcalPerMinute(bpm: 150, body: body)))
    }

    @Test func fullDayEstimateIsPlausible() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let profile = HeartRateProfile(age: 30, sex: .male, restingHeartRate: 55)
        // 40 minutes running at 150 bpm.
        let run = (0...40).map { HeartRateSample(date: start.addingTimeInterval(36_000 + Double($0) * 60), bpm: 150) }
        let result = calc.estimate(
            body: body, profile: profile, heartRate: run, strengthSessions: [],
            stepsOutsideWorkouts: 8000, intake: 2400, dayStart: start, now: start.addingTimeInterval(86_399)
        )
        // The run's steps aren't counted twice (heart rate already covers them).
        #expect((2450...3300).contains(result.projectedTotal))
        #expect(result.everydayMovement < 8000 * calc.kcalPerStepPerKg * body.weightKg)
        #expect(result.digestion == 240)
        #expect(result.balance! < 0)
    }

    @Test func oneRaisedReadingBeforeASyncGapIsTwoMinutes() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let profile = HeartRateProfile(age: 30, sex: .male, restingHeartRate: 55)
        let samples = [HeartRateSample(date: start, bpm: 150), HeartRateSample(date: start.addingTimeInterval(540), bpm: 70)]
        let result = calc.estimate(body: body, profile: profile, heartRate: samples, strengthSessions: [],
                                   stepsOutsideWorkouts: 0, intake: nil, dayStart: start, now: start.addingTimeInterval(3600))
        let perMinute = calc.keytelKcalPerMinute(bpm: 150, body: body) - calc.bmr(body).kcal / 1440
        #expect(abs(result.exercise - 2 * perMinute) < 0.5)
    }

    @Test func sessionLeftRunningIsCapped() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = StrengthSessionSummary(start: start, end: start.addingTimeInterval(10 * 3600), sessionRPE: 8)
        let result = calc.estimate(
            body: body, profile: HeartRateProfile(age: 30, sex: .male, restingHeartRate: 55),
            heartRate: [], strengthSessions: [session], stepsOutsideWorkouts: 0, intake: nil,
            dayStart: start, now: start.addingTimeInterval(11 * 3600)
        )
        // Changed on purpose (numbers audit N1a): METs rise in a straight line from
        // 3.5 at session RPE 5 to 6.0 at RPE 9, so RPE 8 is 5.375 METs (it was a
        // step to 6.0 at RPE 7). Still capped at 3 hours.
        #expect(abs(result.exercise - 3 * 4.375 * 74.3) < 0.5)
    }

    @Test func liftingFloorAppliesWhenHeartRateIsLow() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = StrengthSessionSummary(start: start, end: start.addingTimeInterval(3600), sessionRPE: 8)
        let result = calc.estimate(
            body: body, profile: HeartRateProfile(age: 30, sex: .male, restingHeartRate: 55),
            heartRate: [], strengthSessions: [session], stepsOutsideWorkouts: 0, intake: nil,
            dayStart: start, now: start.addingTimeInterval(7200)
        )
        // Changed on purpose (numbers audit N1a): RPE 8 is 5.375 METs on the line, not the 6.0 step.
        #expect(abs(result.exercise - 4.375 * 74.3) < 0.5) // (5.375 - 1) METs × kg × 1 h
    }
}

struct PlannerResearchTests {
    let planner = WorkoutPlanner(gym: .commercialPounds)

    @Test func sessionsFitTheTimePicked() {
        for minutes in [20, 30, 45, 60] {
            let plan = planner.plan(focus: .legs, minutes: minutes, recovery: 70, history: [:])
            #expect(WorkoutPlanner.estimatedMinutes(plan.exercises) <= minutes)
            #expect(plan.exercises.count >= (minutes < 30 ? 2 : 3))
            #expect(plan.exercises.allSatisfy { $0.sets >= WorkoutPlanner.minimumSetsWhenShort })
        }
    }

    @Test func fitTrimsTheExerciseWithMostSetsFirst() {
        var exercises = [
            PlannedExercise(exerciseID: "Barbell_Squat", name: "Squat", sets: 4, reps: 6...8, rpe: 8, load: nil, loadKind: .barbell, note: nil),
            PlannedExercise(exerciseID: "Leg_Extensions", name: "Leg Extension", sets: 4, reps: 10...12, rpe: 9, load: nil, loadKind: .machine, note: nil),
            PlannedExercise(exerciseID: "Standing_Calf_Raises", name: "Calf Raise", sets: 3, reps: 10...12, rpe: 9, load: nil, loadKind: .machine, note: nil),
        ]
        let before = WorkoutPlanner.estimatedMinutes(exercises)
        WorkoutPlanner.fit(&exercises, minutes: before - 1)
        // The later of the two 4-set exercises loses a set; the main lift keeps its sets.
        #expect(exercises[0].sets == 4)
        #expect(exercises[1].sets == 3)
        #expect(exercises.count == 3)
    }

    @Test func bigJumpsNeedExtraRepsFirst() {
        // Dumbbells go 5 lb at a time: from 20 lb, the next jump is 25%.
        let gym = GymProfile.commercialPounds
        let planner = WorkoutPlanner(gym: gym)
        let topOfRange = ExerciseHistory(bestEstimatedOneRepMax: 32, lastWeight: 20, lastReps: 12, lastRPE: 9, lastDate: .now)
        #expect(planner.suggestedLoad(history: topOfRange, reps: 10...12, rpe: 9, kind: .dumbbell) == 20)
        let note = planner.notes(load: 20, history: topOfRange, reps: 10...12, rpe: 9, kind: .dumbbell)
        #expect(note?.contains("big jump") == true)
        let earned = ExerciseHistory(bestEstimatedOneRepMax: 34, lastWeight: 20, lastReps: 14, lastRPE: 9, lastDate: .now)
        #expect(planner.suggestedLoad(history: earned, reps: 10...12, rpe: 9, kind: .dumbbell) == 25)
    }

    @Test func routineJumpsProgressAtTheTopOfTheRange() {
        // A barbell at 185 lb: the next 5 lb is under 3%, so the top of the range is enough.
        let history = ExerciseHistory(bestEstimatedOneRepMax: 234, lastWeight: 185, lastReps: 8, lastRPE: 8, lastDate: .now)
        #expect(planner.suggestedLoad(history: history, reps: 6...8, rpe: 8, kind: .barbell) == 190)
    }

    @Test func stretchPositionExercisesComeFirst() {
        #expect(ExerciseCatalog.options[.triceps]?.first?.id == "Cable_Rope_Overhead_Triceps_Extension")
        #expect(ExerciseCatalog.options[.legCurl]?.first?.id == "Seated_Leg_Curl")
    }
}
