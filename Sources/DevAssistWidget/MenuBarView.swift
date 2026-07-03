import AppKit
import DevAssistCore
import SwiftUI

struct MenuBarView: View {
    @Bindable var model: AppModel
    @State private var isShowingBadgeOptions = false

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            filters
            inboxList
            Divider()
            footerStatus
        }
        .frame(width: 620, height: 720)
        .background(Color(nsColor: .windowBackgroundColor))
        .task {
            model.startPollingIfConfigured()
        }
    }

    private var toolbar: some View {
        HStack(spacing: 14) {
            AppGlyph(badgeText: model.menuBarBadgeText)

            VStack(alignment: .leading, spacing: 1) {
                Text("\(model.unreadCount)")
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("Unread")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 58, alignment: .leading)

            SourceTabBar(model: model)

            HStack(spacing: 8) {
                Button {
                    Task { await model.refreshNow() }
                } label: {
                    Image(systemName: model.isRefreshing ? "arrow.clockwise.circle.fill" : "arrow.clockwise")
                }
                .buttonStyle(ToolbarIconButtonStyle())
                .help("Refresh now")
                .disabled(model.isRefreshing)

                Button {
                    model.togglePaused()
                } label: {
                    Image(systemName: model.isPaused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(ToolbarIconButtonStyle())
                .help(model.isPaused ? "Resume monitoring" : "Pause monitoring")

                Button {
                    isShowingBadgeOptions.toggle()
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(ToolbarIconButtonStyle(isProminent: true))
                .help("Badge and notification settings")
                .popover(isPresented: $isShowingBadgeOptions, arrowEdge: .top) {
                    BadgeOptionsPopover(model: model)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var filters: some View {
        HStack(spacing: 9) {
            ForEach(AppModel.InboxFilter.allCases) { filter in
                Button {
                    model.selectFilter(filter)
                } label: {
                    HStack(spacing: 6) {
                        Text(filter.menuTitle)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        let count = model.count(for: filter)
                        if count > 0 {
                            CountBubble(count: count, isSelected: model.selectedFilter == filter)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(FilterButtonStyle(isSelected: model.selectedFilter == filter))
                .help(filter.rawValue)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.regularMaterial)
    }

    private var inboxList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if model.filteredItems.isEmpty {
                    emptyState
                } else {
                    ForEach(model.filteredItems.prefix(14)) { item in
                        WorkItemRow(item: item, model: model)
                        Divider().padding(.leading, 92)
                    }
                    if model.filteredItems.count > 14 {
                        Text("Showing 14 of \(model.filteredItems.count)")
                            .font(.callout.weight(.medium))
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
            Text("Refresh or adjust account settings if you expected updates.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
        }
        .frame(maxWidth: .infinity, minHeight: 300)
        .padding()
    }

    private var footerStatus: some View {
        let status = connectionSummary
        return HStack(spacing: 10) {
            Circle()
                .fill(status.color)
                .frame(width: 8, height: 8)
            Text(status.label)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            BrandIcon(source: .gitLabMR, size: 22)
            BrandIcon(source: .jiraIssue, size: 22)

            Spacer()

            Text(lastRefreshText)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .help(model.statusMessage)

            Spacer()

            Button {
                model.markAllSeen()
            } label: {
                Label("Mark all seen", systemImage: "eye")
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(.borderless)
            .font(.callout)
            .help("Mark all items as seen")
        }
        .padding(.horizontal, 18)
        .frame(height: 52)
        .background(.regularMaterial)
    }

    private var connectionSummary: (label: String, color: Color) {
        let states = [model.gitLabValidation.state, model.jiraValidation.state]
        if states.allSatisfy({ $0 == .connected }) {
            return ("Connected", .green)
        }
        if states.contains(.validating) {
            return ("Validating", .orange)
        }
        if states.contains(.failed) || states.contains(.degraded) {
            return ("Needs check", .orange)
        }
        return ("Configure", .secondary)
    }

    private var lastRefreshText: String {
        if let lastRefresh = model.lastRefresh {
            return "Last synced \(lastRefresh.formatted(date: .omitted, time: .shortened))"
        }
        return model.statusMessage
    }
}

private struct AppGlyph: View {
    let badgeText: String?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.blue.gradient)
                .frame(width: 42, height: 42)
                .overlay {
                    Image(systemName: "curlybraces")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(.white)
                }

            if let badgeText {
                Text(badgeText)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(Capsule().fill(.blue))
                    .overlay(Capsule().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                    .offset(x: 8, y: -8)
            }
        }
        .frame(width: 50, height: 46)
        .accessibilityLabel("DevAssist")
    }
}

private struct SourceTabBar: View {
    @Bindable var model: AppModel

    var body: some View {
        HStack(spacing: 2) {
            sourceTab(.all)
            Divider()
                .frame(height: 28)
            sourceTab(.gitLab)
            sourceTab(.jira)
        }
        .padding(4)
        .background(
            Capsule()
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.86))
        )
        .overlay(
            Capsule()
                .stroke(Color.secondary.opacity(0.18), lineWidth: 1)
        )
    }

    private func sourceTab(_ scope: AppModel.SourceScope) -> some View {
        Button {
            model.selectSourceScope(scope)
        } label: {
            SourceTabLabel(
                scope: scope,
                count: model.count(for: scope),
                validation: validation(for: scope),
                isSelected: model.selectedSourceScope == scope
            )
        }
        .buttonStyle(SourceTabButtonStyle(isSelected: model.selectedSourceScope == scope))
        .help(scope.rawValue)
    }

    private func validation(for scope: AppModel.SourceScope) -> ProviderValidation? {
        switch scope {
        case .all:
            return nil
        case .gitLab:
            return model.gitLabValidation
        case .jira:
            return model.jiraValidation
        }
    }
}

private struct SourceTabLabel: View {
    let scope: AppModel.SourceScope
    let count: Int
    let validation: ProviderValidation?
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 7) {
            if let source {
                BrandIcon(source: source, size: 24)
            }
            if let validation {
                Circle()
                    .fill(validation.state.indicatorColor)
                    .frame(width: 7, height: 7)
                    .help(validation.message)
            }
            Text(scope.rawValue)
                .font(.callout.weight(isSelected ? .semibold : .regular))
                .lineLimit(1)
            CountBubble(count: count, isSelected: isSelected)
        }
        .padding(.horizontal, scope == .all ? 13 : 10)
        .padding(.vertical, 8)
    }

    private var source: WorkItemSource? {
        switch scope {
        case .all:
            return nil
        case .gitLab:
            return .gitLabMR
        case .jira:
            return .jiraIssue
        }
    }
}

private struct BadgeOptionsPopover: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("BADGE CONTENT")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(BadgeContentMode.allCases) { mode in
                    badgeModeButton(mode)
                }
            }

            Divider()

            Toggle("Show number", isOn: $model.settings.showBadgeNumber)
                .toggleStyle(.switch)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("NOTIFICATIONS")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Toggle("Numbered", isOn: $model.settings.showNotificationNumber)
                    .toggleStyle(.switch)
            }

            Divider()

            SettingsLink {
                Label("Full settings", systemImage: "slider.horizontal.3")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.borderless)
        }
        .padding(18)
        .frame(width: 278)
    }

    private func badgeModeButton(_ mode: BadgeContentMode) -> some View {
        Button {
            model.settings.badgeContentMode = mode
        } label: {
            HStack(spacing: 10) {
                BadgeModeIcon(mode: mode)
                    .frame(width: 34, alignment: .leading)
                Text(mode.label)
                Spacer()
                if model.settings.badgeContentMode == mode {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.blue)
                }
            }
            .font(.callout)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct BadgeModeIcon: View {
    let mode: BadgeContentMode

    var body: some View {
        switch mode {
        case .off:
            Image(systemName: "circle")
                .font(.system(size: 18))
                .foregroundStyle(.secondary)
        case .gitLab:
            BrandIcon(source: .gitLabMR, size: 24)
        case .jira:
            BrandIcon(source: .jiraIssue, size: 24)
        case .both:
            HStack(spacing: -4) {
                BrandIcon(source: .gitLabMR, size: 24)
                BrandIcon(source: .jiraIssue, size: 24)
            }
        }
    }
}

private struct WorkItemRow: View {
    let item: WorkItem
    @Bindable var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            BrandIcon(source: item.source, size: 42)
                .padding(.top, 5)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 8) {
                    Text(item.key)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    StatusChip(text: item.status, urgency: item.urgency)

                    Spacer(minLength: 8)

                    Text(item.updatedAt.relativeMenuString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(width: 56, alignment: .trailing)

                    Circle()
                        .fill(item.unreadCount > 0 ? .blue : Color.secondary.opacity(0.28))
                        .frame(width: 8, height: 8)
                }

                Text(item.title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(item.title)

                HStack(spacing: 5) {
                    Text(item.activitySummary)
                    if let actor = item.actor, !actor.isEmpty {
                        Text("|")
                        Text(actor)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .help(item.activitySummary)
            }
        }
        .contentShape(Rectangle())
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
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

private struct BrandIcon: View {
    let source: WorkItemSource
    let size: CGFloat

    var body: some View {
        Group {
            if let image = BrandAsset.image(for: source) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                SourceBadge(source: source, size: size)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(source.accessibilityLabel)
    }
}

private enum BrandAsset {
    static func image(for source: WorkItemSource) -> NSImage? {
        switch source {
        case .gitLabMR:
            return image(named: "gitlab-icon", extension: "png")
        case .jiraIssue:
            return image(named: "jira-icon", extension: "svg")
        }
    }

    private static func image(named name: String, extension fileExtension: String) -> NSImage? {
        guard let url = Bundle.module.url(
            forResource: name,
            withExtension: fileExtension,
            subdirectory: "BrandAssets"
        ) else {
            return nil
        }
        return NSImage(contentsOf: url)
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
            .minimumScaleFactor(0.78)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(urgency.tint.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(urgency.tint.opacity(0.22), lineWidth: 1)
            )
            .frame(maxWidth: 130)
            .help(text)
    }
}

private struct CountBubble: View {
    let count: Int
    let isSelected: Bool

    var body: some View {
        Text("\(count)")
            .font(.caption.weight(.semibold))
            .foregroundStyle(isSelected ? .white : .secondary)
            .monospacedDigit()
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(isSelected ? .blue : Color.secondary.opacity(0.16))
            )
            .accessibilityLabel("\(count) items")
    }
}

private struct SourceTabButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isSelected ? .primary : .secondary)
            .background(
                Capsule()
                    .fill(isSelected ? Color(nsColor: .controlAccentColor).opacity(0.16) : Color.clear)
            )
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

private struct FilterButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? .blue : .primary)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color(nsColor: .controlBackgroundColor) : Color.secondary.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isSelected ? Color.blue.opacity(0.35) : Color.secondary.opacity(0.08), lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

private struct ToolbarIconButtonStyle: ButtonStyle {
    var isProminent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: 32, height: 32)
            .background(
                Circle()
                    .fill(isProminent ? Color.secondary.opacity(0.14) : Color.clear)
            )
            .contentShape(Circle())
            .opacity(configuration.isPressed ? 0.68 : 1)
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
