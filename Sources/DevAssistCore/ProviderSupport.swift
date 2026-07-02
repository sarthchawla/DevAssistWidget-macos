import Foundation

struct ProviderRequestBuilder {
    static func url(baseURL: URL, path: String, queryItems: [URLQueryItem] = []) throws -> URL {
        var url = baseURL
        for component in path.split(separator: "/") {
            url.appendPathComponent(String(component))
        }

        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw MonitorError.invalidURL(url.absoluteString)
        }
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let finalURL = components.url else {
            throw MonitorError.invalidURL(url.absoluteString)
        }
        return finalURL
    }

    static func checkedData(_ data: Data, response: HTTPURLResponse, providerID: ProviderID) throws -> Data {
        guard (200..<300).contains(response.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? response.description
            throw MonitorError.httpStatus(response.statusCode, "\(providerID): \(body)")
        }
        return data
    }
}

enum ProviderDateParser {
    static func parse(_ value: String?) -> Date {
        guard let value else { return Date() }
        let fractional = ISO8601DateFormatter()
        let plain = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        plain.formatOptions = [.withInternetDateTime]
        let jira = DateFormatter()
        jira.locale = Locale(identifier: "en_US_POSIX")
        jira.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSZ"
        return fractional.date(from: value) ?? plain.date(from: value) ?? jira.date(from: value) ?? Date()
    }
}

extension String {
    func shortenedForMenu(limit: Int = 42) -> String {
        guard count > limit else { return self }
        return String(prefix(max(0, limit - 1))) + "..."
    }
}
