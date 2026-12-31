#if os(macOS)
    import AppKit
    import HarvesterCore
    import SwiftUI

    // LazyVGrid has no native desktop collection selection. AppKit owns input and
    // reuse here; SwiftUI owns the selected IDs, actions, toolbar and cover content.
    struct MacLibraryGrid: NSViewRepresentable {
        let items: [HarvesterCore.LibraryItem]
        let root: URL
        let coverSize: LibraryCoverSize
        @Binding var selection: Set<UUID>
        let loadImage: LibraryCoverLoader
        let open: (HarvesterCore.LibraryItem) -> Void
        let favorite: ([HarvesterCore.LibraryItem]) -> Void
        let rename: (HarvesterCore.LibraryItem) -> Void
        let markRead: (Bool, [HarvesterCore.LibraryItem]) -> Void
        let delete: ([HarvesterCore.LibraryItem]) -> Void

        func makeCoordinator() -> Coordinator { Coordinator(self) }

        func makeNSView(context: Context) -> NSScrollView {
            let scroll = NSScrollView()
            scroll.hasVerticalScroller = true
            scroll.drawsBackground = false
            let collection = LibraryCollectionView()
            collection.frame = scroll.bounds
            collection.autoresizingMask = [.width]
            let layout = NSCollectionViewFlowLayout()
            layout.minimumInteritemSpacing = 20
            layout.minimumLineSpacing = 20
            layout.sectionInset = NSEdgeInsets(top: 20, left: 20, bottom: 24, right: 20)
            collection.collectionViewLayout = layout
            collection.backgroundColors = [.clear]
            collection.isSelectable = true
            collection.allowsMultipleSelection = true
            collection.allowsEmptySelection = true
            collection.register(LibraryCollectionItem.self, forItemWithIdentifier: .libraryCover)
            collection.dataSource = context.coordinator
            collection.delegate = context.coordinator
            collection.bridge = context.coordinator
            scroll.documentView = collection
            context.coordinator.collection = collection
            return scroll
        }

        func updateNSView(_ scroll: NSScrollView, context: Context) {
            guard let collection = context.coordinator.collection else { return }
            let coordinator = context.coordinator
            let previous = coordinator.parent
            let changed = previous.items.map(\.id) != items.map(\.id) || previous.root != root
            coordinator.parent = self
            if previous.root != root {
                coordinator.aspectRatios = [:]
            } else if changed {
                let ids = Set(items.map(\.id))
                coordinator.aspectRatios = coordinator.aspectRatios.filter { id, _ in
                    ids.contains(id)
                }
            }
            coordinator.updating = true
            defer { coordinator.updating = false }
            if changed || previous.coverSize != coverSize {
                collection.collectionViewLayout?.invalidateLayout()
            }
            if changed || !coordinator.loaded {
                coordinator.loaded = true
                collection.reloadData()
            } else if previous.items != items {
                // Favorite/progress edits should not recreate every visible cover
                // or reopen their ZIPs. Only reconfigure changed visible cells.
                for path in collection.indexPathsForVisibleItems() {
                    guard items.indices.contains(path.item), previous.items[path.item] != items[path.item],
                        let cell = collection.item(at: path) as? LibraryCollectionItem
                    else { continue }
                    let item = items[path.item]
                    cell.configure(
                        item, url: root.appendingPathComponent(item.filename), loader: loadImage,
                        aspectRatioChanged: { [weak coordinator] ratio in
                            coordinator?.updateAspectRatio(ratio, for: item.id)
                        })
                }
            }
            let paths = Set(
                items.indices.filter { selection.contains(items[$0].id) }
                    .map { IndexPath(item: $0, section: 0) })
            if collection.selectionIndexPaths != paths { collection.selectionIndexPaths = paths }
        }

        static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
            coordinator.selectionTask?.cancel()
            coordinator.collection?.delegate = nil
            coordinator.collection?.dataSource = nil
            coordinator.collection?.bridge = nil
        }

        @MainActor
        final class Coordinator: NSObject, NSCollectionViewDataSource,
            NSCollectionViewDelegateFlowLayout
        {
            var parent: MacLibraryGrid
            weak var collection: LibraryCollectionView?
            var updating = false
            var loaded = false
            var selectionTask: Task<Void, Never>?
            var aspectRatios: [UUID: CGFloat] = [:]

            init(_ parent: MacLibraryGrid) { self.parent = parent }

            func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int)
                -> Int
            {
                parent.items.count
            }

            func collectionView(
                _ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath
            ) -> NSCollectionViewItem {
                let cell = collectionView.makeItem(withIdentifier: .libraryCover, for: indexPath)
                if let cell = cell as? LibraryCollectionItem {
                    let item = parent.items[indexPath.item]
                    cell.configure(
                        item, url: parent.root.appendingPathComponent(item.filename),
                        loader: parent.loadImage,
                        aspectRatioChanged: { [weak self] ratio in
                            self?.updateAspectRatio(ratio, for: item.id)
                        })
                }
                return cell
            }

            func updateAspectRatio(_ ratio: CGFloat, for id: UUID) {
                guard ratio.isFinite, ratio > 0,
                    parent.items.contains(where: { $0.id == id })
                else { return }
                guard abs((aspectRatios[id] ?? 0) - ratio) > 0.001 else { return }
                aspectRatios[id] = ratio
                collection?.collectionViewLayout?.invalidateLayout()
            }

            func collectionView(
                _ collectionView: NSCollectionView, layout: NSCollectionViewLayout,
                sizeForItemAt indexPath: IndexPath
            ) -> NSSize {
                let availableWidth = max(1, collectionView.bounds.width - 40)
                let width = min(parent.coverSize.width, availableWidth)
                let columns = max(1, Int((availableWidth + 20) / (width + 20)))
                let start = indexPath.item / columns * columns
                let end = min(start + columns, parent.items.count)
                // A shelf is only as tall as its tallest cover. Every cell in
                // that row shares a bottom edge, including its reserved title.
                let ratio = parent.items[start..<end].map { aspectRatios[$0.id] ?? 0.8 }.min() ?? 0.8
                return NSSize(width: width, height: ceil(width / ratio) + 60)
            }

            func collectionView(
                _ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>
            ) {
                scheduleSelection()
            }

            func collectionView(
                _ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>
            ) {
                scheduleSelection()
            }

            var selectedItems: [HarvesterCore.LibraryItem] {
                let paths = collection?.selectionIndexPaths ?? []
                return paths.sorted().compactMap {
                    parent.items.indices.contains($0.item) ? parent.items[$0.item] : nil
                }
            }

            func scheduleSelection() {
                guard !updating else { return }
                selectionTask?.cancel()
                selectionTask = Task { @MainActor [weak self] in
                    await Task.yield()
                    guard !Task.isCancelled, let self else { return }
                    let ids = Set(selectedItems.map(\.id))
                    if parent.selection != ids { parent.selection = ids }
                }
            }

            func openSelection() {
                if selectedItems.count == 1, let item = selectedItems.first { parent.open(item) }
            }

            func contextMenu() -> NSMenu? {
                let items = selectedItems
                guard !items.isEmpty else { return nil }
                let menu = NSMenu()
                if items.count == 1 {
                    add("Read", action: #selector(read), items: items, to: menu)
                    add("Rename…", action: #selector(rename), items: items, to: menu)
                }
                if items.contains(where: { $0.readingStatus != .read }) {
                    add("Mark as Read", action: #selector(markRead), items: items, to: menu)
                }
                if items.contains(where: { $0.readingStatus != .unread }) {
                    add("Mark as Unread", action: #selector(markUnread), items: items, to: menu)
                }
                add(
                    items.allSatisfy(\.favorite) ? "Remove from Favorites" : "Add to Favorites",
                    action: #selector(favoriteItems), items: items, to: menu)
                menu.addItem(.separator())
                add("Delete from Library…", action: #selector(deleteItems), items: items, to: menu)
                return menu
            }

            private func add(
                _ title: String, action: Selector, items: [HarvesterCore.LibraryItem], to menu: NSMenu
            ) {
                let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
                item.target = self
                item.representedObject = items
                menu.addItem(item)
            }

            @objc private func read(_ sender: NSMenuItem) {
                if let item = (sender.representedObject as? [HarvesterCore.LibraryItem])?.first {
                    parent.open(item)
                }
            }

            @objc private func rename(_ sender: NSMenuItem) {
                if let item = (sender.representedObject as? [HarvesterCore.LibraryItem])?.first {
                    parent.rename(item)
                }
            }

            @objc private func markRead(_ sender: NSMenuItem) {
                if let items = sender.representedObject as? [HarvesterCore.LibraryItem] {
                    parent.markRead(true, items)
                }
            }

            @objc private func markUnread(_ sender: NSMenuItem) {
                if let items = sender.representedObject as? [HarvesterCore.LibraryItem] {
                    parent.markRead(false, items)
                }
            }

            @objc private func favoriteItems(_ sender: NSMenuItem) {
                if let items = sender.representedObject as? [HarvesterCore.LibraryItem] {
                    parent.favorite(items)
                }
            }

            @objc private func deleteItems(_ sender: NSMenuItem) {
                if let items = sender.representedObject as? [HarvesterCore.LibraryItem] {
                    parent.delete(items)
                }
            }
        }
    }

    extension NSUserInterfaceItemIdentifier {
        fileprivate static let libraryCover = NSUserInterfaceItemIdentifier("LibraryCover")
    }

    final class LibraryCollectionView: NSCollectionView {
        weak var bridge: MacLibraryGrid.Coordinator?

        override func mouseDown(with event: NSEvent) {
            let path = indexPathForItem(at: convert(event.locationInWindow, from: nil))
            super.mouseDown(with: event)
            if event.clickCount == 2, let path, let bridge, bridge.parent.items.indices.contains(path.item) {
                bridge.parent.open(bridge.parent.items[path.item])
            }
        }

        override func keyDown(with event: NSEvent) {
            let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
            if modifiers.isEmpty, event.keyCode == 36 {
                if let bridge, bridge.selectedItems.count == 1, let item = bridge.selectedItems.first {
                    bridge.parent.rename(item)
                }
            } else if (modifiers.isEmpty && event.keyCode == 76)
                || (modifiers == .command && event.keyCode == 125)
            {
                bridge?.openSelection()
            } else if modifiers.isEmpty, event.keyCode == 51 || event.keyCode == 117 {
                if let bridge, !bridge.selectedItems.isEmpty { bridge.parent.delete(bridge.selectedItems) }
            } else {
                super.keyDown(with: event)
            }
        }

        override func selectAll(_ sender: Any?) {
            super.selectAll(sender)
            bridge?.scheduleSelection()
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            guard let path = indexPathForItem(at: convert(event.locationInWindow, from: nil)) else {
                return nil
            }
            window?.makeFirstResponder(self)
            if !selectionIndexPaths.contains(path) { selectionIndexPaths = [path] }
            bridge?.scheduleSelection()
            return bridge?.contextMenu()
        }
    }

    private final class LibraryCollectionItem: NSCollectionViewItem {
        private var cover: LibraryCover?
        private var host: CoverHostingView?

        override func loadView() { view = NSView() }

        func configure(
            _ item: HarvesterCore.LibraryItem, url: URL, loader: @escaping LibraryCoverLoader,
            aspectRatioChanged: @escaping (CGFloat) -> Void
        ) {
            cover = LibraryCover(
                item: item, url: url, selected: isSelected, loadImage: loader,
                aspectRatioChanged: aspectRatioChanged)
            refresh()
        }

        override var isSelected: Bool { didSet { refresh() } }

        private func refresh() {
            guard var cover else { return }
            cover.selected = isSelected
            if let host {
                host.rootView = cover
            } else {
                let host = CoverHostingView(rootView: cover)
                // The flow layout supplies the cell size, not the hosting view's
                // unconstrained intrinsic size (which can collapse the image).
                host.sizingOptions = []
                host.translatesAutoresizingMaskIntoConstraints = false
                view.addSubview(host)
                NSLayoutConstraint.activate([
                    host.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                    host.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                    host.topAnchor.constraint(equalTo: view.topAnchor),
                    host.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                ])
                self.host = host
            }
        }
    }

    private final class CoverHostingView: NSHostingView<LibraryCover> {
        // Covers are presentation-only; collection view handles selection/focus.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
#endif
