import DevAssistCore
import SwiftUI

struct MenuBarView: View {
    @Bindable var model: AppModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            connectionHealth
            Divider()
            filters
            inboxList
            Divider()
            utilityActions
        }
        .frame(width: 560, height: 720)
        .task {
            model.startPollingIfConfigured()
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.blue.gradient)
                    .frame(width: 44, height: 44)
                Image(systemName: "curlybraces")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("DevAssist")
                    .font(.title2.weight(.semibold))
                Text(model.statusMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .layoutPriority(1)
            }

            Spacer()

            VStack(spacing: 2) {
                Text("\(model.unreadCount)")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(model.unreadCount > 0 ? .blue : .secondary))
                Text("Unread")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button {
                Task { await model.refreshNow() }
            } label: {
                Image(systemName: model.isRefreshing ? "arrow.clockwise.circle.fill" : "arrow.clockwise")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .help("Refresh now")
            .disabled(model.isRefreshing)

            Button {
                model.togglePaused()
            } label: {
                Image(systemName: model.isPaused ? "play.fill" : "pause.fill")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .help(model.isPaused ? "Resume monitoring" : "Pause monitoring")
        }
        .padding(16)
    }

    private var connectionHealth: some View {
        HStack(spacing: 0) {
            ProviderHealthView(kind: .gitLab, validation: model.gitLabValidation)
            Divider()
            ProviderHealthView(kind: .jira, validation: model.jiraValidation)
        }
        .frame(height: 64)
    }

    private var filters: some View {
        HStack(spacing: 8) {
            ForEach(AppModel.InboxFilter.allCases) { filter in
                Button {
                    model.selectedFilter = filter
                } label: {
                    HStack(spacing: 6) {
                        Text(filter.menuTitle)
                            .lineLimit(1)
                        let count = model.count(for: filter)
                        if count > 0 {
                            Text("\(count)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(model.selectedFilter == filter ? .white : .secondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule().fill(model.selectedFilter == filter ? .blue : Color.secondary.opacity(0.16))
                                )
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(FilterButtonStyle(isSelected: model.selectedFilter == filter))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.regularMaterial)
    }

    private var inboxList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if model.filteredItems.isEmpty {
                    emptyState
                } else {
                    ForEach(model.filteredItems.prefix(12)) { item in
                        WorkItemRow(item: item, model: model)
                        Divider().padding(.leading, 66)
                    }
                    if model.filteredItems.count > 12 {
                        Text("Showing 12 of \(model.filteredItems.count)")
                            .font(.callout)
                            .foregroundStyle(.blue)
                            .padding(.vertical, 14)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 34))
                .foregroundStyle(.green)
            Text(model.selectedFilter == .snoozed ? "No snoozed items" : "Nothing needs attention")
                .font(.headline)
            Text("Refresh or adjust your account settings if you expected updates.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
        }
        .frame(maxWidth: .infinity, minHeight: 260)
        .padding()
    }

    private var utilityActions: some View {
        VStack(spacing: 0) {
            SettingsLink {
                Label("Settings...", systemImage: "gearshape")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(UtilityButtonStyle())

            Button {
                Task { await model.validateNow() }
            } label: {
                Label("Validate Tokens...", systemImage: "key")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(UtilityButtonStyle())

            Divider()

            Button {
                model.markAllSeen()
            } label: {
                Label("Mark All Seen", systemImage: "checkmark.circle")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(UtilityButtonStyle())

            sourceLink(title: "Open GitLab", kind: .gitLab)
            sourceLink(title: "Open Jira", kind: .jira)
        }
        .padding(.vertical, 8)
    }

    private func sourceLink(title: String, kind: ProviderKind) -> some View {
        Button {
            let url = kind == .gitLab ? model.settings.gitLabURL : model.settings.jiraURL
            if let url {
                openURL(url)
            }
        } label: {
            HStack {
                SourceBadge(source: kind == .gitLab ? .gitLabMR : .jiraIssue, size: 22)
                Text(title)
                Spacer()
                Image(systemName: "arrow.up.right.square")
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(UtilityButtonStyle())
        .disabled((kind == .gitLab ? model.settings.gitLabURL : model.settings.jiraURL) == nil)
    }
}

private struct ProviderHealthView: View {
    let kind: ProviderKind
    let validation: ProviderValidation

    var body: some View {
        HStack(spacing: 10) {
            SourceBadge(source: kind == .gitLab ? .gitLabMR : .jiraIssue, size: 32)

            VStack(alignment: .leading, spacing: 4) {
                Text(kind.displayName)
                    .font(.headline)
                HStack(spacing: 6) {
                    Circle()
                        .fill(validation.state.indicatorColor)
                        .frame(width: 8, height: 8)
                    Text(validation.state.label)
                        .font(.callout)
                        .foregroundStyle(validation.state.indicatorColor)
                        .lineLimit(1)
                }
            }

            Spacer()
        }
        .padding(.horizontal, 16)
    }
}

private struct WorkItemRow: View {
    let item: WorkItem
    @Bindable var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            SourceBadge(source: item.source, size: 34)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 8) {
                    Text(item.key)
                        .font(.callout.weight(.semibold))

                    StatusChip(text: item.status, urgency: item.urgency)

                    Spacer(minLength: 8)

                    Text(item.updatedAt.relativeMenuString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 62, alignment: .trailing)

                    Circle()
                        .fill(item.unreadCount > 0 ? .blue : .clear)
                        .frame(width: 8, height: 8)
                }

                Text(item.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(2)
                    .layoutPriority(1)
                    .help(item.title)

                HStack(spacing: 5) {
                    Text(item.activitySummary)
                    if let actor = item.actor, !actor.isEmpty {
                        Text("•")
                        Text(actor)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            }
        }
        .contentShape(Rectangle())
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .onTapGesture {
            model.open(item)
        }
        .help("\(item.key): \(item.title)")
        .contextMenu {
            Button("Open") { model.open(item) }
            Button("Copy Link") { model.copyLink(item) }
            Button("Mark Seen") { model.markSeen(item) }
            if item.isSnoozed {
                Button("Unsnooze") { model.unsnooze(item) }
            } else {
                Button("Snooze") { model.snooze(item) }
            }
        }
    }
}

private struct SourceBadge: View {
    let source: WorkItemSource
    let size: CGFloat

    var body: some View {
        Text(source.shortLabel)
            .font(.system(size: max(10, size * 0.32), weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .fill(source.color.gradient)
            )
            .accessibilityLabel(source.accessibilityLabel)
    }
}

private struct StatusChip: View {
    let text: String
    let urgency: WorkUrgency

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(urgency.tint)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(urgency.tint.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(urgency.tint.opacity(0.22), lineWidth: 1)
            )
            .frame(maxWidth: 150)
            .help(text)
    }
}

private struct FilterButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? .blue : .primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color(nsColor: .controlBackgroundColor) : Color.secondary.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isSelected ? Color.secondary.opacity(0.18) : .clear, lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

private struct UtilityButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout)
            .foregroundStyle(.primary)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(configuration.isPressed ? Color.secondary.opacity(0.12) : Color.clear)
    }
}

private extension WorkItemSource {
    var shortLabel: String {
        switch self {
        case .gitLabMR:
            return "GL"
        case .jiraIssue:
            return "JI"
        }
    }

    var color: Color {
        switch self {
        case .gitLabMR:
            return .orange
        case .jiraIssue:
            return .blue
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .gitLabMR:
            return "GitLab merge request"
        case .jiraIssue:
            return "Jira issue"
        }
    }
}

private extension ConnectionState {
    var label: String {
        switch self {
        case .notConfigured:
            return "Not configured"
        case .validating:
            return "Validating"
        case .connected:
            return "Connected"
        case .degraded:
            return "Needs check"
        case .failed:
            return "Failed"
        }
    }

    var indicatorColor: Color {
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

private extension WorkUrgency {
    var tint: Color {
        switch self {
        case .low:
            return .secondary
        case .normal:
            return .blue
        case .high:
            return .orange
        }
    }
}

private extension Date {
    var relativeMenuString: String {
        let seconds = abs(timeIntervalSinceNow)
        if seconds < 60 {
            return "now"
        }
        if seconds < 3_600 {
            return "\(Int(seconds / 60))m ago"
        }
        if seconds < 86_400 {
            return "\(Int(seconds / 3_600))h ago"
        }
        return "Yesterday"
    }
}
