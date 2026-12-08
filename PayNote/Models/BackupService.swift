import Foundation
import SwiftData

struct BillSnapshot: Codable, Equatable {
  var id: UUID
  var amount: String
  var category: String
  var transactionType: String
  var incomeCategory: String
  var merchant: String?
  var note: String?
  var createdAt: Date
  var source: String
  var affectsBalance: Bool
  var previousBalance: String?
  var adjustedBalance: String?
  var relatedBillID: UUID?

  init(_ bill: Bill) {
    id = bill.id
    amount = MoneyFormatter.editableString(for: bill.amount)
    category = bill.category.rawValue
    transactionType = bill.transactionTypeRawValue
    incomeCategory = bill.incomeCategoryRawValue
    merchant = bill.merchant
    note = bill.note
    createdAt = bill.createdAt
    source = bill.source.rawValue
    affectsBalance = bill.affectsBalance
    previousBalance = bill.previousBalance.map(MoneyFormatter.editableString)
    adjustedBalance = bill.adjustedBalance.map(MoneyFormatter.editableString)
    relatedBillID = bill.relatedBillID
  }

  func matches(_ bill: Bill) -> Bool {
    var local = BillSnapshot(bill)
    var incoming = self
    // Merge never replays balance effects; that tracking flag is local provenance.
    local.affectsBalance = false
    incoming.affectsBalance = false
    return local == incoming
  }

  func makeBill(restoring: Bool) -> Bill {
    Bill(
      id: id, amount: MoneyParser.exactDecimal(from: amount)!,
      category: BillCategory(rawValue: category)!,
      transactionType: TransactionType(rawValue: transactionType)!,
      incomeCategory: IncomeCategory(rawValue: incomeCategory)!,
      merchant: merchant, note: note, createdAt: createdAt,
      source: BillSource(rawValue: source)!,
      affectsBalance: restoring && affectsBalance,
      previousBalance: previousBalance.flatMap(MoneyParser.exactDecimal),
      adjustedBalance: adjustedBalance.flatMap(MoneyParser.exactDecimal),
      relatedBillID: relatedBillID
    )
  }
}

struct BalanceSnapshot: Codable {
  var id: UUID
  var currentBalance: String
  var lastConfirmedBalance: String
  var lastConfirmedDate: Date?
  var monthlyReminderEnabled: Bool
  var reminderDay: Int
  var updatedAt: Date
  var hasConfiguredBalance: Bool
  var balanceTrackingStartDate: Date?
  var lastBalancePromptMonth: String?

  init(_ settings: AccountBalanceSettings) {
    id = settings.id
    currentBalance = MoneyFormatter.editableString(for: settings.currentBalance)
    lastConfirmedBalance = MoneyFormatter.editableString(for: settings.lastConfirmedBalance)
    lastConfirmedDate = settings.lastConfirmedDate
    monthlyReminderEnabled = settings.monthlyReminderEnabled
    reminderDay = settings.reminderDay
    updatedAt = settings.updatedAt
    hasConfiguredBalance = settings.hasConfiguredBalance
    balanceTrackingStartDate = settings.balanceTrackingStartDate
    lastBalancePromptMonth = settings.lastBalancePromptMonth
  }

  func makeSettings() -> AccountBalanceSettings {
    AccountBalanceSettings(
      id: id, currentBalance: MoneyParser.exactDecimal(from: currentBalance)!,
      lastConfirmedBalance: MoneyParser.exactDecimal(from: lastConfirmedBalance)!,
      lastConfirmedDate: lastConfirmedDate, monthlyReminderEnabled: monthlyReminderEnabled,
      reminderDay: reminderDay, updatedAt: updatedAt,
      hasConfiguredBalance: hasConfiguredBalance,
      balanceTrackingStartDate: balanceTrackingStartDate,
      lastBalancePromptMonth: lastBalancePromptMonth
    )
  }
}

struct BudgetRuleSnapshot: Codable {
  var id: UUID
  var effectiveMonth: String
  var amount: String?
}

struct MonthlyBudgetSnapshot: Codable {
  var id: UUID
  var monthKey: String
  var amount: String
}

struct BackupPreferences: Codable {
  var saveImmediatelyAfterCategoryTap: Bool
}

struct BackupEnvelope: Codable {
  var version = 1
  var exportedAt: Date
  var bills: [BillSnapshot]
  var balance: BalanceSnapshot?
  var budgetRules: [BudgetRuleSnapshot]
  var monthlyBudgets: [MonthlyBudgetSnapshot]
  var preferences: BackupPreferences
}

struct ImportPreview: Identifiable {
  let id = UUID()
  let data: Data
  let restoring: Bool
  let added: Int
  let duplicates: Int
  let conflicts: Int
}

enum BackupError: LocalizedError {
  case unsupportedVersion
  case invalidFile
  case duplicateIdentifiers
  case changedStore
  case multipleBalanceSettings

