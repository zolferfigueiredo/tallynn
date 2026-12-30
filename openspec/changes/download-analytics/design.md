# Design

## Decisions

- **SQLite, not the preferences.** Files by day for 5 years is up to about 100,000 rows, too many to rewrite whole at each refresh. A refresh is one transaction, and each repository in it is saved whole or not at all, so one that can't be stops no other.
- **Downloads are rises over the highest count seen.** GitHub only gives counts so far. A count that drops and comes back adds nothing, and what a refresh missed is in the next one's rise.
- **A file is known by GitHub's id, and across versions by its name without its release's version. Another number in the name, such as a system's, stays, and two files of one release are never one.** A file uploaded again gets a new id and starts from 0. A build number after the version isn't recognized, so files named by build stay apart.
- **A repository is known by its own id, or by its releases'.** Both outlive a new name or owner, so when they come under another name, its history, milestones and their settings go on there. GitHub gives the repository's id with the user's own only: the refresh doesn't ask for an added one's. A project whose name is now another repository's is set aside whole, under a name GitHub doesn't allow, until its repository is seen again. It is merged only when GitHub lists releases of both under that name, or when it has none.
- **A rise belongs to the time since the file's own last look.** What a release got while it was left out of the refreshes is in its total and in the export, as reconstructed, but on no day, in no forecast and in no announcement. A Mac that was off is different: everything it missed counts on the day it is back, as before.
- **The counts from before a save that fails are kept** until one succeeds, which then counts from them. The menu and its notifications go on with the newest.
- **Milestones count the highest count of every file ever seen.** The menu's numbers depend on how many releases are counted, so a goal could be reached, lost and reached again. This total never goes down.
- **Milestones are noted for the project and for its files at every refresh, whatever the mode.** Only the mode in use is announced, so switching repeats nothing.
- **The forecast is arithmetic, not a trained model.** Half the last day's hourly rate and half that of all 7 days, the repository's pattern of the day, the fade usual at the release's age, and a range from how much the downloads vary and how far the last day is from the week. On made up releases (steady, fading, a spike, one that took off, quiet weekends, few downloads, gaps) it is off by 25% of the downloads on average, a rate that halves its weight each day by 24%, and a flat 7 day average by 37%. Of the first two it does better on steady releases, weekends and gaps, and worse on one that just took off. A test checks the range against releases with a known next day.
- **An export reads a copy** of the history in memory, off the main thread: about 3 ms to make for 40 files over 5 years, 20 ms for 500. Refreshes go on meanwhile.
- **The Repositories tab scrolls once.** A list of everything the user owns had no end, and a box around it would scroll inside a scrolling window. So only what is typed for is listed, 5 matches at most, the rest counted. The window keeps one height, or it would jump with every letter.
- **Which followed ones are private is remembered** at each refresh, which lists the user's own anyway, so no request is added.
- **Estimates are computed when shown** and never saved, so no export or count can hold one.

## Risks

- The file can't be opened or written: counting goes on, the days are kept in memory, the History tab says so, and the file is tried again at each refresh. What was missed is in the next rise. If the file is deleted or replaced meanwhile, its days are gone, and only what came since the last counts is added.
- An added repository that is new, under the name of one that was renamed, can't be told from one whose releases were all made again, so it goes on with that history. The user's own can, and one replaced while signed out is told apart at the first refresh after signing in: the releases listed leave, the rest stays the old one's.
- An older Tallynn opened after this one keeps writing its own days in the preferences. They aren't read again.
- A repository renamed on GitHub while the user only followed its old name isn't counted until the new one is followed. What came between is on no day.
