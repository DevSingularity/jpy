import SwiftUI

/// Where somebody is on the way to their Google events.
enum GoogleStep: Equatable {
    case allow, blocked, addAccount
    case connected([CalendarAccount])

    /// `before` holds the accounts from when the person left to add theirs. A work address does not say it is Google, so a new one counts.
    static func now(access: CalendarAccess, requestFailed: Bool, list: CalendarList?, before: Set<String>?) -> GoogleStep {
        switch access {
        case .granted: break
        case .notAsked, .writeOnly: return requestFailed ? .blocked : .allow
        case .denied, .restricted: return .blocked
        }
        let found = (list?.accounts ?? []).filter { account in
            account.kind == .google || (account.kind == .other && before.map { !$0.contains(account.id) } ?? false)
        }
        return found.isEmpty ? .addAccount : .connected(found)
    }
}

/// Google Calendar in Connections: two steps in macOS, and jpy sees by itself when each one is done.
struct GoogleGuide: View {
    let model: CalendarModel
    let preferences: Preferences
    @State private var before: Set<String>?
    @Environment(\.openURL) private var openURL

    private var step: GoogleStep { .now(access: model.access ?? .notAsked, requestFailed: model.requestFailed, list: model.list, before: before) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: ConnectorID.googleCalendar.symbol).frame(width: 22).foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ConnectorID.googleCalendar.title)
                    Text("Both ways, through macOS. jpy never sees your password.").font(.callout).foregroundStyle(.secondary)
                }
                if case .connected(let accounts) = step { connected(accounts) } else { steps }
            }
        }
        .padding(.vertical, 2)
        .task { await model.watchAccounts() }
    }

    @ViewBuilder
    private var steps: some View {
        let isAllowed = step == .addAccount
        line(1, "Let jpy see your calendars", isDone: isAllowed) {
            if step == .blocked {
                Button("Open Privacy settings", action: CalendarLinks.openPrivacySettings)
            } else if step == .allow {
                Button("Allow", action: model.requestAccess).buttonStyle(.borderedProminent)
            }
        }
        if step == .blocked {
            detail(model.access == .restricted ? "A rule on this Mac blocks it. Whoever manages this Mac can change that." : "Turn on jpy there and choose Full Access.")
        }
        line(2, "Add your Google account", isDone: false) {
            if isAllowed { Button("Open Internet Accounts", action: addAccount).buttonStyle(.borderedProminent) }
        }
        detail("Click Add Account, then Google, and sign in. Leave Calendars on.")
        if before != nil {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Waiting for your calendars. This page changes by itself.").font(.callout)
            }
            .padding(.leading, 26)
        }
        if isAllowed, let others { detail(others) }
    }

    /// A work account that was there all along looks like any other.
    private var others: String? {
        let names = (model.list?.accounts ?? []).filter { $0.kind == .other }.map(\.title)
        return names.isEmpty ? nil : "Already on this Mac: \(names.joined(separator: ", ")). If that is your Google account, you are done."
    }

    @ViewBuilder
    private func connected(_ accounts: [CalendarAccount]) -> some View {
        ForEach(accounts, id: \.self) { account in
            let count = model.list?.sources(in: account).count ?? 0
            Label {
                Text("\(account.title), \(count == 1 ? "1 calendar" : "\(count) calendars")")
            } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Connected") }
        }
        HStack(spacing: 12) {
            if !preferences.values.inUse.contains(.calendar), preferences.values.hasRoom {
                Button("Show Calendar in the notch") { preferences.values.add(.calendar) }.buttonStyle(.borderedProminent)
            }
            Link("A shared calendar is missing", destination: URL(string: "https://calendar.google.com/calendar/syncselect")!)
                .font(.callout).help("Google sends other people's calendars only after you tick them on its page.")
        }
    }

    private func addAccount() {
        before = Set((model.list?.accounts ?? []).map(\.id))
        openURL(URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")!)
    }

    private func line(_ number: Int, _ title: String, isDone: Bool, @ViewBuilder action: () -> some View) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "\(number).circle").foregroundStyle(isDone ? .green : .secondary).frame(width: 18)
                .accessibilityLabel(isDone ? "Done" : "Step \(number)")
            Text(title)
            Spacer()
            action()
        }
    }

    private func detail(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).padding(.leading, 26).fixedSize(horizontal: false, vertical: true)
    }
}
