import HarvesterCore
import SwiftUI

typealias LibraryCoverLoader = @Sendable (URL) async throws -> CGImage

enum LibraryCoverSize: String, CaseIterable {
    case small = "Small"
    case medium = "Medium"
    case large = "Large"

    var width: CGFloat {
        #if os(macOS)
            switch self {
            case .small: 148
            case .medium: 184
            case .large: 232
            }
        #else
            switch self {
            case .small: 120
            case .medium: 156
            case .large: 200
            }
        #endif
    }
}

struct LibraryCover: View {
    let item: HarvesterCore.LibraryItem
    let url: URL
    var selected = false
    var selectionMode = false
    let loadImage: LibraryCoverLoader
    var aspectRatioChanged: ((CGFloat) -> Void)?
    @State private var image: CGImage?
    @State private var failed = false
    @State private var coverAspectRatio: CGFloat = 0.8

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            coverSurface
            Text(item.title).font(.callout.weight(.medium))
                .lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
            HStack(spacing: 4) {
                Text(item.pageCount == 1 ? "1 page" : "\(item.pageCount) pages")
                switch item.readingStatus {
                case .unread:
                    Circle().fill(Color.accentColor).frame(width: 6, height: 6)
                        .accessibilityLabel("Unread")
                case .reading:
                    Text("· \(item.percentRead)%").monospacedDigit()
                        .accessibilityLabel("\(item.percentRead) percent read")
                case .read:
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                        .accessibilityLabel("Read")
                }
                Spacer(minLength: 0)
                if item.favorite {
                    Image(systemName: "heart.fill").foregroundStyle(.red).accessibilityLabel("Favorite")
                }
            }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(selected ? "Selected" : "")
        .help(item.title + " — " + item.readingStatus.rawValue + (failed ? " — Cover unavailable" : ""))
        .task(id: url) {
            image = nil
            failed = false
            coverAspectRatio = 0.8
            do {
                let result = try await loadImage(url)
                try Task.checkCancellation()
                image = result
                let ratio = CGFloat(result.width) / CGFloat(result.height)
                if ratio.isFinite, ratio > 0 {
                    coverAspectRatio = ratio
                    aspectRatioChanged?(ratio)
                }
            } catch { if !Task.isCancelled { failed = true } }
        }
    }

    private var coverSurface: some View {
        Rectangle().fill(.quaternary.opacity(0.35))
            .aspectRatio(coverAspectRatio, contentMode: .fit)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                } else if failed {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.title).foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .clipShape(.rect(cornerRadius: 8))
            .overlay {
                #if os(macOS)
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 3)
                #endif
            }
            .overlay(alignment: .bottomTrailing) {
                #if os(iOS)
                    if selectionMode {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(selected ? Color.white : Color.primary, Color.accentColor)
                            .font(.title2.weight(.semibold))
                            .background(.regularMaterial, in: Circle()).padding(10)
                    }
                #endif
            }
    }
}
