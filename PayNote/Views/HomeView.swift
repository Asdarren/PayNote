import SwiftData
import SwiftUI

struct HomeView: View {
  @EnvironmentObject private var router: AppRouter
  @Environment(\.modelContext) private var modelContext
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Query(sort: \Bill.createdAt, order: .reverse) private var bills: [Bill]
  @Query private var balanceSettings: [AccountBalanceSettings]
  @State private var showingBalancePrompt = false
  @State private var saveError: String?
  @State private var editingBill: Bill?
  @State private var today = Date()
  @State private var checkingPrompt = false

  private func total(_ type: TransactionType, todayOnly: Bool = false) -> Decimal {
    bills.filter {
      $0.transactionType == type
        && (todayOnly
          ? Calendar.current.isDate($0.createdAt, inSameDayAs: today)
          : Calendar.current.isDate($0.createdAt, equalTo: today, toGranularity: .month))
    }.reduce(0) { $0 + $1.amount }
  }

  var body: some View {
    List {
      Section {
        Button {
          router.openBalanceEditor()
        } label: {
          BalanceSummaryView(
            settings: balanceSettings.first, income: total(.income), expense: total(.expense))
        }.buttonStyle(.plain)
        Group {
          if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 12) {
              SummaryTile(
                title: "今日支出", amount: total(.expense, todayOnly: true), symbolName: "sun.max",
                tint: .red)
              SummaryTile(
                title: "今日收入", amount: total(.income, todayOnly: true),
                symbolName: "arrow.down.circle", tint: .green)
              SummaryTile(
                title: "本月支出", amount: total(.expense), symbolName: "calendar", tint: .red)
              SummaryTile(
                title: "本月收入", amount: total(.income), symbolName: "calendar.badge.plus",
                tint: .green)
            }
          } else {
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
              GridRow {
                SummaryTile(
                  title: "今日支出", amount: total(.expense, todayOnly: true), symbolName: "sun.max",
                  tint: .red)
                SummaryTile(
                  title: "今日收入", amount: total(.income, todayOnly: true),
                  symbolName: "arrow.down.circle", tint: .green)
              }
              GridRow {
                SummaryTile(
                  title: "本月支出", amount: total(.expense), symbolName: "calendar", tint: .red)
                SummaryTile(
                  title: "本月收入", amount: total(.income), symbolName: "calendar.badge.plus",
                  tint: .green)
              }
            }
          }
        }
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        SummaryTile(
          title: "本月结余", amount: total(.income) - total(.expense), symbolName: "equal.circle",
          tint: total(.income) >= total(.expense) ? .green : .red, signed: true)
      }
      Section("最近账单") {
        if bills.isEmpty {
          ContentUnavailableView("暂无账单", systemImage: "tray")
        } else {
          ForEach(bills.prefix(5)) { bill in
            Button {
              editingBill = bill
            } label: {
              BillRowView(bill: bill)
            }.buttonStyle(.plain)
          }
        }
      }
    }
    .listStyle(.insetGrouped)
    .navigationTitle("PayNote")
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button {
          router.openQuickAdd(source: .manual)
        } label: {
          Label("手动添加", systemImage: "plus")
        }
        .accessibilityIdentifier("home.toolbarAdd")
      }
    }
    .safeAreaInset(edge: .bottom) {
      Button {
        router.openQuickAdd(source: .manual)
      } label: {
        Label("手动添加", systemImage: "plus.circle.fill")
          .labelStyle(.titleAndIcon)
          .font(.headline)
          .frame(maxWidth: .infinity, minHeight: 44)
      }
      .buttonStyle(.borderedProminent)
      .accessibilityIdentifier("home.manualAdd")
      .padding()
      .background(.bar)
    }
    .sheet(item: $editingBill, onDismiss: { router.editorClosed() }) { bill in
      NavigationStack { EditBillView(bill: bill) }
    }
    .task { await checkMonthlyPrompt() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { Task { await checkMonthlyPrompt() } }
    }
    .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
      Task { await checkMonthlyPrompt() }
    }
    .persistenceAlert(error: $saveError)
    .alert("该更新总资产了", isPresented: $showingBalancePrompt) {
      Button("稍后", role: .cancel) {}
      Button("核对") { router.openBalanceEditor() }
    } message: {
      Text("请核对你当前实际拥有的总金额。")
    }
  }

  @MainActor private func checkMonthlyPrompt() async {
    guard !checkingPrompt else { return }
    checkingPrompt = true
    defer { checkingPrompt = false }
    today = .now
    do {
      let service = BalanceService(modelContext: modelContext)
      if balanceSettings.first?.monthlyReminderEnabled == true,
        !(await NotificationManager.isAuthorized())
      {
        try service.setMonthlyReminderEnabled(false)
      }
      if router.canPresentReminder, !showingBalancePrompt, try service.shouldShowMonthlyPrompt() {
        try service.markMonthlyPromptShown()
        showingBalancePrompt = true
      }
    } catch { saveError = error.localizedDescription }
  }
}

