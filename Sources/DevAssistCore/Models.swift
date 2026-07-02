import Foundation

public typealias ProviderID = String
public typealias RouteID = String
public typealias EventPattern = String

public enum ProviderKind: String, Codable, CaseIterable, Sendable {
    case gitLab
    case jira
}

public enum ResourceKind: String, Codable, CaseIterable, Sendable {
    case mergeRequest
    case jiraIssue
}

public enum CredentialInput: Codable, Equatable, Sendable {
    case apiToken(String)
    case keychainReference(String)
}

public enum JiraAuthMode: String, Codable, CaseIterable, Sendable {
    case emailToken
    case bearerToken
}

public struct Principal: Codable, Equatable, Sendable {
    public var email: String
    public var aliases: [ProviderID: String]

    public init(email: String, aliases: [ProviderID: String] = [:]) {
        self.email = email
        self.aliases = aliases
    }
}

public struct ProviderConnection: Codable, Equatable, Sendable, Identifiable {
    public var id: ProviderID
    public var kind: ProviderKind
    public var baseURL: URL
    public var credential: CredentialInput
    public var jiraAuthMode: JiraAuthMode?

    public init(
        id: ProviderID,
        kind: ProviderKind,
        baseURL: URL,
        credential: CredentialInput,
        jiraAuthMode: JiraAuthMode? = nil
    ) {
        self.id = id
        self.kind = kind
        self.baseURL = baseURL
        self.credential = credential
        self.jiraAuthMode = jiraAuthMode
    }
}

public enum PrincipalRef: String, Codable, Sendable {
    case principal
}

public enum UserRelation: String, Codable, CaseIterable, Sendable {
    case author
    case assignee
    case reviewer
    case reporter
    case watcher
    case mentioned
}

public struct ResourceSelector: Codable, Equatable, Sendable {
    public var connectionID: ProviderID
    public var resourceKinds: Set<ResourceKind>
    public var providerQuery: [String: String]

    public init(
        connectionID: ProviderID,
        resourceKinds: Set<ResourceKind>,
        providerQuery: [String: String] = [:]
    ) {
        self.connectionID = connectionID
        self.resourceKinds = resourceKinds
        self.providerQuery = providerQuery
    }
}

public struct FocusPolicy: Codable, Equatable, Sendable {
    public var user: PrincipalRef
    public var relations: Set<UserRelation>

    public init(user: PrincipalRef = .principal, relations: Set<UserRelation>) {
        self.user = user
        self.relations = relations
    }
}

public struct EventMatcher: Codable, Equatable, Sendable {
    public var patterns: Set<EventPattern>

    public init(patterns: Set<EventPattern>) {
        self.patterns = patterns
    }
}

public struct WatchRule: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var source: ResourceSelector
    public var focus: FocusPolicy
    public var events: EventMatcher
    public var routeTo: [RouteID]

    public init(
        id: String,
        source: ResourceSelector,
        focus: FocusPolicy,
        events: EventMatcher,
        routeTo: [RouteID]
    ) {
        self.id = id
        self.source = source
        self.focus = focus
        self.events = events
        self.routeTo = routeTo
    }
}

public enum SinkRef: String, Codable, Sendable {
    case macOSNotification
}

public enum ThrottlePolicy: Codable, Equatable, Sendable {
    case immediate
    case coalesce(seconds: TimeInterval)
}

public enum NotificationTemplate: String, Codable, Sendable {
    case `default`
    case privateSummary
}

public struct NotificationRoute: Codable, Equatable, Sendable, Identifiable {
    public var id: RouteID
    public var sink: SinkRef
    public var throttle: ThrottlePolicy
    public var template: NotificationTemplate

    public init(
        id: RouteID,
        sink: SinkRef,
        throttle: ThrottlePolicy,
        template: NotificationTemplate
    ) {
        self.id = id
        self.sink = sink
        self.throttle = throttle
        self.template = template
    }
}

public struct MonitorSpec: Codable, Equatable, Sendable {
    public var principal: Principal
    public var connections: [ProviderConnection]
    public var watches: [WatchRule]
    public var routes: [NotificationRoute]
    public var pollingInterval: TimeInterval

