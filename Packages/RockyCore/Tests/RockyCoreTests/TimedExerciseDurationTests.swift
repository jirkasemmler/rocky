import XCTest
@testable import RockyCore

/// D-30: rep exercises use the global work interval, timed exercises run their catalog duration
/// (`maxSeconds`, per side for per-side exercises).
final class TimedExerciseDurationTests: XCTestCase {
    let t0 = T.date(2026, 12, 13, 19, 0)

    // MARK: Fixtures

    /// Plank as Jiri set it on the server: 60/60 s.
    let plank60 = Exercise(id: "plank", name: "Plank", techniqueTip: "Zpevni břicho.",
                           target: .time(minSeconds: 60, maxSeconds: 60), equipment: .bodyweight)
    /// Side plank, 30–45 s per side, one side then the other.
    let sidePlank = Exercise(id: "side-plank", name: "Boční plank", techniqueTip: "Boky nahoře.",
                             target: .time(minSeconds: 30, maxSeconds: 45), equipment: .bodyweight, perSide: true)
    /// A per-side hold that alternates sides (no "Změna strany").
    let alternatingHold = Exercise(id: "bird-dog", name: "Bird dog", techniqueTip: "Pomalu.",
                                   target: .time(minSeconds: 15, maxSeconds: 20), equipment: .bodyweight,
                                   perSide: true, switchesSideMidway: false)
    let squat = WorkoutLibrary.squat
    let row = WorkoutLibrary.bentOverRow // per-side reps

    func workout(_ exercises: [Exercise]) -> Workout { Workout(id: .a, name: "Trénink A", exercises: exercises) }

    let iv = IntervalSettings(workSeconds: 40, restSeconds: 20, roundRestSeconds: 90, rounds: 3, warmUpSeconds: 180)

    // MARK: Exercise.workSeconds(default:)

    func testRepTargetsUseTheGlobalWorkInterval() {
        XCTAssertEqual(squat.workSeconds(default: 40), 40)
        XCTAssertEqual(squat.workSeconds(default: 55), 55)
        XCTAssertEqual(row.workSeconds(default: 40), 40, "per-side reps keep the global interval")
    }

    func testTimeTargetsUseCatalogMaxSecondsAndIgnoreTheGlobalInterval() {
        XCTAssertEqual(plank60.workSeconds(default: 40), 60)
        XCTAssertEqual(plank60.workSeconds(default: 90), 60)
        XCTAssertEqual(WorkoutLibrary.plank.workSeconds(default: 40), 45, "30–45 s → max")
    }

    func testPerSideTimeTargetsGetTheTimeOnEachSide() {
        XCTAssertEqual(sidePlank.workSeconds(default: 40), 90)
        XCTAssertEqual(WorkoutLibrary.sidePlank.workSeconds(default: 40), 60, "20–30 s per side")
        XCTAssertEqual(alternatingHold.workSeconds(default: 40), 40, "alternating per-side hold: 2 x 20 s")
    }

    func testOutOfRangeTimesAreClamped() {
        func timed(_ minS: Int, _ maxS: Int, perSide: Bool = false) -> Exercise {
            Exercise(id: "x-hold", name: "X", techniqueTip: "", target: .time(minSeconds: minS, maxSeconds: maxS),
                     equipment: .bodyweight, perSide: perSide)
        }
        XCTAssertEqual(timed(1, 2).workSeconds(default: 40), 5)
        XCTAssertEqual(timed(0, 0).workSeconds(default: 40), 5)
        XCTAssertEqual(timed(300, 1000).workSeconds(default: 40), 300)
        XCTAssertEqual(timed(300, 1000, perSide: true).workSeconds(default: 40), 600)
    }

    // MARK: Plan and total duration

    func testPlanMixesRepAndTimedDurations() {
        let plan = WorkoutPlan(workout: workout([squat, plank60, row, sidePlank]), intervals: iv)
        let round1 = plan.phases.filter { $0.kind == .exercise && $0.round == 1 }
        XCTAssertEqual(round1.map(\.exercise?.id), ["squat", "plank", "bent-over-row", "side-plank"])
        XCTAssertEqual(round1.map(\.duration), [40, 60, 40, 90])
        // Every round has the same durations.
        for r in 1...3 {
            XCTAssertEqual(plan.phases.filter { $0.kind == .exercise && $0.round == r }.map(\.duration), [40, 60, 40, 90])
        }
        // warm-up + 3 x (230 work + 3 x 20 rest) + 2 x 90 + stretch
        XCTAssertEqual(plan.plannedDuration, 180 + 3 * (230 + 60) + 2 * 90 + 120)
        XCTAssertEqual(plan.plannedDuration, plan.phases.reduce(0) { $0 + $1.duration })
    }

    func testChangingTheGlobalIntervalOnlyChangesRepExercises() {
        var longer = iv
        longer.workSeconds = 60
        let plan = WorkoutPlan(workout: workout([squat, plank60, sidePlank]), intervals: longer)
        XCTAssertEqual(plan.phases.filter { $0.round == 1 && $0.kind == .exercise }.map(\.duration), [60, 60, 90])
    }

