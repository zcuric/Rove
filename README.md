# Rove

A native macOS file manager for people who work from the keyboard. Type to search the current folder, compare directories side by side, collect files on a shelf, or open a terminal right under the list.

**[Download Rove 0.1.0 beta for Mac (ZIP)](https://github.com/zcuric/Rove/releases/download/v0.1.0-beta.42/Rove-0.1.0-beta-macOS.zip)** · [Checksum](https://github.com/zcuric/Rove/releases/download/v0.1.0-beta.42/SHA256SUMS) · [Setup](#finder-integration) · [Benchmarks](#performance) · [Shortcuts](#shortcuts)

**Build 42** · Notarized by Apple · macOS 14 or later · Apple silicon and Intel · [Release notes](https://github.com/zcuric/Rove/releases/tag/v0.1.0-beta.42)

![Rove showing photo thumbnails, a second pane with folder sizes and three images on the shelf](docs/images/split.png)

[**Try Quick Open, split tabs and groups in the browser**](https://zcuric.github.io/Rove/#demo) · [Watch the 44-second film](https://zcuric.github.io/Rove/#film) · [See the measured results](https://zcuric.github.io/Rove/#speed)

## Install

The universal app targets Apple silicon and Intel Macs running macOS 14 or later. Classic works throughout that range. Liquid Glass requires macOS 26 or later. The full suite ran on Apple silicon. The Intel executable also passed live checks under Rosetta for opening folders, showing hidden files in splits and previewing files. Physical Intel hardware was untested.

1. Open the ZIP and drag **Rove** to **Applications**. If updating, finish active transfers and terminal sessions, quit Rove and replace the old copy in the same Applications folder. This preserves your tabs and settings.
2. Launch Rove from Applications. It can remember tabs and split layouts. Shell processes, temporary searches, file selections and Undo history end with the session.
3. For Finder shortcuts or default folder handling, choose **Rove → Set Up Folder Opening…**. [How to switch back](#finder-integration).

**Folder access.** macOS may ask about Desktop, Documents or Downloads when you first open a folder or after an update. Other panes can keep loading. To review a decision, see [Apple’s Files & Folders guide](https://support.apple.com/guide/mac-help/control-access-to-files-and-folders-on-mac-mchld5a35146/mac). Rove keeps disconnected folders in their tabs so you can reconnect and choose **Try Again**.

**Signing.** Castel Code d.o.o. signed build 42 with Developer ID. Apple notarized the app and the ZIP includes its ticket. If you saw “Rove Not Opened” with an older beta, use the ZIP above and check that you’re opening the new copy. If macOS still blocks it, [review Apple’s guidance](https://support.apple.com/en-us/102445). You can also build from source with Xcode.

```sh
git clone --branch v0.1.0-beta.42 https://github.com/zcuric/Rove.git
cd Rove
./script/install.sh
```

<details>
<summary>Verify the download</summary>

Download the ZIP and SHA256SUMS to the same folder and run `shasum -a 256 -c SHA256SUMS` there. The build 42 ZIP has SHA-256 `4ca620f9fae4baabab639914aed4e8f899af67032ece57b0aeecdae9296a945e`. After extracting it on macOS, run `spctl --assess --type execute --verbose=4 Rove.app` to check Gatekeeper’s verdict. The release app should report `Notarized Developer ID`.

</details>

## Get started

**Split tabs** · Drag a tab onto another tab. Move toward the left, right, top or bottom of the destination tab to preview the layout. Release to join them. Choose **Separate Tabs** to put both folders back. [Group tabs by project](#tab-groups), pin the ones you use every day or move a tab to another Rove window.

**Copy between tabs** · Copy music or any other files by dragging them straight onto another tab or a drive in the sidebar. Check the highlighted destination and the path at the bottom of the window before releasing. If the tab has a split, it uses the pane that was active last.

**Prefer the keyboard?** Select files, press **⌘C**, switch tabs with **Control-Tab** and press **⌘V**. Rove shows the item count, **Paste Here**, a progress indicator and an Undo action after a successful copy. **⇧P** types a capital P. Use **Space** to preview a selection and **⌥⌘Y** to start a slideshow.

**First time here?** Try the interactive welcome tour on sample files. Choose Rove or Finder shortcuts independently of the default folder app. Skip setup at any time and replay it from **Help → Welcome to Rove…**. Opening a folder directly bypasses the tour.

![Rove welcome window with the blue folder above the bay, Skip setup and Try Rove](docs/images/welcome.png)

**Keep your place** · Select a different file while a transfer finishes and Rove keeps your choice. Press **Escape** in folder search to return to the files you had selected. Switch to **Icons** and the selection scrolls into view.

**Keyboard shortcuts** · Press **⌃W**, release it and press **+** or **−** to resize a split. Use **=** to return to equal sizes. Browse large tab sets with **⌃Tab** and **⇧⌃Tab**. Use ↑ or ↓ and Space to preview files in a mixed command search.

**Preview from any column** · Select a file in a neighboring column with the keyboard or an accessibility tool, then press **Space**. Rove shows a preview. Press **Space** again to return to the same selection.

**Split fixes** · The inspector updates its total as you move between panes. F5 and F6 follow keyboard focus, including moves between panes with Accessibility. While a transfer runs, F5 no longer opens Rename. Selected toolbar icons keep their contrast when the window appearance differs from macOS.

Hover over a toolbar icon to see its action and current keyboard shortcut. Closing the last window keeps Rove ready to reopen by default. Press **⌘Q** to quit.

1. Open a folder and type a few letters. Use ↑ and ↓ to choose a hit, Return to open it, Tab to focus the results, and Escape to clear the search.
2. Press **⌘P** for [Quick Open](#quick-open). Type words from a filename to search this Mac, or press ⇧Tab to search subfolders by path or initials. Press ↓ and Space to preview a match or ⌘Return to reveal it.
3. Press **⌘K**. Look up commands, tabs, active terminal sessions, pinned searches, recent folders, and files here. Type `@` for files only, `>` for commands only, or a path beginning with `/`, `~`, `./`, or `../`. Tab completes folder names.
4. Press **⌘B** on a selection to collect it. Visit another folder, collect more items, then press **⌥⌘B** at the destination to copy the shelf.
5. Press **⌘,** to open Settings. Use **⌘F** to search for a setting or type a shortcut such as `cmd p`.

![The command palette in Rove](docs/images/palette.png)

### Window appearance and icons

Choose **Settings → Appearance** for Liquid Glass or Classic. The native AppKit toolbar groups actions and manages overflow. On macOS 26 and later, the sidebar, search field and selected horizontal tab use [Apple’s Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/liquid-glass). These controls have custom layouts so you can move tabs and resize panes. File rows, photos and terminal content stay opaque. Classic and Reduce Transparency switch off the glass effect on the custom controls. [See what macOS draws and how to check the details.](docs/LIQUID_GLASS.md) [View a split in light mode.](docs/images/selection.png)

The Rove icon uses [Icon Composer](https://developer.apple.com/documentation/xcode/creating-your-app-icon-using-icon-composer) for light, dark, clear and tinted appearances. The blue folder and white paper arrow are back from build 30. Older systems use pre-rendered sizes of the same artwork. The welcome tour uses the app’s own icon.

Rove shows each app’s own macOS icon. This applies in Applications, other folders, search results and the command palette. Visible rows load app icons in the background. Rove reuses the result until the app changes.

With the icon theme enabled, a red note marks music files such as MP3, FLAC and MIDI. A violet waveform marks formats such as WAV, AIFF and CAF. The **Kind** column and a `kind:audio` search recognize the same formats. For system file icons, turn off **Use VS Code icons** in **Settings → Appearance**.

![The note and waveform file icons in light and dark mode, shown at 18, 24, 30 and 96 points](docs/images/audio-icons.png)

### Customize your workspace

Press **⌘,** for Settings. **⌘F** focuses the sidebar search. Enter a label such as `Window material`, a keyword like `hidden`, or a supported app name such as `Rex` or `Codex`. Use the arrows to choose a section and press Return. Use **⌘[** and **⌘]** to go back and forward. Rove remembers the last page when you reopen Settings.

[![Rove Appearance settings with System, Light and Dark previews](site/art/settings.png)](site/art/settings.png)

[Try a few settings in the browser](https://zcuric.github.io/Rove/#demo). Choose **Settings** below the sample folder. Change the theme or row spacing, show hidden files or hide filename extensions. These choices last only in the demo. **Reset demo** restores the original samples and appearance.

The **Shortcuts** page groups keys by task. Search for a command or type a key combination such as `cmd p`, `control p` or `⌘P`. The guide follows your Rove or Finder preset. The same key can have different meanings in a file list and an open picker.

| Settings page | What you can change |
| --- | --- |
| General | Reopen previous tabs or choose a starting folder. Keep the last window ready for a quick return. Manage history, shelf persistence, and which app opens folders. |
| Appearance | Liquid Glass or Classic, System / Light / Dark, row spacing, tab icons, inspector, toolbar, path and status bars, and VS Code icons. |
| Sidebar | Vertical tabs above Favorites, in Locations or below Locations. Pick favorite destinations and Finder tags, show free space and choose 1–20 recent folders. |
| Toolbar | Add, remove and reorder buttons. Turn off **Show tooltips sooner** to use system tooltips and timing. Drag a button in the tab bar, use its shortcut menu or use the arrows in Settings. Extra buttons move into an overflow menu on narrower windows. |
| Browsing | Hidden files, filename extensions, photo opening, document previews, formatted or source Markdown, Quick Look, thumbnails, folder sizes, folder grouping and visible columns. |
| Terminal | Integrated or external terminal button, preferred external app, installed assistants and additional CLI executables. |
| Shortcuts | Rove or Finder key bindings. Find an action or key across the app, previews and terminal. |
| Advanced | Open folders in new tabs, browse packages, remember customized folder layouts, choose Copy or Move for internal drags, enable spring-loaded folders and control image and folder preloading. |

Drag the sidebar edge, inspector edge, pane divider or terminal top edge to resize. VoiceOver can adjust both side panels and the split divider. Double-click the divider to make the panes equal.

Hold **Shift** while dragging a tab to reorder it, or use its context menu. Right-click a sidebar heading to change tab placement. Recent folders with the same name show their parent paths for context. Drag folders into **Pinned**. Click a heading to collapse that section.

**Remember each folder’s view** stores the last 128 customized folder paths with their view modes, sort order, icon sizes and column choices. Turning it off clears that store. Column widths are shared. **Remember recent folders** retains up to 30 paths. History, saved searches, per-folder views, tab restoration and the shelf are separate settings.

## Tab groups

[Try it with sample folders](https://zcuric.github.io/Rove/#demo). Right-click **Shortlist** and choose **New Split View with Current Tab**. On a touch screen, tap the arrow on the tab. The browser demo uses two tabs and one group, all in memory.

Right-click a tab and choose **Add Tab to New Group…**. If you already have groups, choose **Add Tab to Group → New Group…** or **Move Tab to Group → New Group…**. Name the group and pick a color.

To start from the file list, select up to 48 folders, right-click them and choose **Open in New Tab Group…**. Each folder opens in its own tab. The files stay where they are.

- Drop another tab on the group name or choose **Add Tab to Group**. Click the name to fold or expand the group. The active folder stays visible. Type the group name in **⌘K** to jump to a member.
- Right-click the group to add a tab, edit the name or color, ungroup its tabs or close them together. **Ungroup** leaves the tabs open.
- **Pin Tab** puts a tab at the start of the strip, outside groups. **Close Other Tabs** and **Close Tabs to the Right** (or **Below**) skip pinned tabs. **Pin Folder** in the sidebar is a separate bookmark.
- **Move Tab to Another Window** brings both panes and terminal sessions along. **Show Tabs Vertically** moves the strip into the sidebar. Use **Settings → Sidebar** to choose its position.

Choose **Previous tabs** as the startup option to restore the first 48 tabs from the last active window, including their groups, pins and split layouts.

![Studio group with a Photos and Shortlist split, a pinned Archive and a collapsed Production group](site/art/tab-groups.png)

## Split a tab

**Drag to split.** Drag a tab onto a second tab in the toolbar or sidebar. The highlighted half shows where the folder you’re dragging will open. Move the pointer across the destination tab to choose a different side. Release to join the two views, or press **Escape** to cancel. The folder you dragged keeps focus. [Try it with sample folders](https://zcuric.github.io/Rove/#demo).

![Dragging Photos over the right side of the Shortlist tab, with both folders labeled in the preview](docs/images/tab-drop.png)

[Watch all four positions in Rove](https://zcuric.github.io/Rove/media/tab-split.mp4) · A silent walkthrough using sample folders, with the pointer added to the test window.

**Use the tab menu.** Leave one tab active, right-click a second and choose **New Split View with Current Tab**. The first folder stays on the left. To stack them, choose **Split View → Stack with Current Tab**. Click either name on a split tab to focus that folder. Each pane keeps its search, selection and navigation history. Right-click the split to swap sides, resize the panes equally or choose **Separate Tabs**. A tab with two panes must be separated before joining it with another tab.

**Start from one folder.** Choose **New Split View** on the active tab to select an open tab or create a second view beside or below the first. The toolbar also offers **Split Right** and **Split Down**. Select a folder first to open it in the new pane. Click the active split button to keep the current pane, or to separate the two tabs if you joined them.

The accent line identifies the active pane. The other pane keeps its selection in gray. Use **Sort and Columns** and **View Mode** above each list, or open **More Actions** in a narrow pane. When searching from Columns, Rove switches to a list for the results and restores Columns when you clear the search.

**Keep the original tab open.** Drop a tab on an edge of the **file list** to open another view of the same folder. To reorder tabs, hold **Shift** and drag onto another tab. Shift-drag onto a group member to join its group, or drop directly on the group name.

![Pane commands in a stacked split with Photos above Production](docs/images/pane-commands.png)

Press **⌃W**, release it and press a second key. The guide shows the commands for the current layout. Press Escape to cancel. Text fields and terminals keep their own Control shortcuts.

| Key after ⌃W | Action |
| --- | --- |
| V or S | Split side by side or top and bottom. In a single pane, a selected folder opens in the new pane. Otherwise the new pane starts in the same folder. |
| H / J / K / L or arrow keys | Focus left, down, up or right |
| W or Tab | Switch panes |
| Z | Zoom the active pane or restore the split without losing either scroll position |
| + or > | Grow the active pane |
| - or < | Shrink the active pane |
| X / = | Swap panes or make them equal in size |
| O | Separate joined tabs, or keep the active pane of a single-tab split |

Each tab holds up to two panes. **F5** copies the selection into the other pane and **F6** moves it. With one pane, **F5** opens Rename. While a transfer is running or a pane is zoomed, both cross-pane shortcuts are disabled.

**If you use split transfers, update to build 30 or later.** In build 29, a refresh could replace your selection with an incoming file. Pressing F6 again could then move that file. Build 30 keeps a newer selection, including a deliberate click to deselect. If the highlight and the file list disagree, Rove stops the transfer. Check the highlighted names and try again.

With macOS keyboard navigation enabled, **Tab** follows the window’s focus order. Press **⌃W**, release it and press **W** to switch panes. In a narrow side-by-side split, widen the window or stack the panes to bring the inspector back. Rove keeps your inspector preference.

**⇧⌘.** shows or hides hidden files in both panes, even after swapping their positions. Rove dims dotfiles and files marked hidden by macOS. In List, Icons and Gallery, a single selected item stays in view as hidden files appear above it. If you scrolled away from the selection, Rove leaves you there.

[Compare workflows in Rove, ForkLift, Marta and Raycast](docs/COMPARISON.md)

## Quick Open

[Try Quick Open in the demo](https://zcuric.github.io/Rove/#demo). Choose **Quick Open** above the sample folder, press ↓ twice to select `Vis cover.jpg`, then Space to preview the photo. The demo searches only its four sample folders.

Press **⌘P** and type any words from a filename. Quick Open starts on **This Mac** and searches Spotlight, even when the file is outside the current folder. For example, `zuti camac` matches `Žuti čamac.pdf`. If you already typed a search in the toolbar, Quick Open brings that text with it. **⌘F** keeps the search in the current pane.

For fuzzy matching, press **Tab** to search **Here** or **⇧Tab** to include **Subfolders**. You can also click a scope to switch without retyping. The examples below use those two local scopes.

![Quick Open with Subfolders selected, matching a filename and its parent folders](docs/images/quick-open.png)

| Try | What happens |
| --- | --- |
| `cv` | Finds letters in order. Exact names, contiguous matches and word initials such as **C**ard**V**iew rank highly. |
| `src/ cv` | The slash brings in subfolders. Match both the path fragment and initials, as in `Sources/Controls/CardView.tsx`. |
| `^sources/ .swift$ !test` | Match a relative path prefix and file suffix, excluding paths containing “test”. |
| `'report` or `"meeting notes"` | Require consecutive letters or a literal phrase. |
| `^readme.md$` | Match the whole name in the current folder. With Subfolders on, the anchors apply to the relative path. |
| `cv !'tst` | Find `cv` while excluding fuzzy matches for `tst`, such as `Tests`. |

- **Tab** cycles through **Here**, **Subfolders** and **This Mac**. **⇧Tab** goes back. In a local search, typing a slash expands the scope to Subfolders. Removing it restores your chosen scope. **⇧⌘.** toggles hidden files in both the picker and browser.
- **↑ / ↓**, **⌃P / ⌃N** and **⌃K / ⌃J** move through results. **Return** opens the selection. **⌘Return** reveals it in Rove. **Escape** goes back to your existing view, selection and filter.
- **Space** toggles the preview beside your matches after ↑ or ↓. **⌃/** and the eye button also work from the text field. Use the arrows to browse with the preview open. This also works on file results in **⌘K**. Type `@` to limit the palette to files.
- **⌃V** opens to the right and **⌃X** opens below. Selecting a file reveals it in its folder. If a split is already open, Rove reuses the other pane.
- **⌃P** also opens the picker from a file view. In an editor or terminal it keeps its usual meaning. **⇧P** types a capital P. Add Quick Open to the tab bar in **Settings → Toolbar**.

**Here and Subfolders** search names and relative paths. Rove counts every hit, shows up to 200 and highlights the matches in visible rows. A new search cancels the last one. You can type words in either order. For example, `cv src/` and `src/ cv` give you the same ranking. Rove can score a shared folder once for each group of siblings. If a word rules out a file, Rove tries it earlier on the next file.

**This Mac** uses the [Spotlight index](https://support.apple.com/en-us/102321). **⌥⌘F** and the computer button next to the toolbar search scope also open this view. Each word must occur in the name. For path fragments, fuzzy matching or files on an unindexed drive, use Subfolders. For a first word of three or more characters, Rove checks up to 64 prefix matches first. It then ranks up to 600 recent candidates from a broader query and shows up to 200. The indexed count includes results removed by visibility checks. Spotlight’s coverage depends on the volume, permissions and privacy exclusions.

**While results arrive.** If you move to a file with the arrow keys, the highlight follows that file when the ranking changes. If the file leaves the list, Rove clears the selection and cancels any queued open. Use the arrows to choose another file. If Spotlight returns some results and then times out, the picker keeps those results, marks them incomplete and waits for you to choose.

Fresh subfolder scans can show partial results while the rest of the tree is indexed. Pressing Return before the first result waits for the full ranking. Use the [main search field](#search) for tags, dates and file contents.

For repeated project searches, Rove can keep one local subfolder index per visible pane for up to 30 seconds. On reopening, it checks each directory’s identity and timestamps in the background. A change or a failed check triggers a fresh scan. This reuse is limited to complete indexes up to 16 MiB and 4,096 directories. File metadata and content searches use a fresh scan after the picker closes.

On 50,000 names, [Rove’s matcher](benchmarks/archive/build-30/quick-open-matcher.csv) took 1.08 ms for `ldgr` and fzf took 2.91 ms. Both matched all 50,000 names. The [on-screen test](benchmarks/archive/build-30/QUICK_OPEN.md) includes key delivery and drawing with the picker already open. Rove took **19.71 ms** from the final key to the selected filename. fzf in Ghostty took **21.05 ms**. Both figures are medians across 40 repeats per app.

[Quick Open test method](benchmarks/QUICK_OPEN.md) · [fzf syntax reference](https://github.com/junegunn/fzf#search-syntax)

## Search

Every fresh search starts in the current folder of the active pane. Choose **Subfolders** to include descendants, or **⇧⌘F** in the Rove preset for a flat view of descendants. Expanding a disclosure arrow keeps the search scope unchanged. Use the sliders beside the search field to build a query.

While a subfolder search runs, Rove keeps the last results visible until the next matches arrive. Edits to unrelated files leave the selection, scroll position and inspector in place. Pressing Return during a search waits for matches from the latest query. Stop discards any pending open.

When you keep typing in the current folder, Rove can narrow a complete set of up to 128 previous matches directly from memory. It checks that the new search extends the old term after folding case and accents. Larger searches and any disk access run in the background.

In a single pane, the scope switch and Save Search button take the place of the view buttons while you type. The list stays at the same height. Use the **…** menu or **⌘1–4** to switch views during a search. With a split or the path bar hidden, scope controls appear above the results.

| Query | What it finds |
| --- | --- |
| `rpt` | Names matching the letters in order, favoring contiguous matches and word boundaries |
| `"meeting notes"` | A literal phrase within the name |
| `*.jpg -draft created:<7d` | JPEG names created in the last week, excluding names containing “draft” |
| `report-??.pdf` | Names with exactly two characters between the dash and the extension |
| `kind:image -ext:png,gif` | Image files except PNG and GIF |
| `ext:md,txt text:"release notes"` | Local Markdown and text files containing a phrase |
| `tag:"Review Needed" -tag:Archived` | Items with a Finder tag, excluding a second tag |
| `tag:*` | Everything carrying at least one Finder tag |
| `kind:folder modified:>30d` | Folders last modified more than 30 days ago |
| `kind:document size:>50kb size:<5mb` | Documents within a file size range |
| `added:<24h` or `accessed:<2w` | Items with a recent date added or last access timestamp |

Terms combine with AND. Kinds include `folder`, `file`, `image`, `audio`, `video`, `document` and `archive`. Use age units `m`, `h`, `d` and `w`. Size predicates use file size. Use the Size column to order folders by their recursive totals. Access dates depend on what the filesystem records.

Press **Escape** to clear a folder search and return to the previous selection in List, Icons, Columns or Gallery. If Rove replaced the original folder listing during the search, it discards the old row positions to avoid selecting a different file.

**⌘S** pins the current query, folder and scope. Reopen it from Pinned or ⌘K. Saved searches are local to Rove. Right-click the Back or Forward arrow to jump through history.

Rove builds an in-memory name and metadata index as it reads each directory. It uses a separate, cancellable index for recursive searches. Search shows up to 10,000 ranked hits and the total match count. Normal browsing has no result cap. Recursive search skips package interiors, symbolic link traversal and some broad system, mount and user Library subtrees. Open one of those directories directly to search it.

As you type a longer name, Rove can score just the previous matches again. It does this only when it has every match and the list is small. A change to the directory, a broader query or a new filter sends the search back to the full index. Matching and sorting run in the background. The window can show a completed result as soon as it finishes handling the keypress.

Only an explicit `text:` filter reads file contents for search. It matches case-insensitive phrases in local UTF-8 files up to 8 MiB. It skips binary files, links, packages, cloud placeholders and inaccessible files. Rove retains hit flags and a bounded set of short excerpts in memory to refine searches. This filter does not extract text from PDFs or office document formats. Name, metadata and tag filters run first. Double the quotes inside a quoted phrase to search for literal quotes, as in `tag:"Review ""A"""`.

## Shortcuts

The following keys use the default Rove preset. **⌘K**, **⌘P**, **⌃P** and the terminal keys stay available in both presets.

| Keys | Action |
| --- | --- |
| ⌘P / ⌃P | Search this Mac in Quick Open. The Control shortcut works while browsing. |
| ⇧⌘P | Command palette in Rove, inspector in the Finder preset |
| ⌥⌘P / ⌥⌘F | Toggle the path bar or search This Mac |
| ⌃⌘L / ⌃1–7 / ⌃0 | Edit tags, toggle a favorite or remove all tags from the selection |
| ⌘F / ⌘K / ⇧⌘G | Focus folder search, open the command palette, go to a folder |
| ⌘1 / ⌘2 / ⌘3 / ⌘4 | Icons, List, Columns, Gallery |
| ⌥→ / ⌥← | Expand or collapse the selected folder in List view |
| ⌘↑ / ⌘↓ | Go up or open the selection |
| ⌘[ / ⌘] | Back or forward |
| ⇧⌘. | Toggle hidden files |
| ⌘I / ⌥⌘I | Toggle inspector or open Get Info |
| ⌃⌘S / ⌘/ | Toggle sidebar or status bar |
| ⌘T / ⌘W / ⇧⌘T | New tab, close, reopen a closed tab |
| ⌃Tab / ⌃⇧Tab | Next or previous tab |
| ⌥⌘N | New window |
| ⇧⌘\ | Toggle vertical tabs |
| ⌘\ / ⌥⌘\ | Split side by side or top and bottom. Repeat to close the split. |
| Tab / ⌃W W / ⌥⌘S | Switch panes with Tab when keyboard navigation is off, or press ⌃W then W. Swap sides with ⌥⌘S. |
| ⌃W | Show [pane commands](#split-a-tab) |
| ⌘Return / ⌥⌘Return / ⇧⌥⌘Return | Open the selected folder in a tab, in the other pane or below |
| ⇧⌘D / ⌘S | Pin the folder or save the active search |
| ⌘B / ⇧⌘B / ⌥⌘B | Collect selection, toggle shelf, copy shelf here |
| ⇧⌘N / ⌘N / ⌃⌘N | Create a folder, create a file, group the selection into a folder |
| ⌘R or F2 | Rename a file or preview batch renames |
| F5 / F6 / F7 | Copy to the other pane (Rename in a single pane), move to the other pane, create a folder |
| ⌘X / ⌘C / ⌘V | Cut, copy or paste |
| ⌥⌘C / ⌥⌘V | Copy paths or move copied files here |
| ⌘D / ⌃⌘A | Duplicate or make a Finder alias |
| ⌘Delete | Confirm moving the selection to Trash |
| ⌘Z / ⇧⌘Z | Undo or Redo |
| ⌥⌘R | Read this folder again |
| ⌥⌘K / ⌘E | Connect to a server or eject a supported volume |
| Space / F3 / ⌘Y | Preview the selection. ⌘Y always requests system Quick Look. |
| ⌃⌘Y / ⌥⌘Y | Photo viewer or slideshow |
| ⌘J / ⌃⌘J / ⌥⌘J | Toggle the terminal panel, start a new terminal tab here, open the external terminal |
| ⇧⌘J | Inspect this folder with an installed assistant |

In the Finder preset, Return renames a selection while browsing and opens a match in search. ⌘↓ opens the selection in either case. The preset also uses plain left and right arrows for folder disclosure, ⌘N for a window, ⌘I for Get Info, ⇧⌘P for the inspector, ⌥⌘S for the sidebar, ⌥⌘P for the path bar, ⇧⌘T for the tab bar, ⌃⌘T to pin, ⇧⌘D for Desktop, and ⌥⌘Y for slideshows. Check **Settings → Shortcuts** for the current mapping. Some keyboards require Fn for F-keys.

## Document previews

![A Markdown document in Rove with a task list, table, code and the Formatted and Source controls](docs/images/markdown.png)

Select an item in **List, Icons, Columns or Gallery** and press **Space** or **F3**. Rove opens its photo viewer, document reader or macOS Quick Look according to your preferences and the file type. A file without an installed preview provider may show only its icon and information. Press **Space** or **Escape** to close the preview.

In folder search, Quick Open or the **⌘K** palette, use ↑ or ↓ to select a file and press **Space**. Click in the field or move the insertion point to type a space again. Folder path completion, text editing and the terminal keep spaces for typing.

- In Markdown, choose **Formatted** or **Source** in the reader or in **Settings → Browsing**. The choice also applies to the inspector and embedded previews. Formatted view uses native text for headings, lists, tables and code. External images stay as labels. Complex documents can fall back to source.
- In the reader, **J / K** or **↓ / ↑** moves through files in the current order.
- In text and code, use **⌘F** or **/** to find text, **⌘+ / ⌘−** to adjust the type size and **⌘0** to reset it.
- In PDFs, use **← / →** to turn pages.
- **⌘Y** opens macOS Quick Look. To use it by default for documents, turn off **Settings → Browsing → Preview text, code and PDFs in Rove on Space**.

![Quick Open with a photo preview, highlighted matches, file sizes and the Space shortcut](docs/images/preview.png)

The reader shows up to 64 KiB, 1,200 lines or 2,048 characters on one line, whichever comes first. It marks partial previews. Find searches the displayed excerpt. Rove renders a page at a time for local PDFs up to 24 MiB. Other formats, larger PDFs and multiple selections can use Quick Look. Rove checks for changes before reusing a cached preview and skips cloud placeholders during automatic previews.

## Browsing and file operations

In a single-file Quick Look preview, ↑ and ↓ follow the visible order when the system preview leaves those keys available. Escape returns to the selected item. Multi-file previews and the shelf keep their own list. Rove asks before opening 20 or more separate items at once.

Right-click a List column header to choose columns. Drag headers to reorder or resize. Click a heading to sort, then click again to reverse. Available columns include Name, Kind, Size, Date modified, Date created, Date added, Last accessed, Extension, Where, Files inside, Owner ID and Permissions. The default layout drops lower-priority fields in narrow panes. Custom columns can scroll horizontally.

- **Compare Folders** compares the top level of two panes by name, type, size and modification time. Click a difference count to select rows on that side. Same-named folders are treated as peers. This is a metadata comparison.
- **Batch rename** supports replacing text, a shared name, prefix, suffix and padded numbering. Review the preview before submitting. Rove preserves extensions during batch renames.
- **Shelf** holds references to files from different folders. Drag a chip out to another app, right-click one to locate or preview it, or use the Shelf menu for Quick Look, paths and aliases. Copy keeps items on the shelf. Move removes the transferred paths. Clear removes only the references. Paths are temporary unless you enable persistence. The shelf follows moves and renames you make in Rove. Files moved outside Rove may need to be collected again.
- **Transfer to a folder** without leaving your current view. Right-click a folder, a tab, a folder in the sidebar or a path component, then open **Transfer to**. Paste or move copied items there. When the shelf has items, you can copy them, move them or make aliases at that destination.
- **Moving and renaming** in Rove updates affected tabs, navigation history, pins, saved searches, recent folders and per-folder layouts across windows. Undo and Redo follow the same paths. An open terminal keeps its own shell session.
- **Drag and drop** copies by default on new installations. Settings → Advanced retains an explicit Copy or Move preference for drops into a file view. Dropping directly onto a tab or a sidebar folder defaults to Copy. Hold ⌥ to copy, ⌘ to move inside Rove, or ⌥⌘ to make an alias when the source supports it. Drops from other apps default to copying. When a file arrives under a name already in use, a copy takes the next available name. A move stops on a conflict.
- **Spring-loaded folders** open while you hold a dragged file over them. Rove uses the system’s hover timing. Stay still after a folder opens and release to drop there, or move to another folder to go deeper. Escape returns to the original location, search and selection. Change this in **Advanced → Dragging files**.
- **Cut and Paste** works across Rove windows. Replacing the clipboard cancels the pending move. For other file managers, use their normal Paste or Move command.
- **Finder tags** use macOS file metadata. New installations show the Tags section by default. Change it in **Settings → Sidebar → Show Finder tags**. Click a tag to filter this folder. Right-click for subfolders and selection actions, or drop files onto a tag to apply it. Use **+** beside Tags or right-click an inspector tag to add a favorite. Hiding a tag leaves your files unchanged. With the file list focused, **⌃1–7** toggles the first seven Rove favorites and **⌃0** clears the selected files’ tags. **⌘Z** undoes a change. **⌃⌘L** edits a mixed selection. Standard colors follow the Mac’s localized labels. Other names have a neutral dot. Badges load for visible, local entries and skip cloud placeholders and symlinks. A tag change needs a writable volume that supports the metadata.
- **Context menus** offer Open With, Share, Tags, Get Info, Show Original, package browsing, compression, terminal access and other actions based on the selection. Search ⌘K for “shell-quoted paths” or “relative paths” to use the selection in scripts.
- **Services** lets supported apps send selected files and folders to **Reveal in Rove** or **Add to Rove Shelf**. macOS controls Services registration and visibility.

Copies get a unique name on conflict. Moves and renames refuse to overwrite unrelated files. Copies finish in a temporary sibling before an exclusive rename publishes the result. Transfers report progress in the footer and can be cancelled. Rove attempts to roll back a cancelled or failed transfer. Keep both volumes mounted until it finishes. Moving between volumes requires a copy and moving the original to Trash.

Undo and Redo keep up to 30 changes in memory per window. They check identities, expected metadata and copied folder trees before reversal. Changes made outside Rove can block reversal. Undoing a copy moves its result to Trash. Redo restores that item, so it needs to remain in Trash. Undo is a convenience, and backups are still important.

### Folder size

List rows, size sorting, the inspector and multi-selection share one in-memory cache across windows. The inspector prioritizes the selected folder and shows a running lower bound (≥) or an estimate (≈) while workers count. Visible rows take priority over background rows. Unknown totals sort last until available. Selecting both a folder and one of its contents counts the contents once. The parent waits for child totals, including pending retries after filesystem changes, and reuses them. Sorting by Size or Files inside requests totals even when background calculation is off.

When you move, copy, rename, create or trash files in Rove, it immediately invalidates the affected totals and schedules updated counts. Undo and Redo follow the same path. Changes from other apps use macOS file events.

Sizes represent logical file bytes. Hidden files and package contents count. Each hard-linked path counts separately, symbolic links are skipped, and mount boundaries or permission limits can make totals partial. Whole volumes, Home and certain system locations require **Calculate**. Rove listens for filesystem changes to invalidate affected results. When a cached child total expires, Rove also clears any parent total that used it, even when another pane is watching the parent. Other branches stay cached. It refreshes a visible folder after an isolated save and groups rapid writes to avoid starting a new scan for every event. Use **Refresh** to reread the current listing.

### Opening a folder again

**Settings → General → Keep Rove ready after closing the last window** keeps the app running. With **Previous tabs** selected, Rove retains one window and its watched folder listings in memory. Closing still ends terminal sessions after confirmation and clears temporary searches. Changes made while the window is closed trigger a refresh. Memory pressure releases the retained window. Disable the setting to quit after closing the last window.

When macOS reports memory pressure, Rove can also release listings in background tabs. Reopening one reads the folder again and restores selected files that still exist. Rove leaves visible splits alone, keeps active search results and avoids copying a large selection into a separate list of paths. [Measure this behavior](benchmarks/INACTIVE_TABS.md).

Rove keeps up to six recently used listings with a combined limit of 96,000 rows. The list, sort order and in-memory name index travel together. File events, directory identity checks, file operations and memory pressure invalidate cached work. Different hidden-file or sort settings cannot reuse an incompatible listing.

In List view each pane can keep the previous table ready to display. Rove checks the saved folder and column layout before using it again, refreshes the visible size cells and moves keyboard and accessibility focus to the current list. Removing a listing from history also releases its rows from the inactive table.

With the inspector open, selecting an eligible local folder can prepare up to 60,000 entries in the background. Opening the folder can reuse a finished listing or continue an in-progress scan. A changed folder, incompatible settings or a truncated preview require a fresh read. Recursive search results are never carried between folders. Turn off **Settings → Advanced → Prepare selected folders in the inspector** to reduce background work.

## Photos

![The photo viewer showing a filmstrip, the inspector and a three-item transfer shelf](docs/images/gallery.png)

Select an image and press Space, or use ⌃⌘Y to browse photos in the current listing. Select several images first for a smaller slideshow. Turn on **Browsing → Open images in Rove’s photo viewer** to use it for double-clicks. With that setting enabled, select several images and use Open to view them as a single collection. The selection stays intact when you exit. Choose system Quick Look on Space if you prefer.

| Key or gesture | Action |
| --- | --- |
| ← / → or swipe | Previous or next photo |
| Home / End | First or last photo |
| P / S / T | Play or pause, shuffle, toggle filmstrip |
| F / Tab | Full screen, hide or show controls |
| R | Rotate the view in 90° increments |
| Double-click, pinch or + / − | Zoom |
| Drag / 0 | Pan while zoomed or reset zoom |
| Escape or Space | Return to the browser |

Rotation is temporary. Rove shares decoded images between thumbnails, the inspector and viewer. It coalesces in-flight requests and preloads nearby frames at low priority. Separate 24 MiB thumbnail and 96 MiB preview caches evict the least recently used images first and clear on memory pressure. These limits cover cached bitmap data. Visible images, active decodes and Quick Look use additional memory. Advanced settings can disable preloading. The background preview path skips files marked as cloud-only.

## Terminal and assistants

Each browser tab owns its bottom panel and horizontal terminal tabs. When the terminal has focus, **⌘W** closes its active session. Drag the top edge to resize. **⌘J** hides the panel while processes continue. Opening it from another folder can start or reuse a shell there. **⌃⌘J** always starts a fresh shell. Closing a tab or window with running sessions asks for confirmation. Reopening a closed tab restores folders and layout only.

**⌥⌘J** opens the current directory in the preferred external terminal. Automatic checks registered executable and command handlers and installed terminal apps. Select Rex, Ghostty, iTerm, Warp or Terminal explicitly under **Settings → Terminal** if installed. This setting also controls the external terminal button. Ghostty is built into Rove through [libghostty-spm](https://github.com/Lakr233/libghostty-spm/tree/2.2.2026122402). The standalone Ghostty app is optional.

**⇧⌘J** opens the assistant picker. Discovery checks executable locations without running a tool. Add an executable manually if it lives elsewhere. With a question, Rove passes a prompt to [Codex](https://developers.openai.com/codex/cli/reference/) in its read-only sandbox, [Claude Code](https://code.claude.com/docs/en/cli-reference) and [Gemini CLI](https://geminicli.com/docs/cli/cli-reference/) in plan mode, or [OpenCode](https://opencode.ai/docs/cli/) with its own configured permissions. A blank prompt opens an interactive session using the tool’s defaults. The selected CLI uses its own credentials, permissions and provider. Files it reads may be sent to that provider. Rex may ask for macOS Automation permission for external assistant launches.

## Finder integration

Try Rove alongside Finder first. Control-click its Dock icon and choose **Options → Keep in Dock**, then drag it beside Finder. Use the same menu to open a pinned location or a new window. Rove leaves Finder’s icon in place. [How the Dock works](https://support.apple.com/guide/mac-help/use-the-dock-mh35859/mac).

Select only the folders you want to open. Rove asks macOS for access when needed. Review choices in **System Settings → Privacy & Security → Files & Folders**. Setup does not grant Full Disk Access. [Manage access on macOS](https://support.apple.com/guide/mac-help/control-access-to-files-and-folders-on-mac-mchld5a35146/mac).

Rove leaves the default folder app unchanged until you explicitly switch it. It checks incoming folders in the background. Requests keep their original order, so an unavailable volume can delay a requested folder while other windows remain usable. To try the workflow first, select a file in Finder and choose **Finder → Services → Reveal in Rove** or **Add to Rove Shelf**. macOS controls the visibility of Services. Assign shortcuts in **System Settings → Keyboard → Keyboard Shortcuts → Services**.

1. Open **Rove → Set Up Folder Opening…** or **Settings → General**. Check the current default and optionally enable **Use Finder keyboard shortcuts**. With Finder shortcuts, Return renames a selection while browsing and opens a match in search. ⌘↓ always opens the selection.
2. Choose **Use Rove…** and confirm. Rove asks macOS to change the [folder association](https://developer.apple.com/documentation/appkit/nsworkspace/setdefaultapplication%28at%3Atoopen%3Acompletion%3A%29). Apps that respect it can now send folders to Rove. The app looks for a matching open pane and keeps filtered searches intact.
3. To undo the change, choose **Restore Finder…** or restore your previous folder app if it remains installed. Do this before removing Rove. You can independently switch keyboard layouts under **Settings → Shortcuts**.

macOS still owns the desktop and system Open and Save dialogs. Apps that explicitly request Finder, including many **Reveal in Finder** commands, can still open it. Rove uses the system Trash. Permanent deletion and Empty Trash stay in Finder.

## Build and verification

[Beta design and safety review](docs/BETA_REVIEW.md) · [Launch clips and demo notes](docs/LAUNCH.md)

Run `python3 -B script/test_transfers.py` on macOS to create fresh APFS and exFAT disk images, exercise [the transfer tests](Tests/RoveCoreTests/VolumeTransferTests.swift) with generated audio and detach both images. The script accepts no drive path. It checks duplicate names, concurrent writers, metadata, cancellation, an unavailable destination, changed copies, late edits inside an album, restore conflicts and Undo. The [welcome check](script/verify_welcome.swift) uses an independent app identity and avoids changing the folder default.

Use a current Xcode installation with the macOS 26 SDK or newer and Swift Package Manager. Run commands from the Rove directory. The first build fetches pinned packages, including the Ghostty binary. The standard build uses the host architecture. For both architectures, set `ROVE_UNIVERSAL=1`.

```sh
./script/build_and_run.sh --build-only
open dist/Rove.app
./script/swift_macos.sh test -c release
```

**--build-only** packages without quitting an open session. **--verify** requests a graceful quit of this checkout’s app before launching a fresh copy. The build wrapper supplies the selected SDK to the Swift compiler and link driver. For release builds, it asks compatible Swift toolchains to generate direct type metadata accessors to reduce first-window layout work.

**Install from source.** Run `./script/install.sh` for a new build in `~/Applications`. Use `--replace` to update a closed Rove copy, `--to /Applications` for a different install directory, or `--skip-build` to copy an existing verified build. The installer refuses to overwrite an unrelated app or a symbolic link. It leaves folder associations alone.

**Test folder opening.** After building, `swift script/verify_folder_opening.swift` sends five folder requests through macOS to an isolated copy of the app. It checks startup, switching folders, repeated requests, and that your default folder app stayed the same. You can pass the path of a Rove app to check another local build. Put **--intel** before the path to check the Intel executable on an Intel Mac or a Mac with Rosetta installed. The test runner needs existing Accessibility access to read its test window’s title. This permission is optional for everyday browsing.

**Test the timing of a second move.** Run `swift script/verify_transfer.swift` to select a different file while the destination is refreshing. The [test](benchmarks/README.md#checking-a-transfer-during-refresh) checks which file actually moves back and verifies both files’ contents.

**Test reopening and transfers.** Run `swift script/verify_folder_opening.swift --reopen`. The test uses disposable files, checks both inspector totals and sends F5 and F6 to a table focused through Accessibility. It then closes the last window, requests a different folder and checks every row on the next reopen, including a renamed middle file. An edit that changes only the file size must update the inspector.

**Test hidden rows.** Run `swift script/verify_folder_opening.swift --hidden` to restore temporary Documents and Desktop folders in a stacked split. The check adjusts the divider through the accessibility API, toggles hidden files, selects a hidden row and verifies all four columns on screen, then swaps panes and repeats. It uses existing Accessibility and Screen Recording access. It captures only the isolated test window and keeps the image in memory.

**Test Escape and Space.** Run `swift script/verify_folder_opening.swift --selection` with the keyboard and pointer idle. It starts with 150 Markdown files and selects file 141 below the initial viewport. For List, Icons, Columns and Gallery it switches to a search that hides that file, presses Escape, then verifies a unique line inside the Space preview. It also checks an empty search. Add `--intel` to test a universal build under Rosetta.

**Test Space and Markdown.** Run `swift script/verify_folder_opening.swift --previews` with the keyboard and pointer idle. It uses a temporary folder, checks both Markdown modes and Quick Look in all four views, then tests images, RTF, PDF paging, Quick Open, `@` results and spaces in search. It checks that closing previews and the assistant chooser restores access to the file list. No assistant is launched. It stops if the test window loses focus.

**Test neighboring columns.** Run `swift script/verify_folder_opening.swift --columns` to verify Space in both the parent and child columns. The test focuses a table, selects a file with ↓ or Accessibility, checks for that file’s marker text in the reader, then closes the reader and checks the selection.

**Measure startup.** Run `swift script/measure_startup.swift --repeat 6 dist/Rove.app` for fresh processes. Add `--tabs 48` to restore 47 other folders with the final tab selected. Use `--vertical` for sidebar tabs. Add `--reopen 4` to also close and reopen the same process, alternating an unchanged folder with a new file. The CSV separates time to the first on-screen window from time to a verified file count and filename through Accessibility. A new process can still benefit from the operating system’s file cache.

**Package a release.** Run `./script/package.sh --notarized-zip /path/to/Rove.app` on an Apple-notarized Xcode export. The packager verifies the app and the copy extracted from the ZIP. [Distribution and signing](docs/DISTRIBUTION.md) covers cloud signing and local DMG builds.

To run the optional window, image, terminal and performance checks, generate an isolated fixture in a new directory. Its 12 synthetic JPEGs require no access to your photos. Reuse the same fixture on later runs by skipping the first three commands.

```sh
mkdir -p .build
swiftc -O script/make_ui_fixture.swift -o .build/Fixture
.build/Fixture .build/RoveUI/QA
ROVE_BENCHMARK=1 ROVE_UI_FIXTURE="$PWD/.build/RoveUI/QA" ROVE_GHOSTTY_PROBE=1 \
  ./script/swift_macos.sh test -c release
```

Window tests write only their own window renders to **.build/RoveUI/Screens**. The optional external probe needs Ghostty installed and briefly opens a separate instance with a test command. Local PTY and argument tests do not invoke AI providers. Without the environment flags, the opt-in checks skip.

**Check the toolbar and tags.** Run `xcrun swift -O script/verify_tags.swift --subfolders dist/Rove.app` on an idle Mac with Accessibility access. The check creates a disposable copy of the app, searches a generated album and verifies that the list, selection and editor stay in place while files change. Use `--columns` to check column positions, selection and Escape while narrowing 73 matches to one and deleting the last letter. Use `--shortcuts` to test Finder tags, Undo, Quick Open, capital P and Space. Use `--frames` with Screen Recording access to sample only the isolated test window during repeated edits. The frame check keeps samples in memory and saves no images.

**Check Spotlight.** Run `ROVE_TEST_SPOTLIGHT=1 ./script/swift_macos.sh test -c release --filter FinderIntegrationTests` on a Mac where Spotlight has indexed TextEdit. The ordinary suite uses synthetic metadata and exercises cancellation without requiring the system index.

**Check the search index.** Run `ROVE_BENCHMARK=1 ./script/swift_macos.sh test -c release --filter RefinementTests` to compare 15,300 edits with full scans of 4,096 generated filenames. The [test](Tests/RoveCoreTests/RefinementTests.swift) checks match counts and the order of every result as you type, backspace, change filters and vary the result limit. It needs no screen access or existing files.

## Performance

### Filename lookup in build 41

In one open folder of **50,000 generated files**, Rove’s filter took **24.9 ms** from the last keystroke to a stable, selected row. Finder’s type-to-select took **742.7 ms**. These are medians across the same 20 filename prefixes on an M3 Pro with a warm cache. [See the paired results and timing method](benchmarks/archive/build-41/).

### Typing in the current folder in build 39

Rove reuses visible cells when you start or narrow a filename search. On an M3 Pro, the median time to update the table after the first character fell from **7.79 to 3.77 ms** in a folder of 1,000 files and from **9.78 to 5.52 ms** with 10,000 files. At 50,000 files the first character still took about **11.35 ms**, and its p95 rose from 41.80 to 47.71 ms. The next ten characters took 4.45 ms each at the median, down from 6.28 ms.

These [5,760 edits](benchmarks/TYPING.md) compare builds 38 and 39 before drawing. The [Finder comparison](#folder-navigation-and-filename-lookup) includes the wait for the displayed result.

### Search and open folders in build 38

The list keeps its column positions when search results shrink enough to hide a scroll bar. Rove also updates an open folder while an import is still running. On a watched local folder sorted by name, it can read a single changed file and update its row without rebuilding the name index. Multiple changes, an uncertain folder identity or a change that can reorder the list use a full read.

On an M3 Pro, keeping a subfolder search open across 100,000 generated files while a log changed took **84% less process CPU time than build 37**. Across two runs per build, the mean fell from 4,235.5 to 694 ms in about 31 seconds. In a separate 50,000-item folder, build 38 showed 33 and 39 of 40 new files before the write loop ended. Build 37 showed none until the loop stopped. The extra updates raised average CPU time during that import from 186.5 to 432.5 ms.

[Editing a search in builds 37 and 38](benchmarks/EDITING.md) · [Watching a busy folder](benchmarks/LIVE_FOLDERS.md)

### Folder navigation and filename lookup

Build 39 was faster than Finder in **25 of 27 main comparisons**. It took at most a third as long in **20 of 27**. Rove led on all 18 measures of opening folders and returning to the parent. It reached 3× on **17 of 18**. Finder led on the [median and p95 for filename lookup in a 1,000-file folder](benchmarks/archive/build-39#where-finder-matched-or-beat-rove).

The table gives **median milliseconds across 20 repeats**. Timing runs from the keypress through the visible result in a window measuring 1,200 × 720 points on an M3 Pro with 36 GiB of memory running macOS 27.2.1. The files are synthetic and the disk cache is warm.

| Files | Reopen in Rove | Finder | Return in Rove | Finder | Find in Rove | Finder |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1,000 | 17.23 | 151.84 | 18.79 | 94.22 | 28.99 | 26.74 |
| 10,000 | 22.88 | 167.51 | 17.15 | 88.02 | 23.28 | 44.83 |
| 50,000 | 18.50 | 287.82 | 15.32 | 103.79 | 22.99 | 784.95 |

Rove’s inspector can read a selected folder before it opens. With that preloading disabled, opening the 50,000-file folder for the first time took **116.059 ms** in a separate run. Finder’s first timed open took 288.237 ms. Both are single observations. On return, we check [both the parent name and the rows clearing](benchmarks/archive/build-39/returns.csv).

Rove filters the open folder and ranks matches. Finder selects an item as you type. We timed the last character until the selected filename appeared on screen. Rove reached it first in **9 of 20** repeat pairs at 1,000 files, **19 of 20** at 10,000 and **20 of 20** at 50,000. Each app ran separately. In two extra 1,000-file sessions, Finder led on **5 of 6** measures. Each session used the same generated prefixes. A difference of one display frame can change the ranking, especially for smaller folders.

[Interactive comparison](https://zcuric.github.io/Rove/?build=39#speed) · [Build 39 samples](benchmarks/archive/build-39) · [Previous run on build 38](https://zcuric.github.io/Rove/?build=38#speed) · [Method](benchmarks/README.md) · [Quick Open, fzf, Rust and Blood](benchmarks/SCORING.md)

### ForkLift and Marta

In the [build 30 comparison](benchmarks/archive/build-30) Rove led on all 18 navigation measures against both ForkLift and Marta. It reached 3× on all 18 against ForkLift and nine against Marta. We compared opening folders and going back in the active pane. The [film](https://zcuric.github.io/Rove/#film) uses this [earlier set of measurements](https://zcuric.github.io/Rove/?build=30#speed).

### Startup

Reopening the last window in a running process took **71 ms** at the median across [12 returns](benchmarks/archive/build-30/reopen.csv). Six returns involved a file added while the window was closed. The median was 71 ms with an unchanged folder and 75 ms after an addition. To keep a window ready, enable **Settings → General → Keep Rove ready after closing the last window** and choose **Previous tabs**.

[Starting a new process](benchmarks/archive/build-30/startup.csv) took **564 ms** to reach the expected file list in build 30 and 539 ms in build 29. The window appeared after 444 ms and 435 ms respectively. These are medians for ten launches per build after the first launch of each newly signed test copy. Those first launches took 0.98 s and 1.01 s to reach the list.

With 48 folders and the last tab selected, the median time to the file list was **619 ms** for [horizontal tabs](benchmarks/archive/build-30/tabs.csv) and **637 ms** for [vertical tabs](benchmarks/archive/build-30/vertical.csv). Build 29 took 594 ms and 610 ms respectively. Each median covers ten new processes after the first launch. After timing, the helper checks that the selected tab is visible and receives a hit at its center. Separate checks on build 29 covered neighboring tabs and both close buttons.

### Inside Rove

Build 30 passed **311 optimized Swift tests** and **30 checks of the benchmark tools**. In earlier runs we found that a drop test still targeted a detached table and that file events from test setup could affect two checks. We corrected those fixtures and repeated the suite. The [timings below](benchmarks/archive/build-30/internal-timings.txt) measure individual operations inside Rove. The separate on-screen tests include event delivery and display timing.

| Local test workload | Elapsed time |
| --- | ---: |
| Read and index 50,000 empty files in one directory, before sorting | 52.47 ms |
| Current folder, 21 indexed searches with one match each | 0.058 ms median |
| Full index / last letter after a narrow prefix, same 21 names | 0.0702 / 0.00542 ms median |
| One letter matching 50,000 files, return the top 10,000 | 0.684 ms, one sample |
| Recursive, first scan and query across 50,000 files in 100 directories | 46.40 ms |
| Same recursive index, 21 more queries | 0.057 ms median |
| Quick Open, first path search in the same 50,000-file tree / reopen and check 101 folders | 45.80 ms first / 1.08 ms median |
| Sort 50,000 shuffled entries by name / modified / calculated size | 4.26 / 8.22 / 10.57 ms median |
| Calculate the size of 20,000 files across 100 subfolders, five passes | 18.61 ms median |
| Schedule 1,000 one-file folders, first 24 visible totals / all totals | 3.06 / 43.90 ms |
| Inspector reuses the 24 cached totals | 0.260 ms total |
| ⌘K command handling, field focus and AppKit draw, 24 runs | 0.94 ms median, 1.12 ms p95 |
| 12 different 3840 × 2160 JPEGs, first preview decode / immediate reuse | 37.60 / 0.0090 ms median |

The [folder-size test](benchmarks/FOLDER_SIZES.md) compares two caches on the same moves and undos. In [ten paired samples](benchmarks/archive/build-30/committed-moves.csv), the cache waiting for macOS file events took 103.63 ms to update both totals. The cache receiving direct updates from Rove’s file operations took 0.98 ms. A separate direct-write test took 12.66 ms, including the write and macOS notification. All three figures are medians.

The Quick Open test starts with a new index on a tree the regular search test just read. It searches for `album24/ pht12345`, closes the picker index, then checks the root and all 100 subfolders on each of 21 more lookups with different numbers.

For the refinement check, the test looks up each full filename stem, removes the final digit, then adds it again. It checks that both searches return the same file and total match count. The folder queue figure is a single run. The refresh test times five isolated saves 500 ms apart, including the write, macOS file notification and a new total in the shared cache. It checks the inspector and parent subtotal each time. The photo test requests a 1,280-point preview with a fresh cache key per picture, leaving the macOS disk cache intact. All 12 immediate repeats reused their original images.

[Time from ⌘K to a visible palette](benchmarks/archive/build-30/palette-paired.csv) covers six launches per build and 12 presses per launch. The first **⌘K** after startup settled took **65.270 ms** to appear in build 30 and 88.265 ms in build 29. Repeats took **24.465 ms** and 22.235 ms respectively. The medians include keyboard delivery and screen refresh. The repeat p95 was 38.27 ms in build 30 and 35.00 ms in build 29. The palette appears without an opening animation.

To reproduce the on-screen check, run `swift script/measure_palette.swift` after packaging. This launches an isolated copy with a throwaway folder and records timings without storing images. The check requires Screen Recording and event-posting permissions.

### Credits

Rove uses [vscode-icons](https://github.com/vscode-icons/vscode-icons) 13.0.0 for supported file and folder icons. The offline catalog works without a VS Code installation. See [artwork attribution](Resources/CodeIcons/Credits.txt), [theme license](Resources/CodeIcons/LICENSE.txt) and the bundled Ghostty and DisplayLink licenses under **Rove.app/Contents/Resources/Licenses**. The icon catalog can be regenerated with `python3 script/import-icons.py /path/to/extension`.

The navigation and file-management workflows draw inspiration from [File Pilot](https://filepilot.tech/), [Total Commander](https://www.ghisler.com/featurel.htm) and [Finder shortcuts](https://support.apple.com/en-us/102650).
