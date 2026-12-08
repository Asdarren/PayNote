import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct BackupDocument: FileDocument {
  static var readableContentTypes: [UTType] { [.json, .commaSeparatedText] }
  var data: Data
  init(data: Data) { self.data = data }
  init(configuration: ReadConfiguration) throws {
    guard let data = configuration.file.regularFileContents else { throw BackupError.invalidFile }
    self.data = data
  }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }
}

struct DataManagementView: View {
  @EnvironmentObject private var router: AppRouter
  @Environment(\.modelContext) private var modelContext
  @State private var document = BackupDocument(data: Data())
  @State private var exporting = false
  @State private var importing = false
  @State private var exportType: UTType = .json
  @State private var preview: ImportPreview?
  @State private var errorMessage: String?
  @State private var exported = false

  var body: some View {
    List {
      Section("备份") {
        Button {
          export(csv: false)
        } label: {
          Label("导出完整备份", systemImage: "square.and.arrow.up")
        }
        Button {
          importing = true
        } label: {
          Label("从备份恢复", systemImage: "square.and.arrow.down")
        }
        NavigationLink {
          RecoveryBackupsView()
        } label: {
          Label("导入前安全备份", systemImage: "clock.arrow.circlepath")
        }
      }
      Section("账单") {
        Button {
          export(csv: true)
        } label: {
          Label("导出 CSV 账单", systemImage: "tablecells")
        }
      }
    }
    .navigationTitle("数据管理")
    .fileExporter(
      isPresented: $exporting, document: document, contentType: exportType,
      defaultFilename:
        "PayNote-\(Date().formatted(.iso8601.year().month().day().dateSeparator(.dash)))"
    ) { result in
      switch result {
      case .success: exported = true
      case .failure(let error): errorMessage = error.localizedDescription
      }
    }
    .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
      do {
        let url = try result.get()
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 25 * 1024 * 1024 else { throw BackupError.invalidFile }
        preview = try BackupService(modelContext: modelContext).preview(Data(contentsOf: url))
      } catch { errorMessage = error.localizedDescription }
    }
    .sheet(item: $preview, onDismiss: { router.editorClosed() }) { value in
      NavigationStack { ImportBackupView(preview: value) }
    }
    .alert("已导出", isPresented: $exported) { Button("完成", role: .cancel) {} }
    .persistenceAlert(error: $errorMessage)
  }

  private func export(csv: Bool) {
    do {
      let service = BackupService(modelContext: modelContext)
      document = BackupDocument(data: try csv ? service.exportCSV() : service.exportJSON())
      exportType = csv ? .commaSeparatedText : .json
      exporting = true
    } catch { errorMessage = error.localizedDescription }
  }
}

struct ImportBackupView: View {
  let preview: ImportPreview
  @Environment(\.modelContext) private var modelContext
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject private var router: AppRouter
  @State private var importing = false
  @State private var errorMessage: String?
  @State private var completed = false

  var body: some View {
    Form {
      Section("导入预览") {
        LabeledContent("方式", value: preview.restoring ? "完整恢复" : "合并缺失账单")
        LabeledContent("新增账单", value: "\(preview.added)")
        LabeledContent("相同记录", value: "\(preview.duplicates)")
        LabeledContent("冲突记录", value: "\(preview.conflicts)")
      }
      Section {
        Text(
          preview.restoring
            ? "恢复账单、资产、预算和记账偏好。不会重新计算或扣减余额。"
            : "仅补充缺失账单，冲突保留本机版本。现有资产、预算和偏好不变，导入账单不影响资产。"
        )
        .foregroundStyle(.secondary)
      }
    }
    .navigationTitle("确认恢复")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(importing) }
      ToolbarItem(placement: .confirmationAction) {
        Button(importing ? "恢复中" : "确认恢复") { runImport() }.disabled(importing)
      }
    }
    .interactiveDismissDisabled(importing)
    .onAppear { router.editorOpened() }
    .persistenceAlert(error: $errorMessage)
    .alert("恢复完成", isPresented: $completed) {
      Button("完成") { dismiss() }
    } message: {
      Text("已新增 \(preview.added) 笔账单，保留 \(preview.conflicts) 笔本机冲突记录。")
    }
  }

  private func runImport() {
    guard !importing else { return }
    importing = true
    do {
      try BackupService(modelContext: modelContext).importBackup(preview)
      Task {
        // Restore notification intent only when this device already grants permission.
        if preview.restoring,
          let settings = try? BalanceService(modelContext: modelContext).settings(
            createIfNeeded: false), settings.monthlyReminderEnabled
        {
          do {
            if await NotificationManager.isAuthorized() {
              try await NotificationManager.updateMonthlyBalanceReminder(enabled: true)
            } else {
              try BalanceService(modelContext: modelContext).setMonthlyReminderEnabled(false)
            }
          } catch { errorMessage = "数据已恢复，但提醒未能启用：\(error.localizedDescription)" }
        }
        importing = false
        completed = true
      }
    } catch {
      importing = false
      errorMessage = error.localizedDescription
    }
  }
}

struct RecoveryBackupsView: View {
  @EnvironmentObject private var router: AppRouter
  @Environment(\.modelContext) private var modelContext
  @State private var files: [URL] = []
  @State private var preview: ImportPreview?
  @State private var errorMessage: String?
  var body: some View {
    List {
      if files.isEmpty { ContentUnavailableView("暂无安全备份", systemImage: "clock.arrow.circlepath") }
      ForEach(files, id: \.self) { url in
        VStack(alignment: .leading, spacing: 12) {
          Text(
            (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate)?.formatted(
              date: .abbreviated, time: .standard) ?? "导入前备份")
          HStack {
            Button {
              load(url)
            } label: {
              Label("恢复", systemImage: "arrow.counterclockwise")
            }
            Spacer()
            ShareLink(item: url) { Label("导出", systemImage: "square.and.arrow.up") }
          }
        }.padding(.vertical, 4)
      }
    }
    .navigationTitle("安全备份")
    .onAppear {
      do {
        let root = try FileManager.default.url(
          for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false
        ).appendingPathComponent("PayNote/Recovery")
        if FileManager.default.fileExists(atPath: root.path) {
          files = try FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.creationDateKey]
          )
          .filter { $0.pathExtension == "json" }
          .sorted {
            ((try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
              > ((try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
          }
        }
      } catch { errorMessage = error.localizedDescription }
    }
    .sheet(item: $preview, onDismiss: { router.editorClosed() }) { value in
      NavigationStack { ImportBackupView(preview: value) }
    }
    .persistenceAlert(error: $errorMessage)
  }
  private func load(_ url: URL) {
    do {
      preview = try BackupService(modelContext: modelContext).preview(Data(contentsOf: url))
    } catch { errorMessage = error.localizedDescription }
  }
}
