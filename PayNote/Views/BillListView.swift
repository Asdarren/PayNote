import SwiftData
import SwiftUI

struct BillListView: View {
  @Environment(\.modelContext) private var modelContext
  @EnvironmentObject private var router: AppRouter
  @Query(sort: \Bill.createdAt, order: .reverse) private var bills: [Bill]
  @State private var editingBill: Bill?
  @State private var selectedBillForNote: Bill?
  @State private var billToDelete: Bill?
  @State private var filter: BillFilter
  @State private var showingFilters = false
  @State private var groupsByDate = false
  @State private var limitsDates: Bool
  @State private var startDate: Date
  @State private var endDate: Date
  @State private var saveError: String?

  init(category: TransactionCategory? = nil, interval: DateInterval? = nil) {
    _filter = State(initialValue: BillFilter(category: category, interval: interval))
    _limitsDates = State(initialValue: interval != nil)
    _startDate = State(initialValue: interval?.start ?? Calendar.current.startOfDay(for: .now))
    _endDate = State(
      initialValue: interval.flatMap {
        Calendar.current.date(byAdding: .day, value: -1, to: $0.end)
      } ?? .now)
  }

  private var filteredBills: [Bill] { filter.apply(to: bills) }
  private var categories: [TransactionCategory] {
    let expenses = BillCategory.allCases.map(TransactionCategory.expense)
    let incomes = IncomeCategory.allCases.map(TransactionCategory.income)
    switch filter.type {
    case .all: return expenses + incomes + [.balanceAdjustment]
    case .expense: return expenses
    case .income: return incomes
    case .adjustment: return [.balanceAdjustment]
    }
  }

  var body: some View {
    List {
      Section {
        Picker("类型", selection: $filter.type) {
          ForEach(BillTypeFilter.allCases) { Text($0.title).tag($0) }
        }.pickerStyle(.segmented)
        if showingFilters {
          Picker("分类", selection: $filter.category) {
            Text("全部分类").tag(Optional<TransactionCategory>.none)
            ForEach(categories, id: \.self) { category in
              Label(category.displayName, systemImage: category.iconName).tag(Optional(category))
            }
          }
          Toggle("限定日期", isOn: $limitsDates)
          Toggle("按日期分组", isOn: $groupsByDate)
          if limitsDates {
            DatePicker("开始日期", selection: $startDate, in: ...endDate, displayedComponents: .date)
            DatePicker("结束日期", selection: $endDate, in: startDate..., displayedComponents: .date)
          }
          Button("清除筛选") {
            filter = BillFilter()
            limitsDates = false
          }
        }
      }
      if showingFilters && !filteredBills.isEmpty {
        Section("共 \(filteredBills.count) 笔") {
          FinancialSummary(
            income: StatisticsCalculator.total(for: filteredBills, type: .income),
            expense: StatisticsCalculator.total(for: filteredBills, type: .expense),
            showsNet: true
          )
        }
      }
      if filteredBills.isEmpty {
        ContentUnavailableView(
          filter.keyword.isEmpty ? "暂无符合条件的账单" : "没有搜索结果", systemImage: "magnifyingglass")
      }
      if groupsByDate {
        ForEach(BillDayGroup.grouped(filteredBills)) { group in
          Section {
            ForEach(group.bills) { bill in billRow(bill) }
          } header: {
            VStack(alignment: .leading, spacing: 4) {
              Text(group.date.formatted(date: .abbreviated, time: .omitted))
              Text(
                "收入 \(MoneyFormatter.currencyString(for: StatisticsCalculator.total(for: group.bills, type: .income))) · 支出 \(MoneyFormatter.currencyString(for: StatisticsCalculator.total(for: group.bills, type: .expense)))"
              ).font(.caption).textCase(nil)
            }
          }
        }
      } else {
        ForEach(filteredBills) { bill in billRow(bill) }
      }
    }
    .navigationTitle("所有账单")
    .searchable(text: $filter.keyword, prompt: "分类、商家或备注")
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button {
          showingFilters.toggle()
        } label: {
          Image(
            systemName: showingFilters
              ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }.accessibilityLabel("筛选账单")
      }
    }
    .onChange(of: filter.type) { _, _ in filter.category = nil }
    .onChange(of: limitsDates) { _, _ in updateInterval() }
    .onChange(of: startDate) { _, _ in updateInterval() }
    .onChange(of: endDate) { _, _ in updateInterval() }
    .sheet(item: $editingBill, onDismiss: { router.editorClosed() }) { bill in
      NavigationStack { EditBillView(bill: bill) }
    }
    .sheet(item: $selectedBillForNote, onDismiss: { router.editorClosed() }) { bill in
      NavigationStack { NoteEditorView(bill: bill) }
    }
    .confirmationDialog(
      deleteDialogTitle,
      isPresented: Binding(
        get: { billToDelete != nil }, set: { if !$0 { billToDelete = nil } }
      ), titleVisibility: .visible
    ) {
      Button("删除", role: .destructive) {
        if let billToDelete {
          do { try BillService(modelContext: modelContext).deleteBill(billToDelete) } catch {
            saveError = error.localizedDescription
          }
        }
        billToDelete = nil
      }
      Button("取消", role: .cancel) { billToDelete = nil }
    }
    .persistenceAlert(error: $saveError)
  }

  private func billRow(_ bill: Bill) -> some View {
    Button {
      editingBill = bill
    } label: {
      BillRowView(bill: bill)
    }
    .buttonStyle(.plain)
    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
      Button {
        billToDelete = bill
      } label: {
        Label("删除", systemImage: "trash")
      }.tint(.red)
      Button {
        selectedBillForNote = bill
      } label: {
        Label(bill.note?.nilIfBlank == nil ? "添加备注" : "修改备注", systemImage: "square.and.pencil")
      }.tint(.green)
    }
  }

  private func updateInterval() {
    filter.interval =
      limitsDates
      ? StatisticsPeriod.interval(
        range: .custom, anchor: .now, customStart: startDate, customEnd: endDate) : nil
  }

  private var deleteDialogTitle: String {
    guard let billToDelete else { return "删除这笔账单？" }
    guard billToDelete.affectsBalance, billToDelete.transactionType != .balanceAdjustment else {
      return "删除这笔\(billToDelete.transactionType.displayName)？当前总资产不会变化。"
    }
    let change = billToDelete.transactionType == .expense ? "增加" : "减少"
    return "删除后，总资产将\(change) \(MoneyFormatter.currencyString(for: billToDelete.amount))。"
  }
}
