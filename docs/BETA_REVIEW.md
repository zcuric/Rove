# Rove beta review

We asked independent reviewers to look at the first launch, Mac integration, data safety and performance claims. The guiding question was whether someone could trust Rove with their own files after trying it for a minute.

## First launch

A file manager has an awkward first impression if the first thing it shows is a privacy alert. The welcome window now uses a tiny in-memory folder. Try filtering a list and opening a preview without giving Rove a folder. You can skip the tour and replay it from **Help → Welcome to Rove…**. Opening a folder directly bypasses the tour.

Check the blue folder and white paper arrow in the Dock, in the welcome window and on the disk image. The arrow and folder tab should remain distinct at 16 points and in dark and tinted appearances. Older systems use pre-rendered sizes of the same artwork.

The setup screen separates the shortcut layout from folder handling. Either choice can be reversed independently. When a protected folder needs a size calculation, the inspector offers a button so a background scan of its parent won't silently request access to the folder. Test with both an allowed and a denied folder. Rove needs to show a recovery path when macOS denies access.

### First-run checks in build 32

The [onboarding test](../script/verify_welcome.swift) ran in a separate preferences domain. It filtered the sample folder, opened a preview with Space, returned with Escape and stepped back through the tour. It also checked a folder arriving mid-tour, restoring that folder on relaunch, and opening another folder directly on a fresh install. Finder shortcuts persisted, Help could replay the tour and the Mac kept its starting default folder app.

## Finding a setting in build 37

The [Settings window](../site/art/settings.png) keeps a search field and eight categories on the left. The details on the right can scroll without hiding search. Each switch and row supplies its own label to the search index. Supported terminals and command-line tools come from the same lists Rove uses for discovery. A match for a tool leads to its settings even if the tool is missing.

To check the [packaged app](../script/verify_welcome.swift), the test creates its own preferences and a folder of sample files. It uses the real controls and shortcuts in three sequences.

1. Open Settings with the Finder shortcut preset selected. Choose Appearance, press ⌘F, type `columns` and press Return. Check that the list of columns is visible. Use ⌘[ and ⌘] to move between the two pages.
2. Find `cmd p` from the sidebar. The Shortcuts page should show the matching action for the active preset. Check [equivalent modifier names and symbols](../Tests/RoveAppTests/ShortcutGuideTests.swift) with both presets.
3. Leave Settings open, open another browser window and close the original one in the background. Toggle the sidebar in Settings. The remaining browser should respond immediately, without reopening Settings.

The [navigation tests](../Tests/RoveAppTests/SettingsNavigationTests.swift) also look up every row label, terminal and built-in tool. The [window tests](../Tests/RoveAppTests/SettingsWindowTests.swift) check that typing leaves the detail view in place, navigating restores the shortcut filter and opening Settings again restores the last category.

## What replacing Finder means

