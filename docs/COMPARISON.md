# Choosing a file manager for a task

This is a feature comparison for Rove 0.1.0 beta build 36. It uses the other apps’ manuals and the behavior of this build. The [navigation measurements](../benchmarks/archive/build-30) come from build 30. They cover a smaller set of tasks.

## Finding a file

| Where you expect it | How to look in Rove |
| --- | --- |
| The active folder | Type in the toolbar or press **⌘F**. For fuzzy matching, press **⌘P** then **Tab** to choose **Here**. |
| A project or an unindexed drive | Choose **Subfolders** or press **⌘P** then **⇧Tab**. Quick Open accepts relative paths such as `src/ cv`. The toolbar accepts filters such as `kind:audio` or `tag:"For review"`. |
| Somewhere else on this Mac | Press **⌘P** or **⌥⌘F** to search **This Mac**. Use words from the filename. **⌘Return** reveals a hit in its parent folder. |

[Raycast File Search](https://manual.raycast.com/file-search) builds an index for your home folder and Applications by default. It supports additional locations and rules for ignored files. [Marta Look Up](https://marta.sh/docs/actions/lookup/) starts with a global Spotlight query. Rove’s Quick Open also starts with the [Spotlight index](https://support.apple.com/en-us/102321). The toolbar stays local to the active pane. Use the same query in both by pressing ⌘P from the toolbar.

The toolbar displays up to 10,000 hits. Quick Open displays up to 200. This Mac checks up to 600 recent candidates from the system index and excludes hidden items unless you show them. The two counts can differ. If Spotlight has excluded a volume, open the volume and search its subfolders.

## Managing files

| Task | Rove today | Where another app goes further |
| --- | --- | --- |
| Compare two folders | Split the tab, then choose Compare Folders. Check names, types, sizes and modification times at the top level. | [ForkLift](https://binarynights.com/manual) can synchronize directory trees and save reusable sync configurations. |
| Copy into a folder with existing files | Rove keeps both copies under different names. A conflicting move stops before overwriting another file. | [ForkLift](https://binarynights.com/manual) offers conflict decisions, including merging folders. |
| Work on a remote server | Connect to Server lets macOS handle SMB, AFP, NFS or FTP. Mounted volumes appear in Locations. | [ForkLift](https://binarynights.com/manual) has its own SFTP and Amazon S3 connections. |
| Manage long transfers | Monitor or cancel the active transfer. | [Marta’s operation queue](https://marta.sh/docs/core/operation-queue/) lets you inspect individual jobs and pause them with the keyboard. |
| Edit inside an archive | Compress a selection or open an archive in its registered app. | [Marta](https://marta.sh/docs/advanced/archive/) can navigate and edit nested archives. |
| Use a shell | Open the bottom terminal in the active folder with **⌘J**, or use **⌥⌘J** for your external terminal. | [Marta](https://marta.sh/docs/advanced/terminal/) can keep the shell and browser directory in sync in both directions. |
| Use Finder metadata | The tag editor, favorite shortcuts and sidebar filters use [macOS file tags](https://support.apple.com/guide/mac-help/tag-files-and-folders-mchlp15236/mac). Hiding a favorite leaves the files unchanged. | Finder manages the system favorites. Rove keeps its own favorite order and shows a neutral dot for a name outside the system color labels. |

## Opening folders by default

[Set up folder opening](BETA_REVIEW.md#what-replacing-finder-means) to route ordinary macOS folder requests to Rove. Finder still manages the Desktop and its Dock icon. Applications that explicitly target Finder can still open a Finder window. You can restore the previous folder handler from Rove’s settings.
