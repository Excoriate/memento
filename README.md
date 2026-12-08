<p align="center">
  <img src="docs/icon.png" width="112" alt="">
</p>
<h1 align="center">Memento</h1>
<p align="center">Keep the prompts, commands, and code you reach for every day.<br>Find one from any Mac app, tweak it for the task, and paste.</p>
<p align="center">
  <a href="#install">Install</a> · <a href="#make-it-yours">Organize</a> · <a href="#keyboard">Keyboard</a> · <a href="CONTRIBUTING.md">Contribute</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/quick-dark.png">
    <img src="docs/quick-light.png" width="790" alt="Quick Copy shows ranked snippets beside the full text of the selected prompt.">
  </picture>
</p>

Try it in your editor. Press **⌥ Space**, type `rvpr` to find **Review a pull request**, then press **Return** and **⌘V**. Five editable examples come with the first launch.

For a risky migration, you might want the same review prompt with one extra line.

> Pay particular attention to what happens if an old worker reads the new schema.

Press **Tab** to open **Remix**, add that line, then press **⌘ Return** to copy. Your saved prompt is ready for the next review.

## Install

Memento targets macOS 14 or later. Memento is in early development. The first downloadable app is waiting for Apple signing and notarization.

**Build today** with Xcode and its Swift 6 toolchain selected.

```sh
git clone https://github.com/Excoriate/memento.git
cd memento
bash scripts/build.sh
open .build/Memento.app
```

To open it from Spotlight, quit Memento and drag `.build/Memento.app` into Applications. You can open the build directory with `open .build`.

**Download from GitHub** once a notarized build is available. Open [Releases](https://github.com/Excoriate/memento/releases), download **Memento.zip**, unzip it, and drag **Memento** to Applications. Open it and keep it running. The stack in the menu bar brings the library back when its window is closed.

## Make it yours

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/library-dark.png">
  <img src="docs/library-light.png" alt="Memento library with nested folders, tags, pinned snippets and a pull request review prompt.">
</picture>

- **Give a favorite its own shortcut.** Select it and click the keyboard in the toolbar. Record a combination including Control or Option. Press it from another app to copy the latest saved version, then paste with ⌘V. Change the palette shortcut separately in Settings.
- **File by project.** Enter a path such as `Work/Payments` when editing a snippet. Folders appear as you use them and disappear when empty. Selecting a parent includes its children. Control-click a folder to rename or move the whole group.
- **Tag by purpose.** Add comma-separated tags or choose existing ones. Select several in the sidebar to require all of them. Control-click a tag to rename it, merge it into another, or remove it everywhere.
- **Find by memory.** Search accepts initials, gaps in titles and tags, folder names, and words inside longer prompts. Try combining a tag with a phrase fragment. Pins rise to the top when the search is empty.

## Bring your own files

Use **File → Import Text or Code** (⌘O) to import one or several UTF-8 files. Markdown, shell scripts, configuration, and source code stay literal. Each file becomes an independent snippet. Search by filename or extension, such as `config.py` or `.swift`. **Export Snippet** (⇧⌘E) writes its current text and suggests the original extension. You can choose a different extension in the save dialog.

**Reusable fields.** Save a prompt such as `Review {{?branch}} for {{?risk area}}`. Press Tab in Quick Copy and fill in the fields above the editor. Copy Remix substitutes each value wherever its marker occurs. Ordinary Return copies the saved text literally.

**Recover a working version.** Open the snippet’s **… → Version History** to inspect and restore up to ten earlier versions of its text. Restoring keeps the current text in history.

**Take the library with you.** Use **File → Back Up Library** to export JSON including folders, tags, pins, icons, and previous versions. **Merge Library Backup** keeps both versions when the same snippet has diverged. Global shortcuts stay on the Mac that registered them. Backups and history can contain text you removed from the current version.

## Keyboard

| In Quick Copy | Action |
| --- | --- |
| ⌥ Space | Open or close Quick Copy from any app |
| ↑ / ↓ | Preview another result |
| Return | Copy the selection and dismiss |
| ⌘1 … ⌘9 | Copy a numbered result |
| Tab | Remix the selected snippet |
| ⌘ Return | Copy the edited remix |
| Esc | Go back from Remix or dismiss the picker |

In the library, use **⌘N** to create, **⌘E** to edit, **⌘S** to save, **⌘F** to search, and **⌘ Return** to copy. Remix is temporary. Closing the palette discards its edits.

## What stays on your Mac

Memento uses SwiftUI, AppKit, and the system pasteboard. It runs locally with zero external package dependencies. It reads the snippets you save and writes plain text to the clipboard when you copy. Your clipboard manager may retain that text.

Settings can reveal the plain-text library at `~/Library/Application Support/Memento/snippets.json`. Quit the app before restoring a backup. Shortcut assignments live in Mac preferences. If another writer changes the file, Memento asks you to reopen it before saving. Keep a copy of any pending edits.

[Contributing](CONTRIBUTING.md) · [Release process](RELEASING.md) · [MIT license](LICENSE)
