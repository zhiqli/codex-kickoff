import SwiftUI

@MainActor
public struct CodexKickoffPanel: View {
    @Bindable private var model: CodexKickoffModel
    private let onCheck: @MainActor () -> Void
    private let onSendHello: @MainActor () -> Void
    private let onQuit: @MainActor () -> Void

    public init(
        model: CodexKickoffModel,
        onCheck: (@MainActor () -> Void)? = nil,
        onSendHello: (@MainActor () -> Void)? = nil,
        onQuit: (@MainActor () -> Void)? = nil
    ) {
        self.model = model
        self.onCheck = onCheck ?? { model.checkNow(at: .now) }
        self.onSendHello = onSendHello ?? { model.sendHello(at: .now) }
        self.onQuit = onQuit ?? {}
    }

    public var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            quotaSection
            Divider()
            actionSection
        }
        .frame(width: 286)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Codex")
                    .font(.system(size: 14, weight: .bold))
                updatedLabel
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            statusLabel
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var updatedLabel: Text {
        guard let checkedAt = model.lastCheckedAt else { return Text("Waiting for account data") }
        return Text("Updated ") + Text(checkedAt, style: .relative)
    }

    private var statusLabel: some View {
        HStack(spacing: 5) {
            Circle().fill(statusColor).frame(width: 6, height: 6)
            Text(model.monitorState.label)
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(.secondary)
    }

    private var quotaSection: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(spacing: 10) {
                if model.quotaWindows.isEmpty {
                    loadingRow
                } else {
                    ForEach(model.quotaWindows) { window in
                        QuotaUsageRow(window: window, now: context.date)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
    }

    private var loadingRow: some View {
        HStack(spacing: 9) {
            ProgressView().controlSize(.small)
            Text("Reading available usage windows…")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.vertical, 8)
    }

    private var actionSection: some View {
        VStack(spacing: 7) {
            if let sentAt = model.lastHelloAt {
                (Text("Last hello ") + Text(sentAt, style: .relative) + Text(" ago"))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if model.monitorState == .attention, let warning = model.activities.first(where: { $0.kind == .warning }) {
                Text(warning.detail)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            MenuActionRow(
                title: model.isRefreshing ? "Refreshing…" : "Refresh",
                systemImage: "arrow.clockwise",
                shortcut: "⌘R",
                disabled: model.isRefreshing,
                action: onCheck
            )
            .keyboardShortcut("r", modifiers: .command)
            MenuActionRow(
                title: model.isSendingHello ? "Sending…" : "Send hello now",
                systemImage: "paperplane",
                shortcut: nil,
                disabled: model.isSendingHello || model.isRefreshing,
                action: onSendHello
            )
            Divider()
            MenuActionRow(
                title: "Quit Codex Kickoff",
                systemImage: "xmark.square",
                shortcut: "⌘Q",
                disabled: false,
                action: onQuit
            )
            .keyboardShortcut("q", modifiers: .command)
        }
        .font(.system(size: 12))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var statusColor: Color {
        switch model.monitorState {
        case .active: .green
        case .attention: .orange
        }
    }
}
