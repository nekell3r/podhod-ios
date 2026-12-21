import SwiftUI

struct WorkoutView: View {
    @Bindable var store: WorkoutStore
    @Bindable var restPresentation: WorkoutRestPresentation
    var knowledge: KnowledgeBookmarks
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showFinish = false
    @State private var showDiscard = false
    @State private var stoppingSession: WorkoutSession?
    @State private var summary: WorkoutSession?
    @State private var detailExercise: Exercise?
    @State private var historyExercise: Exercise?
    @State private var settingsSession: WorkoutSession?
    @State private var compositionSession: WorkoutSession?
    @State private var replacementSession: WorkoutSession?
    @State private var showExerciseList = false
    @State private var setToRemove: UUID?
    @FocusState private var inputFocused: Bool

    var body: some View {
        NavigationStack {
            let workout = Group {
                if let summary {
                    completion(summary)
                } else if let session = store.archive.active {
                    training(session)
                } else {
                    ContentUnavailableView("Тренировка не начата", systemImage: "dumbbell", description: Text("Открой программу и выбери тренировку."))
                }
            }
            .background(Color.gymBackground)
            .navigationTitle((summary ?? store.archive.active)?.location == .home ? "Тренировка дома" : "Тренировка")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            #if os(iOS)
            .toolbarBackground(Color.gymBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(summary == nil ? "Свернуть" : "Готово") { dismiss() }.foregroundStyle(Color.gymMuted)
                }
                if summary == nil, store.archive.active != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            inputFocused = false
                            stoppingSession = store.archive.active
                            showFinish = true
                        } label: { Label("Остановить", systemImage: "stop.circle") }
                            .font(.subheadline.weight(.semibold)).tint(.red)
                            .accessibilityHint("Сохранить выполненные подходы или отменить тренировку без записи")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            if let session = store.archive.active {
                                let exercise = session.exercises[session.currentExercise]
                                Button("Настроить отдых", systemImage: "slider.horizontal.3") {
                                    inputFocused = false
                                    settingsSession = session
                                }
                                Button("Состав и порядок", systemImage: "list.bullet") {
                                    inputFocused = false
                                    compositionSession = session
                                }
                                if !exercise.isCompleted {
                                    Button(exercise.isSkipped ? "Вернуть упражнение" : "Пропустить упражнение") {
                                        inputFocused = false
                                        store.setExerciseSkipped(sessionID: session.id, exerciseID: exercise.id, isSkipped: !exercise.isSkipped)
                                    }
                                }
                            }
                            Button("Завершить досрочно") {
                                stoppingSession = store.archive.active
                                showFinish = true
                            }.disabled(store.archive.active?.completedSets == 0)
                            Button("Отменить тренировку", role: .destructive) {
                                stoppingSession = store.archive.active
                                showDiscard = true
                            }
                        } label: { Image(systemName: "ellipsis.circle") }
                            .accessibilityLabel("Действия тренировки")
                    }
                }
                #if os(iOS)
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Готово") { inputFocused = false }
                }
                #endif
            }
            workout.confirmationDialog("Остановить тренировку?", isPresented: $showFinish, titleVisibility: .visible, presenting: stoppingSession) { session in
                if session.completedSets > 0 {
                    Button("Сохранить выполненное и завершить") {
                        guard store.archive.active?.id == session.id else {
                            store.errorMessage = "Активная тренировка уже изменилась. Проверь её перед остановкой."
                            return
                        }
                        finish(partial: true)
                    }
                }
                Button("Отменить без записи", role: .destructive) {
                    guard store.archive.active?.id == session.id else {
                        store.errorMessage = "Активная тренировка уже изменилась. Проверь её перед отменой."
                        return
                    }
                    if store.discardActive() { dismiss() }
                }
                Button("Продолжить тренировку", role: .cancel) {}
            } message: { session in
                Text(session.completedSets > 0
                     ? "Выполнено подходов: \(session.completedSets). Можно сохранить их в историю. При отмене без записи текущая тренировка и все её записи будут удалены."
                     : "Выполненных подходов пока нет. Отмена удалит текущую тренировку и введённые значения, не добавляя запись в историю.")
            }
            .confirmationDialog("Отменить тренировку без записи?", isPresented: $showDiscard, titleVisibility: .visible, presenting: stoppingSession) { session in
                Button("Отменить без записи", role: .destructive) {
                    guard store.archive.active?.id == session.id else {
                        store.errorMessage = "Активная тренировка уже изменилась. Проверь её перед отменой."
                        return
                    }
                    if store.discardActive() { dismiss() }
                }
                Button("Продолжить тренировку", role: .cancel) {}
            } message: { _ in Text("Текущая тренировка и все её записи будут удалены. История не пополнится.") }
            .alert("Проверь данные", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
                Button("Понятно") { store.errorMessage = nil }
            } message: { Text(store.errorMessage ?? "") }
        }
        .tint(.gymLime).preferredColorScheme(.dark)
        .interactiveDismissDisabled(summary == nil)
        .sheet(item: $detailExercise) { exercise in ExerciseDetailView(exercise: exercise, bookmarks: knowledge) }
        .sheet(item: $historyExercise) { exercise in
            ExerciseHistoryView(store: store, exercise: exercise, location: store.archive.active?.location)
        }
        .sheet(item: $settingsSession) { session in
                WorkoutRestSettings(store: store, sessionID: session.id, exercise: session.exercises[session.currentExercise], restPresentation: restPresentation)
        }
        .sheet(item: $compositionSession) { session in
            WorkoutCompositionView(store: store, sessionID: session.id)
        }
        .sheet(item: $replacementSession) { session in
            WorkoutExercisePicker(store: store, sessionID: session.id, replacing: session.exercises[session.currentExercise])
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if summary == nil, !inputFocused, !dynamicTypeSize.isAccessibilitySize, let session = store.archive.active {
                VStack(spacing: 10) {
                    WorkoutRestBar(store: store)
                    workoutNavigation(session)
                }.padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
                    .background(Color.gymBackground).tint(.gymLime)
                    .overlay(alignment: .top) { Divider() }
            }
        }
    }

    private func training(_ session: WorkoutSession) -> some View {
        let exercise = session.exercises[session.currentExercise]
        let candidates = session.supersetCandidates
        let remainingSets = exercise.sets.count(where: { !$0.isCompleted })
        let partners = candidates.contains(where: { $0.id == exercise.id }) ? candidates.filter {
            $0.id != exercise.id && $0.sets.count(where: { !$0.isCompleted }) == remainingSets
        } : []
        let exerciseHeaderLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 14))
        let actionsLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        let overviewLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    overviewLayout {
                        Text(session.title).font(.subheadline.weight(.semibold))
                        if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 12) }
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(workoutTimeText(context.date.timeIntervalSince(session.startedAt)))
                                .font(.subheadline.monospacedDigit()).foregroundStyle(Color.gymMuted)
                                .accessibilityLabel("Время тренировки")
                        }
                    }
                    if let context = session.context {
                        if !context.summary.isEmpty {
                            Text(context.summary).font(.caption).foregroundStyle(Color.gymLime)
                        }
                        if let cycle = context.cycle {
                            Text("Цикл · неделя \(cycle.weekNumber)").font(.caption).foregroundStyle(Color.gymMuted)
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        overviewLayout {
                            Text("Записано \(session.completedSets) из \(session.totalSets) подходов")
                            if !dynamicTypeSize.isAccessibilitySize { Spacer() }
                            if session.skippedSets > 0 { Text("Пропущено: \(session.skippedSets)") }
                        }.font(.caption).foregroundStyle(Color.gymMuted)
                        SwiftUI.ProgressView(value: Double(session.completedSets + session.skippedSets), total: Double(max(1, session.totalSets)))
                            .tint(.gymLime).accessibilityLabel("Разобрано подходов")
                    }
                    exerciseOverview(session)
                    if let group = session.supersets?.first(where: { !$0.isClosed && $0.exerciseIDs.contains(exercise.id) }) {
                        let pending = Set(exercise.sets.filter { !$0.isCompleted }.map(\.id))
                        if let round = group.rounds.first(where: { !$0.setIDs.compactMap { $0 }.filter(pending.contains).isEmpty }) {
                            VStack(alignment: .leading, spacing: 5) {
                                Label("Суперсет · круг \(round.ordinal)", systemImage: "link").font(.subheadline.bold())
                                Text(group.exerciseIDs.compactMap { id in session.exercises.first { $0.id == id }?.exercise.name }.joined(separator: " → "))
                                    .font(.caption).foregroundStyle(Color.gymMuted)
                                Text("Отдых после круга: \(group.restSeconds) с").font(.caption)
                            }.foregroundStyle(Color.gymLime).padding(.vertical, 8)
                        }
                    }
                    exerciseHeaderLayout {
                        if !dynamicTypeSize.isAccessibilitySize {
                            ExerciseArt(kind: ExerciseCatalog.bundled.illustration(for: exercise.exercise))
                            .frame(width: 48, height: 48)
                            .background(Color.gymCard, in: RoundedRectangle(cornerRadius: 16))
                            .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text(exercise.exercise.name).font(.title2.bold())
                                .fixedSize(horizontal: false, vertical: true)
                            Text("\(exercise.exercise.muscle) · \(session.currentExercise + 1) из \(session.exercises.count)")
                                .font(.subheadline).foregroundStyle(Color.gymMuted)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        if !partners.isEmpty {
                            Menu {
                                Section("Добавить в суперсет") {
                                    ForEach(partners) { partner in
                                        Button(partner.exercise.name) {
                                            inputFocused = false
                                            store.createActiveSuperset(sessionID: session.id, expectedExercises: [exercise, partner],
                                                restSeconds: exercise.restSeconds)
                                        }
                                    }
                                }
                            } label: {
                                Text("Суперсет").fixedSize(horizontal: true, vertical: false).frame(minHeight: 44)
                            }.font(.subheadline.weight(.semibold)).buttonStyle(.bordered).controlSize(.small)
                                .accessibilityIdentifier("workout.superset.quick")
                        }
                    }
                    actionsLayout {
                        Button {
                            inputFocused = false
                            detailExercise = exercise.exercise
                        } label: {
                            Label("Техника", systemImage: "play.rectangle")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        Button {
                            inputFocused = false
                            historyExercise = exercise.exercise
                        } label: {
                            Label("История", systemImage: "clock.arrow.circlepath")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        if !exercise.isResolved {
                            Button {
                                inputFocused = false
                                replacementSession = session
                            } label: {
                                Label("Замена", systemImage: "arrow.triangle.2.circlepath")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }.disabled(session.exercises.count >= 50)
                                .accessibilityLabel("Заменить оставшуюся часть упражнения")
                        }
                    }.font(.subheadline.weight(.semibold)).buttonStyle(.bordered).controlSize(.small)
                        .labelStyle(.titleOnly).tint(.gymLime)
                    previousPerformance(exercise, sessionID: session.id)
                    if exercise.isSkipped {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Упражнение пропущено", systemImage: "forward.end").font(.headline)
                            Text("Подходы и введённые значения сохранены.")
                                .font(.subheadline).foregroundStyle(Color.gymMuted)
                            Button("Вернуть упражнение") {
                                store.setExerciseSkipped(sessionID: session.id, exerciseID: exercise.id, isSkipped: false)
                            }.frame(minHeight: 44)
                        }.frame(maxWidth: .infinity, alignment: .leading).modifier(GymCard())
                    }
                    VStack(spacing: 8) {
                        SectionLabel(title: "Подходы", detail: "Цель: \(exercise.targetReps)")
                        if !dynamicTypeSize.isAccessibilitySize {
                            HStack(spacing: 8) {
                            Text("№").frame(width: 44)
                            Text("Вес, кг").frame(maxWidth: .infinity)
                            Text("Повторы").frame(maxWidth: .infinity)
                            Text("Запас").frame(width: 44)
                            Image(systemName: "checkmark").frame(width: 44)
                            }.font(.caption).foregroundStyle(Color.gymMuted).padding(.horizontal, 10)
                            .accessibilityHidden(true)
                        }
                        ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { index, set in
                            setRow(set, index: index, exercise: exercise, sessionID: session.id)
                        }
                        Button {
                            inputFocused = false
                            store.addActiveSet(sessionID: session.id, exerciseID: exercise.id)
                        } label: {
                            Label("Добавить подход", systemImage: "plus.circle")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.bordered).tint(.gymLime)
                            .disabled(exercise.isSkipped || exercise.sets.count >= 12)
                            .accessibilityHint("Изменяет только текущую тренировку. Максимум 12 подходов.")
                    }
                    if !exercise.exercise.cue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        DisclosureGroup("Подсказка к упражнению") {
                            Text(exercise.exercise.cue).font(.subheadline).foregroundStyle(Color.gymMuted)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                        }.font(.subheadline)
                    }
                    DisclosureGroup("Как записывать подходы") {
                        Text("Для собственного веса укажи 0 кг. Галочка сохраняет выполненный подход. Запас — сколько повторов ещё получилось бы с той же техникой: 0 — в отказ, 5+ — пять или больше. Оценку можно менять до завершения тренировки.")
                            .font(.subheadline).foregroundStyle(Color.gymMuted).padding(.top, 8)
                    }.font(.subheadline)
                    Button {
                        inputFocused = false
                        settingsSession = session
                    } label: {
                        Label("Отдых: \(exercise.restSeconds) с / \(exercise.restAfterExerciseSeconds) с", systemImage: "slider.horizontal.3")
                            .font(.subheadline).frame(minHeight: 44)
                    }.buttonStyle(.plain).foregroundStyle(Color.gymLime)
                    Text("Все записи сохранены. Тренировку можно свернуть.")
                        .font(.caption).foregroundStyle(Color.gymMuted)
                    if dynamicTypeSize.isAccessibilitySize, !inputFocused {
                        WorkoutRestBar(store: store)
                        workoutNavigation(session)
                    }
                }.padding(.horizontal, 20).padding(.vertical, 16).id("exercise-top")
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: session.currentExercise) { _, _ in
                if reduceMotion { proxy.scrollTo("exercise-top", anchor: .top) }
                else { withAnimation { proxy.scrollTo("exercise-top", anchor: .top) } }
            }
        }
    }

    private func exerciseOverview(_ session: WorkoutSession) -> some View {
        DisclosureGroup(isExpanded: $showExerciseList) {
            VStack(spacing: 0) {
                ForEach(Array(session.exercises.enumerated()), id: \.element.id) { index, item in
                    Button {
                        inputFocused = false
                        showExerciseList = false
                        store.selectExercise(index)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.isCompleted ? "checkmark.circle.fill" : item.isSkipped ? "forward.end.circle" : "circle")
                                .foregroundStyle(item.isCompleted || index == session.currentExercise ? Color.gymLime : .gymMuted)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.exercise.name).font(.subheadline.weight(.semibold))
                                Text("\(item.sets.filter(\.isCompleted).count) из \(item.sets.count) подходов\(item.isSkipped ? " · пропущено" : "")")
                                    .font(.caption).foregroundStyle(Color.gymMuted)
                            }
                            Spacer(minLength: 4)
                            if index == session.currentExercise {
                                Image(systemName: "location.fill").font(.caption).foregroundStyle(Color.gymLime)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 10)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(.primary)
                        .accessibilityLabel("\(index + 1). \(item.exercise.name)")
                        .accessibilityValue(item.isCompleted ? "Выполнено" : item.isSkipped ? "Пропущено" : "Выполнено подходов: \(item.sets.filter(\.isCompleted).count) из \(item.sets.count)")
                }
            }.padding(.top, 8)
        } label: {
            HStack {
                Label(dynamicTypeSize.isAccessibilitySize ? "План" : "План тренировки", systemImage: "list.bullet")
                Spacer()
                Text("\(session.exercises.filter(\.isResolved).count) / \(session.exercises.count)")
                    .foregroundStyle(Color.gymMuted)
            }.font(.subheadline.weight(.semibold)).frame(minHeight: 44).accessibilityLabel("План тренировки")
        }
    }

    private func workoutNavigation(_ session: WorkoutSession) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Button {
                inputFocused = false
                store.selectExercise(session.currentExercise - 1)
            } label: {
                if dynamicTypeSize.isAccessibilitySize {
                    Label("Назад", systemImage: "chevron.left").font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                } else {
                    Image(systemName: "chevron.left").font(.headline).frame(width: 44, height: 48)
                }
            }.buttonStyle(.bordered).disabled(session.currentExercise == 0)
                .accessibilityLabel("Предыдущее упражнение")
            if session.isResolved {
                if session.completedSets > 0 {
                    Button { finish(partial: false) } label: {
                        Label("Завершить", systemImage: "checkmark").frame(maxWidth: .infinity)
                    }.buttonStyle(PrimaryButton())
                } else {
                    Button("Закрыть без записи") {
                        stoppingSession = session
                        showDiscard = true
                    }.buttonStyle(PrimaryButton())
                }
            } else if let next = session.exercises.indices.dropFirst(session.currentExercise + 1).first(where: { !session.exercises[$0].isResolved })
                ?? session.exercises.indices.prefix(session.currentExercise).first(where: { !session.exercises[$0].isResolved }) {
                Button {
                    inputFocused = false
                    store.selectExercise(next)
                } label: {
                    Label(dynamicTypeSize.isAccessibilitySize ? "Следующее" : "Следующее упражнение", systemImage: "arrow.right")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(PrimaryButton()).accessibilityLabel("Следующее упражнение")
            } else {
                Button("Завершить тренировку") {
                    stoppingSession = session
                    showFinish = true
                }.buttonStyle(PrimaryButton()).disabled(session.completedSets == 0)
            }
        }
    }

    @ViewBuilder
    private func previousPerformance(_ exercise: SessionExercise, sessionID: UUID) -> some View {
        let sets = store.previousSets(for: exercise.exercise)
        if let maximum = sets.compactMap(\.weightValue).max() {
            DisclosureGroup {
                ForEach(Array(sets.enumerated()), id: \.element.id) { index, set in
                    let layout = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                    layout {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(index + 1).  \(set.weight) кг × \(set.reps)")
                                .font(.subheadline.monospacedDigit())
                            Text((set.repsInReserve ?? .notRecorded).summary)
                                .font(.caption).foregroundStyle(Color.gymMuted)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        if !exercise.isSkipped, exercise.sets.indices.contains(index) {
                            let target = exercise.sets[index]
                            if !target.isCompleted && (target.weight.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                target.reps.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                                Button("Подставить") {
                                    inputFocused = false
                                    store.reusePreviousSet(sessionID: sessionID, exerciseID: exercise.id, setID: target.id)
                                }.font(.subheadline).frame(minHeight: 44)
                                    .accessibilityLabel("Подставить прошлый результат в пустые поля подхода \(index + 1)")
                            }
                        }
                    }.padding(.vertical, 4)
                }
            } label: {
                Text("В прошлый раз · макс. \(weightText(maximum)) кг")
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }.id(exercise.id)
        }
    }

    private func setRow(_ set: LoggedSet, index: Int, exercise: SessionExercise, sessionID: UUID) -> some View {
        let isLocked = set.isCompleted || exercise.isSkipped
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 6) {
            layout {
                Menu {
                    Button("Удалить незавершённый подход", systemImage: "trash", role: .destructive) {
                        inputFocused = false
                        setToRemove = set.id
                    }.disabled(isLocked || exercise.sets.count <= 1)
                } label: {
                    VStack(spacing: 2) {
                        Text(dynamicTypeSize.isAccessibilitySize ? "Подход \(index + 1)" : "\(index + 1)")
                            .font(.headline.monospacedDigit())
                        Image(systemName: "ellipsis").font(.caption)
                    }.frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : 44, minHeight: 48)
                }.buttonStyle(.plain).menuIndicator(.hidden)
                    .foregroundStyle(set.isCompleted ? Color.gymLime : .gymMuted)
                    .accessibilityLabel("Действия с подходом \(index + 1)")
                VStack(alignment: .leading, spacing: 6) {
                    if dynamicTypeSize.isAccessibilitySize { Text("Вес, кг").font(.subheadline) }
                    TextField("0", text: Binding(get: { set.weight }, set: { store.updateSet(exerciseID: exercise.id, setID: set.id, weight: $0) }))
                        .multilineTextAlignment(.center).textFieldStyle(.plain)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                        .focused($inputFocused).disabled(isLocked)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityLabel("Вес в килограммах, подход \(index + 1)")
                }
                VStack(alignment: .leading, spacing: 6) {
                    if dynamicTypeSize.isAccessibilitySize { Text("Повторы").font(.subheadline) }
                    TextField("—", text: Binding(get: { set.reps }, set: { store.updateSet(exerciseID: exercise.id, setID: set.id, reps: $0) }))
                        .multilineTextAlignment(.center).textFieldStyle(.plain)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                        .focused($inputFocused).disabled(isLocked)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityLabel("Повторы, подход \(index + 1)")
                }
                Menu {
                    Picker("Запас повторений", selection: Binding(
                        get: { set.repsInReserve ?? .notRecorded },
                        set: { store.setRepetitionsInReserve(exerciseID: exercise.id, setID: set.id, reserve: $0) }
                    )) {
                        ForEach(RepetitionsInReserve.allCases) { reserve in Text(reserve.title).tag(reserve) }
                    }
                } label: {
                    Text(dynamicTypeSize.isAccessibilitySize
                         ? "Запас: \((set.repsInReserve ?? .notRecorded).title)"
                         : (set.repsInReserve ?? .notRecorded).compactTitle)
                        .font(.body.monospacedDigit())
                        .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : 44, minHeight: 48)
                        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain).menuIndicator(.hidden)
                    .foregroundStyle(set.repsInReserve == nil || set.repsInReserve == .notRecorded ? Color.gymMuted : .gymLime)
                    .disabled(exercise.isSkipped)
                    .accessibilityLabel("Запас повторений, подход \(index + 1)")
                    .accessibilityValue((set.repsInReserve ?? .notRecorded).title)
                Button {
                    inputFocused = false
                    store.toggleSet(exerciseID: exercise.id, setID: set.id)
                } label: {
                    let symbol = set.isCompleted ? "checkmark.circle.fill" : exercise.isSkipped ? "forward.end.circle" : "circle"
                    if dynamicTypeSize.isAccessibilitySize {
                        Label(set.isCompleted ? "Изменить подход" : "Записать подход", systemImage: symbol)
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                            .contentShape(Rectangle())
                    } else {
                        Image(systemName: symbol)
                        .font(.title2).foregroundStyle(set.isCompleted ? Color.gymLime : .gymMuted)
                        .frame(width: 44, height: 48).contentShape(Rectangle())
                    }
                }.buttonStyle(.plain).disabled(exercise.isSkipped)
                    .accessibilityLabel(set.isCompleted ? "Изменить подход \(index + 1)" : exercise.isSkipped ? "Подход \(index + 1) пропущен" : "Записать подход \(index + 1)")
            }
            if !isLocked && exercise.sets.count > 1 {
                Button(role: .destructive) {
                    inputFocused = false
                    setToRemove = set.id
                } label: {
                    Label("Удалить подход \(index + 1)", systemImage: "minus.circle")
                        .font(.caption).frame(minHeight: 44)
                }.buttonStyle(.plain).accessibilityIdentifier("workout.set.remove.\(index + 1)")
            }
        }.padding(10).background(set.isCompleted ? Color.gymLime.opacity(0.055) : .gymCard, in: RoundedRectangle(cornerRadius: 16))
            .confirmationDialog("Удалить незавершённый подход?", isPresented: Binding(
                get: { setToRemove == set.id }, set: { if !$0 { setToRemove = nil } }
            ), titleVisibility: .visible) {
                Button("Удалить подход \(index + 1)", role: .destructive) {
                    store.removeActiveSet(sessionID: sessionID, exerciseID: exercise.id, setID: set.id)
                    setToRemove = nil
                }
                Button("Оставить", role: .cancel) { setToRemove = nil }
            } message: {
                Text("Введённые значения этого подхода будут удалены из текущей тренировки. Программа и история сохранятся.")
            }
    }

    private func finish(partial: Bool) {
        guard let sessionID = store.archive.active?.id else { return }
        if store.finish(allowPartial: partial) {
            summary = store.archive.history.first { $0.id == sessionID }
        }
    }

    private func completion(_ session: WorkoutSession) -> some View {
        let previous = store.archive.previousWorkout(for: session)
        let priorExercises = Dictionary(uniqueKeysWithValues: (previous?.exerciseSummaries ?? []).map { ($0.id, $0) })
        let comparableTime = session.hasCompleteTiming && previous?.hasCompleteTiming == true
        return ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 52)).foregroundStyle(Color.gymLime).padding(.top, 12)
                Text("Хорошая работа.").font(.title.bold())
                Text("\(session.title)\nТренировка сохранена в истории.")
                    .multilineTextAlignment(.center).foregroundStyle(Color.gymMuted).lineSpacing(6)
                VStack(alignment: .leading, spacing: 12) {
                    if let variant = session.context?.variant, !variant.isEmpty {
                        Text("Вариант \(variant)").font(.headline)
                    }
                    if let previous {
                        Text("\(store.trainingCalendar.historyDayLabel(for: previous.startedAt)) → сейчас")
                            .font(.subheadline.bold()).foregroundStyle(Color.gymLime)
                    } else {
                        Text(session.location == .home
                             ? "Пока нет домашней тренировки с тем же названием и набором упражнений для сравнения."
                             : "Нет предыдущей тренировки этого дня программы для сравнения.")
                            .font(.caption).foregroundStyle(Color.gymMuted)
                    }
                    WorkoutMetricRow(title: "Выполнено подходов", value: "\(session.completedSets) / \(session.totalSets)",
                                     previous: previous.map { "\($0.completedSets) / \($0.totalSets)" })
                    if session.skippedSets > 0 || (previous?.skippedSets ?? 0) > 0 {
                        WorkoutMetricRow(title: "Пропущено подходов", value: "\(session.skippedSets)",
                                         previous: previous.map { "\($0.skippedSets)" })
                    }
                    WorkoutMetricRow(title: "Объём", value: "\(weightText(session.volume)) кг",
                                     previous: previous.map { "\(weightText($0.volume)) кг" })
                    Divider()
                    WorkoutTimingSummary(session: session, previous: previous)
                }.modifier(GymCard())
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "По упражнениям")
                    ForEach(session.exerciseSummaries) { exercise in
                        let prior = priorExercises[exercise.id]
                        Divider()
                        VStack(alignment: .leading, spacing: 5) {
                            Text(exercise.name).font(.subheadline.weight(.semibold))
                            if let weight = exercise.maximumWeight {
                                WorkoutMetricRow(title: "Макс. вес", value: "\(weightText(weight)) кг",
                                                 previous: prior?.maximumWeight.map { "\(weightText($0)) кг" })
                            }
                            WorkoutMetricRow(title: "Подходы", value: "\(exercise.completedSets)",
                                             previous: prior.map { "\($0.completedSets)" })
                            if let time = exercise.time {
                                let oldTime = comparableTime ? prior?.time : nil
                                WorkoutMetricRow(title: "На упражнении", value: workoutTimeText(time.exerciseSeconds),
                                                 previous: oldTime.map { workoutTimeText($0.exerciseSeconds) })
                                WorkoutMetricRow(title: "Отдых", value: workoutTimeText(time.restSeconds),
                                                 previous: oldTime.map { workoutTimeText($0.restSeconds) })
                            }
                        }.font(.subheadline)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).modifier(GymCard())
                Button("Готово") { dismiss() }.buttonStyle(PrimaryButton())
            }.padding(24)
        }
    }
}

