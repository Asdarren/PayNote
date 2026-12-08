import Charts
import SwiftData
import SwiftUI

struct StatisticsView: View {
  @Query(sort: \Bill.createdAt, order: .reverse) private var bills: [Bill]
  @State private var selectedMode: StatisticsMode = .expense
  @State private var selectedRange: StatisticsRange = .month
  @State private var anchorDate = Date()
  @State private var customStartDate =
    Calendar.current.date(byAdding: .day, value: -29, to: Calendar.current.startOfDay(for: .now))
    ?? .now
  @State private var customEndDate = Calendar.current.startOfDay(for: .now)

  private var interval: DateInterval {
    StatisticsPeriod.interval(
      range: selectedRange, anchor: anchorDate, customStart: customStartDate,
      customEnd: customEndDate)!
  }
  private var filteredBills: [Bill] {
    StatisticsCalculator.filteredBills(bills, start: interval.start, endExclusive: interval.end)
  }
  private var total: Decimal { StatisticsCalculator.total(for: filteredBills, mode: selectedMode) }
  private var income: Decimal { StatisticsCalculator.total(for: filteredBills, type: .income) }
  private var expense: Decimal { StatisticsCalculator.total(for: filteredBills, type: .expense) }
  private var categoryTotals: [CategoryTotal] {
    StatisticsCalculator.categoryTotals(for: filteredBills, mode: selectedMode)
  }
  private var monthlyTrend: Bool {
    selectedRange == .year || (selectedRange == .custom && StatisticsPeriod.dayCount(interval) > 90)
  }
  private var trend: [TrendPoint] {
    StatisticsCalculator.trend(for: bills, interval: interval, monthly: monthlyTrend)
  }
  private var previousTotal: Decimal {
    let previous = StatisticsPeriod.previous(interval)
    return StatisticsCalculator.total(
      for: StatisticsCalculator.filteredBills(
        bills, start: previous.start, endExclusive: previous.end), mode: selectedMode)
  }

  var body: some View {
    List {
      Section {
        Picker("统计模式", selection: $selectedMode) {
          ForEach(StatisticsMode.allCases) { Text($0.title).tag($0) }
        }.pickerStyle(.segmented)
      }
      Section {
        Picker("统计范围", selection: $selectedRange) {
          ForEach(StatisticsRange.allCases) { Text($0.title).tag($0) }
        }.pickerStyle(.segmented)
        if selectedRange == .custom {
          DatePicker(
            "开始日期", selection: $customStartDate, in: ...customEndDate, displayedComponents: .date)
          DatePicker(
            "结束日期", selection: $customEndDate, in: customStartDate..., displayedComponents: .date)
        } else {
          HStack {
            Button {
              movePeriod(by: -1)
            } label: {
              Image(systemName: "chevron.left")
            }
            .buttonStyle(.bordered)
            .frame(width: 44, height: 44).accessibilityLabel("上一周期")
            Spacer()
            Text(periodTitle).font(.headline).multilineTextAlignment(.center)
            Spacer()
            Button {
              movePeriod(by: 1)
            } label: {
              Image(systemName: "chevron.right")
            }
            .buttonStyle(.bordered)
            .frame(width: 44, height: 44).accessibilityLabel("下一周期")
          }
        }
      }
      Section {
        if selectedMode == .overview {
          VStack(alignment: .leading, spacing: 12) {
            StatisticLine(title: "收入", amount: income, color: .green)
            StatisticLine(title: "支出", amount: expense, color: .red)
            Divider()
            StatisticLine(
              title: "结余", amount: income - expense, color: income >= expense ? .green : .red,
              signed: true)
          }.padding(.vertical, 8)
        } else {
          VStack(alignment: .leading, spacing: 10) {
            Text(selectedMode == .income ? "总收入" : "总支出")
              .font(.subheadline).foregroundStyle(.secondary)
            Text(MoneyFormatter.currencyString(for: total))
              .font(.largeTitle.bold()).monospacedDigit()
              .foregroundStyle(selectedMode == .income ? .green : .primary)
              .lineLimit(1).minimumScaleFactor(0.5)
          }.padding(.vertical, 8)
        }
      }
      if selectedMode != .overview {
        Section(selectedMode == .income ? "各分类收入" : "各分类支出") {
          if categoryTotals.isEmpty {
            ContentUnavailableView("暂无统计", systemImage: "chart.pie")
          } else {
            Chart(categoryTotals) { item in
              SectorMark(
                angle: .value("金额", item.total.doubleValue), innerRadius: .ratio(0.58),
                angularInset: 1
              )
              .foregroundStyle(item.category.color)
              .accessibilityLabel(item.category.displayName)
              .accessibilityValue(MoneyFormatter.currencyString(for: item.total))
            }.frame(height: 240).padding(.vertical)
            ForEach(categoryTotals) { item in
              NavigationLink {
                BillListView(category: item.category, interval: interval)
              } label: {
                HStack {
                  Label {
                    Text(item.category.displayName)
                  } icon: {
                    Image(systemName: item.category.iconName).foregroundStyle(item.category.color)
                  }
                  Spacer()
                  VStack(alignment: .trailing, spacing: 4) {
                    Text(MoneyFormatter.currencyString(for: item.total)).fontWeight(.semibold)
                      .monospacedDigit()
                    Text(percentage(item.total)).font(.caption).foregroundStyle(.secondary)
                  }.lineLimit(1).minimumScaleFactor(0.5)
                }
              }
            }
          }
        }
      }
      Section {
        NavigationLink {
          advancedStatistics
        } label: {
          Label("更多统计", systemImage: "chart.xyaxis.line")
        }.accessibilityIdentifier("statistics.more")
      }
    }
    .navigationTitle("统计")
  }

