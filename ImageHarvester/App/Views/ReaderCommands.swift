#if os(macOS)
    import HarvesterCore
    import SwiftUI

    struct ReaderActions {
        let location: ReaderLocation
        let ready: Bool
        let zoom: Double
        let previous: () -> Void
        let next: () -> Void
        let jump: () -> Void
        let setZoom: (Double) -> Void
        let toggleInspector: () -> Void
        let goBack: (() -> Void)?
    }

    private struct ReaderActionsKey: FocusedValueKey { typealias Value = ReaderActions }
    extension FocusedValues {
        var readerActions: ReaderActions? {
            get { self[ReaderActionsKey.self] }
            set { self[ReaderActionsKey.self] = newValue }
        }
    }

    struct ReaderCommands: Commands {
        @FocusedValue(\.readerActions) private var reader
        var body: some Commands {
            CommandMenu("Reading") {
                Button("Back to Collection") { reader?.goBack?() }.keyboardShortcut("[")
                    .disabled(reader?.goBack == nil)
                Divider()
                Button("Previous Page") { reader?.previous() }.keyboardShortcut(.leftArrow)
                    .disabled(reader?.ready != true || reader?.location.canGoBack != true)
                Button("Next Page") { reader?.next() }.keyboardShortcut(.rightArrow)
                    .disabled(reader?.ready != true || reader?.location.canGoForward != true)
                Button("Go to Page…") { reader?.jump() }
                    .disabled(reader?.ready != true)
                Divider()
                Button("Fit to Window") { reader?.setZoom(1) }.keyboardShortcut("0")
                    .disabled(reader == nil)
                Button("Zoom In") { reader?.setZoom(min(4, (reader?.zoom ?? 1) + 0.25)) }
                    .keyboardShortcut("+").disabled((reader?.zoom ?? 4) >= 4)
                Button("Zoom Out") { reader?.setZoom(max(1, (reader?.zoom ?? 1) - 0.25)) }
                    .keyboardShortcut("-").disabled((reader?.zoom ?? 1) <= 1)
                Divider()
                Button("Toggle Inspector") { reader?.toggleInspector() }
                    .disabled(reader == nil)
            }
        }
    }
#endif
