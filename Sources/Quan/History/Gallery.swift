import Combine
import SwiftUI

final class Thumbnails: ObservableObject {
  let store: Store
  let cache = NSCache<NSString, NSImage>()
  init(_ store: Store) {
    self.store = store
    cache.totalCostLimit = 16 * 1024 * 1024
  }
  @MainActor func get(_ id: String) async -> NSImage? {
    if let hit = cache.object(forKey: id as NSString) { return hit }
    guard !Task.isCancelled, let img = try? await store.load(id, true),
      !Task.isCancelled
    else { return nil }
    let image = NSImage(cgImage: img, size: .zero)
    cache.setObject(image, forKey: id as NSString, cost: img.bytesPerRow * img.height)
    return image
  }
}

enum ShotCommand {
  case edit, recognize, preview, copy, copyFile, external, pin, save, webp, delete
}
struct Gallery: View {
  let environment: AppEnvironment
  let store: Store
  @StateObject private var thumbs: Thumbnails
  init(environment: AppEnvironment = .current, store: Store? = nil) {
    self.environment = environment
    let resolvedStore = store ?? environment.store
    self.store = resolvedStore
    _thumbs = StateObject(wrappedValue: Thumbnails(resolvedStore))
  }
  @State private var query = ""
  @State private var settledQuery = ""
  @FocusState private var searchFocused: Bool
  @AppStorage("disableIndex") var disableIndex = false
  @State private var shots = [Shot]()
  @State private var selection: String?
  @State private var preview = false
  @State private var size = 260.0
  @State private var revision = 0
  @State private var pending: Removal?
  @State private var error: String?
  @State private var displayedQuery: String?
  private var search: HistorySearch {
    HistorySearch(revision: revision, input: query, settled: settledQuery)
  }
  private var loading: Bool { !search.current(displayedQuery) }
  @State private var operation: Task<Void, Never>?
  private var busy: Bool { operation != nil }
  @State private var monitor: Any?
  @State private var columns = 3
  @AppStorage("history") var enabled = true
  @AppStorage(AppLanguage.preferenceKey) var language = AppLanguage.system.rawValue
  var groups: [[Shot]] {
    var list = [[Shot]]()
    for s in shots {
      if list.isEmpty || list.last?.first?.day != s.day { list.append([]) }
      list[list.count - 1].append(s)
    }
    return list
  }
  func heading(_ date: Date?) -> String {
    guard let date else { return tr("history.earlier") }
    if Calendar.current.isDateInToday(date) { return tr("history.today") }
    if Calendar.current.isDateInYesterday(date) { return tr("history.yesterday") }
    return date.formatted(
      Date.FormatStyle(date: .long, time: .omitted).locale(currentLanguage.locale))
  }
  var body: some View {
    let _ = language
    VStack(spacing: 0) {
      HStack(spacing: 14) {
        Text(tr("history.history")).font(.title2.bold())
        Text(loading ? "…" : quantity(shots.count)).foregroundStyle(.secondary)
        Spacer()
        if !preview && !disableIndex {
          HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(tr("history.search_screenshot_text"), text: $query)
              .textFieldStyle(.plain).focused($searchFocused)
              .onSubmit { searchFocused = false }
            if !query.isEmpty {
              Button {
                query = ""
              } label: {
                Image(systemName: "xmark.circle.fill")
              }.buttonStyle(.plain)
            }
          }.padding(.horizontal, 8).padding(.vertical, 5)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8)).frame(
              minWidth: 100, idealWidth: 210, maxWidth: 270)
        }
        if busy { ProgressView().controlSize(.small) }
        if preview {
          Button(tr("history.back_to_grid")) { preview = false }
        } else {
          Image(systemName: "minus")
          Slider(value: $size, in: 170...400).frame(width: 125).accessibilityLabel(
            tr("history.thumbnail_size"))
          Image(systemName: "plus")
        }
        Menu {
          Button(tr("history.refresh")) { revision += 1 }
          Button(tr("history.clear_history"), role: .destructive) {
            pending = Removal(ids: shots.map(\.id))
          }.disabled(loading || shots.isEmpty || !query.isEmpty)
        } label: {
          Image(systemName: "ellipsis.circle").font(.title3)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      }.padding(18)
      Divider()
      if !enabled {
        HStack {
          Text(
            tr("history.history_is_paused_existing"))
          Button(tr("history.enable_history")) { enabled = true }
        }.padding(8)
      }
      if loading {
        ProgressView().frame(maxHeight: .infinity)
      } else if let error {
        ContentUnavailableView {
          Label(error, systemImage: "exclamationmark.triangle")
        } actions: {
          Button(tr("history.retry")) { revision += 1 }
        }
      } else if shots.isEmpty {
        ContentUnavailableView(
          query.isEmpty
            ? tr("history.no_screenshots") : tr("history.no_matches"),
          systemImage: "photo.on.rectangle",
          description: Text(
            query.isEmpty
              ? tr("history.your_finished_captures_will")
              : tr("history.try_another_term_or")))
      } else if preview, let selection {
        ShotPreview(store: store, id: selection, action: { act($0, selection) }, move: move).id(
          selection)
      } else {
        grid
      }
    }.background(Color(nsColor: .windowBackgroundColor))
      .environment(\.locale, AppLanguage.resolve(selection: AppLanguage(rawValue: language) ?? .system).locale)
      .confirmRemoval($pending, store: store, preferences: environment.preferences)
      .task(id: query) {
        if !query.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
        if !Task.isCancelled { settledQuery = query }
      }
      .task(id: search) {
        guard search.ready else { return }
        do {
          let result = try await store.search(settledQuery)
          try Task.checkCancellation()
          error = nil
          shots = result
          if !result.contains(where: { $0.id == selection }) {
            selection = result.first?.id
            preview = false
          }
        } catch {
          if Task.isCancelled { return }
          self.error = error.localizedDescription
        }
        displayedQuery = settledQuery
      }
      .onReceive(NotificationCenter.default.publisher(for: .shotsChanged)) { _ in
        thumbs.cache.removeAllObjects()
        displayedQuery = nil
        revision += 1
      }
      .onReceive(NotificationCenter.default.publisher(for: .indexChanged)) { _ in
        if !settledQuery.isEmpty { revision += 1 }
      }
      .onReceive(NotificationCenter.default.publisher(for: .historyQuery)) { note in
        environment.agent.pendingQuery = nil
        if let value = note.object as? String, !disableIndex {
          preview = false
          query = value
          searchFocused = true
        }
      }
      .onChange(of: disableIndex) {
        query = ""
        settledQuery = ""
        revision += 1
      }
      .onAppear {
        if let value = environment.agent.pendingQuery, !disableIndex {
          query = value
          searchFocused = true
          environment.agent.pendingQuery = nil
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
          guard let w = e.window, w === NSApp.keyWindow,
            w.identifier?.rawValue == "QuanPaste.History",
            pending == nil
          else { return e }
          return handle(e) ? nil : e
        }
      }.onDisappear {
        if let monitor { NSEvent.removeMonitor(monitor) }
        operation?.cancel()
        thumbs.cache.removeAllObjects()
      }
  }
  var grid: some View {
    GeometryReader { geo in
      let count = max(1, Int((geo.size.width - 24) / (size + 14)))
      ScrollViewReader { proxy in
        ScrollView {
          LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: count), spacing: 16
          ) {
            ForEach(groups, id: \.first?.id) { group in
              Section {
                ForEach(group) { shot in
                  ShotTile(
                    shot: shot, query: settledQuery, thumbs: thumbs, selected: selection == shot.id,
                    select: { selection = shot.id }, action: { act($0, shot.id) }
                  ).id(shot.id)
                }
              } header: {
                HStack {
                  Text(heading(group.first?.date)).font(.headline)
                  Spacer()
                  Text(quantity(group.count)).foregroundStyle(.secondary)
                }
              }
            }
          }.padding(20)
        }.onChange(of: count, initial: true) { columns = count }
          .onChange(of: selection, initial: true) { if let selection { proxy.scrollTo(selection) } }
      }
    }
  }
  func move(_ step: Int) {
    guard let i = shots.firstIndex(where: { $0.id == selection }) else { return }
    selection = shots[min(shots.count - 1, max(0, i + step))].id
  }
  func vertical(_ step: Int) {
    let rows = groups.flatMap { group in
      stride(from: 0, to: group.count, by: columns).map {
        Array(group[$0..<min(group.count, $0 + columns)])
      }
    }
    guard let r = rows.firstIndex(where: { $0.contains(where: { $0.id == selection }) }),
      rows.indices.contains(r + step),
      let c = rows[r].firstIndex(where: { $0.id == selection })
    else { return }
    selection = rows[r + step][min(c, rows[r + step].count - 1)].id
  }
  func handle(_ e: NSEvent) -> Bool {
    if e.keyCode == 3,
      e.modifierFlags.intersection([.command, .control, .option, .shift]) == .command, !disableIndex
    {
      preview = false
      searchFocused = true
      return true
    }
    if searchFocused || e.window?.firstResponder is NSTextView {
      if e.keyCode == 53 {
        query = ""
        searchFocused = false
        return true
      }
      return false
    }
    if e.keyCode == 53 {
      if preview { preview = false } else { environment.agent.windowsUI.dismissHistory() }
      return true
    }
    guard !loading, let selection, error == nil else { return false }
    let mods = e.modifierFlags.intersection([.command, .control, .option, .shift])
    let command = LocalBinding.match("history", e, prefs: environment.preferences)
    if command == "history.copy" {
      act(.copy, selection)
    } else if command == "history.save" {
      act(.save, selection)
    } else if command == "history.preview" {
      act(.preview, selection)
    } else if command == "history.pin" {
      act(.pin, selection)
    } else if mods.isEmpty {
      switch e.keyCode {
      case 123: move(-1)
      case 124: move(1)
      case 125: vertical(1)
      case 126: vertical(-1)
      case 36, 76: act(.copy, selection)
      case 51, 117: act(.delete, selection)
      default: return false
      }
    } else {
      return false
    }
    return true
  }
  func act(_ command: ShotCommand, _ id: String) {
    guard !busy, !loading, error == nil else { return }
    selection = id
    if command == .preview {
      preview.toggle()
      return
    }
    if command == .delete {
      pending = Removal(ids: [id])
      return
    }
    operation = Task { @MainActor in
      defer { operation = nil }
      do {
        if command == .edit, let snapshot = try await store.editable(id) {
          try Task.checkCancellation()
          if let editor = environment.agent.edit(snapshot.document) {
            editor.sourceID = id
            editor.frameStyle = snapshot.metadata.frame
            environment.agent.windowsUI.dismissHistory()
          }
          return
        }
        let image = try await store.load(id)
        try Task.checkCancellation()
        if command == .edit {
          if let editor = environment.agent.edit(ImageDocument(source: image)) {
            editor.sourceID = id
            editor.frameStyle = FrameStyle.plain
            environment.agent.windowsUI.dismissHistory()
          }
          return
        }
        if command == .recognize {
          RecognitionPanel.shared.show(image, pasteboard: environment.pasteboard)
          return
        }
        if command == .save || command == .webp {
          var config = Export(environment: environment)
          if command == .webp { config.format = "WEBP" }
          guard
            let url = try await config.saveAs(
              image, store: store, preferences: environment.preferences,
              defaultPicturesPath: environment.picturesPath)
          else { return }
          try Task.checkCancellation()
          NSWorkspace.shared.activateFileViewerSelecting([url])
          return
        }
        let display = NSImage(cgImage: image, size: .zero)
        if command == .pin {
          environment.agent.pin(display).sourceID = id
        } else if command == .external {
          guard let target = ImageTransfer.target(preferences: environment.preferences) else {
            return
          }
          try await ImageTransfer.open(
            image, with: target, preferences: environment.preferences,
            directory: environment.transfersDirectory)
        } else {
          try await ImageTransfer.copy(
            image, withFile: command == .copyFile, preferences: environment.preferences,
            directory: environment.transfersDirectory, to: environment.pasteboard)
        }
        environment.agent.windowsUI.dismissHistory()
      } catch { if !Task.isCancelled { Quan.alert(error.localizedDescription) } }
    }
  }
}

