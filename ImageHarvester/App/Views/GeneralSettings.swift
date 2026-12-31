import HarvesterCore
import SwiftUI

struct GeneralSettings: View {
    @Bindable var store: AppStore

    static var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "Preview"
        let build = info["CFBundleVersion"] as? String ?? "-"
        return "\(version) (\(build))"
    }

    var body: some View {
        Form {
            Section {
                Picker(
                    "Appearance",
                    selection: Binding(
                        get: { store.preferences.appearance },
                        set: {
                            store.preferences.appearance = $0
                            store.savePreferences()
                        }
                    )
                ) {
                    ForEach(AppAppearance.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                #if os(macOS)
                    .pickerStyle(.radioGroup)
                #endif
            } header: {
                Text("Appearance")
            } footer: {
                Text("System follows your device's appearance. A selection here affects this app only.")
            }
            Section {
                Toggle(
                    "Sync with iCloud",
                    isOn: Binding(
                        get: { store.preferences.sync.enabled },
                        set: {
                            store.preferences.sync.enabled = $0
                            store.savePreferences()
                        }))
                ForEach(SyncScope.allCases) { scope in
                    Toggle(
                        scope.title,
                        isOn: Binding(
                            get: { store.preferences.sync.scopes.contains(scope) },
                            set: { enabled in
                                if enabled {
                                    store.preferences.sync.scopes.insert(scope)
                                } else {
                                    store.preferences.sync.scopes.remove(scope)
                                }
                                store.savePreferences()
                            })
                    )
                    .disabled(!store.preferences.sync.enabled)
                    .help(scope.detail)
                }
            } header: {
                Text("iCloud Sync")
            } footer: {
                Text(
                    "Choose which records and ZIP/CBZ files this app may sync. Sync stays off until an iCloud container is configured."
                )
            }
            Section("About") {
                LabeledContent("Image Harvester", value: "Native Preview")
                LabeledContent("Version", value: Self.version)
                Text("Built with SwiftUI. ZIP handling uses ZIPFoundation; page parsing uses SwiftSoup.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped).navigationTitle("General")
            .safeAreaInset(edge: .bottom, spacing: 0) { PreferencesSaveNotice(store: store) }
    }
}
