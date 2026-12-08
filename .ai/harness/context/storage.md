# Library and GitHub sync

Start in `Sources/MementoCore` for the data model and `Sources/Memento` for
the application boundary. Test fixtures belong in the matching target suite.

## Changing a field

Trace `Snippet.swift` through `SnippetFile.swift`, `Library.swift` and
`GitHubSync.readLibrary`. An older library can lack an optional field.
A newer remote library can contain fields that decoding silently drops.
Exercise both directions. Check that the old record opens and the newer
record survives an attempted sync without a lossy upload. Compare exact UTF-8
when text matters. Swift string equality can hide a change in Unicode spelling.

Use `SnippetFileTests`, `HistoryTests`, `BackupTests` and `LibraryTests`
for persistence changes. Try a second writer between load and save. Check the
bytes on disk after rejection as well as the visible library. A missing file
and an unreadable existing file need different recovery paths.

## Changing sync

`SyncMerge.swift` computes the three-way result by identity. Run
`SyncMergeTests` with competing edits, delete versus edit, and a repeated
merge after one side saved. Check that both edits survive exactly once.
A content-only deduplication can collapse two deliberately separate records.

`GitHubSync.swift` coordinates persistence and review. `GitHubAPI.swift`
owns the transport and `SyncCredential.swift` owns Keychain access. Use
`GitHubAPITests` and `SyncRecoveryTests` to cross the transport boundary.
A lost response can follow a successful upload. Simulate restart, change the
remote, then retry in the background. Check the pending state, destination,
local data and attempted requests. A success message alone misses an
unintended overwrite or a second upload.
