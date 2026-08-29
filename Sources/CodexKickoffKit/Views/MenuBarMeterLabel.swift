import SwiftUI

public struct MenuBarMeterLabel: View {
    private let windows: [QuotaWindow]

    public init(windows: [QuotaWindow]) {
        self.windows = windows
    }

    public var body: some View {
        iconGlyph
            .frame(width: 18, height: 16)
            .foregroundStyle(.primary)
            .accessibilityLabel(accessibilityText)
    }

    private var iconGlyph: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                .stroke(lineWidth: 1.4)
            quotaLines
            Image(systemName: "sparkle")
                .font(.system(size: 5, weight: .bold))
                .offset(x: 5.5, y: -4.5)
        }
    }

    private var quotaLines: some View {
        VStack(alignment: .leading, spacing: 2.5) {
            Capsule().frame(width: 9, height: 1.8)
            Capsule().frame(width: 6, height: 1.8)
        }
        .offset(x: -1.5, y: 1.5)
    }

    private var accessibilityText: String {
        guard !windows.isEmpty else { return "Codex Kickoff loading limits" }
        return windows.map { "\($0.title) \($0.remainingPercent) percent left" }.joined(separator: ", ")
    }
}
