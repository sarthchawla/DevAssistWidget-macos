import DevAssistCore
import Foundation
@preconcurrency import UserNotifications

public struct MacOSNotificationSink: NotificationSink {
    public let sink: SinkRef = .macOSNotification

    public init() {}

    public func deliver(_ event: WorkEvent, using template: NotificationTemplate) async throws {
        let center = UNUserNotificationCenter.current()
        let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
        guard granted else { return }

        let showNumber = UserDefaults.standard.object(forKey: AppSettingsStore.Keys.showNotificationNumber) == nil
            ? true
            : UserDefaults.standard.bool(forKey: AppSettingsStore.Keys.showNotificationNumber)

        let content = UNMutableNotificationContent()
        content.title = showNumber ? "1 \(event.item.source.notificationTitle)" : event.item.source.notificationTitle
        content.body = body(for: event, template: template)
        content.sound = .default
        if showNumber {
            content.badge = 1
        }
        content.userInfo = [
            "itemID": event.item.id,
            "url": event.item.url.absoluteString
        ]

        let request = UNNotificationRequest(
            identifier: event.id,
            content: content,
            trigger: nil
        )
        try await center.add(request)
    }

    private func body(for event: WorkEvent, template: NotificationTemplate) -> String {
        switch template {
        case .default:
            return "\(event.item.key): \(event.summary)"
        case .privateSummary:
            return "\(event.item.key) has new \(event.item.activityKind.privateLabel)"
        }
    }
}

private extension WorkItemSource {
    var notificationTitle: String {
        switch self {
        case .gitLabMR:
            return "GitLab MR update"
        case .jiraIssue:
            return "Jira issue update"
        }
    }
}

private extension ActivityKind {
    var privateLabel: String {
        switch self {
        case .reviewerComment:
            return "review activity"
        case .mergeRequestStatusChanged:
            return "MR status"
        case .mergeRequestPipelineChanged:
            return "pipeline activity"
        case .mergeRequestActivity:
            return "MR activity"
        case .jiraStatusChanged:
            return "Jira status"
        case .jiraCommentOrUpdate:
            return "Jira activity"
        }
    }
}
