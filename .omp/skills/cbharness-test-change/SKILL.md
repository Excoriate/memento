---
name: cbharness-test-change
description: Choose a regression check for Memento storage, sync, keyboard or offline preview changes.
---
<!-- Centralized skill: .ai/harness/skills/cbharness-test-change.md -->
<!-- Canonical payload SHA-256: sha256:616daf24b51b709948f262926eb94fc3b14a9593373345c3b82e420d51e8e1e4 -->
<!-- Canonical payload begins -->
---
name: cbharness-test-change
description: Choose a regression check for Memento storage, sync, keyboard or offline preview changes.
---

# Test a change

Write down what would visibly fail with the previous implementation. Use
disposable inputs. Run the smallest matching suite with SwiftPM and check
the executed test count. A filter typo can select zero tests.

| Change | First check | Failure a second check can expose |
|---|---|---|
| Agent instructions | `python3 .ai/harness/project.py --check` | Run `bash scripts/test_harness.sh` to exercise drift, missing routes, disabled activation and edit preservation in temporary copies. |
| Library format | `swift test --filter SnippetFileTests` | Reopen an older fixture. Reject an incompatible file without changing its bytes. |
| Sync | `swift test --filter SyncMergeTests` | Run `swift test --filter SyncRecoveryTests` to exercise restart after a lost response. |
| Palette | `swift test --filter PickerTests` | Follow the focus and cancellation exercise in `CONTRIBUTING.md`. |
| Text handling | `swift test --filter TextFileTests` | Round-trip combining marks, invisible Unicode and mixed line endings. Compare UTF-8 bytes. |
| Preview | `swift test --filter DiagramTests` | Open the staged app offline. Confirm a valid diagram renders and external content stays blocked. |

Use the full checks in `AGENTS.md` before handoff. State the tested build,
the observed result and any manual path still pending. For a packaged
release, follow the download checks in `RELEASING.md`.