    public init(
        principal: Principal,
        connections: [ProviderConnection],
        watches: [WatchRule],
        routes: [NotificationRoute],
        pollingInterval: TimeInterval = 120
    ) {
        self.principal = principal
        self.connections = connections
        self.watches = watches
        self.routes = routes
        self.pollingInterval = pollingInterval
    }
}

public enum WorkItemSource: String, Codable, CaseIterable, Sendable {
    case gitLabMR
    case jiraIssue
}

public enum ActivityKind: String, Codable, CaseIterable, Sendable {
    case reviewerComment
    case mergeRequestStatusChanged
    case mergeRequestPipelineChanged
    case mergeRequestActivity
    case jiraStatusChanged
    case jiraCommentOrUpdate
}

public enum WorkUrgency: String, Codable, Comparable, CaseIterable, Sendable {
    case low
    case normal
    case high

    public static func < (lhs: WorkUrgency, rhs: WorkUrgency) -> Bool {
        Self.allCases.firstIndex(of: lhs)! < Self.allCases.firstIndex(of: rhs)!
    }
}

public struct WorkItem: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var source: WorkItemSource
    public var key: String
    public var title: String
    public var status: String
    public var activityKind: ActivityKind
    public var activitySummary: String
    public var actor: String?
    public var updatedAt: Date
    public var url: URL
    public var unreadCount: Int
    public var isSnoozed: Bool
    public var urgency: WorkUrgency

    public init(
        id: String,
        source: WorkItemSource,
        key: String,
        title: String,
        status: String,
        activityKind: ActivityKind,
        activitySummary: String,
        actor: String? = nil,
        updatedAt: Date,
        url: URL,
        unreadCount: Int = 1,
        isSnoozed: Bool = false,
        urgency: WorkUrgency = .normal
    ) {
        self.id = id
        self.source = source
        self.key = key
        self.title = title
        self.status = status
        self.activityKind = activityKind
        self.activitySummary = activitySummary
        self.actor = actor
        self.updatedAt = updatedAt
        self.url = url
        self.unreadCount = unreadCount
        self.isSnoozed = isSnoozed
        self.urgency = urgency
    }
}

public struct WorkEvent: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var providerID: ProviderID
    public var item: WorkItem
    public var occurredAt: Date
    public var summary: String

    public init(
        id: String,
        providerID: ProviderID,
        item: WorkItem,
        occurredAt: Date,
        summary: String
    ) {
        self.id = id
        self.providerID = providerID
        self.item = item
        self.occurredAt = occurredAt
        self.summary = summary
    }
}

public enum ConnectionState: String, Codable, Sendable {
    case notConfigured
    case validating
    case connected
    case degraded
    case failed
}

public struct ProviderValidation: Codable, Equatable, Sendable {
    public var providerID: ProviderID
    public var state: ConnectionState
    public var displayName: String
    public var message: String

    public init(providerID: ProviderID, state: ConnectionState, displayName: String, message: String) {
        self.providerID = providerID
        self.state = state
        self.displayName = displayName
        self.message = message
    }
}

public struct MonitorSession: Identifiable, Sendable {
    public var id: UUID

    public init(id: UUID = UUID()) {
        self.id = id
    }
}

public struct MonitorRefreshResult: Sendable {
    public var items: [WorkItem]
    public var events: [WorkEvent]
    public var validations: [ProviderValidation]
    public var errors: [MonitorError]

    public init(
        items: [WorkItem] = [],
        events: [WorkEvent],
        validations: [ProviderValidation],
        errors: [MonitorError]
    ) {
        self.items = items
        self.events = events
        self.validations = validations
        self.errors = errors
    }
}

public enum MonitorError: Error, Equatable, Sendable {
    case missingProvider(ProviderKind)
    case missingConnection(ProviderID)
    case missingToken(ProviderID)
    case invalidURL(String)
    case httpStatus(Int, String)
    case decoding(String)
    case provider(ProviderID, String)
}
