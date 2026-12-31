import HarvesterCore
import SwiftUI

struct DownloadsView: View {
    @Bindable var store: AppStore
    @State private var search = ""
    @State private var filter = DownloadHistoryQuery.Filter.all
    @State private var expanded: Set<UUID> = []
    @State private var prompt: DownloadPrompt?
    private var active: [DownloadRecord] { store.downloads.filter(\.isRunning) }
    private var history: [DownloadRecord] {
        DownloadHistoryQuery(search: search, filter: filter).history(from: store.downloads)
    }
    private var hasFilter: Bool {
        filter != .all || !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Downloads")
            .searchable(text: $search, prompt: "Search download history")
            .toolbar { downloadsToolbar }
            .onChange(of: store.downloads.map(\.id)) { _, ids in expanded.formIntersection(ids) }
            .confirmationDialog(
                prompt?.title ?? "",
                isPresented: Binding(
                    get: { prompt != nil }, set: { if !$0 { prompt = nil } }), titleVisibility: .visible
            ) {
                if let prompt {
                    switch prompt {
                    case .remove(let ids):
                        Button("Remove Records", role: .destructive) { store.removeHistory(ids) }
                    case .capture(let record):
                        Button("Open in Capture") { store.prepareCapture(from: record) }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(prompt?.message ?? "")
            }
    }

    @ViewBuilder private var content: some View {
        if !store.isReady {
            WorkspaceLoadView(store: store)
        } else if store.downloads.isEmpty {
            ContentUnavailableView {
                Label("No Downloads Yet", systemImage: "arrow.down.circle")
            } description: {
                Text("Save images from Capture to create an archive. Your downloads will appear here.")
            } actions: {
                Button("New Capture") { store.showCapture() }.buttonStyle(.borderedProminent)
            }
        } else {
            VStack(spacing: 0) {
                if !active.isEmpty {
                    activeDownloads
                    Divider()
                }
                historyList
            }
        }
    }

    private var activeDownloads: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("In Progress").font(.headline).foregroundStyle(.secondary)
            ForEach(active) { record in
                row(record)
                // Keep live AppKit progress updates outside List's disclosure-cell AX tree.
                // Nesting them there can re-enter SwiftUI's accessibility graph on macOS.
                if record.status == .downloading {
                    ProgressView(value: record.progress)
                        .accessibilityLabel("Download progress for \(record.title)")
                        .accessibilityValue("\(record.processed) of \(record.total) images")
                } else {
                    ProgressView(record.status == .finishing ? "Saving archive…" : "Stopping download…")
                        .controlSize(.small)
                }
            }
        }
        .padding()
    }

    private var historyList: some View {
        List {
            Section {
                if history.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(hasFilter ? "No Matching Downloads" : "No Download History").font(.headline)
                        Text(
                            hasFilter
                                ? "Try a different title, website, or status. Downloads in progress remain visible."
                                : "Finished downloads will appear here."
                        )
                        .font(.callout).foregroundStyle(.secondary)
                        if hasFilter {
                            Button("Show All History") {
                                search = ""
                                filter = .all
                            }
                        }
                    }.padding(.vertical, 12).accessibilityElement(children: .contain)
                } else {
                    ForEach(history) { row($0) }
                }
            } header: {
                Text(filter == .all ? "History" : filter.rawValue)
            } footer: {
                Text(
                    "\(history.count) \(history.count == 1 ? "record" : "records") · Removing history keeps archives in Library."
                )
            }
        }
        #if os(macOS)
            .listStyle(.inset)
        #else
            .listStyle(.insetGrouped)
        #endif
    }

    private func row(_ record: DownloadRecord) -> some View {
        let archive = store.items.first { $0.id == record.libraryID }
        return DownloadRow(
            record: record, archive: archive, archiveURL: archive.flatMap(store.fileURL),
            expanded: Binding(
                get: { expanded.contains(record.id) },
                set: { if $0 { expanded.insert(record.id) } else { expanded.remove(record.id) } }),
            cancel: { store.cancelDownload(record.id) },
            resume: { store.resumeDownload(record) },
            retry: { store.retryDownload(record) },
            repair: { store.repairDownload(record.id) }, downloadBusy: store.hasDownload,
            read: { store.readerItem = archive },
            captureAgain: {
                if store.capture != nil || store.isParsing {
                    prompt = .capture(record)
                } else {
                    store.prepareCapture(from: record)
                }
            },
            remove: { prompt = .remove([record.id]) })
    }

    @ToolbarContentBuilder private var downloadsToolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Picker("History Status", selection: $filter) {
                    ForEach(DownloadHistoryQuery.Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.inline)
                Divider()
                Button("Expand Shown History") { expanded.formUnion(history.map(\.id)) }
                    .disabled(history.isEmpty)
                Button("Collapse All") { expanded = [] }.disabled(expanded.isEmpty)
                Divider()
                Button("Clear Shown History…", systemImage: "trash", role: .destructive) {
                    prompt = .remove(Set(history.map(\.id)))
                }.disabled(history.isEmpty)
            } label: {
                Label(
                    "Download Options",
                    systemImage: filter == .all
                        ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
            }.help("Filter and manage download history")
        }
        ToolbarItem(placement: .primaryAction) {
            Button("New Capture", systemImage: "plus") { store.showCapture() }
                .disabled(!store.isReady)
        }
    }
}

private enum DownloadPrompt {
    case remove(Set<UUID>)
    case capture(DownloadRecord)

    var title: String {
        switch self {
        case .remove(let ids): ids.count == 1 ? "Remove this record?" : "Remove \(ids.count) records?"
        case .capture: "Replace the current capture?"
        }
    }
    var message: String {
        switch self {
        case .remove:
            "Only the displayed download records will be removed. ZIP archives in Library and downloads in progress will not be changed. This cannot be undone."
        case .capture:
            "The current preview and manual selections will be cleared. Review the page with your current filters before saving a new archive. No download starts automatically."
        }
    }
}
