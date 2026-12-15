import HarvesterCore
import SwiftUI

struct CaptureSettings: View {
    @Bindable var store: AppStore
    @State private var selector = ""
    @State private var validationError: String?
    @State private var filtersPresented = false
    private var changed: Bool {
        selector.trimmingCharacters(in: .whitespacesAndNewlines) != store.preferences.titleSelector
    }

    var body: some View {
        Form {
            Section {
                TextField("CSS selector", text: $selector, prompt: Text("e.g. h1 or #title"))
                    .autocorrectionDisabled()
                    .onSubmit(applySelector)
                    #if os(iOS)
                        .textInputAutocapitalization(.never).submitLabel(.done)
                    #endif
                if let validationError {
                    Label(validationError, systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ViewThatFits(in: .horizontal) {
                    HStack { selectorActions }
                    VStack(alignment: .leading, spacing: 12) { selectorActions }
                }
            } header: {
                Text("Page Titles")
            } footer: {
                Text(
                    "Leave blank to use the page title. If the selector matches nothing, the page title is used. Apply changes before your next scan; the current preview is not renamed."
                )
            }
            Section {
                Toggle(
                    "Use page title for ZIP filename",
                    isOn: Binding(
                        get: { store.preferences.useTitle },
                        set: {
                            store.preferences.useTitle = $0
                            store.savePreferences()
                        }
                    ))
            } header: {
                Text("Downloads")
            } footer: {
                Text(
                    "New downloads use these settings. A download already in progress keeps its original settings."
                )
            }
            Section {
                #if os(macOS)
                    Button("Image Filters…") { filtersPresented = true }
                #else
                    NavigationLink("Image Filters") {
                        CaptureInspector(store: store).navigationTitle("Image Filters")
                    }
                #endif
            } footer: {
                Text(
                    "Filters choose the default Keep state for this and future captures. Manual image selections take priority."
                )
            }
        }
        .formStyle(.grouped).navigationTitle("Capture")
        .safeAreaInset(edge: .bottom, spacing: 0) { PreferencesSaveNotice(store: store) }
        .onAppear {
            selector = store.preferences.titleSelector
            validateSelector()
        }
        .onChange(of: selector) { _, _ in validateSelector() }
        #if os(macOS)
            .sheet(isPresented: $filtersPresented) { SettingsFiltersSheet(store: store) }
        #endif
    }

    @ViewBuilder private var selectorActions: some View {
        Button("Apply Rule", action: applySelector)
            .disabled(!changed || validationError != nil)
        Button("Use Page Title") {
            selector = ""
            applySelector()
        }.disabled(selector.isEmpty && store.preferences.titleSelector.isEmpty)
    }

    private func validateSelector() {
        do {
            _ = try Preferences.validatedTitleSelector(selector)
            validationError = nil
        } catch {
            validationError = "Enter a valid CSS selector. The saved rule has not changed."
        }
    }

    private func applySelector() {
        do {
            let value = try Preferences.validatedTitleSelector(selector)
            validationError = nil
            guard value != store.preferences.titleSelector else { return }
            store.preferences.titleSelector = value
            selector = value
            store.savePreferences()
        } catch { validateSelector() }
    }
}

#if os(macOS)
    private struct SettingsFiltersSheet: View {
        let store: AppStore
        @Environment(\.dismiss) private var dismiss
        var body: some View {
            VStack(spacing: 0) {
                HStack {
                    Text("Image Filters").font(.headline)
                    Spacer()
                    Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                }.padding()
                Divider()
                CaptureInspector(store: store)
            }.frame(width: 380, height: 560)
        }
    }
#endif
