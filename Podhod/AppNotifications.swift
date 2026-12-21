import Foundation
import Observation
import UserNotifications
#if os(iOS)
import UIKit
#endif

@MainActor @Observable
final class AppNotifications: NSObject, UNUserNotificationCenterDelegate {
    struct WorkoutRoute: Equatable {
        let deliveryID: String
        let workspaceID: String
        let dayKey: String
        let asksForTime: Bool
    }

    enum Supplement: String, CaseIterable {
        case protein, creatine

        var preferenceKey: String { "podhod.\(rawValue)-reminders.enabled" }
        var notificationPrefix: String { "dev.podhod.\(rawValue)." }

        var series: [SupplementReminderSchedule.Series] {
            switch self {
            case .protein: [.proteinMorning, .proteinEvening]
            case .creatine: [.creatine]
            }
        }
    }

    private(set) var isBusy = false
    private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    private(set) var workoutRoute: WorkoutRoute?
    private(set) var workoutReminderError: String?
    private var enabledSupplements: Set<Supplement> = []
    private var errors: [Supplement: String] = [:]
    @ObservationIgnored private let center: UNUserNotificationCenter
    @ObservationIgnored private var mutedUntil: [SupplementReminderSchedule.Series: Date]?
    @ObservationIgnored private var refreshPending = false
    @ObservationIgnored private var workoutSchedule: WorkoutReminderSchedule?
    @ObservationIgnored private var workoutRemindersForeground = false
    private var workoutTimes: [String: Int] = UserDefaults.standard.dictionary(forKey: "podhod.workout-reminder-times") as? [String: Int] ?? [:]

    nonisolated private static let workoutPrefix = "dev.podhod.workout-reminder."

    override init() {
        center = .current()
        super.init()
        enabledSupplements = Set(Supplement.allCases.filter { UserDefaults.standard.bool(forKey: $0.preferenceKey) })
        center.delegate = self
    }

    var enabled: Bool { enabledSupplements.contains(.protein) }
    var creatineEnabled: Bool { enabledSupplements.contains(.creatine) }
    var errorMessage: String? { errors[.protein] }
    var creatineErrorMessage: String? { errors[.creatine] }

    var status: String {
        if authorizationStatus == .denied { return "Уведомления запрещены в настройках устройства" }
        if !enabled { return "Напоминания выключены" }
        if !canNotify { return "Для напоминаний нужно разрешение на уведомления" }
        if errorMessage != nil { return "Не удалось запланировать напоминания" }
        return authorizationStatus == .provisional
            ? "Каждые 2 часа с 09:30 до 23:30 · тихая доставка"
            : "Каждые 2 часа с 09:30 до 23:30"
    }

    func synchronizeSupplements(mutedUntil: [SupplementReminderSchedule.Series: Date]?) {
        self.mutedUntil = mutedUntil
        refreshRequests()
    }

    func synchronizeWorkouts(_ schedule: WorkoutReminderSchedule?, foreground: Bool) {
        workoutSchedule = schedule
        workoutRemindersForeground = foreground
        refreshRequests()
    }

    func workoutTimes(for workspaceID: String) -> [String: Int] {
        let prefix = workspaceID + "."
        var times: [String: Int] = [:]
        for (key, minute) in workoutTimes where key.hasPrefix(prefix) {
            times[String(key.dropFirst(prefix.count))] = minute
        }
        return times
    }

    func setWorkoutTime(_ minute: Int?, for plan: WorkoutReminderSchedule.Plan, workspaceID: String) {
        guard workoutSchedule?.workspaceID == workspaceID, let key = plan.preferenceKey else { return }
        workoutTimes[workspaceID + "." + key] = minute
        UserDefaults.standard.set(workoutTimes, forKey: "podhod.workout-reminder-times")
    }

    func consumeWorkoutRoute() {
        workoutRoute = nil
    }

    private func refreshRequests() {
        if isBusy {
            refreshPending = true
        } else {
            Task { await refreshStatus() }
        }
    }

