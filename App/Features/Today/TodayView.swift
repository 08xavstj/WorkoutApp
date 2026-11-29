import SwiftUI
import SwiftData
import AppCore

/// Today: how am I today, and what's the one thing to do next? Five blocks
/// on a normal day (docs/research/ux-audit.md 4.6, with the Decisions):
/// an alert slot (at most one), "Finish setting up" until it's done, the
/// Scores card (primary), Up next, Nutrition, a Conditions row on days the
/// weather matters, and the Health Monitor. Less, better-ordered information
/// helped lay readers understand and choose (Peters et al., Med Care Res Rev
/// 2007; ux-audit.md P7, P16, P20).
///
/// Moved off Today, still reachable: today's range and suggestions (Strain
/// ring › Strain sheet), sleep debt (Sleep ring and the bed-by Up next row),
/// this week's plan and consistency (Fitness › This week), the coach
/// suggestions (Coach tab), the full medication list (Health › Records, the
/// Log tab, Settings), and four more monitor tiles (Health › All measures).
struct TodayView: View {
    let askCoach: (String) -> Void

    @Environment(DailyMetricsModel.self) private var metrics
    @Environment(AppRefresher.self) private var refresher
    @Environment(\.healthClient) private var health
    @Query(sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]
    @Query(sort: \HRVReading.date, order: .reverse) private var hrvReadings: [HRVReading]
    @State private var showingHRVEntry = false
    /// Caffeine, protein and movement from Apple Health, for Up next and Nutrition.
    @State private var habits = TodayHabits()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    AlertSlot()
                    TravelGymChip() // "Training at: Hotel gym · until Sun" on a trip (`GymsView`)
                    TravelZoneCard() // jet lag after a 5 h+ time-zone shift (`TravelShift`)
                    ProfileSetupCard() // sex, age, height or weight missing (ProfileBasicsView)
                    TodaySetupCard()
                    ScoresCard(sessions: sessions, askCoach: askCoach)
                    UpNextCard(habits: habits)
                    NutritionCard(habits: habits)
                    ConditionsRow()
                    HealthMonitor(onEnterHRV: { showingHRVEntry = true })
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
                .lockedToScreenWidth()
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .background(alignment: .top) {
                TopGlow(colors: [Theme.Wash.peach, Theme.Wash.butter, Theme.Wash.sky])
            }
            .background(Theme.background)
            .navigationTitle("Today")
            .navigationSubtitle(Text(subtitle))
            .tabToolbar()
            .refreshable { await refresher.refresh() }
            .sheet(isPresented: $showingHRVEntry) {
                HRVEntrySheet(existing: hrvReadings.first { Calendar.current.isDateInToday($0.date) })
                    .presentationDetents([.medium])
                    .presentationBackground(Theme.background)
            }
            .task(id: habitsKey) { await loadHabits() }
            .modifier(WeeklyReviewReminderSync())
            // A travel gym ended: keep it for next time or delete it.
            .travelGymEndedPrompt()
        }
    }

    /// The date and sync status under the large title. Pull down to refresh.
    private var subtitle: String {
        let date = Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day())
        if metrics.isLoading {
            return "\(date) · Syncing"
        }
        if let lastUpdated = metrics.lastUpdated {
            // Under a minute reads "just now" (the relative style can say "in 0 seconds").
            if Date.now.timeIntervalSince(lastUpdated) < 60 { return "\(date) · Updated just now" }
            return "\(date) · Updated \(lastUpdated.formatted(.relative(presentation: .named)))"
        }
        return "\(date) · Not synced yet"
    }

    /// Reloads caffeine, protein and steps when food or steps change.
    private var habitsKey: String {
        "\(metrics.nutritionToday?.proteinGrams ?? 0)|\(metrics.steps ?? 0)"
    }

    private func loadHabits() async {
        guard let health else { return }
        await habits.load(health: health, metrics: metrics)
    }
}

/// Keeps the Monday review reminder ("review|weekly") in step with its
/// settings. It ran on the This week card when that was on Home; kept here so
/// it still follows Settings now that the card lives on Fitness.
private struct WeeklyReviewReminderSync: ViewModifier {
    @Environment(UserSettings.self) private var settings

    func body(content: Content) -> some View {
        content
            .task(id: "\(settings.weeklyReviewOn)|\(settings.weeklyReviewMinutes)") {
                await Reminders.scheduleWeeklyReview(enabled: settings.weeklyReviewOn, minutes: settings.weeklyReviewMinutes)
            }
    }
}

// MARK: - Finish setting up

/// One "Finish setting up" checklist instead of separate prompts for goals,
/// city, gym and plan, shown until everything is set up and hideable with
/// "Not now" (ux-audit.md 4.6, H7; HIG Onboarding: postpone nonessential
/// setup, P9). Goals, city and gym equipment are also in Settings; the plan
/// is in Fitness › This week.
private struct TodaySetupCard: View {
    @Environment(UserSettings.self) private var settings
    @Environment(GymStore.self) private var gym
    @Environment(WeeklyPlanStore.self) private var plans
    @Environment(AppRouter.self) private var router
    @AppStorage("todaySetupDismissed") private var dismissed = false
    @State private var step: SetupStep?

    private enum SetupStep: String, Identifiable {
        case goals, city, gym, plan
        var id: String { rawValue }
    }

    var body: some View {
        Group {
            if !dismissed {
                card
            }
        }
        .sheet(item: $step) { step in
            switch step {
            case .goals: GoalsView()
            case .city: LocationPicker()
            case .gym: MyGymView()
            case .plan: EmptyView()
            }
        }
    }