private struct WorkoutRestBar: View {
    var store: WorkoutStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if let session = store.archive.active, let deadline = store.archive.restUntil {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(0, Int(ceil(deadline.timeIntervalSince(context.date))))
                let headerLayout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
                VStack(spacing: 8) {
                    headerLayout {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(remaining > 0 ? "Отдых" : "Можно продолжать").font(.subheadline.weight(.semibold))
                            Text(store.archive.restKind == .betweenExercises ? "Перед следующим упражнением" : "Между подходами")
                                .font(.caption).foregroundStyle(Color.gymMuted)
                        }
                        if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
                        Text(workoutTimeText(Double(remaining)))
                            .font(.title2.bold().monospacedDigit()).foregroundStyle(Color.gymLime)
                            .fixedSize(horizontal: true, vertical: false)
                            .accessibilityLabel("Осталось отдыха")
                            .accessibilityValue("\(remaining) секунд")
                    }
                    let subtract = Button("−30 с") {
                            store.adjustRest(sessionID: session.id, expectedDeadline: deadline, seconds: -30)
                        }.disabled(remaining == 0).accessibilityLabel("Уменьшить отдых на 30 секунд")
                    let add = Button("+30 с") {
                            store.adjustRest(sessionID: session.id, expectedDeadline: deadline, seconds: 30)
                        }.disabled(remaining > 570).accessibilityLabel("Добавить 30 секунд отдыха")
                    let adjustments = HStack(spacing: 10) { subtract; add }
                    let finish = Button(remaining > 0 ? "Закончить" : "Готово") {
                        store.stopRest(sessionID: session.id, expectedDeadline: deadline)
                    }
                        .accessibilityLabel("Закончить отдых")
                    Group {
                        if dynamicTypeSize.isAccessibilitySize {
                            VStack(alignment: .leading, spacing: 8) { subtract; add; finish }
                        } else {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 10) { adjustments; Spacer(minLength: 0); finish }
                                VStack(alignment: .leading, spacing: 8) { adjustments; finish }
                            }
                        }
                    }.font(.subheadline.weight(.semibold)).buttonStyle(.bordered).controlSize(.large)
                }
            }
        }
    }
}

