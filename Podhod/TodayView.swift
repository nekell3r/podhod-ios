import SwiftUI

struct TodayView: View {
    var store: WorkoutStore
    var start: () -> Void
    var openProgram: () -> Void
    var openAccount: () -> Void
    var sync: CloudSynchronization
    var protein: ProteinTracker
    var reminders: AppNotifications
    let workspaceID: String?
    @Binding var reminderRoute: AppNotifications.WorkoutRoute?
    @State private var showEditor = false
    @State private var plannedHome: ScheduledWorkout?
    @State private var showHomeEditor = false
    @State private var startedHomeID: UUID?
    @State private var showStop = false
    @State private var stoppingSession: WorkoutSession?
    @State private var detailExercise: Exercise?
    @State private var selectedDate: Date?
    @State private var reminderDay: String?
    private var date: Date { selectedDate ?? Date() }
    private var isToday: Bool { store.trainingCalendar.dayKey(for: date) == store.trainingCalendar.dayKey(for: Date()) }
    private var day: TrainingDay { store.scheduledWeek(containing: date).day(on: date, calendar: store.trainingCalendar) }
    private var home: ScheduledWorkout? { store.homeWorkout(on: date) }
    private var isEmpty: Bool { store.archive.week.allSatisfy { $0.exercises.isEmpty } && (store.archive.scheduledWeeks ?? []).allSatisfy { $0.workouts.isEmpty } }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    HStack {
                        HStack(spacing: 7) {
                            Image(systemName: "dumbbell.fill").foregroundStyle(Color.gymLime)
                            Text("ПОДХОД").font(.system(.caption, design: .rounded).weight(.black)).tracking(3)
                        }
                        Spacer()
                        Text(Date.now.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "ru_RU"))))
                            .font(.caption).foregroundStyle(Color.gymMuted)
                        Button(action: openAccount) {
                            Image(systemName: "person.crop.circle").font(.title2).foregroundStyle(Color.gymLime)
                                .frame(width: 40, height: 44)
                        }.buttonStyle(.plain).accessibilityLabel("Аккаунт и синхронизация")
                    }.padding(.top, 14)
                    VStack(alignment: .leading, spacing: 7) {
                        Text(isToday ? "Сегодня" : day.name).font(.system(size: 42, weight: .bold, design: .rounded))
                        Text(isToday ? day.name + ". Твой темп, твой прогресс." : store.trainingCalendar.dayLabel(for: date) + " · Просмотр программы").font(.subheadline).foregroundStyle(Color.gymMuted)
                    }
                    HStack {
                        Button {
                            selectedDate = store.trainingCalendar.calendar.date(byAdding: .weekOfYear, value: -1, to: date)
                        } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                            .accessibilityLabel("Предыдущая неделя")
                        Spacer()
                        Button("К сегодняшнему дню") { selectedDate = nil }
                            .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                            .accessibilityIdentifier("today.return")
                        Spacer()
                        Button {
                            selectedDate = store.trainingCalendar.calendar.date(byAdding: .weekOfYear, value: 1, to: date)
                        } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                            .accessibilityLabel("Следующая неделя")
                    }.buttonStyle(.plain).foregroundStyle(Color.gymLime)
                    weekStrip
                    if workspaceID != nil, !store.workoutReminderPlans(on: date).isEmpty,
                       store.trainingCalendar.dayKey(for: date) >= TrainingCalendar().dayKey(for: Date()) {
                        Button { reminderDay = store.trainingCalendar.dayKey(for: date) } label: {
                            Label("Время и напоминания о тренировке", systemImage: "bell")
                                .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                        }.buttonStyle(.plain).foregroundStyle(Color.gymLime)
                    }
                    Button(action: openAccount) {
                        Label(sync.status, systemImage: "icloud").font(.caption).foregroundStyle(Color.gymMuted)
                    }.buttonStyle(.plain)
                    if isToday, let active = store.archive.active {
                        VStack(alignment: .leading, spacing: 16) {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Label(active.location == .home ? "ДОМА · В ПРОЦЕССЕ" : "ЗАЛ · В ПРОЦЕССЕ", systemImage: "circle.fill")
                                    .font(.system(size: 10, weight: .bold)).tracking(1).foregroundStyle(Color.gymLime)
                                Spacer(minLength: 0)
                                Button {
                                    stoppingSession = active
                                    showStop = true
                                } label: { Label("Остановить", systemImage: "stop.circle") }
                                    .font(.caption.weight(.semibold)).foregroundStyle(.red)
                                    .frame(minHeight: 44)
                                    .accessibilityHint("Сохранить выполненные подходы или отменить тренировку без записи")
                            }
                            Text(active.title).font(.system(.title, design: .rounded).bold())
                            Text("Записано \(active.completedSets) из \(active.totalSets) подходов")
                                .font(.subheadline).foregroundStyle(Color.gymMuted)
                            Button(action: start) { Label("Продолжить тренировку", systemImage: "play.fill") }.buttonStyle(PrimaryButton())
                        }.modifier(GymCard())
                    } else if isToday && isEmpty && home == nil {
                        onboarding
                    } else if !day.exercises.isEmpty {
                        workoutCard
                    } else if home == nil {
                        restCard
                    }
                    if let home {
                        HomePlanCard(workout: home, canStart: isToday && store.archive.active == nil) {
                            plannedHome = home
                        }.modifier(GymCard())
                    }
                    if isToday {
                        if store.archive.active == nil {
                            Button { showHomeEditor = true } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "house.fill").font(.title2).foregroundStyle(Color.gymLime)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(home == nil ? "Домашняя тренировка" : "Дома без плана").font(.headline)
                                        Text("Выбрать упражнения на сегодня").font(.caption).foregroundStyle(Color.gymMuted)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(Color.gymLime)
                                }.frame(minHeight: 44).modifier(GymCard())
                            }.buttonStyle(.plain).accessibilityIdentifier("today.home")
                        }
                        ProteinTodayCard(tracker: protein, reminders: reminders)
                        CreatineTodayCard(store: store, reminders: reminders)
                    }
                    if !day.exercises.isEmpty {
                        VStack(spacing: 12) {
                            SectionLabel(title: home != nil ? "План зала" : (isToday ? "План на сегодня" : "План на выбранный день"), detail: "Упражнений: \(day.exercises.count)")
                            VStack(spacing: 2) {
                                ForEach(Array(day.exercises.enumerated()), id: \.element.id) { index, exercise in
                                    Button { detailExercise = exercise.exercise } label: {
                                        ExerciseRow(plan: exercise, number: index + 1)
                                    }.buttonStyle(.plain)
                                        .accessibilityHint("Открыть мышцы, технику и видео упражнения")
                                    if index < day.exercises.count - 1 { Divider().overlay(.white.opacity(0.03)) }
                                }
                            }.modifier(GymCard())
                            if isToday {
                                Button("Изменить тренировку") { showEditor = true }.font(.subheadline).foregroundStyle(Color.gymMuted).padding(.top, 4)
                            }
                        }
                    }
                    workoutStats(location: nil)
                    workoutStats(location: .home)
                    Text("Каждый записанный подход — шаг вперёд.")
                        .font(.caption).foregroundStyle(Color.gymMuted).frame(maxWidth: .infinity).padding(.bottom, 16)
                }.padding(.horizontal, 22)
            }
        }
        .task { store.ensureWeek(containing: Date()) }
        .task(id: store.trainingCalendar.dayKey(for: store.trainingCalendar.weekStart(containing: date))) {
            sync.focusedWeekStart = store.trainingCalendar.dayKey(for: store.trainingCalendar.weekStart(containing: date))
        }
        .onDisappear { sync.focusedWeekStart = nil }
        .onChange(of: reminderRoute, initial: true) { _, route in
            guard let route else { return }
            reminderRoute = nil
            guard route.workspaceID == workspaceID,
                  let plannedDate = store.trainingCalendar.date(from: route.dayKey) else { return }
            selectedDate = plannedDate
            if route.asksForTime, route.dayKey >= TrainingCalendar().dayKey(for: Date()),
               !store.workoutReminderPlans(on: plannedDate).isEmpty {
                reminderDay = route.dayKey
            }
        }
        .sheet(isPresented: Binding(get: { reminderDay != nil }, set: { if !$0 { reminderDay = nil } })) {
            if let workspaceID, let reminderDay, let plannedDate = store.trainingCalendar.date(from: reminderDay) {
                WorkoutReminderEditor(store: store, reminders: reminders, date: plannedDate, workspaceID: workspaceID)
            }
        }
        .modifier(HomePlanEditor(store: store, selected: $plannedHome, start: start))
        .sheet(isPresented: $showEditor) { DayEditor(store: store, day: day, destination: .scheduled(Date())) }
        .sheet(isPresented: $showHomeEditor, onDismiss: {
            if let startedHomeID, store.archive.active?.id == startedHomeID { start() }
            startedHomeID = nil
        }) {
            DayEditor(store: store, day: TrainingDay(weekday: day.weekday, title: "", exercises: []),
                      destination: .home(expected: nil) { startedHomeID = $0 })
        }
        .sheet(item: $detailExercise) { exercise in ExerciseDetailView(exercise: exercise) }
        .confirmationDialog("Остановить тренировку?", isPresented: $showStop, titleVisibility: .visible, presenting: stoppingSession) { session in
            if session.completedSets > 0 {
                Button("Сохранить выполненное и завершить") {
                    guard store.archive.active?.id == session.id else {
                        store.errorMessage = "Активная тренировка уже изменилась. Проверь её перед остановкой."
                        return
                    }
                    store.finish(allowPartial: true)
                }
            }
            Button("Отменить без записи", role: .destructive) {
                guard store.archive.active?.id == session.id else {
                    store.errorMessage = "Активная тренировка уже изменилась. Проверь её перед отменой."
                    return
                }
                store.discardActive()
            }
            Button("Продолжить тренировку", role: .cancel) {}
        } message: { session in
            Text(session.completedSets > 0
                 ? "Выполнено подходов: \(session.completedSets). Можно сохранить их в историю. При отмене без записи текущая тренировка и все её записи будут удалены."
                 : "Выполненных подходов пока нет. Отмена удалит текущую тренировку и введённые значения, не добавляя запись в историю.")
        }
    }

    private var weekStrip: some View {
        HStack(spacing: 6) {
            ForEach(store.trainingCalendar.weekDates(containing: date), id: \.self) { itemDate in
                let item = store.scheduledWeek(containing: itemDate).day(on: itemDate, calendar: store.trainingCalendar)
                let hasHome = store.homeWorkout(on: itemDate) != nil
                let selected = store.trainingCalendar.dayKey(for: itemDate) == store.trainingCalendar.dayKey(for: date)
                let today = store.trainingCalendar.dayKey(for: itemDate) == store.trainingCalendar.dayKey(for: Date())
                Button { selectedDate = today ? nil : itemDate } label: {
                    VStack(spacing: 9) {
                        Text(item.shortName).font(.caption2.bold())
                        Image(systemName: item.exercises.isEmpty ? (hasHome ? "house.fill" : "minus") : "dumbbell.fill").font(.system(size: 13, weight: .semibold))
                        Circle().fill(today ? (selected ? Color.gymBackground : .gymLime) : .clear).frame(width: 4, height: 4)
                    }.frame(maxWidth: .infinity).padding(.vertical, 12)
                        .foregroundStyle(selected ? Color.gymBackground : (item.exercises.isEmpty && !hasHome ? .gymMuted : .white))
                        .background(selected ? Color.gymLime : .gymCard, in: RoundedRectangle(cornerRadius: 17))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityLabel("\(item.name), \(item.exercises.isEmpty ? "отдых" : "тренировка")\(today ? ", сегодня" : "")")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("today.day.\(item.weekday)")
            }
        }
    }

    private var workoutCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(home == nil ? "ВРЕМЯ ДЛЯ СЕБЯ" : "ЗАЛ · ПО ПЛАНУ").font(.system(size: 10, weight: .bold)).tracking(2).foregroundStyle(Color.gymLime)
                Spacer()
                Image(systemName: "arrow.up.right").foregroundStyle(Color.gymLime)
            }
            Text(day.title.isEmpty ? "Твоя тренировка" : day.title).font(.system(size: 30, weight: .bold, design: .rounded))
            HStack(spacing: 18) {
                Label("\(day.exercises.count) упр.", systemImage: "dumbbell")
                Label("\(day.setCount) подх.", systemImage: "square.stack")
            }.font(.caption).foregroundStyle(Color.gymMuted)
            ExerciseArt(kind: day.exercises.first?.exercise.illustration ?? "bench")
                .frame(height: 155).padding(.vertical, -6)
            if isToday {
                Button {
                    if store.startScheduled(on: Date()) { start() }
                } label: { Label("Начать тренировку", systemImage: "play.fill") }.buttonStyle(PrimaryButton())
            }
        }.modifier(GymCard())
    }

    private var onboarding: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("ТВОЯ ТОЧКА ОТСЧЁТА").font(.system(size: 10, weight: .bold)).tracking(2).foregroundStyle(Color.gymLime)
            Text("Сильнее.\nПодход за подходом.").font(.system(size: 30, weight: .bold, design: .rounded))
            ExerciseArt(kind: "bench").frame(height: 160)
            Text("Составь неделю тренировок. В зале останется только открыть «Сегодня» и записывать результат.")
                .font(.subheadline).foregroundStyle(Color.gymMuted).lineSpacing(4)
            Button(action: openProgram) { Label("Составить программу", systemImage: "plus") }.buttonStyle(PrimaryButton())
            Button("Взять пример на 3 дня") { store.loadExample() }
                .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 8)
        }.modifier(GymCard())
    }

    private var restCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "leaf").font(.system(size: 36)).foregroundStyle(Color.gymLime)
            Text("День восстановления").font(.system(.title, design: .rounded).bold())
            Text(isToday ? "На сегодня упражнений нет. Отдых — тоже часть программы." : "На этот день упражнений нет.").font(.subheadline).foregroundStyle(Color.gymMuted)
            if isToday, let next = nextDay {
                Text("Дальше: \(next.name.lowercased()) · \(next.title.isEmpty ? "тренировка" : next.title)")
                    .font(.caption).foregroundStyle(.white)
            }
            if isToday {
                Button("Добавить тренировку на сегодня") { showEditor = true }.buttonStyle(PrimaryButton())
            }
        }.modifier(GymCard())
    }

    private var nextDay: TrainingDay? {
        (1...7).compactMap { offset -> TrainingDay? in
            guard let date = store.trainingCalendar.calendar.date(byAdding: .day, value: offset, to: Date()) else { return nil }
            let day = store.scheduledWeek(containing: date).day(on: date, calendar: store.trainingCalendar)
            return day.exercises.isEmpty ? nil : day
        }.first
    }

    @ViewBuilder private func workoutStats(location: WorkoutLocation?) -> some View {
        let sessions = store.archive.history.filter { $0.location == location }
        if !sessions.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(location == .home ? "Дом" : "Зал").font(.headline)
                HStack(spacing: 0) {
                    stat(value: "\(sessions.count)", label: "Тренировки")
                    Spacer()
                    stat(value: "\(sessions.reduce(0) { $0 + $1.completedSets })", label: "Подходы")
                    Spacer()
                    stat(value: weightText(sessions.reduce(0) { $0 + $1.volume } / 1000), label: "Объём, т")
                }
            }.modifier(GymCard())
        }
    }

    private func stat(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(value).font(.system(.title2, design: .rounded).bold()).foregroundStyle(Color.gymLime)
            Text(label).font(.system(size: 10)).foregroundStyle(Color.gymMuted)
        }
    }
}

