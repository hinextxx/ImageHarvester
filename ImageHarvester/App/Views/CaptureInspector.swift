import HarvesterCore
import SwiftUI

struct CaptureInspector: View {
    @Bindable var store: AppStore

    var body: some View {
        Form {
            Section {
                dimension("Width", value: $store.filter.minimumWidth)
                dimension("Height", value: $store.filter.minimumHeight)
            } header: {
                Text("Minimum dimensions")
            } footer: {
                Text("0 means no minimum. Dimensions are checked as previews load.")
            }
            Section("Image formats") {
                #if os(macOS)
                    VStack(alignment: .leading, spacing: 8) { formatOptions }
                        .padding(.vertical, 4)
                #else
                    formatOptions
                #endif
            }
            Section {
                Button("Reapply Filters") { store.reapplyFilters() }
                    .disabled(store.overrides.isEmpty)
                Button("Reset Filters") {
                    store.filter = ImageFilter()
                    store.reapplyFilters()
                }
            } footer: {
                Text(
                    "Filters set the defaults. Manual choices take priority. Reapply to clear those choices.")
            }
            Section {
                Text("These filters also apply to your next capture.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom, spacing: 0) { PreferencesSaveNotice(store: store) }
    }

    private var formatOptions: some View {
        ForEach(ImageFilter.formats, id: \.self) { format in
            Toggle(
                format,
                isOn: Binding(
                    get: { store.filter.formats.contains(format) },
                    set: { enabled in
                        if enabled {
                            store.filter.formats.insert(format)
                        } else {
                            store.filter.formats.remove(format)
                        }
                    })
            )
            #if os(macOS)
                .toggleStyle(.checkbox)
            #endif
        }
    }

    private func dimension(_ title: String, value: Binding<Int>) -> some View {
        HStack {
            TextField(
                title,
                value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = max(0, $0) }),
                format: .number.grouping(.never)
            )
            .accessibilityLabel("\(title) in pixels")
            #if os(iOS)
                .keyboardType(.numberPad)
            #endif
            Text("px").foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
    }
}
