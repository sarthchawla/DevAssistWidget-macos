import AppKit
import DevAssistCore
import Foundation
import Observation
import OSLog

@MainActor
@Observable
final class AppModel {
    enum InboxFilter: String, CaseIterable, Identifiable {
        case needsAttention = "Needs Attention"
        case mergeRequests = "MRs"
        case jira = "Jira"
        case snoozed = "Snoozed"

        var id: String { rawValue }

        var menuTitle: String {
            switch self {
            case .needsAttention:
                return "Attention"
            case .mergeRequests:
                return "MRs"
            case .jira:
                return "Jira"
            case .snoozed:
                return "Snoozed"
            }
        }
    }

    enum SourceScope: String, CaseIterable, Identifiable {
        case all = "All"
        case gitLab = "GitLab"
        case jira = "Jira"

        var id: String { rawValue }
    }

    var settings: AppSettingsStore

    var items: [WorkItem]
    var validations: [ProviderID: ProviderValidation] = [:]
    var selectedSourceScope: SourceScope = .all
    var selectedFilter: InboxFilter = .needsAttention
    var isPaused = false
    var isRefreshing = false
    var statusMessage = "All caught up"
    var lastRefresh: Date?

    @ObservationIgnored private let engine: MonitorEngine
    @ObservationIgnored private let secrets: SecretStore
    @ObservationIgnored private var pollingTask: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(subsystem: "com.sarthchawla.DevAssistWidget", category: "AppModel")

    init(
        settings: AppSettingsStore,
        engine: MonitorEngine,
        secrets: SecretStore,
        items: [WorkItem] = DevAssistFixtures.sampleItems()
    ) {
        self.settings = settings
        self.engine = engine
        self.secrets = secrets
        self.items = items
        if settings.hasMinimumConfiguration {
            statusMessage = "Ready to sync"
        } else {
            statusMessage = "Configure accounts"
        }
    }

    static func live() -> AppModel {
        let secrets = KeychainSecretStore()
        let engine = MonitorEngine(
            registry: ProviderRegistry([GitLabProvider(), JiraProvider()]),
            sinks: SinkRegistry([MacOSNotificationSink()]),
            secrets: secrets,
            checkpoints: FileCheckpointStore()
        )
        return AppModel(settings: AppSettingsStore(), engine: engine, secrets: secrets)
    }

    var menuBarSymbol: String {
        "curlybraces"
    }

    var unreadCount: Int {
        items.reduce(0) { $0 + max(0, $1.unreadCount) }
    }

    var totalItemCount: Int {
        items.filter { !$0.isSnoozed }.count
    }

    var gitLabItemCount: Int {
        items.filter { $0.source == .gitLabMR && !$0.isSnoozed }.count
    }

    var jiraItemCount: Int {
        items.filter { $0.source == .jiraIssue && !$0.isSnoozed }.count
    }

    var badgeCount: Int {
        switch settings.badgeContentMode {
        case .off:
            return 0
        case .gitLab:
            return gitLabItemCount
        case .jira:
            return jiraItemCount
        case .both:
            return totalItemCount
        }
    }

    var menuBarBadgeText: String? {
        guard settings.badgeContentMode != .off, settings.showBadgeNumber, badgeCount > 0 else {
            return nil
        }
        return badgeCount > 99 ? "99+" : String(badgeCount)
    }

    var gitLabValidation: ProviderValidation {
        validations["gitlab"] ?? ProviderValidation(
            providerID: "gitlab",
            state: settings.gitLabTokenConfigured ? .degraded : .notConfigured,
            displayName: "GitLab",
            message: settings.gitLabTokenConfigured ? "Not validated" : "Missing token"
        )
    }

    var jiraValidation: ProviderValidation {
        validations["jira"] ?? ProviderValidation(
            providerID: "jira",
            state: settings.jiraTokenConfigured ? .degraded : .notConfigured,
            displayName: "Jira",
            message: settings.jiraTokenConfigured ? "Not validated" : "Missing token"
        )
    }

