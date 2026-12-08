import SwiftUI

struct BillRowView: View {
  let bill: Bill
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: bill.transactionCategory.iconName)
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: 38, height: 38)
        .background(
          bill.transactionCategory.color, in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: 4) {
        Text(BillTextFormatter.title(for: bill))
          .font(.headline)
          .lineLimit(1)
          .truncationMode(.tail)
        Text(BillTextFormatter.subtitle(for: bill))
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .truncationMode(.tail)
        if dynamicTypeSize.isAccessibilitySize { amount }
      }.frame(maxWidth: .infinity, alignment: .leading)

      Spacer()

      if !dynamicTypeSize.isAccessibilitySize {
        amount.frame(maxWidth: 150, alignment: .trailing).layoutPriority(1)
      }
    }
    .accessibilityElement(children: .combine)
  }

  private var amount: some View {
    VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
      if bill.transactionType == .balanceAdjustment {
        Text("调整后").font(.caption2).foregroundStyle(.secondary)
      }
      Text(
        bill.transactionType == .balanceAdjustment
          ? MoneyFormatter.currencyString(for: bill.adjustedBalance ?? bill.amount)
          : MoneyFormatter.transactionCurrencyString(for: bill)
      )
      .font(.headline).monospacedDigit()
      .foregroundStyle(amountColor).lineLimit(1).minimumScaleFactor(0.4)
    }
  }

  private var amountColor: Color {
    switch bill.transactionType {
    case .expense: .red
    case .income: .green
    case .balanceAdjustment: .orange
    }
  }
}

extension View {
  func persistenceAlert(error: Binding<String?>) -> some View {
    alert(
      "操作未完成",
      isPresented: Binding(
        get: { error.wrappedValue != nil },
        set: { if !$0 { error.wrappedValue = nil } }
      )
    ) {
      Button("知道了", role: .cancel) { error.wrappedValue = nil }
    } message: {
      Text(error.wrappedValue ?? "请稍后重试。")
    }
  }
}
