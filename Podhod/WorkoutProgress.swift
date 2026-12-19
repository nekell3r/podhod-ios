import Foundation

enum WorkoutProgressPeriod: String, CaseIterable, Identifiable {
    case week, month, allTime

    var id: Self { self }
    var title: String {
        switch self {
        case .week: "7 дней"
        case .month: "30 дней"
        case .allTime: "Всё время"
        }
    }
    var days: Int? {
        switch self {
        case .week: 7
        case .month: 30
        case .allTime: nil
        }
    }
}

struct WorkoutProgressSummary {
    let sessions: [WorkoutSession]
    let completedSets: Int
    let repetitions: Int
    let volume: Double
    let bodyweightSets: Int
    let elapsedSeconds: TimeInterval
    let exerciseSeconds: TimeInterval
    let restSeconds: TimeInterval
    let otherSeconds: TimeInterval
    let untrackedSeconds: TimeInterval

    init(sessions: [WorkoutSession]) {
        self.sessions = sessions.sorted {
            $0.startedAt == $1.startedAt ? $0.id.uuidString < $1.id.uuidString : $0.startedAt > $1.startedAt
        }
        let sets = sessions.flatMap(\.exercises).flatMap(\.sets).filter { $0.isCompleted && $0.isValid }
        completedSets = sets.count
        repetitions = sets.reduce(0) { $0 + ($1.repValue ?? 0) }
        volume = sets.reduce(0) { $0 + $1.volume }
        bodyweightSets = sets.filter { $0.weightValue == 0 }.count
        elapsedSeconds = sessions.reduce(0) { $0 + max(0, $1.duration) }
        var exercise: TimeInterval = 0
        var rest: TimeInterval = 0
        var other: TimeInterval = 0
        var unknown: TimeInterval = 0
        for session in sessions {
            if let timing = session.timing, timing.isValid(for: session), let totals = session.timingTotals() {
                exercise += totals.exerciseSeconds
                rest += totals.restSeconds
                other += totals.otherSeconds
                unknown += totals.untrackedSeconds
            } else {
                unknown += max(0, session.duration)
            }
        }
        exerciseSeconds = exercise
        restSeconds = rest
        otherSeconds = other
        untrackedSeconds = unknown
    }
}

struct WorkoutProgressReport {
    let period: WorkoutProgressPeriod
    let interval: DateInterval?
    let previousInterval: DateInterval?
    let historyInPeriod: [WorkoutSession]
    let current: WorkoutProgressSummary
    let previous: WorkoutProgressSummary?

    init(history: [WorkoutSession], period: WorkoutProgressPeriod, calendar: TrainingCalendar,
         location: WorkoutLocation? = nil, now: Date = Date()) {
        self.period = period
        let finished = history.filter {
            guard let end = $0.finishedAt else { return false }
            return $0.startedAt.timeIntervalSinceReferenceDate.isFinite && end.timeIntervalSinceReferenceDate.isFinite &&
                end >= $0.startedAt
        }
        guard let days = period.days else {
            interval = nil
            previousInterval = nil
            historyInPeriod = finished.sorted { $0.startedAt > $1.startedAt }
            current = WorkoutProgressSummary(sessions: historyInPeriod.filter { $0.location == location })
            previous = nil
            return
        }
        let today = calendar.calendar.startOfDay(for: now)
        guard let start = calendar.calendar.date(byAdding: .day, value: 1 - days, to: today),
              let end = calendar.calendar.date(byAdding: .day, value: 1, to: today),
              let previousStart = calendar.calendar.date(byAdding: .day, value: -days, to: start) else {
            interval = nil
            previousInterval = nil
            historyInPeriod = []
            current = WorkoutProgressSummary(sessions: [])
            previous = nil
            return
        }
        interval = DateInterval(start: start, end: end)
        previousInterval = DateInterval(start: previousStart, end: start)
        historyInPeriod = finished.filter { $0.startedAt >= start && $0.startedAt < end }.sorted { $0.startedAt > $1.startedAt }
        current = WorkoutProgressSummary(sessions: historyInPeriod.filter { $0.location == location })
        previous = WorkoutProgressSummary(sessions: finished.filter {
            $0.location == location && $0.startedAt >= previousStart && $0.startedAt < start
        })
    }
}

