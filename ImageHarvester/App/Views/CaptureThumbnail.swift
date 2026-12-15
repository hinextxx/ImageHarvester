import HarvesterCore
import SwiftUI

typealias CaptureImageLoader = @Sendable (URL, URL) async throws -> LoadedImage

struct CaptureThumbnail: View {
    let url: URL
    let referer: URL
    let number: Int
    @Binding var keep: Bool
    let loadImage: CaptureImageLoader
    let onLoad: (ImageMetadata) -> Void
    @State private var loaded: LoadedImage?
    @State private var error: String?
    @State private var retry = 0
    @ScaledMetric(relativeTo: .body) private var badgeSize = 22.0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Rectangle().fill(.quaternary.opacity(0.35))
                .aspectRatio(4.0 / 3, contentMode: .fit)
                .overlay {
                    if let loaded {
                        Image(decorative: loaded.image, scale: 1).resizable().scaledToFit()
                    } else if error != nil {
                        Button("Retry Preview", systemImage: "arrow.clockwise") { retry += 1 }
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                            .frame(minWidth: 44, minHeight: 44)
                            .accessibilityLabel("Retry preview for image \(number)")
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .clipShape(.rect(cornerRadius: 8))
                .overlay(alignment: .bottomTrailing) {
                    Toggle(isOn: $keep) {
                        Image(systemName: keep ? "checkmark.circle.fill" : "circle")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(keep ? Color.white : Color.primary, Color.accentColor)
                            .font(.system(size: badgeSize, weight: .semibold))
                            .background(.regularMaterial, in: Circle())
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .toggleStyle(.button).buttonStyle(.plain)
                    .accessibilityLabel("Keep image \(number)")
                    .accessibilityHint("Include this image when saving the archive")
                    .help(keep ? "Exclude image from download" : "Keep image, overriding filters")
                }
            Group {
                if let loaded {
                    Text("\(loaded.metadata.width) × \(loaded.metadata.height) · \(loaded.metadata.format)")
                } else {
                    Text(error == nil ? "Loading preview…" : "Preview unavailable")
                }
            }
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .help(error ?? url.absoluteString)
        .task(id: retry) {
            error = nil
            do {
                let result = try await loadImage(url, referer)
                try Task.checkCancellation()
                loaded = result
                onLoad(result.metadata)
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
}
