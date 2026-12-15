#if DEBUG
    import SwiftUI

    @MainActor private enum SettingsPreview {
        static func store(failedSave: Bool = false) -> AppStore {
            let store = AppStore()
            store.isReady = true
            if failedSave {
                store.preferencesError = "The storage volume is unavailable. Changes are not saved yet."
            }
            return store
        }
    }

    #Preview("Settings - General") {
        GeneralSettings(store: SettingsPreview.store())
    }

    #Preview("Settings - Capture") {
        NavigationStack { CaptureSettings(store: SettingsPreview.store()) }
    }

    #Preview("Settings - Library") {
        LibrarySettings(store: SettingsPreview.store())
    }

    #Preview("Settings - Save Failure") {
        SettingsView(store: SettingsPreview.store(failedSave: true))
    }

    #Preview("Settings - Larger Text") {
        NavigationStack { CaptureSettings(store: SettingsPreview.store()) }
            .environment(\.dynamicTypeSize, .accessibility3)
    }
#endif
