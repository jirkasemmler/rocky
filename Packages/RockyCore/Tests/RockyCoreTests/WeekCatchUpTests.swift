import XCTest
@testable import RockyCore

/// Catching up a missed day of the current week on a rest day without debt.
/// November 2026: Mon 2, Tue 3, Wed 4, Thu 5, Fri 6, Sat 7, Sun 8, Mon 9 ...
final class WeekCatchUpTests: XCTestCase {
    let planner = DebtPlanner(settings: .default, calendar: T.cal)
    let start = T.date(2026, 11, 2)

    private func state(_ now: Date, _ sessions: [Session]) -> PlannerState {
        planner.state(now: now, history: PlannerHistory(planStart: start, sessions: sessions))
    }

    private func s(_ d: Int, _ id: WorkoutID, kind: SessionKind = .planned) -> Session {
        T.session(T.date(2026, 11, d), id, kind: kind)
    }

    /// Wed and Fri missed, Saturday's workout paid Wed and the long debt dropped Fri.
    private var weekWithDroppedFriday: [Session] { [s(2, .a), s(7, .b)] }

    func testSundayOffersDroppedFriday() {
        let st = state(T.date(2026, 11, 8, 10), weekWithDroppedFriday)
        XCTAssertFalse(st.debt.hasDebt)
        XCTAssertNil(st.due, "nothing is mandatory")
        XCTAssertEqual(st.weekCatchUpDay, T.date(2026, 11, 6))
        XCTAssertEqual(st.nextWorkoutID, .c)
    }

    func testCatchUpOnSundayFillsFridayAndKeepsStreak() {
        let sessions = weekWithDroppedFriday + [s(8, .c, kind: .catchUp)]
        let st = state(T.date(2026, 11, 9, 8), sessions)
        let records = planner.records(history: PlannerHistory(planStart: start, sessions: sessions), through: T.date(2026, 11, 9))
        let friday = records.first { $0.day == T.date(2026, 11, 6) }
        XCTAssertEqual(friday?.slotStatus, .caughtUp(on: T.date(2026, 11, 8)))
        XCTAssertEqual(st.streakWeeks, 1, "Mon done, Wed and Fri caught up in the same week")
        XCTAssertFalse(st.debt.hasDebt)
        XCTAssertEqual(st.due, DueWorkout(workoutID: .a, kind: .planned, isShortened: false))
    }

    func testCatchUpMarksSundayAsCatchUpInWeekStrip() {
        let st = state(T.date(2026, 11, 8, 21), weekWithDroppedFriday + [s(8, .c, kind: .catchUp)])
        XCTAssertNil(st.weekCatchUpDay, "max one workout per day")
        XCTAssertEqual(st.week.first { $0.weekday == .friday }?.status, .caughtUpLater)
        XCTAssertEqual(st.week.first { $0.weekday == .sunday }?.status, .catchUpDone)
    }

    func testBonusDoesNotFillMissedDay() {
        let st = state(T.date(2026, 11, 9, 8), weekWithDroppedFriday + [s(8, .c, kind: .bonus)])
        let records = planner.records(history: PlannerHistory(planStart: start, sessions: weekWithDroppedFriday + [s(8, .c, kind: .bonus)]),
                                      through: T.date(2026, 11, 9))
        XCTAssertEqual(records.first { $0.day == T.date(2026, 11, 6) }?.slotStatus, .missed)
        XCTAssertEqual(st.streakWeeks, 0)
    }

    func testOldestMissedDayIsOfferedFirst() {
        // Mon + Wed missed, Thu: long debt keeps only Mon, Fri adds nothing, Sat pays it.
        // Sunday: Wed and Fri are both missed without debt -> Wed first, then Fri.
        let st = state(T.date(2026, 11, 8, 10), [s(7, .a)])
        XCTAssertFalse(st.debt.hasDebt)
        XCTAssertEqual(st.weekCatchUpDay, T.date(2026, 11, 4))
    }

    func testNothingOfferedWhenAllCaughtUp() {
        // Mon, Wed, Fri each missed and paid the next day.
        XCTAssertNil(state(T.date(2026, 11, 8, 10), [s(3, .a), s(5, .b), s(7, .c)]).weekCatchUpDay)
    }

    func testNotOfferedFromPreviousWeek() {
        let st = state(T.date(2026, 11, 10, 10), weekWithDroppedFriday + [s(9, .c)])
        XCTAssertNil(st.weekCatchUpDay, "Friday 6 belongs to last week")
    }

    func testNotOfferedOnPlannedDayOrWithDebt() {
        // Monday 9 is a slot: the planned workout is due, no extra catch-up offer.
        XCTAssertNil(state(T.date(2026, 11, 9, 10), weekWithDroppedFriday).weekCatchUpDay)
        // Thursday 5 with Wed debt: the regular catch-up is due instead.
        let thu = state(T.date(2026, 11, 5, 10), [s(2, .a)])
        XCTAssertEqual(thu.due?.kind, .catchUp)
        XCTAssertNil(thu.weekCatchUpDay)
    }

    func testCatchUpKindOnPlannedDayCountsAsThatDay() {
        // A catch-up started on a slot day without debt still just does that day's slot.
        let sessions = weekWithDroppedFriday + [s(9, .c, kind: .catchUp)]
        let records = planner.records(history: PlannerHistory(planStart: start, sessions: sessions), through: T.date(2026, 11, 10))
        XCTAssertEqual(records.first { $0.day == T.date(2026, 11, 9) }?.slotStatus, .done)
        XCTAssertEqual(records.first { $0.day == T.date(2026, 11, 6) }?.slotStatus, .missed)
    }
}
