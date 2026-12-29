import SwiftUI

struct ClocksView: View {
    let model: ClocksModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile(glow: model.isShifted ? Theme.violet : nil) {
            if model.isAdding {
                CitySearchView(model: model, state: state, size: size)
            } else if model.entries.isEmpty {
                emptyState
            } else if size == .full {
                FullClocksLayout(model: model)
            } else {
                HalfClocksLayout(model: model)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 0) {
            LocalHeader(model: model, isFull: size == .full)
            Notice(
                symbol: "globe",
                title: "No world clocks",
                message: size == .full ? "Add a city to compare times and plan calls." : "Add a city to compare times.",
                actionTitle: "Add city",
                action: model.beginAdding
            )
        }
    }
}

private struct LocalHeader: View {
    let model: ClocksModel
    let isFull: Bool

    var body: some View {
        let local = model.localEntry
        HStack(alignment: .center, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(local.timeText)
                    .font(isFull ? .islandValue : .islandTitle)
                    .foregroundStyle(Theme.primary)
                if let period = local.periodText {
                    Text(period)
                        .font(.islandCaption)
                        .foregroundStyle(Theme.secondary)
                }
            }

            Text(isFull ? "\(local.city) · Local" : local.city)
                .font(.islandBody)
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)

            if model.isShifted {
                Text(ClockMath.offsetSummary(minutes: model.offsetMinutes))
                    .font(.islandCaption)
                    .foregroundStyle(Theme.violet)
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(Theme.violet.opacity(0.18), in: .capsule)
                    .fixedSize()
            }

            Spacer(minLength: 0)

            if model.isShifted {
                NowButton(action: model.resetToNow)
            }

            IconButton(symbol: "plus", label: "Add time zone", tint: Theme.secondary) {
                model.beginAdding()
            }
        }
        .frame(height: isFull ? 30 : 26)
    }
}

private struct NowButton: View {
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text("Now")
                .font(.islandCaption)
                .foregroundStyle(Color.black)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(Theme.violet.opacity(isHovering ? 0.88 : 1), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(Theme.content, value: isHovering)
        .help("Reset to current time")
        .accessibilityLabel("Reset to current time")
    }
}

private struct FullClocksLayout: View {
    let model: ClocksModel

    var body: some View {
        VStack(spacing: 8) {
            LocalHeader(model: model, isFull: true)
            zoneStrip
                .frame(maxHeight: .infinity)
            ClocksSlider(
                offsetMinutes: model.offsetMinutes,
                compact: false,
                onChange: model.setOffset,
                onStep: model.stepOffset
            )
            .frame(height: 20)
        }
    }

