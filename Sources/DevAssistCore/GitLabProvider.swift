import Foundation

public struct GitLabProvider: WorkSignalProvider {
    public let kind: ProviderKind = .gitLab

    public init() {}

    public func validate(
        _ connection: ProviderConnection,
        principal: Principal,
        secrets: SecretStore,
        http: HTTPClient
    ) async throws -> ProviderValidation {
        let token = try await connection.credential.resolve(using: secrets, providerID: connection.id)
        var request = URLRequest(url: try ProviderRequestBuilder.url(baseURL: connection.baseURL, path: "api/v4/user"))
        request.setJSONHeaders()
        request.setValue(token, forHTTPHeaderField: "PRIVATE-TOKEN")

        let (data, response) = try await http.data(for: request)
        let checked = try ProviderRequestBuilder.checkedData(data, response: response, providerID: connection.id)
        let user = try JSONDecoder().decode(GitLabUser.self, from: checked)
        let matchesEmail = user.email?.localizedCaseInsensitiveCompare(principal.email) == .orderedSame
        let message = matchesEmail || user.email == nil
            ? "Connected as \(user.name ?? user.username)"
            : "Connected as \(user.name ?? user.username), not \(principal.email)"

        return ProviderValidation(
            providerID: connection.id,
            state: matchesEmail || user.email == nil ? .connected : .degraded,
            displayName: "GitLab",
            message: message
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
        let user = try await fetchUser(connection: connection, token: token, http: http)
        let relations = watch.focus.relations
        var mergeRequests: [GitLabMergeRequest] = []

        if relations.contains(.author) {
            mergeRequests += try await fetchMergeRequests(
                connection: connection,
                token: token,
                http: http,
                query: [URLQueryItem(name: "author_id", value: String(user.id))]
            )
        }
        if relations.contains(.assignee) {
            mergeRequests += try await fetchMergeRequests(
                connection: connection,
                token: token,
                http: http,
                query: [URLQueryItem(name: "assignee_id", value: String(user.id))]
            )
        }
        if relations.contains(.reviewer) {
            mergeRequests += try await fetchMergeRequests(
                connection: connection,
                token: token,
                http: http,
                query: [URLQueryItem(name: "reviewer_id", value: String(user.id))]
            )
        }

        let unique = Dictionary(grouping: mergeRequests, by: { "\($0.projectID):\($0.iid)" })
            .compactMap { $0.value.first }
            .sorted { ProviderDateParser.parse($0.updatedAt) > ProviderDateParser.parse($1.updatedAt) }
            .prefix(30)

        var events: [WorkEvent] = []
        for mr in unique {
            events.append(activityEvent(for: mr, providerID: connection.id))
            events += try await noteEvents(
                for: mr,
                connection: connection,
                token: token,
                providerID: connection.id,
                http: http
            )
        }
        return events
    }

    private func fetchUser(connection: ProviderConnection, token: String, http: HTTPClient) async throws -> GitLabUser {
        var request = URLRequest(url: try ProviderRequestBuilder.url(baseURL: connection.baseURL, path: "api/v4/user"))
        request.setJSONHeaders()
        request.setValue(token, forHTTPHeaderField: "PRIVATE-TOKEN")
        let (data, response) = try await http.data(for: request)
        let checked = try ProviderRequestBuilder.checkedData(data, response: response, providerID: connection.id)
        return try JSONDecoder().decode(GitLabUser.self, from: checked)
    }

    private func fetchMergeRequests(
        connection: ProviderConnection,
        token: String,
        http: HTTPClient,
        query: [URLQueryItem]
    ) async throws -> [GitLabMergeRequest] {
        var items = [
            URLQueryItem(name: "scope", value: "all"),
            URLQueryItem(name: "state", value: "opened"),
            URLQueryItem(name: "order_by", value: "updated_at"),
            URLQueryItem(name: "sort", value: "desc"),
            URLQueryItem(name: "per_page", value: "30")
        ]
        items.append(contentsOf: query)

        var request = URLRequest(
            url: try ProviderRequestBuilder.url(
                baseURL: connection.baseURL,
                path: "api/v4/merge_requests",
                queryItems: items
            )
        )
        request.setJSONHeaders()
        request.setValue(token, forHTTPHeaderField: "PRIVATE-TOKEN")

        let (data, response) = try await http.data(for: request)
        let checked = try ProviderRequestBuilder.checkedData(data, response: response, providerID: connection.id)
        return try JSONDecoder().decode([GitLabMergeRequest].self, from: checked)
    }

    private func noteEvents(
        for mr: GitLabMergeRequest,
        connection: ProviderConnection,
        token: String,
        providerID: ProviderID,
        http: HTTPClient
    ) async throws -> [WorkEvent] {
        var request = URLRequest(
            url: try ProviderRequestBuilder.url(
                baseURL: connection.baseURL,
                path: "api/v4/projects/\(mr.projectID)/merge_requests/\(mr.iid)/notes",
                queryItems: [
                    URLQueryItem(name: "sort", value: "desc"),
                    URLQueryItem(name: "order_by", value: "updated_at"),
                    URLQueryItem(name: "per_page", value: "10")
                ]
            )
        )
        request.setJSONHeaders()
        request.setValue(token, forHTTPHeaderField: "PRIVATE-TOKEN")

        let (data, response) = try await http.data(for: request)
        let checked = try ProviderRequestBuilder.checkedData(data, response: response, providerID: providerID)
        let notes = try JSONDecoder().decode([GitLabNote].self, from: checked)

        return notes
            .filter { !$0.system }
            .prefix(5)
            .map { note in
                let updated = ProviderDateParser.parse(note.updatedAt ?? note.createdAt)
                let actor = note.author?.name ?? note.author?.username
                let key = "!\(mr.iid)"
                let item = WorkItem(
                    id: "gitlab-\(mr.projectID)-\(mr.iid)",
                    source: .gitLabMR,
                    key: key,
                    title: mr.title.shortenedForMenu(),
                    status: mr.statusText,
                    activityKind: .reviewerComment,
                    activitySummary: "\(actor ?? "Reviewer") left a comment",
                    actor: actor,
                    updatedAt: updated,
                    url: URL(string: mr.webURL) ?? URL(string: "https://gitlab.com")!,
                    unreadCount: 1,
                    urgency: mr.urgency
                )
                return WorkEvent(
                    id: "gitlab-note-\(mr.projectID)-\(mr.iid)-\(note.id)",
                    providerID: providerID,
                    item: item,
                    occurredAt: updated,
                    summary: item.activitySummary
                )
            }
    }

    private func activityEvent(for mr: GitLabMergeRequest, providerID: ProviderID) -> WorkEvent {
        let updated = ProviderDateParser.parse(mr.updatedAt)
        let item = WorkItem(
            id: "gitlab-\(mr.projectID)-\(mr.iid)",
            source: .gitLabMR,
            key: "!\(mr.iid)",
            title: mr.title.shortenedForMenu(),
            status: mr.statusText,
            activityKind: mr.pipelineStatus == "failed" ? .mergeRequestPipelineChanged : .mergeRequestActivity,
            activitySummary: mr.pipelineStatus == "failed" ? "Pipeline failed" : "MR activity changed",
            actor: mr.author?.name ?? mr.author?.username,
            updatedAt: updated,
            url: URL(string: mr.webURL) ?? URL(string: "https://gitlab.com")!,
            unreadCount: 1,
            urgency: mr.urgency
        )
        return WorkEvent(
            id: "gitlab-mr-\(mr.projectID)-\(mr.iid)-\(mr.updatedAt ?? "")-\(mr.pipelineStatus ?? "")",
            providerID: providerID,
            item: item,
            occurredAt: updated,
            summary: item.activitySummary
        )
    }
}

private struct GitLabUser: Decodable {
    let id: Int
    let username: String
    let name: String?
    let email: String?
}

private struct GitLabMergeRequest: Decodable {
    let id: Int
    let iid: Int
    let projectID: Int
    let title: String
    let state: String
    let webURL: String
    let updatedAt: String?
    let detailedMergeStatus: String?
    let mergeStatus: String?
    let draft: Bool?
    let workInProgress: Bool?
    let author: GitLabUser?
    let headPipeline: GitLabPipeline?

    enum CodingKeys: String, CodingKey {
        case id
        case iid
        case projectID = "project_id"
        case title
        case state
        case webURL = "web_url"
        case updatedAt = "updated_at"
        case detailedMergeStatus = "detailed_merge_status"
        case mergeStatus = "merge_status"
        case draft
        case workInProgress = "work_in_progress"
        case author
        case headPipeline = "head_pipeline"
    }

    var pipelineStatus: String? {
        headPipeline?.status
    }

    var statusText: String {
        if pipelineStatus == "failed" {
            return "Pipeline Failed"
        }
        if detailedMergeStatus == "not_approved" {
            return "Review"
        }
        if draft == true || workInProgress == true {
            return "Draft"
        }
        return state.capitalized
    }

    var urgency: WorkUrgency {
        pipelineStatus == "failed" || detailedMergeStatus == "not_approved" ? .high : .normal
    }
}

private struct GitLabPipeline: Decodable {
    let status: String?
}

private struct GitLabNote: Decodable {
    let id: Int
    let body: String?
    let system: Bool
    let createdAt: String?
    let updatedAt: String?
    let author: GitLabUser?

    enum CodingKeys: String, CodingKey {
        case id
        case body
        case system
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case author
    }
}
