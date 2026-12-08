import SwiftUI

struct EditBillView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var modelContext
  @EnvironmentObject private var router: AppRouter
  @Bindable var bill: Bill

  @State private var amountText: String
  @State private var transactionType: TransactionType
  @State private var selectedCategory: BillCategory
  @State private var selectedIncomeCategory: IncomeCategory
  @State private var merchant: String
  @State private var note: String
  @State private var createdAt: Date
  @State private var showingAmountError = false
  @State private var saveError: String?
  @State private var confirmingDiscard = false
  @State private var isSaving = false

  private var hasDraft: Bool {
    amountText != MoneyFormatter.editableString(for: bill.amount)
      || transactionType != bill.transactionType || selectedCategory != bill.category
      || selectedIncomeCategory != bill.incomeCategory || merchant != (bill.merchant ?? "")
      || note != (bill.note ?? "") || createdAt != bill.createdAt
  }

  init(bill: Bill) {
    self.bill = bill
    _amountText = State(initialValue: MoneyFormatter.editableString(for: bill.amount))
    _transactionType = State(
      initialValue: bill.transactionType == .balanceAdjustment
        ? .balanceAdjustment : bill.transactionType)
    _selectedCategory = State(initialValue: bill.category)
    _selectedIncomeCategory = State(initialValue: bill.incomeCategory)
    _merchant = State(initialValue: bill.merchant ?? "")
    _note = State(initialValue: bill.note ?? "")
    _createdAt = State(initialValue: bill.createdAt)
  }

  var body: some View {
    Form {
      Section("金额") {
        if transactionType == .balanceAdjustment {
          LabeledContent(
            "核对后资产", value: MoneyFormatter.currencyString(for: bill.adjustedBalance ?? 0))
          if let previous = bill.previousBalance {
            LabeledContent("核对前资产", value: MoneyFormatter.currencyString(for: previous))
            LabeledContent(
              "差额",
              value: MoneyFormatter.signedCurrencyString(
                for: (bill.adjustedBalance ?? 0) - previous))
          }
        } else {
          TextField("0.00", text: $amountText)
            .keyboardType(.decimalPad)
          if showingAmountError {
            Text("请输入大于 0 的金额")
              .foregroundStyle(.red)
          }
        }
      }

      if transactionType != .balanceAdjustment {
        Section {
          Picker("类型", selection: $transactionType) {
            Text("支出").tag(TransactionType.expense)
            Text("收入").tag(TransactionType.income)
          }
          .pickerStyle(.segmented)
        }
      }

      Section("分类") {
        if transactionType == .expense {
          Picker("分类", selection: $selectedCategory) {
            ForEach(BillCategory.allCases) { category in
              Label(category.displayName, systemImage: category.iconName)
                .tag(category)
            }
          }
          HStack {
            Image(systemName: selectedCategory.iconName)
              .foregroundStyle(.white)
              .frame(width: 30, height: 30)
              .background(
                selectedCategory.color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(selectedCategory.displayName)
          }
        } else if transactionType == .income {
          Picker("分类", selection: $selectedIncomeCategory) {
            ForEach(IncomeCategory.allCases) { category in
              Label(category.displayName, systemImage: category.iconName)
                .tag(category)
            }
          }
          HStack {
            Image(systemName: selectedIncomeCategory.iconName)
              .foregroundStyle(.white)
              .frame(width: 30, height: 30)
              .background(
                selectedIncomeCategory.color,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(selectedIncomeCategory.displayName)
          }
        } else {
          Label("余额调整", systemImage: "arrow.triangle.2.circlepath")
        }
      }

      Section("信息") {
        if transactionType != .balanceAdjustment {
          TextField(transactionType == .income ? "来源" : "商家", text: $merchant)
        }
        TextField("备注", text: $note, axis: .vertical)
        if transactionType != .balanceAdjustment {
          DatePicker("时间", selection: $createdAt, displayedComponents: [.date, .hourAndMinute])
        } else {
          LabeledContent("核对时间", value: createdAt.formatted(date: .abbreviated, time: .shortened))
        }
      }
    }
    .persistenceAlert(error: $saveError)
    .navigationTitle("编辑账单")
    .interactiveDismissDisabled(hasDraft)
    .confirmationDialog("放弃未保存的修改？", isPresented: $confirmingDiscard, titleVisibility: .visible) {
      Button("放弃", role: .destructive) { dismiss() }
      Button("继续编辑") { confirmingDiscard = false }
    }
    .onAppear { router.editorOpened() }
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button("取消") {
          if hasDraft { confirmingDiscard = true } else { dismiss() }
        }
      }
      ToolbarItem(placement: .confirmationAction) {
        Button("保存") {
          save()
        }
        .disabled(isSaving)
      }
    }
  }

  private func save() {
    guard !isSaving else { return }
    isSaving = true
    defer { isSaving = false }
    do {
      if transactionType == .balanceAdjustment {
        try BillService(modelContext: modelContext).updateNote(bill, note: note)
        dismiss()
        return
      }
      let unchangedAmount = amountText == MoneyFormatter.editableString(for: bill.amount)
      guard let amount = unchangedAmount ? bill.amount : MoneyParser.decimal(from: amountText),
        amount > 0
      else {
        showingAmountError = true
        return
      }
      try BillService(modelContext: modelContext).updateBill(
        bill,
        amount: amount,
        category: selectedCategory,
        transactionType: transactionType,
        incomeCategory: selectedIncomeCategory,
        merchant: merchant.nilIfBlank,
        note: note.nilIfBlank,
        createdAt: createdAt
      )
      dismiss()
    } catch { saveError = error.localizedDescription }
  }
}
