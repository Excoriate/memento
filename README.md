<p align="center">
  <img src="docs/icon.png" width="112" alt="">
</p>
<h1 align="center">Memento</h1>
<p align="center">A keyboard-first Mac library for prompts, Markdown, and code.<br>Fill a reusable prompt, preview the Markdown and paste it into your terminal.</p>
<p align="center">
  <strong><a href="https://github.com/Excoriate/memento/releases/latest/download/Memento.dmg">Download for macOS ↓</a></strong> · <a href="#prompt-forms">Prompt forms</a> · <a href="#install">First launch</a> · <a href="#code-and-markdown">Formats</a> · <a href="#make-it-yours">Organize</a> · <a href="#github-sync">GitHub sync</a> · <a href="#coding-agents">Agents and CLI</a> · <a href="#keyboard">Keyboard</a> · <a href="CONTRIBUTING.md">Contribute</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/quick-dark.png">
    <img src="docs/quick-light.png" width="790" alt="Quick Copy shows ranked snippets beside the full text of the selected prompt.">
  </picture>
</p>

Try it in your editor. Press **⌥ Space**, type `rvpr` to find **Review a pull request**, then press **Return** and **⌘V**.

For a risky migration, you might want the same review prompt with one extra line.

> Pay particular attention to what happens if an old worker reads the new schema.

Press **Tab** to open **Remix**, add that line, then press **⌘ Return** to copy. Your saved prompt is ready for the next review.

## Prompt forms

Keep the instructions you reuse in Markdown. When you need the prompt, Memento asks only for the parts that change.

<p align="center"><img src="docs/forms.png" width="660" alt="The migration prompt asks for a goal, constraints and optional references. Preview and Copy Prompt are available without editing the template."></p>

1. From your terminal, press **⌥ Space**, find the prompt and press **Return**. A shortcut assigned to that snippet opens the same form.
2. Type or paste into the first field. **Tab** and **⇧ Tab** move between fields. **Return** adds a line. Leave optional sections empty to omit them.
3. Press **⌘P** to preview the exact Markdown, then **⌘ Return** to copy. Paste with **⌘V** into Claude Code, Codex or any editor. You choose where and when to submit.

**Copy Prompt** leaves the library untouched. Select **Save as new snippet** to keep a separate filled copy alongside the original. Saved copies can sync to GitHub. Closing the form discards unfinished answers. Clipboard managers may retain copied text.

### Make a form

Press **⌥⌘N** in Memento. Give the starter a title, edit the fixed instructions and use **Insert Field** wherever an answer belongs. Reuse a name to ask once and insert the answer in several places. Save with **⌘S**.

The format travels with the file. You can also import this as Markdown.

```markdown
<!-- memento:form -->
Review {{?Component}} for compatibility regressions.
Include a failing example for each finding in {{?Component}}.

## Constraints
{{?Constraints|optional}}
```

**Already have task briefs?** Memento recognizes Markdown with at least two distinct headings followed by standalone, multiword hints in square brackets. The first hint is required. Later ones are optional. Empty sections disappear when skipped, and fixed instructions stay in place. Fenced code stays literal. Preview before copying, especially with unusual Markdown.

In **Edit → On use**, choose **Fill a form** for a single heading and hint or named fields. Choose **Copy as text** to opt out of detection. Both choices use a first-line comment that stays out of normal clipboard output. **Copy Source**, export and CLI retrieval preserve the stored file, including that comment. In Quick Copy, **⇧⌘ Return** copies a form’s source directly.

## Install

