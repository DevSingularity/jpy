import Foundation

/// The network, replaceable in tests.
protocol TaskTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

struct WebTransport: TaskTransport {
    /// Nothing is cached or written to disk.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }()

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await Self.session.answer(to: request)
        guard let response = response as? HTTPURLResponse else { throw TaskFailure.unreadable }
        return (data, response)
    }
}

extension URLSession {
    /// Like `data(for:)`, which keeps everything a server sends, however much that is.
    func answer(to request: URLRequest, limit: Int = 8 << 20) async throws -> (Data, URLResponse) {
        let (bytes, response) = try await bytes(for: request)
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return (data, response)
    }
}

/// A redirect could carry a token, or where someone is, to another host.
final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}

/// Talks to a single host over https, which is the only place its authorization is sent.
struct TaskClient: Sendable {
    let host: String
    let authorization: String
    let transport: any TaskTransport

    func send(_ path: String, query: [URLQueryItem] = [], body: Data? = nil, method: String = "GET", type: String = "application/json", readsBadRequests: Bool = false) async throws -> Data {
        let (data, response) = try await answer(path, query: query, body: body, method: method, type: type)
        switch response.statusCode {
        case 200..<300: return data
        case 400 where readsBadRequests: return data
        case 401: throw TaskFailure.refused
        case 403: throw TaskFailure.forbidden
        case 404: throw TaskFailure.notFound
        case 429: throw TaskFailure.rateLimited(until: RetryAfter.date(response.value(forHTTPHeaderField: "Retry-After"), now: Date()))
        default: throw TaskFailure.server(status: response.statusCode)
        }
    }

    /// Whatever the service says, for those that explain a refusal in their own way.
    func answer(_ path: String, query: [URLQueryItem] = [], body: Data? = nil, method: String = "GET", type: String = "application/json") async throws -> (Data, HTTPURLResponse) {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = path
        if !query.isEmpty {
            parts.queryItems = query
            // URLComponents leaves a plus alone, and servers read that as a space.
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = parts.url, url.host() == host else { throw TaskFailure.unreadable }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        if body != nil { request.setValue(type, forHTTPHeaderField: "Content-Type") }

        try Task.checkCancellation()
        return try await transport.send(request)
    }
}

enum RetryAfter {
    static let fallback: TimeInterval = 60
    static let longest: TimeInterval = 3600

    /// The header is either a number of seconds or an HTTP date.
    static func date(_ header: String?, now: Date, longest: TimeInterval = longest) -> Date {
        let text = header?.trimmingCharacters(in: .whitespaces) ?? ""
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        let wait = TimeInterval(text) ?? formatter.date(from: text)?.timeIntervalSince(now) ?? fallback
        return now.addingTimeInterval(wait.isFinite ? min(max(wait, 1), longest) : fallback)
    }
}
