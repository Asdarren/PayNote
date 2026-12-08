import Foundation
import SwiftData

@MainActor
struct BillService {
  let modelContext: ModelContext
  var saveAction: (ModelContext) throws -> Void = { try $0.save() }

  private var balanceService: BalanceService {
    BalanceService(modelContext: modelContext)
  }

  @discardableResult
  func createBill(
    amount: Decimal,
    category: BillCategory,
    transactionType: TransactionType = .expense,
    incomeCategory: IncomeCategory = .other,
    merchant: String?,
    note: String?,
    createdAt: Date,
    source: BillSource
  ) throws -> Bill {
    guard transactionType != .balanceAdjustment, amount > 0,
      MoneyParser.decimal(from: MoneyFormatter.editableString(for: amount)) == amount
    else { throw PersistenceError.invalidAmount }
    let settings = try balanceService.settings(createIfNeeded: false)
    let affectsBalance = settings?.hasConfiguredBalance == true
    let bill = Bill(
      amount: amount,
      category: category,
      transactionType: transactionType,
      incomeCategory: incomeCategory,
      merchant: merchant?.nilIfBlank,
      note: note?.nilIfBlank,
      createdAt: createdAt,
      source: source,
      affectsBalance: affectsBalance
    )
    return try persist {
      modelContext.insert(bill)
      try balanceService.adjustForCreatedBill(bill)
      return bill
    }
  }

  func updateBill(
    _ bill: Bill,
    amount: Decimal,
    category: BillCategory,
    transactionType: TransactionType,
    incomeCategory: IncomeCategory,
    merchant: String?,
    note: String?,
    createdAt: Date
  ) throws {
    guard bill.transactionType != .balanceAdjustment, transactionType != .balanceAdjustment else {
      throw PersistenceError.adjustmentIsReadOnly
    }
    let oldAmount = bill.amount
    let oldType = bill.transactionType
    let oldCategory = bill.category
    let oldIncomeCategory = bill.incomeCategory
    let oldMerchant = bill.merchant
    let oldNote = bill.note
    let oldDate = bill.createdAt
    guard amount > 0, !amount.isNaN,
      amount == oldAmount
        || MoneyParser.decimal(from: MoneyFormatter.editableString(for: amount)) == amount
    else { throw PersistenceError.invalidAmount }
    try persist(revert: {
      bill.amount = oldAmount
      bill.transactionType = oldType
      bill.category = oldCategory
      bill.incomeCategory = oldIncomeCategory
      bill.merchant = oldMerchant
      bill.note = oldNote
      bill.createdAt = oldDate
    }) {
      bill.amount = amount
      bill.category = category
      bill.transactionType = transactionType
      bill.incomeCategory = incomeCategory
      bill.merchant = merchant?.nilIfBlank
      bill.note = note?.nilIfBlank
      bill.createdAt = createdAt
      try balanceService.adjustForUpdatedBill(
        oldType: oldType, oldAmount: oldAmount, newType: transactionType, newAmount: amount,
        bill: bill)
    }
  }

  func updateNote(_ bill: Bill, note: String?) throws {
    let oldNote = bill.note
    try persist(revert: { bill.note = oldNote }) { bill.note = note?.nilIfBlank }
  }

  func deleteBill(_ bill: Bill) throws {
    try persist {
      try balanceService.adjustForDeletedBill(bill)
      modelContext.delete(bill)
    }
  }

  private func persist<T>(revert: () -> Void = {}, _ change: () throws -> T) throws -> T {
    let settings = try balanceService.settings(createIfNeeded: false)
    let oldBalance = settings?.currentBalance
    let oldUpdatedAt = settings?.updatedAt
    return try PersistenceWriter.perform(
      in: modelContext, save: saveAction,
      revert: {
        revert()
        if let oldBalance { settings?.currentBalance = oldBalance }
        if let oldUpdatedAt { settings?.updatedAt = oldUpdatedAt }
      }, change: change)
  }
}

enum PersistenceError: LocalizedError {
  case invalidAmount
  case adjustmentIsReadOnly

  var errorDescription: String? {
    switch self {
    case .invalidAmount: "请输入有效金额，最多两位小数。"
    case .adjustmentIsReadOnly: "资产核对记录只能修改备注。"
    }
  }
}

@MainActor
enum PersistenceWriter {
  static func perform<T>(
    in context: ModelContext, save: (ModelContext) throws -> Void = { try $0.save() },
    revert: () -> Void = {}, change: () throws -> T
  ) throws -> T {
    do {
      context.processPendingChanges()
      let value = try change()
      context.processPendingChanges()
      try save(context)
      return value
    } catch {
      // Restore view-held model snapshots before SwiftData clears its change cache.
      revert()
      context.processPendingChanges()
      context.rollback()
      throw error
    }
  }
}

extension String {
  var nilIfBlank: String? {
    let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}
