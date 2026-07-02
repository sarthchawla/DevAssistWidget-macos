import DevAssistCore
import Foundation
import Observation

@MainActor
@Observable
final class AppSettingsStore {
    var gitLabURLString: String {
        didSet { defaults.set(gitLabURLString, forKey: Keys.gitLabURLString) }
    }

    var jiraURLString: String {
        didSet { defaults.set(jiraURLString, forKey: Keys.jiraURLString) }
    }

    var userEmail: String {
        didSet { defaults.set(userEmail, forKey: Keys.userEmail) }
    }

    var jiraAuthMode: JiraAuthMode {
        didSet { defaults.set(jiraAuthMode.rawValue, forKey: Keys.jiraAuthMode) }
    }

    var pollingInterval: Double {
        didSet { defaults.set(pollingInterval, forKey: Keys.pollingInterval) }
    }

    var includePrivateDetails: Bool {
        didSet { defaults.set(includePrivateDetails, forKey: Keys.includePrivateDetails) }
    }

    var gitLabTokenConfigured: Bool {
        didSet { defaults.set(gitLabTokenConfigured, forKey: Keys.gitLabTokenConfigured) }
    }

    var jiraTokenConfigured: Bool {
        didSet { defaults.set(jiraTokenConfigured, forKey: Keys.jiraTokenConfigured) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedPollingInterval = defaults.double(forKey: Keys.pollingInterval)
        self.gitLabURLString = defaults.string(forKey: Keys.gitLabURLString) ?? ""
        self.jiraURLString = defaults.string(forKey: Keys.jiraURLString) ?? ""
        self.userEmail = defaults.string(forKey: Keys.userEmail) ?? ""
        self.jiraAuthMode = JiraAuthMode(rawValue: defaults.string(forKey: Keys.jiraAuthMode) ?? "") ?? .emailToken
        self.pollingInterval = storedPollingInterval == 0 ? 120 : storedPollingInterval
        self.includePrivateDetails = defaults.bool(forKey: Keys.includePrivateDetails)
        self.gitLabTokenConfigured = defaults.bool(forKey: Keys.gitLabTokenConfigured)
        self.jiraTokenConfigured = defaults.bool(forKey: Keys.jiraTokenConfigured)
    }

    var gitLabURL: URL? {
        URL(string: gitLabURLString.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var jiraURL: URL? {
        URL(string: jiraURLString.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var hasMinimumConfiguration: Bool {
        gitLabURL != nil &&
            jiraURL != nil &&
            !userEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            gitLabTokenConfigured &&
            jiraTokenConfigured
    }

    enum Keys {
        static let gitLabURLString = "gitLabURLString"
        static let jiraURLString = "jiraURLString"
        static let userEmail = "userEmail"
        static let jiraAuthMode = "jiraAuthMode"
        static let pollingInterval = "pollingInterval"
        static let includePrivateDetails = "includePrivateDetails"
        static let gitLabTokenConfigured = "gitLabTokenConfigured"
        static let jiraTokenConfigured = "jiraTokenConfigured"
    }
}
