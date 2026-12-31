import SwiftUI

/// An event in Calendar somebody wants to count down to.
struct CountdownWish: Equatable {
    var title: String
    var day: WallDay
    /// The countdown does not follow it, which matters only for a date that can change.
    var canMove = true
    var isRepeating = false
}

extension CountdownModel {
    /// What came of it, shown on the tile until somebody read it.
    struct Answer: Equatable {
        var item: CountdownItem
        var wish: CountdownWish
        var isNew: Bool
    }

    func answerTitle(_ answer: Answer) -> String {
        // One line on half a page, so what matters below it is never cut off.
        "\(answer.isNew ? "Counting" : "Already counting") down to \(NextEvent.short(answer.item.title, limit: answer.isNew ? 22 : 16))"
    }

    func answerText(_ answer: Answer) -> String {
        let date = answer.wish.day.text(today: today, locale: locale)
        let which = answer.wish.isRepeating ? "\(date), not the whole series." : "\(date)."
        let moves = answer.wish.canMove ? "If it moves, this date stays." : nil
        // Added for a visit, it would otherwise count where nobody looks.
        let place = preferences.values.inUse.contains(.countdown) ? nil : "To keep it in sight, add Countdowns to a page."
        return ([[which, moves].compactMap { $0 }.joined(separator: " "), place] as [String?]).compactMap { $0 }.joined(separator: "\n")
    }
}

struct CountdownAnswerView: View {
    let model: CountdownModel
    let answer: CountdownModel.Answer

    private var undo: (title: String, action: () -> Void)? { answer.isNew ? ("Undo", { model.undoAnswer() }) : nil }

    var body: some View {
        if let error = model.saveError {
            Notice(symbol: "exclamationmark.triangle.fill", title: "Could not save \(answer.item.title)", message: error,
                   actionTitle: "Try again", action: { model.save() }, other: undo)
        } else {
            Notice(symbol: ActivityID.countdown.symbol, title: model.answerTitle(answer), message: model.answerText(answer),
                   actionTitle: "Done", action: { model.closeAnswer() }, other: undo)
        }
    }
}
