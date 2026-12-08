import SwiftData
import XCTest

@testable import PayNote

@MainActor
final class CoreTests: XCTestCase {
  private let schema = Schema([
    Bill.self, AccountBalanceSettings.self, BudgetRule.self, MonthlyBudget.self,
  ])

  private func container() throws -> ModelContainer {
    try ModelContainer(
      for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
  }
  private func context(_ container: ModelContainer) -> ModelContext {
    let context = ModelContext(container)
    context.autosaveEnabled = false
    return context
  }
  private func add(
    _ context: ModelContext, amount: Decimal = 20, type: TransactionType = .expense,
    date: Date = .now, category: BillCategory = .food, note: String? = nil
  ) throws -> Bill {
    try BillService(modelContext: context).createBill(
      amount: amount, category: category, transactionType: type, incomeCategory: .salary,
      merchant: "测试商家", note: note, createdAt: date, source: .manual)
  }
  private func balance(_ context: ModelContext) throws -> Decimal {
    try XCTUnwrap(BalanceService(modelContext: context).settings(createIfNeeded: false))
      .currentBalance
  }
  private func date(_ value: String, zone: String = "Asia/Shanghai") -> Date {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: zone)
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return formatter.date(from: value)!
  }
  private func calendar(_ zone: String = "Asia/Shanghai") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
  }
  private func backup(_ context: ModelContext) -> BackupService {
    BackupService(
      modelContext: context,
      defaults: UserDefaults(suiteName: "PayNoteTests-\(UUID().uuidString)")!,
      recoveryDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(
        UUID().uuidString))
  }

  func testStrictMoneyParsing() {
    for text in [
      "12abc", "1.2.3", "1e3", "12.345", "12,34", "1,234,56", ".", "", "NaN", " 1 2 ", "12\nx",
    ] {
      XCTAssertNil(MoneyParser.decimal(from: text), text)
    }
    XCTAssertEqual(MoneyParser.decimal(from: "1,234.56"), Decimal(string: "1234.56"))
    XCTAssertEqual(MoneyParser.decimal(from: " 0.01 "), Decimal(string: "0.01"))
    XCTAssertEqual(MoneyParser.decimal(from: "-10.25"), Decimal(string: "-10.25"))
    XCTAssertEqual(MoneyParser.exactDecimal(from: "12.345"), Decimal(string: "12.345"))
    XCTAssertNil(MoneyParser.decimal(from: String(repeating: "9", count: 39)))
  }

  func testIncomeExpenseUpdateDeleteAndOldRecords() throws {
    let store = try container()
    let context = context(store)
    let old = try add(context, amount: 80)
    XCTAssertFalse(old.affectsBalance)
    try BalanceService(modelContext: context).setCurrentBalanceWithAdjustmentRecord(1000)
    try BillService(modelContext: context).deleteBill(old)
    XCTAssertEqual(try balance(context), 1000)
    let bill = try add(context, amount: 100)
    XCTAssertEqual(try balance(context), 900)
    try BillService(modelContext: context).updateBill(
      bill, amount: 100, category: .other, transactionType: .income, incomeCategory: .salary,
      merchant: nil, note: nil, createdAt: bill.createdAt)
    XCTAssertEqual(try balance(context), 1100)
    try BillService(modelContext: context).updateBill(
      bill, amount: 30, category: .other, transactionType: .income, incomeCategory: .salary,
      merchant: nil, note: nil, createdAt: bill.createdAt)
    XCTAssertEqual(try balance(context), 1030)
    try BillService(modelContext: context).deleteBill(bill)
    XCTAssertEqual(try balance(context), 1000)
    let income = try add(context, amount: Decimal(string: "0.01")!, type: .income)
    XCTAssertEqual(try balance(context), Decimal(string: "1000.01"))
    try BillService(modelContext: context).deleteBill(income)
    XCTAssertEqual(try balance(context), 1000)
  }

  func testOldBillEditingAndDecimalPrecision() throws {
    let store = try container()
    let context = context(store)
    let old = Bill(amount: Decimal(string: "12.345")!, category: .food, source: .manual)
    context.insert(old)
    try context.save()
    try BalanceService(modelContext: context).setCurrentBalanceWithAdjustmentRecord(500)
    try BillService(modelContext: context).updateBill(
      old, amount: old.amount, category: .shopping, transactionType: .income,
      incomeCategory: .refund, merchant: nil, note: "修改", createdAt: old.createdAt)
    XCTAssertEqual(old.amount, Decimal(string: "12.345"))
    XCTAssertEqual(try balance(context), 500)
    XCTAssertFalse(old.affectsBalance)
  }

  func testCreateUpdateDeleteRollback() throws {
    let store = try container()
    let context = context(store)
    try BalanceService(modelContext: context).setCurrentBalanceWithAdjustmentRecord(1000)
    let bill = try add(context, amount: 100)
    let failing = BillService(
      modelContext: context,
      saveAction: { _ in throw NSError(domain: "InjectedSaveFailure", code: 1) })
    XCTAssertThrowsError(
      try failing.createBill(
        amount: 10, category: .food, merchant: nil, note: nil, createdAt: .now, source: .manual))
    XCTAssertEqual(try balance(context), 900)
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<Bill>()), 2)
    XCTAssertThrowsError(
      try failing.updateBill(
        bill, amount: 200, category: .other, transactionType: .income, incomeCategory: .salary,
        merchant: nil, note: nil, createdAt: bill.createdAt))
    XCTAssertEqual(bill.amount, 100)
    XCTAssertEqual(bill.transactionType, .expense)
    XCTAssertEqual(try balance(context), 900)
    XCTAssertThrowsError(try failing.deleteBill(bill))
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<Bill>()), 2)
    XCTAssertEqual(try balance(context), 900)
    XCTAssertFalse(context.hasChanges)
  }

  func testAdjustmentReadOnlyAndDoesNotAffectStatistics() throws {
    let store = try container()
    let context = context(store)
    let adjustment = try XCTUnwrap(
      BalanceService(modelContext: context).setCurrentBalanceWithAdjustmentRecord(100))
    try BalanceService(modelContext: context).setCurrentBalanceWithAdjustmentRecord(200, note: "核对")
    XCTAssertThrowsError(
      try BillService(modelContext: context).updateBill(
        adjustment, amount: 1, category: .food, transactionType: .expense, incomeCategory: .other,
        merchant: nil, note: nil, createdAt: .now))
    try BillService(modelContext: context).updateNote(adjustment, note: "  首次核对  ")
    XCTAssertEqual(adjustment.note, "首次核对")
    XCTAssertEqual(
      StatisticsCalculator.total(for: try context.fetch(FetchDescriptor<Bill>()), type: .income), 0)
    try BillService(modelContext: context).deleteBill(adjustment)
    XCTAssertEqual(try balance(context), 200)
  }

  func testDateBoundariesLeapYearAndDST() throws {
    let cal = calendar()
    let day = date("2024-02-29 12:00:00")
    let interval = try XCTUnwrap(
      StatisticsPeriod.interval(
        range: .custom, anchor: day, customStart: day, customEnd: day, calendar: cal))
    let start = Bill(amount: 1, category: .food, createdAt: interval.start, source: .manual)
    let late = Bill(
      amount: 2, category: .food, createdAt: date("2024-02-29 23:59:59"), source: .manual)
    let next = Bill(amount: 3, category: .food, createdAt: interval.end, source: .manual)
    XCTAssertEqual(
      StatisticsCalculator.filteredBills(
        [start, late, next], start: interval.start, endExclusive: interval.end
      ).count, 2)
    XCTAssertNil(
      StatisticsPeriod.interval(
        range: .custom, anchor: day, customStart: interval.end, customEnd: day, calendar: cal))
    let week = try XCTUnwrap(
      StatisticsPeriod.interval(
        range: .week, anchor: date("2025-01-01 10:00:00"), customStart: day, customEnd: day,
        calendar: cal))
    XCTAssertEqual(cal.component(.weekday, from: week.start), 2)
    XCTAssertEqual(StatisticsPeriod.dayCount(week, calendar: cal), 7)
    let la = calendar("America/Los_Angeles")
    let dstDay = date("2025-03-09 12:00:00", zone: "America/Los_Angeles")
    let dst = try XCTUnwrap(
      StatisticsPeriod.interval(
        range: .custom, anchor: dstDay, customStart: dstDay, customEnd: dstDay, calendar: la))
    XCTAssertEqual(dst.duration, 23 * 3600)
    XCTAssertEqual(StatisticsPeriod.dayCount(dst, calendar: la), 1)
    let previous = StatisticsPeriod.previous(dst, calendar: la)
    XCTAssertEqual(StatisticsPeriod.dayCount(previous, calendar: la), 1)
    let year = try XCTUnwrap(
      StatisticsPeriod.interval(
        range: .year, anchor: day, customStart: day, customEnd: day, calendar: cal))
    XCTAssertEqual(StatisticsPeriod.dayCount(year, calendar: cal), 366)
  }

  func testTrendCategoryAndNetAgreement() throws {
    let cal = calendar()
    let start = date("2026-01-01 00:00:00")
    let interval = DateInterval(start: start, end: date("2026-01-04 00:00:00"))
    let bills = [
      Bill(amount: 30, category: .food, createdAt: start, source: .manual),
      Bill(
        amount: 20, category: .shopping, createdAt: date("2026-01-03 12:00:00"), source: .manual),
      Bill(
        amount: 100, category: .other, transactionType: .income, createdAt: start, source: .manual),
      Bill(
        amount: 999, category: .other, transactionType: .balanceAdjustment, createdAt: start,
        source: .manual),
    ]
    let points = StatisticsCalculator.trend(
      for: bills, interval: interval, monthly: false, calendar: cal)
    XCTAssertEqual(points.count, 3)
    XCTAssertEqual(points[1].expense, 0)
    XCTAssertEqual(points.reduce(Decimal.zero) { $0 + $1.expense }, 50)
    XCTAssertEqual(points.reduce(Decimal.zero) { $0 + $1.income }, 100)
    XCTAssertEqual(
      StatisticsCalculator.categoryTotals(for: bills, mode: .expense).reduce(Decimal.zero) {
        $0 + $1.total
      }, 50)
    XCTAssertEqual(StatisticsCalculator.total(for: bills, mode: .overview), 50)
    XCTAssertEqual(
      StatisticsCalculator.averageExpense(for: bills, interval: interval, calendar: cal),
      Decimal(50) / 3)
  }

  func testSearchAndCombinedFilters() {
    let day = date("2026-06-01 12:00:00")
    let bill = Bill(
      amount: 20, category: .shopping, merchant: "Apple Store", note: "手机壳", createdAt: day,
      source: .manual)
    let interval = DateInterval(
      start: date("2026-06-01 00:00:00"), end: date("2026-06-02 00:00:00"))
    XCTAssertEqual(
      BillFilter(type: .expense, category: .expense(.shopping), interval: interval, keyword: "手机")
        .apply(to: [bill]).count, 1)
    XCTAssertEqual(BillFilter(keyword: "apple").apply(to: [bill]).count, 1)
    XCTAssertEqual(BillFilter(keyword: "购物").apply(to: [bill]).count, 1)
    XCTAssertTrue(BillFilter(type: .income, keyword: "手机").apply(to: [bill]).isEmpty)
  }

  func testBudgetHistoryOverridesAndDisabling() throws {
    let store = try container()
    let context = context(store)
    let service = BudgetService(modelContext: context)
    let june = date("2026-06-01 12:00:00")
    let july = date("2026-07-01 12:00:00")
    let august = date("2026-08-01 12:00:00")
    try service.setCommonAmount(1000, on: june)
    try service.setCommonAmount(2000, on: july)
    try service.setMonthAmount(500, for: august)
    func amount(_ day: Date) throws -> Decimal? {
      BudgetService.amount(
        for: day, rules: try context.fetch(FetchDescriptor<BudgetRule>()),
        overrides: try context.fetch(FetchDescriptor<MonthlyBudget>()))
    }
    XCTAssertEqual(try amount(june), 1000)
    XCTAssertEqual(try amount(july), 2000)
    XCTAssertEqual(try amount(august), 500)
    try service.setMonthAmount(nil, for: august)
    XCTAssertEqual(try amount(august), 2000)
    try service.setCommonAmount(nil, on: august)
    XCTAssertNil(try amount(august))
    XCTAssertEqual(try amount(july), 2000)
  }

  func testBackupRoundTripAndRepeatImport() throws {
    let original = try container()
    let source = context(original)
    try BalanceService(modelContext: source).setCurrentBalanceWithAdjustmentRecord(1000)
    let bill = try add(source, amount: 10, type: .income, note: "中文\n\"备注\",测试")
    try BudgetService(modelContext: source).setCommonAmount(3000)
    let service = backup(source)
    service.defaults.set(false, forKey: "saveImmediatelyAfterCategoryTap")
    let data = try service.exportJSON()
    let targetStore = try container()
    let target = context(targetStore)
    let targetService = backup(target)
    let preview = try targetService.preview(data)
    XCTAssertTrue(preview.restoring)
    try targetService.importBackup(preview)
    XCTAssertEqual(try balance(target), 1010)
    let restored = try XCTUnwrap(target.fetch(FetchDescriptor<Bill>()).first { $0.id == bill.id })
    XCTAssertTrue(restored.affectsBalance)
    XCTAssertEqual(restored.note, bill.note)
    XCTAssertFalse(targetService.defaults.bool(forKey: "saveImmediatelyAfterCategoryTap"))
    let repeated = try targetService.preview(data)
    XCTAssertFalse(repeated.restoring)
    XCTAssertEqual(repeated.added, 0)
    XCTAssertEqual(repeated.conflicts, 0)
    try targetService.importBackup(repeated)
    XCTAssertEqual(try balance(target), 1010)
  }

  func testMergePreservesBalanceAndLocalConflict() throws {
    let original = try container()
    let source = context(original)
    try BalanceService(modelContext: source).setCurrentBalanceWithAdjustmentRecord(100)
    let bill = try add(source, type: .income)
    let data = try backup(source).exportJSON()
    let targetStore = try container()
    let target = context(targetStore)
    try BalanceService(modelContext: target).setCurrentBalanceWithAdjustmentRecord(900)
    let service = backup(target)
    let preview = try service.preview(data)
    XCTAssertFalse(preview.restoring)
    try service.importBackup(preview)
    XCTAssertEqual(try balance(target), 900)
    let merged = try XCTUnwrap(target.fetch(FetchDescriptor<Bill>()).first { $0.id == bill.id })
    XCTAssertFalse(merged.affectsBalance)
    XCTAssertEqual(try service.preview(data).conflicts, 0)
    try BillService(modelContext: target).updateNote(merged, note: "本机版本")
    let conflict = try service.preview(data)
    XCTAssertEqual(conflict.conflicts, 1)
    try service.importBackup(conflict)
    XCTAssertEqual(merged.note, "本机版本")
    XCTAssertEqual(try balance(target), 900)
  }

  func testInvalidBackupAndImportRollback() throws {
    let store = try container()
    let source = context(store)
    _ = try add(source)
    let data = try backup(source).exportJSON()
    var envelope = try JSONDecoder().decode(BackupEnvelope.self, from: data)
    envelope.bills.append(envelope.bills[0])
    XCTAssertThrowsError(try BackupService.validatedEnvelope(JSONEncoder().encode(envelope)))
    envelope.bills.removeLast()
    envelope.version = 999
    XCTAssertThrowsError(try BackupService.validatedEnvelope(JSONEncoder().encode(envelope)))
    envelope.version = 1
    envelope.bills[0].amount = "-1"
    XCTAssertThrowsError(try BackupService.validatedEnvelope(JSONEncoder().encode(envelope)))
    XCTAssertThrowsError(try BackupService.validatedEnvelope(Data("bad json".utf8)))
    let targetStore = try container()
    let target = context(targetStore)
    var service = backup(target)
    service.saveAction = { _ in throw NSError(domain: "InjectedImportFailure", code: 1) }
    XCTAssertThrowsError(try service.importBackup(service.preview(data)))
    XCTAssertEqual(try target.fetchCount(FetchDescriptor<Bill>()), 0)
    XCTAssertFalse(target.hasChanges)
    XCTAssertEqual(
      try FileManager.default.contentsOfDirectory(
        at: service.recoveryDirectory!, includingPropertiesForKeys: nil
      ).count, 1)
  }

  func testCSVFormulaAndEscaping() {
    XCTAssertEqual(BackupService.csvField("中文,\"备注\"\n下一行"), "\"中文,\"\"备注\"\"\n下一行\"")
    XCTAssertEqual(BackupService.csvField(" =SUM(A1)"), "\"' =SUM(A1)\"")
    XCTAssertEqual(BackupService.csvField("@command"), "\"'@command\"")
  }

  func testBackupPreservesSparseHighPrecisionLegacyDecimals() throws {
    let original = try container()
    let source = context(original)
    let tiny = Decimal(string: "0.000000000000000000000000000000000000001")!
    let huge = Decimal(string: "100000000000000000000000000000000000000000000000000")!
    source.insert(Bill(amount: tiny, category: .other, source: .manual))
    source.insert(
      AccountBalanceSettings(
        currentBalance: huge, lastConfirmedBalance: huge, hasConfiguredBalance: true))
    try source.save()
    let data = try backup(source).exportJSON()
    let targetStore = try container()
    let target = context(targetStore)
    let service = backup(target)
    try service.importBackup(service.preview(data))
    XCTAssertEqual(try balance(target), huge)
    XCTAssertEqual(try target.fetch(FetchDescriptor<Bill>()).first?.amount, tiny)
    XCTAssertNil(MoneyParser.exactDecimal(from: String(repeating: "9", count: 39)))
  }

  func testSettingsBudgetAndNoteRollback() throws {
    let store = try container()
    let context = context(store)
    try BalanceService(modelContext: context).setCurrentBalanceWithAdjustmentRecord(500)
    try BudgetService(modelContext: context).setCommonAmount(1000)
    try BudgetService(modelContext: context).setMonthAmount(1500, for: .now)
    let bill = try add(context, note: "原备注")
    let originalCount = try context.fetchCount(FetchDescriptor<Bill>())
    let fail: (ModelContext) throws -> Void = { _ in
      throw NSError(domain: "InjectedFailure", code: 1)
    }
    XCTAssertThrowsError(
      try BillService(modelContext: context, saveAction: fail).updateNote(bill, note: "新备注"))
    XCTAssertEqual(bill.note, "原备注")
    let failingBalance = BalanceService(modelContext: context, saveAction: fail)
    XCTAssertThrowsError(try failingBalance.setCurrentBalanceWithAdjustmentRecord(900))
    XCTAssertEqual(try balance(context), 480)
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<Bill>()), originalCount)
    XCTAssertThrowsError(try failingBalance.setMonthlyReminderEnabled(true))
    XCTAssertFalse(
      try XCTUnwrap(failingBalance.settings(createIfNeeded: false)).monthlyReminderEnabled)
    let failingBudget = BudgetService(modelContext: context, saveAction: fail)
    XCTAssertThrowsError(try failingBudget.setCommonAmount(2000))
    XCTAssertEqual(try context.fetch(FetchDescriptor<BudgetRule>()).first?.amount, 1000)
    XCTAssertThrowsError(try failingBudget.setMonthAmount(3000, for: .now))
    XCTAssertEqual(try context.fetch(FetchDescriptor<MonthlyBudget>()).first?.amount, 1500)
    XCTAssertFalse(context.hasChanges)
  }

  func testReminderOptInAndMonthlyDeduplication() throws {
    let store = try container()
    let context = context(store)
    let service = BalanceService(modelContext: context)
    try service.setCurrentBalanceWithAdjustmentRecord(100)
    let current = Calendar.current.dateComponents([.year, .month], from: .now)
    var firstDayComponents = current
    firstDayComponents.day = 1
    let firstDay = Calendar.current.date(from: firstDayComponents)!
    let nextMonth = Calendar.current.date(byAdding: .month, value: 1, to: firstDay)!
    XCTAssertFalse(try service.shouldShowMonthlyPrompt(on: nextMonth))
    try service.setMonthlyReminderEnabled(true)
    XCTAssertTrue(try service.shouldShowMonthlyPrompt(on: nextMonth))
    try service.markMonthlyPromptShown(on: nextMonth)
    XCTAssertFalse(try service.shouldShowMonthlyPrompt(on: nextMonth))
    XCTAssertFalse(
      try service.shouldShowMonthlyPrompt(
        on: Calendar.current.date(byAdding: .day, value: 1, to: nextMonth)!))
  }

  func testServiceRejectsNewOverprecisionAmounts() throws {
    let store = try container()
    let context = context(store)
    XCTAssertThrowsError(try add(context, amount: Decimal(string: "12.345")!))
    XCTAssertThrowsError(
      try BudgetService(modelContext: context).setCommonAmount(Decimal(string: "12.345")!))
    XCTAssertThrowsError(
      try BalanceService(modelContext: context).setCurrentBalanceWithAdjustmentRecord(
        Decimal(string: "12.345")!))
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<Bill>()), 0)
  }

  func testRoutesExplicitSaveAndDraftQueue() {
    let router = AppRouter()
    router.editorOpened()
    router.handle(
      url: URL(string: "paynote://quick-add?type=income&amount=1,234.56&category=bonus")!)
    XCTAssertNil(router.presentedRoute)
    router.editorClosed()
    router.presentNext()
    guard case .quickAdd(let request) = router.presentedRoute else {
      return XCTFail("Missing route")
    }
    XCTAssertEqual(request.transactionType, .income)
    XCTAssertEqual(request.incomeCategory, .bonus)
    XCTAssertEqual(request.amount, Decimal(string: "1234.56"))
    XCTAssertTrue(request.requiresExplicitSave)
    router.handle(url: URL(string: "paynote://balance-review")!)
    router.handle(url: URL(string: "paynote://balance-review")!)
    router.presentedRoute = nil
    router.presentNext()
    XCTAssertEqual(router.presentedRoute, .balanceEditor)
    router.presentedRoute = nil
    router.presentNext()
    XCTAssertNil(router.presentedRoute)
    router.handle(url: URL(string: "paynote://quick-add")!)
    guard case .quickAdd(let defaultRequest) = router.presentedRoute else { return XCTFail() }
    XCTAssertEqual(defaultRequest.transactionType, .expense)
    XCTAssertFalse(defaultRequest.requiresExplicitSave)
  }

  func testDiskPersistenceAfterReopening() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString + ".store")
    let config = ModelConfiguration(schema: schema, url: url)
    var store: ModelContainer? = try ModelContainer(for: schema, configurations: [config])
    let billID: UUID
    do {
      let context = context(store!)
      try BalanceService(modelContext: context).setCurrentBalanceWithAdjustmentRecord(1000)
      billID = try add(context, amount: 35).id
    }
    store = nil
    let reopened = try ModelContainer(for: schema, configurations: [config])
    let newContext = context(reopened)
    XCTAssertEqual(try balance(newContext), 965)
    XCTAssertEqual(
      try newContext.fetch(FetchDescriptor<Bill>()).first { $0.id == billID }?.amount, 35)
  }

  func testBeforeIncomeStoreMigratesWithoutChangingBalance() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString + ".store")
    let id = UUID()
    try autoreleasepool {
      let oldSchema = Schema(versionedSchema: BeforeIncomeSchema.self)
      let old = try ModelContainer(
        for: oldSchema, configurations: [ModelConfiguration(schema: oldSchema, url: url)])
      old.mainContext.insert(BeforeIncomeSchema.Bill(id: id, amount: Decimal(string: "12.345")!))
      old.mainContext.insert(BeforeIncomeSchema.AccountBalanceSettings())
      try old.mainContext.save()
    }
    let migrated = try ModelContainer(
      for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
    let context = context(migrated)
    let bill = try XCTUnwrap(context.fetch(FetchDescriptor<Bill>()).first)
    XCTAssertEqual(bill.id, id)
    XCTAssertEqual(bill.transactionType, .expense)
    XCTAssertEqual(bill.amount, Decimal(string: "12.345"))
    XCTAssertEqual(bill.note, "旧版备注")
    XCTAssertEqual(bill.category, .shopping)
    XCTAssertFalse(bill.affectsBalance)
    XCTAssertEqual(try balance(context), 777)
    try BillService(modelContext: context).deleteBill(bill)
    XCTAssertEqual(try balance(context), 777)
  }

  func testBeforeBudgetStoreKeepsIncomeAndTracking() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString + ".store")
    let id = UUID()
    try autoreleasepool {
      let oldSchema = Schema(versionedSchema: BeforeBudgetSchema.self)
      let old = try ModelContainer(
        for: oldSchema, configurations: [ModelConfiguration(schema: oldSchema, url: url)])
      old.mainContext.insert(BeforeBudgetSchema.Bill(id: id, amount: 88))
      old.mainContext.insert(BeforeIncomeSchema.AccountBalanceSettings())
      try old.mainContext.save()
    }
    let migrated = try ModelContainer(
      for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
    let context = context(migrated)
    let bill = try XCTUnwrap(context.fetch(FetchDescriptor<Bill>()).first)
    XCTAssertEqual(bill.id, id)
    XCTAssertEqual(bill.transactionType, .income)
    XCTAssertEqual(bill.incomeCategory, .salary)
    XCTAssertTrue(bill.affectsBalance)
    XCTAssertEqual(try balance(context), 777)
    XCTAssertEqual(try context.fetchCount(FetchDescriptor<BudgetRule>()), 0)
  }
}
