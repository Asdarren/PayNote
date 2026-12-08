import Foundation
import SwiftData

@testable import PayNote

// Frozen schemas produce temporary disk stores; they never open the user's store.
enum BeforeIncomeSchema: VersionedSchema {
  static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
  static var models: [any PersistentModel.Type] { [Bill.self, AccountBalanceSettings.self] }

  @Model final class Bill {
    @Attribute(.unique) var id: UUID
    var amount: Decimal
    var category: BillCategory
    var merchant: String?
    var note: String?
    var createdAt: Date
    var source: BillSource
    var affectsBalance: Bool = false

    init(id: UUID, amount: Decimal) {
      self.id = id
      self.amount = amount
      category = .shopping
      merchant = "历史商家"
      note = "旧版备注"
      createdAt = Date(timeIntervalSince1970: 1_750_000_000)
      source = .backTap
    }
  }

  @Model final class AccountBalanceSettings {
    @Attribute(.unique) var id: UUID
    var currentBalance: Decimal
    var lastConfirmedBalance: Decimal
    var lastConfirmedDate: Date?
    var monthlyReminderEnabled: Bool
    var reminderDay: Int
    var updatedAt: Date
    var hasConfiguredBalance: Bool
    var balanceTrackingStartDate: Date?
    var lastBalancePromptMonth: String?

    init() {
      id = UUID()
      currentBalance = 777
      lastConfirmedBalance = 777
      lastConfirmedDate = .now
      monthlyReminderEnabled = false
      reminderDay = 1
      updatedAt = .now
      hasConfiguredBalance = true
      balanceTrackingStartDate = .now
    }
  }
}

enum BeforeBudgetSchema: VersionedSchema {
  static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }
  static var models: [any PersistentModel.Type] {
    [Bill.self, BeforeIncomeSchema.AccountBalanceSettings.self]
  }

  @Model final class Bill {
    @Attribute(.unique) var id: UUID
    var amount: Decimal
    var category: BillCategory
    var transactionTypeRawValue: String = TransactionType.expense.rawValue
    var incomeCategoryRawValue: String = IncomeCategory.other.rawValue
    var merchant: String?
    var note: String?
    var createdAt: Date
    var source: BillSource
    var affectsBalance: Bool = false
    var previousBalance: Decimal?
    var adjustedBalance: Decimal?
    var relatedBillID: UUID?

    init(id: UUID, amount: Decimal) {
      self.id = id
      self.amount = amount
      category = .other
      transactionTypeRawValue = TransactionType.income.rawValue
      incomeCategoryRawValue = IncomeCategory.salary.rawValue
      note = "旧收入"
      createdAt = .now
      source = .manual
      affectsBalance = true
    }
  }
}
