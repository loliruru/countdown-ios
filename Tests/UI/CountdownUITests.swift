import XCTest

final class CountdownUITests: XCTestCase {
    @MainActor
    func testCountdownCreateEditOpenDialRelaunchAndDelete() {
        let app = launch()
        let home = app.tabBars.buttons["倒计时"]
        XCTAssertTrue(home.waitForExistence(timeout: 10))
        home.tap()
        createEvent("Trip Countdown", kind: "倒计时", in: app)
        openEvent("Trip Countdown", in: app)
        XCTAssertTrue(app.buttons["edit-event"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["countdown-dial"].firstMatch.exists
                      || app.descendants(matching: .any)["timer-numbers"].firstMatch.exists)
        app.buttons["edit-event"].tap()
        let input = app.textFields["event-name"]
        XCTAssertTrue(input.waitForExistence(timeout: 4))
        input.tap()
        let oldName = input.value as? String ?? ""
        input.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: oldName.count))
        input.typeText("Flight Countdown")
        app.buttons["save-event"].tap()
        XCTAssertTrue(app.navigationBars["Flight Countdown"].waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["倒计时"].waitForExistence(timeout: 10))
        if !app.buttons["edit-event"].exists {
            app.tabBars.buttons["倒计时"].tap()
            openEvent("Flight Countdown", in: app)
        }
        XCTAssertTrue(app.navigationBars["Flight Countdown"].waitForExistence(timeout: 5))
        app.buttons["event-detail-menu"].tap()
        let menuItem = app.buttons["delete-event"].firstMatch
        (menuItem.exists ? menuItem : app.buttons["删除"].firstMatch).tap()
        let destructive = app.buttons["confirm-event-delete"].firstMatch
        if destructive.waitForExistence(timeout: 3) {
            destructive.tap()
        } else {
            app.buttons["删除"].firstMatch.tap()
        }
        XCTAssertTrue(app.buttons["新增倒计时"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testFourTabsCreateCountUpAndLensAndChangeCalculatorMode() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["正数时"].waitForExistence(timeout: 10))
        app.tabBars.buttons["正数时"].tap()
        createEvent("Reading Since", kind: "正数时", in: app)
        XCTAssertTrue(app.staticTexts["Reading Since"].firstMatch.waitForExistence(timeout: 4))
        let addAnother = app.buttons["add-event"]
        if !addAnother.isHittable { app.swipeUp() }
        XCTAssertTrue(addAnother.waitForExistence(timeout: 5))
        addAnother.tap()
        XCTAssertTrue(app.textFields["event-name"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["取消"].firstMatch.tap()
        app.tabBars.buttons["时间透镜"].tap()
        let add = app.buttons["add-lens"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        let name = app.textFields["lens-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), app.debugDescription)
        name.tap()
        name.typeText("Project Window")
        XCTAssertFalse(app.staticTexts["类型"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["lens-calculation-basis"].firstMatch.exists)
        app.buttons["save-lens"].tap()
        XCTAssertTrue(app.staticTexts["Project Window"].firstMatch.waitForExistence(timeout: 5))

        app.tabBars.buttons["时间计算器"].tap()
        let future = app.buttons["未来推算"].firstMatch
        XCTAssertTrue(future.waitForExistence(timeout: 5))
        future.tap()
        XCTAssertTrue(app.staticTexts["推算后的未来时间"].waitForExistence(timeout: 4))
        let days = app.textFields["calculator-days"]
        if !days.isHittable { app.swipeUp() }
        XCTAssertTrue(days.waitForExistence(timeout: 4))
        days.tap()
        days.typeText("10")
        XCTAssertTrue(app.staticTexts["调整幅度"].exists)
    }

    @MainActor
    func testAppearanceControlsAndManagementEntryAreReachable() {
        let app = launch()
        let settings = app.buttons["open-settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let dark = app.buttons["appearance-dark"]
        XCTAssertTrue(dark.waitForExistence(timeout: 5))
        dark.tap()
        XCTAssertTrue(app.switches["appearance-auto-color"].exists)
        app.buttons["appearance-light"].tap()
        app.buttons["appearance-system"].tap()
        app.buttons["完成"].firstMatch.tap()
        app.tabBars.buttons["时间透镜"].tap()
        app.buttons["manage-lenses"].tap()
        XCTAssertTrue(app.navigationBars["管理透镜"].waitForExistence(timeout: 5), app.debugDescription)
        let day = app.switches["lens-visibility-day"]
        XCTAssertTrue(day.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(day.value as? String, "1")
        day.tap()
        let disabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "0"), object: day)
        _ = XCTWaiter.wait(for: [disabled], timeout: 5)
        XCTAssertEqual(day.value as? String, "0", app.debugDescription)
        XCTAssertTrue(app.switches["lens-visibility-week"].exists)
        app.buttons["close-lens-manager"].tap()
        XCTAssertTrue(app.staticTexts["本周"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["本日"].exists)
    }

    @MainActor
    func testLensManagerActionsAndEditorLabels() {
        let app = launch()
        let tab = app.tabBars.buttons["时间透镜"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        app.buttons["manage-lenses"].tap()
        XCTAssertTrue(app.navigationBars["管理透镜"].waitForExistence(timeout: 5))

        let monthActions = app.buttons["lens-actions-month"].firstMatch
        XCTAssertTrue(monthActions.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(monthActions.label, "本月的操作")
        attachScreenshot("Lens manager actions", in: app)

        let name = app.textFields["lens-name"].firstMatch
        let basis = app.descendants(matching: .any)["lens-calculation-basis"].firstMatch
        let workActions = app.buttons["lens-actions-work"].firstMatch
        XCTAssertTrue(workActions.waitForExistence(timeout: 5), app.debugDescription)
        if !workActions.isHittable { app.swipeUp() }
        workActions.tap()
        app.buttons["编辑"].firstMatch.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(name.value as? String, "今日工作")
        XCTAssertFalse(app.staticTexts["类型"].exists)
        XCTAssertFalse(basis.exists)
        XCTAssertTrue(app.staticTexts["工作班次在「设置 → 上下班倒计时」修改。"].exists)
        attachScreenshot("Default work lens editor", in: app)
        app.buttons["取消"].firstMatch.tap()

        if !monthActions.isHittable { app.swipeDown() }
        monthActions.tap()
        app.buttons["编辑"].firstMatch.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(name.value as? String, "本月")
        XCTAssertFalse(app.staticTexts["类型"].exists)
        XCTAssertFalse(basis.exists)
        attachScreenshot("Default month lens editor", in: app)

        name.tap()
        name.typeText(" Payroll")
        XCTAssertTrue(basis.waitForExistence(timeout: 5), app.debugDescription)
        let renamed = (name.value as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertTrue(renamed.contains("Payroll"))
        app.buttons["save-lens"].tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))

        let renamedActions = app.buttons["lens-actions-month"].firstMatch
        XCTAssertTrue(renamedActions.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(renamedActions.label, "\(renamed)的操作")
        renamedActions.tap()
        app.buttons["编辑"].firstMatch.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, renamed)
        XCTAssertTrue(basis.exists)
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "公历月")).firstMatch.exists)
        attachScreenshot("Renamed month lens editor", in: app)
    }

    @MainActor
    func testLensRefreshKeepsCardLayoutStable() {
        let app = launch(liveLens: true)
        let tab = app.tabBars.buttons["时间透镜"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()

        let card = app.descendants(matching: .any)["selected-lens"].firstMatch
        let percentage = app.descendants(matching: .any)["featured-lens-percentage"].firstMatch
        let row = app.buttons.matching(identifier: "lens-row").firstMatch
        XCTAssertTrue(percentage.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Live Lens"].firstMatch.exists)

        let cardFrame = card.frame
        let percentageFrame = percentage.frame
        let rowFrame = row.frame
        XCTAssertFalse(cardFrame.isEmpty)
        XCTAssertFalse(percentageFrame.isEmpty)
        XCTAssertFalse(rowFrame.isEmpty)
        XCTAssertTrue(percentage.label.range(of: #"^[0-9]{1,2}\.[0-9]{1,2}%$"#, options: .regularExpression) != nil,
                      percentage.label)
        let before = XCTAttachment(screenshot: app.screenshot())
        before.name = "Lens before sampled updates"
        before.lifetime = .keepAlways
        add(before)

        for _ in 0..<3 {
            let previous = percentage.label
            let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", previous),
                                                    object: percentage)
            XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed, previous)
        }

        assertStableFrame(card.frame, comparedWith: cardFrame)
        // Accessibility reports the visible text bounds inside the reserved percentage space.
        let updatedPercentageFrame = percentage.frame
        XCTAssertEqual(updatedPercentageFrame.minX, percentageFrame.minX, accuracy: 0.25)
        XCTAssertEqual(updatedPercentageFrame.minY, percentageFrame.minY, accuracy: 0.25)
        XCTAssertEqual(updatedPercentageFrame.height, percentageFrame.height, accuracy: 0.25)
        assertStableFrame(row.frame, comparedWith: rowFrame)

        let after = XCTAttachment(screenshot: app.screenshot())
        after.name = "Lens after sampled updates"
        after.lifetime = .keepAlways
        add(after)

        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(percentage.waitForExistence(timeout: 5))
        let resumedLabel = percentage.label
        let resumed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", resumedLabel),
                                               object: percentage)
        XCTAssertEqual(XCTWaiter.wait(for: [resumed], timeout: 5), .completed, resumedLabel)
    }

    @MainActor
    private func attachScreenshot(_ title: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = title
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func assertStableFrame(_ frame: CGRect, comparedWith previous: CGRect,
                                   file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(frame.minX, previous.minX, accuracy: 0.25, file: file, line: line)
        XCTAssertEqual(frame.minY, previous.minY, accuracy: 0.25, file: file, line: line)
        XCTAssertEqual(frame.width, previous.width, accuracy: 0.25, file: file, line: line)
        XCTAssertEqual(frame.height, previous.height, accuracy: 0.25, file: file, line: line)
    }

    @MainActor
    func testWorkCountdownSettingsPersistAcrossRelaunchWithoutSharedContainer() {
        let app = launch()
        openWorkSettings(in: app)
        let lunch = app.switches["work-deduct-lunch"]
        XCTAssertTrue(lunch.waitForExistence(timeout: 5))
        if !lunch.isHittable { app.swipeUp() }
        XCTAssertEqual(lunch.value as? String, "1")
        // SwiftUI Form exposes a row-wide switch element around the native switch control.
        let control = lunch.switches.firstMatch
        (control.exists ? control : lunch).tap()
        let off = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "0"), object: lunch)
        _ = XCTWaiter.wait(for: [off], timeout: 5)
        XCTAssertEqual(lunch.value as? String, "0", app.debugDescription)
        let save = app.buttons["save-work-countdown"]
        XCTAssertTrue(save.exists)
        save.tap()
        XCTAssertTrue(app.buttons["open-work-countdown"].waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        openWorkSettings(in: app)
        if !lunch.isHittable { app.swipeUp() }
        XCTAssertEqual(lunch.value as? String, "0")
    }

    @MainActor
    private func openWorkSettings(in app: XCUIApplication) {
        let entry = app.buttons["open-work-countdown"]
        if !entry.exists {
            let settings = app.buttons["open-settings"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 10))
            settings.tap()
        }
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        entry.tap()
        XCTAssertTrue(app.navigationBars["上下班倒计时"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func launch(liveLens: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["COUNTDOWN_UI_TEST_ID"] = UUID().uuidString
        if liveLens {
            app.launchEnvironment["COUNTDOWN_UI_TEST_LIVE_LENS"] = "1"
            app.launchArguments += ["-AppleLocale", "en_US"]
        }
        app.launch()
        return app
    }

    @MainActor
    private func createEvent(_ title: String, kind: String, in app: XCUIApplication) {
        let button = app.buttons["新增\(kind)"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 6))
        button.tap()
        let input = app.textFields["event-name"]
        XCTAssertTrue(input.waitForExistence(timeout: 4))
        input.tap()
        input.typeText(title)
        app.buttons["save-event"].tap()
        XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout: 5)
                      || app.buttons["selected-event"].firstMatch.waitForExistence(timeout: 4))
    }

    @MainActor
    private func openEvent(_ title: String, in app: XCUIApplication) {
        let focus = app.buttons["selected-event"].firstMatch
        if focus.waitForExistence(timeout: 4) {
            focus.tap()
        } else {
            app.staticTexts[title].firstMatch.tap()
        }
    }
}
