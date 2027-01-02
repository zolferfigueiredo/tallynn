# Spec Delta

## Purpose

Lets the user leave versions of a repository out of everything Tallynn shows, without losing what they got.

## ADDED Requirements

### Requirement: Choosing the versions that count
Each followed repository in the Repositories tab SHALL open to the versions counted now, newest first and no more of them than General says to count, each with its downloads and a checkbox, ticked while it counts. A new version SHALL count until it is unticked. A repository with skipped versions SHALL say how many, also while closed.

#### Scenario: A test release
- **WHEN** the user opens harbor and unticks v1.0.0
- **THEN** v1.0.0 stays in the list as skipped, and harbor's row says that 1 is

#### Scenario: More versions recorded than counted
- **WHEN** 28 versions of harbor were recorded and the 25 newest are counted
- **THEN** harbor opens to those 25

### Requirement: Skipped everywhere
A skipped version SHALL NOT be in the menu, the total, a notification, History, Forecast, a milestone's progress or an export. With every version skipped, the menu and Forecast SHALL say so. Milestones already reached SHALL stay.

#### Scenario: The most downloaded one
- **WHEN** v1.0.0 has 355 downloads, the next one 337, and v1.0.0 is skipped
- **THEN** the repository's count is 337, and no notification comes

### Requirement: Nothing is lost
A skipped version SHALL go on being recorded. Counted again, it SHALL have all its days, and the milestones it brings along SHALL NOT be announced. It SHALL stay skipped after a relaunch, when its repository is renamed, and when its release is deleted and made again under the same tag.

#### Scenario: Back after a week
- **WHEN** a version is skipped for a week, gets 20 downloads in it, and is ticked again
- **THEN** History shows those 20 on their days, and Forecast goes by them
