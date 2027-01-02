# Proposal

## Why

Some versions aren't worth counting: a test release, or an old one with downloads that say nothing. They raise a repository's count, its history and its milestones, and the forecast gives them a line.

## What Changes

- Each followed repository in the **Repositories** tab opens to its versions, with a checkbox each. An unticked one is skipped.
- A skipped version is in no number: the menu, the total, notifications, History, Forecast, Milestones and exports.
- It goes on being recorded, so ticking it again brings back everything, also what came in between.

## Capabilities

### New Capabilities
- `skipped-versions`: choosing the versions that count, and what leaving one out means.

### Modified Capabilities
<!-- none: the capabilities it touches are still in unarchived changes -->

## Impact

- `Store.swift` gets a `skipped` table with GitHub's release ids, and a view without those releases that every reading query uses. `user_version` stays 1, so an earlier Tallynn still opens the file, and counts every version.
- `main.swift`, `Menu.swift`, `Settings.swift`, `Repositories.swift` and `Forecast.swift` change.
- Days from version 0.8 or earlier have no versions, so they stay as they are.
