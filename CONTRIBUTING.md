# Contributing to Memento

Open `Package.swift` in Xcode or use the command line on macOS with Swift 6. The app uses Apple frameworks and Swift Package Manager. Run the same checks as GitHub from the repository root.

```sh
python3 .ai/harness/project.py --check
bash scripts/test_harness.sh
swift format lint --strict --recursive Package.swift Sources Tests
swift test
bash scripts/build.sh
open .build/Memento.app
```

Use `swift format --in-place` on files you changed if formatting fails. Include a regression case for behavior changes. For interface changes, include the macOS version, a screenshot, and the keyboard path you exercised.

Before changing Quick Copy, put the caret between two markers in a scratch document. Open the palette, change the query after moving the selection, copy, and paste. Check the exact text and caret location. Repeat with zero results and Escape, then with a one-time remix. Verify that reopening the library shows the original. Check shortcut conflicts with a second assignment.

Exercise the full editor with accessibility inspection active. Type two tags, pressing Return after each. Check that the field keeps focus, remove one chip, type a third tag and save with ⌘S. Reopen to check both remaining names. A delegate test alone misses layout stalls when the first chip appears.

Use ⌘K to create an empty nested folder. Restart before adding anything. Check that the folder survives, then import a directory twice and compare the saved bytes and item count. Check Escape, arrow navigation and Return in the command palette with both matching and empty results.

Use disposable text in issues, screenshots, and tests. Keep personal snippets and signing material out of the repository.

## Offline diagrams

The app ships the classic browser build from `mermaid@12.4.1`. To update it, fetch the official npm tarball with `npm pack --ignore-scripts`, verify the registry integrity digest, and copy `dist/mermaid.min.js`, `LICENSE`, and `THIRD_PARTY_NOTICES` into `Sources/Memento/Vendor` under the existing filenames. Update the version here and review license changes. Run the diagram tests and open a flowchart in the packaged app offline. SwiftPM and the app bundle each need the renderer.