private struct BalanceSummaryView: View {
  let settings: AccountBalanceSettings?
  let income: Decimal
  let expense: Decimal
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Label("当前总资产", systemImage: "wallet.pass")
        .font(.subheadline).foregroundStyle(.secondary)
      if let settings, settings.hasConfiguredBalance {
        Text(MoneyFormatter.currencyString(for: settings.currentBalance))
          .font(.largeTitle.bold()).monospacedDigit()
          .minimumScaleFactor(0.5).lineLimit(1)
          .accessibilityIdentifier("home.balance")
        Group {
          if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
              Text("本月收入 \(MoneyFormatter.currencyString(for: income))")
              Text("本月支出 \(MoneyFormatter.currencyString(for: expense))")
              Text("本月结余 \(MoneyFormatter.signedCurrencyString(for: income - expense))")
            }.lineLimit(1).minimumScaleFactor(0.5)
          } else {
            Text(
              "本月收入 \(MoneyFormatter.currencyString(for: income)) · 支出 \(MoneyFormatter.currencyString(for: expense)) · 结余 \(MoneyFormatter.signedCurrencyString(for: income - expense))"
            )
          }
        }.font(.caption).foregroundStyle(.secondary)
      } else {
        Text("点击设置").font(.title2.bold())
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding()
    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
  }
}

private struct SummaryTile: View {
  let title: String
  let amount: Decimal
  let symbolName: String
  let tint: Color
  var signed = false

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(title, systemImage: symbolName).font(.subheadline).foregroundStyle(tint)
      Text(
        signed
          ? MoneyFormatter.signedCurrencyString(for: amount)
          : MoneyFormatter.currencyString(for: amount)
      )
      .font(.title2.bold()).monospacedDigit()
      .minimumScaleFactor(0.5).lineLimit(1)
      .foregroundStyle(signed ? tint : Color.primary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding()
    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
  }
}

struct FinancialSummary: View {
  let income: Decimal
  let expense: Decimal
  var showsNet = false
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      if dynamicTypeSize.isAccessibilitySize {
        metric("收入", amount: income, color: .green)
        metric("支出", amount: expense, color: .primary)
      } else {
        HStack(alignment: .top, spacing: 24) {
          metric("收入", amount: income, color: .green)
          metric("支出", amount: expense, color: .primary)
        }
      }
      if showsNet {
        Divider()
        HStack {
          Text("结余").foregroundStyle(.secondary)
          Spacer()
          Text(MoneyFormatter.signedCurrencyString(for: income - expense))
            .font(.headline).monospacedDigit()
            .foregroundStyle(income >= expense ? .green : .red)
            .lineLimit(1).minimumScaleFactor(0.5)
        }
      }
    }.padding(.vertical, 8)
  }

  private func metric(_ title: String, amount: Decimal, color: Color) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.subheadline).foregroundStyle(.secondary)
      Text(MoneyFormatter.currencyString(for: amount))
        .font(.title3.bold()).monospacedDigit().foregroundStyle(color)
        .lineLimit(1).minimumScaleFactor(0.5)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
