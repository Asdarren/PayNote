import Foundation
import SwiftData

enum BillSource: String, Codable, CaseIterable {
    case manual
    case backTap
    case shortcut
    case siri
    case screenshot

    var title: String {
        switch self {
        case .manual: "手动"
        case .backTap: "轻点背面"
        case .shortcut: "快捷指令"
        case .siri: "Siri"
        case .screenshot: "截图"
        }
    }
}

@Model
final class Bill {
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

    var transactionType: TransactionType {
        get { TransactionType(rawValue: transactionTypeRawValue) ?? .expense }
        set { transactionTypeRawValue = newValue.rawValue }
    }

    var incomeCategory: IncomeCategory {
        get { IncomeCategory(rawValue: incomeCategoryRawValue) ?? .other }
        set { incomeCategoryRawValue = newValue.rawValue }
    }

    var transactionCategory: TransactionCategory {
        switch transactionType {
        case .expense:
            .expense(category)
        case .income:
            .income(incomeCategory)
        case .balanceAdjustment:
            .balanceAdjustment
        }
    }

    init(
        id: UUID = UUID(),
        amount: Decimal,
        category: BillCategory,
        transactionType: TransactionType = .expense,
        incomeCategory: IncomeCategory = .other,
        merchant: String? = nil,
        note: String? = nil,
        createdAt: Date = .now,
        source: BillSource,
        affectsBalance: Bool = false,
        previousBalance: Decimal? = nil,
        adjustedBalance: Decimal? = nil,
        relatedBillID: UUID? = nil
    ) {
        self.id = id
        self.amount = amount
        self.category = category
        self.transactionTypeRawValue = transactionType.rawValue
        self.incomeCategoryRawValue = incomeCategory.rawValue
        self.merchant = merchant
        self.note = note
        self.createdAt = createdAt
        self.source = source
        self.affectsBalance = affectsBalance
        self.previousBalance = previousBalance
        self.adjustedBalance = adjustedBalance
        self.relatedBillID = relatedBillID
    }
}
