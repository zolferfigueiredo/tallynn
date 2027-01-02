# Proposal

## Why

Days recorded during a test, or wrongly, stay in a repository's history for five years and bend its charts and its forecast. Skipping a version doesn't help with them: it takes out that version's every day, and days from version 0.8 or earlier have no versions.

## What Changes

- **Clear data…**, next to **Export…** in the **History** tab, asks for a repository and a first and last day, says how many downloads and days go, and deletes them for good.
- The **Repositories** tab lists only the versions counted now, so 25 at most when General says 25. It listed every version ever recorded.

## Capabilities

### New Capabilities
- `history-clearing`: deleting a repository's recorded days.

### Modified Capabilities
<!-- none archived: what the Repositories tab lists is changed in skip-versions, still open -->

## Impact

- `Store.swift` gets `recorded` and `clear`. The file's format stays as it is.
- `Clear.swift` is new. `History.swift`, `Settings.swift`, `Repositories.swift` and `Export.swift` change.
- The days that version 0.8 or earlier kept in the preferences stay there. They are only read into a new history file, so cleared ones come back if the file itself is deleted.
