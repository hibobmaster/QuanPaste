import SwiftUI

func quantity(_ n: Int) -> String {
  tr("\(n) 张", "\(n) 張", "\(n) screenshot" + (n == 1 ? "" : "s"))
}

struct Removal {
  let ids: [String]
  var limit: Int? = nil
}
extension View {
  func confirmRemoval(_ pending: Binding<Removal?>, store: Store = .shared) -> some View {
    alert(
      tr("永久删除截图？", "永久刪除截圖？", "Permanently delete screenshots?"),
      isPresented: Binding(
        get: { pending.wrappedValue != nil }, set: { if !$0 { pending.wrappedValue = nil } }),
      presenting: pending.wrappedValue
    ) { request in
      Button(tr("删除", "刪除", "Delete"), role: .destructive) {
        Task { @MainActor in
          defer { NotificationCenter.default.post(name: .shotsChanged, object: nil) }
          do {
            try await store.deleteConfirmed(request.ids, keeping: request.limit)
            if let limit = request.limit { defaults.set(limit, forKey: "limit") }
          } catch {
            Quan.alert(
              tr(
                "历史已变化或删除失败，请刷新后重试。", "歷史記錄已變更或刪除失敗，請重新整理後重試。",
                "History changed or deletion failed. Refresh and retry."))
          }
        }
      }
      Button(tr("取消", "取消", "Cancel"), role: .cancel) {}
    } message: { r in
      Text(
        (r.limit.map { tr("保留最新 ", "保留最新 ", "Keep the latest ") + quantity($0) + " · " } ?? "")
          + tr("将删除 ", "將刪除 ", "Delete ") + quantity(r.ids.count)
          + tr("，无法撤销。", "，無法復原。", ". This cannot be undone.")
      )
    }
  }
}

struct HistorySettings: View {
  var store: Store = .shared
  @AppStorage("editableHistory") var editable = false
  @AppStorage("history") var enabled = true
  @AppStorage("limit") var limit = 100
  @State private var ids: [String] = []
  @State private var bytes: Int64?
  @State private var custom = false
  @State private var input = ""
  @State private var pending: Removal?
  @State private var revision = 0
  let options = [50, 100, 200, 500]
  func change(_ n: Int) {
    custom = false
    Task {
      do {
        let victims = Array(try await store.ids().dropFirst(n))
        if victims.isEmpty { limit = n } else { pending = Removal(ids: victims, limit: n) }
      } catch { Quan.alert(error.localizedDescription) }
    }
  }
  var body: some View {
    VStack(spacing: 16) {
      VStack(spacing: 7) {
        VStack(spacing: 0) {
          SettingsControl(tr("在本机保留截图", "在本機保留截圖", "Keep screenshots locally")) {
            Toggle("", isOn: $enabled).toggleStyle(.switch).labelsHidden()
              .controlSize(.small).accessibilityLabel(
                tr("在本机保留截图", "在本機保留截圖", "Keep screenshots locally"))
          }
          Divider()
          SettingsControl(tr("保留上限", "保留上限", "Keep latest")) {
            let isCustom = custom || !options.contains(limit)
            let selection = isCustom ? tr("自定义", "自訂", "Custom") : quantity(limit)
            SettingsMenu(title: selection) {
              Picker(
                "",
                selection: Binding(
                  get: { custom || !options.contains(limit) ? 0 : limit },
                  set: { n in
                    if n == 0 {
                      input = String(limit)
                      custom = true
                    } else {
                      change(n)
                    }
                  })
              ) {
                ForEach(options, id: \.self) { Text(quantity($0)).tag($0) }
                Text(tr("自定义", "自訂", "Custom")).tag(0)
              }.pickerStyle(.inline).labelsHidden()
            }.disabled(!enabled).accessibilityLabel(tr("保留上限", "保留上限", "Keep latest"))
              .accessibilityValue(selection)
          }
          Divider()
          SettingsControl(tr("保留可编辑底图", "保留可編輯底圖", "Keep editable sources")) {
            Toggle("", isOn: $editable).labelsHidden().toggleStyle(.switch).controlSize(.small)
              .disabled(!enabled).help(
                tr(
                  "增加本地占用，黑色遮挡将永久固化。", "會增加本機儲存空間占用，黑色遮蔽將永久固化。",
                  "Uses extra disk space. Black masks are permanent."))
          }
          if custom || !options.contains(limit) {
            Divider()
            HStack {
              TextField(tr("数量", "數量", "Count"), text: $input)
              Button(tr("应用", "套用", "Apply")) { if let n = Int(input), n > 0 { change(n) } }
                .disabled((Int(input) ?? 0) <= 0)
              Button(tr("取消", "取消", "Cancel")) {
                input = String(limit)
                custom = false
              }
            }.disabled(!enabled).settingsRow()
          }
        }.settingsCard()
        Text(
          tr(
            "关闭记录会保留已有截图。降低上限可能删除较早的截图。",
            "關閉記錄會保留現有截圖。降低上限可能會刪除較早的截圖。",
            "Turning off history keeps existing images. Lower limits may remove older screenshots.")
        ).settingsNote()
      }
      VStack(spacing: 0) {
        SettingsControl(tr("当前记录", "目前記錄", "Stored")) {
          Text(
            quantity(ids.count)
              + (bytes.map {
                " · " + ByteCountFormatter.string(fromByteCount: $0, countStyle: .file)
              } ?? "")
          ).foregroundStyle(.secondary)
        }
        Divider()
        HStack {
          Button(tr("清空历史记录…", "清除歷史記錄…", "Clear history…"), role: .destructive) {
            pending = Removal(ids: ids)
          }
          .buttonStyle(.plain).foregroundStyle(Color.red.opacity(0.85)).disabled(ids.isEmpty)
          Spacer(minLength: 16)
          Button(tr("打开截图历史", "開啟截圖歷史", "Show history")) { app.windowsUI.open(true) }
            .buttonStyle(.bordered)
        }.settingsRow()
      }.settingsCard()
      IndexSettings(index: .shared)
    }.confirmRemoval($pending, store: store)
      .onAppear { input = String(limit) }
      .onChange(of: limit) { input = String(limit) }
      .task(id: revision) {
        do {
          let current = try await store.ids()
          guard !Task.isCancelled else { return }
          ids = current
          bytes = nil
          if !current.isEmpty {
            let size = try? await store.storedBytes(current)
            if !Task.isCancelled { bytes = size }
          }
        } catch { Quan.alert(error.localizedDescription) }
      }.onReceive(NotificationCenter.default.publisher(for: .shotsChanged)) { _ in revision += 1 }
  }
}
