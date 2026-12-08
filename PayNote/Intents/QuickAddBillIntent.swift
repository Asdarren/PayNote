import AppIntents

struct QuickAddBillIntent: AppIntent {
  static var title: LocalizedStringResource = "快速记账"
  static var description = IntentDescription("打开快速记账页面。")
  static var openAppWhenRun = true

  @MainActor
  func perform() async throws -> some IntentResult {
    PendingQuickAdd.mark(source: .shortcut)
    return .result()
  }
}

struct QuickAddIncomeIntent: AppIntent {
  static var title: LocalizedStringResource = "快速收入"
  static var description = IntentDescription("打开收入记账页面。")
  static var openAppWhenRun = true

  @MainActor
  func perform() async throws -> some IntentResult {
    PendingQuickAdd.mark(source: .shortcut, type: .income)
    return .result()
  }
}

struct PayNoteShortcutsProvider: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: QuickAddBillIntent(),
      phrases: [
        "用 \(.applicationName) 快速记账",
        "打开 \(.applicationName) 记一笔",
      ],
      shortTitle: "快速记账",
      systemImageName: "plus.circle"
    )
    AppShortcut(
      intent: QuickAddIncomeIntent(),
      phrases: ["用 \(.applicationName) 记录收入"],
      shortTitle: "快速收入",
      systemImageName: "arrow.down.circle"
    )
  }
}
