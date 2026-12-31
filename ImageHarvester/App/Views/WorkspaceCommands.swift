#if os(macOS)
    import SwiftUI

    struct CaptureActions {
        let focusURL: () -> Void
        let toggleFilters: () -> Void
    }
    private struct CaptureActionsKey: FocusedValueKey { typealias Value = CaptureActions }
    extension FocusedValues {
        var captureActions: CaptureActions? {
            get { self[CaptureActionsKey.self] }
            set { self[CaptureActionsKey.self] = newValue }
        }
    }

    struct WorkspaceCommands: Commands {
        let store: AppStore
        @Environment(\.openWindow) private var openWindow
        @FocusedValue(\.captureActions) private var capture
        @FocusedValue(\.readerActions) private var reader

        var body: some Commands {
            CommandGroup(after: .appInfo) {
                if store.updates.restartPending {
                    Button("Restart to Update", action: store.updates.restartIfIdle)
                        .disabled(store.isBusyForUpdate || store.updates.isPreparing)
                } else if store.updates.isAvailable {
                    Button("Check for Updates…", action: store.updates.check)
                        .disabled(!store.updates.canCheck)
                }
            }
            CommandGroup(replacing: .newItem) {
                Button("New Capture") { navigate(.capture) }.keyboardShortcut("n")
                    .disabled(!store.isReady)
                Button("Import Archive…") {
                    navigate(.library)
                    store.importPresented = true
                }.keyboardShortcut("o").disabled(!store.isReady || store.isImporting)
            }
            CommandMenu("Navigate") {
                Button("Library") { navigate(.library) }.keyboardShortcut("1")
                Button("Capture") { navigate(.capture) }.keyboardShortcut("2")
                Button("Downloads") { navigate(.downloads) }.keyboardShortcut("3")
                Divider()
                Button(reader == nil ? "Focus Page URL" : "Go to Page…") {
                    if let reader { reader.jump() } else { capture?.focusURL() }
                }.keyboardShortcut("l")
                    .disabled(reader == nil ? capture == nil : reader?.ready != true)
                Button("Toggle Inspector") {
                    if let reader { reader.toggleInspector() } else { capture?.toggleFilters() }
                }.keyboardShortcut("i", modifiers: [.command, .option])
                    .disabled(reader == nil && capture == nil)
            }
        }

        private func navigate(_ workspace: Workspace) {
            store.readerItem = nil
            if workspace == .capture { store.showCapture() } else { store.workspace = workspace }
            openWindow(id: "main")
        }
    }
#endif
