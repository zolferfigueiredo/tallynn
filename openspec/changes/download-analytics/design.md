# Design

## Decisions

- **SQLite, not the preferences.** Files by day for 5 years is up to about 100,000 rows, too many to rewrite whole at each refresh. A refresh is one transaction: all of it or nothing.
- **Downloads are rises over the highest count seen.** GitHub only gives counts so far. A count that drops and comes back adds nothing, and what a refresh missed is in the next one's rise.
- **A file is known by GitHub's id, and across versions by its name without the version.** A file uploaded again gets a new id and starts from 0. A build number after the version isn't recognized, so files named by build stay apart.
- **Milestones count the highest count of every file ever seen.** The menu's numbers depend on how many releases are counted, so a goal could be reached, lost and reached again. This total never goes down.
- **Milestones are noted for the project and for its files at every refresh, whatever the mode.** Only the mode in use is announced, so switching repeats nothing.
- **The forecast is arithmetic, not a trained model.** A weighted hourly rate, the repository's pattern of the day, a fade held back by what is usual for the release's age, and a range from how much the downloads vary. A test checks the range against made up releases with a known next day.
- **Estimates are computed when shown** and never saved, so no export or count can hold one.

## Risks

- The file can't be opened or written: counting goes on, the days are kept in memory, the History tab says so, and the file is tried again at each refresh. What was missed is in the next rise.
- An older Tallynn opened after this one keeps writing its own days in the preferences. They aren't read again.
- A repository renamed on GitHub starts a new history under its new name.