    private func refreshStatus() async {
        guard !isBusy else { refreshPending = true; return }
        isBusy = true
        defer { finishUpdate() }
        authorizationStatus = await center.notificationSettings().authorizationStatus
        if authorizationStatus == .notDetermined, workoutRemindersForeground,
           workoutSchedule?.plans.isEmpty == false {
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
                authorizationStatus = await center.notificationSettings().authorizationStatus
            } catch {
                workoutReminderError = "Не удалось запросить разрешение на уведомления."
            }
        }
        await reconcileRequests()
    }

    func setEnabled(_ enabled: Bool, for supplement: Supplement) async {
        guard !isBusy else { return }
        isBusy = true
        defer { finishUpdate() }
        errors[supplement] = nil

        if enabled {
            do {
                authorizationStatus = await center.notificationSettings().authorizationStatus
                if authorizationStatus == .notDetermined {
                    _ = try await center.requestAuthorization(options: [.alert, .sound])
                    authorizationStatus = await center.notificationSettings().authorizationStatus
                }
                guard canNotify else { return }
            } catch {
                errors[supplement] = "Не удалось включить напоминания. Попробуй ещё раз."
                return
            }
            enabledSupplements.insert(supplement)
        } else {
            enabledSupplements.remove(supplement)
        }
        UserDefaults.standard.set(enabled, forKey: supplement.preferenceKey)
        await reconcileRequests()
        if !enabled {
            let delivered = await center.deliveredNotifications()
            let ids = delivered.map(\.request.identifier).filter { $0.hasPrefix(supplement.notificationPrefix) }
            center.removeDeliveredNotifications(withIdentifiers: ids)
        }
    }

    private var canNotify: Bool {
        authorizationStatus == .authorized || authorizationStatus == .provisional
    }

    private func finishUpdate() {
        isBusy = false
        if refreshPending {
            refreshPending = false
            Task { await refreshStatus() }
        }
    }

    private func reconcileRequests() async {
        let pendingIDs = Set(await center.pendingNotificationRequests().map(\.identifier))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let now = Date()
        let schedule = enabledSupplements.sorted { $0.rawValue < $1.rawValue }.map { supplement in
            let requests: [UNNotificationRequest]
            if let mutedUntil, canNotify {
                requests = supplement.series.flatMap { series in
                    SupplementReminderSchedule.slots(for: series, mutedUntil: mutedUntil[series], now: now, calendar: calendar)
                        .map { Self.supplementRequest(supplement, series: series, slot: $0, calendar: calendar) }
                }
            } else {
                requests = []
            }
            return (supplement, requests)
        }

        let supplementIDs = Set(schedule.flatMap { $0.1.map(\.identifier) })
        let otherCount = pendingIDs.filter { !Self.isSupplementRequest($0) && !$0.hasPrefix(Self.workoutPrefix) }.count
        // Keep a slot for a rest timer if none is currently pending.
        let workoutBudget = 64 - supplementIDs.count - otherCount
            - (pendingIDs.contains(WorkoutRestPresentation.notificationID) ? 0 : 1)
        let workouts: [UNNotificationRequest]
        if let workoutSchedule, canNotify {
            workouts = workoutSchedule.slots(after: now, limit: workoutBudget).map {
                Self.workoutRequest($0, workspaceID: workoutSchedule.workspaceID)
            }
            workoutReminderError = nil
        } else {
            workouts = []
        }
        let desiredIDs = supplementIDs.union(workouts.map(\.identifier))
        let obsolete = pendingIDs.subtracting(desiredIDs).filter { Self.isSupplementRequest($0) || $0.hasPrefix(Self.workoutPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: Array(obsolete))
        for (supplement, requests) in schedule {
            errors[supplement] = nil
            for request in requests where !pendingIDs.contains(request.identifier) {
                guard !refreshPending else { return }
                do {
                    try await center.add(request)
                } catch {
                    errors[supplement] = "Не удалось запланировать напоминания. Открой приложение ещё раз."
                }
            }
        }
        for request in workouts where !pendingIDs.contains(request.identifier) {
            guard !refreshPending else { return }
            do {
                try await center.add(request)
            } catch {
                workoutReminderError = "Не удалось запланировать уведомления о тренировке."
            }
        }
        let delivered = await center.deliveredNotifications()
        let deliveredWorkoutIDs = Set(delivered.map(\.request.identifier).filter { $0.hasPrefix(Self.workoutPrefix) })
        if !deliveredWorkoutIDs.isEmpty {
            let expected: Set<String>
            if let workoutSchedule, canNotify {
                expected = Set(workoutSchedule.slots(after: .distantPast, limit: .max).map {
                    Self.workoutRequestID($0, workspaceID: workoutSchedule.workspaceID)
                })
            } else {
                expected = []
            }
            center.removeDeliveredNotifications(withIdentifiers: Array(deliveredWorkoutIDs.subtracting(expected)))
        }
    }

    private static func workoutRequestID(_ slot: WorkoutReminderSchedule.Slot, workspaceID: String) -> String {
        workoutPrefix + workspaceID + "." + slot.dayKey + "." + slot.kind.identifier + ".\(Int(slot.date.timeIntervalSince1970))"
    }

    private static func workoutRequest(_ slot: WorkoutReminderSchedule.Slot, workspaceID: String) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        switch slot.kind {
        case .chooseTime:
            content.title = "Во сколько сегодня тренировка?"
            content.body = "Выбери время. Запланированный подход проще начать."
        case .hourBefore(let location):
            content.title = location == .home ? "Через час тренировка дома" : "Через час тренировка в зале"
            content.body = "Подготовь всё заранее. Один подход сегодня — ещё один шаг к цели."
        case .halfHourBefore(let location):
            content.title = location == .home ? "До домашней тренировки 30 минут" : "До тренировки в зале 30 минут"
            content.body = "Осталось немного. Начни с разминки и работай в своём темпе."
        }
        content.sound = .default
        content.threadIdentifier = workoutPrefix + workspaceID + "." + slot.dayKey
        content.userInfo = ["workspace": workspaceID, "day": slot.dayKey, "chooseTime": slot.kind == .chooseTime]
        let utc = TrainingCalendar(timezone: "UTC").calendar
        let components = utc.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second], from: slot.date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: workoutRequestID(slot, workspaceID: workspaceID), content: content, trigger: trigger)
    }

    private static func supplementRequest(_ supplement: Supplement, series: SupplementReminderSchedule.Series,
                                          slot: SupplementReminderSchedule.Slot, calendar: Calendar) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        let suffix: String
        switch (series, slot.hour) {
        case (.creatine, 9): suffix = "daily"
        case (.proteinMorning, 9): suffix = "morning"
        case (.proteinEvening, 21): suffix = "evening"
        default: suffix = String(slot.hour)
        }
        switch series {
        case .creatine: content.title = "Креатин"
        case .proteinMorning: content.title = "Протеин — утренний приём"
        case .proteinEvening: content.title = "Протеин — вечерний приём"
        }
        content.body = supplement == .creatine
            ? "Отметь приём креатина в разделе «Сегодня»."
            : "Отметь приём протеина в разделе «Сегодня»."
        content.sound = .default
        var id = supplement.notificationPrefix + suffix
        var components = DateComponents(hour: slot.hour, minute: 30, second: 0)
        if let date = slot.date {
            id += ".deferred.\(Int(date.timeIntervalSince1970))"
            components = calendar.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second], from: date)
        }
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: slot.date == nil)
        return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
    }

    nonisolated private static func isSupplementRequest(_ id: String) -> Bool {
        Supplement.allCases.contains { id.hasPrefix($0.notificationPrefix) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let id = notification.request.identifier
        let shouldPresent = Self.isSupplementRequest(id) || id.hasPrefix(Self.workoutPrefix) || id == WorkoutRestPresentation.notificationID
        completionHandler(shouldPresent ? [.banner, .list, .sound] : [])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        completionHandler()
        let request = response.notification.request
        if request.identifier.hasPrefix(Self.workoutPrefix),
           response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let workspaceID = request.content.userInfo["workspace"] as? String,
           let dayKey = request.content.userInfo["day"] as? String {
            let route = WorkoutRoute(deliveryID: request.identifier, workspaceID: workspaceID, dayKey: dayKey,
                                     asksForTime: request.content.userInfo["chooseTime"] as? Bool == true)
            Task { @MainActor in workoutRoute = route }
            return
        }
        #if os(iOS)
        guard response.notification.request.identifier == WorkoutRestPresentation.notificationID,
              response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let address = response.notification.request.content.userInfo["restControlURL"] as? String else { return }
        Task { @MainActor in
            guard let url = URL(string: address), let request = WorkoutRestLink(url: url), request.action == .open else { return }
            await UIApplication.shared.open(url)
        }
        #endif
    }
}
