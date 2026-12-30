import Foundation

struct Release: Codable, Equatable {
    static let allPages = URL(string: "https://github.com/DevSingularity/jpy/releases")!

    let tag: String
    let version: AppVersion
    let notes: String

    /// Built here, so an answer can never lead anywhere but the project.
    var page: URL { Self.allPages.appending(path: "tag/\(tag)") }
}

enum UpdateFailure: Error, Equatable {
    case noRelease, offline, unreadable
    case rateLimited(until: Date?)

    var message: String {
        switch self {
        case .noRelease: "There is no release yet."
        case .offline: "Could not reach GitHub. Check your internet connection and try again."
        case .unreadable: "GitHub sent an answer jpy does not understand. Try again later."
        case .rateLimited(let until?): "GitHub is getting too many questions from your network. Try again after \(until.formatted(date: .omitted, time: .shortened))."
        case .rateLimited(nil): "GitHub is getting too many questions from your network. Try again in an hour."
        }
    }
}

/// GitHub answers with another address of its own after a project gets a new name. Any other place is not GitHub.
private final class SameHost: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        request.url?.scheme == "https" && request.url?.host() == response.url?.host() ? request : nil
    }
}

/// Asks GitHub's public API for the newest release.
struct ReleaseFeed: Sendable {
    var send: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    static let live = ReleaseFeed { try await session.answer(to: $0) }

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration, delegate: SameHost(), delegateQueue: nil)
    }()

    static let request: URLRequest = {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/DevSingularity/jpy/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        // Left alone, these two would name the app, the system and the person's languages.
        request.setValue("ReleaseCheck/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        return request
    }()

    func newest() async throws(UpdateFailure) -> Release {
        guard let (data, response) = try? await send(Self.request) else { throw .offline }
        guard let response = response as? HTTPURLResponse else { throw .unreadable }
        switch response.statusCode {
        case 200: return try Self.read(data)
        case 404: throw .noRelease
        case 403, 429: throw .rateLimited(until: Self.reset(response))
        default: throw .unreadable
        }
    }

    private static func read(_ data: Data) throws(UpdateFailure) -> Release {
        struct Answer: Decodable { var tag_name: String; var body: String? }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data), let version = AppVersion(answer.tag_name) else { throw .unreadable }
        return Release(tag: answer.tag_name, version: version, notes: plain(answer.body ?? ""))
    }

    private static func reset(_ response: HTTPURLResponse) -> Date? {
        response.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(TimeInterval.init).map(Date.init(timeIntervalSince1970:))
    }

    /// One pass. A pattern would look through the rest again for each comment that never ends.
    private static func withoutComments(_ text: String) -> String {
        var result = "", rest = text[...]
        while let start = rest.range(of: "<!--"), let end = rest[start.upperBound...].range(of: "-->") {
            result += rest[..<start.lowerBound]
            rest = rest[end.upperBound...]
        }
        return result + rest
    }

    /// Markdown without its marks. Links keep their words and lose their address.
    static func plain(_ markdown: String) -> String {
        let text = withoutComments(String(markdown.prefix(20_000))).replacing(#/\r\n/#, with: "\n").replacing(#/(?m)^#{1,6}\s+/#, with: "")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let words = (try? AttributedString(markdown: text, options: options)).map { String($0.characters) } ?? text
        return String(words.trimmingCharacters(in: .whitespacesAndNewlines).prefix(5000))
    }
}
