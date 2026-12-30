# Packaging Rove for macOS

The [current beta download](../README.md#install) is an ad hoc signed universal build. It has no Developer ID signature or Apple notarization ticket. Gatekeeper can block downloaded applications in this state. Review [Apple’s guidance](https://support.apple.com/en-us/102445), or build from source on your own Mac.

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

## Make the DMG and ZIP

~~~sh
./script/package.sh
(cd dist && shasum -a 256 -c SHA256SUMS)
~~~

The script builds both CPU architectures, strips debug symbols, signs the bundle, verifies the app extracted from the ZIP and checks the compressed, read-only disk image. It compares the packaged executables with the original and verifies the Applications shortcut. It needs space to create a temporary writable image, and a free volume name at /Volumes/Rove. Eject any Rove installer disk before running it.

Use **--skip-build** to package an existing universal build. If you set a signing identity while the existing app is ad hoc signed, the packager stops before creating a signed disk image. Run the full build to sign the application too.

Each installer volume includes its version and build number. Packaging uses a separate temporary mount so an older installer can stay open. Finder uses the versioned volume name to resolve the background on the correct disk.

The custom installer artwork is drawn by [a Swift program](../script/installer_background.swift). Two hash-pinned tools, [ds-store](https://ds-store.readthedocs.io/en/latest/) and [mac-alias](https://pypi.org/project/mac-alias/), write Finder window metadata into the staging volume. The tools are installed into a temporary build directory and are never bundled in Rove. The layout requires Python 3 and pip. A plain image also works.

~~~sh
ROVE_PLAIN_DMG=1 ./script/package.sh
~~~

Release output includes **dist/Rove.app**, **Rove-0.1.0-beta-macOS.dmg**, **Rove-0.1.0-beta-macOS.zip** and **SHA256SUMS**. Publish the two archives with their manifest. The offline benchmark chart is a separate release asset. Source archive downloads are generated by GitHub from the tagged revision.

## Developer ID and Apple notarization

For a Developer ID distribution, use a valid [Developer ID Application certificate](https://developer.apple.com/help/glossary/developer-id-certificate/) with its private key in the signing Mac’s keychain. Follow [Apple’s distribution instructions](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution) and [notarization instructions](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).

Store the notary credentials interactively using Xcode. Use the certificate’s exact name as the signing identity. Keep credentials, private keys and profiles out of the checkout.

~~~sh
security find-identity -v -p codesigning
xcrun notarytool store-credentials RoveNotary
export ROVE_SIGN_IDENTITY='Developer ID Application: Example Developer (TEAMID)'
export ROVE_NOTARY_PROFILE=RoveNotary
./script/package.sh
~~~

The signing path enables the hardened runtime and secure timestamp, submits the app in a temporary ZIP, staples its ticket, then signs, submits and staples the DMG. The [Apple Events entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.automation.apple-events) allows a hardened build to ask for permission when a user explicitly starts an assistant in Rex. macOS controls consent. The profile variable is optional for local builds. Without it, the script skips notarization. Without a signing identity it uses an ad hoc signature.

Before announcing a notarized build, check both tickets, verify Gatekeeper assessment and test a downloaded copy on a separate Mac. This credentialed path was not exercised for v0.1.0-beta.

~~~sh
xcrun stapler validate dist/Rove.app
xcrun stapler validate dist/Rove-0.1.0-beta-macOS.dmg
spctl --assess --type execute --verbose=2 dist/Rove.app
~~~

## Updating or removing the app

Finish file operations and close active terminal sessions before quitting. Replacing the bundle preserves preferences under the same bundle identifier. To uninstall, first choose **Rove → Set Up Folder Opening…** and restore the previous folder app or Finder if you changed it. Then quit Rove and move the application to the Trash. This does not delete your files or shelf items.
