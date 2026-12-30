import RoveCore
import SwiftUI

struct FolderSizeField: View {
    let url: URL
    let directBytes: Int64
    let cache: FolderSizeCache
    @State private var meter: FolderMeter?
    @State private var requested = false

    // Whole volumes and home folders can span multiple privacy domains.
    private var broad: Bool { !SizePolicy.automatic(url.path) }
    // A row may have finished counting before the inspector appears.
    // Read the shared result immediately while the live meter attaches.
    private var cached: FolderSize? {
        guard meter == nil, !broad || requested else { return nil }
        return cache.totals[url.path]
    }

    var body: some View {
        HStack(spacing: 5) {
            Text("Size").foregroundStyle(Color.muted)
            Spacer(minLength: 0)
            if let result = meter?.result ?? cached {
                if result.skipped > 0 {
                    Image(systemName: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary)
                }
                Text((result.skipped > 0 ? "≥ " : "") + fileSize(result.bytes))
                    .monospacedDigit().textSelection(.enabled)
                    .help(
                        "\(result.bytes.formatted()) bytes in \(result.files.formatted()) files"
                            + (result.skipped > 0 ? " · \(result.skipped) locations skipped" : ""))
            } else if let meter, meter.error != nil {
                Button("Retry") { meter.invalidate() }.buttonStyle(.plain)
                    .foregroundStyle(Color.tint).help(meter.error ?? "")
            } else if broad && !requested {
                if directBytes > 0 { Text("≥ " + fileSize(directBytes)).foregroundStyle(.secondary).lineLimit(1) }
                Button("Calculate") { requested = true }.buttonStyle(.plain)
                    .foregroundStyle(Color.tint).help("Count files in this folder and its subfolders")
            } else {
                let children = broad ? 0 : meter?.completedChildBytes ?? 0
                let subtotal = directBytes + min(children, Int64.max - directBytes)
                let measured = meter?.progress?.bytes ?? 0
                let counted = max(measured, subtotal)
                let estimated = children > 0 && measured < subtotal
                Text(counted > 0 ? (estimated ? "≈ " : "≥ ") + fileSize(counted) : "Counting…")
                    .monospacedDigit().foregroundStyle(Color.muted)
                    .help(
                        estimated
                            ? "Direct files and completed subfolders. Still checking this folder."
                            : "Counting files and subfolders")
                ProgressView().controlSize(.mini)
            }
        }
        .task(id: requested) {
            if !broad || requested { meter = cache.meter(for: url) }
        }
        .task(id: meter?.version) { [meter] in await meter?.update() }
    }
}