struct ShotActions: View {
  let action: (ShotCommand) -> Void
  var body: some View {
    Button(tr("history.edit")) { action(.edit) }
    Button(tr("history.recognize_text_and_codes")) { action(.recognize) }
    Button(tr("advanced.preview")) { action(.preview) }
    Button(tr("advanced.copy")) { action(.copy) }
    Button(tr("advanced.pin")) { action(.pin) }
    Divider()
    Button(tr("history.copy_image_and_file")) { action(.copyFile) }
    Button(tr("history.open_in_external_app")) { action(.external) }
    Button(tr("history.save_in_default_format")) { action(.save) }
    Button(tr("history.save_as_webp")) { action(.webp) }
    Divider()
    Button(tr("history.delete"), role: .destructive) { action(.delete) }
  }
}
struct ShotTile: View {
  let shot: Shot
  let query: String
  func highlight(_ input: String) -> AttributedString {
    var result = AttributedString(input)
    if let range = result.range(of: HistorySearch.normalize(query), options: .caseInsensitive) {
      result[range].backgroundColor = Color.yellow.opacity(0.45)
    }
    return result
  }
  let thumbs: Thumbnails
  let selected: Bool
  let select: () -> Void
  let action: (ShotCommand) -> Void
  @State private var image: NSImage?
  @State private var missing = false
  @State private var hover = false
  @Environment(\.accessibilityReduceMotion) var reduced
  var body: some View {
    VStack(spacing: 6) {
      Color.secondary.opacity(0.08).aspectRatio(1.56, contentMode: .fit)
        .overlay {
          if let image {
            Image(nsImage: image).resizable().scaledToFit()
          } else if missing {
            Text(tr("history.preview_unavailable"))
          } else {
            ProgressView().controlSize(.small)
          }
        }.clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
          RoundedRectangle(cornerRadius: 10).stroke(
            selected ? Color.accentColor : Color.secondary.opacity(0.18),
            lineWidth: selected ? 2 : 1)
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { action(.preview) }
        .onTapGesture { select() }
        .overlay(alignment: .bottomTrailing) {
          if selected || hover {
            HStack(spacing: 12) {
              Button {
                action(.copy)
              } label: {
                Image(systemName: "doc.on.doc")
              }.help(tr("advanced.copy"))
              Button {
                action(.pin)
              } label: {
                Image(systemName: "pin")
              }.help(tr("advanced.pin"))
              Menu {
                ShotActions(action: action)
              } label: {
                Image(systemName: "ellipsis")
              }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }.buttonStyle(.plain).padding(9).background(.regularMaterial, in: Capsule()).padding(8)
          }
        }
      if let snippet = shot.snippet {
        Text(highlight(snippet)).font(.caption).lineLimit(2).frame(
          maxWidth: .infinity, alignment: .leading)
      }
      Text(shot.date?.formatted(date: .omitted, time: .shortened) ?? "—").font(
        .caption.monospacedDigit()
      ).foregroundStyle(.secondary)
    }.contextMenu { ShotActions(action: action) }
      .onHover { hover = $0 }.animation(reduced ? nil : .easeOut(duration: 0.12), value: hover)
      .task(id: shot.id) {
        let result = await thumbs.get(shot.id)
        if !Task.isCancelled {
          image = result
          missing = result == nil
        }
      }.onDisappear { image = nil }
  }
}

