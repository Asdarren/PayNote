import Foundation

enum MoneyFormatter {
  static let currency: NumberFormatter = {
    let formatter = NumberFormatter()
    formatter.numberStyle = .currency
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.maximumFractionDigits = 2
    return formatter
  }()

  static let decimal: NumberFormatter = {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.maximumFractionDigits = 2
    formatter.minimumFractionDigits = 0
    return formatter
  }()

  static func currencyString(for amount: Decimal) -> String {
    currency.string(from: amount as NSDecimalNumber) ?? "¥0"
  }

  static func editableString(for amount: Decimal) -> String {
    NSDecimalNumber(decimal: amount).stringValue
  }

  static func signedCurrencyString(for amount: Decimal) -> String {
    if amount == 0 {
      return currencyString(for: amount)
    }
    let absoluteAmount = amount < 0 ? -amount : amount
    let prefix = amount > 0 ? "+" : "-"
    return prefix + currencyString(for: absoluteAmount)
  }

  static func transactionCurrencyString(for bill: Bill) -> String {
    switch bill.transactionType {
    case .expense:
      return "-" + currencyString(for: bill.amount)
    case .income:
      return "+" + currencyString(for: bill.amount)
    case .balanceAdjustment:
      if let adjustedBalance = bill.adjustedBalance {
        return "调整后 " + currencyString(for: adjustedBalance)
      }
      return currencyString(for: bill.amount)
    }
  }
}

extension Decimal {
  var doubleValue: Double {
    NSDecimalNumber(decimal: self).doubleValue
  }
}

enum MoneyParser {
  static func decimal(from text: String) -> Decimal? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let pattern = "^[+-]?(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)(?:\\.[0-9]{1,2})?$"
    guard text.range(of: pattern, options: .regularExpression) != nil,
      text.filter({ $0.isNumber }).count <= 38
    else { return nil }
    return exactDecimal(from: text.replacingOccurrences(of: ",", with: ""))
  }

  static func exactDecimal(from text: String) -> Decimal? {
    guard text.count <= 512,
      text.range(of: "^[+-]?[0-9]+(?:\\.[0-9]+)?$", options: .regularExpression) != nil,
      let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")),
      !value.isNaN,
      canonical(text) == canonical(MoneyFormatter.editableString(for: value))
    else { return nil }
    return value
  }

  private static func canonical(_ text: String) -> String {
    let negative = text.first == "-"
    let unsigned = text.first == "+" || negative ? String(text.dropFirst()) : text
    let parts = unsigned.split(separator: ".", omittingEmptySubsequences: false)
    let integer = String(parts[0].drop(while: { $0 == "0" }))
    var fraction = parts.count > 1 ? String(parts[1]) : ""
    while fraction.last == "0" { fraction.removeLast() }
    let zero = integer.isEmpty && fraction.isEmpty
    return (negative && !zero ? "-" : "") + (integer.isEmpty ? "0" : integer)
      + (fraction.isEmpty ? "" : "." + fraction)
  }
}

enum BillTextFormatter {
  static func title(for bill: Bill) -> String {
    joined([bill.transactionCategory.displayName, bill.note?.nilIfBlank])
  }

  static func subtitle(for bill: Bill) -> String {
    if bill.transactionType == .balanceAdjustment,
      let previousBalance = bill.previousBalance,
      let adjustedBalance = bill.adjustedBalance
    {
      let difference = adjustedBalance - previousBalance
      return joined([
        "\(MoneyFormatter.currencyString(for: previousBalance)) → \(MoneyFormatter.currencyString(for: adjustedBalance))",
        "差额 \(MoneyFormatter.signedCurrencyString(for: difference))",
        bill.createdAt.formatted(date: .abbreviated, time: .shortened),
      ])
    }

    return joined([
      bill.merchant?.nilIfBlank,
      bill.createdAt.formatted(date: .abbreviated, time: .shortened),
      bill.source.title,
    ])
  }

  static func joined(_ parts: [String?]) -> String {
    parts.compactMap { $0?.nilIfBlank }.joined(separator: " · ")
  }
}