  var errorDescription: String? {
    switch self {
    case .unsupportedVersion: "这个备份版本暂不支持。"
    case .invalidFile: "备份文件包含无效数据，未导入任何记录。"
    case .duplicateIdentifiers: "备份中存在重复的记录标识，未导入任何记录。"
    case .changedStore: "预览后本机数据发生变化，请重新选择备份并确认。"
    case .multipleBalanceSettings: "资产设置存在多条记录，请先检查数据。"
    }
  }
}

@MainActor
struct BackupService {
  let modelContext: ModelContext
  var defaults: UserDefaults = .standard
  var saveAction: (ModelContext) throws -> Void = { try $0.save() }
  var recoveryDirectory: URL? = nil

  func exportJSON() throws -> Data {
    let balances = try modelContext.fetch(FetchDescriptor<AccountBalanceSettings>())
    guard balances.count <= 1 else { throw BackupError.multipleBalanceSettings }
    let bills = try modelContext.fetch(FetchDescriptor<Bill>(sortBy: [SortDescriptor(\.createdAt)]))
    let rules = try modelContext.fetch(FetchDescriptor<BudgetRule>())
    let overrides = try modelContext.fetch(FetchDescriptor<MonthlyBudget>())
    let envelope = BackupEnvelope(
      exportedAt: .now,
      bills: bills.map(BillSnapshot.init),
      balance: balances.first.map(BalanceSnapshot.init),
      budgetRules: rules.sorted { $0.effectiveMonth < $1.effectiveMonth }.map {
        BudgetRuleSnapshot(
          id: $0.id, effectiveMonth: $0.effectiveMonth,
          amount: $0.amount.map(MoneyFormatter.editableString))
      },
      monthlyBudgets: overrides.sorted { $0.monthKey < $1.monthKey }.map {
        MonthlyBudgetSnapshot(
          id: $0.id, monthKey: $0.monthKey, amount: MoneyFormatter.editableString(for: $0.amount))
      },
      preferences: BackupPreferences(
        saveImmediatelyAfterCategoryTap: defaults.object(forKey: "saveImmediatelyAfterCategoryTap")
          as? Bool ?? true)
    )
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(envelope)
  }

  static func validatedEnvelope(_ data: Data) throws -> BackupEnvelope {
    guard data.count <= 25 * 1024 * 1024 else { throw BackupError.invalidFile }
    let envelope: BackupEnvelope
    do { envelope = try JSONDecoder().decode(BackupEnvelope.self, from: data) } catch {
      throw BackupError.invalidFile
    }
    guard envelope.version == 1 else { throw BackupError.unsupportedVersion }
    guard envelope.bills.count <= 100_000 else { throw BackupError.invalidFile }
    let identifiers =
      envelope.bills.map(\.id) + envelope.budgetRules.map(\.id) + envelope.monthlyBudgets.map(\.id)
      + (envelope.balance.map { [$0.id] } ?? [])
    guard Set(identifiers).count == identifiers.count,
      Set(envelope.budgetRules.map(\.effectiveMonth)).count == envelope.budgetRules.count,
      Set(envelope.monthlyBudgets.map(\.monthKey)).count == envelope.monthlyBudgets.count
    else { throw BackupError.duplicateIdentifiers }
    for bill in envelope.bills {
      guard let amount = MoneyParser.exactDecimal(from: bill.amount),
        let type = TransactionType(rawValue: bill.transactionType),
        BillCategory(rawValue: bill.category) != nil,
        IncomeCategory(rawValue: bill.incomeCategory) != nil,
        BillSource(rawValue: bill.source) != nil,
        bill.createdAt.timeIntervalSinceReferenceDate.isFinite,
        type == .balanceAdjustment ? amount >= 0 : amount > 0
      else { throw BackupError.invalidFile }
      for value in [bill.previousBalance, bill.adjustedBalance].compactMap({ $0 }) {
        guard MoneyParser.exactDecimal(from: value) != nil else { throw BackupError.invalidFile }
      }
      if type == .balanceAdjustment {
        guard !bill.affectsBalance,
          let adjusted = bill.adjustedBalance.flatMap(MoneyParser.exactDecimal)
        else { throw BackupError.invalidFile }
        if let previous = bill.previousBalance.flatMap(MoneyParser.exactDecimal),
          abs(adjusted - previous) != amount
        {
          throw BackupError.invalidFile
        }
        if bill.previousBalance == nil && amount != 0 { throw BackupError.invalidFile }
      } else if bill.previousBalance != nil || bill.adjustedBalance != nil {
        throw BackupError.invalidFile
      }
    }
    if let balance = envelope.balance {
      guard MoneyParser.exactDecimal(from: balance.currentBalance) != nil,
        MoneyParser.exactDecimal(from: balance.lastConfirmedBalance) != nil,
        balance.reminderDay == 1,
        [balance.updatedAt, balance.lastConfirmedDate, balance.balanceTrackingStartDate].compactMap(
          { $0 }).allSatisfy({ $0.timeIntervalSinceReferenceDate.isFinite })
      else { throw BackupError.invalidFile }
    }
    for rule in envelope.budgetRules {
      guard validMonth(rule.effectiveMonth) else { throw BackupError.invalidFile }
      if let text = rule.amount {
        guard let value = MoneyParser.exactDecimal(from: text), value > 0 else {
          throw BackupError.invalidFile
        }
      }
    }
    for override in envelope.monthlyBudgets {
      guard validMonth(override.monthKey),
        let value = MoneyParser.exactDecimal(from: override.amount), value > 0
      else { throw BackupError.invalidFile }
    }
    return envelope
  }

