import Foundation

struct CategoryTotal: Identifiable {
  let category: TransactionCategory
  let total: Decimal

  var id: TransactionCategory { category }
}

enum StatisticsCalculator {
  static func categoryTotals(for bills: [Bill], mode: StatisticsMode) -> [CategoryTotal] {
    switch mode {
    case .expense:
      return BillCategory.allCases.compactMap { category in
        let total =
          bills
          .filter { $0.transactionType == .expense && $0.category == category }
          .reduce(Decimal.zero) { $0 + $1.amount }
        return total > 0 ? CategoryTotal(category: .expense(category), total: total) : nil
      }.sorted { $0.total > $1.total }
    case .income:
      return IncomeCategory.allCases.compactMap { category in
        let total =
          bills
          .filter { $0.transactionType == .income && $0.incomeCategory == category }
          .reduce(Decimal.zero) { $0 + $1.amount }
        return total > 0 ? CategoryTotal(category: .income(category), total: total) : nil
      }.sorted { $0.total > $1.total }
    case .overview:
      return []
    }
  }

  static func total(for bills: [Bill], type: TransactionType) -> Decimal {
    bills
      .filter { $0.transactionType == type }
      .reduce(Decimal.zero) { $0 + $1.amount }
  }

  static func total(for bills: [Bill], mode: StatisticsMode) -> Decimal {
    switch mode {
    case .expense:
      return total(for: bills, type: .expense)
    case .income:
      return total(for: bills, type: .income)
    case .overview:
      return total(for: bills, type: .income) - total(for: bills, type: .expense)
    }
  }

  static func total(for bills: [Bill]) -> Decimal {
    total(for: bills, type: .expense)
  }

  static func filteredBills(_ bills: [Bill], start: Date, endExclusive: Date) -> [Bill] {
    bills.filter { $0.createdAt >= start && $0.createdAt < endExclusive }
  }
}

enum StatisticsPeriod {
  static func interval(
    range: StatisticsRange, anchor: Date, customStart: Date, customEnd: Date,
    calendar: Calendar = .current
  ) -> DateInterval? {
    var calendar = calendar
    calendar.firstWeekday = 2
    switch range {
    case .week: return calendar.dateInterval(of: .weekOfYear, for: anchor)
    case .month: return calendar.dateInterval(of: .month, for: anchor)
    case .year: return calendar.dateInterval(of: .year, for: anchor)
    case .custom:
      let start = calendar.startOfDay(for: customStart)
      let lastDay = calendar.startOfDay(for: customEnd)
      guard start <= lastDay, let end = calendar.date(byAdding: .day, value: 1, to: lastDay) else {
        return nil
      }
      return DateInterval(start: start, end: end)
    }
  }

  static func dayCount(_ interval: DateInterval, calendar: Calendar = .current) -> Int {
    max(1, calendar.dateComponents([.day], from: interval.start, to: interval.end).day ?? 1)
  }

  static func previous(_ interval: DateInterval, calendar: Calendar = .current) -> DateInterval {
    let start =
      calendar.date(
        byAdding: .day, value: -dayCount(interval, calendar: calendar), to: interval.start)
      ?? interval.start
    return DateInterval(start: start, end: interval.start)
  }

  static func title(_ interval: DateInterval, calendar: Calendar = .current) -> String {
    let lastDay = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
    return
      "\(interval.start.formatted(.dateTime.year().month().day())) – \(lastDay.formatted(.dateTime.year().month().day()))"
  }
}

struct TrendPoint: Identifiable {
  let date: Date
  let income: Decimal
  let expense: Decimal
  var id: Date { date }
}

extension StatisticsCalculator {
  static func trend(
    for bills: [Bill], interval: DateInterval, monthly: Bool, calendar: Calendar = .current
  ) -> [TrendPoint] {
    let component: Calendar.Component = monthly ? .month : .day
    var totals: [Date: (income: Decimal, expense: Decimal)] = [:]
    for bill in filteredBills(bills, start: interval.start, endExclusive: interval.end) {
      guard bill.transactionType != .balanceAdjustment,
        let bucket = calendar.dateInterval(of: component, for: bill.createdAt)?.start
      else { continue }
      var value = totals[bucket] ?? (0, 0)
      if bill.transactionType == .income {
        value.income += bill.amount
      } else {
        value.expense += bill.amount
      }
      totals[bucket] = value
    }
    var date = calendar.dateInterval(of: component, for: interval.start)?.start ?? interval.start
    var points: [TrendPoint] = []
    while date < interval.end {
      let value = totals[date] ?? (0, 0)
      points.append(TrendPoint(date: date, income: value.income, expense: value.expense))
      guard let next = calendar.date(byAdding: component, value: 1, to: date), next > date else {
        break
      }
      date = next
    }
    return points
  }

  static func averageExpense(
    for bills: [Bill], interval: DateInterval, calendar: Calendar = .current
  ) -> Decimal {
    total(
      for: filteredBills(bills, start: interval.start, endExclusive: interval.end), type: .expense)
      / Decimal(StatisticsPeriod.dayCount(interval, calendar: calendar))
  }
}

enum BillTypeFilter: String, CaseIterable, Identifiable {
  case all, expense, income, adjustment
  var id: String { rawValue }
  var type: TransactionType? {
    switch self {
    case .all: nil
    case .expense: .expense
    case .income: .income
    case .adjustment: .balanceAdjustment
    }
  }
  var title: String {
    switch self {
    case .all: "全部"
    case .expense: "支出"
    case .income: "收入"
    case .adjustment: "核对"
    }
  }
}

struct BillFilter {
  var type: BillTypeFilter = .all
  var category: TransactionCategory?
  var interval: DateInterval?
  var keyword = ""

  func apply(to bills: [Bill]) -> [Bill] {
    bills.filter { bill in
      if let type = type.type, bill.transactionType != type { return false }
      if let category, bill.transactionCategory != category { return false }
      if let interval, !(bill.createdAt >= interval.start && bill.createdAt < interval.end) {
        return false
      }
      let term = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
      return term.isEmpty
        || [bill.transactionCategory.displayName, bill.merchant ?? "", bill.note ?? ""].contains {
          $0.localizedStandardContains(term)
        }
    }.sorted { $0.createdAt > $1.createdAt }
  }
}

struct BillDayGroup: Identifiable {
  let date: Date
  let bills: [Bill]
  var id: Date { date }

  static func grouped(_ bills: [Bill], calendar: Calendar = .current) -> [BillDayGroup] {
    Dictionary(grouping: bills) { calendar.startOfDay(for: $0.createdAt) }
      .map { BillDayGroup(date: $0.key, bills: $0.value) }.sorted { $0.date > $1.date }
  }
}

enum StatisticsMode: String, CaseIterable, Identifiable {
  case expense
  case income
  case overview

  var id: String { rawValue }

  var title: String {
    switch self {
    case .expense: "支出"
    case .income: "收入"
    case .overview: "收支"
    }
  }
}
