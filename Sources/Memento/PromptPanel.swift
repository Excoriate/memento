import AppKit
import MementoCore
import SwiftUI

extension Library {
  func newPrompt() {
    newSnippet()
    editing?.fileExtension = "md"
    editing?.body = PromptForm.settingMode(
      .form,
      in: """
        # Task

        {{?Goal}}

        Explain your changes and how you verified them.

        ## Context

        {{?Context|optional}}
        """)
  }

  /// All ordinary copy gestures come here. Raw export and Remix deliberately bypass forms.
  @discardableResult
  func use(
    _ item: Snippet, to board: NSPasteboard = .general,
    origin: NSRunningApplication? = NSWorkspace.shared.frontmostApplication
  ) -> Bool {
    guard let form = PromptForm(snippet: item) else {
      return copy(item, text: PromptForm.settingMode(.automatic, in: item.body), to: board)
    }
    PromptPanel.present(item, form: form, origin: origin) { [weak self] body, save in
      guard let self else { return "The library is closed." }
      return self.finishPrompt(item, body: body, saveCopy: save, to: board)
    }
    return true
  }

  // Copy first. A failed clipboard write must never create a saved copy on each retry.
  func finishPrompt(_ source: Snippet, body: String, saveCopy: Bool, to board: NSPasteboard)
    -> String?
  {
    guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return "Enter a value before copying."
    }
    guard refreshFromDisk(), let current = items.first(where: { $0.id == source.id }),
      current.body.utf8.elementsEqual(source.body.utf8),
      current.fileExtension == source.fileExtension
    else {
      return
        "The template changed or is unavailable. Keep your answers from Preview and reopen the form."
    }
    guard copy(current, text: body, to: board) else {
      return "Couldn’t copy the prompt. Your answers are still here."
    }
    guard saveCopy else { return nil }
    let base = current.title + " · Filled"
    let taken = Set(items.filter { $0.folder == current.folder }.map(\.title))
    var title = base
    var number = 2
    while taken.contains(title) {
      title = "\(base) \(number)"
      number += 1
    }
    var result = Snippet(
      title: title, body: body, tags: current.tags, icon: current.icon,
      folder: current.folder, fileExtension: current.fileExtension)
    // A filled answer can itself contain a complete template or a first-line directive.
    // Escape exactly once so using the saved copy reproduces the original clipboard bytes.
    if PromptForm.mode(in: body) != .automatic || PromptForm(snippet: result) != nil {
      result.body = PromptForm.plainDirective + "\n" + body
    }
    guard save(result, reveal: false) else {
      return "Copied to the clipboard. The library could not save a separate copy. Try again."
    }
    return nil
  }
}

/// One transient draft per template. Switching apps to gather context must not lose answers.
@MainActor final class PromptPanel: NSPanel {
  private static var openForms: [UUID: PromptPanel] = [:]
  private var sourceID: UUID?
  private var origin: NSRunningApplication?
  override var canBecomeKey: Bool { true }

  static func present(
    _ item: Snippet, form: PromptForm, origin: NSRunningApplication?,
    finish: @escaping (String, Bool) -> String?
  ) {
    if let existing = openForms[item.id] {
      existing.origin = origin
      existing.makeKeyAndOrderFront(nil)
      return
    }
    let panel = PromptPanel(
      contentRect: NSRect(x: 0, y: 0, width: 660, height: 580),
      styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
      backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.sourceID = item.id
    panel.origin = origin
    panel.title = "Fill Prompt"
    panel.level = .floating
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    panel.contentMinSize = NSSize(width: 510, height: 420)
    panel.contentView = NSHostingView(
      rootView: PromptFormView(
        item: item, form: form,
        finish: { [weak panel] body, save in
          let error = finish(body, save)
          if error == nil { panel?.close() }
          return error
        }, cancel: { [weak panel] in panel?.close() }))
    openForms[item.id] = panel
    panel.center()
    panel.makeKeyAndOrderFront(nil)
  }

  override func cancelOperation(_ sender: Any?) { close() }

  override func close() {
    let previous = origin
    let wasKey = isKeyWindow
    super.close()
    contentView = nil
    if let sourceID { Self.openForms[sourceID] = nil }
    if wasKey, NSApp.isActive, let previous, previous != .current, !previous.isTerminated {
      NSApp.yieldActivation(to: previous)
      previous.activate()
    }
  }
}
