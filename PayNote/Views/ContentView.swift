import SwiftUI

struct ContentView: View {
  @EnvironmentObject private var router: AppRouter
  @Environment(\.modelContext) private var modelContext

  var body: some View {
    TabView {
      NavigationStack {
        HomeView()
      }
      .tabItem {
        Label("首页", systemImage: "house")
      }

      NavigationStack {
        BillListView()
      }
      .tabItem {
        Label("账单", systemImage: "list.bullet")
      }

      NavigationStack {
        StatisticsView()
      }
      .tabItem {
        Label("统计", systemImage: "chart.pie")
      }

      NavigationStack {
        SettingsView()
      }
      .tabItem {
        Label("设置", systemImage: "gearshape")
      }
    }
    .sheet(item: $router.presentedRoute, onDismiss: { router.presentNext() }) { route in
      switch route {
      case .quickAdd(let request):
        NavigationStack {
          QuickAddBillView(
            source: request.source, initialAmount: request.amount,
            initialCategory: request.category, initialTransactionType: request.transactionType,
            initialIncomeCategory: request.incomeCategory,
            requiresExplicitSave: request.requiresExplicitSave)
        }
      case .balanceEditor:
        NavigationStack {
          BalanceEditorView()
        }
      }
    }
    .onAppear { modelContext.autosaveEnabled = false }
  }
}
