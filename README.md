# Rove

A native macOS file manager for people who work from the keyboard. Type to search the current folder, compare directories side by side, collect files on a shelf, or open a terminal right under the list.

**[Download Rove 4.0.1 for Mac](https://github.com/zcuric/Rove/releases/download/v4.0.1/Rove-4.0.1-macOS.dmg)** · [ZIP](https://github.com/zcuric/Rove/releases/download/v4.0.1/Rove-4.0.1-macOS.zip) · [Checksums](https://github.com/zcuric/Rove/releases/download/v4.0.1/SHA256SUMS) · [Setup](#finder-integration) · [Benchmarks](#performance) · [Shortcuts](#shortcuts)

![Rove showing a landscape photo, a second folder pane with file sizes and the inspector](docs/images/split.png)

## Install

The universal app targets Apple silicon and Intel Macs running macOS 14 or later. Classic works throughout that range. Liquid Glass requires macOS 26 or later. The full suite ran on Apple silicon. The Intel executable also passed the folder-opening check under Rosetta. Physical Intel hardware was untested.

1. Open the DMG and drag **Rove** to **Applications**. If updating, finish any active transfers and terminal sessions before quitting the old copy.
2. Launch Rove from Applications. It can remember tabs and split layouts. Shell processes, temporary searches, file selections and Undo history end with the session.
3. For Finder shortcuts or default folder handling, choose **Rove → Set Up Folder Opening…**. [How to switch back](#finder-integration).

**Signing.** This release is ad hoc signed and has no Apple notarization. Gatekeeper may block the downloaded copy. See [Apple’s guidance for opening downloaded apps](https://support.apple.com/en-us/102445). You can also build from source with Xcode and install in your own Applications folder.

```sh
git clone --branch v4.0.1 https://github.com/zcuric/Rove.git
cd Rove
./script/install.sh
```

<details>
<summary>Installer and integrity check</summary>

![Rove disk image with drag-to-Applications instructions](docs/images/install.png)

Download the two archives and SHA256SUMS into one folder, then run `shasum -a 256 -c SHA256SUMS` there. For a single archive, run `shasum -a 256 Rove-4.0.1-macOS.dmg` and compare it with its line in SHA256SUMS. A checksum verifies the bytes against the release manifest. Apple’s Developer ID and notarization checks are separate.

</details>

## Get started

1. Open a folder and type a few letters. Use ↑ and ↓ to choose a hit, Return to open it, Tab to focus the results, and Escape to clear the search.
2. Press **⌘K**. Look up commands, tabs, active terminal sessions, pinned searches, recent folders, and files here. Type `@` for files only, `>` for commands only, or a path beginning with `/`, `~`, `./`, or `../`. Tab completes folder names.
3. Press **⌘B** on a selection to collect it. Visit another folder, collect more items, then press **⌥⌘B** at the destination to copy the shelf.
4. Open **⌘,** for settings. **Shortcuts** contains a searchable guide and a Finder preset.

![The command palette in Rove](docs/images/palette.png)

### Customize your workspace

| Settings page | What you can change |
| --- | --- |
| General | Reopen previous tabs or choose a starting folder. Manage history, shelf persistence, and which app opens folders. |
| Appearance | Liquid Glass or Classic, System / Light / Dark, row spacing, tab icons, inspector, toolbar, path and status bars, and VS Code icons. |
| Sidebar | Vertical tabs above Favorites, in Locations or below Locations. Pick favorite destinations and Finder tags, show free space and choose 1–20 recent folders. |
| Toolbar | Add, remove and reorder buttons. Drag a button in the tab bar, use its shortcut menu or use the arrows in Settings. Extra buttons move into an overflow menu on narrower windows. |
| Browsing | Hidden files, filename extensions, photo opening, Quick Look, thumbnails, folder sizes, folder grouping and visible columns. |
| Terminal | Integrated or external terminal button, preferred external app, installed assistants and additional CLI executables. |
| Shortcuts | Rove or Finder key bindings. Search by an action or key. |
| Advanced | Open folders in new tabs, browse packages, remember customized folder layouts, choose Copy or Move for internal drags, enable spring-loaded folders and control image and folder preloading. |

Drag the sidebar edge, inspector edge, pane divider or terminal top edge to resize. Reorder tabs by dragging or using their context menus. Right-click a sidebar heading to change tab placement. Recent folders with the same name show their parent paths for context. Drag folders into **Pinned**. Click a heading to collapse that section.

**Remember each folder’s view** stores the last 128 customized folder paths with their view modes, sort order, icon sizes and column choices. Turning it off clears that store. Column widths are shared. **Remember recent folders** retains up to 30 paths. History, saved searches, per-folder views, tab restoration and the shelf are separate settings.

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

Only an explicit `text:` filter reads file contents for search. It matches case-insensitive phrases in local UTF-8 files up to 8 MiB. It skips binary files, links, packages, cloud placeholders and inaccessible files. Rove retains hit flags and a bounded set of short excerpts in memory to refine searches. This filter does not extract text from PDFs or office document formats. Name, metadata and tag filters run first. Double the quotes inside a quoted phrase to search for literal quotes, as in `tag:"Review ""A"""`.

## Shortcuts

The following keys use the default Rove preset. **⌘K** and the terminal keys stay available in both presets.

| Keys | Action |
| --- | --- |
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
| ⌘Return / ⌥⌘Return | Open the selected folder in a tab or the other pane |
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

Sizes represent logical file bytes. Hidden files and package contents count. Each hard-linked path counts separately, symbolic links are skipped, and mount boundaries or permission limits can make totals partial. Whole volumes, Home and certain system locations require **Calculate**. Rove listens for filesystem changes to invalidate affected results. It refreshes a visible folder after an isolated save and groups rapid writes to avoid starting a new scan for every event. Use **Refresh** to reread the current listing.

### Opening a folder again

Rove keeps up to six recently used listings with a combined limit of 96,000 rows. The list, sort order and in-memory name index travel together. File events, directory identity checks, file operations and memory pressure invalidate cached work. Different hidden-file or sort settings cannot reuse an incompatible listing.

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

## Performance

### Reopening a folder

On one Apple M3 Pro with 36 GiB of memory running macOS 27.2.1, Rove reopened a selected folder **7.13–8.24× faster than Finder**. These are medians of 20 repeat visits in each app from pressing the open key until the new filenames were visible. Each app had a 1,200 × 720 point window, local synthetic files and a warm disk cache.

| Files | Rove | Finder | ForkLift | Marta | Finder time ÷ Rove time |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1,000 | 18.45 ms | 139.32 ms | 153.07 ms | 219.34 ms | 7.55× |
| 10,000 | 21.00 ms | 173.07 ms | 431.71 ms | 1,852.00 ms | 8.24× |
| 50,000 | 38.41 ms | 273.67 ms | 2,203.24 ms | 10,782.29 ms | 7.13× |

Rove can prepare a selected folder in the inspector and reuse a previous visit. With preparation off, the first 50,000-file open took **129.13 ms** in a separate run. Going back to the parent was 2.23–4.87× faster than Finder. The [full results](benchmarks/RESULTS.md) also include individual return times for ForkLift and Marta.

### Finding a file by name

Rove filters and ranks the current folder. Finder uses type-to-select. We timed the last keystroke of a unique 12-character prefix through the first stable frame showing the selected row. Earlier keystrokes can still be processing. The helper verifies the selected filename in both apps. Spotlight did not find the generated documents on this system, so its search times are excluded.

| Files | Rove median | Finder median | Finder time ÷ Rove time |
| ---: | ---: | ---: | ---: |
| 1,000 | **18.07 ms** | 25.02 ms | 1.38× |
| 10,000 | **18.11 ms** | 42.32 ms | 2.34× |
| 50,000 | **18.95 ms** | 656.81 ms | 34.67× |

On this Mac, Rove finished ahead of Finder in **27 of 27 comparisons** across these three actions, three sizes and three statistics (initial, repeat median and repeat p95). It reached **3× in 16 of 27**. The first 1,000-file lookup was close at 17.730 ms for Rove and 18.345 ms for Finder. Rove also led on all six measures in the two extra 1,000-file sessions, with each app tested first once.

Compared with [Rove 4.0.0](https://github.com/zcuric/Rove/blob/v4.0.0/benchmarks/RESULTS.md), all three lookup medians fell. In the 50,000-file folder, reopening rose from 36.94 to 38.41 ms and returning to the parent rose from 24.67 to 38.23 ms. Marta returned to that parent in 30.47 ms. The ForkLift and Marta recordings are from the earlier sessions on the same fixtures.

Download the [interactive chart](https://github.com/zcuric/Rove/releases/download/v4.0.1/Rove-4.0.1-Benchmarks.html) and open it locally to explore all 21 trials per app and size. Expand **All 27 comparisons with Finder** and choose a ratio to see that test. Select **Find by name** and **1,000 files** to see two additional sessions with the app order reversed. See the [method and raw samples](benchmarks/README.md) or run `python3 -B benchmarks/compare.py` after building Rove to test your Mac.

### Inside Rove

The release test suite passed **127 tests**. The numbers below measure individual operations inside Rove. The separate on-screen tests include event delivery and display timing.

| Local test workload | Elapsed time |
| --- | ---: |
| Read and index 50,000 empty files in one directory, before sorting | 45.62 ms |
| Current folder, 21 indexed searches with one match each | 0.071 ms median |
| One letter matching 50,000 files, return the top 10,000 | 0.745 ms, one sample |
| Recursive, first scan and query across 50,000 files in 100 directories | 43.49 ms |
| Same recursive index, 21 more queries | 0.069 ms median |
| Sort 50,000 shuffled entries by name / modified / calculated size | 7.20 / 7.05 / 9.24 ms median |
| Calculate the size of 20,000 files across 100 subfolders, five passes | 17.07 ms median |
| Schedule 1,000 one-file folders, first 24 visible totals / all totals | 1.50 / 27.83 ms |
| Inspector reuses the 24 cached totals | 0.20 ms total |
| Refresh a visible folder after a single save, five samples | 12.83 ms median |
| ⌘K command handling, field focus and AppKit draw, 24 runs | 0.89 ms median, 1.02 ms p95 |
| 12 different 3840 × 2160 JPEGs, first preview decode / immediate reuse | 31.29 / 0.005 ms median |

The folder queue figure is a single run. The refresh test times five isolated saves 500 ms apart, including the write, macOS file notification and a new total in the shared cache. It checks the inspector and parent subtotal each time. The photo test requests a 1,280-point preview with a fresh cache key per picture, leaving the macOS disk cache intact. All 12 immediate repeats reused their original images.

For a separate ⌘K test through the first visible frame, run `swift script/measure_palette.swift` after packaging. This check needs Screen Recording and event-posting permissions. It launches an isolated copy with a throwaway folder, targets that window and records timings without storing images. Across [three new launches](benchmarks/results/palette.csv), the first visible frame took 51.95–74.59 ms for the first press and a median of 17.34 ms for 33 more presses (p95 of 26.05 ms). The palette has no opening animation.

### Credits

Rove uses [vscode-icons](https://github.com/vscode-icons/vscode-icons) 13.0.0 for supported file and folder icons. The offline catalog works without a VS Code installation. See [artwork attribution](Resources/CodeIcons/Credits.txt), [theme license](Resources/CodeIcons/LICENSE.txt) and the bundled Ghostty and DisplayLink licenses under **Rove.app/Contents/Resources/Licenses**. The icon catalog can be regenerated with `python3 script/import-icons.py /path/to/extension`.

The navigation and file-management workflows draw inspiration from [File Pilot](https://filepilot.tech/), [Total Commander](https://www.ghisler.com/featurel.htm) and [Finder shortcuts](https://support.apple.com/en-us/102650).