    @ViewBuilder
    private var card: some View {
        let items = self.items
        if let next = items.first(where: { !$0.isDone }).flatMap({ SetupStep(rawValue: $0.id) }) {
            VStack(alignment: .trailing, spacing: 0) {
                SetupChecklistCard(items: items, buttonTitle: Self.buttonTitle(next)) {
                    open(next)
                }
                Button("Not now") { dismissed = true }
                    .buttonStyle(.plain)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                    .accessibilityHint("Hides this card. Goals, city and gym equipment are also in Settings.")
            }
        }
    }

    private var items: [SetupChecklistCard.Item] {
        [
            .init(id: SetupStep.goals.rawValue, title: "Set your goals",
                  detail: "Sets your calories, protein and workouts.", systemImage: "target", isDone: settings.goalsSet),
            .init(id: SetupStep.city.rawValue, title: "Add your city",
                  detail: "Weather, air quality and daylight for smarter coaching.", systemImage: "location", isDone: settings.hasLocation),
            .init(id: SetupStep.gym.rawValue, title: "Add your gym equipment",
                  detail: "Workouts only use what your gym has.", systemImage: "dumbbell", isDone: gym.isConfigured),
            .init(id: SetupStep.plan.rawValue, title: "Plan your training week",
                  detail: "Pick your days and a time.", systemImage: "calendar", isDone: !plans.plans.isEmpty),
        ]
    }

    private static func buttonTitle(_ step: SetupStep) -> String {
        switch step {
        case .goals: "Set your goals"
        case .city: "Add your city"
        case .gym: "Add your gym equipment"
        case .plan: "Plan your week"
        }
    }

    private func open(_ next: SetupStep) {
        if next == .plan {
            // This week's plan is an app-level sheet (`AppRouter.showWeeklyPlan`).
            router.showWeeklyPlan = true
        } else {
            step = next
        }
    }
}

// MARK: - Nutrition

/// Calories as a flexible band, never a daily "over" in red: daily deficit
/// judgement adds burden, and calorie counting correlates with eating-
/// disorder symptoms in some users (Simpson & Mazzeo 2017; Levinson 2017,
/// cited from memory in docs/research/behaviour-change.md). The weekly
/// average is what moves weight. "Hide calories" in Settings leaves protein
/// and fibre only. Water is a fourth bar only when water is logged; its
/// target is in the water sheet (ux-audit.md 4.6, H7).
private struct NutritionCard: View {
    let habits: TodayHabits

    @Environment(DailyMetricsModel.self) private var metrics
    @Environment(UserSettings.self) private var settings
    @State private var showingDetails = false

    /// One line: calories and protein against their targets. The food app
    /// (Cronometer) is the logger, so Today only says where the day stands;
    /// macros, water, vitamins and how the target is worked out are one tap
    /// away (cleanup-2026-11.md B; rule 5: a measure is on Today only if it
    /// changes what you do today). Warnings still show here when they apply.
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                showingDetails = true
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        CardLabel(text: "Nutrition")
                        Text(summary)
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows macros, water and how the target is worked out")
            .accessibilityIdentifier("today-nutrition") // UI tests (ScreenshotTests)
            WeightPaceLine()
            // Target reached: hold there, and one line on a lasting regain (`WeightHold`).
            WeightHoldLine()
            if settings.hideCalories {
                HiddenCaloriesSafetyLines()
            }
        }
        .card()
        .sheet(isPresented: $showingDetails) {
            CalorieDetailsSheet(habits: habits)
                .presentationDetents([.medium, .large])
                .presentationBackground(Theme.background)
        }
    }

    /// "570 of 2,250 kcal · protein 34 of 177 g"; protein only with calories hidden.
    private var summary: String {
        let food = metrics.nutritionToday
        guard let food, !food.isEmpty else {
            return "No food logged yet" + (metrics.proteinTarget.map { " · protein goal \(whole($0)) g" } ?? "")
        }
        var parts: [String] = []
        if !settings.hideCalories, let eaten = food.calories {
            let target = metrics.calorieTarget.map { " of \(whole($0).formatted())" } ?? ""
            parts.append("\(whole(eaten).formatted())\(target) kcal")
        }
        if let protein = food.proteinGrams {
            let target = metrics.proteinTarget.map { " of \(whole($0))" } ?? ""
            parts.append("\(parts.isEmpty ? "Protein" : "protein") \(whole(protein))\(target) g")
        }
        return parts.isEmpty ? "Logged today" : parts.joined(separator: " · ")
    }
}

/// Weight changing too fast for the goal (`WeightPace`), from the old Daily
/// habits card; shown only when it applies.
private struct WeightPaceLine: View {
    @Environment(DailyMetricsModel.self) private var metrics

    var body: some View {
        if let pace = TodayHabits.weightMessage(metrics: metrics) {
            Label {
                Text("Weight is changing fast. " + pace)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "scalemass.fill")
                    .foregroundStyle(Theme.recoveryModerateText)
            }
        }
    }
}

/// Protein against its goal, then carbs and fat (or fibre when calories are
/// hidden), and water when it's logged.
private struct MacroBars: View {
    let food: NutritionDay

