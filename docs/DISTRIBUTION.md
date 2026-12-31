# Packaging Rove for macOS

Castel Code d.o.o. signed the [build 42 download](../README.md#install) with Developer ID. Apple notarized the universal app. If macOS blocked an older download, replace the previous copy with the app from this ZIP. See [Apple’s guidance for downloaded software](https://support.apple.com/en-us/102445).

## Version numbers

Rove is in active development as **0.1.0 beta**. Each build has a higher internal number. Open **Rove → About Rove** to check the installed build. Quit Rove and replace it in place to keep your tabs and settings.

[Build 20](https://github.com/zcuric/Rove/releases/tag/v0.1.0-beta) remains available. Build 21 fixed a crash at the end of a drag. Build 22 added tab docking, the document reader and a fix for blank hidden rows. [Build 23](https://github.com/zcuric/Rove/releases/tag/v0.1.0-beta.23) moved folder monitoring off the main thread. [Build 24](https://github.com/zcuric/Rove/releases/tag/v0.1.0-beta.24) improved hidden-row selection, folder totals and typing latency. Build 25 was an internal build. [Build 26](https://github.com/zcuric/Rove/releases/tag/v0.1.0-beta.26) added the native toolbar, faster startup, Markdown formatting and unified Space previews. [Build 27](https://github.com/zcuric/Rove/releases/tag/v0.1.0-beta.27) added inline Space previews to file pickers, accessible pane resizing and reuse of the inspector’s in-progress folder scan. Build 28 was installed for local testing. [Build 29](https://github.com/zcuric/Rove/releases/tag/v0.1.0-beta.29) routed F5 and F6 to the focused pane, corrected inspector totals, kept the selected tab visible in large sessions and added a layered icon. It also brought Space to adjacent columns and released background listings under memory pressure.

**Update from build 29 before using F5 or F6 in a split.** A transfer finishing in the background could select the new file after you chose a different one. Build 30 preserves your newer choice and checks the highlighted rows before starting a transfer. See the [reproduction and verification steps](../benchmarks/README.md#checking-a-transfer-during-refresh).

Keep **CFBundleShortVersionString** numeric in [Info.plist](../Resources/Info.plist). The optional **RovePrerelease** string adds the channel to About Rove, the disk image and archive filenames. Increase **CFBundleVersion** for each build, including when the public version number changes. Publish each beta as a separate GitHub prerelease with a tag in the form `v0.1.0-beta.<build>`.

GitHub [excludes prereleases from the Latest label](https://docs.github.com/en/rest/releases/releases#create-a-release). Link the README and website to the published beta tag, including the build number in the download URLs. The [site check](../script/verify_site.cjs) compares the README’s version, source tag, release notes, checksums and installer links with the page. Run `node script/verify_site.cjs` locally and add `--public` to check GitHub Pages after deployment.

## Build and install locally

Run from the root of a clean checkout with Xcode selected. Swift Package Manager downloads the versions in [Package.resolved](../Package.resolved). No standalone Ghostty installation is needed for the embedded shell.

~~~sh
./script/install.sh
open ~/Applications/Rove.app
~~~

The installer verifies the application signature, stages a copy on the target volume and checks the copy before replacing anything. Run with **--replace** to update a closed Rove copy. Choose an alternate installation directory with **--to**. It leaves the macOS folder association alone.

Xcode 26 and later compile [the layered app icon](../Resources/Rove.icon) with `actool`. The app bundle names the icon in its asset catalog and retains `Rove.icns` for earlier macOS versions. The DMG volume also uses that static icon. A local build with only Command Line Tools uses the static icon when `actool` is unavailable.

## Publish a notarized ZIP with Xcode

Build 42 uses a ZIP containing the Developer ID app and its stapled notarization ticket. Xcode can [use cloud signing](https://developer.apple.com/videos/play/wwdc2021/10204/) without putting the distribution key on this Mac. The team must grant signing access to the account in Xcode. Apple’s [guidance on disk images and cloud signing](https://developer.apple.com/forums/thread/799215) explains why this workflow publishes the ZIP alone.

Choose the Apple Developer team authorized to distribute the app. Set `ROVE_TEAM_ID` to that team’s 10-character ID in the shell. Increase `CFBundleVersion` for the new build and use a fresh staging directory. These commands create a local archive with the hardened runtime and the [Rove entitlements](../Resources/Rove.entitlements).

~~~sh
umask 022
ROVE_UNIVERSAL=1 ROVE_SIGN_IDENTITY='' ./script/build_and_run.sh --build-only
export ROVE_TEAM_ID='YOURTEAMID'
work="$(mktemp -d "$PWD/.build/DeveloperID.XXXXXXXX")"
python3 -B script/make_xcode_archive.py "$work/archive"
~~~

The following step uses the Xcode account to sign the archive and sends Rove to Apple for notarization. Xcode may manage signing profiles and cloud certificates for the selected team. Run it only for an authorized release.

~~~sh
xcodebuild -exportArchive -archivePath "$work/archive/Rove.xcarchive" \
  -exportPath "$work/submission" -exportOptionsPlist "$work/archive/ExportOptions.plist" \
  -allowProvisioningUpdates
~~~

An upload receipt confirms submission. Wait for Apple to accept that submission, then export from the same archive. If processing is still in progress, retry the export later without uploading again.

~~~sh
xcodebuild -exportNotarizedApp -archivePath "$work/archive/Rove.xcarchive" \
  -exportPath "$work/accepted"
./script/package.sh --notarized-zip "$work/accepted/Rove.app"
~~~

The packager verifies the version against the source, both architectures, the signature, team when `ROVE_TEAM_ID` is set, secure timestamp, hardened runtime, notarization ticket and Gatekeeper verdict. It checks the app again after extracting the ZIP. Keep the ticket readable by other users of the Mac. A restrictive file creation mask can prevent this during export.

Publish the two files from the printed version directory, such as **dist/v0.1.0-beta.42/**. The directory holds only the app ZIP and its checksum manifest. It keeps older local disk images separate. Source downloads come from the tagged revision. Download the release into a new directory, run `shasum -a 256 -c SHA256SUMS`, extract it and run `./script/verify_distribution.sh /path/to/Rove.app` from the checkout. The expected Gatekeeper source is `Notarized Developer ID`. Keep the prior public version linked until these checks pass.

## Local DMG and ZIP builds

~~~sh
./script/package.sh
(cd dist && shasum -a 256 -c SHA256SUMS)
~~~

The script builds both CPU architectures, strips debug symbols, signs the bundle, verifies the app extracted from the ZIP and checks the compressed, read-only disk image. It compares the packaged executables with the original and verifies the Applications shortcut. Allow space for a temporary writable disk image.

Use **--skip-build** to package an existing universal build. If you set a signing identity while the existing app is ad hoc signed, the packager stops before creating a signed disk image. Run the full build to sign the application too.

Each installer volume includes its version and build number. Packaging uses a separate temporary mount so an older installer can stay open. Finder uses the versioned volume name to resolve the background on the correct disk.

The custom installer artwork is drawn by [a Swift program](../script/installer_background.swift). Two hash-pinned tools, [ds-store](https://ds-store.readthedocs.io/en/latest/) and [mac-alias](https://pypi.org/project/mac-alias/), write Finder window metadata into the staging volume. The tools are installed into a temporary build directory and are never bundled in Rove. The layout requires Python 3 and pip. A plain image also works.

~~~sh
ROVE_PLAIN_DMG=1 ./script/package.sh
~~~

Local packaging produces **dist/Rove.app**, **Rove-0.1.0-beta-macOS.dmg**, **Rove-0.1.0-beta-macOS.zip** and **SHA256SUMS**. Without signing and notarization credentials these are local test artifacts. Use the verified ZIP workflow above for cloud signing.

## Sign a disk image with a local Developer ID identity

To sign both the app and its DMG locally, use a valid [Developer ID Application certificate](https://developer.apple.com/help/glossary/developer-id-certificate/) with its private key in the signing Mac’s keychain. Follow [Apple’s distribution instructions](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution) and [notarization instructions](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).

Store the notary credentials interactively using Xcode. Use the certificate’s exact name as the signing identity. Keep credentials, private keys and profiles out of the checkout.

~~~sh
security find-identity -v -p codesigning
xcrun notarytool store-credentials RoveNotary
export ROVE_SIGN_IDENTITY='Developer ID Application: Example Developer (TEAMID)'
export ROVE_NOTARY_PROFILE=RoveNotary
./script/package.sh
~~~

The signing path enables the hardened runtime and secure timestamp, submits the app in a temporary ZIP, staples its ticket, then signs, submits and staples the DMG. The [Apple Events entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.automation.apple-events) allows a hardened build to ask for permission when a user explicitly starts an assistant in Rex. macOS controls consent. The profile variable is optional for local builds. Without it, the script skips notarization. Without a signing identity it uses an ad hoc signature.

The packager checks the signed disk image and the app inside it. Also test a downloaded copy on a separate Mac when available.

~~~sh
./script/verify_distribution.sh dist/Rove.app
./script/verify_distribution.sh dist/Rove-0.1.0-beta-macOS.dmg
~~~

## Updating or removing the app

Finish file operations and close active terminal sessions before quitting. Replacing the bundle preserves preferences under the same bundle identifier. To uninstall, first choose **Rove → Set Up Folder Opening…** and restore the previous folder app or Finder if you changed it. Then quit Rove and move the application to the Trash. This does not delete your files or shelf items.
