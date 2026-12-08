import SwiftData
import SwiftUI
import UserNotifications

@main
struct PayNoteApp: App {
  @StateObject private var router = AppRouter()
  @Environment(\.scenePhase) private var scenePhase
  private let container: ModelContainer?
  private let startupError: String?
  private let testing: Bool

  init() {
    #if DEBUG
      testing =
        ProcessInfo.processInfo.arguments.contains("--ui-testing")
        || ProcessInfo.processInfo.environment["PAYNOTE_TESTING"] == "1"
        || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    #else
      testing = false
    #endif
    UNUserNotificationCenter.current().delegate = AppNotificationDelegate.shared
    do {
      let schema = Schema([
        Bill.self, AccountBalanceSettings.self, BudgetRule.self, MonthlyBudget.self,
      ])
      let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: testing)
      let created = try ModelContainer(for: schema, configurations: [configuration])
      created.mainContext.autosaveEnabled = false
      #if DEBUG
        if testing && ProcessInfo.processInfo.arguments.contains("--seed-demo") {
          try Self.seedDemo(in: created.mainContext)
        }
      #endif
      container = created
      startupError = nil
    } catch {
      container = nil
      startupError = error.localizedDescription
    }
  }

  var body: some Scene {
    WindowGroup {
      Group {
        if let container {
          ContentView().modelContainer(container)
        } else {
          ContentUnavailableView(
            "无法打开本地数据", systemImage: "externaldrive.badge.exclamationmark",
            description: Text(startupError ?? "请稍后重新打开 App。"))
        }
      }
      .environmentObject(router)
      .preferredColorScheme(
        testing ? (ProcessInfo.processInfo.arguments.contains("--test-dark") ? .dark : .light) : nil
      )
      .transformEnvironment(\.dynamicTypeSize) { size in
        if testing && ProcessInfo.processInfo.arguments.contains("--large-text") {
          size = .accessibility3
        }
      }
      .onOpenURL { router.handle(url: $0) }
      .onAppear {
        router.consumePendingRoutes()
        #if DEBUG
          if testing,
            let argument = ProcessInfo.processInfo.arguments.first(where: {
              $0.hasPrefix("--test-url=")
            }),
            let url = URL(string: String(argument.dropFirst("--test-url=".count)))
          {
            router.handle(url: url)
          }
        #endif
      }
      .onChange(of: scenePhase) { _, phase in if phase == .active { router.consumePendingRoutes() }
      }
      .onReceive(
        NotificationCenter.default.publisher(for: AppNotificationDelegate.balanceReviewNotification)
      ) { _ in router.consumePendingRoutes() }
      .onReceive(NotificationCenter.default.publisher(for: PendingQuickAdd.notification)) { _ in
        router.consumePendingRoutes()
      }
    }
  }

  #if DEBUG
    @MainActor private static func seedDemo(in context: ModelContext) throws {
      try BalanceService(modelContext: context).setCurrentBalanceWithAdjustmentRecord(
        Decimal(string: "1234567890.12")!)
      for index in 0..<12 {
        let day = Calendar.current.date(byAdding: .day, value: -index, to: .now) ?? .now
        try BillService(modelContext: context).createBill(
          amount: index == 0 ? Decimal(string: "1234567.89")! : Decimal((index + 1) * 35),
          category: BillCategory.allCases[index % BillCategory.allCases.count],
          transactionType: index == 1 ? .income : .expense,
          incomeCategory: .salary,
          merchant: index == 0 ? "Apple Store 超长商家名称测试" : "日常商家",
          note: index == 0 ? "这是一条很长的账单备注，用于验证小屏幕和大字体下金额不会被挤出屏幕，备注能正常省略。" : "日常记录",
          createdAt: day, source: .manual
        )
      }
      try BudgetService(modelContext: context).setCommonAmount(3000)
    }
  #endif
}
