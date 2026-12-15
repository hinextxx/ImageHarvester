import HarvesterCore
import SwiftUI

struct ReaderPager: View {
    let location: ReaderLocation
    let enabled: Bool
    let previous: () -> Void
    let next: () -> Void
    @Binding var jumpPresented: Bool
    let jump: (Int) -> Void

    var body: some View {
        #if os(macOS)
            if #available(macOS 26, *) {
                // The toolbar supplies one native background for the whole pager.
                buttons
            } else {
                buttons.background(.background, in: Capsule())
                    .overlay { Capsule().strokeBorder(.quaternary) }
            }
        #else
            buttons.background(.background, in: Capsule())
                .overlay { Capsule().strokeBorder(.quaternary) }
        #endif
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            previousButton
            Divider().frame(height: 20).accessibilityHidden(true)
            nextButton
        }
        .padding(.horizontal, 4)
        .fixedSize()
        .accessibilityElement(children: .contain)
    }

    private var buttonSize: CGFloat {
        #if os(macOS)
            32
        #else
            44
        #endif
    }

    var previousButton: some View {
        Button(action: previous) {
            Label("Previous Page", systemImage: "chevron.left")
                .labelStyle(.iconOnly)
                .frame(width: buttonSize, height: buttonSize)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Previous Page")
        .buttonStyle(.plain)
        .disabled(!enabled || !location.canGoBack)
        .help("Previous page")
    }

    var nextButton: some View {
        Button(action: next) {
            Label("Next Page", systemImage: "chevron.right")
                .labelStyle(.iconOnly)
                .frame(width: buttonSize, height: buttonSize)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Next Page")
        .buttonStyle(.plain)
        .disabled(!enabled || !location.canGoForward)
        .help("Next page")
    }

    var pageButton: some View {
        Button {
            jumpPresented = true
        } label: {
            Text(location.label).monospacedDigit()
        }
        .accessibilityLabel("Go to Page").accessibilityValue(location.label)
        .help("Go to page")
        .disabled(!enabled)
        .popover(isPresented: $jumpPresented) {
            ReaderPageJump(location: location, jump: jump)
                .presentationCompactAdaptation(.sheet)
                .presentationDetents([.height(240)])
        }
    }
}

struct ReaderPageJump: View {
    let location: ReaderLocation
    let jump: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var number: String
    @FocusState private var focused: Bool
    private var index: Int? { Int(number).flatMap { location.index(forPageNumber: $0) } }

    init(location: ReaderLocation, jump: @escaping (Int) -> Void) {
        self.location = location
        self.jump = jump
        _number = State(initialValue: "\(min(max(0, location.page), max(0, location.count - 1)) + 1)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Go to Page").font(.headline)
            TextField("Page number", text: $number).textFieldStyle(.roundedBorder)
                .focused($focused).onSubmit(go)
                #if os(iOS)
                    .keyboardType(.numberPad)
                #endif
            Text("Enter a page from 1 to \(location.count).")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Go", action: go).buttonStyle(.borderedProminent).disabled(index == nil)
                    .keyboardShortcut(.defaultAction)
            }
        }.padding(20)
            #if os(macOS)
                .frame(width: 260)
            #endif
            .onAppear { focused = true }
    }

    private func go() {
        guard let index else { return }
        jump(index)
        dismiss()
    }
}

struct ReaderZoomMenu: View {
    @Binding var zoom: Double
    var body: some View {
        Menu {
            Button("Zoom In", systemImage: "plus.magnifyingglass") { zoom = min(4, zoom + 0.25) }
                .disabled(zoom >= 4)
            Button("Zoom Out", systemImage: "minus.magnifyingglass") { zoom = max(1, zoom - 0.25) }
                .disabled(zoom <= 1)
            Divider()
            Picker("Zoom", selection: $zoom) {
                Text("Fit to Window").tag(1.0)
                ForEach([1.5, 2.0, 3.0, 4.0], id: \.self) { scale in
                    Text("\(Int(scale * 100))%").tag(scale)
                }
            }.pickerStyle(.inline)
        } label: {
            Label(zoom <= 1.01 ? "Fit" : "\(Int(zoom * 100))%", systemImage: "magnifyingglass")
        }
        .help("Zoom (pinch to magnify)")
        .accessibilityLabel("Zoom").accessibilityValue("\(Int(zoom * 100)) percent")
    }
}

struct ReaderInspector: View {
    let item: HarvesterCore.LibraryItem
    let url: URL
    let location: ReaderLocation
    let zoom: Double
    let bookmarks: Set<Int>
    @Binding var presented: Bool

    var body: some View {
        #if os(iOS)
            NavigationStack {
                details.navigationTitle("Info").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { presented = false }
                        }
                    }
            }
        #else
            details
        #endif
    }

    private var details: some View {
        Form {
            Section("Archive") {
                Text(item.title).font(.headline).textSelection(.enabled)
                LabeledContent("Pages", value: "\(location.count)")
                LabeledContent("Position", value: location.label)
                LabeledContent("Layout", value: location.mode.rawValue)
                LabeledContent("Direction", value: location.direction.rawValue)
                LabeledContent("Zoom", value: "\(Int(zoom * 100))%")
                if !bookmarks.isEmpty {
                    LabeledContent(
                        "Bookmarks", value: bookmarks.sorted().map { "\($0 + 1)" }.joined(separator: ", "))
                }
            }
            Section {
                if let source = item.source { Link("Source Page", destination: source) }
                ShareLink(item: url, label: { Label("Export Archive", systemImage: "square.and.arrow.up") })
            }
        }.formStyle(.grouped)
    }
}
