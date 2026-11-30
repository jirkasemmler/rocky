import SwiftUI
import RockyCore

/// Watch "Běžící trénink": exercise, big countdown, round, heart rate; pause / skip.
struct WatchRunningView: View {
    @Environment(WorkoutController.self) private var workout
    @Environment(WorkoutSessionService.self) private var health

    var body: some View {
        TabView {
            timerPage
            controlsPage
        }
        .tabViewStyle(.verticalPage)
    }

    @ViewBuilder
    private var timerPage: some View {
        if let s = workout.snapshot {
            VStack(spacing: 2) {
                Text(Format.phaseTitle(s))
                    .font(.headline)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .multilineTextAlignment(.center)
                countdown(s)
                    .font(.system(size: 64, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color(s.phase?.kind))
                HStack {
                    if let round = s.round { Text("Kolo \(round)/\(s.totalRounds)") }
                    Spacer()
                    if let hr = health.heartRate {
                        Label("\(Int(hr))", systemImage: "heart.fill").foregroundStyle(.red)
                    }
                }
                .font(.footnote)
                if let next = s.nextExercise {
                    Text("Další: \(next.name)").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                if s.status == .paused {
                    Text("PAUZA").font(.headline).foregroundStyle(.yellow)
                }
                ProgressView(value: workout.overallProgress)
                    .tint(.white)
                if workout.canFinishEarly {
                    Button { workout.perform(.done) } label: {
                        Label("Hotovo", systemImage: "checkmark").font(.headline)
                    }
                    .tint(.green)
                    .accessibilityIdentifier("watchDone")
                }
            }
        } else {
            ProgressView()
        }
    }

    /// Big phase countdown. In Always On (wrist down) a view redraws only when a `TimelineView`
    /// asks for it: with the running HKWorkoutSession the system grants one frame per second
    /// (`cadence == .seconds`), and it may render those frames ahead of time, so the remaining
    /// time is computed from `context.date`, never from `Date()`. Only if the system drops to
    /// minute updates would the seconds be stale, so then just the minutes are shown.
    @ViewBuilder
    private func countdown(_ s: EngineSnapshot) -> some View {
        if s.status == .running, s.remainingInPhase > 0 {
            let phaseEnd = Date().addingTimeInterval(s.remainingInPhase)
            // Ticks just after each whole second of the countdown, so rounding up shows that second.
            let firstTick = phaseEnd.addingTimeInterval(-s.remainingInPhase.rounded(.up) + 0.01)
            TimelineView(.periodic(from: firstTick, by: 1)) { context in
                let remaining = phaseEnd.timeIntervalSince(context.date)
                if context.cadence == .minutes {
                    Text("\(max(0, Int(remaining.rounded(.up))) / 60):––")
                } else {
                    Text(Format.clock(remaining))
                }
            }
        } else {
            Text(Format.clock(s.remainingInPhase))
        }
    }

    private var controlsPage: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button { workout.perform(.back) } label: { Image(systemName: "backward.end.fill") }
                Button { workout.togglePause() } label: {
                    Image(systemName: workout.isPaused ? "play.fill" : "pause.fill")
                }
                .tint(.yellow)
                .accessibilityIdentifier("watchPause")
                Button { workout.perform(.skip) } label: { Image(systemName: "forward.end.fill") }
            }
            .font(.title2)
            Button(role: .destructive) { workout.perform(.abort) } label: {
                Label("Ukončit", systemImage: "xmark")
            }
            .accessibilityIdentifier("watchEnd")
        }
    }

    private func color(_ kind: PhaseKind?) -> Color {
        switch kind {
        case .exercise: return .green
        case .rest, .roundRest: return .cyan
        case .warmUp: return .orange
        case .stretch: return .purple
        case nil: return .white
        }
    }
}
