import Foundation

public enum DevAssistFixtures {
    public static func sampleItems(now: Date = Date()) -> [WorkItem] {
        [
            WorkItem(
                id: "sample-gitlab-1287",
                source: .gitLabMR,
                key: "!1287",
                title: "Update user onboarding flow",
                status: "Review",
                activityKind: .reviewerComment,
                activitySummary: "Reviewer comment",
                actor: "@jdoe",
                updatedAt: now.addingTimeInterval(-120),
                url: URL(string: "https://gitlab.com/example/project/-/merge_requests/1287")!,
                unreadCount: 1,
                urgency: .high
            ),
            WorkItem(
                id: "sample-jira-1234",
                source: .jiraIssue,
                key: "PROJ-1234",
                title: "Checkout fails on Safari",
                status: "In Review",
                activityKind: .jiraStatusChanged,
                activitySummary: "Status changed to In Review",
                updatedAt: now.addingTimeInterval(-900),
                url: URL(string: "https://jira.example.com/browse/PROJ-1234")!,
                unreadCount: 1,
                urgency: .normal
            ),
            WorkItem(
                id: "sample-gitlab-1281",
                source: .gitLabMR,
                key: "!1281",
                title: "Fix N+1 query in projects API",
                status: "Changes Requested",
                activityKind: .reviewerComment,
                activitySummary: "Requested changes",
                actor: "@sarah",
                updatedAt: now.addingTimeInterval(-3_600),
                url: URL(string: "https://gitlab.com/example/project/-/merge_requests/1281")!,
                unreadCount: 1,
                urgency: .high
            ),
            WorkItem(
                id: "sample-jira-1201",
                source: .jiraIssue,
                key: "PROJ-1201",
                title: "Add bulk export for reports",
                status: "In Progress",
                activityKind: .jiraCommentOrUpdate,
                activitySummary: "Comment added",
                actor: "@mike",
                updatedAt: now.addingTimeInterval(-7_200),
                url: URL(string: "https://jira.example.com/browse/PROJ-1201")!,
                unreadCount: 1,
                urgency: .normal
            ),
            WorkItem(
                id: "sample-gitlab-1269",
                source: .gitLabMR,
                key: "!1269",
                title: "Bump dependency versions",
                status: "Pipeline Failed",
                activityKind: .mergeRequestPipelineChanged,
                activitySummary: "Pipeline failed",
                updatedAt: now.addingTimeInterval(-86_400),
                url: URL(string: "https://gitlab.com/example/project/-/merge_requests/1269")!,
                unreadCount: 1,
                urgency: .high
            )
        ]
    }

    public static func defaultSpec(
        gitLabURL: URL,
        jiraURL: URL,
        email: String,
        jiraAuthMode: JiraAuthMode,
        notificationTemplate: NotificationTemplate = .privateSummary,
        pollingInterval: TimeInterval = 120
    ) -> MonitorSpec {
        MonitorSpec(
            principal: Principal(email: email),
            connections: [
                ProviderConnection(
                    id: "gitlab",
                    kind: .gitLab,
                    baseURL: gitLabURL,
                    credential: .keychainReference("gitlab-token")
                ),
                ProviderConnection(
                    id: "jira",
                    kind: .jira,
                    baseURL: jiraURL,
                    credential: .keychainReference("jira-token"),
                    jiraAuthMode: jiraAuthMode
                )
            ],
            watches: [
                WatchRule(
                    id: "my-merge-requests",
                    source: ResourceSelector(connectionID: "gitlab", resourceKinds: [.mergeRequest]),
                    focus: FocusPolicy(relations: [.author, .assignee, .reviewer, .mentioned]),
                    events: EventMatcher(patterns: [
                        "gitlab.mr.review_comment.created",
                        "gitlab.mr.activity.*",
                        "gitlab.mr.status.changed",
                        "gitlab.mr.pipeline.changed"
                    ]),
                    routeTo: ["desktop"]
                ),
                WatchRule(
                    id: "my-jira-tickets",
                    source: ResourceSelector(connectionID: "jira", resourceKinds: [.jiraIssue]),
                    focus: FocusPolicy(relations: [.assignee, .reporter, .watcher, .mentioned]),
                    events: EventMatcher(patterns: [
                        "jira.issue.status.changed",
                        "jira.issue.activity.*"
                    ]),
                    routeTo: ["desktop"]
                )
            ],
            routes: [
                NotificationRoute(
                    id: "desktop",
                    sink: .macOSNotification,
                    throttle: .coalesce(seconds: 60),
                    template: notificationTemplate
                )
            ],
            pollingInterval: pollingInterval
        )
    }
}
