import Foundation

public struct Checkpoint: Codable, Equatable, Sendable {
    public var seenEventIDs: Set<String>
    public var lastUpdatedAt: Date?

    public init(seenEventIDs: Set<String> = [], lastUpdatedAt: Date? = nil) {
        self.seenEventIDs = seenEventIDs
        self.lastUpdatedAt = lastUpdatedAt
    }

    public func contains(_ eventID: String) -> Bool {
        seenEventIDs.contains(eventID)
    }

    public func merging(events: [WorkEvent]) -> Checkpoint {
        var next = self
        for event in events {
            next.seenEventIDs.insert(event.id)
            if next.lastUpdatedAt == nil || event.occurredAt > next.lastUpdatedAt! {
                next.lastUpdatedAt = event.occurredAt
            }
        }
        if next.seenEventIDs.count > 2_000 {
            next.seenEventIDs = Set(next.seenEventIDs.suffix(2_000))
        }
        return next
    }
}

public protocol CheckpointStore: Sendable {
    func load(ruleID: String) async throws -> Checkpoint
    func save(_ checkpoint: Checkpoint, ruleID: String) async throws
}

public actor InMemoryCheckpointStore: CheckpointStore {
    private var checkpoints: [String: Checkpoint] = [:]

    public init() {}

    public func load(ruleID: String) async throws -> Checkpoint {
        checkpoints[ruleID] ?? Checkpoint()
    }

    public func save(_ checkpoint: Checkpoint, ruleID: String) async throws {
        checkpoints[ruleID] = checkpoint
    }
}

public actor FileCheckpointStore: CheckpointStore {
    private let directory: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
                .first ?? FileManager.default.temporaryDirectory
            self.directory = support.appendingPathComponent("DevAssistWidget/Checkpoints", isDirectory: true)
        }
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }

    public func load(ruleID: String) async throws -> Checkpoint {
        let fileURL = fileURL(for: ruleID)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return Checkpoint()
        }
        let data = try Data(contentsOf: fileURL)
        return try decoder.decode(Checkpoint.self, from: data)
    }

    public func save(_ checkpoint: Checkpoint, ruleID: String) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try encoder.encode(checkpoint)
        try data.write(to: fileURL(for: ruleID), options: [.atomic])
    }

    private func fileURL(for ruleID: String) -> URL {
        let safeName = ruleID
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        return directory.appendingPathComponent("\(safeName).json")
    }
}
