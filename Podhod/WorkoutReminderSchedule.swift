import Foundation

struct WorkoutReminderSchedule: Equatable {
    struct Plan: Equatable {
        let dayKey: String
        let workoutID: UUID?
        let location: WorkoutLocation?

        var preferenceKey: String? {
            workoutID.map { "\(dayKey).\(location?.rawValue ?? "gym").\($0.uuidString)" }
        }
    }

    struct Slot: Equatable {
        enum Kind: Equatable {
            case chooseTime
            case hourBefore(WorkoutLocation?)
            case halfHourBefore(WorkoutLocation?)

            var identifier: String {
                switch self {
                case .chooseTime: "time"
                case .hourBefore(let location): "60.\(location?.rawValue ?? "gym")"
                case .halfHourBefore(let location): "30.\(location?.rawValue ?? "gym")"
                }
            }
        }

        let dayKey: String
        let date: Date
        let kind: Kind
    }

    let workspaceID: String
    let plans: [Plan]
    let times: [String: Int]
    let timezone: String

    func slots(after now: Date, limit: Int) -> [Slot] {
        let calendar = TrainingCalendar(timezone: timezone)
        var reminders: [Slot] = []
        var daysWithoutTime: Set<String> = []
        for plan in plans {
            guard let day = calendar.date(from: plan.dayKey) else { continue }
            guard let minute = plan.preferenceKey.flatMap({ times[$0] }), (0..<1440).contains(minute) else {
                daysWithoutTime.insert(plan.dayKey)
                continue
            }
            guard let start = calendar.calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day),
                  calendar.dayKey(for: start) == plan.dayKey else { continue }
            let hourBefore = start.addingTimeInterval(-3600)
            let halfHourBefore = start.addingTimeInterval(-1800)
            if hourBefore > now { reminders.append(Slot(dayKey: plan.dayKey, date: hourBefore, kind: .hourBefore(plan.location))) }
            if halfHourBefore > now { reminders.append(Slot(dayKey: plan.dayKey, date: halfHourBefore, kind: .halfHourBefore(plan.location))) }
        }
        let promptsByDay = daysWithoutTime.sorted().map { key -> [Slot] in
            guard let day = calendar.date(from: key) else { return [] }
            return (9...23).compactMap { hour in
                guard let date = calendar.calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day),
                      date > now, calendar.dayKey(for: date) == key else { return nil }
                return Slot(dayKey: key, date: date, kind: .chooseTime)
            }
        }
        let today = calendar.dayKey(for: now)
        let todayPrompts = promptsByDay.first { $0.first?.dayKey == today } ?? []
        let todayReminders = reminders.filter { calendar.calendar.isDate($0.date, inSameDayAs: now) }
        let todaySlots = (todayPrompts + todayReminders).sorted { $0.date < $1.date }
        let upcomingReminders = reminders.filter { !calendar.calendar.isDate($0.date, inSameDayAs: now) }.sorted { $0.date < $1.date }
        let upcomingPrompts = promptsByDay.filter { $0.first?.dayKey != today }
        let firstPrompts = upcomingPrompts.compactMap(\.first)
        let laterPrompts = upcomingPrompts.flatMap { $0.dropFirst() }
        return Array((todaySlots + upcomingReminders + firstPrompts + laterPrompts).prefix(max(0, limit)))
    }
}