    var filteredItems: [WorkItem] {
        let base = sourceScopedItems.sorted { $0.updatedAt > $1.updatedAt }
        switch selectedFilter {
        case .needsAttention:
            return base.filter { !$0.isSnoozed && ($0.unreadCount > 0 || $0.urgency == .high) }
        case .mergeRequests:
            return base.filter { $0.source == .gitLabMR && !$0.isSnoozed }
        case .jira:
            return base.filter { $0.source == .jiraIssue && !$0.isSnoozed }
        case .snoozed:
            return base.filter(\.isSnoozed)
        }
    }

    var sourceScopedItems: [WorkItem] {
        switch selectedSourceScope {
        case .all:
            return items
        case .gitLab:
            return items.filter { $0.source == .gitLabMR }
        case .jira:
            return items.filter { $0.source == .jiraIssue }
        }
    }

    func count(for filter: InboxFilter) -> Int {
        let scopedItems = sourceScopedItems
        switch filter {
        case .needsAttention:
            return scopedItems.filter { !$0.isSnoozed && ($0.unreadCount > 0 || $0.urgency == .high) }.count
        case .mergeRequests:
            return scopedItems.filter { $0.source == .gitLabMR && !$0.isSnoozed }.count
        case .jira:
            return scopedItems.filter { $0.source == .jiraIssue && !$0.isSnoozed }.count
        case .snoozed:
            return scopedItems.filter(\.isSnoozed).count
        }
    }

    func count(for scope: SourceScope) -> Int {
        switch scope {
        case .all:
            return totalItemCount
        case .gitLab:
            return gitLabItemCount
        case .jira:
            return jiraItemCount
        }
    }

    func selectSourceScope(_ scope: SourceScope) {
        selectedSourceScope = scope
        if scope == .gitLab, selectedFilter == .jira {
            selectedFilter = .mergeRequests
        }
        if scope == .jira, selectedFilter == .mergeRequests {
            selectedFilter = .jira
        }
    }

    func selectFilter(_ filter: InboxFilter) {
        selectedFilter = filter
        if filter == .mergeRequests, selectedSourceScope == .jira {
            selectedSourceScope = .gitLab
        }
        if filter == .jira, selectedSourceScope == .gitLab {
            selectedSourceScope = .jira
        }
    }

