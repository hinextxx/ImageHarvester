import SwiftUI

struct WorkspaceLoadView: View {
    let store: AppStore

    var body: some View {
        if let error = store.startupError {
            ContentUnavailableView {
                Label("Could Not Open Library", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button("Try Again") { Task { await store.start() } }
            }
        } else {
            ProgressView("Opening library…").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
