import SwiftData
import SwiftUI

struct SettingsView: View {
  @EnvironmentObject private var router: AppRouter
  @Environment(\.modelContext) private var modelContext
  @AppStorage("saveImmediatelyAfterCategoryTap") private var saveImmediatelyAfterCategoryTap = true
  @Query private var balanceSettings: [AccountBalanceSettings]
  @State private var saveError: String?
  @State private var updatingReminder = false
  @State private var showingBudget = false
  @State private var notificationAuthorized = false
  @Environment(\.scenePhase) private var scenePhase

  private var settings: AccountBalanceSettings? {
    balanceSettings.first
  }

  var body: some View {
    List {
      Section("资产余额") {
        LabeledContent("当前总资产") {
          if let settings, settings.hasConfiguredBalance {
            Text(MoneyFormatter.currencyString(for: settings.currentBalance))
              .fontWeight(.semibold)
          } else {
            Text("尚未设置")
              .foregroundStyle(.secondary)
          }
        }

        Button {
          router.openBalanceEditor()
        } label: {
          Label("编辑总资产", systemImage: "pencil")
        }

        Toggle(
          "每月 1 日提醒核对总资产",
          isOn: Binding(
            get: { settings?.monthlyReminderEnabled ?? false },
            set: { isEnabled in
              Task { await updateReminder(isEnabled) }
            }
          )
        )
        .disabled(updatingReminder)
        if !notificationAuthorized {
          Button {
            if let url = URL(string: UIApplication.openSettingsURLString) {
              UIApplication.shared.open(url)
            }
          } label: {
            Label("系统通知设置", systemImage: "bell.badge")
          }
        }

        LabeledContent("上次核对时间") {
          if let date = settings?.lastConfirmedDate {
            Text(date.formatted(date: .abbreviated, time: .shortened))
          } else {
            Text("尚未核对")
              .foregroundStyle(.secondary)
          }
        }
      }

      Section {
        Toggle("点击分类后立即保存", isOn: $saveImmediatelyAfterCategoryTap)
      }

      Section("预算与数据") {
        Button {
          showingBudget = true
        } label: {
          Label("月预算", systemImage: "chart.bar.doc.horizontal")
        }
        NavigationLink {
          DataManagementView()
        } label: {
          Label("数据管理", systemImage: "externaldrive")
        }
      }

      ShortcutInstructionSections()

      Section("隐私说明") {
        Text("账单只保存在本机。无账户、服务器或云同步，不读取其他 App 的通知。备份文件仅由你主动导出。")
      }
    }
    .navigationTitle("设置")
    .sheet(isPresented: $showingBudget, onDismiss: { router.editorClosed() }) {
      NavigationStack { BudgetEditorView() }
    }
    .persistenceAlert(error: $saveError)
    .task { await reconcileReminder() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { Task { await reconcileReminder() } }
    }
  }

  private func updateReminder(_ enabled: Bool) async {
    guard !updatingReminder else { return }
    updatingReminder = true
    defer { updatingReminder = false }
    let previous = settings?.monthlyReminderEnabled ?? false
    do {
      try await NotificationManager.updateMonthlyBalanceReminder(enabled: enabled)
      try BalanceService(modelContext: modelContext).setMonthlyReminderEnabled(enabled)
      notificationAuthorized = await NotificationManager.isAuthorized()
    } catch {
      try? await NotificationManager.updateMonthlyBalanceReminder(enabled: previous)
      saveError = error.localizedDescription
    }
  }

  private func reconcileReminder() async {
    notificationAuthorized = await NotificationManager.isAuthorized()
    if settings?.monthlyReminderEnabled == true {
      do {
        if notificationAuthorized {
          try await NotificationManager.updateMonthlyBalanceReminder(enabled: true)
        } else {
          try BalanceService(modelContext: modelContext).setMonthlyReminderEnabled(false)
        }
      } catch { saveError = error.localizedDescription }
    }
  }
}

private struct ShortcutInstructionSections: View {
  var body: some View {
    Group {
      Section("轻点背面设置教程") {
        InstructionRow(number: 1, text: "打开快捷指令 App。")
        InstructionRow(number: 2, text: "创建一个名为“快速支出”的快捷指令。")
        InstructionRow(number: 3, text: "添加本 App 提供的“快速记账”动作，或添加“打开 URL”动作。")
        InstructionRow(number: 4, text: "如果 App Intent 没有显示，则添加“打开 URL”动作。")
        InstructionRow(number: 5, text: "快速支出 URL 填写：paynote://quick-add?type=expense")
        InstructionRow(number: 6, text: "打开 iPhone 设置。")
        InstructionRow(number: 7, text: "进入“辅助功能”。")
        InstructionRow(number: 8, text: "进入“触控”。")
        InstructionRow(number: 9, text: "进入“轻点背面”。")
        InstructionRow(number: 10, text: "选择“轻点三下”。")
        InstructionRow(number: 11, text: "选择“快速支出”快捷指令。")
        InstructionRow(number: 12, text: "真机测试轻点背面三下是否可以打开快速记账页面。")
      }

      Section("快捷指令设置教程") {
        Text(
          "快速支出继续使用 paynote://quick-add 或 paynote://quick-add?type=expense。快速收入可创建另一个快捷指令，使用 paynote://quick-add?type=income，并绑定到轻点两下。"
        )
      }

    }
  }
}

private struct InstructionRow: View {
  let number: Int
  let text: String

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      Text("\(number)")
        .font(.caption.bold())
        .foregroundStyle(.white)
        .frame(width: 24, height: 24)
        .background(Color.accentColor, in: Circle())
      Text(text)
    }
  }
}
