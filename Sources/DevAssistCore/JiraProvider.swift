import Foundation

public struct JiraProvider: WorkSignalProvider {
    public let kind: ProviderKind = .jira

    public init() {}

    public func validate(
        _ connection: ProviderConnection,
        principal: Principal,
        secrets: SecretStore,
        http: HTTPClient
    ) async throws -> ProviderValidation {
        let token = try await connection.credential.resolve(using: secrets, providerID: connection.id)
        var request = URLRequest(url: try ProviderRequestBuilder.url(baseURL: connection.baseURL, path: "rest/api/3/myself"))
        request.setJSONHeaders()
        request.setValue(authHeader(token: token, principal: principal, connection: connection), forHTTPHeaderField: "Authorization")

        let (data, response) = try await http.data(for: request)
        let checked = try ProviderRequestBuilder.checkedData(data, response: response, providerID: connection.id)
        let user = try JSONDecoder().decode(JiraUser.self, from: checked)
        let displayName = user.displayName ?? user.emailAddress ?? "Jira user"
        let matchesEmail = user.emailAddress?.localizedCaseInsensitiveCompare(principal.email) == .orderedSame

        return ProviderValidation(
            providerID: connection.id,
            state: matchesEmail || user.emailAddress == nil ? .connected : .degraded,
            displayName: "Jira",
            message: "Connected as \(displayName)"
        )
    }

    public func events(
        for watch: WatchRule,
        connection: ProviderConnection,
        principal: Principal,
        checkpoint: Checkpoint,
        secrets: SecretStore,
        http: HTTPClient
    ) async throws -> [WorkEvent] {
        let token = try await connection.credential.resolve(using: secrets, providerID: connection.id)
        let issues = try await fetchIssues(
            connection: connection,
            principal: principal,
            token: token,
            http: http
        )

        return issues.flatMap { issue -> [WorkEvent] in
            var events = [activityEvent(for: issue, providerID: connection.id, baseURL: connection.baseURL)]
            events += issue.fields.comment?.comments.suffix(3).map { comment in
                commentEvent(for: issue, comment: comment, providerID: connection.id, baseURL: connection.baseURL)
            } ?? []
            return events
        }
    }

    private func fetchIssues(
        connection: ProviderConnection,
        principal: Principal,
        token: String,
        http: HTTPClient
    ) async throws -> [JiraIssue] {
        let jql = "assignee = currentUser() OR reporter = currentUser() OR watcher = currentUser() ORDER BY updated DESC"
        var request = URLRequest(
            url: try ProviderRequestBuilder.url(
                baseURL: connection.baseURL,
                path: "rest/api/3/search/jql",
                queryItems: [
                    URLQueryItem(name: "jql", value: jql),
                    URLQueryItem(name: "maxResults", value: "30"),
                    URLQueryItem(name: "fields", value: "summary,status,updated,comment,priority,assignee,reporter")
                ]
            )
        )
        request.setJSONHeaders()
        request.setValue(authHeader(token: token, principal: principal, connection: connection), forHTTPHeaderField: "Authorization")

        let (data, response) = try await http.data(for: request)
        let checked = try ProviderRequestBuilder.checkedData(data, response: response, providerID: connection.id)
        let result = try JSONDecoder().decode(JiraSearchResult.self, from: checked)
        return result.issues
    }

    private func activityEvent(for issue: JiraIssue, providerID: ProviderID, baseURL: URL) -> WorkEvent {
        let updated = ProviderDateParser.parse(issue.fields.updated)
        let item = WorkItem(
            id: "jira-\(issue.id)",
            source: .jiraIssue,
            key: issue.key,
            title: issue.fields.summary,
            status: issue.fields.status.name,
            activityKind: .jiraStatusChanged,
            activitySummary: "Status changed or issue updated",
            actor: issue.fields.assignee?.displayName ?? issue.fields.reporter?.displayName,
            updatedAt: updated,
            url: issue.webURL(baseURL: baseURL) ?? URL(string: "https://atlassian.com")!,
            unreadCount: 1,
            urgency: issue.fields.status.name.localizedCaseInsensitiveContains("blocked") ? .high : .normal
        )
        return WorkEvent(
            id: "jira-issue-\(issue.id)-\(issue.fields.updated ?? "")-\(issue.fields.status.name)",
            providerID: providerID,
            item: item,
            occurredAt: updated,
            summary: item.activitySummary
        )
    }

    private func commentEvent(for issue: JiraIssue, comment: JiraComment, providerID: ProviderID, baseURL: URL) -> WorkEvent {
        let updated = ProviderDateParser.parse(comment.updated ?? comment.created)
        let item = WorkItem(
            id: "jira-\(issue.id)",
            source: .jiraIssue,
            key: issue.key,
            title: issue.fields.summary,
            status: issue.fields.status.name,
            activityKind: .jiraCommentOrUpdate,
            activitySummary: "\(comment.author?.displayName ?? "Someone") added a comment",
            actor: comment.author?.displayName,
            updatedAt: updated,
            url: issue.webURL(baseURL: baseURL) ?? URL(string: "https://atlassian.com")!,
            unreadCount: 1,
            urgency: .normal
        )
        return WorkEvent(
            id: "jira-comment-\(issue.id)-\(comment.id)",
            providerID: providerID,
            item: item,
            occurredAt: updated,
            summary: item.activitySummary
        )
    }

    private func authHeader(token: String, principal: Principal, connection: ProviderConnection) -> String {
        if connection.jiraAuthMode == .bearerToken {
            return "Bearer \(token)"
        }
        let raw = "\(principal.email):\(token)"
        let encoded = Data(raw.utf8).base64EncodedString()
        return "Basic \(encoded)"
    }
}

private struct JiraSearchResult: Decodable {
    let issues: [JiraIssue]
}

private struct JiraIssue: Decodable {
    let id: String
    let key: String
    let selfURL: URL?
    let fields: JiraFields

    enum CodingKeys: String, CodingKey {
        case id
        case key
        case selfURL = "self"
        case fields
    }

    func webURL(baseURL: URL?) -> URL? {
        if let baseURL {
            return baseURL.appendingPathComponent("browse").appendingPathComponent(key)
        }
        if let selfURL, let host = selfURL.host {
            let scheme = selfURL.scheme ?? "https"
            return URL(string: "\(scheme)://\(host)/browse/\(key)")
        }
        return nil
    }
}

private struct JiraFields: Decodable {
    let summary: String
    let status: JiraStatus
    let updated: String?
    let comment: JiraCommentPage?
    let assignee: JiraUser?
    let reporter: JiraUser?
}

private struct JiraStatus: Decodable {
    let name: String
}

private struct JiraCommentPage: Decodable {
    let comments: [JiraComment]
}

private struct JiraComment: Decodable {
    let id: String
    let author: JiraUser?
    let created: String?
    let updated: String?
}

private struct JiraUser: Decodable {
    let displayName: String?
    let emailAddress: String?
}
