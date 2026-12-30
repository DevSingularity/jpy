import Foundation

/// A video call found in an event. Only https links to known services count.
struct MeetingLink: Equatable, Sendable {
    var url: URL
    var service: String

    private struct Service {
        var name: String
        var hosts: [String]
        /// The path must match, so help pages and dial-in lists never look like a call.
        var path: Regex<Substring>
    }

    private static let services = [
        Service(name: "Zoom", hosts: ["zoom.us", "zoomgov.com"], path: #/^/(?:j|my|w|s|wc)/.+/#),
        Service(name: "Google Meet", hosts: ["meet.google.com"], path: #/^/(?:[a-z]{3}-[a-z]{4}-[a-z]{3}|lookup/.+)$/#),
        Service(name: "Teams", hosts: ["teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft"], path: #/^/(?:l/meetup-join|meet)/.+/#),
        Service(name: "Webex", hosts: ["webex.com"], path: #/^/(?:.+/)?(?:j\.php|(?:meet|join|m)/.+)/#),
        Service(name: "FaceTime", hosts: ["facetime.apple.com"], path: #/^/join.*/#),
        Service(name: "Slack", hosts: ["app.slack.com"], path: #/^/huddle/.+/#),
        Service(name: "Whereby", hosts: ["whereby.com"], path: #/^/.+/#),
        Service(name: "Jitsi", hosts: ["meet.jit.si"], path: #/^/.+/#),
        Service(name: "GoTo", hosts: ["meet.goto.com", "gotomeeting.com"], path: #/^/.+/#),
        Service(name: "Chime", hosts: ["chime.aws"], path: #/^/.+/#),
    ]
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    init?(_ url: URL) { self.init(url, wrapped: 0) }

    /// A real link is wrapped once or twice. An invitation can hold thousands, and each needs its own place on the stack.
    private init?(_ url: URL, wrapped: Int) {
        guard wrapped < 5, let parts = URLComponents(url: url, resolvingAgainstBaseURL: true), parts.scheme?.lowercased() == "https",
              parts.user == nil, parts.password == nil, parts.port == nil, let host = parts.host?.lowercased() else { return nil }
        // Outlook wraps links in its own redirect. The target must pass the same checks.
        if Self.host(host, isIn: "safelinks.protection.outlook.com") {
            guard let target = parts.queryItems?.first(where: { $0.name == "url" })?.value.flatMap(URL.init(string:)),
                  target.host()?.hasSuffix("outlook.com") == false, let link = MeetingLink(target, wrapped: wrapped + 1) else { return nil }
            self = link
            return
        }
        // Gmail and Google Docs do the same.
        if ["google.com", "www.google.com"].contains(host), parts.path == "/url" {
            guard let target = parts.queryItems?.first(where: { $0.name == "q" || $0.name == "url" })?.value.flatMap(URL.init(string:)),
                  target.host()?.hasSuffix("google.com") == false || target.host() == "meet.google.com", let link = MeetingLink(target, wrapped: wrapped + 1) else { return nil }
            self = link
            return
        }
        guard let service = Self.services.first(where: { service in
            service.hosts.contains { Self.host(host, isIn: $0) } && parts.path.firstMatch(of: service.path) != nil
        }) else { return nil }
        self.url = url
        self.service = service.name
    }

    /// The first call in the given texts, in order.
    static func find(in texts: [String?]) -> MeetingLink? {
        for case let raw? in texts {
            // HTML notes write the "&" in a link this way, and the password would be lost.
            let text = raw.replacing("&amp;", with: "&")
            let results = detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
            if let link = results.lazy.compactMap({ secured($0, in: text) }).compactMap({ MeetingLink($0) }).first { return link }
        }
        return nil
    }

    /// People and Google itself write "meet.google.com/abc-defg-hij". Only a link that says http is left as it is.
    private static func secured(_ match: NSTextCheckingResult, in text: String) -> URL? {
        guard let url = match.url, let range = Range(match.range, in: text), !text[range].contains("://"), url.scheme == "http",
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return match.url }
        parts.scheme = "https"
        return parts.url
    }

    private static func host(_ host: String, isIn domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
}