private struct WorkoutReminderEditor: View {
    let store: WorkoutStore
    let reminders: AppNotifications
    let date: Date
    let workspaceID: String
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                let plans = store.workoutReminderPlans(on: date)
                ForEach(plans, id: \.location) { plan in
                    let minute = plan.preferenceKey.flatMap { reminders.workoutTimes(for: workspaceID)[$0] }
                    Section(plan.location == .home ? "Дома" : "В зале") {
                        WorkoutReminderTime(savedMinute: minute) { minute in
                            if plan.location != .home && !store.ensureWeek(containing: date) {
                                message = store.errorMessage ?? "Не удалось сохранить время."
                                return
                            }
                            guard let current = store.workoutReminderPlans(on: date).first(where: { $0.location == plan.location }),
                                  plan.workoutID == nil || current.workoutID == plan.workoutID else {
                                message = "План изменился. Открой тренировку заново."
                                return
                            }
                            reminders.setWorkoutTime(minute, for: current, workspaceID: workspaceID)
                        }
                        if plan.location != .home, let workoutID = plan.workoutID {
                            let week = store.scheduledWeek(containing: date)
                            WorkoutMoveMenu(store: store, workoutID: workoutID, weekStart: week.weekStart,
                                            dates: store.trainingCalendar.weekDates(containing: date)) { moved in
                                if moved { dismiss() }
                                else { message = store.errorMessage ?? "Не удалось перенести тренировку." }
                            } label: {
                                Label("Перенести тренировку", systemImage: "arrow.left.arrow.right")
                            }
                        }
                    }
                }
                if plans.isEmpty {
                    Text("На выбранный день нет предстоящих тренировок.")
                } else {
                    Text("Без времени напомним каждый час с 09:00. Когда укажешь время, напомним за час и за 30 минут.")
                        .font(.footnote)
                }
                if reminders.authorizationStatus == .denied {
                    Text("Разреши уведомления для «Подхода» в настройках iPhone.")
                }
                if let error = message ?? reminders.workoutReminderError {
                    Text(error).foregroundStyle(.red)
                }
            }
            .navigationTitle("Время тренировки")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
        }
    }
}

private struct WorkoutReminderTime: View {
    let savedMinute: Int?
    let save: (Int?) -> Void
    @State private var selection = Date().addingTimeInterval(3600)

    private var minute: Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: selection)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    var body: some View {
        DatePicker("Начало", selection: $selection, displayedComponents: .hourAndMinute)
            .onChange(of: savedMinute, initial: true) { _, minute in
                if let minute, let date = Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) {
                    selection = date
                }
            }
        Button("Сохранить время") { save(minute) }.disabled(minute == savedMinute)
        if savedMinute != nil {
            Button("Убрать время", role: .destructive) { save(nil) }
        }
    }
}
