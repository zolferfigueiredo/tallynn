# Proposal

## Why

Tallynn counts downloads but says little about them. History has one number per repository and day, for 12 months, in the preferences. It can't tell which file of a release people take, go back to an earlier week, say when a project reached 1,000 downloads, or be used elsewhere.

## What Changes

- History moves from the preferences to a SQLite file, by file and day, for 5 years. The old days are copied in and stay where they were.
- A setting, **Mix** (default) or **Separate**, adds a release's files up or shows each on its own, in the menu, History and Milestones.
- History gets a calendar week view, a view with a bar per week, and pages back to the first recorded day. The 30-day view stays, and marks the days that weren't recorded.
- New **Milestones** tab: per repository, with one notification for each.
- New **Forecast** tab: each version's next 24 hours, estimated, with a range.
- **Export…** in History, as CSV or JSON.
- New **Repositories** tab in place of the list in General: a field that finds one of the user's own or takes any address, and below it the followed ones.
- Four bugs that would have spoiled the new numbers: signing out and a repository that isn't found dropped its history, drafts were counted, and a release coming back counted as new downloads.

The release comparison in the menu (the newest beside the most downloaded) stays as it is.

## Capabilities

### New Capabilities
- `download-history`: what is recorded at each refresh, and how it is shown by period, mixed or by file.
- `download-milestones`: goals per repository, their records and notifications.
- `download-forecast`: the estimate for the next 24 hours of each version.
- `history-export`: the CSV and JSON files.
- `repository-list`: finding, following and no longer following repositories in Settings.

### Modified Capabilities
<!-- none: download-tracking, change-notifications and menu-bar-ui are still in the unarchived mvp-download-watcher change; what changes is specified in the new capabilities -->

## Impact

- New `Store.swift`, `Files.swift`, `Milestones.swift`, `Forecast.swift`, `Export.swift` and `Repositories.swift`. `History.swift` is rewritten. `Settings.swift`, `Menu.swift`, `Counts.swift`, `GitHub.swift`, `Notifications.swift` and `main.swift` change.
- `~/Library/Application Support/Tallynn/history.sqlite` is new. SQLite is macOS's own, so there is still no third-party dependency.
- No new request to GitHub: the files were already in the answers.
