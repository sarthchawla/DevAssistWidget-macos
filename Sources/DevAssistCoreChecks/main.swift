import DevAssistCore
import Foundation

@main
struct DevAssistCoreChecks {
    static func main() async throws {
        try checkDefaultSpecFocusRules()
        try await checkEngineDedupesEventsThroughCheckpoints()
        try await checkCoalescedRoutesLimitNotifications()
        try await checkGitLabValidationReadsCurrentUser()
        try await checkJiraValidationSupportsEmailTokenAuth()
        try await checkJiraEventsUseSearchJQLEndpoint()
        print("DevAssistCoreChecks passed")
    }

    static func checkDefaultSpecFocusRules() throws {
        let spec = DevAssistFixtures.defaultSpec(
            gitLabURL: URL(string: "https://gitlab.example.com")!,
            jiraURL: URL(string: "https://jira.example.com")!,
            email: "me@example.com",
            jiraAuthMode: .emailToken
        )

        try expect(spec.watches.count == 2, "expected two default watches")
        try expect(spec.watches[0].focus.relations.contains(.reviewer), "expected GitLab reviewer focus")
        try expect(spec.watches[0].focus.relations.contains(.mentioned), "expected GitLab mentioned focus")
        try expect(spec.watches[1].focus.relations.contains(.assignee), "expected Jira assignee focus")
        try expect(spec.routes.first?.template == .privateSummary, "expected private notification template")
    }

    static func checkEngineDedupesEventsThroughCheckpoints() async throws {
        let event = WorkEvent.sample(id: "event-1")
        let provider = FakeProvider(kind: .gitLab, events: [event])
        let sink = RecordingSink()
        let engine = MonitorEngine(
            registry: ProviderRegistry([provider]),
            sinks: SinkRegistry([sink]),
            secrets: InMemorySecretStore(),
            checkpoints: InMemoryCheckpointStore(),
            http: StubHTTPClient()
        )
        let spec = MonitorSpec.singleGitLabWatch()

        let first = await engine.refresh(spec, notify: true)
        let second = await engine.refresh(spec, notify: true)

        try expect(first.events.map(\.id) == ["event-1"], "expected first refresh to return event")
        try expect(second.events.isEmpty, "expected checkpoint to dedupe second refresh")
        try expect(second.items.map(\.id) == ["item-event-1"], "expected current item to remain visible after dedupe")
        let delivered = await sink.deliveredIDs()
        try expect(delivered == ["event-1"], "expected one notification delivery")
    }

    static func checkCoalescedRoutesLimitNotifications() async throws {
        let events = (0..<8).map { WorkEvent.sample(id: "event-\($0)", minutesAgo: $0) }
        let provider = FakeProvider(kind: .gitLab, events: events)
        let sink = RecordingSink()
        let engine = MonitorEngine(
            registry: ProviderRegistry([provider]),
            sinks: SinkRegistry([sink]),
            secrets: InMemorySecretStore(),
            checkpoints: InMemoryCheckpointStore(),
            http: StubHTTPClient()
        )

        _ = await engine.refresh(.singleGitLabWatch(), notify: true)

        let delivered = await sink.deliveredIDs()
        try expect(delivered.count == 5, "expected coalescing to deliver five notifications")
    }

    static func checkGitLabValidationReadsCurrentUser() async throws {
        let http = RoutingHTTPClient(routes: [
            "/api/v4/user": #"{"id":42,"username":"me","name":"Me User","email":"me@example.com"}"#
        ])
        let provider = GitLabProvider()
        let validation = try await provider.validate(
            ProviderConnection(
                id: "gitlab",
                kind: .gitLab,
                baseURL: URL(string: "https://gitlab.example.com")!,
                credential: .apiToken("token")
            ),
            principal: Principal(email: "me@example.com"),
            secrets: InMemorySecretStore(),
            http: http
        )

        try expect(validation.state == .connected, "expected GitLab validation connected")
        try expect(validation.message.contains("Me User"), "expected GitLab display name")
    }

    static func checkJiraValidationSupportsEmailTokenAuth() async throws {
        let http = RoutingHTTPClient(routes: [
            "/rest/api/3/myself": #"{"displayName":"Me User","emailAddress":"me@example.com"}"#
        ])
        let provider = JiraProvider()
        let validation = try await provider.validate(
            ProviderConnection(
                id: "jira",
                kind: .jira,
                baseURL: URL(string: "https://jira.example.com")!,
                credential: .apiToken("token"),
                jiraAuthMode: .emailToken
            ),
            principal: Principal(email: "me@example.com"),
            secrets: InMemorySecretStore(),
            http: http
        )

        try expect(validation.state == .connected, "expected Jira validation connected")
        let usedBasicAuth = await http.lastAuthorizationHasBasicPrefix()
        try expect(usedBasicAuth, "expected Jira Basic auth")
    }