  private static func validMonth(_ key: String) -> Bool {
    key.range(of: "^[0-9]{4}-(?:0[1-9]|1[0-2])$", options: .regularExpression) != nil
  }

  func preview(_ data: Data) throws -> ImportPreview {
    let envelope = try Self.validatedEnvelope(data)
    let existing = try modelContext.fetch(FetchDescriptor<Bill>())
    let balances = try modelContext.fetch(FetchDescriptor<AccountBalanceSettings>())
    let rules = try modelContext.fetch(FetchDescriptor<BudgetRule>())
    let overrides = try modelContext.fetch(FetchDescriptor<MonthlyBudget>())
    let restoring = existing.isEmpty && balances.isEmpty && rules.isEmpty && overrides.isEmpty
    let lookup = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
    var duplicates = 0
    var conflicts = 0
    for record in envelope.bills {
      if let bill = lookup[record.id] {
        if record.matches(bill) { duplicates += 1 } else { conflicts += 1 }
      }
    }
    return ImportPreview(
      data: data, restoring: restoring, added: envelope.bills.count - duplicates - conflicts,
      duplicates: duplicates, conflicts: conflicts)
  }

  @discardableResult
  func importBackup(_ preview: ImportPreview) throws -> ImportPreview {
    let current = try self.preview(preview.data)
    guard current.restoring == preview.restoring, current.added == preview.added,
      current.duplicates == preview.duplicates, current.conflicts == preview.conflicts
    else { throw BackupError.changedStore }
    let envelope = try Self.validatedEnvelope(preview.data)
    let safetyBackup = try exportJSON()
    let directory =
      try recoveryDirectory
      ?? FileManager.default.url(
        for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
      ).appendingPathComponent("PayNote/Recovery", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try safetyBackup.write(
      to: directory.appendingPathComponent("before-import-\(UUID().uuidString).json"),
      options: [.atomic, .completeFileProtection])
    let existingIDs = Set(try modelContext.fetch(FetchDescriptor<Bill>()).map(\.id))
    try PersistenceWriter.perform(in: modelContext, save: saveAction) {
      for record in envelope.bills where !existingIDs.contains(record.id) {
        modelContext.insert(record.makeBill(restoring: current.restoring))
      }
      if current.restoring {
        if let balance = envelope.balance { modelContext.insert(balance.makeSettings()) }
        for rule in envelope.budgetRules {
          modelContext.insert(
            BudgetRule(
              id: rule.id, effectiveMonth: rule.effectiveMonth,
              amount: rule.amount.flatMap(MoneyParser.exactDecimal)))
        }
        for override in envelope.monthlyBudgets {
          modelContext.insert(
            MonthlyBudget(
              id: override.id, monthKey: override.monthKey,
              amount: MoneyParser.exactDecimal(from: override.amount)!))
        }
      }
    }
    if current.restoring {
      defaults.set(
        envelope.preferences.saveImmediatelyAfterCategoryTap,
        forKey: "saveImmediatelyAfterCategoryTap")
    }
    return current
  }

  func exportCSV() throws -> Data {
    let bills = try modelContext.fetch(FetchDescriptor<Bill>(sortBy: [SortDescriptor(\.createdAt)]))
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    var lines = ["ID,类型,分类,金额,商家或来源,备注,时间,入口,参与资产计算,核对前资产,核对后资产"]
    for bill in bills {
      let fields = [
        bill.id.uuidString, bill.transactionType.displayName, bill.transactionCategory.displayName,
        MoneyFormatter.editableString(for: bill.amount), bill.merchant ?? "", bill.note ?? "",
        formatter.string(from: bill.createdAt), bill.source.title, bill.affectsBalance ? "是" : "否",
        bill.previousBalance.map(MoneyFormatter.editableString) ?? "",
        bill.adjustedBalance.map(MoneyFormatter.editableString) ?? "",
      ]
      lines.append(fields.map(Self.csvField).joined(separator: ","))
    }
    return Data(("\u{FEFF}" + lines.joined(separator: "\r\n")).utf8)
  }

  static func csvField(_ value: String) -> String {
    var safe = value
    if let first = value.trimmingCharacters(in: .whitespacesAndNewlines).first,
      "=+-@".contains(first)
    {
      safe = "'" + value
    }
    return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
  }
}
