import DevAssistCore
import Foundation

@main
struct DevAssistLiveProbe {
    static func main() async {
        let defaults = UserDefaults.standard.persistentDomain(forName: "com.sarthchawla.DevAssistWidget") ?? [:]
        let gitLabURLString = defaults["gitLabURLString"] as? String ?? ""
        let jiraURLString = defaults["jiraURLString"] as? String ?? ""
        let userEmail = defaults["userEmail"] as? String ?? ""
        let jiraAuthMode = JiraAuthMode(rawValue: defaults["jiraAuthMode"] as? String ?? "") ?? .emailToken
        let requestedProvider = providerArgument()

        guard let gitLabURL = URL(string: gitLabURLString),
              let jiraURL = URL(string: jiraURLString),
              !userEmail.isEmpty else {
            print("configuration=missing")
            return
        }

        let secrets = KeychainSecretStore()
        let engine = MonitorEngine(
            registry: ProviderRegistry([GitLabProvider(), JiraProvider()]),
            sinks: SinkRegistry([]),
            secrets: secrets,
            checkpoints: InMemoryCheckpointStore()
        )
        var spec = DevAssistFixtures.defaultSpec(
            gitLabURL: gitLabURL,
            jiraURL: jiraURL,
            email: userEmail,
            jiraAuthMode: jiraAuthMode,
            notificationTemplate: .privateSummary,
            pollingInterval: 120
        )
        if let requestedProvider {
            spec.connections = spec.connections.filter { $0.kind == requestedProvider }
            let connectionIDs = Set(spec.connections.map(\.id))
            spec.watches = spec.watches.filter { connectionIDs.contains($0.source.connectionID) }
        }

        let result = await engine.refresh(spec, notify: false)
        let source = requestedProvider?.rawValue ?? "all"
        print("configuration=email:\(userEmail),gitlab:\(gitLabURL.host ?? "-"),jira:\(jiraURL.host ?? "-"),jiraAuth:\(jiraAuthMode.rawValue),source:\(source)")
        for validation in result.validations {
            print("validation=\(validation.providerID),\(validation.state.rawValue),\(validation.message)")
        }
        let sourceCounts = Dictionary(grouping: result.events, by: { $0.item.source })
            .mapValues(\.count)
        let itemCounts = Dictionary(grouping: result.items, by: \.source)
            .mapValues(\.count)
        print("items=total:\(result.items.count),gitlab:\(itemCounts[.gitLabMR] ?? 0),jira:\(itemCounts[.jiraIssue] ?? 0)")
        print("events=total:\(result.events.count),gitlab:\(sourceCounts[.gitLabMR] ?? 0),jira:\(sourceCounts[.jiraIssue] ?? 0)")
        for item in result.items.prefix(8) {
            print("item=\(item.source.rawValue),\(item.key),\(item.status),\(item.title)")
        }
        for event in result.events.prefix(8) {
            print("event=\(event.item.source.rawValue),\(event.item.key),\(event.item.status),\(event.item.title)")
        }
        for error in result.errors {
            print("error=\(error.sanitizedDescription)")
        }
    }

    private static func providerArgument() -> ProviderKind? {
        for argument in CommandLine.arguments.dropFirst() {
            switch argument.lowercased() {
            case "gitlab", "--gitlab", "--source=gitlab":
                return .gitLab
            case "jira", "--jira", "--source=jira":
                return .jira
            default:
                continue
            }
        }
        return nil
    }
}

private extension MonitorError {
    var sanitizedDescription: String {
        switch self {
        case .missingProvider(let kind):
            return "missingProvider:\(kind.rawValue)"
        case .missingConnection(let id):
            return "missingConnection:\(id)"
        case .missingToken(let id):
            return "missingToken:\(id)"
        case .invalidURL(let value):
            return "invalidURL:\(value)"
        case .httpStatus(let status, let message):
            return "httpStatus:\(status):\(message.prefix(220))"
        case .decoding(let message):
            return "decoding:\(message.prefix(220))"
        case .provider(let id, let message):
            return "provider:\(id):\(message.prefix(220))"
        }
    }
}