struct ShotPreview: View {
  let store: Store
  let id: String
  let action: (ShotCommand) -> Void
  let move: (Int) -> Void
  @State private var image: NSImage?
  @State private var zoom = 1.0
  @State private var fitWidth = false
  @State private var failed = false
  var body: some View {
    VStack {
      GeometryReader { g in
        if let image {
          let height =
            fitWidth ? g.size.width * image.size.height / max(1, image.size.width) : g.size.height
          ScrollView([.horizontal, .vertical]) {
            Image(nsImage: image).resizable().scaledToFit().frame(
              width: g.size.width * zoom, height: height * zoom
            )
            .onTapGesture(count: 2) { action(.preview) }
          }
        } else if failed {
          ContentUnavailableView(
            tr("history.original_unavailable"), systemImage: "photo")
        } else {
          ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
      HStack {
        Button {
          move(-1)
        } label: {
          Image(systemName: "chevron.left")
        }
        Button {
          move(1)
        } label: {
          Image(systemName: "chevron.right")
        }
        Spacer()
        Button(fitWidth ? tr("history.fit_image") : tr("history.fit_width")) {
          fitWidth.toggle()
          zoom = 1
        }
        Image(systemName: "magnifyingglass")
        Slider(value: $zoom, in: 1...6).frame(width: 140)
        Spacer()
        Button(tr("advanced.copy")) { action(.copy) }
        Button(tr("advanced.pin")) { action(.pin) }
        Menu {
          ShotActions(action: action)
        } label: {
          Image(systemName: "ellipsis")
        }.menuIndicator(.hidden).fixedSize()
      }.padding()
    }.task(id: id) {
      do {
        let img = try await store.load(id)
        if !Task.isCancelled { image = NSImage(cgImage: img, size: .zero) }
      } catch { failed = true }
    }
  }
}
