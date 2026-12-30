import SwiftUI

/// Asks first when the new choice would remove something, and changes at once when it would not.
struct ConfirmingPicker<Value: Hashable>: View {
    let title: String
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    /// How many things a choice would remove.
    let removals: (Value) -> Int
    /// Such as "older copies".
    let noun: (one: String, many: String)
    /// "Delete" when the thing itself is gone after it.
    var verb = "Remove"
    @State private var pending: Value?

    private var count: Int { pending.map(removals) ?? 0 }

    var body: some View {
        Picker(title, selection: Binding { selection } set: { choice in
            if removals(choice) > 0 { pending = choice } else { selection = choice }
        }) {
            ForEach(options, id: \.value) { Text($0.title).tag($0.value) }
        }
        .confirmationDialog("\(verb) \(count.formatted()) \(count == 1 ? noun.one : noun.many) now?",
                            isPresented: Binding { pending != nil } set: { if !$0 { pending = nil } }) {
            Button(verb, role: .destructive) { if let pending { selection = pending } }
        } message: { Text("You cannot undo this.") }
    }
}
