import Foundation

public protocol WorkSignalProvider: Sendable {
    var kind: ProviderKind { get }

    func validate(
        _ connection: ProviderConnection,
        principal: Principal,
        secrets: SecretStore,
        http: HTTPClient
    ) async throws -> ProviderValidation

    func events(
        for watch: WatchRule,
        connection: ProviderConnection,
        principal: Principal,
        checkpoint: Checkpoint,
        secrets: SecretStore,
        http: HTTPClient
    ) async throws -> [WorkEvent]
}

public protocol NotificationSink: Sendable {
    var sink: SinkRef { get }
    func deliver(_ event: WorkEvent, using template: NotificationTemplate) async throws
}

public struct ProviderRegistry: Sendable {
    private let providers: [ProviderKind: any WorkSignalProvider]

    public init(_ providers: [any WorkSignalProvider]) {
        self.providers = Dictionary(uniqueKeysWithValues: providers.map { ($0.kind, $0) })
    }

    public func provider(for kind: ProviderKind) -> (any WorkSignalProvider)? {
        providers[kind]
    }
}

public struct SinkRegistry: Sendable {
    private let sinks: [SinkRef: any NotificationSink]

    public init(_ sinks: [any NotificationSink]) {
        self.sinks = Dictionary(uniqueKeysWithValues: sinks.map { ($0.sink, $0) })
    }

    public func sink(for ref: SinkRef) -> (any NotificationSink)? {
        sinks[ref]
    }
}