    @Environment(DailyMetricsModel.self) private var metrics
    @Environment(UserSettings.self) private var settings

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            MacroColumn(label: "Protein", grams: food.proteinGrams, goal: metrics.proteinTarget, color: Theme.nutrition)
            if settings.hideCalories {
                // The app's fibre target, 29 g: the top of the 25-29 g/day band
                // where the benefit sits (Reynolds et al., Lancet 2019).
                MacroColumn(label: "Fibre", grams: food.fiberGrams,
                            goal: Micronutrients.Nutrient.fiber.target(settings.sex, age: settings.age), color: Theme.oxygen)
            } else {
                // Carb and fat targets from the calorie split (`MacroSplit`; Helms 2014),
                // the same numbers `MacroTargetsLine` names, with their floors.
                MacroColumn(label: "Carbs", grams: food.carbsGrams, goal: metrics.macroSplit?.carbsGrams, color: Theme.strain)
                MacroColumn(label: "Fat", grams: food.fatGrams, goal: metrics.macroSplit?.fatGrams, color: Theme.sleep)
            }
            if food.waterLiters ?? 0 > 0 {
                WaterColumn()
            }
        }
    }
}

/// One line when protein was lowered to fit the calories (`MacroSplit`;
/// Helms 2014; Morton 2018). The targets themselves are on the bars above,
/// so they aren't repeated as text (QA round 4).
private struct MacroTargetsLine: View {
    @Environment(DailyMetricsModel.self) private var metrics

