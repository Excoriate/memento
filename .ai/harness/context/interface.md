# Keyboard, editor and preview

The files below live in `Sources/Memento` unless a different path is given.
Use `Tests/MementoTests` for the app boundary.

## Quick Copy

Trace registration in `HotKey.swift` and `DirectShortcuts.swift`, selection
in `Palette.swift`, and pasteboard writes in `Library.swift`. Ranking lives
in `Sources/MementoCore/Search.swift`. Check `PickerTests`, `ShortcutTests`,
`DirectShortcutTests` and `SearchTests` when changing those paths. Follow the
scratch-document exercise in `CONTRIBUTING.md` to catch focus loss, stale
selection after filtering and accidental changes to saved text.

## Prompt forms

Follow `Library.use` in `PromptPanel.swift` from each copy gesture. The parser
in `Sources/MementoCore/PromptForm.swift` derives fields from the saved source.
`PromptFormView.swift` owns temporary answers. Check `PromptFormTests` and
`PromptWorkflowTests`, then exercise keyboard focus and the clipboard in the
packaged app. Compare against hand-written output, including skipped sections.
Copy Source and CLI retrieval must preserve the original bytes.

## Editor

Follow `Editor.swift`, `SyntaxEditor.swift`, `Syntax.swift` and `Highlight.swift`
for presentation, and `PromptFields.swift` for substitution. Exercise
`SyntaxTests` and `PromptFieldTests`. Paste mixed Unicode and multiline code,
change the language, then copy and compare the bytes. A correct-looking
highlight can mask a changed selection or text range.

## Offline diagrams

`Diagram.swift` and `DiagramPreview.swift` connect source text to a WebKit
view. Check malformed input, navigation and external resource attempts as
well as a valid diagram in `DiagramTests`. Keep rendering local. SwiftPM
loads the renderer from its module bundle during tests, while the app uses
its main bundle. Open the packaged app offline after changes. Follow the
vendor update and license steps in `CONTRIBUTING.md` for renderer upgrades.
