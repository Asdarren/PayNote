import SwiftData
import SwiftUI

struct BudgetEditorView: View {
  @Environment(\.modelContext) private var modelContext
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject private var router: AppRouter
  @Query private var rules: [BudgetRule]
  @Query private var overrides: [MonthlyBudget]
  @Query private var bills: [Bill]
  @State private var editingCommon = true
  @State private var month = Date()
  @State private var amountText = ""
  @State private var initialText = ""
  @State private var saveError: String?
  @State private var confirmingDiscard = false
  @State private var confirmingRemoval = false
  @State private var pendingScope: Bool?
  @State private var pendingStep: Int?

  private var displayedMonth: Date { editingCommon ? .now : month }
  private var spent: Decimal {
    bills.filter {
      $0.transactionType == .expense
        && Calendar.current.isDate($0.createdAt, equalTo: displayedMonth, toGranularity: .month)
    }.reduce(0) { $0 + $1.amount }
  }

  var body: some View {
    Form {
      Section {
        Picker(
          "预算范围",
          selection: Binding(
            get: { editingCommon },
            set: { value in
              if amountText != initialText {
                pendingScope = value
                confirmingDiscard = true
              } else {
                editingCommon = value
              }
            })
        ) {
          Text("常用额度").tag(true)
          Text("单月调整").tag(false)
        }.pickerStyle(.segmented)
        if !editingCommon {
          HStack {
            Button {
              moveMonth(-1)
            } label: {
              Image(systemName: "chevron.left")
            }.accessibilityLabel("上个月")
            Spacer()
            Text(month.formatted(.dateTime.year().month(.wide)))
            Spacer()
            Button {
              moveMonth(1)
            } label: {
              Image(systemName: "chevron.right")
            }.accessibilityLabel("下个月")
          }.buttonStyle(.bordered)
        }
        TextField("预算金额", text: $amountText).keyboardType(.decimalPad).accessibilityIdentifier(
          "budget.amount")
        Button(editingCommon ? "停用常用预算" : "移除单月设置", role: .destructive) { confirmingRemoval = true }
      } footer: {
        Text(editingCommon ? "从本月起生效，历史月份保留原额度。" : "单月额度优先于常用额度。移除后使用当月常用额度。")
      }
      Section(displayedMonth.formatted(.dateTime.year().month(.wide))) {
        if let amount = BudgetService.amount(
          for: displayedMonth, rules: rules, overrides: overrides)
        {
          BudgetProgressView(budget: amount, spent: spent)
        } else {
          LabeledContent("预算", value: "尚未设置")
        }
      }
    }
    .navigationTitle("月预算")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button("取消") {
          pendingScope = nil
          pendingStep = nil
          if amountText != initialText { confirmingDiscard = true } else { dismiss() }
        }
      }
      ToolbarItem(placement: .confirmationAction) { Button("保存") { save() } }
      ToolbarItemGroup(placement: .keyboard) {
        Spacer()
        Button("完成") {
          UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
      }
    }
    .onAppear {
      router.editorOpened()
      load()
    }
    .onChange(of: editingCommon) { _, _ in load() }
    .interactiveDismissDisabled(amountText != initialText)
    .confirmationDialog("放弃未保存的预算？", isPresented: $confirmingDiscard, titleVisibility: .visible) {
      Button("放弃", role: .destructive) {
        if let scope = pendingScope {
          pendingScope = nil
          editingCommon = scope
          load()
        } else if let step = pendingStep {
          pendingStep = nil
          changeMonth(step)
        } else {
          dismiss()
        }
      }
      Button("继续编辑") {
        confirmingDiscard = false
        pendingScope = nil
        pendingStep = nil
      }
    }
    .confirmationDialog(
      editingCommon ? "从本月起停用常用预算？" : "移除这个月的单独预算？", isPresented: $confirmingRemoval,
      titleVisibility: .visible
    ) {
      Button("确认", role: .destructive) { save(removing: true) }
      Button("取消", role: .cancel) {}
    }
    .persistenceAlert(error: $saveError)
  }

  private func moveMonth(_ step: Int) {
    if amountText != initialText {
      pendingStep = step
      confirmingDiscard = true
    } else {
      changeMonth(step)
    }
  }
  private func changeMonth(_ step: Int) {
    month = Calendar.current.date(byAdding: .month, value: step, to: month) ?? month
    load()
  }
  private func load() {
    let key = BudgetService.monthKey(for: .now)
    let common = rules.filter { $0.effectiveMonth <= key }.max {
      $0.effectiveMonth < $1.effectiveMonth
    }?.amount
    let amount =
      editingCommon ? common : BudgetService.amount(for: month, rules: rules, overrides: overrides)
    amountText = amount.map(MoneyFormatter.editableString) ?? ""
    initialText = amountText
  }
  private func save(removing: Bool = false) {
    let amount = removing ? nil : MoneyParser.decimal(from: amountText)
    guard removing || (amount != nil && amount! > 0) else {
      saveError = "请输入大于 0 的预算，最多两位小数。"
      return
    }
    do {
      let service = BudgetService(modelContext: modelContext)
      if editingCommon {
        try service.setCommonAmount(amount)
      } else {
        try service.setMonthAmount(amount, for: month)
      }
      dismiss()
    } catch { saveError = error.localizedDescription }
  }
}

struct BudgetProgressView: View {
  let budget: Decimal
  let spent: Decimal
  private var remaining: Decimal { budget - spent }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(remaining >= 0 ? "预算剩余" : "超出预算").foregroundStyle(.secondary)
        Spacer()
        Text(MoneyFormatter.currencyString(for: abs(remaining)))
          .font(.headline).monospacedDigit().foregroundStyle(
            remaining >= 0 ? Color.primary : Color.red
          )
          .lineLimit(1).minimumScaleFactor(0.6)
      }
      ProgressView(value: min(1, max(0, (spent / budget).doubleValue)))
        .tint(remaining < 0 ? .red : .blue)
        .accessibilityLabel("预算已用")
        .accessibilityValue(
          "\(MoneyFormatter.currencyString(for: spent))，额度 \(MoneyFormatter.currencyString(for: budget))"
        )
      Text(
        "已用 \(MoneyFormatter.currencyString(for: spent)) / \(MoneyFormatter.currencyString(for: budget))"
      )
      .font(.caption).foregroundStyle(.secondary)
    }.padding(.vertical, 8)
  }
}
