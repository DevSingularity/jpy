import SwiftUI

/// Both days as bands. Yours takes free blocks, theirs moves the slider.
struct DayBands: View {
    static let bandHeight: CGFloat = 26

    let model: ClocksModel
    let plan: DayPlan
    let them: ClockPlace
    let rowHeight: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let scale = DayScale(window: plan.window, width: proxy.size.width)
            ZStack(alignment: .topLeading) {
                BandPair(plan: plan, scale: scale, zone: them.timeZone, blocks: blocks, format: model.format,
                         home: model.localTimeZone, rowHeight: rowHeight, needle: needleX(scale))
                needle(scale)
                VStack(spacing: 0) {
                    Color.clear.contentShape(.rect).gesture(drawing(scale))
                        .onContinuousHover { if case .active(let point) = $0 { model.pointAt(scale.date(point.x)) } }
                        .help("Drag to mark when you are free. Click a block to remove it.")
                    Color.clear.contentShape(.rect).gesture(DragGesture(minimumDistance: 0).onChanged { model.pick(scale.date($0.location.x)) })
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(plan.sentence(home: model.localTimeZone, format: model.format))
        .accessibilityAddTraits(.isStaticText)
        .accessibilityValue(blocks.isEmpty ? "Nothing marked as free" : "Free \(model.format.ranges(blocks, in: model.localTimeZone))")
    }

    private var blocks: [DateInterval] { model.free.blocks(in: plan.window) + (model.draft.map { [$0] } ?? []) }

    private func needle(_ scale: DayScale) -> some View {
        Rectangle()
            .fill(Theme.primary)
            .frame(width: 2, height: rowHeight * 2 + 6)
            .offset(x: needleX(scale), y: -6)
            .allowsHitTesting(false)
    }

    private func needleX(_ scale: DayScale) -> CGFloat { min(max(scale.x(model.targetDate) - 1, 3), scale.width - 5) }

    private func drawing(_ scale: DayScale) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                // A click may tremble by a point or two.
                guard model.draft != nil || abs(value.translation.width) > 3 else { return }
                model.drawFree(from: scale.date(value.startLocation.x), to: scale.date(value.location.x))
            }
            .onEnded { value in
                if model.draft == nil { model.removeFree(at: scale.date(value.startLocation.x)) } else { model.finishDrawing() }
            }
    }
}

/// Also drawn in the picture people share.
struct BandPair: View {
    let plan: DayPlan
    let scale: DayScale
    let zone: TimeZone
    let blocks: [DateInterval]
    let format: ClockFormat
    let home: TimeZone
    let rowHeight: CGFloat
    /// Where the line for the chosen moment stands, which the name of a day steps aside for.
    var needle: CGFloat?

    private var inset: CGFloat { (rowHeight - DayBands.bandHeight) / 2 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            band(plan.yours).offset(y: inset)
            band(plan.theirs).offset(y: rowHeight + inset)
            ForEach(plan.overlap, id: \.self) { overlap in
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Theme.violet.opacity(0.3))
                    .strokeBorder(Theme.violet, lineWidth: 1)
                    .frame(width: width(overlap), height: rowHeight + DayBands.bandHeight)
                    .offset(x: scale.x(overlap.start), y: inset)
            }
            ForEach(DayPlan.midnights(in: plan.window, zone: zone), id: \.self) { midnight in
                newDay(midnight).offset(x: scale.x(midnight), y: rowHeight + inset)
            }
            ForEach(blocks, id: \.self) { block in
                freeBlock(block, in: home).offset(x: scale.x(block.start), y: inset + 3)
                freeBlock(block, in: zone).offset(x: scale.x(block.start), y: rowHeight + inset + 3)
            }
        }
        .frame(width: scale.width, height: rowHeight * 2, alignment: .topLeading)
    }

    private func width(_ interval: DateInterval) -> CGFloat { max(scale.x(interval.end) - scale.x(interval.start), 2) }

    private func band(_ spans: [DaySpan]) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(spans, id: \.interval) { span in
                Rectangle().fill(fill(span.part)).frame(width: width(span.interval)).offset(x: scale.x(span.interval.start))
            }
        }
        .frame(width: scale.width, height: DayBands.bandHeight, alignment: .topLeading)
        .clipShape(.rect(cornerRadius: 7, style: .continuous))
    }

    private func fill(_ part: DayPart) -> Color {
        switch part {
        case .work: Theme.violet.opacity(0.5)
        case .awake: Theme.violet.opacity(0.2)
        case .night: Color.white.opacity(0.06)
        }
    }

    @ViewBuilder
    private func newDay(_ midnight: Date) -> some View {
        let start = scale.x(midnight), passed = (needle ?? -.infinity) - start
        let gap: CGFloat = -4..<32 ~= passed ? passed + 6 : 4
        HStack(spacing: gap) {
            Rectangle().fill(Theme.tertiary).frame(width: 1)
            if scale.width - start > 28 + gap {
                Text(format.weekday(midnight, in: zone)).font(.islandCaption).foregroundStyle(Theme.primary.opacity(0.8)).fixedSize()
            }
        }
        .frame(height: DayBands.bandHeight)
    }

    private func freeBlock(_ block: DateInterval, in zone: TimeZone) -> some View {
        let width = width(block)
        return RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(Theme.primary)
            .overlay {
                if width > 128 {
                    Text(format.range(block, in: zone)).font(.islandCaption).foregroundStyle(Color.black).fixedSize()
                }
            }
            .frame(width: max(width, 3), height: DayBands.bandHeight - 6)
    }
}
