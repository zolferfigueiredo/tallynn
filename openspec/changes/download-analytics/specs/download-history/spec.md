# Spec Delta

## Purpose

Keeps each file's new downloads by day on this Mac and shows them by period, a release's files added up or each on its own.

## ADDED Requirements

### Requirement: Recording by file and day
Each successful refresh SHALL add, for every counted file, its rise over the highest count GitHub gave for it, to the local day of the refresh. A file or release that is new since the last refresh SHALL count from 0. Any other file seen for the first time SHALL be a baseline without downloads. Each repository SHALL be saved whole or not at all, and one that can't be SHALL NOT stop the others.

#### Scenario: A count drops and comes back
- **WHEN** GitHub's count for a file goes from 100 to 90 and then to 101
- **THEN** 1 new download is recorded

#### Scenario: A new release
- **WHEN** a release published since the last refresh has 5 downloads
- **THEN** 5 new downloads are recorded

#### Scenario: More releases counted
- **WHEN** the user counts 100 releases instead of 50
- **THEN** the older releases' downloads aren't recorded as new

### Requirement: Rises from an absence
What a file got while its release wasn't among those counted, or its repository wasn't counted for at least a whole day, SHALL be in its total, but SHALL NOT be a download of the day it is seen again, part of a forecast, or an announced milestone.

#### Scenario: An old release is counted again
- **WHEN** a release left out for 90 days comes back with 900 more downloads
- **THEN** no day in History has them, and no milestone is announced

### Requirement: Renamed repositories
Releases that GitHub returns under another repository name SHALL bring their recorded days, hours and milestones to that name, with the milestones' settings. A repository shown under both names SHALL be recorded once. A repository known to be another one SHALL NOT add to the history of the one that had its name before, which SHALL stay whole and come back with its own repository.

#### Scenario: Moved to an organization
- **WHEN** you/app becomes org/app and the user follows org/app
- **THEN** org/app shows the history of you/app

#### Scenario: Another repository takes the name
- **WHEN** you/app becomes you/app-old, which isn't followed, and you/app2 becomes you/app
- **THEN** you/app shows the history of you/app2 only, and you/app-old shows all of its own once it is followed

### Requirement: Keeping history
History SHALL be kept for 5 years. Signing out, no longer following a repository, a repository that isn't found and a deleted release SHALL take nothing away. The days an earlier version kept SHALL be copied in, under the account that was signed in then, and SHALL stay in the preferences as they were.

#### Scenario: A repository isn't found
- **WHEN** GitHub answers 404 for a repository and finds it again at the next refresh
- **THEN** its history is as before

#### Scenario: First start after updating
- **WHEN** this version starts for the first time after 0.8.3
- **THEN** History shows the days 0.8.3 recorded

### Requirement: History that can't be saved
When its file can't be opened or written, the app SHALL keep counting, SHALL say so on the History tab with the file's path, SHALL leave the file as it is, and SHALL try again at each refresh. Once it can, what came since the last saved refresh SHALL be recorded. An empty answer for a repository that has releases SHALL NOT count as a refresh of it.

#### Scenario: Damaged file
- **WHEN** the file isn't a database
- **THEN** the counts update, the History tab says the file can't be written, and the file isn't changed

### Requirement: Mix and Separate
A setting SHALL choose between Mix, the default, and Separate. Mix SHALL add up a release's files, exactly as before the setting existed. Separate SHALL list each file under its release in the menu, and SHALL make each bar in History of its files, matched across versions by name without the release's version. Two files of one release SHALL NOT be shown as one. The totals SHALL be the same in both.

#### Scenario: Same file, new version
- **WHEN** App-1.2.0.dmg has 10 downloads this week and App-1.3.0.dmg has 5
- **THEN** Separate shows App.dmg with 15

### Requirement: What a file is for
In Separate each file SHALL say its platform and kind as far as its name tells. An extension used on every system SHALL NOT decide the platform, and a file whose name doesn't tell SHALL say that its platform is unknown.

#### Scenario: A ZIP
- **WHEN** a release has app-windows.zip and app.zip
- **THEN** the first says Windows, and the second says its platform is unknown

### Requirement: Periods and pages
History SHALL offer 7 days (a calendar week from the Mac's first weekday), 30 days, weeks (12 a page) and 12 months. Except for 30 days, arrows SHALL lead to earlier pages, and only to ones with something recorded, five years back at most. The page's dates SHALL be shown.

#### Scenario: Nothing earlier
- **WHEN** the page shown has the first recorded day
- **THEN** the arrow to an earlier page is disabled

### Requirement: Days without a number
In every period, a day without any refresh SHALL look different from a day with 0 downloads, and so SHALL a day that is still to come.

#### Scenario: The Mac was off
- **WHEN** no refresh ran on Saturday
- **THEN** Saturday is marked as not recorded, not as 0
