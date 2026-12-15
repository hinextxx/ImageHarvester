import SwiftUI

struct LibrarySettings: View {
    let store: AppStore

    var body: some View {
        Form {
            Section("On This Device") {
                LabeledContent("Archives", value: "\(store.items.count)")
                LabeledContent("Download records", value: "\(store.downloads.count)")
                LabeledContent("Archive format", value: "ZIP / CBZ")
            }
            Section {
                Text(
                    "Imported archives are copied into this app's own library. Deleting a library item removes only that copy, never the imported original."
                )
                Text(
                    "Removing a download record does not remove its archive. Use Library to manage saved archives, or Export to share a copy."
                )
                if let root = store.root {
                    LabeledContent("Storage location") {
                        Text(root.path).textSelection(.enabled)
                            .lineLimit(3).truncationMode(.middle).help(root.path)
                    }
                }
            } header: {
                Text("Storage")
            } footer: {
                Text(
                    "Storage location is read-only. Import ZIP or CBZ files to add copies to this library; files outside the library are not changed."
                )
            }
        }.formStyle(.grouped).navigationTitle("Library")
            .safeAreaInset(edge: .bottom, spacing: 0) { PreferencesSaveNotice(store: store) }
    }
}
