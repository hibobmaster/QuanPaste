import AppKit

/// An accessory app has no Edit menu to dispatch the standard text commands.
/// Consume them only while a text control actually has keyboard focus.
@MainActor enum TextCommands {
  static func handle(
    _ event: NSEvent, in view: NSTextView, board: NSPasteboard = AppEnvironment.current.pasteboard
  )
    -> Bool
  {
    let mods = event.modifierFlags.intersection([.command, .option, .shift, .control])
    guard event.type == .keyDown, view.isSelectable,
      mods == .command || (mods == [.command, .shift] && event.keyCode == 6)
    else { return false }
    switch event.keyCode {
    case 0: view.selectAll(nil)
    case 8, 7:
      guard view.selectedRange().length > 0, event.keyCode != 7 || view.isEditable else {
        return true
      }
      let text = (view.string as NSString).substring(with: view.selectedRange())
      board.clearContents()
      if board.setString(text, forType: .string), event.keyCode == 7 { view.delete(nil) }
    case 9:
      if view.isEditable, let value = board.string(forType: .string) {
        view.insertText(value, replacementRange: view.selectedRange())
      }
    case 6:
      if view.isEditable {
        if mods.contains(.shift) { view.undoManager?.redo() } else { view.undoManager?.undo() }
      }
    default: return false
    }
    return true
  }
}
