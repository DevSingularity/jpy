import Foundation

enum CaptureAction: String, Codable, CodingKeyRepresentable, CaseIterable, Identifiable {
    case text, code, area, window, screen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .text: "Grab text"
        case .code: "Read a code"
        case .area: "Capture an area"
        case .window: "Capture a window"
        case .screen: "Capture the screen"
        }
    }

    var shortTitle: String {
        switch self {
        case .text: "Text"
        case .code: "Code"
        case .area: "Area"
        case .window: "Window"
        case .screen: "Screen"
        }
    }

    var symbol: String {
        switch self {
        case .text: "text.viewfinder"
        case .code: "qrcode.viewfinder"
        case .area: "rectangle.dashed"
        case .window: "macwindow"
        case .screen: "display"
        }
    }

    var summary: String {
        switch self {
        case .text: "Select text in a picture, a video or a slide. It lands on your clipboard."
        case .code: "Select a QR or bar code to see what it says."
        case .area: "Select part of the screen. Space switches to a window."
        case .window: "Click the window you want."
        case .screen: "Takes the display your pointer is on."
        }
    }

    /// Words that find it in Search.
    var keywords: [String] {
        switch self {
        case .text: ["ocr", "copy text", "recognise text", "recognize text"]
        case .code: ["qr", "barcode", "scan"]
        case .area: ["screenshot", "selection"]
        case .window: ["screenshot window"]
        case .screen: ["screenshot screen", "full screen"]
        }
    }

    var isPicture: Bool { self != .text && self != .code }
}
