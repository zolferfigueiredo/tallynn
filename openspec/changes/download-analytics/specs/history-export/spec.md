# Spec Delta

## Purpose

Lets the recorded history be used in a spreadsheet or a script, with where each number comes from.

## ADDED Requirements

### Requirement: Rows by file and day
Export SHALL write, as CSV or JSON, a row for each file and recorded day with the repository, release, version, asset, day, GitHub's count, the new downloads, when the count was read, when the one before was, and the source. It SHALL be per file in Mix and in Separate, for all counted repositories or one of them.

#### Scenario: One repository
- **WHEN** the user picks a repository, CSV and a place
- **THEN** the file has only that repository's rows

### Requirement: Where a number comes from
Each row's source SHALL be `observed`; `reconstructed` when at least one whole day before it had no refresh, so its new downloads may be from those days; or `repository_only` for a day an earlier version recorded without files. The JSON file SHALL explain them.

#### Scenario: Three days without a refresh
- **WHEN** a file rises by 6 after three days without a refresh
- **THEN** its row says `reconstructed` and has both times

### Requirement: Whole or not at all
A file SHALL only appear, or replace an earlier one, once it is written whole. A failure SHALL be shown with its reason.

#### Scenario: The disk is full
- **WHEN** writing fails halfway
- **THEN** an earlier file with that name is as it was, and an alert says why