macOS can ask an app to [open folders by default](https://developer.apple.com/documentation/appkit/nsworkspace/setdefaultapplication%28at%3Atoopen%3Acompletion%3A%29). Requests sent straight to [Finder](https://developer.apple.com/documentation/appkit/nsworkspace/activatefileviewerselecting%28_%3A%29) still go there. The desktop, Finder's Dock icon and macOS Open and Save dialogs remain system features.

- Try **Reveal in Rove** through Finder's Services menu before switching. Pin Rove beside Finder for easy access to its Dock menu.
- Choose **Rove → Set Up Folder Opening…** to see the current handler and decide whether to switch. Recheck the choice if another app changes it while the confirmation is open.
- In **Settings → General**, restore the previous app or Finder before removing Rove. Test reversal on an expendable Mac account before recommending it to a whole team.
- Launching with multiple folders, a missing path and a file selection should preserve valid requests in order. A remote-host file URL must never resolve to the same path on this Mac.

## Copy, move and undo

Dragging a file onto a tab should make the destination unmistakable. The highlighted tab and the text at the bottom identify the action and folder. A split tab targets its active pane. A last-second change of pane or folder must invalidate the previous proposal.

- Copy two tracks with **⌘C**, change tabs with **Control-Tab**, and paste with **⌘V**. Compare the bytes and keep the original files. Change the clipboard before clicking an old Paste Here button. The button must decline the stale request.
- Drop a track on a different tab, a folder in the sidebar and a disposable drive. Check the result in both tab orientations. Verify undo and redo with duplicate names, nested folders and simultaneous copies.
- Moving an item to its current folder should tell you it is already there. An Undo offered by that message could undo an unrelated operation.
- When moving files between drives, Rove copies first and checks the source and destination before moving the original to Trash. A recorder could finish writing a track inside a subfolder during that check. In a test, this left the newest recording in Trash. Rove now checks the original again under its new name and restores it if it changed.
- A second test created another recording at the old path just as Rove tried to restore it. Rove reported the conflict and preserved the new file, the copy on the other drive and the original in Trash. In this case, review all three before emptying Trash.

### Music transfer checks

We tested three drop targets in build 32 with generated M4A files and disposable exFAT disks. Dragging to another tab, across a side-by-side split and onto the drive entry in the sidebar each produced a byte-identical copy and preserved the original. The drive had a visible outline and the prompt named the destination. We ejected the images. No physical SSD was used.

In build 31, the same gestures worked on a horizontal tab, a vertical tab and the lower pane of a stacked split. An isolated clipboard test copied two tracks with **⌘C → Control-Tab → ⌘V**. A separate keyboard check confirmed that **⇧P** entered P and **Space** opened and closed the preview. The [live test driver](../script/verify_copy.swift) supports tabs and split panes. The drive test used an extra check that the sidebar destination belonged to the generated disk image.

APFS supports exclusive rename. For filesystems that reject that operation, Rove coordinates the move with other cooperating clients and asks Foundation to reject existing names. A process that ignores coordination, hardware failure, and filesystem-specific behavior remain reasons to keep backups. A disk image measures filesystem behavior. Physical drive speed and reliability need separate hardware tests.

## Typing in the current folder in build 39

The AppKit list now keeps existing cells when a compatible name search starts or narrows. A reused cell must show the new file’s icon, tags, name, size, tooltip and accessibility value. The [regression test](../Tests/RoveAppTests/SearchScrollerTests.swift) also checks that a folder loses its disclosure button in search and regains it on exit. [Typing measurements](../benchmarks/TYPING.md) cover both scroll bar styles and three folder sizes.

We ran the packaged app in a temporary profile. The Name column stayed at 401 points through four cycles from 73 matches to one and back. In List, Icons, Columns and Gallery, Escape restored the original selection after both a filtered and an empty search. Space then opened that file. We also checked that the two split panes painted hidden entries, including the selected row, with Desktop above and below Documents. The split check passed on Apple silicon and under Rosetta.

## Watching an open folder in build 38

A read-only review by Claude Code (Opus 5.6, high effort) covered the directory monitors, the search index, selection, the AppKit list and the Settings window. It flagged four paths to measure. We used generated files and the same release-mode harness on the old and new builds. The numbers below come from the tests we ran after the review.

- **An import could keep the list stale.** Build 37 restarted a 200 ms timer every time it saw another change. A new file every 50 ms kept the timer from firing. Build 38 schedules a check on the first write, keeps the current list usable and combines updates that arrive during that read. A direct write to a single regular file can use the existing name index. A change to an unrelated hidden file need not refresh the preview.
- **Subfolder queries could spend too much time rescanning.** When only one file changes, Rove can validate the recorded directories and update the indexed file. A new name, an uncertain change or missing directory records can still require a full walk. The delay after a slow read now reflects its cost. A manual refresh or a new query can interrupt the wait. See [CPU time and the delay before new matches appeared](../benchmarks/LIVE_FOLDERS.md).
- **Matching a selection to a large replacement list could block the main thread.** The worker now handles the ordinary case. A click during the scan takes precedence over the saved selection. [Live folder tests](../Tests/RoveAppTests/LiveFolderTests.swift) check selection, sorting, file sizes, two hard-linked names and the selected preview.
- **Clearing a search could lay out the columns twice.** The list now restores the rows before it releases the reserved scroll bar space. The packaged app test narrowed 73 matches to one four times and deleted the final character after each edit. The Name column changed from 401 to 418 points in all four trials on build 37. It stayed at 401 on build 38. Escape restored the original selection. See [edit timings and width measurements](../benchmarks/EDITING.md).

The review found no performance issue in the Settings search index. The [Settings check](../script/verify_welcome.swift) also passed on build 38. These checks cover one Mac and a finite set of workloads.

## Searching while files change

Build 34 keeps the first useful results in the toolbar search while a recursive scan finishes. Further typing keeps the old list visible until matching rows arrive. A pending Return belongs to the newest query. Stop discards it. A change to the selected file or a new match must still appear.

We ran the same [window check](../script/verify_tags.swift) against builds 33, 34, 35, 37, 38 and 39 on one Mac. Each run opened a generated album, searched for `pier` with Subfolders on, selected the second track, then switched between `pie` and `pier` 18 times. Both terms match the same files. The check made unrelated writes roughly every 42 ms and sampled the two song rows and part of the inspector in the disposable window.

| Observation | Build 33 | Build 34 | Build 35 | Build 37 | Build 38 | Build 39 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Background writes | 98 | 103 | 105 | 102 | 104 | 103 |
| Sampled frames during editing | 158 | 193 | 176 | 179 | 197 | 190 |
| Large changes in the sampled list area | 34 | 0 | 0 | 0 | 0 | 0 |
| Large changes in the sampled inspector area | 34 | 0 | 0 | 0 | 0 | 0 |
| Samples with the wrong selection | 203 of 323 | 0 of 348 | 0 of 361 | 0 of 342 | 0 of 350 | 0 of 348 |
| Empty lists or lost search focus | 0 | 0 | 0 | 0 | 0 | 0 |

A large change affected at least 8% of the sampled pixels between adjacent frames. The selection counts describe observations rather than distinct actions. The test samples part of a single window, so it can miss other changes. The separate `--subfolders` mode inserts a new matching track and checks that it appears without losing the selection. The `--shortcuts` mode checks macOS tag metadata, Undo, Quick Open, capital P and Space.

The [indexed filename test](../benchmarks/SPOTLIGHT.md) measures the Mac-wide picker separately. Opening the toolbar’s local search never requires a system-wide query.

## Indexed files in user folders

Build 36 fixes a path mismatch. Spotlight may report an item in Documents under `/System/Volumes/Data/Users/…`. Previously, the system-volume exclusion removed it. Rove now maps known user-facing Data volume paths to their normal locations before filtering or comparing identities. It keeps exclusions for hidden items, package contents, caches, Mail and Messages. Physical and logical spellings count as one visible result.

The [filename tests](../Tests/RoveAppTests/SpotlightFilesTests.swift) cover 21 synthetic names with accents, reversed words, duplicate paths and a change to visibility between two batches. The [integration tests](../Tests/RoveAppTests/FinderIntegrationTests.swift) exercise ⌘P from both shortcut presets. Set `ROVE_TEST_SPOTLIGHT=1` for the indexed system app test. With an indexed copy of Rove in `~/Applications`, add `ROVE_TEST_INSTALLED_ROVE=1` to search for it by name and reveal it in its parent folder without launching it.

## When results arrive out of order

Build 35 adds checks for a search that finishes after the user has already moved through a partial result. The [Quick Open tests](../Tests/RoveAppTests/QuickOpenSessionTests.swift) supply the two pages in a known order. They verify that a reordered file stays selected by path, a missing file leaves no selection and a queued open cannot target its replacement. A failed second Spotlight query retains the first page with an incomplete status. A successful empty answer clears it. Switching queries, scopes or hidden-file preferences must never restore a page from the previous request.

The [index tests](../Tests/RoveCoreTests/SearchTests.swift) compare refinements against an independent search, including Unicode, deletion, truncation and the boundary between 128 and 129 candidates. The [table tests](../Tests/RoveAppTests/SearchRowTests.swift) check displayed sizes, dates, filenames and accessibility values when rows change or move outside the viewport. Changes to the result count below the viewport should leave unchanged cells in place.

## Working at speed

A comparison with Rex suggested a useful test of attention to detail. After splitting a tab, zooming a pane and returning to the split, did the same pane, scroll position and selection survive? In Rove, **⌃W**, then **Z** toggles the active pane. Both views stay mounted. Transfers to the unseen pane are disabled.

The file list also has to survive a refresh during a transfer. Select a different file while copying in a split. The new selection must still be there when the copy finishes. Use Space to open and close its preview. Type **⇧P** to filter by the letter P.

### Verification in build 32

The [live test suite](../script/verify_folder_opening.swift) ran on Apple silicon and with the Intel executable under Rosetta. Each run checked eight returns from search. We selected note 141 of 150, filtered it out, pressed Escape, then pressed Space to verify a line unique to that note. We repeated this with an empty search in List, Icons, Columns and Gallery.

The same suite checked that 40 cells were painted across two panes, including a selected hidden file. It also checked Markdown, native Quick Look, text and photo previews, PDF paging and search, switching the inspector between panes, reopening the window and receiving folder requests from macOS. Physical Intel hardware remains untested.

## Publishing a result

[Measurements](../benchmarks/README.md) identify the app build, machine, disk-cache conditions and sample size. Show first opens alongside repeat opens. An inspector can do work before the open command, so the control with preloading off matters. A timed keyboard lookup and a new search typed into an empty field answer different questions. Publish the losses as well as the wins.

The film uses generated names and separate window recordings. The chart uses the actual benchmark observations. A recording alone cannot establish a typical latency. A ratio from one warm folder does not describe file copies, launch time or every Mac.

## Distribution

The public beta is ad hoc signed. Gatekeeper can block it on another Mac. Publish checksums, let people try the browser demo first and provide a tagged source build. Developer ID signing, notarization, a fresh download on a separate Mac, and testing on physical Intel hardware are still useful release checks. Avoid recommending changes to system security settings.
