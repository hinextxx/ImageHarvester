import Foundation

enum Workspace: String, CaseIterable, Identifiable {
    case library = "Library"
    case capture = "Capture"
    case downloads = "Downloads"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .library: "books.vertical"
        case .capture: "viewfinder"
        case .downloads: "arrow.down.circle"
        }
    }
}
