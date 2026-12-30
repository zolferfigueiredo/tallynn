# Spec Delta

## Purpose

Estimates how many downloads each version of a repository gets in the next 24 hours, says how sure that is, and never passes an estimate off as a count.

## ADDED Requirements

### Requirement: The next 24 hours of each version
The Forecast tab SHALL show, for one repository at a time, a line per version of its new downloads: solid for the last 24 hours as recorded, then, past a marker, dashed for the next 24 hours as estimated, inside its range. The chart SHALL say that it shows new downloads. At most five versions SHALL have a color. Each version SHALL lead with the new downloads estimated and their range, the most first, above its count now and then.

#### Scenario: Two versions
- **WHEN** v1.3.0 has 200 downloads and about 60 more are expected
- **THEN** its row says +60 with the range, then 200 now and about 260 then

### Requirement: From the last 7 days
An estimate SHALL come from the downloads of the version's last 7 days, or since its release when it is younger, each day counting and the last one more. Time without a refresh SHALL NOT count as time without downloads. The tab SHALL say that the estimates come from the last 7 days.

#### Scenario: A quiet day in a busy week
- **WHEN** a version got 96 downloads a day for 6 days and 24 in the last one
- **THEN** about 55 are expected, not 24

### Requirement: Which version leads
The tab SHALL name the version expected to get the most downloads when it leads at least 8 times out of 10, and SHALL otherwise say that the two best are too close to call. The range SHALL only be explained when one is shown.

#### Scenario: Close versions
- **WHEN** the ranges of the two best versions largely overlap
- **THEN** the tab names both and no leader

### Requirement: Too little to go on
A version SHALL have no line when it is known for less than a day, when fewer than 12 hours of the last 7 days had a refresh, or when it had no downloads for a week, and the tab SHALL say which it is. With less than 7 days recorded, the estimate SHALL use what there is and be marked as an early one. A release out for less than a day SHALL have a wider range.

#### Scenario: Just installed
- **WHEN** Tallynn counted a repository for the first time an hour ago
- **THEN** the tab says there isn't enough data yet

### Requirement: Never a count
Every estimate SHALL be labelled as one. Estimates SHALL NOT be saved, exported, announced, or added to any count.

#### Scenario: Export
- **WHEN** the user exports the history
- **THEN** the file has no estimate