    static func checkJiraEventsUseSearchJQLEndpoint() async throws {
        let longTitle = "PTATPA issue title that should stay complete for the row layout instead of being shortened in the data model"
        let http = RoutingHTTPClient(routes: [
            "/rest/api/3/search/jql": """
            {
              "isLast": true,
              "issues": [
                {
                  "id": "10001",
                  "key": "PTATPA-1",
                  "self": "https://jira.example.com/rest/api/3/issue/10001",
                  "fields": {
                    "summary": "\(longTitle)",
                    "status": { "name": "In Progress" },
                    "updated": "2026-07-02T17:51:14.550+0700",
                    "comment": { "comments": [] },
                    "assignee": { "displayName": "Me User", "emailAddress": "me@example.com" },
                    "reporter": { "displayName": "Reporter", "emailAddress": "reporter@example.com" }
                  }
                }
              ]
            }
            """
        ])
        let provider = JiraProvider()
        let events = try await provider.events(
            for: .jiraWatch(),
            connection: ProviderConnection(
                id: "jira",
                kind: .jira,
                baseURL: URL(string: "https://jira.example.com")!,
                credential: .apiToken("token"),
                jiraAuthMode: .emailToken
            ),
            principal: Principal(email: "me@example.com"),
            checkpoint: Checkpoint(),
            secrets: InMemorySecretStore(),
            http: http
        )

        try expect(events.count == 1, "expected one Jira event")
        let lastPath = await http.lastPath()
        try expect(lastPath == "/rest/api/3/search/jql", "expected Jira enhanced search endpoint")
        try expect(events[0].item.title == longTitle, "expected full Jira title in data model")
        try expect(events[0].item.url.absoluteString == "https://jira.example.com/browse/PTATPA-1", "expected Jira browse URL")
    }

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        if !condition() {
            throw CheckFailure(message)
        }
    }

}

struct CheckFailure: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}

private struct FakeProvider: WorkSignalProvider {
    let kind: ProviderKind
    let events: [WorkEvent]

    func validate(
        _ connection: ProviderConnection,
        principal: Principal,
        secrets: SecretStore,
        http: HTTPClient
    ) async throws -> ProviderValidation {
        ProviderValidation(providerID: connection.id, state: .connected, displayName: kind.displayName, message: "ok")
    }

    func events(
        for watch: WatchRule,
        connection: ProviderConnection,
        principal: Principal,
        checkpoint: Checkpoint,
        secrets: SecretStore,
        http: HTTPClient
    ) async throws -> [WorkEvent] {
        events
    }
}

private actor RecordingSink: NotificationSink {
    nonisolated let sink: SinkRef = .macOSNotification
    private var ids: [String] = []

    func deliver(_ event: WorkEvent, using template: NotificationTemplate) async throws {
        ids.append(event.id)
    }

    func deliveredIDs() -> [String] {
        ids
    }
}

private struct StubHTTPClient: HTTPClient {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: nil
        )!
        return (Data("{}".utf8), response)
    }
}

private actor RoutingHTTPClient: HTTPClient {
    private let routes: [String: String]
    private var lastAuthorization: String?
    private var lastRequestPath: String?

    init(routes: [String: String]) {
        self.routes = routes
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lastAuthorization = request.value(forHTTPHeaderField: "Authorization")
        let path = request.url?.path ?? ""
        lastRequestPath = path
        let body = routes[path] ?? "{}"
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: routes[path] == nil ? 404 : 200,
            httpVersion: nil,
            headerFields: nil
        )!
        return (Data(body.utf8), response)
    }

    func lastAuthorizationHasBasicPrefix() -> Bool {
        lastAuthorization?.hasPrefix("Basic ") == true
    }

    func lastPath() -> String? {
        lastRequestPath
    }
}

private extension MonitorSpec {
    static func singleGitLabWatch() -> MonitorSpec {
        MonitorSpec(
            principal: Principal(email: "me@example.com"),
            connections: [
                ProviderConnection(
                    id: "gitlab",
                    kind: .gitLab,
                    baseURL: URL(string: "https://gitlab.example.com")!,
                    credential: .apiToken("token")
                )
            ],
            watches: [
                WatchRule(
                    id: "gitlab-watch",
                    source: ResourceSelector(connectionID: "gitlab", resourceKinds: [.mergeRequest]),
                    focus: FocusPolicy(relations: [.author, .reviewer]),
                    events: EventMatcher(patterns: ["gitlab.mr.*"]),
                    routeTo: ["desktop"]
                )
            ],
            routes: [
                NotificationRoute(
                    id: "desktop",
                    sink: .macOSNotification,
                    throttle: .coalesce(seconds: 60),
                    template: .privateSummary
                )
            ]
        )
    }
}

private extension WatchRule {
    static func jiraWatch() -> WatchRule {
        WatchRule(
            id: "jira-watch",
            source: ResourceSelector(connectionID: "jira", resourceKinds: [.jiraIssue]),
            focus: FocusPolicy(relations: [.assignee, .reporter, .watcher]),
            events: EventMatcher(patterns: ["jira.issue.*"]),
            routeTo: ["desktop"]
        )
    }
}

private extension WorkEvent {
    static func sample(id: String, minutesAgo: Int = 0) -> WorkEvent {
        let date = Date().addingTimeInterval(Double(-minutesAgo * 60))
        let item = WorkItem(
            id: "item-\(id)",
            source: .gitLabMR,
            key: "!\(id)",
            title: "Sample MR",
            status: "Review",
            activityKind: .reviewerComment,
            activitySummary: "Reviewer comment",
            updatedAt: date,
            url: URL(string: "https://gitlab.example.com/mr/\(id)")!,
            unreadCount: 1
        )
        return WorkEvent(
            id: id,
            providerID: "gitlab",
            item: item,
            occurredAt: date,
            summary: "Reviewer comment"
        )
    }
}
