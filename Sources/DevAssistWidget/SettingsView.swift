import DevAssistCore
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var gitLabToken = ""
    @State private var jiraToken = ""
    @State private var saveError: String?

    var body: some View {
        TabView {
            accountTab
                .tabItem { Label("Accounts", systemImage: "person.crop.circle.badge.checkmark") }

            monitoringTab
                .tabItem { Label("Monitoring", systemImage: "dot.radiowaves.left.and.right") }

            privacyTab
                .tabItem { Label("Privacy", systemImage: "lock.shield") }
        }
        .frame(width: 640, height: 500)
        .scenePadding()
    }

    private var accountTab: some View {
        Form {
            Section("Identity") {
                TextField("User email", text: $model.settings.userEmail)
                    .textContentType(.emailAddress)
            }

            Section("GitLab") {
                TextField("GitLab URL", text: $model.settings.gitLabURLString)
                    .textContentType(.URL)
                SecureField(tokenPlaceholder(configured: model.settings.gitLabTokenConfigured), text: $gitLabToken)
                validationRow(model.gitLabValidation)
            }

            Section("Jira") {
                TextField("Jira URL", text: $model.settings.jiraURLString)
                    .textContentType(.URL)
                Picker("Auth", selection: $model.settings.jiraAuthMode) {
                    Text("Email + token").tag(JiraAuthMode.emailToken)
                    Text("Bearer token").tag(JiraAuthMode.bearerToken)
                }
                SecureField(tokenPlaceholder(configured: model.settings.jiraTokenConfigured), text: $jiraToken)
                validationRow(model.jiraValidation)
            }

            if let saveError {
                Text(saveError)
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            HStack {
                Button("Save") {
                    Task { await save() }
                }
                .keyboardShortcut(.defaultAction)

                Button("Validate") {
                    Task {
                        await save()
                        await model.validateNow()
                    }
                }
                .disabled(model.isRefreshing)

                Spacer()

                if model.isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var monitoringTab: some View {
        Form {
            Section("Polling") {
                Stepper(value: $model.settings.pollingInterval, in: 30...900, step: 30) {
                    Text("Refresh every \(Int(model.settings.pollingInterval)) seconds")
                }

                HStack {
                    Button("Refresh Now") {
                        Task { await model.refreshNow() }
                    }
                    Button(model.isPaused ? "Resume" : "Pause") {
                        model.togglePaused()
                    }
                    Spacer()
                }
            }

            Section("Menu Bar Icon") {
                Picker("Badge content", selection: $model.settings.badgeContentMode) {
                    ForEach(BadgeContentMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                Toggle("Show number in menu bar", isOn: $model.settings.showBadgeNumber)
                Text("Badge content can count GitLab only, Jira only, both sources, or stay off.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Inbox") {
                Toggle("Include configured demo items until first live updates arrive", isOn: .constant(true))
                    .disabled(true)
                Text("Demo rows keep the Focused Inbox inspectable before credentials are configured.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var privacyTab: some View {
        Form {
            Section("Notifications") {
                Toggle("Include item titles in notification bodies", isOn: $model.settings.includePrivateDetails)
                Toggle("Show number in notification title", isOn: $model.settings.showNotificationNumber)
                Text("Private summaries are used by default. Tokens, raw comments, and full API payloads are never logged or persisted.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Storage") {
                LabeledContent("Tokens") {
                    Text("macOS Keychain")
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Checkpoints") {
                    Text("Application Support")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private func validationRow(_ validation: ProviderValidation) -> some View {
        HStack {
            Circle()
                .fill(validation.state.color)
                .frame(width: 8, height: 8)
            Text(validation.message)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .layoutPriority(1)
                .help(validation.message)
        }
    }

    private func tokenPlaceholder(configured: Bool) -> String {
        configured ? "Token already saved - paste to replace" : "API token"
    }

    private func save() async {
        saveError = nil
        do {
            try await model.saveSettings(gitLabToken: gitLabToken, jiraToken: jiraToken)
            gitLabToken = ""
            jiraToken = ""
        } catch {
            saveError = String(describing: error)
        }
    }
}

private extension ConnectionState {
    var color: Color {
        switch self {
        case .connected:
            return .green
        case .validating, .degraded:
            return .orange
        case .failed:
            return .red
        case .notConfigured:
            return .secondary
        }
    }
}
