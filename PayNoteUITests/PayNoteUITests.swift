import XCTest

final class PayNoteUITests: XCTestCase {
  private func launch(
    demo: Bool = false, dark: Bool = false, large: Bool = false, url: String? = nil
  ) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-testing", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
    if demo { app.launchArguments.append("--seed-demo") }
    if dark { app.launchArguments.append("--test-dark") }
    if large {
      app.launchArguments += [
        "--large-text", "-UIPreferredContentSizeCategoryName",
        "UICTContentSizeCategoryAccessibilityXXXL",
      ]
    }
    if let url { app.launchArguments.append("--test-url=" + url) }
    app.launch()
    return app
  }
  private func capture(_ app: XCUIApplication, _ name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
    for _ in 0..<12 {
      if element.isHittable { return }
      app.swipeUp()
    }
    XCTAssertTrue(element.isHittable)
  }

  private func openManualEntry(in app: XCUIApplication, income: Bool = false) {
    let add = app.buttons["home.manualAdd"]
    XCTAssertTrue(add.waitForExistence(timeout: 5))
    XCTAssertTrue(add.isHittable)
    add.tap()
    XCTAssertTrue(app.navigationBars["快速记账"].waitForExistence(timeout: 5))
    if income { app.segmentedControls.buttons["收入"].tap() }
    XCTAssertTrue(app.navigationBars[income ? "记录收入" : "快速记账"].waitForExistence(timeout: 5))
  }

  func testLegacyHomeLayoutAndRoutes() {
    for dark in [false, true] {
      let app = launch(dark: dark)
      let add = app.buttons["home.manualAdd"]
      XCTAssertTrue(add.waitForExistence(timeout: 5))
      XCTAssertTrue(app.staticTexts["今日支出"].exists)
      XCTAssertTrue(app.staticTexts["今日收入"].exists)
      XCTAssertFalse(app.buttons["home.addExpense"].exists)
      XCTAssertFalse(app.buttons["home.addIncome"].exists)
      XCTAssertGreaterThanOrEqual(add.frame.height, 44)
      XCTAssertLessThanOrEqual(add.frame.maxY, app.tabBars.firstMatch.frame.minY)
      capture(app, dark ? "legacy-home-dark" : "legacy-home-light")
      openManualEntry(in: app)
      app.buttons["取消"].tap()
      openManualEntry(in: app, income: true)
      app.terminate()
    }
  }

  func testLegacyHomeAccessibilityLayout() {
    let app = launch(large: true)
    let add = app.buttons["home.manualAdd"]
    XCTAssertTrue(add.waitForExistence(timeout: 5))
    XCTAssertTrue(add.isHittable)
    XCTAssertLessThanOrEqual(add.frame.maxY, app.tabBars.firstMatch.frame.minY)
    capture(app, "legacy-home-accessibility")
    openManualEntry(in: app, income: true)
  }

  func testIncomeEntryAndExplicitSave() {
    let app = launch()
    openManualEntry(in: app, income: true)
    let amount = app.textFields["quickAdd.amount"]
    amount.tap()
    amount.typeText("100.50")
    app.buttons["quickAdd.save"].tap()
    XCTAssertTrue(app.navigationBars["PayNote"].waitForExistence(timeout: 5))
    capture(app, "income-saved")
    app.tabBars.buttons["账单"].tap()
    XCTAssertTrue(
      app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "100.50")).firstMatch
        .waitForExistence(timeout: 5))
  }

  func testDiscardConfirmationKeepsDraft() {
    let app = launch()
    openManualEntry(in: app)
    let amount = app.textFields["quickAdd.amount"]
    XCTAssertTrue(amount.waitForExistence(timeout: 5))
    amount.tap()
    amount.typeText("12.30")
    app.buttons["取消"].tap()
    XCTAssertTrue(app.buttons["继续编辑"].waitForExistence(timeout: 3))
    app.buttons["继续编辑"].tap()
    XCTAssertEqual(amount.value as? String, "12.30")
    app.buttons["取消"].tap()
    app.buttons["放弃"].tap()
    XCTAssertTrue(app.navigationBars["PayNote"].waitForExistence(timeout: 5))
  }

  func testAllPagesAndLongContentScreenshots() {
    let app = launch(demo: true)
    XCTAssertTrue(app.staticTexts["home.balance"].waitForExistence(timeout: 5))
    capture(app, "home")
    app.swipeUp()
    capture(app, "home-summary-and-recent")
    for title in ["账单", "统计", "设置"] {
      app.tabBars.buttons[title].tap()
      XCTAssertTrue(app.navigationBars[title == "账单" ? "所有账单" : title].waitForExistence(timeout: 5))
      capture(app, title)
      if title == "统计" {
        capture(app, "statistics-categories")
        let more = app.buttons["statistics.more"]
        reveal(more, in: app)
        more.tap()
        XCTAssertTrue(app.navigationBars["更多统计"].waitForExistence(timeout: 5))
        capture(app, "statistics-trend")
      }
    }
    reveal(app.buttons["数据管理"], in: app)
    app.buttons["数据管理"].tap()
    XCTAssertTrue(app.navigationBars["数据管理"].waitForExistence(timeout: 5))
    capture(app, "data-management")
  }

  func testBudgetAndSearch() {
    let app = launch(demo: true)
    app.tabBars.buttons["设置"].tap()
    reveal(app.buttons["月预算"], in: app)
    app.buttons["月预算"].tap()
    XCTAssertTrue(app.textFields["budget.amount"].waitForExistence(timeout: 5))
    XCTAssertTrue(
      app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "已用")).firstMatch.exists)
    capture(app, "budget-editor")
    app.buttons["取消"].tap()
    app.tabBars.buttons["账单"].tap()
    let search = app.searchFields.firstMatch
    if !search.exists { app.swipeDown() }
    XCTAssertTrue(search.waitForExistence(timeout: 5))
    search.tap()
    search.typeText("Apple")
    capture(app, "filtered-bills")
    XCTAssertTrue(
      app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Apple")).firstMatch
        .exists)
  }

  func testDarkPagesScreenshots() {
    let app = launch(demo: true, dark: true)
    XCTAssertTrue(app.staticTexts["home.balance"].waitForExistence(timeout: 5))
    capture(app, "home-dark")
    app.swipeUp()
    capture(app, "recent-dark")
    for title in ["账单", "统计", "设置"] {
      app.tabBars.buttons[title].tap()
      XCTAssertTrue(app.navigationBars[title == "账单" ? "所有账单" : title].waitForExistence(timeout: 5))
      capture(app, title + "-dark")
    }
  }

  func testLargeTextScreenshots() {
    let app = launch(demo: true, dark: true, large: true)
    XCTAssertTrue(app.staticTexts["home.balance"].waitForExistence(timeout: 5))
    capture(app, "home-large-dark")
    app.tabBars.buttons["账单"].tap()
    app.swipeUp()
    capture(app, "bills-large-dark")
    app.tabBars.buttons["统计"].tap()
    capture(app, "statistics-large-dark")
    app.tabBars.buttons["设置"].tap()
    capture(app, "settings-large-dark")
    reveal(app.buttons["月预算"], in: app)
    app.buttons["月预算"].tap()
    capture(app, "budget-large-dark")
    app.buttons["取消"].tap()
    app.tabBars.buttons["首页"].tap()
    openManualEntry(in: app, income: true)
    capture(app, "quick-add-large-dark")
    app.swipeUp()
    capture(app, "categories-large-dark")
  }

  func testPrefilledLinkRequiresExplicitSave() {
    let app = launch(url: "paynote://quick-add?type=income&amount=1234.56&category=bonus")
    XCTAssertTrue(app.navigationBars["记录收入"].waitForExistence(timeout: 5))
    XCTAssertEqual(app.textFields["quickAdd.amount"].value as? String, "1234.56")
    app.buttons["工资"].tap()
    XCTAssertTrue(app.navigationBars["记录收入"].exists)
    capture(app, "prefilled-income-awaiting-save")
    app.buttons["quickAdd.save"].tap()
    XCTAssertTrue(app.navigationBars["PayNote"].waitForExistence(timeout: 5))
  }
}
