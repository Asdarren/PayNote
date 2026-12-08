import SwiftUI

enum TransactionType: String, Codable, CaseIterable, Identifiable {
    case expense
    case income
    case balanceAdjustment

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .expense: "支出"
        case .income: "收入"
        case .balanceAdjustment: "余额调整"
        }
    }
}

enum BillCategory: String, Codable, CaseIterable, Identifiable {
    case food
    case transport
    case shopping
    case entertainment
    case medical
    case education
    case housing
    case other

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .food: "餐饮"
        case .transport: "交通"
        case .shopping: "购物"
        case .entertainment: "娱乐"
        case .medical: "医疗"
        case .education: "学习"
        case .housing: "住房"
        case .other: "其他"
        }
    }

    var title: String { displayName }

    var iconName: String {
        switch self {
        case .food: "fork.knife"
        case .transport: "bus"
        case .shopping: "bag"
        case .entertainment: "gamecontroller"
        case .medical: "cross.case"
        case .education: "book"
        case .housing: "house"
        case .other: "ellipsis.circle"
        }
    }

    var symbolName: String { iconName }

    var color: Color {
        switch self {
        case .food: .orange
        case .transport: .blue
        case .shopping: .green
        case .entertainment: .purple
        case .medical: .red
        case .education: .cyan
        case .housing: .indigo
        case .other: .gray
        }
    }

    var chartColor: Color { color }
}

enum IncomeCategory: String, Codable, CaseIterable, Identifiable {
    case salary
    case bonus
    case freelance
    case investment
    case refund
    case gift
    case transferIn
    case other

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .salary: "工资"
        case .bonus: "奖金"
        case .freelance: "兼职"
        case .investment: "投资收益"
        case .refund: "退款"
        case .gift: "红包 / 赠与"
        case .transferIn: "转入"
        case .other: "其他收入"
        }
    }

    var iconName: String {
        switch self {
        case .salary: "banknote"
        case .bonus: "star.circle"
        case .freelance: "briefcase"
        case .investment: "chart.line.uptrend.xyaxis"
        case .refund: "arrow.uturn.backward.circle"
        case .gift: "gift"
        case .transferIn: "arrow.down.to.line.compact"
        case .other: "ellipsis.circle"
        }
    }

    var color: Color {
        switch self {
        case .salary: .green
        case .bonus: Color(red: 0.70, green: 0.47, blue: 0.02)
        case .freelance: .cyan
        case .investment: .purple
        case .refund: .blue
        case .gift: .pink
        case .transferIn: .indigo
        case .other: .gray
        }
    }

    var chartColor: Color { color }
}

enum TransactionCategory: Hashable {
    case expense(BillCategory)
    case income(IncomeCategory)
    case balanceAdjustment

    var displayName: String {
        switch self {
        case let .expense(category): category.displayName
        case let .income(category): category.displayName
        case .balanceAdjustment: "余额调整"
        }
    }

    var iconName: String {
        switch self {
        case let .expense(category): category.iconName
        case let .income(category): category.iconName
        case .balanceAdjustment: "arrow.triangle.2.circlepath"
        }
    }

    var color: Color {
        switch self {
        case let .expense(category): category.color
        case let .income(category): category.color
        case .balanceAdjustment: .orange
        }
    }
}
