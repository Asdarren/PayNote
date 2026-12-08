import SwiftData
import SwiftUI
import UIKit

struct QuickAddBillView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var modelContext
  @AppStorage("saveImmediatelyAfterCategoryTap") private var saveImmediatelyAfterCategoryTap = true
  @FocusState private var focusedField: Field?

  let source: BillSource
  let initialAmount: Decimal?
  let initialCategory: BillCategory?
  let initialTransactionType: TransactionType
  let requiresExplicitSave: Bool

  @State private var amountText: String
  @State private var transactionType: TransactionType
  @State private var selectedCategory: BillCategory
  @State private var selectedIncomeCategory: IncomeCategory
  @State private var merchant = ""
  @State private var note = ""
  @State private var createdAt = Date()
  @State private var showingAmountError = false
  @State private var saveError: String?
  @State private var isSaving = false
  @State private var confirmingDiscard = false
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .subheadline) private var categoryHeight = 78.0
  @ScaledMetric(relativeTo: .largeTitle) private var amountFontSize = 44.0

  init(
    source: BillSource = .backTap, initialAmount: Decimal? = nil,
    initialCategory: BillCategory? = nil, initialTransactionType: TransactionType = .expense,
    initialIncomeCategory: IncomeCategory? = nil, requiresExplicitSave: Bool = false
  ) {
    self.source = source
    self.initialAmount = initialAmount
    self.initialCategory = initialCategory
    self.initialTransactionType = initialTransactionType
    self.requiresExplicitSave =
      requiresExplicitSave || initialAmount != nil || initialCategory != nil
      || initialIncomeCategory != nil
    _amountText = State(initialValue: initialAmount.map(MoneyFormatter.editableString) ?? "")
    _transactionType = State(
      initialValue: initialTransactionType == .balanceAdjustment ? .expense : initialTransactionType
    )
    _selectedCategory = State(initialValue: initialCategory ?? .other)
    _selectedIncomeCategory = State(initialValue: initialIncomeCategory ?? .salary)
  }

  private enum Field {
    case amount
    case merchant
    case note
  }

  private var parsedAmount: Decimal? {
    guard let amount = MoneyParser.decimal(from: amountText), amount > 0 else { return nil }
    return amount
  }

  private var hasDraft: Bool { !amountText.isEmpty || !merchant.isEmpty || !note.isEmpty }

  var body: some View {
    Form {
      Section {
        Picker("类型", selection: $transactionType) {
          Text("支出").tag(TransactionType.expense)
          Text("收入").tag(TransactionType.income)
        }
        .pickerStyle(.segmented)
      }

      Section {
        TextField("0.00", text: $amountText)
          .keyboardType(.decimalPad)
          .font(.system(size: amountFontSize, weight: .semibold, design: .rounded))
          .monospacedDigit()
          .focused($focusedField, equals: .amount)
          .multilineTextAlignment(.center)
          .padding(.vertical, 12)
          .accessibilityLabel("金额")
          .accessibilityIdentifier("quickAdd.amount")
      } header: {
        Text("金额")
      } footer: {
        if showingAmountError {
          Text("请输入大于 0 的金额，最多两位小数")
            .foregroundStyle(.red)
        }
      }

      Section("分类") {
        LazyVGrid(
          columns: Array(
            repeating: GridItem(.flexible(), spacing: 10),
            count: dynamicTypeSize.isAccessibilitySize ? 2 : 4), spacing: 10
        ) {
          if transactionType == .expense {
            ForEach(BillCategory.allCases) { category in
              categoryButton(
                title: category.displayName, iconName: category.iconName, color: category.color,
                isSelected: category == selectedCategory
              ) {
                selectExpense(category)
              }
            }
          } else {
            ForEach(IncomeCategory.allCases) { category in
              categoryButton(
                title: category.displayName, iconName: category.iconName, color: category.color,
                isSelected: category == selectedIncomeCategory
              ) {
                selectIncome(category)
              }
            }
          }
        }
        .padding(.vertical, 6)
      }

      Section("可选信息") {
        TextField(transactionType == .income ? "来源，例如：公司、客户、朋友、理财平台" : "商家", text: $merchant)
          .focused($focusedField, equals: .merchant)
        TextField("备注", text: $note, axis: .vertical)
          .focused($focusedField, equals: .note)
        DatePicker("时间", selection: $createdAt, displayedComponents: [.date, .hourAndMinute])
      }

      Section {
        Toggle("点击分类后立即保存", isOn: $saveImmediatelyAfterCategoryTap)
      }
    }
    .navigationTitle(transactionType == .income ? "记录收入" : "快速记账")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button("取消") {
          if hasDraft { confirmingDiscard = true } else { dismiss() }
        }
      }
      ToolbarItem(placement: .confirmationAction) {
        Button("保存") {
          saveSelectedBill()
        }
        .tint(transactionType == .income ? .green : .blue)
        .disabled(parsedAmount == nil || isSaving)
        .accessibilityIdentifier("quickAdd.save")
      }
      ToolbarItemGroup(placement: .keyboard) {
        Spacer()
        Button("完成") {
          focusedField = nil
        }
      }
    }
    .onAppear {
      focusedField = .amount
    }
    .persistenceAlert(error: $saveError)
    .interactiveDismissDisabled(hasDraft || isSaving)
    .confirmationDialog("放弃这笔未保存的账单？", isPresented: $confirmingDiscard, titleVisibility: .visible) {
      Button("放弃", role: .destructive) { dismiss() }
      Button("继续编辑") { confirmingDiscard = false }
    }
  }

  @ViewBuilder
  private func categoryButton(
    title: String, iconName: String, color: Color, isSelected: Bool, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      VStack(spacing: 8) {
        Image(systemName: iconName)
          .font(.title2)
        Text(title)
          .font(.subheadline)
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
          .minimumScaleFactor(0.72)
      }
      .frame(maxWidth: .infinity)
      .frame(height: categoryHeight)
      .background(isSelected ? color : Color(uiColor: .secondarySystemGroupedBackground))
      .foregroundStyle(isSelected ? Color.white : Color.primary)
      .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .disabled(isSaving)
  }

  private func selectExpense(_ category: BillCategory) {
    selectedCategory = category
    showingAmountError = false

    if saveImmediatelyAfterCategoryTap, !requiresExplicitSave {
      saveSelectedBill()
    }
  }

  private func selectIncome(_ category: IncomeCategory) {
    selectedIncomeCategory = category
    showingAmountError = false

    if saveImmediatelyAfterCategoryTap, !requiresExplicitSave {
      saveSelectedBill()
    }
  }

  private func saveSelectedBill() {
    guard !isSaving else { return }
    guard let amount = parsedAmount else {
      showingAmountError = true
      focusedField = .amount
      return
    }
    isSaving = true
    do {
      try BillService(modelContext: modelContext).createBill(
        amount: amount,
        category: selectedCategory,
        transactionType: transactionType,
        incomeCategory: selectedIncomeCategory,
        merchant: merchant.nilIfBlank,
        note: note.nilIfBlank,
        createdAt: createdAt,
        source: source
      )
      UINotificationFeedbackGenerator().notificationOccurred(.success)
      dismiss()
    } catch {
      isSaving = false
      saveError = error.localizedDescription
    }
  }
}
