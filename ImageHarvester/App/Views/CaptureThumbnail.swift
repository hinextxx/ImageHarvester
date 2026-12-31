import HarvesterCore
import SwiftUI

typealias CaptureImageLoader = @Sendable (URL, URL, Int) async throws -> LoadedImage

struct CaptureThumbnail: View {
    let url: URL
    let referer: URL
    let number: Int
    @Binding var keep: Bool
    let selected: Bool
    let select: () -> Void
    let preview: () -> Void
    let loadImage: CaptureImageLoader
    let onLoad: (ImageMetadata) -> Void
    @State private var loaded: LoadedImage?
    @State private var error: String?
    @State private var retry = 0
    @ScaledMetric(relativeTo: .body) private var badgeSize = 22.0
    #if os(macOS)
        @State private var hovered = false
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            thumbnail
                .overlay {
                    if error != nil {
                        Button("Retry Preview", systemImage: "arrow.clockwise") { retry += 1 }
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                            .frame(minWidth: 44, minHeight: 44)
                            .accessibilityLabel("Retry preview for image \(number)")
                    }
                }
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
                #if os(macOS)
                    .overlay(alignment: .topLeading) {
                        if hovered || selected {
                            Button(action: preview) {
                                Image(systemName: "plus.magnifyingglass")
                                .frame(width: 26, height: 26)
                                .background(.regularMaterial, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .padding(6)
                            .accessibilityLabel("Preview image \(number)")
                            .help("Preview image (Space)")
                        }
                    }
                    .onHover { hovered = $0 }
                #endif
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
        .onChange(of: referer) { _, _ in
            loaded = nil
            retry += 1
        }
        .task(id: retry) {
            error = nil
            do {
                let result = try await loadImage(url, referer, 600)
                try Task.checkCancellation()
                loaded = result
                onLoad(result.metadata)
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }

    private var thumbnail: some View {
        Rectangle().fill(.quaternary.opacity(0.35))
            .aspectRatio(4.0 / 3, contentMode: .fit)
            .overlay {
                if let loaded {
                    Image(decorative: loaded.image, scale: 1).resizable().scaledToFit()
                } else if error == nil {
                    ProgressView().controlSize(.small)
                }
            }
            .clipShape(.rect(cornerRadius: 8))
            .contentShape(Rectangle())
            #if os(macOS)
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: 3)
                    }
                }
                .onTapGesture(perform: select)
                .simultaneousGesture(TapGesture(count: 2).onEnded { preview() })
                .help("Double-click or select and press Space to preview")
            #else
                .onTapGesture(perform: preview)
                .accessibilityLabel("Preview image \(number)")
                .accessibilityAddTraits(.isButton)
            #endif
    }
}
