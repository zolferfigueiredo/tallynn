<p align="center">
  <img src="Icon/icon.png" width="128" height="128" alt="Tallynn icon">
</p>

<h1 align="center">Tallynn</h1>

<h3 align="center">Every download, tallied.</h3>

<p align="center">
  Your GitHub release downloads, live in the macOS menu bar.<br>
  A notification and a sound the moment any of them changes.
</p>

<p align="center">
  <a href="https://github.com/zolferfigueiredo/tallynn/releases/latest"><img src="https://img.shields.io/github/v/release/zolferfigueiredo/tallynn" alt="Latest release"></a>
  <a href="https://www.swift.org"><img src="https://img.shields.io/badge/Swift-6.2-orange" alt="Swift 6.2"></a>
  <img src="https://img.shields.io/badge/Platform-macOS%2014%2B-blue" alt="macOS 14 or later">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-yellow" alt="MIT license"></a>
  <a href="https://github.com/zolferfigueiredo/tallynn/actions/workflows/ci.yml"><img src="https://github.com/zolferfigueiredo/tallynn/actions/workflows/ci.yml/badge.svg?event=pull_request" alt="CI status"></a>
</p>

<p align="center">
  <a href="https://github.com/zolferfigueiredo/tallynn/releases/latest"><b>Download for macOS</b></a>
  &nbsp;·&nbsp;
  <a href="https://tallynn.zolfer.com">Try the menu in your browser</a>
</p>

## Install

