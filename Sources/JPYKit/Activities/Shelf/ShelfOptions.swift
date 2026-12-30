/// What people can change about Shelf. Every value needs a default.
struct ShelfOptions: Codable, Equatable {
    /// Days until an item leaves by itself. 0 keeps it.
    var clearsAfterDays = 0
    var keepsAfterDragOut = true
    /// Opens the shelf as soon as a file is dragged anywhere. Off, because it is a lot when tidying in Finder.
    var opensOnDrag = false
    /// Extra places to drop, shown along the bottom.
    var dropActions: [ShelfDropAction] = ShelfDropAction.allCases
}

enum ShelfDropAction: String, Codable, CaseIterable, Identifiable {
    case airDrop, copyPath, zip

    var id: Self { self }

    var title: String {
        switch self {
        case .airDrop: "AirDrop"
        case .copyPath: "Copy path"
        case .zip: "Zip"
        }
    }

    var symbol: String {
        switch self {
        case .airDrop: "dot.radiowaves.up.forward"
        case .copyPath: "link"
        case .zip: "doc.zipper"
        }
    }
}