    @ViewBuilder
    private var zoneStrip: some View {
        let entries = model.entries
        if entries.count <= 4 {
            HStack(spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 {
                        Rectangle()
                            .fill(Color.white.opacity(0.08))
                            .frame(width: 1)
                            .padding(.vertical, 6)
                    }
                    ClockCard(
                        entry: entry,
                        leadingPadding: index == 0 ? 0 : 12,
                        trailingPadding: index == entries.count - 1 ? 0 : 12
                    ) {
                        model.removeZone(entry.id)
                    }
                }
            }
        } else {
            ScrollView(.vertical) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 6) {
                    ForEach(entries) { entry in
                        ClockRow(entry: entry, isCompact: true) {
                            model.removeZone(entry.id)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }
}

private struct HalfClocksLayout: View {
    let model: ClocksModel

    var body: some View {
        VStack(spacing: 6) {
            LocalHeader(model: model, isFull: false)
            zoneList
                .frame(maxHeight: .infinity, alignment: .top)
            ClocksSlider(
                offsetMinutes: model.offsetMinutes,
                compact: true,
                onChange: model.setOffset,
                onStep: model.stepOffset
            )
            .frame(height: 18)
        }
    }

    @ViewBuilder
    private var zoneList: some View {
        let entries = model.entries
        if entries.count <= 3 {
            VStack(spacing: 4) {
                ForEach(entries) { entry in
                    ClockRow(entry: entry, isCompact: false) {
                        model.removeZone(entry.id)
                    }
                }
            }
        } else {
            ScrollView(.vertical) {
                VStack(spacing: 4) {
                    ForEach(entries) { entry in
                        ClockRow(entry: entry, isCompact: false) {
                            model.removeZone(entry.id)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }
}

private struct ClockCard: View {
    let entry: ClockEntry
    var leadingPadding: CGFloat = 12
    var trailingPadding: CGFloat = 12
    let onRemove: () -> Void
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Circle()
                    .fill(entry.isWorkingHours ? Theme.violet : Theme.tertiary.opacity(0.45))
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(entry.city)
                    .font(.islandTitle)
                    .foregroundStyle(Theme.primary)
                    .lineLimit(1)
                if let dayBadge = entry.dayOffsetLabel {
                    Text(dayBadge)
                        .font(.islandCaption)
                        .foregroundStyle(Theme.violet)
                        .padding(.horizontal, 5)
                        .frame(height: 16)
                        .background(Theme.violet.opacity(0.16), in: .capsule)
                        .fixedSize()
                }
                Spacer(minLength: 4)
                if isHovering {
                    removeButton(onRemove: onRemove)
                } else if !entry.abbreviation.isEmpty {
                    Text(entry.abbreviation)
                        .font(.islandCaption)
                        .foregroundStyle(Theme.tertiary)
                        .lineLimit(1)
                }
            }
            .frame(height: 16)

            Spacer(minLength: 0)

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(entry.timeText)
                    .font(.islandValue)
                    .foregroundStyle(entry.isWorkingHours ? Theme.primary : Theme.secondary)
                    .lineLimit(1)
                if let period = entry.periodText {
                    Text(period)
                        .font(.islandCaption)
                        .foregroundStyle(Theme.tertiary)
                }
                Spacer(minLength: 4)
                Text(entry.offsetLabel)
                    .font(.islandCaption)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }

            Spacer(minLength: 0)

            WorkingHoursBar(entry: entry)
        }
        .padding(.leading, leadingPadding)
        .padding(.trailing, trailingPadding)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(isHovering ? Theme.raised.opacity(0.7) : .clear, in: .rect(cornerRadius: 10, style: .continuous))
        .onHover { isHovering = $0 }
        .animation(Theme.content, value: isHovering)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(entry.city), \(entry.timeText)\(entry.periodText.map { " \($0)" } ?? ""), \(entry.offsetLabel)\(entry.dayOffsetLabel.map { ", day \($0)" } ?? "")\(entry.isWorkingHours ? ", working hours" : "")")
    }
}

private struct ClockRow: View {
    let entry: ClockEntry
    let isCompact: Bool
    let onRemove: () -> Void
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(entry.isWorkingHours ? Theme.violet : Theme.tertiary.opacity(0.45))
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)

            Text(entry.city)
                .font(.islandBody)
                .foregroundStyle(Theme.primary)
                .lineLimit(1)

            if let dayBadge = entry.dayOffsetLabel {
                Text(dayBadge)
                    .font(.islandCaption)
                    .foregroundStyle(Theme.violet)
            }

            Spacer(minLength: 4)

            if isHovering {
                removeButton(onRemove: onRemove)
            } else {
                Text(entry.offsetLabel)
                    .font(.islandCaption)
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(1)
            }

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(entry.timeText)
                    .font(.islandTitle)
                    .foregroundStyle(entry.isWorkingHours ? Theme.primary : Theme.secondary)
                if let period = entry.periodText, !isCompact {
                    Text(period)
                        .font(.islandCaption)
                        .foregroundStyle(Theme.tertiary)
                }
            }
            .fixedSize()
        }
        .padding(.horizontal, 6)
        .frame(height: 22)
        .background(isHovering ? Theme.raised.opacity(0.7) : .clear, in: .rect(cornerRadius: 6, style: .continuous))
        .onHover { isHovering = $0 }
        .animation(Theme.content, value: isHovering)
        .accessibilityElement(children: .combine)
    }
}

