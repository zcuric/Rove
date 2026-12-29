# Rove

A native macOS file manager for people who work from the keyboard. Type to search the current folder, compare directories side by side, collect files on a shelf, or open a terminal right under the list.

**[Download Rove 0.1.0 beta for Mac](https://github.com/zcuric/Rove/releases/download/v0.1.0-beta.23/Rove-0.1.0-beta-macOS.dmg)** · [ZIP](https://github.com/zcuric/Rove/releases/download/v0.1.0-beta.23/Rove-0.1.0-beta-macOS.zip) · [Checksums](https://github.com/zcuric/Rove/releases/download/v0.1.0-beta.23/SHA256SUMS) · [Setup](#finder-integration) · [Benchmarks](#performance) · [Shortcuts](#shortcuts)

**0.1.0 beta · Build 23** is newer than [4.0.1](https://github.com/zcuric/Rove/releases/tag/v4.0.1) (build 14). The first releases used internal prototype numbers. Rove now uses 0.x during active development. Updating in place keeps your settings.

![Rove showing a landscape photo, a second folder pane with file sizes and the inspector](docs/images/split.png)

## Install

The universal app targets Apple silicon and Intel Macs running macOS 14 or later. Classic works throughout that range. Liquid Glass requires macOS 26 or later. The full suite ran on Apple silicon. The Intel executable also passed the folder-opening check under Rosetta. Physical Intel hardware was untested.

1. Open the DMG and drag **Rove** to **Applications**. If updating, finish active transfers and terminal sessions, quit Rove and replace your existing copy in the same Applications folder. When moving from 4.x, the version number will look lower.
2. Launch Rove from Applications. It can remember tabs and split layouts. Shell processes, temporary searches, file selections and Undo history end with the session.
3. For Finder shortcuts or default folder handling, choose **Rove → Set Up Folder Opening…**. [How to switch back](#finder-integration).

**Folder access.** macOS may ask about Desktop, Documents or Downloads when you first open a folder or after an update. Other panes can keep loading. To review a decision, see [Apple’s Files & Folders guide](https://support.apple.com/guide/mac-help/control-access-to-files-and-folders-on-mac-mchld5a35146/mac). Rove keeps disconnected folders in their tabs so you can reconnect and choose **Try Again**.

**Signing.** This release is ad hoc signed and has no Apple notarization. Gatekeeper may block the downloaded copy. See [Apple’s guidance for opening downloaded apps](https://support.apple.com/en-us/102445). You can also build from source with Xcode and install in your own Applications folder.

```sh
git clone --branch v0.1.0-beta.23 https://github.com/zcuric/Rove.git
cd Rove
./script/install.sh
```

<details>
<summary>Installer and integrity check</summary>

![Rove disk image with drag-to-Applications instructions](docs/images/install.png)

Download the two archives and SHA256SUMS into one folder, then run `shasum -a 256 -c SHA256SUMS` there. For a single archive, run `shasum -a 256 Rove-0.1.0-beta-macOS.dmg` and compare it with its line in SHA256SUMS. A checksum verifies the bytes against the release manifest. Apple’s Developer ID and notarization checks are separate.

</details>

## Get started

1. Open a folder and type a few letters. Use ↑ and ↓ to choose a hit, Return to open it, Tab to focus the results, and Escape to clear the search.
2. Press **⌃P** for [Quick Open](#quick-open). Type initials or a path fragment. Press ⌃/ to preview the result or ⌘Return to reveal it.
3. Press **⌘K**. Look up commands, tabs, active terminal sessions, pinned searches, recent folders, and files here. Type `@` for files only, `>` for commands only, or a path beginning with `/`, `~`, `./`, or `../`. Tab completes folder names.
4. Press **⌘B** on a selection to collect it. Visit another folder, collect more items, then press **⌥⌘B** at the destination to copy the shelf.
5. Open **⌘,** for settings. **Shortcuts** contains a searchable guide and a Finder preset.

![The command palette in Rove](docs/images/palette.png)

### App and audio icons

Rove shows each app’s own macOS icon. This applies in Applications, other folders, search results and the command palette. Visible rows load app icons in the background. Rove reuses the result until the app changes.

With the icon theme enabled, a red note marks music files such as MP3, FLAC and MIDI. A violet waveform marks formats such as WAV, AIFF and CAF. The **Kind** column and a `kind:audio` search recognize the same formats. For system file icons, turn off **Use VS Code icons** in **Settings → Appearance**.

![The note and waveform file icons in light and dark mode, shown at 18, 24, 30 and 96 points](docs/images/audio-icons.png)

### Customize your workspace

| Settings page | What you can change |
| --- | --- |
| General | Reopen previous tabs or choose a starting folder. Manage history, shelf persistence, and which app opens folders. |
| Appearance | Liquid Glass or Classic, System / Light / Dark, row spacing, tab icons, inspector, toolbar, path and status bars, and VS Code icons. |
| Sidebar | Vertical tabs above Favorites, in Locations or below Locations. Pick favorite destinations and Finder tags, show free space and choose 1–20 recent folders. |
| Toolbar | Add, remove and reorder buttons. Drag a button in the tab bar, use its shortcut menu or use the arrows in Settings. Extra buttons move into an overflow menu on narrower windows. |
| Browsing | Hidden files, filename extensions, photo opening, document previews, Quick Look, thumbnails, folder sizes, folder grouping and visible columns. |
| Terminal | Integrated or external terminal button, preferred external app, installed assistants and additional CLI executables. |
| Shortcuts | Rove or Finder key bindings. Search by an action or key. |
| Advanced | Open folders in new tabs, browse packages, remember customized folder layouts, choose Copy or Move for internal drags, enable spring-loaded folders and control image and folder preloading. |

Drag the sidebar edge, inspector edge, pane divider or terminal top edge to resize. Reorder tabs by dragging or using their context menus. Right-click a sidebar heading to change tab placement. Recent folders with the same name show their parent paths for context. Drag folders into **Pinned**. Click a heading to collapse that section.

**Remember each folder’s view** stores the last 128 customized folder paths with their view modes, sort order, icon sizes and column choices. Turning it off clears that store. Column widths are shared. **Remember recent folders** retains up to 30 paths. History, saved searches, per-folder views, tab restoration and the shelf are separate settings.

## Split a tab

Drag a tab to the **left, right, top or bottom edge** of the file list. The highlighted half shows where that view will open. The original tab stays in place. Drop on another tab to reorder instead. You can also right-click a tab and choose **Split Right** or **Split Below**.

![Pane commands in a stacked Documents and Desktop view](docs/images/pane-commands.png)

Press **⌃W**, release it and press a second key. The guide shows the commands for the current layout. Press Escape to cancel. Text fields and terminals keep their own Control shortcuts.

| Key after ⌃W | Action |
| --- | --- |
| V or S | Split side by side or top and bottom. In a single pane, a selected folder opens in the new pane. Otherwise the new pane starts in the same folder. |
| H / J / K / L or arrow keys | Focus left, down, up or right |
| W or Tab | Switch panes |
| X / = | Swap panes or make them equal in size |
| O | Keep the active pane and close the split |

Each tab holds up to two panes. **⇧⌘.** shows or hides hidden files in both, even after swapping their positions. **F5** copies the selection into the other pane and **F6** moves it.

## Quick Open

Press **Control-P** in the file list, choose **Go → Quick Open**, or type `fzf` in **⌘K**. Quick Open starts with the active folder’s existing index. It runs inside Rove and needs no shell, editor or external search tool.

![Rove Quick Open matching a filename and its parent folders](docs/images/quick-open.png)

| Try | What happens |
| --- | --- |
| `cv` | Finds letters in order. Exact names, contiguous matches and word initials such as **C**ard**V**iew rank highly. |
| `src/ cv` | The slash brings in subfolders. Match both the path fragment and initials, as in `Sources/Controls/CardView.tsx`. |
| `^sources/ .swift$ !test` | Match a relative path prefix and file suffix, excluding paths containing “test”. |
| `'report` or `"meeting notes"` | Require consecutive letters or a literal phrase. |
| `^readme.md$` | Match the whole name in the current folder. With Subfolders on, the anchors apply to the relative path. |
| `cv !'tst` | Find `cv` while excluding fuzzy matches for `tst`, such as `Tests`. |

- **Tab** switches between Here and Subfolders. Removing the slash restores your chosen scope. **⇧⌘.** toggles hidden files in both the picker and browser.
- **↑ / ↓**, **⌃P / ⌃N** and **⌃K / ⌃J** move through results. **Return** opens the selection. **⌘Return** reveals it in Rove. **Escape** goes back to your existing view, selection and filter.
- **⌃/** toggles the preview beside your matches. It starts closed each time. Use ↑ and ↓ to browse without changing the open folder.
- **⌃V** opens to the right and **⌃X** opens below. Selecting a file reveals it in its folder. If a split is already open, Rove reuses the other pane.
- **⌃P** leaves shell history and text editing shortcuts alone while those controls have focus. **⌘P** still opens Photos. Add Quick Open to the tab bar in **Settings → Toolbar**.

Quick Open searches names and relative paths. It counts every hit, shows up to 200 and highlights the matches in visible rows. A new search cancels the last one. You can type words in either order. For example, `cv src/` and `src/ cv` give you the same ranking. Rove can score a shared folder once for each group of siblings. If a word rules out a file, Rove tries it earlier on the next file.

Fresh subfolder scans can show partial results while the rest of the tree is indexed. Pressing Return before the first result waits for the full ranking. Use the [main search field](#search) for tags, dates and file contents.

For repeated project searches, Rove can keep one local subfolder index per visible pane for up to 30 seconds. On reopening, it checks each directory’s identity and timestamps in the background. A change or a failed check triggers a fresh scan. This reuse is limited to complete indexes up to 16 MiB and 4,096 directories. File metadata and content searches use a fresh scan after the picker closes.

In a folder with **50,000 filenames**, the median time from the final key to a stable selected row was **19.19 ms in Rove** and **19.25 ms in fzf** running in Ghostty. Both pickers were open. Rove led the first session and fzf led the second. The medians were effectively tied. At the 95th percentile, fzf was quicker (23.5 ms versus 28.1 ms). Rove’s matcher was faster on all six in-memory queries.

[Compare Quick Open with fzf in Ghostty](benchmarks/QUICK_OPEN.md) · [fzf syntax reference](https://github.com/junegunn/fzf#search-syntax)

## Search

Every fresh search starts in the current folder of the active pane. Choose **Subfolders** to include descendants, or **⇧⌘F** in the Rove preset for a flat view of descendants. Expanding a disclosure arrow keeps the search scope unchanged. Use the sliders beside the search field to build a query.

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

**⌘S** pins the current query, folder and scope. Reopen it from Pinned or ⌘K. Saved searches are local to Rove. Right-click the Back or Forward arrow to jump through history.

Rove builds an in-memory name and metadata index as it reads each directory. It uses a separate, cancellable index for recursive searches. Search shows up to 10,000 ranked hits and the total match count. Normal browsing has no result cap. Recursive search skips package interiors, symbolic link traversal and some broad system, mount and user Library subtrees. Open one of those directories directly to search it.

As you type a longer name, Rove can score just the previous matches again. It does this only when it has every match and the list is small. A change to the directory, a broader query or a new filter sends the search back to the full index. Matching and sorting run in the background. The window can show a completed result as soon as it finishes handling the keypress.

Only an explicit `text:` filter reads file contents for search. It matches case-insensitive phrases in local UTF-8 files up to 8 MiB. It skips binary files, links, packages, cloud placeholders and inaccessible files. Rove retains hit flags and a bounded set of short excerpts in memory to refine searches. This filter does not extract text from PDFs or office document formats. Name, metadata and tag filters run first. Double the quotes inside a quoted phrase to search for literal quotes, as in `tag:"Review ""A"""`.

## Shortcuts

The following keys use the default Rove preset. **⌘K**, **⌃P** and the terminal keys stay available in both presets.

| Keys | Action |
| --- | --- |
| ⌃P | Open the file picker while browsing |
| ⌘F / ⌘K / ⇧⌘G | Focus search, open the command palette, go to a folder |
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
| Tab / ⌥⌘P / ⌥⌘S | Switch panes with Tab or ⌥⌘P. Swap sides with ⌥⌘S. |
| ⌃W | Show [pane commands](#split-a-tab) |
| ⌘Return / ⌥⌘Return / ⇧⌥⌘Return | Open the selected folder in a tab, in the other pane or below |
| ⇧⌘D / ⌘S | Pin the folder or save the active search |
| ⌘B / ⇧⌘B / ⌥⌘B | Collect selection, toggle shelf, copy shelf here |
| ⇧⌘N / ⌘N / ⌃⌘N | Create a folder, create a file, group the selection into a folder |
| ⌘R or F2 | Rename a file or preview batch renames |
| F5 / F6 / F7 | Copy or move to the other pane, create a folder |
| ⌘X / ⌘C / ⌘V | Cut, copy or paste |
| ⌥⌘C / ⌥⌘V | Copy paths or move copied files here |
| ⌘D / ⌃⌘A | Duplicate or make a Finder alias |
| ⌘Delete | Confirm moving the selection to Trash |
| ⌘Z / ⇧⌘Z | Undo or Redo |
| ⌥⌘R | Read this folder again |
| ⌥⌘K / ⌘E | Connect to a server or eject a supported volume |
| Space / F3 / ⌘Y | Preview the selection. ⌘Y always requests system Quick Look. |
| ⌘P / ⇧⌘P | Photo viewer or slideshow |
| ⌘J / ⌃⌘J / ⌥⌘J | Toggle the terminal panel, start a new terminal tab here, open the external terminal |
| ⇧⌘J | Inspect this folder with an installed assistant |

The Finder preset uses Return to rename, ⌘↓ to open, plain left and right arrows for folder disclosure, ⌘N for a window, ⌘I for Get Info, ⇧⌘P for the inspector, ⌥⌘S for the sidebar, ⌥⌘P for the path bar, ⇧⌘T for the tab bar, ⌃⌘T to pin, ⇧⌘D for Desktop, and ⌥⌘Y for slideshows. Check **Settings → Shortcuts** for the current mapping. Some keyboards require Fn for F-keys.

## Document previews

Press **Space** or **F3** on a text file, source file, Markdown document or PDF. Use **J / K** or **↓ / ↑** to move through files in the current order. **Space** or **Escape** closes the preview and leaves the current file selected.

- In text and code, use **⌘F** or **/** to find text, **⌘+ / ⌘−** to adjust the type size and **⌘0** to reset it.
- In PDFs, use **← / →** to turn pages.
- **⌘Y** opens macOS Quick Look. To use it by default for documents, turn off **Settings → Browsing → Preview text, code and PDFs in Rove on Space**.

![Quick Open with an inline Swift source preview](docs/images/preview.png)

The reader shows up to 64 KiB, 1,200 lines or 2,048 characters on one line, whichever comes first. It marks partial previews. Find searches the displayed excerpt. Rove renders a page at a time for local PDFs up to 24 MiB. Other formats, larger PDFs and multiple selections can use Quick Look. Rove checks for changes before reusing a cached preview and skips cloud placeholders during automatic previews.

## Browsing and file operations

In a single-file Quick Look preview, ↑ and ↓ follow the visible order when the system preview leaves those keys available. Escape returns to the selected item. Multi-file previews and the shelf keep their own list. Rove asks before opening 20 or more separate items at once.

Right-click a List column header to choose columns. Drag headers to reorder or resize. Click a heading to sort, then click again to reverse. Available columns include Name, Kind, Size, Date modified, Date created, Date added, Last accessed, Extension, Where, Files inside, Owner ID and Permissions. The default layout drops lower-priority fields in narrow panes. Custom columns can scroll horizontally.

- **Compare Folders** compares the top level of two panes by name, type, size and modification time. Click a difference count to select rows on that side. Same-named folders are treated as peers. This is a metadata comparison.
- **Batch rename** supports replacing text, a shared name, prefix, suffix and padded numbering. Review the preview before submitting. Rove preserves extensions during batch renames.
- **Shelf** holds references to files from different folders. Drag a chip out to another app, right-click one to locate or preview it, or use the Shelf menu for Quick Look, paths and aliases. Copy keeps items on the shelf. Move removes the transferred paths. Clear removes only the references. Paths are temporary unless you enable persistence. The shelf follows moves and renames you make in Rove. Files moved outside Rove may need to be collected again.
- **Transfer to a folder** without leaving your current view. Right-click a folder, a tab, a folder in the sidebar or a path component, then open **Transfer to**. Paste or move copied items there. When the shelf has items, you can copy them, move them or make aliases at that destination.
- **Moving and renaming** in Rove updates affected tabs, navigation history, pins, saved searches, recent folders and per-folder layouts across windows. Undo and Redo follow the same paths. An open terminal keeps its own shell session.
- **Drag and drop** between Rove folders moves by default. Change the default in Advanced. Hold ⌥ to copy, ⌘ to move inside Rove, or ⌥⌘ to make an alias when the source supports it. Drops from other apps default to copying.
- **Spring-loaded folders** open while you hold a dragged file over them. Rove uses the system’s hover timing. Stay still after a folder opens and release to drop there, or move to another folder to go deeper. Escape returns to the original location, search and selection. Change this in **Advanced → Dragging files**.
- **Cut and Paste** works across Rove windows. Replacing the clipboard cancels the pending move. For other file managers, use their normal Paste or Move command.
- **Tags** appear when you turn on **Settings → Sidebar → Show Finder tags**. Click a tag to filter this folder. Right-click for subfolders and selection actions, or drop files onto a tag to apply it. Use **+** beside Tags or right-click an inspector tag to add a favorite. Hiding a tag leaves your files unchanged.
- **Context menus** offer Open With, Share, Tags, Get Info, Show Original, package browsing, compression, terminal access and other actions based on the selection. Search ⌘K for “shell-quoted paths” or “relative paths” to use the selection in scripts.
- **Services** lets supported apps send selected files and folders to **Reveal in Rove** or **Add to Rove Shelf**. macOS controls Services registration and visibility.

Copies get a unique name on conflict. Moves and renames refuse to overwrite unrelated files. Copies finish in a temporary sibling before an exclusive rename publishes the result. Transfers report progress in the footer and can be cancelled. Rove attempts to roll back a cancelled or failed transfer. Keep both volumes mounted until it finishes. Moving between volumes requires a copy and moving the original to Trash.

Undo and Redo keep up to 30 changes in memory per window. They check identities, expected metadata and copied folder trees before reversal. Changes made outside Rove can block reversal. Undoing a copy moves its result to Trash. Redo restores that item, so it needs to remain in Trash. Undo is a convenience, and backups are still important.

### Folder size

List rows, size sorting, the inspector and multi-selection share one in-memory cache across windows. The inspector prioritizes the selected folder and shows a running lower bound (≥) or an estimate (≈) while workers count. Visible rows take priority over background rows. Unknown totals sort last until available. Selecting both a folder and one of its contents counts the contents once. The parent waits for child totals, including pending retries after filesystem changes, and reuses them. Sorting by Size or Files inside requests totals even when background calculation is off.

Sizes represent logical file bytes. Hidden files and package contents count. Each hard-linked path counts separately, symbolic links are skipped, and mount boundaries or permission limits can make totals partial. Whole volumes, Home and certain system locations require **Calculate**. Rove listens for filesystem changes to invalidate affected results. When a cached child total expires, Rove also clears any parent total that used it, even when another pane is watching the parent. Other branches stay cached. It refreshes a visible folder after an isolated save and groups rapid writes to avoid starting a new scan for every event. Use **Refresh** to reread the current listing.

### Opening a folder again

Rove keeps up to six recently used listings with a combined limit of 96,000 rows. The list, sort order and in-memory name index travel together. File events, directory identity checks, file operations and memory pressure invalidate cached work. Different hidden-file or sort settings cannot reuse an incompatible listing.

In List view each pane can keep the previous table ready to display. Rove checks the saved folder and column layout before using it again, refreshes the visible size cells and moves keyboard and accessibility focus to the current list. Removing a listing from history also releases its rows from the inactive table.

With the inspector open, selecting an eligible local folder can prepare up to 60,000 entries in the background. Opening that folder then reuses the result. Recursive search results are never carried between folders. Turn off **Settings → Advanced → Prepare selected folders in the inspector** to reduce background work.

## Photos

![The photo viewer showing a filmstrip, the inspector and a three-item transfer shelf](docs/images/gallery.png)

Select an image and press Space, or use ⌘P to browse photos in the current listing. Select several images first for a smaller slideshow. Turn on **Browsing → Open images in Rove’s photo viewer** to use it for double-clicks. With that setting enabled, select several images and use Open to view them as a single collection. The selection stays intact when you exit. Choose system Quick Look on Space if you prefer.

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

Each browser tab owns its bottom panel and horizontal terminal tabs. Drag the top edge to resize. **⌘J** hides the panel while processes continue. Opening it from another folder can start or reuse a shell there. **⌃⌘J** always starts a fresh shell. Closing a tab or window with running sessions asks for confirmation. Reopening a closed tab restores folders and layout only.

**⌥⌘J** opens the current directory in the preferred external terminal. Automatic checks registered executable and command handlers and installed terminal apps. Select Rex, Ghostty, iTerm, Warp or Terminal explicitly under **Settings → Terminal** if installed. This setting also controls the external terminal button. Ghostty is built into Rove through [libghostty-spm](https://github.com/Lakr233/libghostty-spm/tree/2.2.2026122402). The standalone Ghostty app is optional.

**⇧⌘J** opens the assistant picker. Discovery checks executable locations without running a tool. Add an executable manually if it lives elsewhere. With a question, Rove passes a prompt to [Codex](https://developers.openai.com/codex/cli/reference/) in its read-only sandbox, [Claude Code](https://code.claude.com/docs/en/cli-reference) and [Gemini CLI](https://geminicli.com/docs/cli/cli-reference/) in plan mode, or [OpenCode](https://opencode.ai/docs/cli/) with its own configured permissions. A blank prompt opens an interactive session using the tool’s defaults. The selected CLI uses its own credentials, permissions and provider. Files it reads may be sent to that provider. Rex may ask for macOS Automation permission for external assistant launches.

## Finder integration

Rove leaves the default folder app unchanged until you explicitly switch it. To try the workflow first, select a file in Finder and choose **Finder → Services → Reveal in Rove** or **Add to Rove Shelf**. macOS controls the visibility of Services. Assign shortcuts in **System Settings → Keyboard → Keyboard Shortcuts → Services**.

1. Open **Rove → Set Up Folder Opening…** or **Settings → General**. Check the current default and optionally enable **Use Finder keyboard shortcuts**. In that preset, Return renames and ⌘↓ opens the selection.
2. Choose **Use Rove…** and confirm. Rove asks macOS to change the [folder association](https://developer.apple.com/documentation/appkit/nsworkspace/setdefaultapplication%28at%3Atoopen%3Acompletion%3A%29). Apps that respect it can now send folders to Rove. The app looks for a matching open pane and keeps filtered searches intact.
3. To undo the change, choose **Restore Finder…** or restore your previous folder app if it remains installed. Do this before removing Rove. You can independently switch keyboard layouts under **Settings → Shortcuts**.

macOS still owns the desktop and system Open and Save dialogs. Apps that explicitly request Finder, including many **Reveal in Finder** commands, can still open it. Rove uses the system Trash. Permanent deletion and Empty Trash stay in Finder.

## Build and verification

Use a current Xcode installation with the macOS 26 SDK or newer and Swift Package Manager. Run commands from the Rove directory. The first build fetches pinned packages, including the Ghostty binary. The standard build uses the host architecture. For both architectures, set `ROVE_UNIVERSAL=1`.

```sh
./script/build_and_run.sh --build-only
open dist/Rove.app
./script/swift_macos.sh test -c release
```

**--build-only** packages without quitting an open session. **--verify** requests a graceful quit of this checkout’s app before launching a fresh copy. The build wrapper supplies the selected SDK to the Swift compiler and link driver.

**Install from source.** Run `./script/install.sh` for a new build in `~/Applications`. Use `--replace` to update a closed Rove copy, `--to /Applications` for a different install directory, or `--skip-build` to copy an existing verified build. The installer refuses to overwrite an unrelated app or a symbolic link. It leaves folder associations alone.

**Test folder opening.** After building, `swift script/verify_folder_opening.swift` sends five folder requests through macOS to an isolated copy of the app. It checks startup, switching folders, repeated requests, and that your default folder app stayed the same. You can pass the path of a Rove app to check another local build. Put **--intel** before the path to check the Intel executable on an Intel Mac or a Mac with Rosetta installed. The test runner needs existing Accessibility access to read its test window’s title. This permission is optional for everyday browsing.

**Build a release.** Run `./script/package.sh` to build a universal app, verify both slices, create a DMG and a ZIP, reopen both, check their contents and produce `dist/SHA256SUMS`. Eject any Rove disk image first. The installer layout uses Python 3, pip and two hash-pinned release-only libraries. Set `ROVE_PLAIN_DMG=1` to omit the custom layout and Python dependencies. See [distribution and signing](docs/DISTRIBUTION.md) for a Developer ID build.

To run the optional window, image, terminal and performance checks, generate an isolated fixture in a new directory. Its 12 synthetic JPEGs require no access to your photos. Reuse the same fixture on later runs by skipping the first three commands.

```sh
mkdir -p .build
swiftc -O script/make_ui_fixture.swift -o .build/Fixture
.build/Fixture .build/RoveUI/QA
ROVE_BENCHMARK=1 ROVE_UI_FIXTURE="$PWD/.build/RoveUI/QA" ROVE_GHOSTTY_PROBE=1 \
  ./script/swift_macos.sh test -c release
```

Window tests write only their own window renders to **.build/RoveUI/Screens**. The optional external probe needs Ghostty installed and briefly opens a separate instance with a test command. Local PTY and argument tests do not invoke AI providers. Without the environment flags, the opt-in checks skip.

**Check the search index.** Run `ROVE_BENCHMARK=1 ./script/swift_macos.sh test -c release --filter RefinementTests` to compare 15,300 edits with full scans of 4,096 generated filenames. The [test](Tests/RoveCoreTests/RefinementTests.swift) checks match counts and the order of every result as you type, backspace, change filters and vary the result limit. It needs no screen access or existing files.

## Performance

See [build 23 search measurements](benchmarks/SCORING.md) for the updated matcher, including comparisons with fzf, Rust and Blood. The on-screen Finder, ForkLift and Marta comparisons below use **build 20**.

### Reopening a folder

On one Apple M3 Pro with 36 GiB of memory running macOS 27.2.1, Rove reopened a selected folder **13.37–20.75× faster than Finder**. These are medians of 20 repeat visits in each app from pressing the open key until the new filenames were visible. Each app had a 1,200 × 720 point window, local synthetic files and a warm disk cache.

| Files | Rove | Finder | ForkLift | Marta | Finder time ÷ Rove time |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1,000 | 10.65 ms | 142.39 ms | 153.07 ms | 219.34 ms | 13.37× |
| 10,000 | 10.78 ms | 164.82 ms | 431.71 ms | 1,852.00 ms | 15.29× |
| 50,000 | 12.71 ms | 263.72 ms | 2,203.24 ms | 10,782.29 ms | 20.75× |

Rove can prepare a selected folder in the inspector and reuse a previous visit. With preparation off, the first 50,000-file open took **162.88 ms** in a separate run. Going back to the parent was 5.98–6.79× faster than Finder. The [full results](benchmarks/RESULTS.md) also include individual return times for ForkLift and Marta.

### Finding a file by name

Rove filters and ranks the current folder. Finder uses type-to-select. We timed the last keystroke of a unique 12-character prefix through the first stable frame showing the selected row. Earlier keystrokes can still be processing. The helper verifies the selected filename in both apps. Spotlight did not find the generated documents on this system, so its search times are excluded.

| Files | Rove median | Finder median | Finder time ÷ Rove time |
| ---: | ---: | ---: | ---: |
| 1,000 | **17.99 ms** | 26.09 ms | 1.45× |
| 10,000 | **19.98 ms** | 43.45 ms | 2.17× |
| 50,000 | **22.01 ms** | 997.07 ms | 45.31× |

On this Mac, Rove led Finder in **27 of 27 comparisons** across three actions, three sizes and three statistics (initial, repeat median and repeat p95). It was at least **3× faster in 21 of 27**. The six under 3× were filename lookups in the two smaller folders. The closest was the first lookup at 1,000 files, with a 5.52 ms difference. Rove led all six extra comparisons across two sessions with opposite app orders. The smallest gap was 1.97 ms.

Compared with [Rove 4.0.1](https://github.com/zcuric/Rove/blob/v4.0.1/benchmarks/RESULTS.md), all six navigation medians fell. In the 50,000-file folder, reopening went from 38.41 to 12.71 ms and returning from 38.23 to 14.83 ms. Filename lookup stayed within 0.1 ms of the previous median at 1,000 files and took 1.87 ms and 3.06 ms longer at the two larger sizes.

Rove led all 18 navigation comparisons with each of ForkLift and Marta. Those apps’ measurements come from earlier sessions on the same fixtures. In the fresh Finder run, a window title check interrupted one 10,000-file session. The [four partial observations](benchmarks/archive/build-20/lookup-finder-10000-incomplete-1.csv) are separate from the complete retry.

Download the [interactive chart](https://github.com/zcuric/Rove/releases/download/v0.1.0-beta/Rove-0.1.0-beta-Benchmarks.html) and open it locally to explore all 21 trials per app and size. Expand **All 27 comparisons with Finder** and choose a ratio to see that test. Select **Find by name** and **1,000 files** to see two additional sessions with the app order reversed. See the [method and raw samples](benchmarks/README.md) or run `python3 -B benchmarks/compare.py` after building Rove to test your Mac.

### Inside Rove

Build 23 passed **200 optimized Swift tests**. The numbers below measure individual operations inside Rove. The separate on-screen tests include event delivery and display timing.

| Local test workload | Elapsed time |
| --- | ---: |
| Read and index 50,000 empty files in one directory, before sorting | 52.85 ms |
| Current folder, 21 indexed searches with one match each | 0.062 ms median |
| Full index / last letter after a narrow prefix, same 21 names | 0.066 / 0.0053 ms median |
| One letter matching 50,000 files, return the top 10,000 | 0.658 ms, one sample |
| Recursive, first scan and query across 50,000 files in 100 directories | 47.68 ms |
| Same recursive index, 21 more queries | 0.057 ms median |
| Quick Open, first path search in the same 50,000-file tree / reopen and check 101 folders | 46.12 ms first / 1.07 ms median |
| Sort 50,000 shuffled entries by name / modified / calculated size | 10.99 / 9.76 / 19.91 ms median |
| Calculate the size of 20,000 files across 100 subfolders, five passes | 20.27 ms median |
| Schedule 1,000 one-file folders, first 24 visible totals / all totals | 2.20 / 39.70 ms |
| Inspector reuses the 24 cached totals | 0.215 ms total |
| Refresh a visible folder after a single save, three isolated runs of five saves | 12.06–12.37 ms per-run medians |
| ⌘K command handling, field focus and AppKit draw, 24 runs | 1.07 ms median, 1.37 ms p95 |
| 12 different 3840 × 2160 JPEGs, first preview decode / immediate reuse | 33.63 / 0.009 ms median |

Folder-size invalidation depends on when macOS reports a change. The same save test took **1,568 ms median** during the full suite, after generating large directory trees. The three isolated runs above capture the quieter case. [Timing samples](benchmarks/results/folder-cache-build-23.csv)

The Quick Open test starts with a new index on a tree the regular search test just read. It searches for `album24/ pht12345`, closes the picker index, then checks the root and all 100 subfolders on each of 21 more lookups with different numbers.

For the refinement check, the test looks up each full filename stem, removes the final digit, then adds it again. It checks that both searches return the same file and total match count. The folder queue figure is a single run. The refresh test times five isolated saves 500 ms apart, including the write, macOS file notification and a new total in the shared cache. It checks the inspector and parent subtotal each time. The photo test requests a 1,280-point preview with a fresh cache key per picture, leaving the macOS disk cache intact. All 12 immediate repeats reused their original images.

For a separate ⌘K test through the first visible frame, run `swift script/measure_palette.swift` after packaging. This check needs Screen Recording and event-posting permissions. It launches an isolated copy with a throwaway folder, targets that window and records timings without storing images. Across [three new launches](benchmarks/results/palette.csv), the first visible frame took 49.98–54.66 ms for the first press and a median of 18.65 ms for 33 more presses (p95 of 32.98 ms). The palette has no opening animation.

### Credits

Rove uses [vscode-icons](https://github.com/vscode-icons/vscode-icons) 13.0.0 for supported file and folder icons. The offline catalog works without a VS Code installation. See [artwork attribution](Resources/CodeIcons/Credits.txt), [theme license](Resources/CodeIcons/LICENSE.txt) and the bundled Ghostty and DisplayLink licenses under **Rove.app/Contents/Resources/Licenses**. The icon catalog can be regenerated with `python3 script/import-icons.py /path/to/extension`.

The navigation and file-management workflows draw inspiration from [File Pilot](https://filepilot.tech/), [Total Commander](https://www.ghisler.com/featurel.htm) and [Finder shortcuts](https://support.apple.com/en-us/102650).
