import SwiftData
import SwiftUI

struct NoteEditorView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var modelContext
  @EnvironmentObject private var router: AppRouter
  @Bindable var bill: Bill

  @State private var noteText: String
  @State private var saveError: String?
  @State private var confirmingDiscard = false

  init(bill: Bill) {
    self.bill = bill
    _noteText = State(initialValue: bill.note ?? "")
  }

  var body: some View {
    Form {
      Section("账单") {
        LabeledContent("分类", value: bill.transactionCategory.displayName)
        LabeledContent("金额", value: MoneyFormatter.transactionCurrencyString(for: bill))
        if let merchant = bill.merchant, merchant.isEmpty == false {
          LabeledContent(bill.transactionType == .income ? "来源" : "商家", value: merchant)
        }
      }

      Section("备注") {
        TextField("输入备注", text: $noteText, axis: .vertical)
          .lineLimit(4, reservesSpace: true)
      }
    }
    .navigationTitle(bill.note?.nilIfBlank == nil ? "添加备注" : "修改备注")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button("取消") {
          if noteText != (bill.note ?? "") { confirmingDiscard = true } else { dismiss() }
        }
      }
      ToolbarItem(placement: .confirmationAction) {
        Button("保存") {
          do {
            try BillService(modelContext: modelContext).updateNote(bill, note: noteText)
            dismiss()
          } catch { saveError = error.localizedDescription }
        }
      }
    }
    .persistenceAlert(error: $saveError)
    .interactiveDismissDisabled(noteText != (bill.note ?? ""))
    .confirmationDialog("放弃未保存的备注？", isPresented: $confirmingDiscard, titleVisibility: .visible) {
      Button("放弃", role: .destructive) { dismiss() }
      Button("继续编辑") { confirmingDiscard = false }
    }
    .onAppear { router.editorOpened() }
  }
}