enum ExerciseProgressMetric: String, CaseIterable, Identifiable {
    case weight, repetitions, volume, reserve

    var id: Self { self }
    var title: String {
        switch self {
        case .weight: "Вес"
        case .repetitions: "Повторы"
        case .volume: "Объём"
        case .reserve: "Запас"
        }
    }
    var unit: String {
        switch self {
        case .weight, .volume: "кг"
        case .repetitions: "повторов"
        case .reserve: "повторов в запасе"
        }
    }
    var explanation: String {
        switch self {
        case .weight: "Максимальный вес выполненного подхода за тренировку. Сравнивай при схожих повторах и запасе."
        case .repetitions: "Максимальное число повторов в одном выполненном подходе. Вес и запас смотри в исходной записи."
        case .volume: "Сумма веса × повторы выполненных подходов этого упражнения. Собственный вес с записью 0 кг не добавляет килограммы."
        case .reserve: "Минимальный указанный запас за тренировку. 5+ — верхняя категория; отсутствие оценки не считается отказом."
        }
    }

    func value(in point: ExerciseProgressPoint) -> Double? {
        switch self {
        case .weight: point.weight
        case .repetitions: Double(point.repetitions)
        case .volume: point.volume
        case .reserve: point.minimumReserve.map(Double.init)
        }
    }
}

struct WorkoutSetRecord: Identifiable {
    let session: WorkoutSession
    let exercise: SessionExercise
    let number: Int
    let set: LoggedSet
    var id: UUID { self.set.id }
}

struct ExerciseProgressPoint: Identifiable {
    let session: WorkoutSession
    let weight: Double
    let repetitions: Int
    let volume: Double
    let minimumReserve: Int?
    let assessedSets: Int
    var id: UUID { session.id }
}

struct WorkoutExerciseProgress {
    let records: [WorkoutSetRecord]
    let points: [ExerciseProgressPoint]

    init(sessions: [WorkoutSession], exercise: Exercise, catalog: ExerciseCatalog = .bundled) {
        let canonicalID = catalog.entry(for: exercise.id)?.id ?? exercise.id
        var records: [WorkoutSetRecord] = []
        var points: [ExerciseProgressPoint] = []
        let ordered = sessions.sorted {
            $0.startedAt == $1.startedAt ? $0.id.uuidString < $1.id.uuidString : $0.startedAt < $1.startedAt
        }
        for session in ordered where session.finishedAt != nil {
            let matching = session.exercises.filter { (catalog.entry(for: $0.exercise.id)?.id ?? $0.exercise.id) == canonicalID }
            let performed = matching.flatMap { item in
                item.sets.enumerated().compactMap { index, set -> WorkoutSetRecord? in
                    guard set.isCompleted, set.isValid else { return nil }
                    return WorkoutSetRecord(session: session, exercise: item, number: index + 1, set: set)
                }
            }
            guard !performed.isEmpty else { continue }
            records.append(contentsOf: performed)
            let reserves = performed.compactMap { record -> Int? in
                guard let reserve = record.set.repsInReserve, reserve != .notRecorded else { return nil }
                return reserve.rawValue
            }
            points.append(ExerciseProgressPoint(session: session,
                weight: performed.compactMap { $0.set.weightValue }.max() ?? 0,
                repetitions: performed.compactMap { $0.set.repValue }.max() ?? 0,
                volume: performed.reduce(0) { $0 + $1.set.volume },
                minimumReserve: reserves.min(), assessedSets: reserves.count))
        }
        self.records = records
        self.points = points
    }

    var bestWeight: WorkoutSetRecord? {
        records.filter { ($0.set.weightValue ?? 0) > 0 }.max {
            if $0.set.weightValue != $1.set.weightValue { return ($0.set.weightValue ?? 0) < ($1.set.weightValue ?? 0) }
            return ($0.set.repValue ?? 0) < ($1.set.repValue ?? 0)
        }
    }
    var bestRepetitions: WorkoutSetRecord? {
        records.max {
            if $0.set.repValue != $1.set.repValue { return ($0.set.repValue ?? 0) < ($1.set.repValue ?? 0) }
            return ($0.set.weightValue ?? 0) < ($1.set.weightValue ?? 0)
        }
    }
    var bestSetVolume: WorkoutSetRecord? {
        records.filter { $0.set.volume > 0 }.max { $0.set.volume < $1.set.volume }
    }
}