private struct WorkoutRestSettings: View {
    var store: WorkoutStore
    var restPresentation: WorkoutRestPresentation
    let sessionID: UUID
    let exercise: SessionExercise
    @Environment(\.dismiss) private var dismiss
    @State private var betweenSets: Int
    @State private var afterExercise: Int
    @State private var errorMessage: String?

    init(store: WorkoutStore, sessionID: UUID, exercise: SessionExercise, restPresentation: WorkoutRestPresentation) {
        self.store = store
        self.restPresentation = restPresentation
        self.sessionID = sessionID
        self.exercise = exercise
        _betweenSets = State(initialValue: exercise.restSeconds)
        _afterExercise = State(initialValue: exercise.restAfterExerciseSeconds)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(exercise.exercise.name).font(.headline)
                    Stepper("Между подходами: \(betweenSets) с", value: $betweenSets, in: 0...600, step: 15)
                    Stepper("После упражнения: \(afterExercise) с", value: $afterExercise, in: 0...600, step: 15)
                } footer: {
                    Text("0 — без таймера. Настройки применятся после следующих подходов этой тренировки. Текущий отдых меняется кнопками −30/+30 на рабочем экране.")
                }
                Section {
                    Toggle("Live Activity", isOn: Binding(get: { restPresentation.liveEnabled }, set: { restPresentation.setLiveEnabled($0) }))
                        .accessibilityIdentifier("rest.live.enabled")
                    Text(restPresentation.liveStatus).font(.caption).foregroundStyle(Color.gymMuted)
                    if restPresentation.notificationsEnabled {
                        Button("Выключить уведомление отдыха") { restPresentation.disableNotifications() }
                    } else {
                        Button("Уведомить в конце отдыха") { Task { await restPresentation.enableNotifications() } }
                            .disabled(restPresentation.isRequestingPermission).accessibilityIdentifier("rest.notification.enable")
                    }
                    Text(restPresentation.notificationStatus).font(.caption).foregroundStyle(Color.gymMuted)
                } header: { Text("Уведомления и Live Activity") }
                footer: { Text("На экране блокировки показывается только таймер. Действия Live Activity открывают «Подход». Эти настройки сохраняются сразу.") }
            }
            .navigationTitle("Отдых")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        if store.updateActiveRest(sessionID: sessionID, exerciseID: exercise.id,
                            restSeconds: betweenSets, restAfterExerciseSeconds: afterExercise) {
                            dismiss()
                        } else {
                            errorMessage = store.errorMessage ?? "Тренировка или упражнение уже изменились. Закрой настройки и открой их заново."
                        }
                    }
                }
            }
            .alert("Не удалось сохранить", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("Понятно") { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
        }.tint(.gymLime).preferredColorScheme(.dark)
        #if os(macOS)
        .frame(minWidth: 430, minHeight: 400)
        #endif
    }
}

