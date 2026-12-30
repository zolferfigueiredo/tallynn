# Spec Delta

## Purpose

Says when a repository's downloads reach a number worth knowing about, once, and keeps when it was.

## ADDED Requirements

### Requirement: Goals per repository
Each repository SHALL have its own milestones, 100, 500, 1,000, 5,000 and 10,000 downloads until changed, and its own switch for telling about them. The Milestones tab SHALL show the downloads, the next milestone with how far it is, and the ones reached with their dates.

#### Scenario: Another number
- **WHEN** the user adds 2,500 to a repository's milestones
- **THEN** only that repository has it

### Requirement: What milestones count
They SHALL count the highest count of every file Tallynn has seen in the repository, deleted releases and ones no longer counted included, so the number never goes down. In Mix they SHALL be about the repository, in Separate about each file across versions.

#### Scenario: Fewer releases counted
- **WHEN** the user counts 10 releases instead of 50
- **THEN** no milestone is lost

### Requirement: Announced once
A milestone that new downloads reach SHALL be announced once, in the refresh's one notification, with only the highest per repository or file. It SHALL NOT be announced again after a refresh, a relaunch, another mode or another number of releases. While the history can't be saved, none SHALL be announced. Those reached meanwhile SHALL be, once it can.

#### Scenario: Passing two at once
- **WHEN** a repository goes from 90 to 600 downloads between two refreshes
- **THEN** one line says it reached 500

#### Scenario: Another mode
- **WHEN** a file reaches 100 in Mix and the user switches to Separate
- **THEN** nothing is announced for it

### Requirement: Passed before
A milestone that was passed before Tallynn could see it SHALL be noted without a date and without a notification: at the first refresh after updating, for a repository just followed, with more releases counted, and for one just added to the list.

#### Scenario: First refresh after updating
- **WHEN** a repository has 1,200 downloads at the first refresh of this version
- **THEN** 100, 500 and 1,000 show as already reached, and nothing is announced
