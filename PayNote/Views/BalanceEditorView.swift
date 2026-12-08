import SwiftData
import SwiftUI

struct BalanceEditorView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var modelContext
  @FocusState private var amountFocused: Bool

  @Query private var settingsList: [AccountBalanceSettings]
  @State private var amountText = ""
  @State private var showingError = false
  @State private var saveError: String?
  @State private var note = ""
  @State private var initialAmountText = ""
  @State private var confirmingDiscard = false
  @State private var isSaving = false

  private var existingSettings: AccountBalanceSettings? {
    settingsList.first
  }

  var body: some View {
    Form {
      Section("当前总资产") {
        TextField("0.00", text: $amountText)
          .keyboardType(.decimalPad)
          .focused($amountFocused)
          .font(.title2.weight(.semibold))

        if showingError {
          Text("请输入有效金额")
            .foregroundStyle(.red)
        }
      }

      Section {
        TextField("核对备注", text: $note)
        Text("保存后，这个金额会被视为你此刻真实拥有的总资产。旧账单不会被追溯扣减。")
          .foregroundStyle(.secondary)
      }
    }
    .navigationTitle("编辑总资产")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button("取消") {
          if amountText != initialAmountText || !note.isEmpty {
            confirmingDiscard = true
          } else {
            dismiss()
          }
        }
      }
      ToolbarItem(placement: .confirmationAction) {
        Button("保存") {
          save()
        }
        .disabled(isSaving)
      }
      ToolbarItemGroup(placement: .keyboard) {
        Spacer()
        Button("完成") {
          amountFocused = false
        }
      }
    }
    .onAppear {
      if amountText.isEmpty, let settings = existingSettings, settings.hasConfiguredBalance {
        amountText = MoneyFormatter.editableString(for: settings.currentBalance)
      }
      amountFocused = true
      initialAmountText = amountText
    }
    .persistenceAlert(error: $saveError)
    .interactiveDismissDisabled(amountText != initialAmountText || !note.isEmpty)
    .confirmationDialog("放弃未保存的资产核对？", isPresented: $confirmingDiscard, titleVisibility: .visible) {
      Button("放弃", role: .destructive) { dismiss() }
      Button("继续编辑") { confirmingDiscard = false }
    }
  }

  private func save() {
    guard !isSaving else { return }
    guard let amount = MoneyParser.decimal(from: amountText), amount >= 0 else {
      showingError = true
      return
    }
    isSaving = true
    defer { isSaving = false }
    do {
      try BalanceService(modelContext: modelContext).setCurrentBalanceWithAdjustmentRecord(
        amount, note: note)
      dismiss()
    } catch { saveError = error.localizedDescription }
  }
}