1. [Download the DMG](https://github.com/zolferfigueiredo/tallynn/releases/latest), open it and drag Tallynn to Applications.
2. Open Tallynn. It's signed and notarized by Apple, so macOS only asks you to confirm the first time.
3. Settings opens on General. Click **Sign in with GitHub**: github.com opens with a one-time code already on your clipboard, you paste it and approve. If the GitHub CLI is already signed in, Tallynn uses that login straight away. To count only other people's public repositories, skip signing in.
4. Open the **Repositories** tab, type a name and follow the ones to count, or paste anyone's `owner/repo` or GitHub link. The total appears in the menu bar, and each repository in the menu with its most downloaded and newest release.

Or install it with [Homebrew](https://brew.sh/):

```bash
brew tap zolferfigueiredo/tallynn https://github.com/zolferfigueiredo/tallynn
brew install --cask tallynn
```

You need:

- macOS 14 Sonoma or later, on Apple silicon or Intel
- The [GitHub CLI](https://cli.github.com) (`brew install gh`), which Tallynn signs in through, to count your own repositories
- Tallynn in Applications, for launch at login

## Features

- **Counts what people download.** Every project file of each repository's newest releases, 50 unless you pick 10, 25 or 100: installers, packages, archives and binaries (`.dmg`, `.pkg`, `.exe`, `.msi`, `.zip`, `.tar.gz`, `.deb`, `.rpm`, `.AppImage`, `.bin`, plain binaries and the like). Checksums, signatures, the metadata updaters fetch (`latest-mac.yml`, `.blockmap`, appcasts) and GitHub's source code archives don't count.
- **Tells you right away.** One notification with a sound for each refresh that finds a change: `tallynn v0.6.1 +2 (18)`, a line per release that got downloads, with that release's downloads in brackets. A new release counts from 0. A release pushed out of the counted ones by a newer one, or deleted, is no drop, and neither is picking another number of releases. **Notifications** in Settings turns them off.
- **No surprises.** The first refresh after signing in, and a repository you've just followed, set a quiet baseline. Only the downloads after that are announced, and a relaunch never repeats them.
- **Most downloaded and newest.** Each repository's row shows its most downloaded release's downloads in a badge, and its newest release's in grey beside it, unless they're the same number.
- **Per version.** Each repository opens a submenu with its newest release and the older ones that have downloads, newest first, and the downloads of each, the most downloaded in a badge. Clicking one opens its release page on GitHub, with its files, in your browser.
- **Public and private.** The Repositories tab in Settings finds any of your own as you type its name, with a lock on the private ones, and takes anyone else's public repository by `owner/repo` or its GitHub link, signed in or not. New ones stay hidden until you follow them. One you stop following keeps its history, and you can find it again the same way.
- **Skip versions.** Open a repository in the Repositories tab, which lists as many of its newest versions as General says to count, and untick one, say a test release, and it's left out everywhere: the menu, the total, notifications, History, Forecast, Milestones and exports. Tallynn keeps recording it, so ticking it again brings its numbers back.
- **The total where you want it.** Each repository's most downloaded release, added up: in the menu bar, as a TOTAL row in the menu, both, or neither.
- **Mixed or file by file.** **Mix** adds up a release's files, as always. **Separate** shows each on its own, in the menu under its release and in History across versions: `App-1.2.0.dmg` and `App-1.3.0.dmg` are one file. Each says what it's for ("macOS installer · DMG") as far as its name tells, and "Platform unknown" when it doesn't.
- **History.** The History tab in Settings shows each repository's downloads per day, this week, last week and every week before, or over the last 30 days, per week 12 at a time, and per month a year at a time. The arrows go back to the first day recorded, five years at most, and only stop where there is something to see. A day that wasn't recorded, one still to come and a real 0 look different.
- **Forecast.** What each version of a repository may get in the next 24 hours, going by its last 7 days: a solid line for those 7 days as recorded, then a dashed one in its likely range, and which version should get the most, or that it's too close to call. Always marked as an estimate, and not shown before there's enough to go on.
- **Milestones.** A notification when a repository reaches 100, 500, 1,000, 5,000 or 10,000 downloads, or numbers of your own, with how far the next one is and when it got to the earlier ones. In Separate, for each file. Each is announced once.
- **Export.** **Export…** in History saves every day of every file as CSV or JSON, for one repository or every one with a history.
- **Clear data.** **Clear data…** in History takes a repository's recorded days out, from one date to another, say those of a test. It tells how many downloads and days go, and it can't be undone, so export first if in doubt.
- **Never keeps a token.** It reads the GitHub CLI's login on each refresh and keeps it only in memory. It never stores, logs or shows a credential.
- **Updates itself.** **Check for updates…** finds a new release and installs it in one click, only if it's signed by the same developer. It can check daily or weekly on its own, and then its question opens by itself, once per version.
- **Native and tiny.** A small Swift app in the menu bar, with no Dock icon unless you choose **Keep in Dock**, and then clicking it opens the menu. It can launch at login.
- **In your language.** English, Deutsch, Español, Français, Italiano, Polski, Português, Русский, Українська, 中文, 日本語 and 한국어. It starts in your Mac's language, and **Language** on the General tab switches it.
- **From Tallinn.** The icon is Viru Gate, the two towers that open Tallinn's Old Town.

## How it works

Every 5, 10, 30 or 60 minutes, and when you choose **Refresh**, Tallynn asks GitHub for your repositories and their releases, and adds up the downloads.

- It asks the GitHub CLI for its token (`gh auth token`) on each refresh, so signing in, out or switching accounts in Terminal is followed straight away. **Sign in with GitHub** runs the CLI's own browser sign-in, and **Sign out** signs the CLI out on this Mac, after asking.
- It calls GitHub's REST API: `GET /user`, `GET /user/repos` (your own repositories, forks left out), `GET /repos/{owner}/{repo}` when you add one, and each followed repository's newest releases, in one request. Nothing is cached on disk. An added repository that's deleted or made private just isn't listed any more. Signed out, it asks about the added public repositories without a login, which GitHub allows 60 times an hour from your Mac: one request per repository each refresh, so with many of them pick a slower refresh rate.
- It keeps only the last counts and releases, to compare with the next refresh. A refresh that fails keeps them as they were, so a repository that couldn't be read never looks like a drop, and the menu says **Couldn't refresh**, which tries again when clicked. A failed refresh is tried again after 30 seconds, then 1, 2, 4 minutes and so on, up to the refresh rate, so one at login or on waking, before the network is up, doesn't leave the menu empty. Until then the menu bar and the menu show the last counts.
- **Check for updates…** reads the newest release's `latest.json` from GitHub, with no sign-in, and downloads the DMG from that release. An update installs only if the app inside is signed by the same developer, has Tallynn's identifier and the expected version, and only into the copy in Applications. A window shows each step, and **Reopen** starts the new version. Before you choose, the question lists what's new in each version since yours, in the app's language.
- It counts the copies in use: a random ID made for this copy, that it was installed, updated or used that week, Tallynn's version, the macOS version and the chip type go to `stats.zolfer.com`: when it's first opened, when it's updated and otherwise once a week. No name, account, repository or count is sent, your IP address isn't stored with it, and the data is deleted after 2 years. **Send usage data** on the General tab turns it off, which also deletes the ID.
- Only one copy runs at a time: opening another one, say from the DMG, quits the copy already running.
- History stays on this Mac, in `~/Library/Application Support/Tallynn/history.sqlite`, for 5 years, and is never sent anywhere. It has each file's new downloads per day, counted above the highest number GitHub gave for it, so one that drops and comes back isn't counted twice. Downloads made while Tallynn wasn't running count on the day of its next refresh. Signing out, unticking a repository or a release being deleted takes nothing away, and a repository renamed on GitHub or moved to another owner goes on with its history under the new name once that is ticked. If another repository takes the old name first, that one starts its own history, and the earlier one waits, in Export as `you/app (3)`, until its new name is ticked. What a release got while it wasn't among those counted, or its repository was unticked for days, is in the milestones' totals but on no day. Days from version 0.8 or earlier have one number per repository, not per file, so skipping a version takes nothing off them. Days you clear show as not recorded, and no refresh brings them back: GitHub only tells how many downloads there are so far. Its counts, the total and the milestones don't change, and the forecast starts over after the last day cleared. If the file can't be written, counting goes on and the History tab says so.
- Milestones count every file Tallynn has seen in the repository, deleted releases included. Those passed before Tallynn could see it, on its first look at a repository or because you count more releases, are noted without a notification. One already reached stays when you skip the version that got it there.
- A forecast goes by the release's last 7 days, each day counting alike: their rate, spread over the day as the repository's downloads usually are once a week shows it, and fading as downloads do after a release comes out. Hours without a refresh aren't zeros: what came in them is in the next refresh. With less than 7 days recorded, or a release younger than that, it goes by what there is and is marked as an early estimate. The range is meant to hold 8 times out of 10. It needs a day of refreshes, 12 hours of them in the last 7 days, and at least a few downloads. Forecasts are never saved or exported.
- An export has a row per file and day: `repository`, `release`, `version`, `asset`, `day`, `download_count` (GitHub's), `new_downloads`, `observed_at` and `previous_observed_at` in UTC, and `source`. That is `observed`; `reconstructed` when at least one whole day before had no refresh, or the release wasn't counted for a while, so its downloads may be from any day since `previous_observed_at`; or `repository_only` for a day from version 0.8 or earlier. A day without any new download has one row for the repository, with `new_downloads` 0; a day without a row wasn't recorded. In CSV, a name that starts with `=`, `+`, `-`, `@`, a tab or a line break gets an apostrophe in front, so a spreadsheet doesn't take it for a formula. JSON has it as it is.

<details>
<summary><b>Every setting</b></summary>

- **Settings…** (⌘,), first in the menu, above the repositories:
  - **General**: your **GitHub** account first, then **App**, with the language, the **Refresh rate** (5, 10 (default) or 30 minutes, or 1 hour), the **Newest releases counted** (10, 25, 50 (default) or 100), the **Files** of a release (**Mix** (default) or **Separate**), **Hide releases with 0 downloads** (on, and never the newest one), **Notifications** (on) and **Send usage data** (on), then the **Total** (**Menu bar** on, **List** off).
  - **Repositories**: a field that finds one of your own by name or takes `owner/repo` or a GitHub link, with the arrow keys and Return to follow a match, and below it the ones you follow, with their downloads, a button to stop following each and, once opened, its versions, to untick the ones to skip.
  - **History**: each repository's downloads over **7 days** (default, from Sunday), **30 days**, **Weeks** (12) or **12 months**, with arrows to earlier ones, and **Export…**, with the format and the repository, also ones no longer followed.
  - **Forecast**: the repository to show.
  - **Milestones**: for each repository, whether to tell you when it reaches one, and its list, to add to or remove from.
  - **About**: the version with Check for updates, and links to the author, the website and Buy me a coffee.
- **Refresh** (⌘R), shown once there's a repository to count, or when a refresh failed.
- **Launch at login** (from the Applications folder) and **Keep in Dock**, which asks first because macOS restarts the Dock to change it.
- **About Tallynn** opens Settings on About.
- **Check for updates…**, which reads **Update available!** once a check finds a new version, and **Check automatically** daily, weekly or never: daily by default in a beta, weekly in a final version. A beta also has hourly, which stays once you pick it.
- **Quit Tallynn** (⌘Q).

While signed out with nothing to count, the menu says **Sign in to GitHub…** and clicking the Dock icon opens Settings. Public repositories you added count without signing in. Without the GitHub CLI, it says **Install the GitHub CLI…**.

</details>

## Build from source

```bash
./scripts/build.sh
```

It runs the tests, builds a universal `dist/dmg/Tallynn.app` and writes `dist/Tallynn-<version>.dmg` with the app and an Applications shortcut, in the window layout Finder saved once (`scripts/dmg-layout.sh` makes it again when the background or the icon spots change). It needs Xcode 26 (Swift 6.2 or later). It signs ad hoc unless `SIGN_ID` names your signing identity. `./scripts/build.sh app` stops at the unsigned app, and `./scripts/build.sh dmg` signs that app and makes the DMG. Every intermediate goes to a folder under `.cache/` that is deleted when the script ends.

`./scripts/install.sh` also installs that app in `/Applications` and opens it.

To try a change, run `./run.sh`. It builds a debug copy in `.cache/run`, quits any running Tallynn and opens the new one. `swift test` runs the tests alone.

## Release

Raise both versions in `Info.plist` and the version in `Casks/tallynn.rb`, and merge to main. Every pull request that changes more than texts and helper scripts runs `.github/workflows/ci.yml` in a throwaway virtual Mac on z's Mac (a fork's pull request on GitHub's): shellcheck, the tests and the release build with warnings as errors, a check that a change to the app raises its version, since merging one that doesn't releases nothing, a check that the cask installs that version, and a check that every version has its release notes.

Each version's notes are `release-notes/<version>.json`: its `version`, its `date` and, for each of the 12 languages, the same lines saying what changed. Write it in the pull request that raises the version.

Raising the version is the release: a push to `main` that changes `Info.plist` is released by `.github/workflows/release.yml`, and no other merge starts it. `dev` works the same way for betas, which become pre-releases: both change only through a pull request. A throwaway virtual Mac on z's Mac runs `./scripts/release.sh build`: the unsigned app, and the tests first unless the pull request's checks passed on exactly the same files. Then the self-hosted runner on the Mac that holds the Developer ID key runs `./scripts/release.sh sign`: it makes the DMG, signs and notarizes it, and publishes it as a GitHub release whose text is the English notes, with a `latest.json` that carries the notes of every version (betas only in a beta), which the app's update check reads and shows before it updates. The key never leaves its keychain, and no pull request starts it. `./scripts/release.sh` by hand does both. While that Mac is off, the sign job waits; **Re-run failed jobs** retries it with the same build.

One-time setup on that Mac: a runner for this repository labelled `release`, run by Deploydz (see "Add a runner" in `~/www/actions-runner`), and the `beehan` notary profile ClaudioStat already uses. On GitHub, Settings > Actions > General > Fork pull request workflows is set to "Require approval for all external contributors".

The plan lives in `openspec/`: see `openspec/changes/` for the proposals, specs, designs and tasks.

## Disclaimer

Unofficial. Not affiliated with or endorsed by GitHub. It uses the GitHub CLI and GitHub's public REST API.

## License

[MIT](LICENSE)

---

<p align="center">
  Made with 💙 by <a href="https://zolfer.com">zolfer.com</a>
</p>
