import Foundation
import SwiftData

@MainActor
struct BalanceService {
  let modelContext: ModelContext
  var saveAction: (ModelContext) throws -> Void = { try $0.save() }

  func settings(createIfNeeded: Bool = true) throws -> AccountBalanceSettings? {
    var descriptor = FetchDescriptor<AccountBalanceSettings>()
    descriptor.fetchLimit = 1

    if let existing = try modelContext.fetch(descriptor).first {
      return existing
    }

    guard createIfNeeded else { return nil }
    let settings = AccountBalanceSettings()
    modelContext.insert(settings)
    return settings
  }

  private func setCurrentBalance(_ amount: Decimal) throws {
    guard let settings = try settings() else { return }
    settings.currentBalance = amount
    settings.lastConfirmedBalance = amount
    settings.lastConfirmedDate = .now
    settings.updatedAt = .now
    if settings.hasConfiguredBalance == false {
      settings.balanceTrackingStartDate = .now
    }
    settings.hasConfiguredBalance = true
  }

  @discardableResult
  func setCurrentBalanceWithAdjustmentRecord(
    _ amount: Decimal, note: String? = nil, source: BillSource = .manual
  ) throws -> Bill? {
    guard amount >= 0,
      MoneyParser.decimal(from: MoneyFormatter.editableString(for: amount)) == amount
    else { throw PersistenceError.invalidAmount }
    let existing = try settings(createIfNeeded: false)
    let oldBalance = existing?.currentBalance
    let oldConfirmed = existing?.lastConfirmedBalance
    let oldConfirmedDate = existing?.lastConfirmedDate
    let oldUpdatedAt = existing?.updatedAt
    let oldConfigured = existing?.hasConfiguredBalance
    let oldTrackingDate = existing?.balanceTrackingStartDate
    return try PersistenceWriter.perform(
      in: modelContext, save: saveAction,
      revert: {
        if let oldBalance { existing?.currentBalance = oldBalance }
        if let oldConfirmed { existing?.lastConfirmedBalance = oldConfirmed }
        existing?.lastConfirmedDate = oldConfirmedDate
        if let oldUpdatedAt { existing?.updatedAt = oldUpdatedAt }
        if let oldConfigured { existing?.hasConfiguredBalance = oldConfigured }
        existing?.balanceTrackingStartDate = oldTrackingDate
      }
    ) {
      guard let settings = try settings() else { return nil }
      let previousBalance: Decimal? = settings.hasConfiguredBalance ? settings.currentBalance : nil
      let difference = previousBalance.map { amount - $0 } ?? 0
      let bill = Bill(
        amount: abs(difference),
        category: .other,
        transactionType: .balanceAdjustment,
        merchant: nil,
        note: note?.nilIfBlank ?? (previousBalance == nil ? "首次设置" : nil),
        createdAt: .now,
        source: source,
        affectsBalance: false,
        previousBalance: previousBalance,
        adjustedBalance: amount
      )
      modelContext.insert(bill)
      try setCurrentBalance(amount)
      return bill
    }
  }

  func adjustForCreatedBill(_ bill: Bill) throws {
    guard bill.affectsBalance, let settings = try settings(createIfNeeded: false),
      settings.hasConfiguredBalance
    else { return }
    settings.currentBalance += signedBalanceEffect(type: bill.transactionType, amount: bill.amount)
    settings.updatedAt = .now
  }

  func adjustForUpdatedBill(
    oldType: TransactionType, oldAmount: Decimal, newType: TransactionType, newAmount: Decimal,
    bill: Bill
  ) throws {
    guard bill.affectsBalance, let settings = try settings(createIfNeeded: false),
      settings.hasConfiguredBalance
    else { return }
    let oldEffect = signedBalanceEffect(type: oldType, amount: oldAmount)
    let newEffect = signedBalanceEffect(type: newType, amount: newAmount)
    settings.currentBalance -= oldEffect
    settings.currentBalance += newEffect
    settings.updatedAt = .now
  }

  func adjustForDeletedBill(_ bill: Bill) throws {
    guard bill.affectsBalance, let settings = try settings(createIfNeeded: false),
      settings.hasConfiguredBalance
    else { return }
    settings.currentBalance -= signedBalanceEffect(type: bill.transactionType, amount: bill.amount)
    settings.updatedAt = .now
  }

  func signedBalanceEffect(type: TransactionType, amount: Decimal) -> Decimal {
    switch type {
    case .expense:
      return -amount
    case .income:
      return amount
    case .balanceAdjustment:
      return 0
    }
  }

  func shouldShowMonthlyPrompt(on date: Date = .now) throws -> Bool {
    guard let settings = try settings(createIfNeeded: false), settings.hasConfiguredBalance,
      settings.monthlyReminderEnabled
    else { return false }
    let calendar = Calendar.current
    guard calendar.component(.day, from: date) == settings.reminderDay else { return false }
    let key = Self.monthKey(for: date)
    return settings.lastBalancePromptMonth != key
      && (settings.lastConfirmedDate.map { Self.monthKey(for: $0) != key } ?? true)
  }

  func markMonthlyPromptShown(on date: Date = .now) throws {
    let existing = try settings(createIfNeeded: false)
    let oldMonth = existing?.lastBalancePromptMonth
    try PersistenceWriter.perform(
      in: modelContext, save: saveAction, revert: { existing?.lastBalancePromptMonth = oldMonth }
    ) {
      guard let settings = try settings() else { return }
      settings.lastBalancePromptMonth = Self.monthKey(for: date)
    }
  }

  func setMonthlyReminderEnabled(_ enabled: Bool) throws {
    let existing = try settings(createIfNeeded: false)
    let oldEnabled = existing?.monthlyReminderEnabled
    let oldUpdatedAt = existing?.updatedAt
    try PersistenceWriter.perform(
      in: modelContext, save: saveAction,
      revert: {
        if let oldEnabled { existing?.monthlyReminderEnabled = oldEnabled }
        if let oldUpdatedAt { existing?.updatedAt = oldUpdatedAt }
      }
    ) {
      guard let settings = try settings() else { return }
      settings.monthlyReminderEnabled = enabled
      settings.updatedAt = .now
    }
  }

  private static func monthKey(for date: Date) -> String {
    let comps = Calendar.current.dateComponents([.year, .month], from: date)
    return "\(comps.year ?? 0)-\(comps.month ?? 0)"
  }
}
