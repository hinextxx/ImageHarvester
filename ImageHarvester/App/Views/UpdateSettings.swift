#if os(macOS)
    import SwiftUI

    struct UpdateSettings: View {
        let store: AppStore
        private var updates: SoftwareUpdates { store.updates }

        var body: some View {
            Form {
                Section("Software Update") {
                    LabeledContent("Installed version", value: GeneralSettings.version)
                    if updates.isAvailable {
                        LabeledContent(
                            "Last checked",
                            value: updates.lastChecked?.formatted(date: .abbreviated, time: .shortened)
                                ?? "Never")
                    }
                    HStack {
                        Link("Release Notes", destination: SoftwareUpdates.releases)
                        Spacer()
                        if updates.isAvailable && !updates.restartPending {
                            Button("Check Now", action: updates.check)
                                .disabled(!updates.canCheck)
                        }
                    }
                    if updates.restartPending {
                        PendingUpdateView(store: store)
                    }
                }
                if updates.isAvailable {
                    Section {
                        Toggle(
                            "Check for updates daily",
                            isOn: Binding(
                                get: { updates.checksDaily },
                                set: { updates.setDailyChecks($0) }))
                        Toggle(
                            "Download updates and install on quit",
                            isOn: Binding(
                                get: { updates.checksDaily && updates.downloadsAutomatically },
                                set: { updates.setAutomaticDownloads($0) })
                        )
                        .disabled(!updates.checksDaily)
                    } header: {
                        Text("Automatic Updates")
                    } footer: {
                        Text("Image Harvester checks GitHub for updates. Your library stays on this Mac.")
                    }
                } else {
                    Text("In-app updates are unavailable in this build. Download a release from GitHub.")
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped).navigationTitle("Updates")
        }
    }

    struct PendingUpdateView: View {
        let store: AppStore

        var body: some View {
            HStack {
                if store.updates.saveFailed {
                    Label("Couldn’t save the library. Try again.", systemImage: "exclamationmark.triangle")
                } else if store.isBusyForUpdate {
                    Text("Finish imports and downloads before restarting.")
                } else {
                    Text("An update is ready.")
                }
                Spacer()
                Button("Restart to Update", action: store.updates.restartIfIdle)
                    .disabled(store.isBusyForUpdate || store.updates.isPreparing)
            }
        }
    }
#endif