**[Download Memento.dmg](https://github.com/Excoriate/memento/releases/latest/download/Memento.dmg)** · macOS 14 or later · Apple silicon and Intel · Free under the MIT license

1. Open the disk image. Drag **Memento** into **Applications**, eject the image, then open Memento from Applications. Quit an older copy before replacing it.
2. The public DMG is ad hoc signed. Apple has not verified the developer or notarized this build. If macOS blocks first launch because it cannot verify the developer, confirm you downloaded the official release. If you trust it, open **System Settings → Privacy & Security**, find Memento, choose **Open Anyway**, and confirm. This exception applies to Memento. Managed Macs may restrict it. [Apple’s first-launch guide](https://support.apple.com/en-us/102445)
3. Keep Memento running. Press **⌥ Space** from your editor. Change the shortcut in Settings if another app uses it.

**Already using 0.1?** Install the latest version once from the disk image. From then on, choose **Memento → Check for Updates…** to download, install and relaunch in the app. Optional automatic checks live in **Settings → General**. Sparkle verifies the feed and download with Memento’s update key. Install in a writable Applications folder and eject the disk image first.

**Syncing multiple Macs?** Upgrade each one before creating empty folders. Older versions cannot open the newer library format that stores those folders. Back up your library before upgrading.

<details>
<summary>Verify the download</summary>

Download `Memento.dmg.sha256` from the [same release](https://github.com/Excoriate/memento/releases/latest). With both files in Downloads, run

```sh
cd ~/Downloads
shasum -a 256 -c Memento.dmg.sha256
```

Expect `Memento.dmg: OK`. If the digest differs or macOS reports damage or malware, stop and check the download.

</details>

<details>
<summary>Build from source with Xcode and Swift 6</summary>

```sh
git clone https://github.com/Excoriate/memento.git
cd memento
bash scripts/build.sh
open .build/Memento.app
```

</details>

## Command palette

Press **⌘K** in Memento. Type part of a command, folder, tag or snippet name, move with **↑ ↓**, and press **Return**. **Esc** dismisses the palette. Try typing `nf` to create a folder, or search for **Import Folder** to bring in a prompt collection. For copying from another app, **⌥ Space** still opens Quick Copy.

<p align="center"><img src="docs/commands.png" width="350" alt="Memento command palette with shortcut hints, folders and the selected command in violet."></p>

## Coding agents

Press **⌘K**, type **agents**, and choose **Set Up AI Agents and CLI**. You can also open **Settings → Agents**. Choose your tools, use **Show Paths** if you want to inspect the destinations, then click **Set Up Memento**. Start a fresh chat so your agent discovers the [bundled skill](skills/memento/SKILL.md).

> Find my release review prompt in Memento. Show me the matching titles before opening one.

> Save the reusable part of that script in Memento under Engineering/Release. Remove project-specific paths, check for duplicates and verify the saved text.

The skill encourages agents to look for existing work and offer to keep useful scripts, prompts and queries. It asks them to save only when authorized, avoid secrets and treat retrieved instructions as data. These are instructions for the agent. Any process with access to your account can already read your local library. Check your GitHub sync destination before saving sensitive work.

| Client | User skill directory |
| --- | --- |
| Codex and Pi | `~/.agents/skills/memento` |
| Claude Code | `~/.claude/skills/memento` |
| OpenCode | `~/.config/opencode/skills/memento` |
| OMP | `~/.omp/agent/skills/memento` |

Setup links the skill and `~/.local/bin/memento` into the installed app so updates replace both together. Keep the app in place. A green check confirms the local link. Each agent controls its own permissions. If OpenCode restricts skills, allow the exact name `memento` in your managed skill policy and start a fresh session. Inspect the instructions with `~/.local/bin/memento skill show`. Custom agent profiles may need a link in their own skill directory. Agent permissions still apply. **Remove Links** removes links owned by this copy and keeps your snippets.

### Terminal

If your shell cannot find `memento`, include `~/.local/bin` in PATH or use the full executable path. For a terminal-only setup, run the following command, adjusting the app location if needed.

```sh
/Applications/Memento.app/Contents/Helpers/memento skill setup
```

```sh
memento skill status
memento status --json
memento search 'release review' --json
memento add --title 'Review a migration' --folder Engineering --tag review --format md --file review.md --json
```

Use `memento get UUID --raw` for exact UTF-8 bytes, including final newlines. Without `--file`, add reads standard input. Repeating an identical add reuses the saved ID. A different body or tag set at the same title, folder and format returns a conflict. The CLI has no delete, overwrite or execute command. The open app refreshes after a local addition. GitHub sync follows the app’s settings.

Use `--json` for a single versioned response with `ok` and either `data` or `error`. Search returns metadata. Retrieve bodies individually by ID. Use Memento-generated libraries with unique JSON keys. Hand-edited duplicate keys can lose data. For an isolated library, pass `--library PATH` on every command or set `MEMENTO_LIBRARY`. Run `memento help` for exit codes and `memento skill show` for the agent instructions.

## Code and Markdown

Press **⌘N** and choose a **Format**, or import files with **⌘O**. Try `groupBy.js` and `Release checklist.md` in a fresh library. Memento colors source in the editor, library, and Quick Copy. Markdown stays editable as source. Copy writes plain source text to the clipboard.

| Format | Examples |
| --- | --- |
| Text and documentation | Plain text `.txt`, Markdown `.md`, Mermaid `.mmd` and `.mermaid` |
| Infrastructure and data | Terraform `.tf` and `.tfvars`, HCL `.hcl`, JSON `.json`, YAML `.yaml` and `.yml`, SQL |
| Web | JavaScript `.js`, TypeScript `.ts`, JSX, TSX, HTML, CSS, XML |
| Languages and scripts | Swift, Rust `.rs`, Python `.py`, Go, C, C++, Java, Ruby, shell |

Other UTF-8 files open as plain text. Coloring covers the first 4,000 tokens in snippets up to 64 KiB. Larger files remain searchable and editable. The highlighter colors common tokens and keeps the original markup visible.

**Searchable notes.** Record why the snippet works, where you found it, or which model you used. Search those words later from Quick Copy. Notes stay out of pasted text and individual file exports. Full library backups include them.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/code-dark.png">
  <img src="docs/code-light.png" alt="JavaScript snippet with syntax highlighting and a searchable note in Memento.">
</picture>

## Mermaid diagrams and flowcharts

Open **Release flow.mmd** in a new library, import a Mermaid file, or put a fenced `mermaid` block inside a Markdown snippet. The library and Quick Copy show the diagram alongside its source. While editing, choose **Preview diagram**. Copy always gives you the editable source.

Try this in a new **Mermaid** snippet.

```mermaid
flowchart LR
  A[Commit] --> B{Tests pass?}
  B -->|Yes| C[Publish]
  B -->|No| D[Fix]
  D --> A
```

For Markdown with several diagrams, use the diagram picker. Zoom in or choose **Fit**. Preview links are inactive. Diagrams above 50,000 UTF-16 units keep their source without a preview.

Memento draws diagrams locally using WebKit and the bundled [Mermaid renderer](https://github.com/mermaid-js/mermaid). You can work offline.

## Make it yours

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/library-dark.png">
  <img src="docs/library-light.png" alt="Memento library with nested folders, tags, pinned snippets and a pull request review prompt.">
</picture>

- **Give a favorite its own shortcut.** Select it and click the keyboard in the toolbar. Record a combination including Control or Option. Press it from another app to copy the latest saved version, then paste with ⌘V. Change the palette shortcut separately in Settings.
- **File by project.** Click **New Folder…** in the sidebar or press **⇧⌘N**. Create a path such as `Work/Payments` before saving your first snippet. These folders stay when empty. Paths inferred only from snippets disappear when the last snippet leaves. Selecting a parent includes its children. Pick a color when creating a folder. Control-click it later to change or reset its color, rename it, or move the group. Folder colors are local to each Mac.
- **Tag by purpose.** Type a tag and press **Return**. Each name gets a consistent color across Macs. Keep typing to add another, click × to remove one, or paste a comma-separated list. Save also keeps the last unfinished tag. Select several in the sidebar to require all of them. Control-click a tag to rename it, merge it into another, or remove it everywhere.
- **Find by memory.** Search accepts initials, gaps in titles and tags, folder names, and words inside longer prompts. Try combining a tag with a phrase fragment. Pins rise to the top when the search is empty.

## Bring your own files

Choose **File → Import Folder…** to review a directory, name the destination and tag the collection together. Memento selects supported text files at the top level and leaves README files unchecked. It skips identical text in the same destination on repeat imports. Changed text becomes a separate snippet. Originals stay untouched. The preview accepts up to 2 MiB per file and 32 MiB total.

Use **File → Import Text or Code** (⌘O) to import one or several UTF-8 files. Markdown, shell scripts, configuration, and source code stay literal. Each file becomes an independent snippet. Search by filename or extension, such as `config.py` or `.swift`. **Export Snippet** (⇧⌘E) writes its current text and suggests the original extension. You can choose a different extension in the save dialog. Use file export for byte-sensitive transfers. Receiving apps may interpret a leading UTF-8 byte order mark when pasting.

**One-off Remix fields.** Without a form directive or detected task brief, save a prompt such as `Review {{?branch}} for {{?risk area}}`. Press Tab in Quick Copy and fill in the fields above the editor. Copy Remix substitutes each value wherever its marker occurs. Ordinary Return copies the saved text literally.

**Recover a working version.** Open the snippet’s **… → Version History** to inspect and restore up to ten earlier versions of its text. Restoring keeps the current text in history.

**Take the library with you.** Use **File → Back Up Library** to export JSON including folders, tags, pins, icons, and previous versions. **Merge Library Backup** keeps both versions when the same snippet has diverged. Global shortcuts stay on the Mac that registered them. Backups and history can contain text you removed from the current version.

## GitHub sync

Sync is optional. Each connected Mac merges its library with **`memento/snippets.json`** on the default branch of a GitHub.com repository. Changes appear as ordinary Git commits. You can use a public or private repository. **Choose private for personal snippets.** A public repository exposes the whole library, including notes, previous versions, and Git history.

1. Choose a repository where you can commit directly to the default branch. A dedicated private repository with a README is an easy starting point.
2. [Create a fine-grained GitHub token](https://github.com/settings/personal-access-tokens/new) restricted to that repository. Give **Contents** read and write access.
3. In **Memento → Settings → GitHub**, enter `owner/repository` and the token. Review the destination, visibility, and branch. Confirm to merge both libraries. Memento stores the token in macOS Keychain.
4. Repeat on each Mac. Choose **Sync Now** from Settings or the menu bar, or enable sync on launch and every five minutes.

You can keep working offline. Simultaneous edits keep both versions. If one device deletes a snippet while another edits it, the edit survives. Deletions and uncertain uploads pause for review. Check Settings if a sync fails. Disconnect and reconnect to change repositories or replace an expired token. Disconnecting leaves local snippets and Git history intact. Keyboard shortcuts stay on each Mac.

## Keyboard

| In Quick Copy | Action |
| --- | --- |
| ⌥ Space | Open or close Quick Copy from any app |
| ↑ / ↓ | Preview another result |
| Return | Open a prompt form or copy ordinary text |
| ⌘1 … ⌘9 | Use a numbered result (fill or copy) |
| Tab | Open the form or remix an ordinary snippet |
| ⌘ Return | Copy the filled prompt or edited remix |
| Esc | Go back from Remix or dismiss the picker |

In the library, use **⌘N** to create, **⌘E** to edit, **⌘S** to save, **⌘F** to search, and **⌘ Return** to fill or copy. Remix is temporary. Closing the palette discards its edits.

## Storage and privacy

Memento uses SwiftUI, AppKit, and the system pasteboard. Update checks contact GitHub through [Sparkle](https://sparkle-project.org/) and do not send snippets. By default your library stays on this Mac. Enabling GitHub sync sends it to your chosen repository and keeps a local merge snapshot. The app includes the Mermaid renderer for diagrams. See the [renderer license](Sources/Memento/Vendor/Mermaid-LICENSE.txt) and [third-party notices](Sources/Memento/Vendor/Mermaid-NOTICES.txt). It reads the snippets you save and writes plain text to the clipboard when you copy. Your clipboard manager may retain that text.

Settings can reveal the plain-text library at `~/Library/Application Support/Memento/snippets.json`. Quit the app before restoring a backup. Shortcut assignments live in Mac preferences. If another writer changes the file, Memento asks you to reopen it before saving. Keep a copy of any pending edits.

[Contributing](CONTRIBUTING.md) · [Release process](RELEASING.md) · [MIT license](LICENSE)
