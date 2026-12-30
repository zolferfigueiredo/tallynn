# Spec Delta

## Purpose

Lets the user choose which repositories are counted, however many they own, in one tab with one scrollbar.

## ADDED Requirements

### Requirement: Finding a repository
The Repositories tab SHALL have one field that finds the user's own and added repositories by name, and takes any repository Tallynn can read as `owner/repo` or a GitHub link. While text is typed, it SHALL list at most 5 matches, that very name first, then names starting with the text, and followed ones last, and say how many more there are. Signed out, it SHALL find added ones only and say so.

#### Scenario: Many matches
- **WHEN** 10 of the user's repositories have the typed text in their name
- **THEN** 5 are listed, and a line says that there are 5 more

#### Scenario: A repository of someone else
- **WHEN** the user pastes https://github.com/sharkdp/bat and follows it
- **THEN** it is asked for once, listed as sharkdp/bat among the followed ones, and counted

#### Scenario: Not found
- **WHEN** GitHub doesn't have the typed address
- **THEN** its row says that it couldn't be added, and the text stays

### Requirement: Followed repositories
Below the field, the tab SHALL list every followed repository in the menu's order, with their number, each one's downloads as in the menu, a lock on private ones and a button to stop following. The list and its locks SHALL stay while the user's repositories load and when that fails. One no longer followed SHALL keep its history and SHALL still be found by the field. Updating Tallynn SHALL NOT change which repositories are followed.

#### Scenario: Unfollowing a public one
- **WHEN** the user stops following sharkdp/bat and types "bat"
- **THEN** sharkdp/bat is among the matches, and following it again shows the history from before

#### Scenario: GitHub doesn't answer
- **WHEN** the user's repositories can't be loaded
- **THEN** the followed ones are listed with their locks, and the tab offers to try again

#### Scenario: Update
- **WHEN** a version with a list in General is updated to this one
- **THEN** the same repositories are followed, in the same order

### Requirement: Keyboard and VoiceOver
The arrow keys SHALL pick a match with the cursor still in the field, and Return SHALL follow the picked one, else the one typed in full, else the only one. Each button to follow or stop following SHALL be named with its repository. After its button goes, the focus SHALL move to the next one like it, else to the field.

#### Scenario: Without the mouse
- **WHEN** the user types "port", presses the down arrow twice and Return
- **THEN** the second match is followed, its row stays where it was, and the cursor is still in the field

#### Scenario: The last one
- **WHEN** VoiceOver is on the button of the only followed repository and the user presses it
- **THEN** VoiceOver goes to the field