private struct WorkoutMetricRow: View {
    let title: String
    let value: String
    let previous: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        layout {
            Text(title)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
            HStack(spacing: 5) {
                if let previous {
                    Text("\(previous) →").foregroundStyle(Color.gymMuted)
                }
                Text(value).bold()
            }.monospacedDigit().layoutPriority(1)
        }
    }
}

struct WorkoutTimingSummary: View {
    var session: WorkoutSession
    var previous: WorkoutSession? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WorkoutMetricRow(title: "Всего", value: workoutTimeText(session.duration),
                             previous: previous.map { workoutTimeText($0.duration) })
            if let totals = session.timingTotals() {
                let prior = session.hasCompleteTiming && previous?.hasCompleteTiming == true ? previous?.timingTotals() : nil
                WorkoutMetricRow(title: "На упражнениях", value: workoutTimeText(totals.exerciseSeconds),
                                 previous: prior.map { workoutTimeText($0.exerciseSeconds) })
                WorkoutMetricRow(title: "Отдых", value: workoutTimeText(totals.restSeconds),
                                 previous: prior.map { workoutTimeText($0.restSeconds) })
                WorkoutMetricRow(title: "Переходы и прочее", value: workoutTimeText(totals.otherSeconds),
                                 previous: prior.map { workoutTimeText($0.otherSeconds) })
                if previous != nil && prior == nil {
                    Text("Время по частям не сравнивается из-за неполных замеров.")
                        .font(.caption).foregroundStyle(Color.gymMuted)
                }
                if totals.untrackedSeconds > 0.001 {
                    LabeledContent("Не измерялось", value: workoutTimeText(totals.untrackedSeconds))
                    Text("Часть времени до начала учёта или восстановления не распределена по упражнениям.")
                        .font(.caption).foregroundStyle(Color.gymMuted)
                }
                Text("Автоматический учёт: время на упражнении включает подготовку, а не только выполнение повторений.")
                    .font(.caption).foregroundStyle(Color.gymMuted).lineSpacing(3)
            } else {
                Text("Разбиение времени не измерялось в этой тренировке.")
                    .font(.caption).foregroundStyle(Color.gymMuted)
            }
        }
    }
}
