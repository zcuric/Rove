#!/usr/bin/env bash
# Install a local build. Leave default applications and active sessions alone.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd -P)"
destination="$HOME/Applications"
replace=no
build=yes
while [[ $# -gt 0 ]]; do
  case "$1" in
    --replace) replace=yes ;;
    --skip-build) build=no ;;
    --to) shift; destination="${1:?Provide an installation directory}" ;;
    *) echo "usage: $0 [--replace] [--skip-build] [--to directory]" >&2; exit 2 ;;
  esac
  shift
done
if [[ "$build" == yes ]]; then "$root/script/build_and_run.sh" --build-only; fi
app="$root/dist/Rove.app"
codesign --verify --deep --strict --all-architectures "$app"
swift - "$app" "$destination" "$replace" <<'SWIFT'
import AppKit

func stop(_ reason: String) -> Never {
    FileHandle.standardError.write(Data((reason + "\n").utf8))
    exit(1)
}
let args = CommandLine.arguments
let fm = FileManager.default
let source = URL(fileURLWithPath: args[1], isDirectory: true).resolvingSymlinksInPath()
let parent = URL(fileURLWithPath: args[2], isDirectory: true).resolvingSymlinksInPath()
let target = parent.appendingPathComponent("Rove.app", isDirectory: true)
let id = "local.rove.desktop"
guard Bundle(url: source)?.bundleIdentifier == id, !target.path.hasPrefix(source.path + "/"),
      source.path != target.path else { stop("Choose an installation folder outside the build.") }
do {
    try fm.createDirectory(at: parent, withIntermediateDirectories: true)
    let exists = fm.fileExists(atPath: target.path)
    if exists {
        guard args[3] == "yes" else { stop("Rove is already installed. Use --replace to update it.") }
        guard try target.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true,
              Bundle(url: target)?.bundleIdentifier == id else { stop("The destination is not a Rove app.") }
        if NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: {
            $0.bundleURL?.resolvingSymlinksInPath().path == target.path
        }) { stop("Finish transfers and terminal sessions, then quit the installed Rove before updating.") }
    }
    let staging = parent.appendingPathComponent(".Rove-" + UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: staging, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: staging) }
    let next = staging.appendingPathComponent("Rove.app", isDirectory: true)
    try fm.copyItem(at: source, to: next)
    let verify = Process()
    verify.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    verify.arguments = ["--verify", "--deep", "--strict", "--all-architectures", next.path]
    try verify.run()
    verify.waitUntilExit()
    guard verify.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
    if exists {
        _ = try fm.replaceItemAt(target, withItemAt: next, options: [.usingNewMetadataOnly])
    } else {
        try fm.moveItem(at: next, to: target)
    }
    print("Installed \(target.path)")
} catch {
    stop("Installation failed. \(error.localizedDescription)")
}
SWIFT
