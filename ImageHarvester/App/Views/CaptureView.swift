import HarvesterCore
import SwiftUI

struct CaptureView: View {
    @Bindable var store: AppStore
    var loadImage: CaptureImageLoader = { url, referer in
        try await ImagePipeline.shared.remote(url, referer: referer)
    }
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var urlFocused: Bool
    #if os(macOS)
        @SceneStorage("capture.inspector") private var inspector = false
    #else
        @State private var inspector = false
        @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    private var canScan: Bool {
        store.isReady && !store.captureURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !store.isParsing
    }
    private var canSave: Bool {
        !store.kept.isEmpty && !store.hasDownload && store.isReady && !store.isParsing
    }

    var body: some View {
        VStack(spacing: 0) {
            addressBar
            Divider()
            if !store.isReady {
                WorkspaceLoadView(store: store)
            } else if let capture = store.capture {
                preview(capture)
            } else if store.isParsing {
                ProgressView("Finding images…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !store.captureFailures.isEmpty {
                ScrollView { scanFailures.padding(16) }
            } else {
                ContentUnavailableView {
                    Label("Start with a webpage", systemImage: "viewfinder")
                } description: {
                    Text("Preview the images, choose what to keep, and save an archive.")
                }
            }
        }
        .navigationTitle("Capture")
        .onAppear { urlFocused = store.isReady }
        .onChange(of: store.isReady) { _, ready in urlFocused = ready }
        .onChange(of: store.captureFocusRequest) { _, _ in urlFocused = true }
        #if os(macOS)
            .focusedSceneValue(
                \.captureActions,
                store.isReady
                    ? CaptureActions(
                        focusURL: { urlFocused = true }, toggleFilters: { inspector.toggle() }) : nil)
        #endif
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                selectionMenu
                Button("Filters", systemImage: "line.3.horizontal.decrease") { inspector.toggle() }
                    .disabled(!store.isReady)
                    .help(inspector ? "Hide image filters" : "Show image filters")
                    .accessibilityValue(inspector ? "Shown" : "Hidden")
                #if os(macOS)
                    saveButton.keyboardShortcut("s")
                #endif
            }
            #if os(iOS)
                ToolbarItemGroup(placement: .bottomBar) {
                    if store.capture != nil {
                        Text("\(store.kept.count) kept").font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        saveButton
                    }
                }
            #endif
        }
        .inspector(isPresented: $inspector) {
            inspectorContent
                .inspectorColumnWidth(min: 250, ideal: 280, max: 340)
        }
    }

    private var addressBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                addressField
                scanButton.fixedSize()
            }
            VStack(alignment: .trailing, spacing: 8) {
                addressField
                scanButton
            }
        }
        .padding(16)
    }

    private var addressField: some View {
        TextField("Website URL or URLs", text: $store.captureURL)
            .textFieldStyle(.roundedBorder)
            .frame(minWidth: 160)
            .accessibilityLabel("Page URL")
            .help("Separate multiple page URLs with spaces, commas, or new lines.")
            .focused($urlFocused)
            .disabled(!store.isReady)
            .onSubmit { if canScan { store.parse() } }
            #if os(iOS)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.go)
            #endif
    }

    private var scanButton: some View {
        Button(store.isParsing ? "Scanning…" : "Scan") { store.parse() }
            .buttonStyle(.borderedProminent).disabled(!canScan)
    }

    private var saveButton: some View {
        Button("Save \(store.kept.count) Images") { store.download() }
            .disabled(!canSave)
            .help(
                store.hasDownload ? "A download is already in progress" : "Save kept images as a ZIP archive")
    }

    private var selectionMenu: some View {
        Menu {
            Toggle("Hide Excluded Images", isOn: $store.hideExcluded)
            Divider()
            Button("Keep All Images", systemImage: "checkmark.circle") { store.keepAll(true) }
            Button("Exclude All Images", systemImage: "circle") { store.keepAll(false) }
            Divider()
            Button("Reapply Filters", systemImage: "arrow.counterclockwise") { store.reapplyFilters() }
                .disabled(store.overrides.isEmpty)
        } label: {
            Label("Image Actions", systemImage: "ellipsis.circle")
        }
        .disabled(store.capture?.images.isEmpty != false || store.isParsing)
        .help("Image visibility and bulk selection")
    }

    @ViewBuilder private var inspectorContent: some View {
        #if os(iOS)
            if sizeClass == .compact {
                NavigationStack {
                    CaptureInspector(store: store)
                        .navigationTitle("Filters")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { inspector = false }
                            }
                        }
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            } else {
                CaptureInspector(store: store)
            }
        #else
            CaptureInspector(store: store)
        #endif
    }

    @ViewBuilder private var scanFailures: some View {
        let failures = store.captureFailures
        let retryable = failures.filter { $0.url != nil }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(
                    failures.count == 1 ? "1 page failed" : "\(failures.count) pages failed",
                    systemImage: "exclamationmark.triangle"
                )
                .foregroundStyle(.secondary)
                Spacer()
                if retryable.count > 1 && !store.hasEditedAddresses {
                    Button("Retry All") { store.retryFailedPages() }
                }
            }
            if store.hasEditedAddresses {
                Text("Scan again to check the edited addresses.").foregroundStyle(.secondary)
            } else {
                ForEach(failures) { failure in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Page \(failure.id) · \(failure.url?.absoluteString ?? "Invalid URL")")
                                .lineLimit(1).truncationMode(.middle)
                            Text(failure.message).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let url = failure.url {
                            Button("Retry") { store.retryFailedPages(url) }
                                .accessibilityLabel("Retry page \(failure.id)")
                        } else {
                            Button("Edit") { urlFocused = true }
                        }
                    }
                }
            }
        }
        .font(.callout)
        .padding(12)
        .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 10))
        .disabled(store.isParsing)
    }

    private func preview(_ capture: CaptureResult) -> some View {
        let visible = capture.images.enumerated().filter { !store.hideExcluded || store.keep($0.element.url) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    CaptureTitle(store: store, suggested: capture.title)
                    Text(
                        "\(capture.sources.count) page\(capture.sources.count == 1 ? "" : "s") · "
                            + "\(capture.images.count) images · \(store.kept.count) kept"
                    )
                    .font(.subheadline).foregroundStyle(.secondary)
                    if store.isParsing {
                        ProgressView("Updating images…").controlSize(.small)
                    }
                    if store.hideExcluded && !visible.isEmpty {
                        Button("Show All Images", systemImage: "eye") { store.hideExcluded = false }
                            .buttonStyle(.borderless)
                    }
                }

                if !store.captureFailures.isEmpty {
                    scanFailures
                }

                if capture.images.isEmpty {
                    ContentUnavailableView(
                        "No images found", systemImage: "photo",
                        description: Text("This page may require JavaScript or a sign-in."))
                } else if visible.isEmpty {
                    ContentUnavailableView {
                        Label("No kept images", systemImage: "photo.on.rectangle")
                    } description: {
                        Text("Show all images to change your selection or adjust the filters.")
                    } actions: {
                        Button("Show All Images") { store.hideExcluded = false }
                    }
                } else {
                    LazyVGrid(
                        columns: [
                            GridItem(
                                .adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 260 : 140),
                                spacing: 8)
                        ],
                        spacing: 8
                    ) {
                        ForEach(visible, id: \.element.id) { index, image in
                            CaptureThumbnail(
                                url: image.url, referer: image.referer ?? capture.url, number: index + 1,
                                keep: Binding(
                                    get: { store.keep(image.url) },
                                    set: { store.overrides[image.url] = $0 }),
                                loadImage: loadImage
                            ) { store.metadata[image.url] = $0 }
                        }
                    }
                    // Re-parsing the same URL must report dimensions again, even with cached images.
                    .id(store.captureRevision)
                    .disabled(store.isParsing)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

private struct CaptureTitle: View {
    @Bindable var store: AppStore
    let suggested: String
    @State private var editing = false
    @State private var draft = ""

    var body: some View {
        HStack(spacing: 6) {
            Text(store.customCaptureTitle ?? suggested).font(.headline).lineLimit(2)
                .accessibilityAddTraits(.isHeader)
            Button("Edit Archive Title", systemImage: "pencil") {
                draft = store.customCaptureTitle ?? suggested
                editing = true
            }
            .labelStyle(.iconOnly).buttonStyle(.borderless)
            .help("Edit archive title before saving").disabled(store.isParsing)
        }
        .alert("Edit Archive Title", isPresented: $editing) {
            TextField("Title", text: $draft)
            Button("Cancel", role: .cancel) {}
            Button("Done") {
                let title = ArchiveTitle.normalized(draft)
                store.customCaptureTitle = title == suggested ? nil : title
            }
            .keyboardShortcut(.defaultAction)
            .disabled(ArchiveTitle.normalized(draft) == nil)
        }
    }
}
