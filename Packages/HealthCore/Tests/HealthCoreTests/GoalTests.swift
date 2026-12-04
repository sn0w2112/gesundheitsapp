import XCTest
@testable import HealthCore

final class GoalTests: XCTestCase {
    private let today = day(2026, 12, 4, hour: 9)

    func testInitialSuggestionMatchesPlanning() {
        let goals = GoalSettings.initialSuggestion(today: today, calendar: berlin)
        XCTAssertEqual(goals.weight.startKg, 95)
        XCTAssertEqual(goals.weight.goalKg, 85)
        XCTAssertEqual(goals.weight.targetDate, day(2027, 4, 30))
        XCTAssertEqual(goals.targets, Targets.standard)
        XCTAssertEqual(goals.mode(on: today, calendar: berlin), .health)
        XCTAssertTrue(GoalCheck.problems(goals).isEmpty)
    }

    func testTargetsComeFromGoals() {
        var goals = GoalSettings.initialSuggestion(today: today, calendar: berlin)
        goals.weight.goalKg = 82
        goals.habits.sleepHours = 8
        goals.habits.dailySteps = 10_000
        goals.habits.hydrationMl = nil
        goals.habits.noJuice = false
        let targets = goals.targets
        XCTAssertEqual(targets.goalWeightKg, 82)
        XCTAssertEqual(targets.sleepHours, 8)
        XCTAssertEqual(targets.dailySteps, 10_000)
        XCTAssertEqual(targets.hiddenTiles, [.hydration, .noJuice])
    }

    func testDashboardHidesDisabledHabitsAndUsesGoalValues() {
        var goals = GoalSettings.initialSuggestion(today: today, calendar: berlin)
        goals.habits.trainerSessionsPerWeek = nil
        goals.habits.dailySteps = 10_000
        let start = berlin.startOfDay(for: today)
        let tiles = DashboardBuilder.build(DashboardInput(
            today: today, days: [DailyMetrics(date: start, steps: 9_000)], activities: [], loadFocus: nil,
            targets: goals.targets, calendar: berlin
        ))
        XCTAssertFalse(tiles.contains { $0.id == .trainer })
        let steps = tiles.first { $0.id == .steps }!
        XCTAssertTrue(steps.detail.contains("10.000"), steps.detail)
    }

    func testEventInFutureSwitchesToCompetitionMode() {
        var goals = GoalSettings.initialSuggestion(today: today, calendar: berlin)
        goals.event = EventGoal(name: "Halbmarathon", date: day(2027, 5, 1))
        XCTAssertEqual(goals.mode(on: today, calendar: berlin), .competition)
        XCTAssertEqual(goals.mode(on: day(2027, 5, 1, hour: 20), calendar: berlin), .competition)
        XCTAssertEqual(goals.mode(on: day(2027, 5, 2), calendar: berlin), .health)
    }

    func testWeightPaceForPlannedGoal() throws {
        let goals = GoalSettings.initialSuggestion(today: today, calendar: berlin)
        // 95 → 85 kg vom 04.12.2026 bis 30.04.2027: 147 Tage = 21 Wochen → 0,48 kg/Woche = 0,50 % KG, gerade im Bereich.
        let pace = try XCTUnwrap(GoalCheck.weightPace(goals.weight, today: today, calendar: berlin))
        XCTAssertEqual(pace.weeks, 21, accuracy: 0.01)
        XCTAssertEqual(pace.kgPerWeek, 10.0 / 21, accuracy: 0.001)
        XCTAssertEqual(pace.assessment, .recommended)
    }

    func testWeightPaceTooFastAndGentle() throws {
        let goal = WeightGoal(startKg: 95, startDate: day(2026, 12, 4), goalKg: 85, targetDate: day(2027, 1, 29))
        XCTAssertEqual(try XCTUnwrap(GoalCheck.weightPace(goal, today: today, calendar: berlin)).assessment, .tooFast)
        let slow = WeightGoal(startKg: 95, startDate: day(2026, 12, 4), goalKg: 85, targetDate: day(2027, 12, 3))
        XCTAssertEqual(try XCTUnwrap(GoalCheck.weightPace(slow, today: today, calendar: berlin)).assessment, .gentle)
        // Aktueller Schnitt schon näher am Ziel → nötiges Tempo sinkt.
        let fromCurrent = try XCTUnwrap(GoalCheck.weightPace(goal, currentKg: 90, today: today, calendar: berlin))
        XCTAssertEqual(fromCurrent.kgPerWeek, 5.0 / 8, accuracy: 0.001)
    }

