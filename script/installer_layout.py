"""Lay out just the staging volume. No Finder automation or GUI is required."""
import sys
from pathlib import Path

from ds_store import DSStore
from mac_alias import Alias

volume = Path(sys.argv[1])
background = volume / ".background" / "background.tiff"
if not (volume.is_mount() and background.is_file() and (volume / "Rove.app").is_dir()
        and (volume / "Applications").is_symlink()):
    raise SystemExit("Expected the mounted Rove staging disk")

# The private packaging mount goes away before the user opens the DMG.
alias = Alias.for_file(str(background))
label = alias.volume.name
if isinstance(label, bytes):
    label = label.decode("utf-8")
alias.volume.posix_path = "/Volumes/" + label

with DSStore.open(str(volume / ".DS_Store"), "w+") as layout:
    root = layout["."]
    root["vSrn"] = (b"long", 1)
    root["vstl"] = (b"type", b"icnv")
    root["bwsp"] = {
        "WindowBounds": "{{240, 160}, {620, 360}}",
        "ShowSidebar": False,
        "ShowPathbar": False,
        "ShowStatusBar": False,
        "ShowToolbar": False,
        "ShowTabView": False,
        "ContainerShowSidebar": False,
        "PreviewPaneVisibility": False,
        "SidebarWidth": 0,
    }
    root["icvp"] = {
        "viewOptionsVersion": 1,
        "backgroundType": 2,
        "backgroundColorRed": 1.0,
        "backgroundColorGreen": 1.0,
        "backgroundColorBlue": 1.0,
        "backgroundImageAlias": alias.to_bytes(),
        "arrangeBy": "none",
        "gridOffsetX": 0.0,
        "gridOffsetY": 0.0,
        "gridSpacing": 100.0,
        "iconSize": 112.0,
        "labelOnBottom": True,
        "showIconPreview": False,
        "showItemInfo": False,
        "textSize": 13.0,
        "scrollPositionX": 0.0,
        "scrollPositionY": 0.0,
    }
    layout["Rove.app"]["Iloc"] = (155, 185)
    layout["Applications"]["Iloc"] = (465, 185)
