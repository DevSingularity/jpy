import SwiftUI

/// The notch, closed and open, as a picture to arrange. Everything waits in the tray below.
struct PagesView: View {
    @Bindable var preferences: Preferences
    let navigation: SettingsNavigation
    @State var dragged: BoardItem?
    @State private var target: BoardSpot?
    @State private var pointed: ActivityID?
    /// The same for every card. Tells the left half from the right one while dragging.
    @State private var cardWidth: CGFloat = 200

    private var values: PreferenceValues { preferences.values }

    var body: some View {
        // Takes the height it gets. A narrow guess would stack the tray up and push the window apart.
        GeometryReader { _ in
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        part("While closed", note: "Beside the camera, in the bubble, and next in line. A running timer, a coming event or keep awake goes first.") {
                            closed
                        }
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Leave room for menu bar icons")
                                Text("Only the first one shows, left of the camera.").font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("Leave room for menu bar icons", isOn: $preferences.values.keepsRightSideFree).labelsHidden().toggleStyle(.switch).controlSize(.small)
                        }
                        part("While open", note: "Swipe sideways to change pages. Up to \(PreferenceValues.pageLimit) pages, and \(PreferenceValues.headerLimit) components in the header above them.") {
                            open
                        }
                    }
                    .padding(20)
                }
                tray
            }
        }
    }

    private func part(_ title: String, note: LocalizedStringKey, @ViewBuilder picture: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            picture()
                .appearance(values.appearanceOptions, hasCamera: false)
                .environment(\.colorScheme, .dark)
                .frame(maxWidth: .infinity)
                .background(alignment: .top) {
                    LinearGradient(colors: [Theme.blue.opacity(0.35), Theme.violet.opacity(0.25)], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                .clipShape(.rect(cornerRadius: 12, style: .continuous))
            SectionNote(note)
        }
    }

    // MARK: Closed

    private var closed: some View {
        HStack(alignment: .top, spacing: 6) {
            Color.clear.frame(width: 70, height: 1)
            closedPlace(0) { activity in
                let item = Showroom.compact(activity)
                HStack(spacing: 0) {
                    glyph(activity, item).frame(width: 34)
                    Spacer(minLength: 90)
                    Text(values.keepsRightSideFree ? "" : item?.text ?? "").font(.islandTitle).foregroundStyle(item?.tint ?? Theme.primary).environment(\.component, activity).lineLimit(1).padding(.trailing, 10)
                }
            }
            .environment(\.palette, values.appearanceOptions.closedPalette)
            .frame(width: 200, height: 32)
            .background(Theme.ink, in: UnevenRoundedRectangle(bottomLeadingRadius: 11, bottomTrailingRadius: 11, style: .continuous))
            closedPlace(1) { glyph($0, Showroom.compact($0)) }.environment(\.palette, values.appearanceOptions.closedPalette).frame(width: 32, height: 32).background(Theme.ink, in: .circle).opacity(others)
            closedPlace(2) { glyph($0, Showroom.compact($0)) }.environment(\.palette, values.appearanceOptions.closedPalette).frame(width: 32, height: 32).background(Theme.ink.opacity(0.45), in: .circle).opacity(others)
        }
        .padding(.bottom, 18)
    }

    /// They wait while the right side stays free.
    private var others: Double { values.keepsRightSideFree ? 0.35 : 1 }

    private func closedPlace(_ index: Int, @ViewBuilder picture: @escaping (ActivityID) -> some View) -> some View {
        place(.closed(index), name: ["Beside the camera", "In the bubble", "Next in line"][index], radius: index == 0 ? 11 : 16, picture: picture)
    }

    @ViewBuilder
    private func glyph(_ activity: ActivityID, _ item: CompactItem?) -> some View {
        if let item, item.leading == nil {
            CompactGlyph(item: item)
        } else {
            Image(systemName: activity.symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(activity.tint)
        }
    }

    /// One small place that holds a component or waits for one.
    private func place(_ spot: BoardSpot, name: String, radius: CGFloat, @ViewBuilder picture: @escaping (ActivityID) -> some View) -> some View {
        let activity = values.activity(at: spot)
        return BoardCell(label: "\(name), \(activity?.title ?? "empty")", item: activity.map { .component($0, from: spot) }, radius: radius,
                         choices: { choices(at: spot) }, pickUp: { dragged = $0 }, remove: activity.map { activity in { drop(.component(activity, from: spot), at: .tray) } }) {
            Group {
                if let activity { picture(activity) } else {
                    Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay { landing(spot, radius: radius) }
        .onDrop(of: [BoardDrag.type], delegate: delegate { _ in spot })
    }

    // MARK: Open

    private var open: some View {
        VStack(spacing: 10) {
            header
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10, alignment: .top)], spacing: 10) {
                ForEach(Array(values.pages.enumerated()), id: \.element.id) { index, page in card(page, number: index + 1) }
                if values.pages.count < PreferenceValues.pageLimit { newPage }
            }
        }
        .padding(12)
        .background(Theme.ink, in: UnevenRoundedRectangle(bottomLeadingRadius: 26, bottomTrailingRadius: 26, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                ForEach(values.pages) { page in
                    Circle().fill(page.id == values.pages.first?.id ? Theme.primary : Theme.tertiary).frame(width: 6, height: 6)
                }
            }
            .padding(.leading, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
            HStack(spacing: 3) {
                ForEach(0..<PreferenceValues.headerLimit, id: \.self) { index in
                    place(.header(index), name: "Header, place \(index + 1)", radius: 9) {
                        Image(systemName: $0.symbol).symbolRenderingMode(.monochrome).font(.system(size: 13, weight: .semibold)).foregroundStyle($0.tint)
                    }
                    .frame(width: 28, height: 28)
                    .background(Theme.raised, in: .rect(cornerRadius: 9, style: .continuous))
                }
                Image(systemName: "gearshape.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.tertiary).frame(width: 28, height: 28).accessibilityHidden(true)
            }
        }
    }

    private func card(_ page: Page, number: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            BoardCell(label: "Page \(number), \(name(page))", item: .page(page.id), radius: 6, choices: { choices(for: page) }, pickUp: { dragged = $0 },
                      remove: values.pages.count > 1 ? { drop(.page(page.id), at: .tray) } : nil) {
                HStack(spacing: 5) {
                    Image(systemName: "line.3.horizontal").foregroundStyle(Theme.tertiary)
                    Text("Page \(number)")
                    Spacer(minLength: 0)
                    Image(systemName: "ellipsis").foregroundStyle(Theme.secondary)
                }
                .font(.islandCaption)
                .foregroundStyle(Theme.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
            }
            HStack(alignment: .top, spacing: 6) {
                tile(page, .left, number)
                if page.right != nil { tile(page, .right, number) }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { cardWidth = $0 }
            .overlay(alignment: isAimed(page, .right) ? .trailing : .leading) { cardLanding(page) }
            .contentShape(.rect)
            .onDrop(of: [BoardDrag.type], delegate: delegate { .half(page.id, $0.x < cardWidth / 2 ? .left : .right) })
        }
        .padding(6)
        .background(Theme.raised, in: .rect(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func tile(_ page: Page, _ side: PageSide, _ number: Int) -> some View {
        let activity = side == .left ? page.left : page.right ?? page.left
        let isWhole = page.right == nil
        let spot = BoardSpot.half(page.id, side)
        return BoardCell(label: "\(activity.title), \(isWhole ? "whole" : side == .left ? "left half of" : "right half of") page \(number)", item: .component(activity, from: spot), radius: 9,
                         choices: { choices(at: spot) }, pickUp: { dragged = $0 }, remove: { drop(.component(activity, from: spot), at: .tray) }) {
            VStack(spacing: 5) {
                ComponentPicture(activity: activity, size: isWhole ? .full : .half, appearance: values.appearanceOptions).frame(maxWidth: .infinity).frame(height: 56)
                HStack(spacing: 4) {
                    Image(systemName: activity.symbol).symbolRenderingMode(.monochrome).foregroundStyle(activity.tint)
                    Text(activity.title).lineLimit(1).minimumScaleFactor(0.9)
                }
                .font(.islandCaption)
                .foregroundStyle(Theme.primary)
            }
            .padding(5)
            .frame(maxWidth: .infinity)
            .background(Theme.ink, in: .rect(cornerRadius: 9, style: .continuous))
        }
    }

    private var newPage: some View {
        BoardCell(label: "New page", radius: 14, choices: { choices(at: .newPage) }, pickUp: { _ in }) {
            VStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 15, weight: .semibold))
                Text("New page").font(.islandCaption)
            }
            .foregroundStyle(Theme.secondary)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 122)
            .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.track, style: StrokeStyle(lineWidth: 1, dash: [5, 4])) }
        }
        .overlay { landing(.newPage, radius: 14) }
        .onDrop(of: [BoardDrag.type], delegate: delegate { _ in .newPage })
    }

    // MARK: Tray

    /// Symbols without names, so all of them fit and the picture keeps the window.
    private var tray: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(pointed?.title ?? "Components").font(.headline).accessibilityLabel("Components").accessibilityAddTraits(.isHeader)
                Text(pointed.map { values.inUse.contains($0) ? "In use" : "Not in use" } ?? "Drag one into the picture, or click it.")
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            ChipFlow(spacing: 4) {
                ForEach(ActivityID.library) { chip($0) }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary)
        .overlay(alignment: .top) { Divider() }
        .overlay { landing(.tray, radius: 0) }
        .onDrop(of: [BoardDrag.type], delegate: delegate { _ in .tray })
    }

    private func chip(_ activity: ActivityID) -> some View {
        let isUsed = values.inUse.contains(activity)
        return BoardCell(label: "\(activity.title), \(isUsed ? "in use" : "not in use")", item: .component(activity, from: .tray), radius: 7,
                         choices: { choices(forChip: activity) }, pickUp: { dragged = $0 },
                         onPoint: { if $0 { pointed = activity } else if pointed == activity { pointed = nil } }) {
            SettingsIcon(.component(activity), size: 24)
                .overlay(alignment: .bottomTrailing) {
                    if isUsed {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 11, weight: .bold)).symbolRenderingMode(.palette).foregroundStyle(.white, .black).offset(x: 3, y: 3)
                    }
                }
        }
    }

    // MARK: Dropping

    private func delegate(_ spot: @escaping (CGPoint) -> BoardSpot) -> BoardDrop {
        BoardDrop(item: dragged, target: $target, accepts: values.accepts, drop: { drop($0, at: $1); dragged = nil }, spot: spot)
    }

    private func landing(_ spot: BoardSpot, radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color.accentColor.opacity(0.3))
            .strokeBorder(Color.accentColor, lineWidth: 2)
            .opacity(target == spot ? 1 : 0)
            .allowsHitTesting(false)
    }

    private func isAimed(_ page: Page, _ side: PageSide) -> Bool { target == .half(page.id, side) }

    /// Half the card for a component, all of it for a page that moves here.
    @ViewBuilder
    private func cardLanding(_ page: Page) -> some View {
        let isPage = if case .page = dragged { true } else { false }
        let side: PageSide = isAimed(page, .right) ? .right : .left
        landing(.half(page.id, side), radius: 9).frame(width: isPage ? cardWidth : (cardWidth - 6) / 2)
    }

    private func drop(_ item: BoardItem, at spot: BoardSpot) {
        change(message(item, at: spot)) { $0.drop(item, at: spot) }
    }

    private func change(_ message: String, _ body: (inout PreferenceValues) -> Void) {
        navigation.perform(message, on: preferences, touching: SetupFile.arrangement.contains, body)
    }

    private func message(_ item: BoardItem, at spot: BoardSpot) -> String {
        switch (item, spot) {
        case (.page, .tray): return "The page is removed."
        case (.page, _): return "The page is moved."
        case (.component(let activity, let origin), _):
            switch spot {
            case .half(let id, _): return "\(activity.title) is on page \(number(id))."
            case .newPage: return "\(activity.title) has a new page."
            case .header: return "\(activity.title) is in the header."
            case .closed: return "\(activity.title) shows while closed."
            case .tray:
                return switch origin {
                case .header: "\(activity.title) is out of the header."
                case .closed: "\(activity.title) no longer shows while closed."
                default: "\(activity.title) is off its page."
                }
            }
        }
    }

    private func number(_ id: Page.ID) -> Int { (values.pages.firstIndex { $0.id == id } ?? 0) + 1 }
    private func name(_ page: Page) -> String { [page.left, page.right].compactMap { $0?.title }.formatted(.list(type: .and)) }

    // MARK: Menus

    private func fillings(_ spot: BoardSpot) -> [BoardChoice] {
        ActivityID.library.filter { values.accepts(.component($0, from: .tray), at: spot) }
            .map { activity in .action(activity.title, activity.symbol) { drop(.component(activity, from: .tray), at: spot) } }
    }

    private func customize(_ activity: ActivityID) -> BoardChoice {
        .action("Customize \(activity.title)…", "slider.horizontal.3") { navigation.section = .component(activity) }
    }

    private func choices(at spot: BoardSpot) -> [BoardChoice] {
        guard let activity = values.activity(at: spot) else { return fillings(spot) }
        var result = [BoardChoice.more("Put here instead", "arrow.triangle.2.circlepath", fillings(spot))]
        switch spot {
        case .half(let id, let side):
            if values.pages.first(where: { $0.id == id })?.right == nil {
                result.append(.more("Share the page with", "rectangle.split.2x1", fillings(.half(id, .right))))
                // Dropping on a whole page never replaces what is there.
                result.removeFirst()
            } else {
                result.append(.action("Use the whole page", "rectangle") { change("\(activity.title) has page \(number(id)) to itself.") { $0.useWholePage(id, for: side) } })
                result.append(.action("Swap halves", "arrow.left.arrow.right") { change("The halves of page \(number(id)) are swapped.") { $0.swapHalves(id) } })
            }
        case .header(let index), .closed(let index):
            let isHeader = if case .header = spot { true } else { false }
            for (title, symbol, offset) in [("Move earlier", "arrow.left", -1), ("Move later", "arrow.right", 1)] {
                let next = isHeader ? BoardSpot.header(index + offset) : .closed(index + offset)
                result.append(.action(title, symbol, isOn: values.activity(at: next) != nil) { drop(.component(activity, from: spot), at: next) })
            }
        case .newPage, .tray: break
        }
        let item = BoardItem.component(activity, from: spot)
        return result + [.line, customize(activity), .action("Remove from here", "minus.circle", isOn: values.accepts(item, at: .tray)) { drop(item, at: .tray) }]
    }

    private func choices(for page: Page) -> [BoardChoice] {
        let id = page.id
        return [
            .action("Move earlier", "arrow.up", isOn: values.pages.first?.id != id) { change("The page is moved.") { $0.shiftPage(id, by: -1) } },
            .action("Move later", "arrow.down", isOn: values.pages.last?.id != id) { change("The page is moved.") { $0.shiftPage(id, by: 1) } },
            .action("Swap halves", "arrow.left.arrow.right", isOn: page.right != nil) { change("The halves of page \(number(id)) are swapped.") { $0.swapHalves(id) } },
            .line,
            .action("Remove page", "minus.circle", isOn: values.pages.count > 1) { drop(.page(id), at: .tray) },
        ]
    }

    private func choices(forChip activity: ActivityID) -> [BoardChoice] {
        func put(_ title: String, _ symbol: String?, _ spot: BoardSpot) -> BoardChoice {
            let item = BoardItem.component(activity, from: .tray)
            return .action(title, symbol, isOn: values.accepts(item, at: spot)) { drop(item, at: spot) }
        }
        func places(_ limit: Int, _ list: [ActivityID], _ names: (Int) -> String, _ spot: (Int) -> BoardSpot) -> [BoardChoice] {
            (0..<min(limit, list.count + 1)).map { index in
                put(names(index) + (list.indices.contains(index) ? " (\(list[index].title))" : ""), nil, spot(index))
            }
        }
        let pages = values.pages.enumerated().flatMap { index, page -> [BoardChoice] in
            [put("Page \(index + 1), left half (\(page.left.title))", nil, .half(page.id, .left)),
             put("Page \(index + 1), right half" + (page.right.map { " (\($0.title))" } ?? ""), nil, .half(page.id, .right))]
        }
        var result = [
            put("New page", "plus.rectangle", .newPage),
            .more("Put on a page", "rectangle.split.2x1", pages),
            .more("Put in the header", "menubar.rectangle", places(PreferenceValues.headerLimit, values.pinned, { "Place \($0 + 1)" }, BoardSpot.header)),
        ]
        if ActivityID.closedChoices.contains(activity) {
            result.append(.more("While closed", "capsule.fill", places(PreferenceValues.closedLimit, values.compactOrder, { ["Beside the camera", "In the bubble", "Next in line"][$0] }, BoardSpot.closed)))
        }
        result += [.line, customize(activity)]
        if values.inUse.contains(activity) {
            result.append(.action("Remove everywhere", "minus.circle") { change("\(activity.title) is removed.") { $0.remove(activity) } })
        }
        return result
    }
}

/// Left to right, then the next line.
struct ChipFlow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = frames(subviews, in: width)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(subviews, in: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(_ subviews: Subviews, in width: CGFloat) -> [CGRect] {
        var origin = CGPoint.zero, rowHeight: CGFloat = 0
        return subviews.map { view in
            let ideal = view.sizeThatFits(.unspecified), size = CGSize(width: min(ideal.width, width), height: ideal.height)
            if origin.x > 0, origin.x + size.width > width { origin = CGPoint(x: 0, y: origin.y + rowHeight + spacing); rowHeight = 0 }
            defer { origin.x += size.width + spacing; rowHeight = max(rowHeight, size.height) }
            return CGRect(origin: origin, size: size)
        }
    }
}
