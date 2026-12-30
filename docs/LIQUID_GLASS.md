# Liquid Glass in Rove

Choose **Settings → Appearance → Liquid Glass** on macOS 26 or later. Choose **Classic** to turn off glass on Rove’s navigation controls. macOS 14 and 15 use Classic.

Rove uses Apple’s [Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/liquid-glass) and a native macOS toolbar. You’ll see differences from Finder in the tab strip, sidebar and pane controls. Rove needs to show two folder names in a split tab, let you dock a folder at any edge, and keep both panes’ controls within reach.

## What macOS draws

- **Toolbar.** A unified [AppKit toolbar](../Sources/Rove/BrowserToolbar.swift) lets macOS group action items and move them into the overflow menu in narrow windows. Tabs and search share one unbordered item. Rove supplies the buttons, their order, and the menu actions. See Apple’s [toolbar guidance](https://developer.apple.com/design/human-interface-guidelines/toolbars).
- **Tabs and sidebar.** Only the selected horizontal tab uses interactive glass. Grouping the strip in a shared glass container made macOS report the scroll area instead of the neighboring tabs during Accessibility hit testing. Vertical tabs use a plain selection on the sidebar’s glass. Rove applies the material to the finished control and keeps file rows, photos and terminal output opaque. See [Rove’s surfaces](../Sources/Rove/Glass.swift) and [Apple’s custom view guidance](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views).
- **Search.** Both search and the command palette use [native search fields](../Sources/Rove/SearchField.swift). Rove draws the surrounding controls. A focus outline appears without changing the toolbar height or moving the file list. The palette has no opening animation.
- **Help.** By default, Rove shows the action and available shortcut after 360 ms, then waits 70 ms when you move to the next control. Turn off **Settings → Toolbar → Show tooltips sooner** to use system help tags. The [quick help panel](../Sources/Rove/ToolHelp.swift) never takes keyboard focus. See Apple’s [help guidance](https://developer.apple.com/design/human-interface-guidelines/offering-help).
- **App icon.** macOS chooses how to render the [layered icon](../Resources/Rove.icon) for the current appearance. Older systems use the bundled icon. See [Icon Composer](https://developer.apple.com/documentation/xcode/creating-your-app-icon-using-icon-composer).

![In light mode the active folder has a blue line and a blue selected row. The other pane keeps a gray selection.](images/selection.png)

In this split, **Covers** in Production has focus. Search and keyboard commands apply to Production. The gray selection in Photos stays in place when you switch panes.

## How to check the details

1. Set Rove to Light while macOS is dark, then reverse the two. Select a split and the inspector. Both selected symbols should remain distinct. Try a different system accent color.
2. With Liquid Glass selected, enable Reduce Transparency in macOS. The sidebar, tabs and search field should stop using glass. Switch back while typing. The field should keep its text and focus.
3. Narrow a side-by-side split until the inspector is unavailable. Hover over the inspector button, then stack the panes. The hint should explain the width constraint, and the inspector should return if it was open.
4. With enough horizontal tabs to scroll, check that **All Tabs** includes members of collapsed groups. Each fully visible unpinned tab should have a separate close button. A pinned tab can be closed from its menu. In a split showing two folders, focus each name and check the pane highlight. Move the tabs to the sidebar and switch with **⌃Tab**. The selected tab should scroll into view and its group should expand.
5. Turn on macOS keyboard navigation. Use Tab to move through controls and **⌃W**, then **W** to switch panes. Check that the selected file and available commands follow the focused pane.

[Tab checks](../script/measure_startup.swift) with `--tabs 48 --check-tab-targets` verify the centers and edges of the last two tabs and their close buttons. [Appearance tests](../Tests/RoveAppTests/AppearanceTests.swift) check light, dark and increased-contrast color combinations. [Toolbar](../Tests/RoveAppTests/ToolbarTests.swift), [sidebar](../Tests/RoveAppTests/PlaceListTests.swift) and [tab](../Tests/RoveAppTests/TabGuardTests.swift) tests cover focus, labels, actions, overflow and sizing. Contrast checks on app colors can’t predict every wallpaper or material effect. Check the running app with your display settings.

## Selection in build 30

Click a file near the end of a long list and switch to Icons. The [icon grid](../Sources/Rove/FileGrid.swift) waits for the window’s width before it scrolls to the selection. Press Space and check the filename. Close the preview, search for a different file and press Escape. As long as the original listing is still valid, the first file should be selected and visible again. Run `swift script/verify_folder_opening.swift --selection` to check the file contents after Escape in all four views.

With two panes open, the active pane’s highlight shows what F5 will copy or F6 will move. The [transfer check](../benchmarks/README.md#checking-a-transfer-during-refresh) changes that selection while an incoming file is being added. Build 30 moved the newly selected file on both Apple silicon and Rosetta.

We repeated the [folder and preview checks](../script/verify_folder_opening.swift) on both architectures. In the hidden-file check, we verified that all 40 cells across the two panes contained visible content, including the highlighted hidden row, in both split orientations.

## Checks on build 29

On macOS 27.2.1 the 48-tab test covered all three sidebar positions with horizontal and vertical tabs, first in Liquid Glass and then in Classic. The 12 runs included 204 checks after launch, tab changes and window resizes. For each check, we verified the selected tab’s position and asked macOS which element receives a hit near the top, center and bottom of the tab and its close button.

We then sent 48 pointer clicks to activate tabs and 24 to close them. Every click was three points inside the top or bottom edge. The checks verified both the selected tab and the window’s current folder. These tests use macOS Accessibility and a pointer. They do not measure screen reader speech or replace a VoiceOver usability test.

The [preview and folder checks](../script/verify_folder_opening.swift) also ran on Apple silicon and the Intel executable under Rosetta. Run each mode separately with `--previews`, `--columns`, `--hidden` and `--reopen`. The [guide](../README.md#build-and-verification) describes the temporary folders and permissions.
