import SwiftUI

struct SettingsView: View {
    @Bindable var store: AppStore

    var body: some View {
        Group {
            if !store.isReady {
                WorkspaceLoadView(store: store)
            } else {
                settings
            }
        }
        .navigationTitle("Settings")
        .task { await store.start() }
    }

    @ViewBuilder private var settings: some View {
        #if os(macOS)
            TabView {
                GeneralSettings(store: store).tabItem { Label("General", systemImage: "gearshape") }
                CaptureSettings(store: store).tabItem { Label("Capture", systemImage: "viewfinder") }
                LibrarySettings(store: store).tabItem { Label("Library", systemImage: "books.vertical") }
                UpdateSettings(store: store).tabItem {
                    Label("Updates", systemImage: "arrow.triangle.2.circlepath")
                }
            }
        #else
            Form {
                Section {
                    NavigationLink {
                        GeneralSettings(store: store)
                    } label: {
                        Label("General", systemImage: "gearshape")
                    }
                    NavigationLink {
                        CaptureSettings(store: store)
                    } label: {
                        Label("Capture", systemImage: "viewfinder")
                    }
                    NavigationLink {
                        LibrarySettings(store: store)
                    } label: {
                        Label("Library", systemImage: "books.vertical")
                    }
                } footer: {
                    Text("Settings belong to this native app. Your original library is not changed.")
                }
            }.formStyle(.grouped)
        #endif
    }
}

struct PreferencesSaveNotice: View {
    let store: AppStore
    var body: some View {
        if let error = store.preferencesError {
            VStack(alignment: .leading, spacing: 8) {
                Label("Settings Not Saved", systemImage: "exclamationmark.triangle").font(.headline)
                Text(error).font(.callout)
                Button("Retry Saving") { store.savePreferences() }
            }.padding().frame(maxWidth: .infinity, alignment: .leading).background(.bar)
        }
    }
}

#if os(iOS)
    struct SettingsSheet: View {
        let store: AppStore
        @Environment(\.dismiss) private var dismiss
        var body: some View {
            NavigationStack {
                SettingsView(store: store)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { dismiss() }
                        }
                    }
            }
        }
    }
#endif
