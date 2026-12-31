import HarvesterCore
import SwiftUI

struct DownloadRow: View {
    let record: DownloadRecord
    let archive: HarvesterCore.LibraryItem?
    let archiveURL: URL?
    @Binding var expanded: Bool
    let cancel: () -> Void
    let resume: () -> Void
    let retry: () -> Void
    let repair: () -> Void
    let downloadBusy: Bool
    let read: () -> Void
    let captureAgain: () -> Void
    let remove: () -> Void

    var body: some View {
        Group {
            if record.isRunning {
                VStack(alignment: .leading, spacing: 8) {
                    summary
                    DisclosureGroup("Details", isExpanded: $expanded) {
                        details.padding(.vertical, 8)
                    }
                }
            } else {
                DisclosureGroup(isExpanded: $expanded) {
                    details.padding(.vertical, 8).accessibilityElement(children: .contain)
                } label: {
                    summary.padding(.vertical, 6)
                }
            }
        }
        .contextMenu { actions }
        #if os(iOS)
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if !record.isRunning {
                    Button("Remove Record…", systemImage: "trash", role: .destructive, action: remove)
                } else if record.canCancel {
                    Button("Cancel", systemImage: "xmark", action: cancel).tint(.orange)
                }
            }
        #endif
    }

    private var summary: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(tint)
                .frame(width: 24).padding(.top, 2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(record.title).font(.body.weight(.medium)).lineLimit(2)
                    .help(record.title)
                ViewThatFits(in: .horizontal) {
                    HStack {
                        statusLabel
                        Spacer(minLength: 8)
                        Text(record.createdAt, format: .dateTime.month(.abbreviated).day().hour().minute())
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        statusLabel
                        Text(record.createdAt, style: .date)
                    }
                }.font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if record.isRunning {
                Button("Cancel Download", systemImage: "xmark.circle", action: cancel)
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                    .disabled(!record.canCancel).help("Cancel this download")
                    #if os(iOS)
                        .frame(minWidth: 44, minHeight: 44)
                    #endif
            }
        }
    }

    private var statusLabel: some View {
        Text(
            record.isRunning
                ? "\(record.status.rawValue) · \(record.processed) of \(record.total) images"
                : "\(record.status.rawValue) · \(record.source.host ?? record.source.absoluteString)"
        )
        .lineLimit(2)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent("Source") {
                Link(record.source.absoluteString, destination: record.source)
                    .lineLimit(2).truncationMode(.middle).help(record.source.absoluteString)
            }
            .font(.callout)
            if record.sources.count > 1 {
                LabeledContent("Pages", value: "\(record.sources.count)")
                    .font(.callout)
            }
            Text("\(record.saved) added · \(record.skipped) filtered · \(record.failures) failed")
                .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            if !record.detail.isEmpty {
                Text(record.detail).font(.callout).foregroundStyle(.secondary)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            if !record.isRunning {
                if record.libraryID != nil, archive == nil {
                    Label("The archive is no longer in this library.", systemImage: "archivebox")
                        .font(.callout).foregroundStyle(.secondary)
                } else if record.libraryID == nil {
                    Text("No archive was kept for this download.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { actions }
                    VStack(alignment: .leading, spacing: 12) { actions }
                }
                #if os(macOS)
                    .buttonStyle(.borderless)
                #else
                    .buttonStyle(.bordered)
                #endif
            }
        }
    }

    @ViewBuilder private var actions: some View {
        if record.isRunning {
            Button("Cancel Download", systemImage: "xmark.circle", action: cancel)
                .disabled(!record.canCancel)
        } else {
            if archive != nil, let archiveURL {
                Button("Read", systemImage: "book", action: read)
                ShareLink(item: archiveURL) { Label("Export", systemImage: "square.and.arrow.up") }
            }
            Button("Capture Again…", systemImage: "arrow.clockwise", action: captureAgain)
                .help("Review this page in Capture using the current filters")
            if record.canRepair, archive != nil {
                Button("Retry Failed Images", systemImage: "arrow.clockwise.circle", action: repair)
                    .disabled(downloadBusy)
                    .help("Fill missing pages in the same archive without downloading saved images again")
            } else if record.canRetry {
                if record.canResume {
                    Button("Resume Download", systemImage: "play.circle", action: resume)
                        .disabled(downloadBusy)
                }
                Button("Retry Download", systemImage: "arrow.clockwise.circle", action: retry)
                    .disabled(downloadBusy)
            }
            Button("Remove Record…", systemImage: "trash", role: .destructive, action: remove)
        }
    }

    private var symbol: String {
        switch record.status {
        case .downloading: "arrow.down.circle"
        case .cancelling, .cancelled: "xmark.circle"
        case .finishing: "archivebox"
        case .completed: "checkmark.circle"
        case .completedWithErrors, .interrupted, .unknown: "exclamationmark.triangle"
        case .failed: "exclamationmark.circle"
        }
    }

    private var tint: Color {
        switch record.status {
        case .downloading, .finishing: .accentColor
        case .completed: .green
        case .completedWithErrors, .interrupted, .unknown: .orange
        case .failed: .red
        case .cancelling, .cancelled: .secondary
        }
    }
}