    var body: some View {
        if let note = metrics.macroSplit?.capNote {
            Text(note)
                .font(Theme.Typography.context)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// No food today: one row, no paragraph (ux-audit.md 4.6).
private struct NoFoodRow: View {
    let proteinTarget: Double?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "fork.knife.circle.fill")
                .font(.title2)
                .foregroundStyle(Theme.nutrition)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("No food logged yet" + (proteinTarget.map { " · Protein goal \(whole($0)) g" } ?? ""))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.primaryText)
                Text("Meals from your food app show up here via Apple Health.")
                    .font(Theme.Typography.context)
                    .foregroundStyle(Theme.secondaryText)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Today's intake against the daily target and its flexible band. Only
/// today is available here (`DailyMetricsModel` keeps no intake history), so
/// the number is shown without a verdict and the weekly view is noted.
private struct CaloriesToday: View {
    @Environment(DailyMetricsModel.self) private var metrics
    /// The number inside the ring, 24 pt at the default size, scaled (ux-audit.md 4.5).
    @ScaledMetric(relativeTo: .title2) private var eatenSize: CGFloat = 24

    var body: some View {
        if let summary = metrics.calories, let target = metrics.calorieTarget {
            let eaten = summary.eaten ?? 0
            // ±10% flexible band: flexible targets kept more fat-free mass than
            // rigid ones for the same fat loss (Conlin et al., JISSN 2021; see `CalorieBand`).
            let band = GoalPlanner.calorieBand(target: target)
            HStack(alignment: .center, spacing: 20) {
                GradientRing(
                    progress: eaten / max(target, 1),
                    colors: Theme.nutritionColors,
                    lineWidth: 13
                ) {
                    VStack(spacing: 0) {
                        Text(whole(eaten).formatted())
                            .font(.system(size: eatenSize, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Theme.primaryText)
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                        Text("kcal eaten")
                            .font(.caption2)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .padding(.horizontal, 14)
                }
                .frame(width: 124, height: 124)
                .accessibilityElement(children: .combine)
                // One target and its range in a line; the reasoning lives in the details sheet (ⓘ).
                VStack(alignment: .leading, spacing: 6) {
                    CalorieLine(icon: "target", color: Theme.nutrition, label: metrics.goals == nil ? "Maintenance" : "Daily target",
                                text: "\(whole(target).formatted()) kcal")
                    Text("On target from \(whole(band.lowerBound).formatted()) to \(whole(band.upperBound).formatted()); the weekly average is what counts.")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else {
            Text("Add your weight in Apple Health (or Settings) to see calories burned.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
        }
    }
}

private struct CalorieLine: View {
    let icon: String
    let color: Color
    let label: String
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.footnote.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(color.gradient, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                Text(text)
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(Theme.primaryText)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One bar: a label, the value (against a goal when there is one) and a fill.
private struct MacroColumn: View {
    let label: String
    let text: String
    /// 0...1
    let fraction: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
            Text(text)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.track)
                    Capsule()
                        .fill(color.gradient)
                        .frame(width: max(6, geo.size.width * min(1, max(0, fraction))))
                }
            }
            .frame(height: 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

extension MacroColumn {
    /// Grams against an optional goal; without one the bar is relative to the value.
    /// A nutrient the food app didn't send shows "--", not a zero.
    init(label: String, grams: Double?, goal: Double?, color: Color) {
        let shown = grams.map { "\(whole($0))" } ?? "--"
        let value = grams ?? 0
        self.init(
            label: label,
            text: goal.map { "\(shown)/\(whole($0)) g" } ?? "\(shown) g",
            fraction: value / max(goal ?? max(value, 1) * 1.2, 1),
            color: color
        )
    }
}

// MARK: - Water

/// Today's water against the day's target (`Hydration`): sex-based base,
/// plus training and heat.
private struct HydrationNumbers {
    let drank: Double
    let target: Hydration.Target
    let assessment: Hydration.Assessment

    init(metrics: DailyMetricsModel, conditions: ConditionsModel, settings: UserSettings) {
        drank = metrics.nutritionToday?.waterLiters ?? 0
        let exerciseMinutes = Double(metrics.activities.map(\.minutes).reduce(0, +))
        target = Hydration.target(sex: settings.sex, exerciseMinutes: exerciseMinutes, feelsLikeC: conditions.current?.feelsLike)
        assessment = Hydration.assess(drank: drank, target: target, hour: Calendar.current.component(.hour, from: .now))
    }

    var color: Color {
        switch assessment.status {
        case .logged: Theme.oxygen
        case .high: Theme.recoveryModerate
        }
    }
}

/// Water as the Nutrition card's fourth bar; tap for the target.
private struct WaterColumn: View {
    @Environment(DailyMetricsModel.self) private var metrics
    @Environment(ConditionsModel.self) private var conditions
    @Environment(UserSettings.self) private var settings
    @State private var showingWater = false

    var body: some View {
        let water = HydrationNumbers(metrics: metrics, conditions: conditions, settings: settings)
        Button { showingWater = true } label: {
            MacroColumn(
                label: "Water",
                text: "\(water.drank.formatted(.number.precision(.fractionLength(1))))/\(water.target.liters.formatted(.number.precision(.fractionLength(1)))) L",
                fraction: water.drank / max(water.target.liters, 0.1),
                color: Theme.oxygen
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows today's water target")
        .sheet(isPresented: $showingWater) {
            WaterDetailsSheet()
                .presentationDetents([.medium, .large])
                .presentationBackground(Theme.background)
        }
    }
}

/// Today's water in detail: the litres logged, what they mean and
/// where the target comes from (was Home's water card).
private struct WaterDetailsSheet: View {
    @Environment(DailyMetricsModel.self) private var metrics
    @Environment(ConditionsModel.self) private var conditions
    @Environment(UserSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let water = HydrationNumbers(metrics: metrics, conditions: conditions, settings: settings)
        NavigationStack {
            ScrollView {
                WaterDetailsCard(water: water)
                    .padding()
                    .lockedToScreenWidth()
            }
            .background(Theme.background)
            .navigationTitle("Water")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct WaterDetailsCard: View {
    let water: HydrationNumbers

    var body: some View {
        let target = water.target
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                CardLabel(text: "Water today")
                Spacer()
                // Litres with no status; only "Very high" is flagged (evidence audit, should-change 3).
                if water.assessment.status == .high {
                    Chip(text: water.assessment.status.rawValue, color: water.color)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(water.drank.formatted(.number.precision(.fractionLength(1))))
                    .heroNumberFont()
                    .foregroundStyle(Theme.primaryText)
                Text("of \(target.liters.formatted(.number.precision(.fractionLength(1)))) L")
                    .font(.headline)
                    .foregroundStyle(Theme.secondaryText)
            }
            .accessibilityElement(children: .combine)
            WaterPaceBar(drank: water.drank, target: target.liters)
            ForEach(water.assessment.effects, id: \.self) { effect in
                Text(effect)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Target \(target.base.formatted()) L\(target.exercise > 0 ? " + \(target.exercise.formatted(.number.precision(.fractionLength(1)))) L training" : "")\(target.heat > 0 ? " + \(target.heat.formatted()) L heat" : ""). A typical intake, not a requirement.")
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }
}

/// The water bar against the day's typical intake. No pace mark: a gap to
/// it mostly measured logging (evidence audit, should-change 3).
private struct WaterPaceBar: View {
    let drank: Double
    let target: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                Capsule()
                    .fill(LinearGradient(colors: Theme.oxygenColors, startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(10, geo.size.width * min(1, drank / max(target, 0.1))))
            }
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}

// MARK: - Calorie details

/// Where each calorie number comes from.
private struct CalorieDetailsSheet: View {
    let habits: TodayHabits
    @Environment(DailyMetricsModel.self) private var metrics
    @Environment(CheckInStore.self) private var checkIns
    @Environment(UserSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    /// "+0.25 kg/week" or "+0.55 lb/week": stored in kg, shown in the user's unit.
    private func weeklyChangeText(_ kilograms: Double) -> String {
        let unit = settings.weightUnit
        let value = unit.display(kilograms)
        let sign = value >= 0 ? "+" : ""
        return sign + value.formatted(.number.precision(.fractionLength(2))) + " " + unit.rawValue + "/week"
    }

    /// "1.2 kg" or "2.6 lb".
    private func weightText(_ kilograms: Double) -> String {
        settings.weightUnit.display(kilograms).formatted(.number.precision(.fractionLength(1))) + " " + settings.weightUnit.rawValue
    }

    var body: some View {
        NavigationStack {
            List {
                // Today first: what the card on Today used to hold.
                Section {
                    if !settings.hideCalories {
                        CaloriesToday()
                    }
                    if let food = metrics.nutritionToday, !food.isEmpty {
                        MacroBars(food: food)
                        if !settings.hideCalories {
                            MacroTargetsLine()
                        }
                        if let line = habits.proteinLine(metrics: metrics) {
                            // Protein per meal (`ProteinMeals`).
                            Text(line)
                                .font(Theme.Typography.context)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        // Vitamins and minerals this week (`Micronutrients`), once 4 days are logged.
                        if let line = Micronutrients.summaryLine(findings: metrics.micronutrients) {
                            NavigationLink { MicronutrientsPage() } label: {
                                Text(line)
                            }
                            .accessibilityHint("Shows what to fix in your diet")
                            .accessibilityIdentifier("today-vitamins") // UI tests (ScreenshotTests)
                        }
                    } else {
                        NoFoodRow(proteinTarget: metrics.proteinTarget)
                    }
                }
                if !settings.hideCalories, metrics.calories == nil {
                    ContentUnavailableView(
                        "No calorie data yet",
                        systemImage: "flame",
                        description: Text("Add your weight in Apple Health (or Settings) and wear your watch to see calories burned.")
                    )
                }
                if !settings.hideCalories, let summary = metrics.calories {
                    // Target and eaten are in the ring above; what was burned is under "Burned" below.
                    Section {
                        Text(metrics.maintenance.map { "Your maintenance is \(whole($0.maintenance).formatted()) kcal, worked out from \($0.loggedDays) fully logged days of food and your weight trend." }
                             ?? "Maintenance is estimated from your watch until there are 14 fully logged days of food and enough weigh-ins.")
                        Text(metrics.goals.map { "Goal: \($0.title.lowercased()). Your daily target is maintenance adjusted for that goal." }
                             ?? "Set your goals in Settings › Goals to turn maintenance into a daily target.")
                        if let low = metrics.implausibleMaintenance {
                            Text("Your food log points to a maintenance of \(whole(low).formatted()) kcal, which is less than a body your size burns on a quiet day (1.4× resting metabolism; FAO/WHO 2004). Some days were probably only partly logged, so your watch's estimate is used until the log looks complete.")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        if metrics.targetHeldAtMinimum, let minimum = metrics.calorieMinimum {
                            Text("Your target is held at \(whole(minimum).formatted()) kcal: below that, the energy left after training drops under 30 kcal per kg of lean mass, which affects hormones, bone and muscle (IOC consensus, 2023). Choose a slower rate in Goals to stay above it.")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        if let note = metrics.calorieAdjustmentNote {
                            // Monday adjustment of at most ±100 kcal (`CalorieBand`).
                            Text(note)
                        }
                        PersonalCalorieNotes(cycleNote: CycleEnergy.note(sex: metrics.sex, daysSinceLastPeriod: checkIns.daysSinceLastPeriod()))
                        // Cut × sleep debt (`CutAndSleep`, Nedeltcheva 2010): advice to pick a
                        // slower rate; the weekly adjustment itself is unchanged.
                        if let cut = CutAndSleep.advice(goals: metrics.goals, sleepDebt: metrics.sleepDebt, sleepWindowOn: metrics.sleepWindowOn) {
                            Text(CutAndSleep.title + ". " + cut.message)
                        }
                        // Carbs by training day (`NutritionTargets.carbsText`: Burke 2011; Kerksick 2017) and
                        // low energy availability (`EnergyAvailability`: IOC REDs 2023). Calorie targets are unchanged.
                        // Only without a calorie split: with one, `MacroSplitNotes` gives the carb
                        // target that fits the calories, and a second per-kg range would contradict it.
                        if metrics.macroSplit == nil,
                           let carbs = NutritionTargets.carbsText(bodyMassKg: metrics.bodyMassKg, trainingDay: !metrics.activities.isEmpty, goals: metrics.goals) {
                            Text(carbs + " The calorie target doesn't change; this is how to split it, with protein first.")
                        }
                        MacroSplitNotes()
                        if let availability = metrics.energyAvailability, let message = EnergyAvailability.message(availability, goals: metrics.goals) {
                            Text("Energy availability is low. " + message)
                        }
                    } header: {
                        Text("Where your target comes from")
                    }
                    Section {
                        row("Resting so far", summary.restingSoFar)
                        row("Active so far", summary.activeSoFar)
                        row("Burned so far", summary.burnedSoFar, bold: true)
                        row("Resting still to come", summary.projected - summary.burnedSoFar)
                        row("Burn by midnight", summary.projected, bold: true)
                    } header: {
                        Text("Burned")
                    } footer: {
                        Text(summary.fromWatch
                             ? "From your watch via Apple Health, so \"burned so far\" matches your watch. \"By midnight\" adds the resting calories your body will burn before the day ends; more activity adds to it."
                             : "Estimated: resting from \(metrics.energy?.bmrMethod ?? "your profile"), activity from heart rate and steps, plus the energy digestion costs (about 10% overall; more for protein).")
                    }
                    Section {
                        if let maintenance = metrics.maintenance {
                            row("Maintenance (your data)", maintenance.maintenance, bold: true)
                            row("Average eaten", maintenance.averageIntake)
                            LabeledContent("Weight trend", value: weeklyChangeText(maintenance.weeklyChangeKg))
                            if maintenance.partialDaysSkipped > 0 {
                                Text("\(maintenance.partialDaysSkipped) day\(maintenance.partialDaysSkipped == 1 ? " looks" : "s look") only partly logged, so \(maintenance.partialDaysSkipped == 1 ? "it's" : "they're") left out.")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            if maintenance.creatineWaterRemovedKg > 0.05 {
                                Text("About \(weightText(maintenance.creatineWaterRemovedKg)) of the weight change is likely water from starting creatine, so it isn't counted as fat or muscle. Set the start date on Creatine in Medications if it's wrong.")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        } else {
                            let progress = metrics.maintenanceProgress
                            // What is still missing, from the rule itself (`AdaptiveTDEE.Progress.stillNeeded`).
                            Text(progress.flatMap { p in p.stillNeeded.map { "Still needed: \($0). Until then, maintenance comes from your watch." } }
                                ?? "Needs 14 fully logged days of food and 8 weigh-ins over 14 days in the last 4 weeks.")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    } header: {
                        Text("Your real maintenance")
                    } footer: {
                        Text("Wrist trackers are off by over 30% on calories burned, on average. Comparing what you eat (from your food app) with how your weight moves gives a truer number: each kg of weight change is about 7,700 kcal.")
                    }
                }
            }
            // Opaque, so the Today page doesn't show through at the medium detent.
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Nutrition")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func row(_ label: String, _ value: Double, bold: Bool = false) -> some View {
        LabeledContent(label) {
            Text("\(whole(value).formatted()) kcal")
                .monospacedDigit()
                .fontWeight(bold ? .semibold : .regular)
        }
    }
}

/// How protein, carbs and fat share the calorie target (`MacroSplit`;
/// docs/research/nutrition.md, "Protein and the calorie budget").
private struct MacroSplitNotes: View {
    @Environment(DailyMetricsModel.self) private var metrics

    var body: some View {
        if let split = metrics.macroSplit {
            Text("Today's split: protein \(whole(split.proteinGrams)) g, carbs about \(whole(split.carbsGrams)) g, fat about \(whole(split.fatGrams)) g. Fat stays at or above \(whole(split.fatFloorGrams)) g (0.7 g per kg) and carbs at or above \(whole(split.carbsFloorGrams)) g so you can train; above those, the split is flexible (Helms 2014).")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
            if split.proteinWasCapped {
                Text("Your goal alone would say \(whole(split.proteinGramsUncapped)) g of protein, but that doesn't fit \(whole(split.calorieTarget)) kcal alongside enough carbs and fat. Above about 1.6 g per kg, more protein adds little (Morton 2018); on a cut, 1.8-2 g per kg of body weight, about 2.3 g per kg of lean mass, keeps muscle and leaves room for carbs to train (Helms 2014; Phillips & Van Loon 2011). The evidence for the top of the range comes from a few small studies.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
            if split.tooFewCaloriesForFloors {
                Text("Even at 1.6 g per kg, \(whole(split.calorieTarget)) kcal leaves too little for carbs and fat. Pick a slower rate in Goals rather than cutting protein further.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }
}

/// Personal parts of the calorie numbers (docs/research/calories.md): the
/// resting-energy equation used, a pace held at the personal maximum, and the
/// luteal-phase note (`CycleEnergy`; a note only, the target doesn't change).
private struct PersonalCalorieNotes: View {
    @Environment(DailyMetricsModel.self) private var metrics
    let cycleNote: String?

    var body: some View {
        if let method = metrics.energy?.bmrMethod {
            Text("Resting energy: \(method).")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
        }
        if let goals = metrics.goals, let held = metrics.personalGoals, held.weeklyRatePercent < goals.weeklyRatePercent {
            Text("Your pace is held at \(held.weeklyRatePercent.formatted())% a week. " + metrics.rateLimit(for: goals).message)
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
        }
        if let cycleNote {
            Text(cycleNote)
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
        }
    }
}

// MARK: - Health monitor

/// Four signals that say whether something is off today: resting heart
/// rate, HRV, breathing rate and sleep, each against your usual range
/// (ux-audit.md 4.6, H10), plus up to four more with data today from
/// `HealthMonitorTiles` (temperature, blood oxygen, steps, heart rate
/// recovery, daylight, breathing disturbances, headphone sound) when the
/// card is expanded. "Show less" keeps the audit's four; the choice is
/// remembered. Everything else lives in Health ("All measures").
private struct HealthMonitor: View {
    let onEnterHRV: () -> Void
    @Environment(DailyMetricsModel.self) private var metrics
    @Environment(VitalsModel.self) private var vitals
    @Environment(AppRouter.self) private var router
    @State private var selected: VitalsModel.Stat?
    /// Last night's sleep or what moved recovery, for the sleep and HRV tiles.
    @State private var detail: MonitorDetail?
    /// Expanded by default: the user asked for more than four measures.
    @AppStorage("healthMonitorExpanded") private var expanded = true

    private enum MonitorDetail: String, Identifiable {
        case lastNight, recovery, dataCheck
        var id: String { rawValue }
    }

    /// When a tile says "Normal" rather than "Higher/Lower than usual", and
    /// what the header counts. The same limits word the recovery sheet and
    /// the coach (`RecoveryCalculator.notableRHRChangeBpm`, cited there).
    static let restingHeartRateLimit = RecoveryCalculator.notableRHRChangeBpm // bpm either way from your normal
    static let hrvDropLimit = RecoveryCalculator.notableHRVDropPercent // % below your normal

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HealthMonitorHeader(verdict: summary)
            TileGrid {
                opens(heartRateStatID) { rhrTile }
                hrvTileButton
                // Not wrapped while it shows "Why?", so the two taps don't clash (as HRV).
                if metrics.respiratoryRateShown == nil {
                    respiratoryTile
                } else {
                    opens("respiration") { respiratoryTile }
                }
                Button { detail = .lastNight } label: { sleepTile }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows last night's sleep")
                    .accessibilityIdentifier("tile-sleepLastNight") // UI tests (ScreenshotTests)
                ForEach(extras) { stat in
                    opens(stat.id) { HealthMonitorStatTile(stat: stat) }
                }
            }
            HStack(spacing: 12) {
                HealthMonitorToggle(expanded: $expanded)
                AllMeasuresLink { router.selectedTab = .health }
            }
        }
        .sheet(item: $selected) { stat in
            VitalDetailView(stat: stat, colors: VitalTile.colors(for: stat.category))
                .presentationDetents([.medium, .large])
                .presentationBackground(Theme.background)
        }
        .sheet(item: $detail) { which in
            Group {
                switch which {
                case .lastNight: LastNightSleepSheet()
                case .recovery: RecoveryContributorsSheet()
                // An empty breathing tile: does the watch's reading reach the app?
                case .dataCheck: NavigationStack { HealthDataCheckView() }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationBackground(Theme.background)
        }
    }

    /// The tile shows the app's sleeping heart rate once recovery uses it
    /// (`restingHeartRateSource`), so it opens that history, not Apple
    /// Health's resting heart rate.
    private var usesSleepingHeartRate: Bool { metrics.restingHeartRateSource == .sleeping }
    private var heartRateStatID: String { usesSleepingHeartRate ? "sleepingHR" : "rhr" }

    /// Makes a tile open the same history view as on Health, when that stat exists.
    @ViewBuilder
    private func opens<Content: View>(_ id: String, @ViewBuilder _ tile: () -> Content) -> some View {
        if let stat = vitals.stat(id) {
            Button { selected = stat } label: { tile() }
                .buttonStyle(.plain)
                .accessibilityHint("Shows history")
                .accessibilityIdentifier("tile-\(id)") // UI tests (ScreenshotTests)
        } else {
            tile()
        }
    }

    /// HRV opens its history when Health has one, else what moved recovery
    /// (HRV against your normal). Not wrapped while it shows its own
    /// "Add HRV" / "Edit" button, so the two taps don't clash.
    @ViewBuilder
    private var hrvTileButton: some View {
        if hrvActionTitle != nil {
            hrvTile
        } else if vitals.stat("hrv") != nil {
            opens("hrv") { hrvTile }
        } else {
            Button { detail = .recovery } label: { hrvTile }
                .buttonStyle(.plain)
                .accessibilityHint("Shows what moved recovery")
                .accessibilityIdentifier("tile-hrv") // UI tests (ScreenshotTests)
        }
    }

    /// The extra tiles with data today, in `HealthMonitorTiles.priority`
    /// order; none when collapsed.
    private var extras: [VitalsModel.Stat] {
        let limit = expanded ? HealthMonitorTiles.expandedCount - HealthMonitorTiles.collapsedCount : 0
        return HealthMonitorTiles.extras(from: vitals, limit: limit)
    }

    /// Everything on this card that's outside your normal today, the extra
    /// tiles included (`HealthMonitorTiles.flaggedIDs`; steps and the other
    /// goals never count). Same limits as the tiles, so a tile that says
    /// "Higher/Lower than usual" is always counted.
    private var summary: MetricVerdict? {
        guard let recovery = metrics.recovery, recovery.isCalibrated else { return nil }
        // Named when one or two are off ("HRV, sleep to watch"), so the chip says which.
        var names: [String] = []
        if (recovery.hrvChangePercent ?? 0) < Self.hrvDropLimit { names.append("HRV") }
        if abs(recovery.restingHeartRateChange ?? 0) > Self.restingHeartRateLimit { names.append("Heart rate") }
        if metrics.respiratoryRate.map({ !(12...20).contains($0) }) ?? false { names.append("Breathing") }
        if metrics.sleep.map({ $0.asleep < $0.need * 0.9 }) ?? false { names.append("Sleep") }
        names += extras.filter { HealthMonitorTiles.flaggedIDs.contains($0.id) && $0.tone == .caution }.map(\.title)
        switch names.count {
        case 0: return MetricVerdict("All normal", color: Theme.recoveryHigh)
        case 1, 2: return MetricVerdict("Watch: " + names.joined(separator: ", "), color: Theme.recoveryModerate)
        default: return MetricVerdict("\(names.count) to watch", color: Theme.recoveryModerate)
        }
    }

    /// Position of a value within baseline ± 2 SD, as 0...1. Nil (no gauge)
    /// until there's a baseline, so the gauge never pretends to be normal.
    private func position(_ value: Double?, mean: Double?, sd: Double?) -> Double? {
        guard let value, let mean, let sd, sd > 0 else { return nil }
        return min(1, max(0, (value - (mean - 2 * sd)) / (4 * sd)))
    }

    /// "Normal" in one tone (green) on every tile, fixed and extra.
    private static let normal = MetricTile.Status(text: "Normal", color: Theme.recoveryHigh)

    private var rhrTile: some View {
        let change = metrics.recovery?.restingHeartRateChange
        let limit = Self.restingHeartRateLimit
        return MetricTile(
            title: (usesSleepingHeartRate ? "Sleeping heart rate" : "Resting heart rate") + nightSuffix,
            value: metrics.restingHeartRate.map { "\(whole($0.rounded()))" },
            unit: "bpm",
            spokenUnit: "beats per minute",
            status: change.map { delta -> MetricTile.Status in
                if abs(delta) <= limit { return Self.normal }
                return delta > 0
                    ? MetricTile.Status(text: "Higher than usual", icon: "arrow.up", color: Theme.recoveryModerate)
                    : MetricTile.Status(text: "Lower than usual", icon: "arrow.down", color: Theme.recoveryModerate)
            },
            gauge: position(metrics.restingHeartRate, mean: metrics.baseline?.meanRHR, sd: metrics.baseline?.sdRHR),
            color: Theme.heart,
            lightColor: Theme.heartLight
        )
    }

    /// ", yesterday" on the tiles that still hold yesterday's reading (after
    /// midnight, until last night is scored), like the Recovery ring's note.
    private var nightSuffix: String {
        metrics.recoveryIsFromYesterday ? ", yesterday" : ""
    }

    private var hrvActionTitle: String? {
        metrics.hrv == nil ? "Add HRV" : (metrics.hrvIsManual ? "Edit" : nil)
    }

    private var hrvTile: some View {
        let change = metrics.recovery?.hrvChangePercent
        let logValue = metrics.hrv.map { log($0) }
        let limit = Self.hrvDropLimit
        return MetricTile(
            title: "HRV" + nightSuffix,
            value: metrics.hrv.map { "\(whole($0.rounded()))" },
            unit: "ms",
            spokenUnit: "milliseconds",
            status: change.map { delta -> MetricTile.Status in
                delta >= limit
                    ? Self.normal
                    : MetricTile.Status(text: "Lower than usual", icon: "arrow.down", color: Theme.recoveryModerate)
            },
            gauge: position(logValue, mean: metrics.baseline?.meanLogHRV, sd: metrics.baseline?.sdLogHRV),
            color: Theme.recoveryHigh,
            lightColor: Theme.recoveryHighLight,
            actionTitle: hrvActionTitle,
            onAction: onEnterHRV
        )
    }

    private var respiratoryTile: some View {
        // Last night's, else the newest of the last few nights, named by its night:
        // the watch can sync last night's hours after waking (`respiratoryRateShown`).
        let shown = metrics.respiratoryRateShown
        let rate = shown?.value
        let normal = rate.map { (12...20).contains($0) } ?? true
        let olderNight = metrics.respiratoryRate == nil ? shown?.date : nil
        return MetricTile(
            title: "Breathing rate" + (olderNight.map { ", " + Self.nightName(morning: $0) } ?? nightSuffix),
            value: rate.map { $0.formatted(.number.precision(.fractionLength(1))) },
            unit: "/min",
            spokenUnit: "breaths per minute",
            status: rate.map { value -> MetricTile.Status in
                // Says which way: 12-20 breaths a minute is the typical adult range asleep.
                if normal { return Self.normal }
                return value > 20
                    ? MetricTile.Status(text: "Higher than typical", icon: "arrow.up", color: Theme.recoveryModerate)
                    : MetricTile.Status(text: "Lower than typical", icon: "arrow.down", color: Theme.recoveryModerate)
            },
            gauge: rate.map { min(1, max(0, ($0 - 8) / 16)) },
            color: Theme.oxygen,
            lightColor: Theme.oxygenLight,
            // No reading for several nights: Health may hold one Tensile can't read (access off).
            actionTitle: rate == nil ? "Why?" : nil,
            onAction: { detail = .dataCheck }
        )
    }

    /// "Thu night" for the night before `morning` (readings are filed under the morning).
    static func nightName(morning: Date, calendar: Calendar = .current) -> String {
        let night = calendar.date(byAdding: .day, value: -1, to: morning) ?? morning
        return night.formatted(.dateTime.weekday(.abbreviated)) + " night"
    }

    /// Last night, against your sleep need (Settings), the same numbers the
    /// sleep sheet it opens shows.
    private var sleepTile: some View {
        let sleep = metrics.sleep
        return MetricTile(
            title: "Sleep, last night",
            value: sleep.map { Duration.seconds($0.asleep).formatted(.units(allowed: [.hours, .minutes], width: .narrow)) },
            status: sleep.map { night -> MetricTile.Status in
                night.asleep >= night.need * 0.9
                    ? Self.normal
                    : MetricTile.Status(text: "Short", color: Theme.recoveryModerate)
            },
            gauge: sleep.map { min(1, $0.asleep / max($0.need * 1.3, 1)) },
            color: Theme.sleep,
            lightColor: Theme.sleepLight
        )
    }
}

/// "Health Monitor" with its verdict ("All normal" / "2 to watch").
private struct HealthMonitorHeader: View {
    let verdict: MetricVerdict?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Health monitor")
                .font(Theme.Typography.section)
                .foregroundStyle(Theme.primaryText)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let verdict {
                Chip(text: verdict.text, color: verdict.color)
            }
        }
        .padding(.top, 8)
    }
}

/// "All measures ›": switches to the Health tab, where the other stats live.
private struct AllMeasuresLink: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text("All measures")
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .accessibilityHidden(true)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.secondaryText)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityHint("Opens the Health tab")
    }
}

/// With calories hidden there's no details sheet, so the two safety notes it
/// carries show on the Nutrition card instead (as on the old Habits card):
/// cut × sleep debt (`CutAndSleep`, Nedeltcheva 2010) and low energy
/// availability (`EnergyAvailability`: IOC REDs 2023; Loucks 2011).
private struct HiddenCaloriesSafetyLines: View {
    @Environment(DailyMetricsModel.self) private var metrics

    var body: some View {
        if let cut = CutAndSleep.advice(goals: metrics.goals, sleepDebt: metrics.sleepDebt, sleepWindowOn: metrics.sleepWindowOn) {
            Label(CutAndSleep.title + ". " + cut.message, systemImage: "moon.zzz.fill")
                .font(Theme.Typography.context)
                .foregroundStyle(Theme.recoveryModerateText)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let availability = metrics.energyAvailability, let message = EnergyAvailability.message(availability, goals: metrics.goals) {
            Label("Energy availability is low. " + message, systemImage: "bolt.heart.fill")
                .font(Theme.Typography.context)
                .foregroundStyle(Theme.recoveryModerateText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
