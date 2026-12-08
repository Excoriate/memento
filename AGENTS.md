<!-- Generated section below. Edit .ai/harness sources and run python3 .ai/harness/project.py --write. -->
<!-- Registry proof ceilings only. Runtime delivery depends on the installed client and configuration. -->
<!-- three-file-loadsets: codex/AGENTS.md=Tier B claim="model-visible prompt input contains carrier bytes"; omp/AGENTS.md=Tier A claim="serialized provider-bound effective context arrived"; opencode/AGENTS.md=Tier C claim="root AGENTS.md is the documented V2 instruction carrier; presence and drift mechanically detected; provider-bound arrival not runtime-proven"; pi/AGENTS.md=Tier A claim="serialized provider-bound effective context arrived" -->
<!-- THREE_FILE_CORE_PROJECTION_BEGIN -->
<!-- core-source: .ai/harness/AGENTS.md sha256=4b654dc86d63b43ceaafef81bb84447d557459f9acd5d67f00ff6bb985c2c136 -->
# Working on Memento

Start with the behavior the user can observe. Trace it from the entry point
to the stored bytes, clipboard, or packaged app. Check a failure case that
would distinguish the proposed fix from the current behavior. Report which
paths you exercised and which still need a Mac, a second device, or credentials.
<!-- core-end: .ai/harness/AGENTS.md -->
<!-- core-source: .ai/harness/rules/RULES.md sha256=3619e93812d7c95092209d118e06c5b3624ef197ce12e7185d45cf27ca38b39e -->
## Setup and repository structure

Memento is a local snippet library for macOS 14 and later. Use Swift 6 from
the repository root. `Package.swift` defines two production targets. Put
format, search and merge behavior in `Sources/MementoCore`. Keep SwiftUI,
AppKit, WebKit, Keychain and GitHub integration in `Sources/Memento`.
Each target has a matching suite under `Tests`.

## Build and test

Read the relevant route below before editing. Paths start at the repository
root. For a behavior change, add a regression case and run the affected suite
first, for example `swift test --filter SnippetFileTests`. Before handoff,
run the checks in `.github/workflows/ci.yml` and report any omissions.

```sh
python3 .ai/harness/project.py --check
bash scripts/test_harness.sh
swift format lint --strict --recursive Package.swift Sources Tests
swift test
bash scripts/build.sh
```

Follow `CONTRIBUTING.md` for keyboard, screenshot and offline renderer checks.
The build script stages a locally signed `.build/Memento.app`. Exercise that
bundle for resource or window changes. For release work, follow `RELEASING.md`
and check the downloaded artifact separately.

## Data safety

Use synthetic snippets, temporary libraries and stubbed transport for tests.
Treat imported text, diagrams and remote JSON as untrusted data. Do not include
private libraries, clipboard contents, tokens or signing material in logs or
patches. Get explicit permission before using a live sync destination,
changing a personal library or publishing a release.

## Updating these instructions

Edit the sources identified in the HTML comments under `.ai/harness`.
Run `python3 .ai/harness/project.py --write` to refresh the editor copies,
then `python3 .ai/harness/project.py --check` to check parity and route targets.
<!-- core-end: .ai/harness/rules/RULES.md -->
<!-- core-source: .ai/harness/context/routes.md sha256=d57d0327f797c3264b9ce5dd533c57607f48bb01cccb088338dbfe1af3097668 -->
# Task routes

```tsv
route_id	source_ref	kind
project.vocabulary	.ai/harness/GLOSSARY.md	fact
library-and-sync	.ai/harness/context/storage.md	fact
quick-copy-editor-and-diagrams	.ai/harness/context/interface.md	fact
ci	.github/workflows/ci.yml	runtime
bundle	scripts/build.sh	runtime
test-a-change	.ai/harness/skills/cbharness-test-change.md	fact
record-a-decision	.ai/harness/skills/cbharness-capture-adr.md	fact
interrupted-upload	.ai/harness/adrs/0001-interrupted-upload.md	decision
```
<!-- core-end: .ai/harness/context/routes.md -->
<!-- THREE_FILE_CORE_PROJECTION_END -->