    func testShortenedTwoRoundVersionKeepsTimedDurations() {
        let plan = WorkoutPlan(workout: WorkoutLibrary.workoutC, intervals: iv, roundsOverride: DebtPlanner.shortenedRounds)
        let side = plan.phases.filter { $0.exercise?.id == "side-plank" }
        XCTAssertEqual(side.count, 2)
        XCTAssertTrue(side.allSatisfy { $0.duration == 60 })
        // 3 x 40 + 60 work + 3 x 20 rest per round
        XCTAssertEqual(plan.plannedDuration, 180 + 2 * 240 + 90 + 120)
    }

    func testCatalogWorkoutFromServerUsesItsTimedTarget() {
        var catalog = Catalog.builtIn
        catalog.revision = 7
        let i = catalog.exercises.firstIndex { $0.id == "plank" }!
        catalog.exercises[i].target = .time(minSeconds: 60, maxSeconds: 60)
        XCTAssertEqual(catalog.validate(), [])
        let plan = WorkoutPlan(workout: catalog.workout(.a), intervals: iv)
        XCTAssertTrue(plan.phases.filter { $0.exercise?.id == "plank" }.allSatisfy { $0.duration == 60 })
        XCTAssertTrue(plan.phases.filter { $0.exercise?.id == "squat" }.allSatisfy { $0.duration == 40 })
    }

    // MARK: Voice cues

    func testTimedExerciseCountsDownAtItsOwnEnd() {
        let plan = WorkoutPlan(workout: workout([squat, plank60, squat]), intervals: iv)
        let s = VoiceCueScheduler(plan: plan)
        let plankPhase = plan.phases.first { $0.exercise?.id == "plank" }!
        let cues = s.cues(forPhase: plankPhase.index)
        XCTAssertEqual(cues.filter { $0.kind == .countdown }.map(\.offset), [57, 58, 59])
        XCTAssertFalse(cues.contains { $0.kind == .switchSide })
        // The announcement before the plank tells the real duration.
        let before = s.cues(forPhase: plankPhase.index - 1).first { $0.kind == .announceNext }!
        XCTAssertEqual(before.text, "Další cvik: Plank, 60 sekund.")
    }

    func testPerSideTimedExerciseSwitchesSidesAtTheMidpoint() {
        let plan = WorkoutPlan(workout: workout([squat, sidePlank]), intervals: iv)
        let s = VoiceCueScheduler(plan: plan)
        let phase = plan.phases.first { $0.exercise?.id == "side-plank" }!
        XCTAssertEqual(phase.duration, 90)
        let cues = s.cues(forPhase: phase.index)
        let switches = cues.filter { $0.kind == .switchSide }
        XCTAssertEqual(switches.map(\.offset), [45], "each side gets the full 45 s")
        XCTAssertEqual(switches.first?.text, "Změna strany.")
        XCTAssertEqual(cues.filter { $0.kind == .countdown }.map(\.offset), [87, 88, 89])
    }

    func testAlternatingPerSideTimedExerciseHasNoSideSwitch() {
        let plan = WorkoutPlan(workout: workout([squat, alternatingHold]), intervals: iv)
        let phase = plan.phases.first { $0.exercise?.id == "bird-dog" }!
        XCTAssertFalse(VoiceCueScheduler(plan: plan).cues(forPhase: phase.index).contains { $0.kind == .switchSide })
    }

    // MARK: Engine, runner and phone/watch sync

    func testEngineRunsTheTimedPhaseForItsCatalogDuration() {
        let plan = WorkoutPlan(workout: workout([plank60]),
                               intervals: IntervalSettings(workSeconds: 40, restSeconds: 20, roundRestSeconds: 0,
                                                           rounds: 1, warmUpSeconds: 0))
        var e = WorkoutEngine(plan: plan)
        e.start(at: t0)
        e.update(at: t0 + 45)
        XCTAssertEqual(e.currentPhase?.exercise?.id, "plank", "not cut off after the global 40 s")
        XCTAssertEqual(e.snapshot(at: t0 + 45).remainingInPhase, 15, accuracy: 1e-9)
        e.update(at: t0 + 60.5)
        XCTAssertEqual(e.currentPhase?.kind, .stretch)
        XCTAssertEqual(e.timings.first?.plannedSeconds, 60)
    }

    func testLiveWorkoutRebuildsTheSamePlanOnTheOtherDevice() throws {
        let local = WorkoutPlan(workout: workout([squat, plank60, sidePlank]), intervals: iv,
                                roundsOverride: DebtPlanner.shortenedRounds)
        var e = WorkoutEngine(plan: local)
        e.start(at: t0)
        let live = LiveWorkout(sessionID: UUID(), revision: 1, workout: local.workout, intervals: local.intervals,
                               rounds: local.rounds, kind: .catchUp, origin: .phone, engine: e.state)
        let decoded = try SyncMessage.decode(SyncMessage.liveState(live).encoded())
        guard case let .liveState(remote) = decoded else { return XCTFail("wrong message") }
        XCTAssertEqual(remote.plan, local)
        XCTAssertEqual(remote.plan.phases.map(\.duration), local.phases.map(\.duration))
        XCTAssertTrue(remote.isJoinable(at: t0 + local.plannedDuration))
    }
}
