import Foundation
import SwiftData

@Model
final class BudgetRule {
  @Attribute(.unique) var id: UUID
  @Attribute(.unique) var effectiveMonth: String
  var amount: Decimal?

  init(id: UUID = UUID(), effectiveMonth: String, amount: Decimal?) {
    self.id = id
    self.effectiveMonth = effectiveMonth
    self.amount = amount
  }
}

@Model
final class MonthlyBudget {
  @Attribute(.unique) var id: UUID
  @Attribute(.unique) var monthKey: String
  var amount: Decimal

  init(id: UUID = UUID(), monthKey: String, amount: Decimal) {
    self.id = id
    self.monthKey = monthKey
    self.amount = amount
  }
}

@MainActor
struct BudgetService {
  let modelContext: ModelContext
  var saveAction: (ModelContext) throws -> Void = { try $0.save() }

  static func monthKey(for date: Date, calendar: Calendar = .current) -> String {
    let parts = calendar.dateComponents([.year, .month], from: date)
    return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 1)
  }

  static func amount(
    for date: Date, rules: [BudgetRule], overrides: [MonthlyBudget], calendar: Calendar = .current
  ) -> Decimal? {
    let key = monthKey(for: date, calendar: calendar)
    if let override = overrides.first(where: { $0.monthKey == key }) { return override.amount }
    return rules.filter { $0.effectiveMonth <= key }.max { $0.effectiveMonth < $1.effectiveMonth }?
      .amount
  }

  func setCommonAmount(_ amount: Decimal?, on date: Date = .now) throws {
    if let amount,
      amount <= 0 || MoneyParser.decimal(from: MoneyFormatter.editableString(for: amount)) != amount
    {
      throw PersistenceError.invalidAmount
    }
    let key = Self.monthKey(for: date)
    let existing = try modelContext.fetch(FetchDescriptor<BudgetRule>()).first {
      $0.effectiveMonth == key
    }
    let oldAmount = existing?.amount
    try PersistenceWriter.perform(
      in: modelContext, save: saveAction, revert: { existing?.amount = oldAmount }
    ) {
      if let existing {
        existing.amount = amount
      } else {
        modelContext.insert(BudgetRule(effectiveMonth: key, amount: amount))
      }
    }
  }

  func setMonthAmount(_ amount: Decimal?, for date: Date) throws {
    if let amount,
      amount <= 0 || MoneyParser.decimal(from: MoneyFormatter.editableString(for: amount)) != amount
    {
      throw PersistenceError.invalidAmount
    }
    let key = Self.monthKey(for: date)
    let existing = try modelContext.fetch(FetchDescriptor<MonthlyBudget>()).first {
      $0.monthKey == key
    }
    let oldAmount = existing?.amount
    try PersistenceWriter.perform(
      in: modelContext, save: saveAction,
      revert: { if let oldAmount { existing?.amount = oldAmount } }
    ) {
      if let amount {
        if let existing {
          existing.amount = amount
        } else {
          modelContext.insert(MonthlyBudget(monthKey: key, amount: amount))
        }
      } else if let existing {
        modelContext.delete(existing)
      }
    }
  }
}