extension Exercise {
    var historyID: UUID { ExerciseCatalog.bundled.entry(for: id)?.id ?? id }
}

extension TrainingArchive {
    func previousWorkout(for session: WorkoutSession) -> WorkoutSession? {
        let scheduled = (scheduledWeeks ?? []).flatMap(\.workouts)
        let currentPlan = scheduled.first { $0.id == session.scheduledWorkoutID }
        let currentTitle = session.programTitle
        let currentExercises = session.exercises.map { $0.exercise.historyID }.sorted()
        let variant = session.context?.variant ?? ""

        return history.sorted { $0.startedAt > $1.startedAt }.first { candidate in
            guard candidate.location == session.location, candidate.id != session.id, candidate.startedAt < session.startedAt,
                  let end = candidate.finishedAt, candidate.startedAt <= end, end <= session.startedAt,
                  candidate.completedSets > 0,
                  candidate.context?.cycle?.cycleID == session.context?.cycle?.cycleID,
                  (candidate.context?.variant ?? "") == variant else { return false }
            if !variant.isEmpty { return true }
            guard candidate.programTitle == currentTitle else { return false }

            // A move keeps the weekly appointment, while recurring weeks copy the template's card IDs.
            if let currentPlan, let priorPlan = scheduled.first(where: { $0.id == candidate.scheduledWorkoutID }) {
                guard currentPlan.matchesSnapshot(session), priorPlan.matchesSnapshot(candidate) else { return false }
                return Set(currentPlan.exercises.map(\.id)) == Set(priorPlan.exercises.map(\.id))
            }

            // A synced history may arrive without its week. Never infer a block from its weekday.
            guard !currentTitle.isEmpty,
                  (session.context?.loadType ?? .regular) == (candidate.context?.loadType ?? .regular),
                  candidate.exercises.map({ $0.exercise.historyID }).sorted() == currentExercises else { return false }
            return true
        }
    }
}

private extension WorkoutSession {
    var programTitle: String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return TrainingDay.names.contains(name) ? "" : name
    }
}

private extension ScheduledWorkout {
    func matchesSnapshot(_ session: WorkoutSession) -> Bool {
        guard context == session.context, title.trimmingCharacters(in: .whitespacesAndNewlines) == session.programTitle,
              !exercises.isEmpty else { return false }
        let recorded = Set(session.exercises.map { $0.exercise.historyID })
        return exercises.allSatisfy { recorded.contains($0.exercise.historyID) }
    }
}

struct WorkoutExerciseSummary: Identifiable {
    let id: UUID
    let name: String
    let completedSets: Int
    let maximumWeight: Double?
    let time: WorkoutExerciseTimingTotals?
}

extension WorkoutSession {
    var hasCompleteTiming: Bool {
        guard let totals = timingTotals() else { return false }
        return totals.untrackedSeconds <= 0.001
    }

    var exerciseSummaries: [WorkoutExerciseSummary] {
        let times = timingTotals()?.exercises
        let cards = Dictionary(grouping: exercises) { $0.exercise.historyID }
        var seen = Set<UUID>()
        return exercises.compactMap { card in
            let id = card.exercise.historyID
            guard seen.insert(id).inserted, let matches = cards[id] else { return nil }
            let sets = matches.flatMap(\.sets).filter { $0.isCompleted && $0.isValid }
            let time = times.map { times in
                matches.reduce(into: WorkoutExerciseTimingTotals()) { total, item in
                    total.exerciseSeconds += times[item.id]?.exerciseSeconds ?? 0
                    total.restSeconds += times[item.id]?.restSeconds ?? 0
                }
            }
            return WorkoutExerciseSummary(id: id, name: card.exercise.name, completedSets: sets.count,
                maximumWeight: sets.compactMap(\.weightValue).max(), time: time)
        }
    }
}
