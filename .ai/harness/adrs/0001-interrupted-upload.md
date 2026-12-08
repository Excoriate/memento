# Review uncertain uploads before merging divergent libraries

This record describes the recovery behavior implemented in
[`GitHubSync.exchange`](../../../Sources/Memento/GitHubSync.swift).

A request can commit on GitHub and lose its response. Another device can
then edit or revert the file before the next sync. Retrying as though the
first write failed can silently restore text that the other device deleted.

Memento persists the observed remote snapshot and a pending flag before
sending the write. If the next read differs from local data while that flag
is set, background sync pauses. Interactive sync offers review. Even an
exact return to the earlier remote snapshot leaves the upload ambiguous.

This trades unattended recovery for a chance to catch resurrected text.
Revisit the prompt if the transport gains a reliable way to identify the
outcome across restarts and intervening commits. Exercise the lost-response
and revert case in [SyncRecoveryTests](../../../Tests/MementoTests/SyncRecoveryTests.swift).
