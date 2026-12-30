# Rove beta review

We asked independent reviewers to look at the first launch, Mac integration, data safety and performance claims. The guiding question was whether someone could trust Rove with their own files after trying it for a minute.

## First launch

A file manager has an awkward first impression if the first thing it shows is a privacy alert. The welcome window now uses a tiny in-memory folder. Try filtering a list and opening a preview without giving Rove a folder. You can skip the tour and replay it from **Help → Welcome to Rove…**. Opening a folder directly bypasses the tour.

The illustration, Dock icon and disk image share the same sunset and island scene. The wing of the bird folds into a folder. On older systems a pre-rendered icon preserves the same silhouette. Check the icon at 16 points, in the Dock, and in dark and tinted appearances. The bird, folder tab and eye should remain distinct at small sizes.

The setup screen separates the shortcut layout from folder handling. Either choice can be reversed independently. When a protected folder needs a size calculation, the inspector offers a button so a background scan of its parent won't silently request access to the folder. Test with both an allowed and a denied folder. Rove needs to show a recovery path when macOS denies access.

### First-run checks in build 32

The [onboarding test](../script/verify_welcome.swift) ran in a separate preferences domain. It filtered the sample folder, opened a preview with Space, returned with Escape and stepped back through the tour. It also checked a folder arriving mid-tour, restoring that folder on relaunch, and opening another folder directly on a fresh install. Finder shortcuts persisted, Help could replay the tour and the Mac kept its starting default folder app.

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
