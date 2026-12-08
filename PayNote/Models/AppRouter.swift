import Foundation
import SwiftUI

struct QuickAddRequest: Identifiable, Hashable {
  let id = UUID()
  var source: BillSource = .manual
  var amount: Decimal?
  var category: BillCategory?
  var incomeCategory: IncomeCategory?
  var transactionType: TransactionType = .expense
  var requiresExplicitSave = false

  var signature: String {
    "\(source.rawValue)|\(amount?.description ?? "")|\(category?.rawValue ?? "")|\(incomeCategory?.rawValue ?? "")|\(transactionType.rawValue)|\(requiresExplicitSave)"
  }
}

enum AppRoute: Identifiable, Hashable {
  case quickAdd(QuickAddRequest)
  case balanceEditor

  var id: String {
    switch self {
    case .quickAdd(let request): request.id.uuidString
    case .balanceEditor: "balanceEditor"
    }
  }

  var signature: String {
    switch self {
    case .quickAdd(let request): request.signature
    case .balanceEditor: "balanceEditor"
    }
  }
}

@MainActor
final class AppRouter: ObservableObject {
  @Published var presentedRoute: AppRoute?
  private var pendingRoutes: [AppRoute] = []
  private var editorCount = 0

  var canPresentReminder: Bool { presentedRoute == nil && editorCount == 0 }

  func openQuickAdd(
    source: BillSource, amount: Decimal? = nil, category: BillCategory? = nil,
    transactionType: TransactionType = .expense, incomeCategory: IncomeCategory? = nil,
    requiresExplicitSave: Bool = false
  ) {
    enqueue(
      .quickAdd(
        QuickAddRequest(
          source: source, amount: amount, category: category, incomeCategory: incomeCategory,
          transactionType: transactionType == .income ? .income : .expense,
          requiresExplicitSave: requiresExplicitSave)))
  }

  func openBalanceEditor() { enqueue(.balanceEditor) }
  func editorOpened() { editorCount += 1 }
  func editorClosed() {
    editorCount = max(0, editorCount - 1)
    DispatchQueue.main.async { self.presentNext() }
  }

  func presentNext() {
    guard presentedRoute == nil, editorCount == 0, !pendingRoutes.isEmpty else { return }
    presentedRoute = pendingRoutes.removeFirst()
  }

  private func enqueue(_ route: AppRoute) {
    guard presentedRoute?.signature != route.signature,
      !pendingRoutes.contains(where: { $0.signature == route.signature })
    else { return }
    pendingRoutes.append(route)
    presentNext()
  }

  func handle(url: URL) {
    guard url.scheme?.lowercased() == "paynote" else { return }
    if url.host == "balance-review" {
      openBalanceEditor()
      return
    }
    let isIncome = url.host == "income"
    guard isIncome || url.host == "quick-add" || url.path == "/quick-add" else { return }
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    func value(_ name: String) -> String? { items.first(where: { $0.name == name })?.value }
    let type: TransactionType = isIncome || value("type") == "income" ? .income : .expense
    let parsedAmount = value("amount").flatMap(MoneyParser.decimal)
    openQuickAdd(
      source: .backTap,
      amount: parsedAmount.flatMap { $0 > 0 ? $0 : nil },
      category: type == .expense ? value("category").flatMap(BillCategory.init(rawValue:)) : nil,
      transactionType: type,
      incomeCategory: type == .income
        ? value("category").flatMap(IncomeCategory.init(rawValue:)) : nil,
      requiresExplicitSave: items.contains { $0.name == "amount" || $0.name == "category" }
    )
  }

  func consumePendingRoutes() {
    if let request = PendingQuickAdd.consume() { enqueue(.quickAdd(request)) }
    if PendingBalanceReview.consume() { openBalanceEditor() }
  }
}

enum PendingQuickAdd {
  static let notification = Notification.Name("pendingQuickAdd")
  private static let sourceKey = "pendingQuickAddSource"
  private static let typeKey = "pendingQuickAddType"

  static func mark(source: BillSource, type: TransactionType = .expense) {
    UserDefaults.standard.set(source.rawValue, forKey: sourceKey)
    UserDefaults.standard.set(type.rawValue, forKey: typeKey)
    NotificationCenter.default.post(name: notification, object: nil)
  }

  static func consume() -> QuickAddRequest? {
    guard let rawValue = UserDefaults.standard.string(forKey: sourceKey) else { return nil }
    let type =
      UserDefaults.standard.string(forKey: typeKey).flatMap(TransactionType.init(rawValue:))
      ?? .expense
    UserDefaults.standard.removeObject(forKey: sourceKey)
    UserDefaults.standard.removeObject(forKey: typeKey)
    return QuickAddRequest(
      source: BillSource(rawValue: rawValue) ?? .shortcut, transactionType: type)
  }
}
