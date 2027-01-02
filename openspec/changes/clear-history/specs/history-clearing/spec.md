# Spec Delta

## Purpose

Lets the user delete a repository's recorded days, for good.

## ADDED Requirements

### Requirement: Choosing what to clear
The History tab SHALL offer to clear the recorded days of one repository, from a first to a last day, both included, and also of one no longer followed. Both days SHALL start as today. Before anything is deleted, the app SHALL say how many downloads and recorded days would go and that it can't be undone. Without a recorded day between them, or with the first after the last, clearing SHALL NOT be possible, and the app SHALL say why. Return SHALL NOT clear.

#### Scenario: A test
- **WHEN** the user picks harbor, 21 December to 30 December
- **THEN** the app says how many downloads and days that is, and deletes them once the user chooses Clear

#### Scenario: Another repository
- **WHEN** the user picks lantern instead of the first one in the list
- **THEN** the downloads and days told are lantern's, and so are the ones deleted

#### Scenario: Nothing there
- **WHEN** no day between the two was recorded
- **THEN** the app says so, and Clear can't be chosen

### Requirement: What clearing takes
Clearing SHALL delete every recorded download, look and hour of the repository on those days, those of skipped versions and those without a version too. The days SHALL then show as not recorded, not as 0. Other repositories SHALL keep theirs. GitHub's counts, the total, milestones and skipped versions SHALL stay. The forecast SHALL go by what came after the last day cleared.

#### Scenario: The next refresh
- **WHEN** a day with 24 downloads is cleared and the next refresh finds 3 more
- **THEN** History has those 3 only, and the repository's count is GitHub's

### Requirement: A file that can't be written
While the history file can't be opened, clearing SHALL NOT be offered. When clearing fails, nothing SHALL be deleted, and the History tab SHALL say that the file can't be written.

#### Scenario: Damaged file
- **WHEN** the history file isn't a database
- **THEN** Clear data… is disabled
