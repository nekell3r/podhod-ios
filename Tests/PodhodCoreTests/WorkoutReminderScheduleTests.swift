import XCTest
@testable import PodhodCore

final class WorkoutReminderScheduleTests: XCTestCase {
    private let calendar = TrainingCalendar(timezone: "Europe/Moscow")

    private func date(_ day: Int, hour: Int = 0, minute: Int = 0) -> Date {
        calendar.calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    func testTwoUntimedWorkoutsShareOneHourlyPrompt() {
        let plans = [
            WorkoutReminderSchedule.Plan(dayKey: "2026-11-02", workoutID: UUID(), location: nil),
            WorkoutReminderSchedule.Plan(dayKey: "2026-11-02", workoutID: UUID(), location: .home)
        ]
        let schedule = WorkoutReminderSchedule(workspaceID: "workspace", plans: plans, times: [:], timezone: "Europe/Moscow")
        let slots = schedule.slots(after: date(2, hour: 8), limit: 64)
        XCTAssertEqual(slots.map(\.date), (9...23).map { date(2, hour: $0) })
        XCTAssertTrue(slots.allSatisfy { $0.kind == .chooseTime })
        XCTAssertEqual(schedule.slots(after: date(2, hour: 22, minute: 1), limit: 64).map(\.date), [date(2, hour: 23)])
        XCTAssertTrue(schedule.slots(after: date(3), limit: 64).isEmpty)
    }

    func testChoosingTimeReplacesPromptsAndSchedulesOnlyFutureLeadTimes() throws {
        let plan = WorkoutReminderSchedule.Plan(dayKey: "2026-11-03", workoutID: UUID(), location: .home)
        let key = try XCTUnwrap(plan.preferenceKey)
        let schedule = WorkoutReminderSchedule(workspaceID: "workspace", plans: [plan], times: [key: 15], timezone: "Europe/Moscow")
        let slots = schedule.slots(after: date(2, hour: 22), limit: 64)
        XCTAssertEqual(slots.map(\.date), [date(2, hour: 23, minute: 15), date(2, hour: 23, minute: 45)])
        XCTAssertEqual(slots.map(\.kind), [.hourBefore(.home), .halfHourBefore(.home)])
        XCTAssertEqual(schedule.slots(after: date(2, hour: 23, minute: 20), limit: 64), Array(slots.suffix(1)))
        XCTAssertTrue(schedule.slots(after: date(2, hour: 22), limit: 0).isEmpty)
    }

    func testLimitedBudgetKeepsTodaysPromptsBeforeFutureWorkouts() throws {
        let today = WorkoutReminderSchedule.Plan(dayKey: "2026-11-02", workoutID: UUID(), location: nil)
        let tomorrow = WorkoutReminderSchedule.Plan(dayKey: "2026-11-03", workoutID: UUID(), location: nil)
        let key = try XCTUnwrap(tomorrow.preferenceKey)
        let schedule = WorkoutReminderSchedule(workspaceID: "workspace", plans: [today, tomorrow], times: [key: 1080], timezone: "Europe/Moscow")
        let slots = schedule.slots(after: date(2, hour: 8), limit: 15)
        XCTAssertEqual(slots.map(\.date), (9...23).map { date(2, hour: $0) })
    }

    @MainActor func testMovedWorkoutDropsOriginalRemindersAndAsksAgainOnNewDay() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("WorkoutReminders-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WorkoutStore(fileURL: directory.appendingPathComponent("training.json"))
        store.loadExample()
        let monday = try XCTUnwrap(store.trainingCalendar.date(from: "2026-11-02"))
        let tuesday = try XCTUnwrap(store.trainingCalendar.date(from: "2026-11-03"))
        XCTAssertTrue(store.ensureWeek(containing: monday))
        let plan = try XCTUnwrap(store.workoutReminderPlans(on: monday).first)
        let id = try XCTUnwrap(plan.workoutID)
        let key = try XCTUnwrap(plan.preferenceKey)
        XCTAssertTrue(store.moveScheduledWorkout(id: id, in: "2026-11-02", to: tuesday))
        XCTAssertTrue(store.workoutReminderPlans(on: monday).isEmpty)
        let moved = try XCTUnwrap(store.workoutReminderPlans(on: tuesday).first)
        XCTAssertEqual(moved.workoutID, id)
        let schedule = WorkoutReminderSchedule(workspaceID: "workspace", plans: [moved], times: [key: 1080], timezone: "Europe/Moscow")
        let slots = schedule.slots(after: date(2), limit: 64)
        XCTAssertEqual(slots.map(\.date), (9...23).map { date(3, hour: $0) })
        XCTAssertTrue(slots.allSatisfy { $0.kind == .chooseTime })
        XCTAssertTrue(store.startScheduled(on: tuesday, startedAt: tuesday))
        XCTAssertTrue(store.workoutReminderPlans(on: tuesday).isEmpty)
    }
}
