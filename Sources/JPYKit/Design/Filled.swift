import SwiftUI

extension View {
    /// Takes all the room it is given. Stacks around it then need not measure the content, which matters where every key must fit in a frame.
    func filled(alignment: Alignment = .center) -> some View { Color.clear.overlay(alignment: alignment) { self } }
}
