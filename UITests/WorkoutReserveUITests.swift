import XCTest

@MainActor
final class WorkoutReserveUITests: XCTestCase {
    func testReserveTwoPersistsAndFailureZeroIsExplicit() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
        app.launch()
        defer { app.terminate() }
        app.buttons["Продолжить тренировку"].tap()
        let reserve = app.buttons["Запас повторений, подход 3"]
        for _ in 0..<5 where !reserve.isHittable { app.swipeUp() }
        XCTAssertTrue(reserve.exists)
        reserve.tap()
        XCTAssertTrue(app.buttons["5+ повторов"].exists)
        app.buttons["2"].tap()
        XCTAssertEqual(reserve.value as? String, "2")
        app.terminate()
        app.launch()
        app.buttons["Продолжить тренировку"].tap()
        for _ in 0..<5 where !reserve.isHittable { app.swipeUp() }
        XCTAssertEqual(reserve.value as? String, "2")
        reserve.tap()
        app.buttons["0 — в отказ"].tap()
        app.buttons["Записать подход 3"].tap()
        XCTAssertEqual(reserve.value as? String, "0 — в отказ")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "ios01-reserve-iphone15"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "ios01-reserve-iphone15-accessibility"
        tree.lifetime = .keepAlways
        add(tree)
    }
}

extension WorkoutReserveUITests {
    func testHomeWorkoutStartsAndSurvivesRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
        app.launch()
        defer { app.terminate() }
        let home = app.buttons["today.home"]
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        for _ in 0..<4 where !home.isHittable { app.swipeUp() }
        home.tap()
        let add = app.buttons["Добавить упражнение"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Начать"].isEnabled)
        add.tap()
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Добавить: '")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        app.buttons["Готово"].tap()
        app.buttons["Начать"].tap()
        let weight = app.textFields["Вес в килограммах, подход 1"]
        XCTAssertTrue(weight.waitForExistence(timeout: 5))
        for _ in 0..<3 where !weight.isHittable { app.swipeUp() }
        weight.tap()
        weight.typeText("9")
        app.terminate()
        app.launch()
        let resume = app.buttons["Продолжить тренировку"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        XCTAssertFalse(home.exists)
        resume.tap()
        XCTAssertTrue(weight.waitForExistence(timeout: 5))
        XCTAssertEqual(weight.value as? String, "9")
        let reps = app.textFields["Повторы, подход 1"]
        for _ in 0..<3 where !reps.isHittable { app.swipeUp() }
        reps.tap()
        reps.typeText("8")
        if app.buttons["Готово"].isHittable { app.buttons["Готово"].tap() }
        app.buttons["Записать подход 1"].tap()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = system.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["Разрешить", "Allow"])).firstMatch
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        app.navigationBars.buttons["Остановить"].tap()
        app.buttons["Сохранить выполненное и завершить"].tap()
        XCTAssertTrue(app.staticTexts["Хорошая работа."].waitForExistence(timeout: 5))
        app.navigationBars.buttons["Готово"].tap()
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        app.buttons["Прогресс"].tap()
        XCTAssertTrue(app.buttons["Дом"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Дом"].isSelected)
        let entry = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Домашняя тренировка'")).firstMatch
        for _ in 0..<10 where !entry.isHittable { app.swipeUp() }
        XCTAssertTrue(entry.isHittable)
        entry.tap()
        XCTAssertTrue(app.navigationBars["Домашняя тренировка"].waitForExistence(timeout: 5))
    }

    func testPreviousWeightDisclosureAndCompletionComparison() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
        app.launch()
        defer { app.terminate() }
        app.buttons["Продолжить тренировку"].tap()
        let disclosure = app.buttons["В прошлый раз · макс. 72,5 кг"]
        XCTAssertTrue(disclosure.waitForExistence(timeout: 5))
        let reuse = app.buttons["Подставить прошлый результат в пустые поля подхода 1"]
        XCTAssertFalse(reuse.exists)
        XCTAssertFalse(app.staticTexts["Запас не указан"].exists)
        XCTAssertFalse(app.staticTexts["В отказ · запас 0"].exists)
        XCTAssertTrue(app.buttons["Записать подход 1"].exists)
        disclosure.tap()
        XCTAssertTrue(app.staticTexts["Запас не указан"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["В отказ · запас 0"].exists)
        XCTAssertTrue(app.staticTexts["1.  60 кг × 10"].exists)
        XCTAssertTrue(app.staticTexts["2.  72,5 кг × 8"].exists)
        reuse.tap()
        disclosure.tap()
        XCTAssertFalse(reuse.exists)
        let record = app.buttons["Записать подход 1"]
        if !record.isHittable { app.swipeUp() }
        record.tap()
        app.buttons["Завершить"].tap()
        XCTAssertTrue(app.staticTexts["Хорошая работа."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["2 / 2 →"].exists)
        XCTAssertTrue(app.staticTexts["1 / 1"].exists)
        XCTAssertTrue(app.staticTexts["72,5 кг →"].exists)
        XCTAssertTrue(app.staticTexts["60 кг"].exists)
    }
}
