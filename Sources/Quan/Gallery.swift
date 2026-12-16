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
  let store: Store
  @StateObject private var thumbs: Thumbnails
  init(store: Store = .shared) {
    self.store = store
    _thumbs = StateObject(wrappedValue: Thumbnails(store))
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
    guard let date else { return tr("更早", "更早", "Earlier") }
    if Calendar.current.isDateInToday(date) { return tr("今天", "今天", "Today") }
    if Calendar.current.isDateInYesterday(date) { return tr("昨天", "昨天", "Yesterday") }
    return date.formatted(
      Date.FormatStyle(date: .long, time: .omitted).locale(currentLanguage.locale))
  }
  var body: some View {
    let _ = language
    VStack(spacing: 0) {
      HStack(spacing: 14) {
        Text(tr("截图历史", "截圖歷史", "History")).font(.title2.bold())
        Text(loading ? "…" : quantity(shots.count)).foregroundStyle(.secondary)
        Spacer()
        if !preview && !disableIndex {
          HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(tr("搜索截图文字", "搜尋截圖文字", "Search screenshot text"), text: $query)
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
          Button(tr("返回图库", "返回圖庫", "Back to grid")) { preview = false }
        } else {
          Image(systemName: "minus")
          Slider(value: $size, in: 170...400).frame(width: 125).accessibilityLabel(
            tr("缩略图大小", "縮圖大小", "Thumbnail size"))
          Image(systemName: "plus")
        }
        Menu {
          Button(tr("刷新", "重新整理", "Refresh")) { revision += 1 }
          Button(tr("清空历史记录", "清除歷史記錄", "Clear history"), role: .destructive) {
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
            tr(
              "已暂停记录，已有截图仍保留", "已暫停記錄，現有截圖仍保留",
              "History is paused. Existing screenshots are kept."))
          Button(tr("开启记录", "開啟記錄", "Enable history")) { enabled = true }
        }.padding(8)
      }
      if loading {
        ProgressView().frame(maxHeight: .infinity)
      } else if let error {
        ContentUnavailableView {
          Label(error, systemImage: "exclamationmark.triangle")
        } actions: {
          Button(tr("重试", "重試", "Retry")) { revision += 1 }
        }
      } else if shots.isEmpty {
        ContentUnavailableView(
          query.isEmpty
            ? tr("暂无截图", "尚無截圖", "No screenshots") : tr("无匹配截图", "無符合截圖", "No matches"),
          systemImage: "photo.on.rectangle",
          description: Text(
            query.isEmpty
              ? tr("完成截图后可在这里快速复用", "完成截圖後可在此快速重複使用", "Your finished captures will appear here.")
              : tr(
                "尝试其他关键词或检查索引进度。", "請嘗試其他關鍵字或檢查索引進度。",
                "Try another term or check indexing progress.")))
      } else if preview, let selection {
        ShotPreview(store: store, id: selection, action: { act($0, selection) }, move: move).id(
          selection)
      } else {
        grid
      }
    }.background(Color(nsColor: .windowBackgroundColor))
      .environment(\.locale, AppLanguage.resolve(selection: AppLanguage(rawValue: language) ?? .system).locale)
      .confirmRemoval($pending, store: store)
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
        app.pendingQuery = nil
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
        if let value = app.pendingQuery, !disableIndex {
          query = value
          searchFocused = true
          app.pendingQuery = nil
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
      if preview { preview = false } else { app.windowsUI.dismissHistory() }
      return true
    }
    guard !loading, let selection, error == nil else { return false }
    let mods = e.modifierFlags.intersection([.command, .control, .option, .shift])
    let command = LocalBinding.match("history", e)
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
          if let editor = app.edit(snapshot.document) {
            editor.sourceID = id
            editor.frameStyle = snapshot.metadata.frame
            app.windowsUI.dismissHistory()
          }
          return
        }
        let image = try await store.load(id)
        try Task.checkCancellation()
        if command == .edit {
          if let editor = app.edit(ImageDocument(source: image)) {
            editor.sourceID = id
            editor.frameStyle = FrameStyle.plain
            app.windowsUI.dismissHistory()
          }
          return
        }
        if command == .recognize {
          RecognitionPanel.shared.show(image)
          return
        }
        if command == .save || command == .webp {
          var config = Export()
          if command == .webp { config.format = "WEBP" }
          guard let url = try await config.saveAs(image, store: store) else { return }
          try Task.checkCancellation()
          NSWorkspace.shared.activateFileViewerSelecting([url])
          return
        }
        let display = NSImage(cgImage: image, size: .zero)
        if command == .pin {
          app.pin(display).sourceID = id
        } else if command == .external {
          guard let target = ImageTransfer.target() else { return }
          try await ImageTransfer.open(image, with: target)
        } else {
          try await ImageTransfer.copy(image, withFile: command == .copyFile)
        }
        app.windowsUI.dismissHistory()
      } catch { if !Task.isCancelled { Quan.alert(error.localizedDescription) } }
    }
  }
}

struct ShotActions: View {
  let action: (ShotCommand) -> Void
  var body: some View {
    Button(tr("继续编辑", "繼續編輯", "Edit")) { action(.edit) }
    Button(tr("识别文字与条码", "辨識文字與條碼", "Recognize text and codes")) { action(.recognize) }
    Button(tr("预览", "預覽", "Preview")) { action(.preview) }
    Button(tr("复制", "複製", "Copy")) { action(.copy) }
    Button(tr("贴图", "貼圖", "Pin")) { action(.pin) }
    Divider()
    Button(tr("复制图片和文件", "複製圖片與檔案", "Copy image and file")) { action(.copyFile) }
    Button(tr("用外部应用打开", "以外部 App 開啟", "Open in external app")) { action(.external) }
    Button(tr("保存为默认格式", "儲存為預設格式", "Save in default format")) { action(.save) }
    Button(tr("保存为 WebP", "儲存為 WebP", "Save as WebP")) { action(.webp) }
    Divider()
    Button(tr("删除", "刪除", "Delete"), role: .destructive) { action(.delete) }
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
            Text(tr("缩略图不可用", "縮圖無法使用", "Preview unavailable"))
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
              }.help(tr("复制", "複製", "Copy"))
              Button {
                action(.pin)
              } label: {
                Image(systemName: "pin")
              }.help(tr("贴图", "貼圖", "Pin"))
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
            tr("原图不可用", "原圖無法使用", "Original unavailable"), systemImage: "photo")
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
        Button(fitWidth ? tr("适合窗口", "符合視窗", "Fit image") : tr("适合宽度", "符合寬度", "Fit width")) {
          fitWidth.toggle()
          zoom = 1
        }
        Image(systemName: "magnifyingglass")
        Slider(value: $zoom, in: 1...6).frame(width: 140)
        Spacer()
        Button(tr("复制", "複製", "Copy")) { action(.copy) }
        Button(tr("贴图", "貼圖", "Pin")) { action(.pin) }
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
