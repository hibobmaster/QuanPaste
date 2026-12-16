import SwiftUI

func quantity(_ n: Int) -> String {
  tr(n == 1 ? "history.count.one" : "history.count.other", n)
}

struct Removal {
  let ids: [String]
  var limit: Int? = nil
}
extension View {
  func confirmRemoval(
    _ pending: Binding<Removal?>, store: Store,
    preferences: UserDefaults = AppEnvironment.current.preferences
  ) -> some View {
    alert(
      tr("history.permanently_delete_screenshots"),
      isPresented: Binding(
        get: { pending.wrappedValue != nil }, set: { if !$0 { pending.wrappedValue = nil } }),
      presenting: pending.wrappedValue
    ) { request in
      Button(tr("history.delete"), role: .destructive) {
        Task { @MainActor in
          defer { NotificationCenter.default.post(name: .shotsChanged, object: nil) }
          do {
            try await store.deleteConfirmed(request.ids, keeping: request.limit)
            if let limit = request.limit { preferences.set(limit, forKey: "limit") }
          } catch {
            Quan.alert(
              tr("history.history_changed_or_deletion"))
          }
        }
      }
      Button(tr("recipe.cancel"), role: .cancel) {}
    } message: { r in
      Text(
        (r.limit.map { tr("history.keep_the_latest") + quantity($0) + " · " } ?? "")
          + tr("history.delete_2") + quantity(r.ids.count)
          + tr("history.this_cannot_be_undone")
      )
    }
  }
}

struct HistorySettings: View {
  var environment: AppEnvironment = .current
  var store: Store
  init(environment: AppEnvironment = .current, store: Store? = nil) {
    self.environment = environment
    self.store = store ?? environment.store
  }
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
          SettingsControl(tr("history.keep_screenshots_locally")) {
            Toggle("", isOn: $enabled).toggleStyle(.switch).labelsHidden()
              .controlSize(.small).accessibilityLabel(
                tr("history.keep_screenshots_locally"))
          }
          Divider()
          SettingsControl(tr("history.keep_latest")) {
            let isCustom = custom || !options.contains(limit)
            let selection = isCustom ? tr("history.custom") : quantity(limit)
            Picker(
              tr("history.keep_latest"),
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
              Text(tr("history.custom")).tag(0)
            }.labelsHidden().fixedSize().disabled(!enabled)
              .accessibilityLabel(tr("history.keep_latest"))
              .accessibilityValue(selection)
          }
          Divider()
          SettingsControl(tr("history.keep_editable_sources")) {
            Toggle("", isOn: $editable).labelsHidden().toggleStyle(.switch).controlSize(.small)
              .disabled(!enabled).help(
                tr("history.uses_extra_disk_space"))
          }
          if custom || !options.contains(limit) {
            Divider()
            HStack {
              TextField(tr("history.count"), text: $input)
              Button(tr("history.apply")) { if let n = Int(input), n > 0 { change(n) } }
                .disabled((Int(input) ?? 0) <= 0)
              Button(tr("recipe.cancel")) {
                input = String(limit)
                custom = false
              }
            }.disabled(!enabled).settingsRow()
          }
        }.settingsCard()
        Text(
          tr("history.turning_off_history_keeps")
        ).settingsNote()
      }
      VStack(spacing: 0) {
        SettingsControl(tr("history.stored")) {
          Text(
            quantity(ids.count)
              + (bytes.map {
                " · " + ByteCountFormatter.string(fromByteCount: $0, countStyle: .file)
              } ?? "")
          ).foregroundStyle(.secondary)
        }
        Divider()
        HStack {
          Button(tr("history.clear_history_2"), role: .destructive) {
            pending = Removal(ids: ids)
          }
          .buttonStyle(.plain).foregroundStyle(Color.red.opacity(0.85)).disabled(ids.isEmpty)
          Spacer(minLength: 16)
          Button(tr("history.show_history")) { environment.agent.windowsUI.open(true) }
            .buttonStyle(.bordered)
        }.settingsRow()
      }.settingsCard()
      IndexSettings(index: environment.historyIndex)
    }.confirmRemoval($pending, store: store, preferences: environment.preferences)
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
