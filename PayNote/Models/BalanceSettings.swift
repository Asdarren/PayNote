import Foundation
import SwiftData

@Model
final class AccountBalanceSettings {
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

    init(
        id: UUID = UUID(),
        currentBalance: Decimal = .zero,
        lastConfirmedBalance: Decimal = .zero,
        lastConfirmedDate: Date? = nil,
        monthlyReminderEnabled: Bool = false,
        reminderDay: Int = 1,
        updatedAt: Date = .now,
        hasConfiguredBalance: Bool = false,
        balanceTrackingStartDate: Date? = nil,
        lastBalancePromptMonth: String? = nil
    ) {
        self.id = id
        self.currentBalance = currentBalance
        self.lastConfirmedBalance = lastConfirmedBalance
        self.lastConfirmedDate = lastConfirmedDate
        self.monthlyReminderEnabled = monthlyReminderEnabled
        self.reminderDay = reminderDay
        self.updatedAt = updatedAt
        self.hasConfiguredBalance = hasConfiguredBalance
        self.balanceTrackingStartDate = balanceTrackingStartDate
        self.lastBalancePromptMonth = lastBalancePromptMonth
    }
}
