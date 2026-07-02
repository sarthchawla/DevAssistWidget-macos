import Foundation

public actor MonitorEngine {
    private let registry: ProviderRegistry
    private let sinks: SinkRegistry
    private let secrets: SecretStore
    private let checkpoints: CheckpointStore
    private let http: HTTPClient
    private var sessions: [UUID: Task<Void, Never>] = [:]

    public init(
        registry: ProviderRegistry,
        sinks: SinkRegistry,
        secrets: SecretStore,
        checkpoints: CheckpointStore,
        http: HTTPClient = URLSessionHTTPClient()
    ) {
        self.registry = registry
        self.sinks = sinks
        self.secrets = secrets
        self.checkpoints = checkpoints
        self.http = http
    }

    public func start(_ spec: MonitorSpec) async throws -> MonitorSession {
        let session = MonitorSession()
        let interval = max(30, spec.pollingInterval)

        sessions[session.id] = Task { [weak self] in
            while !Task.isCancelled {
                _ = await self?.refresh(spec, notify: true)
                try? await Task.sleep(for: .seconds(interval))
            }
        }

        return session
    }

    public func stop(_ sessionID: MonitorSession.ID) async {
        sessions[sessionID]?.cancel()
        sessions.removeValue(forKey: sessionID)
    }

    public func stopAll() async {
        sessions.values.forEach { $0.cancel() }
        sessions.removeAll()
    }

    @discardableResult
    public func refresh(_ spec: MonitorSpec, notify: Bool = true) async -> MonitorRefreshResult {
        var events: [WorkEvent] = []
        var fetchedEvents: [WorkEvent] = []
        var validations: [ProviderValidation] = []
        var errors: [MonitorError] = []

        for connection in spec.connections {
            guard let provider = registry.provider(for: connection.kind) else {
                errors.append(.missingProvider(connection.kind))
                continue
            }
            do {
                let validation = try await provider.validate(
                    connection,
                    principal: spec.principal,
                    secrets: secrets,
                    http: http
                )
                validations.append(validation)
            } catch {
                validations.append(
                    ProviderValidation(
                        providerID: connection.id,
                        state: .failed,
                        displayName: connection.kind.displayName,
                        message: String(describing: error)
                    )
                )
            }
        }

        for watch in spec.watches {
            guard let connection = spec.connections.first(where: { $0.id == watch.source.connectionID }) else {
                errors.append(.missingConnection(watch.source.connectionID))
                continue
            }
            guard let provider = registry.provider(for: connection.kind) else {
                errors.append(.missingProvider(connection.kind))
                continue
            }

            do {
                let checkpoint = try await checkpoints.load(ruleID: watch.id)
                let fetched = try await provider.events(
                    for: watch,
                    connection: connection,
                    principal: spec.principal,
                    checkpoint: checkpoint,
                    secrets: secrets,
                    http: http
                )
                fetchedEvents.append(contentsOf: fetched)
                let fresh = fetched
                    .filter { !checkpoint.contains($0.id) }
                    .sorted { $0.occurredAt > $1.occurredAt }

                try await checkpoints.save(checkpoint.merging(events: fresh), ruleID: watch.id)
                events.append(contentsOf: fresh)

                if notify {
                    await deliver(fresh, for: watch, spec: spec)
                }
            } catch let monitorError as MonitorError {
                errors.append(monitorError)
            } catch {
                errors.append(.provider(connection.id, String(describing: error)))
            }
        }

        return MonitorRefreshResult(
            items: currentItems(from: fetchedEvents),
            events: events.sorted { $0.occurredAt > $1.occurredAt },
            validations: validations,
            errors: errors
        )
    }

    private func currentItems(from events: [WorkEvent]) -> [WorkItem] {
        var byID: [String: WorkItem] = [:]
        for event in events {
            var item = event.item
            item.unreadCount = 0
            if let existing = byID[item.id], existing.updatedAt >= item.updatedAt {
                continue
            }
            byID[item.id] = item
        }
        return byID.values.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func deliver(_ events: [WorkEvent], for watch: WatchRule, spec: MonitorSpec) async {
        guard !events.isEmpty else { return }

        let routeIDs = Set(watch.routeTo)
        let routes = spec.routes.filter { routeIDs.contains($0.id) }

        for route in routes {
            guard let sink = sinks.sink(for: route.sink) else { continue }
            let deliverableEvents = throttle(events, policy: route.throttle)
            for event in deliverableEvents {
                try? await sink.deliver(event, using: route.template)
            }
        }
    }

    private func throttle(_ events: [WorkEvent], policy: ThrottlePolicy) -> [WorkEvent] {
        switch policy {
        case .immediate:
            return events
        case .coalesce:
            return Array(events.prefix(5))
        }
    }
}

public extension ProviderKind {
    var displayName: String {
        switch self {
        case .gitLab:
            return "GitLab"
        case .jira:
            return "Jira"
        }
    }
}