    func testWeightPaceWithoutDateOrAtGoal() {
        let noDate = WeightGoal(startKg: 95, startDate: today, goalKg: 85)
        XCTAssertNil(GoalCheck.weightPace(noDate, today: today, calendar: berlin))
        let reached = WeightGoal(startKg: 95, startDate: today, goalKg: 85, targetDate: day(2027, 4, 30))
        XCTAssertNil(GoalCheck.weightPace(reached, currentKg: 84.5, today: today, calendar: berlin))
    }

    func testProblems() {
        var goals = GoalSettings.initialSuggestion(today: today, calendar: berlin)
        goals.habits.sleepHours = 3
        goals.event = EventGoal(name: " ", date: day(2027, 5, 1))
        goals.trialPlans = [TrialPlan(situation: "ich nach Hause komme", action: "", startDate: today)]
        XCTAssertEqual(GoalCheck.problems(goals).count, 3)
    }

    func testTrialPlanReview() {
        let plan = TrialPlan(situation: "ich mittags Hunger habe", action: "nehme ich die Mittagsbox", startDate: day(2026, 12, 4), trialWeeks: 4)
        XCTAssertEqual(plan.sentence, "Wenn ich mittags Hunger habe, dann nehme ich die Mittagsbox.")
        XCTAssertEqual(plan.reviewDate(calendar: berlin), day(2027, 1, 1))
        XCTAssertFalse(plan.isReviewDue(on: day(2026, 12, 31, hour: 22), calendar: berlin))
        XCTAssertTrue(plan.isReviewDue(on: day(2027, 1, 1, hour: 8), calendar: berlin))
        var kept = plan
        kept.status = .kept
        XCTAssertFalse(kept.isReviewDue(on: day(2027, 2, 1), calendar: berlin))
    }

    func testCodableRoundTrip() throws {
        var goals = GoalSettings.initialSuggestion(today: today, calendar: berlin)
        goals.performance = PerformanceGoal(kind: .fiveK, currentValue: 27 * 60, targetValue: 25 * 60)
        goals.trialPlans = [TrialPlan(situation: "a", action: "b", startDate: today)]
        let data = try JSONEncoder().encode(goals)
        XCTAssertEqual(try JSONDecoder().decode(GoalSettings.self, from: data), goals)
        XCTAssertEqual(goals.performance?.format(25 * 60), "25:00 min")
    }
}

final class TrialCheckTests: XCTestCase {
    func testAdherenceCountsOnlyTrialPeriod() {
        let plan = TrialPlan(situation: "ich nach Hause komme", action: "fülle ich die Flasche", startDate: day(2026, 12, 1), trialWeeks: 1)
        let other = UUID()
        let checks = [
            TrialCheck(planId: plan.id, day: day(2026, 11, 30), done: true),  // vor Start
            TrialCheck(planId: plan.id, day: day(2026, 12, 1), done: true),
            TrialCheck(planId: plan.id, day: day(2026, 12, 2), done: false),
            TrialCheck(planId: plan.id, day: day(2026, 12, 3), done: true),
            TrialCheck(planId: other, day: day(2026, 12, 3), done: true),
            TrialCheck(planId: plan.id, day: day(2026, 12, 8), done: true)   // nach Probezeit
        ]
        let mid = plan.adherence(checks, on: day(2026, 12, 4, hour: 20), calendar: berlin)
        XCTAssertEqual(mid, TrialAdherence(daysElapsed: 4, done: 2, answered: 3))
        XCTAssertEqual(mid.text, "Umgesetzt an 2 von 3 erfassten Tagen (1 ohne Eintrag)")
        let after = plan.adherence(checks, on: day(2026, 12, 20), calendar: berlin)
        XCTAssertEqual(after.daysElapsed, 7)
        XCTAssertEqual(after.answered, 3)
    }

    func testJournalAsksOnlyActivePlansFromStart() {
        var plan = TrialPlan(situation: "a", action: "b", startDate: day(2026, 12, 4, hour: 15))
        XCTAssertFalse(plan.asksInJournal(on: day(2026, 12, 3), calendar: berlin))
        XCTAssertTrue(plan.asksInJournal(on: day(2026, 12, 4), calendar: berlin))
        plan.status = .kept
        XCTAssertFalse(plan.asksInJournal(on: day(2026, 12, 5), calendar: berlin))
        XCTAssertEqual(TrialAdherence(daysElapsed: 3, done: 0, answered: 0).text, "Noch nicht abgehakt")
    }
}