private func removeButton(onRemove: @escaping () -> Void) -> some View {
    Button(action: onRemove) {
        Image(systemName: "xmark")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(Theme.secondary)
            .frame(width: 16, height: 16)
            .background(Theme.raisedHover, in: .circle)
            .contentShape(.circle)
    }
    .buttonStyle(.plain)
    .help("Remove time zone")
    .accessibilityLabel("Remove time zone")
}

private struct WorkingHoursBar: View {
    let entry: ClockEntry

    var body: some View {
        GeometryReader { proxy in
            let w = max(proxy.size.width, 1)
            let start = w * ClockMath.workStartFraction
            let end = w * ClockMath.workEndFraction
            let marker = min(max(w * entry.dayFraction, 2), w - 2)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.track.opacity(0.65))
                    .frame(height: 3)

                Capsule()
                    .fill(entry.isWorkingHours ? AnyShapeStyle(Theme.lit(Theme.violet)) : AnyShapeStyle(Theme.violet.opacity(0.32)))
                    .frame(width: max(end - start, 2), height: 3)
                    .offset(x: start)

                Circle()
                    .fill(entry.isWorkingHours ? Theme.primary : Theme.secondary)
                    .frame(width: 5, height: 5)
                    .offset(x: marker - 2.5)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

private struct CitySearchView: View {
    @Bindable var model: ClocksModel
    let state: NotchState
    let size: ActivitySize

    @FocusState private var isSearchFocused: Bool
    @State private var isHolding = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.secondary)

                TextField("Search city or time zone", text: $model.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.islandTitle)
                    .foregroundStyle(Theme.primary)
                    .focused($isSearchFocused)
                    .onSubmit {
                        if let first = model.searchResults.first {
                            model.addZone(first.identifier)
                        }
                    }

                IconButton(symbol: "xmark", label: "Cancel adding city") {
                    model.cancelAdding()
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Theme.raised, in: .capsule)
            .overlay {
                Capsule()
                    .strokeBorder(isSearchFocused ? Theme.violet.opacity(0.65) : Color.white.opacity(0.08), lineWidth: 1)
            }

            let results = model.searchResults
            if results.isEmpty {
                VStack(spacing: 4) {
                    Text("No matching cities")
                        .font(.islandTitle)
                        .foregroundStyle(Theme.primary)
                    Text("Try a city name like Tokyo or London.")
                        .font(.islandCaption)
                        .foregroundStyle(Theme.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if size == .full {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 6) {
                    ForEach(results) { option in
                        CityResultRow(option: option, timeText: model.previewTime(for: option.identifier)) {
                            model.addZone(option.identifier)
                        }
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            } else {
                VStack(spacing: 4) {
                    ForEach(results.prefix(3)) { option in
                        CityResultRow(option: option, timeText: model.previewTime(for: option.identifier)) {
                            model.addZone(option.identifier)
                        }
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .onAppear { isSearchFocused = true }
        .onChange(of: isSearchFocused) { _, focused in setHold(focused) }
        .onDisappear { setHold(false) }
        .onKeyPress(.escape) { model.cancelAdding(); return .handled }
    }

    private func setHold(_ hold: Bool) {
        guard hold != isHolding else { return }
        isHolding = hold
        state.holds = max(0, state.holds + (hold ? 1 : -1))
    }
}

private struct CityResultRow: View {
    let option: ClockZoneOption
    let timeText: String?
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(option.city)
                    .font(.islandBody)
                    .foregroundStyle(Theme.primary)
                    .lineLimit(1)
                Text(option.region)
                    .font(.islandCaption)
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let timeText {
                    Text(timeText)
                        .font(.islandCaption)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(isHovering ? Theme.raisedHover : Theme.raised.opacity(0.6), in: .rect(cornerRadius: 8, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(Theme.content, value: isHovering)
        .accessibilityLabel("Add \(option.city), \(option.region)")
    }
}