  private var advancedStatistics: some View {
    List {
      Section {
        Text(StatisticsPeriod.title(interval)).font(.caption).foregroundStyle(.secondary)
        LabeledContent(
          "较前 \(StatisticsPeriod.dayCount(interval)) 天",
          value: MoneyFormatter.signedCurrencyString(for: total - previousTotal))
        if selectedMode != .income {
          LabeledContent(
            "日均支出",
            value: MoneyFormatter.currencyString(
              for: StatisticsCalculator.averageExpense(for: bills, interval: interval)))
        }
        LabeledContent(
          "收支笔数",
          value: "\(filteredBills.filter { $0.transactionType != .balanceAdjustment }.count)")
      }
      Section(monthlyTrend ? "每月趋势" : "每日趋势") {
        if income == 0 && expense == 0 {
          ContentUnavailableView("这段时间没有收支", systemImage: "chart.xyaxis.line")
        } else {
          Chart(trend) { point in
            if selectedMode != .expense {
              LineMark(x: .value("日期", point.date), y: .value("金额", point.income.doubleValue))
                .foregroundStyle(by: .value("类型", "收入"))
            }
            if selectedMode != .income {
              LineMark(x: .value("日期", point.date), y: .value("金额", point.expense.doubleValue))
                .foregroundStyle(by: .value("类型", "支出"))
            }
          }
          .chartForegroundStyleScale(["收入": Color.green, "支出": Color.red])
          .chartYScale(
            domain:
              0...max(
                1, max(trend.map(\.income).max() ?? 0, trend.map(\.expense).max() ?? 0).doubleValue)
          )
          .frame(height: 200).padding(.vertical, 8)
        }
      }
    }.navigationTitle("更多统计")
  }

  private var periodTitle: String {
    switch selectedRange {
    case .week: StatisticsPeriod.title(interval)
    case .month: anchorDate.formatted(.dateTime.year().month(.wide))
    case .year: anchorDate.formatted(.dateTime.year())
    case .custom: "自定义"
    }
  }
  private func percentage(_ amount: Decimal) -> String {
    guard total > 0 else { return "0%" }
    return
      (MoneyFormatter.decimal.string(from: NSDecimalNumber(decimal: amount / total * 100)) ?? "0")
      + "%"
  }
  private func movePeriod(by value: Int) {
    let component: Calendar.Component =
      selectedRange == .year ? .year : selectedRange == .month ? .month : .weekOfYear
    anchorDate =
      Calendar.current.date(byAdding: component, value: value, to: anchorDate) ?? anchorDate
  }
}

private struct StatisticLine: View {
  let title: String
  let amount: Decimal
  let color: Color
  var signed = false
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    Group {
      if dynamicTypeSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: 8) {
          label
          value
        }
      } else {
        HStack {
          label
          Spacer()
          value
        }
      }
    }
  }

  private var label: some View { Text(title).foregroundStyle(.secondary) }
  private var value: some View {
    Text(
      signed
        ? MoneyFormatter.signedCurrencyString(for: amount)
        : MoneyFormatter.currencyString(for: amount)
    )
    .font(.title3.bold()).monospacedDigit().foregroundStyle(color)
    .lineLimit(1).minimumScaleFactor(0.5)
  }
}
