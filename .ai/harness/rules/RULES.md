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
