#!/usr/bin/env python3
"""Stage a universal SwiftPM build for Xcode. No keychain access or submission."""
from datetime import datetime, timezone
from pathlib import Path
import argparse
import os
import plistlib
import re
import subprocess
import tempfile


def run(*command):
    subprocess.run(command, check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path, help="new directory for the archive and export options")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    app = root / "dist/Rove.app"
    team = os.environ.get("ROVE_TEAM_ID", "")
    if not re.fullmatch(r"[A-Z0-9]{10}", team):
        parser.error("Set ROVE_TEAM_ID to the Apple Developer team ID for this export.")
    destination = args.destination.absolute()
    if destination.exists() or destination.is_symlink() or app.resolve() in destination.resolve().parents:
        parser.error("Choose an unused directory outside the app bundle.")
    if not app.is_dir() or app.is_symlink():
        parser.error("Build dist/Rove.app with ROVE_UNIVERSAL=1 first.")
    run("codesign", "--verify", "--deep", "--strict", "--all-architectures", app)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    version = plistlib.loads((root / "Resources/Info.plist").read_bytes())
    keys = ("CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion")
    if any(info[k] != version[k] for k in keys) or info.get("RovePrerelease") != version.get("RovePrerelease"):
        parser.error("The app and source version must match. Rebuild the universal app.")
    architectures = ["x86_64", "arm64"]
    for architecture in architectures:
        run("xcrun", "lipo", app / "Contents/MacOS/Rove", "-verify_arch", architecture)
    destination.parent.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(dir=destination.parent) as temp:
        stage = Path(temp) / "stage"
        archive = stage / "Rove.xcarchive"
        target = archive / "Products/Applications/Rove.app"
        target.parent.mkdir(parents=True)
        run("ditto", app, target)
        # Re-sign only the staging copy. Xcode applies the final Developer ID
        # signature when the maintainer explicitly requests distribution.
        run("codesign", "--force", "--sign", "-", "--timestamp=none", "--options", "runtime",
            "--entitlements", root / "Resources/Rove.entitlements", target)
        run("codesign", "--verify", "--deep", "--strict", "--all-architectures", target)
        properties = {k: info[k] for k in keys}
        properties.update(ApplicationPath="Applications/Rove.app", Architectures=architectures, SigningIdentity="-")
        header = dict(ApplicationProperties=properties, ArchiveVersion=2, Name="Rove", SchemeName="Rove",
                      CreationDate=datetime.now(timezone.utc).replace(tzinfo=None))
        (archive / "Info.plist").write_bytes(plistlib.dumps(header))
        options = dict(method="developer-id", destination="upload", signingStyle="automatic", teamID=team,
                       manageAppVersionAndBuildNumber=False, uploadSymbols=False)
        (stage / "ExportOptions.plist").write_bytes(plistlib.dumps(options))
        stage.rename(destination)
    print(f"Prepared {destination / 'Rove.xcarchive'} locally. Nothing was submitted.")


if __name__ == "__main__":
    main()
