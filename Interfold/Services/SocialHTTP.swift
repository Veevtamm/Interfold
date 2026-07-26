import Foundation

enum SocialHTTP {
    static let browserUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"

    static let googlebotUserAgent =
        "Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)"

    static let instagramAppID = "936619743392459"

    /// Shared cookie jar so Instagram homepage → GraphQL keeps csrftoken.
    private static let cookieSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config)
    }()

    static func cookieValue(_ name: String, for url: URL) -> String? {
        cookieSession.configuration.httpCookieStorage?
            .cookies(for: url)?
            .first(where: { $0.name == name })?
            .value
    }
    static func get(
        _ url: URL,
        userAgent: String = browserUserAgent,
        extraHeaders: [String: String] = [:],
        allowRedirects: Bool = true,
        useCookieSession: Bool = false,
        retries: Int = 3
    ) async throws -> (Data, HTTPURLResponse) {
        try await request(
            url: url,
            method: "GET",
            body: nil,
            userAgent: userAgent,
            extraHeaders: extraHeaders,
            allowRedirects: allowRedirects,
            useCookieSession: useCookieSession,
            retries: retries
        )
    }

    static func postForm(
        _ url: URL,
        fields: [String: String],
        userAgent: String = browserUserAgent,
        extraHeaders: [String: String] = [:],
        useCookieSession: Bool = true,
        retries: Int = 3
    ) async throws -> (Data, HTTPURLResponse) {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?")
        let bodyString = fields
            .map { key, value in
                let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
                let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
                return "\(k)=\(v)"
            }
            .joined(separator: "&")
        let body = Data(bodyString.utf8)

        var headers = extraHeaders
        if headers["Content-Type"] == nil {
            headers["Content-Type"] = "application/x-www-form-urlencoded"
        }

        return try await request(
            url: url,
            method: "POST",
            body: body,
            userAgent: userAgent,
            extraHeaders: headers,
            allowRedirects: true,
            useCookieSession: useCookieSession,
            retries: retries
        )
    }

    static func jsonObject(from data: Data) throws -> Any {
        try JSONSerialization.jsonObject(with: data)
    }

    // MARK: - Core

    private static func request(
        url: URL,
        method: String,
        body: Data?,
        userAgent: String,
        extraHeaders: [String: String],
        allowRedirects: Bool,
        useCookieSession: Bool,
        retries: Int
    ) async throws -> (Data, HTTPURLResponse) {
        var lastError: Error?

        for attempt in 1...max(1, retries) {
            do {
                var request = URLRequest(url: url, timeoutInterval: 30)
                request.httpMethod = method
                request.httpBody = body
                request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
                request.setValue("text/html,application/json,*/*;q=0.8", forHTTPHeaderField: "Accept")
                request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
                for (key, value) in extraHeaders {
                    request.setValue(value, forHTTPHeaderField: key)
                }

                let session: URLSession
                if useCookieSession {
                    session = cookieSession
                } else if allowRedirects {
                    session = .shared
                } else {
                    session = URLSession(
                        configuration: .ephemeral,
                        delegate: RedirectBlockingDelegate.shared,
                        delegateQueue: nil
                    )
                }

                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw SocialPostParserError.parseFailed("Non-HTTP response")
                }
                return (data, http)
            } catch {
                lastError = error
                if attempt < retries {
                    try await Task.sleep(nanoseconds: UInt64(attempt) * 400_000_000)
                }
            }
        }

        throw lastError ?? SocialPostParserError.parseFailed("Request failed")
    }
}

/// Blocks redirects so callers can detect login walls.
private final class RedirectBlockingDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = RedirectBlockingDelegate()

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