    func startPollingIfConfigured() {
        guard settings.hasMinimumConfiguration else { return }
        guard pollingTask == nil else { return }
        isPaused = false
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshNow()
                let interval = self?.settings.pollingInterval ?? 120
                try? await Task.sleep(for: .seconds(max(30, interval)))
            }
        }
    }

    func togglePaused() {
        isPaused.toggle()
        if isPaused {
            pollingTask?.cancel()
            pollingTask = nil
            statusMessage = "Monitoring paused"
            logger.info("Monitoring paused")
        } else {
            statusMessage = "Monitoring resumed"
            logger.info("Monitoring resumed")
            startPollingIfConfigured()
        }
    }

    func refreshNow() async {
        guard settings.hasMinimumConfiguration else {
            statusMessage = "Open settings to connect"
            return
        }
        guard let spec = monitorSpec() else {
            statusMessage = "Invalid settings"
            return
        }

        isRefreshing = true
        logger.info("Refresh started")
        let result = await engine.refresh(spec, notify: true)
        isRefreshing = false
        lastRefresh = Date()

        for validation in result.validations {
            validations[validation.providerID] = validation
        }

        if !result.items.isEmpty || !result.events.isEmpty {
            sync(items: result.items, freshEvents: result.events)
        }

        if !result.errors.isEmpty && (!result.items.isEmpty || !result.events.isEmpty) {
            let syncedCount = result.items.count
            statusMessage = "Synced \(syncedCount) items, with errors"
        } else if !result.events.isEmpty {
            statusMessage = "\(result.events.count) new updates"
        } else if !result.items.isEmpty {
            statusMessage = "Synced \(result.items.count) items"
        } else if let firstError = result.errors.first {
            statusMessage = firstError.displayMessage
        } else {
            statusMessage = "All caught up"
        }
        logger.info("Refresh finished with \(result.events.count, privacy: .public) events")
    }

    func validateNow() async {
        guard let spec = monitorSpec() else {
            statusMessage = "Complete settings first"
            return
        }
        isRefreshing = true
        let result = await engine.refresh(spec, notify: false)
        isRefreshing = false
        for validation in result.validations {
            validations[validation.providerID] = validation
        }
        statusMessage = result.errors.first?.displayMessage ?? "Validation complete"
    }

    func saveSettings(gitLabToken: String, jiraToken: String) async throws {
        if !gitLabToken.isEmpty {
            try await secrets.store(gitLabToken, for: "gitlab-token")
            settings.gitLabTokenConfigured = true
        }
        if !jiraToken.isEmpty {
            try await secrets.store(jiraToken, for: "jira-token")
            settings.jiraTokenConfigured = true
        }
        statusMessage = settings.hasMinimumConfiguration ? "Ready to sync" : "Saved settings"
        startPollingIfConfigured()
    }

    func markSeen(_ item: WorkItem) {
        update(item) { $0.unreadCount = 0 }
    }

    func markAllSeen() {
        items = items.map {
            var next = $0
            next.unreadCount = 0
            return next
        }
        statusMessage = "Marked all seen"
    }

    func snooze(_ item: WorkItem) {
        update(item) { $0.isSnoozed = true }
        statusMessage = "Snoozed \(item.key)"
    }

    func unsnooze(_ item: WorkItem) {
        update(item) { $0.isSnoozed = false }
        statusMessage = "Unsnoozed \(item.key)"
    }

    func open(_ item: WorkItem) {
        NSWorkspace.shared.open(item.url)
        markSeen(item)
    }

    func copyLink(_ item: WorkItem) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.url.absoluteString, forType: .string)
        statusMessage = "Copied \(item.key)"
    }

    private func update(_ item: WorkItem, mutation: (inout WorkItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        mutation(&items[index])
    }

    private func sync(items currentItems: [WorkItem], freshEvents: [WorkEvent]) {
        var existingByID: [String: WorkItem] = [:]
        for item in items {
            existingByID[item.id] = item
        }
        let freshCounts = Dictionary(grouping: freshEvents, by: { $0.item.id }).mapValues(\.count)
        let liveItems = currentItems.isEmpty ? freshEvents.map(\.item) : currentItems

        var nextItems: [WorkItem] = []
        var seenLiveIDs = Set<String>()

        for item in liveItems {
            var next = item
            let existing = existingByID[item.id]
            next.unreadCount = (existing?.unreadCount ?? 0) + (freshCounts[item.id] ?? 0)
            next.isSnoozed = existing?.isSnoozed ?? item.isSnoozed
            nextItems.append(next)
            seenLiveIDs.insert(item.id)
        }

        for existing in items where !existing.id.hasPrefix("sample-") && !seenLiveIDs.contains(existing.id) {
            nextItems.append(existing)
        }

        self.items = latestItems(nextItems)
    }

    private func latestItems(_ items: [WorkItem]) -> [WorkItem] {
        var byID: [String: WorkItem] = [:]
        for item in items {
            if let existing = byID[item.id], existing.updatedAt >= item.updatedAt {
                continue
            }
            byID[item.id] = item
        }
        return byID.values.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func monitorSpec() -> MonitorSpec? {
        guard let gitLabURL = settings.gitLabURL,
              let jiraURL = settings.jiraURL,
              !settings.userEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return DevAssistFixtures.defaultSpec(
            gitLabURL: gitLabURL,
            jiraURL: jiraURL,
            email: settings.userEmail.trimmingCharacters(in: .whitespacesAndNewlines),
            jiraAuthMode: settings.jiraAuthMode,
            notificationTemplate: settings.includePrivateDetails ? .default : .privateSummary,
            pollingInterval: settings.pollingInterval
        )
    }
}

private extension MonitorError {
    var displayMessage: String {
        switch self {
        case .missingProvider(let kind):
            return "Missing \(kind.displayName) provider"
        case .missingConnection(let id):
            return "Missing \(id) connection"
        case .missingToken(let id):
            return "Missing \(id) token"
        case .invalidURL:
            return "Invalid URL"
        case .httpStatus(let status, _):
            return "HTTP \(status)"
        case .decoding:
            return "Could not read response"
        case .provider(let id, let message):
            return "\(id): \(message)"
        }
    }
}
