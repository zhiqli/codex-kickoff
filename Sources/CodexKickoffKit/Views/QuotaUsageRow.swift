import SwiftUI

struct QuotaUsageRow: View {
    let window: QuotaWindow
    let now: Date
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            usageBar
            footer
        }
        .accessibilityElement(children: .combine)
    }

    private var header: some View {
        HStack {
            Text(window.title)
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            Text(resetCountdown)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private var usageBar: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(trackOpacity))
                Capsule()
                    .fill(progressColor)
                    .frame(width: geometry.size.width * remainingFraction)
            }
        }
        .frame(height: 5)
    }

    private var footer: some View {
        HStack {
            Text("\(window.remainingPercent)% left")
                .font(.system(size: 11, weight: .semibold))
            Spacer()
            Text(resetTime)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private var remainingFraction: CGFloat {
        CGFloat(window.remainingPercent) / 100
    }

    private var trackOpacity: Double {
        colorScheme == .dark ? 0.14 : 0.10
    }

    private var progressColor: Color {
        colorScheme == .dark
            ? Color(red: 0.42, green: 0.82, blue: 0.86)
            : Color(red: 0.08, green: 0.55, blue: 0.62)
    }

    private var resetCountdown: String {
        guard let resetsAt = window.resetsAt else { return "Ready" }
        let seconds = max(Int(resetsAt.timeIntervalSince(now)), 0)
        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3_600
        if days > 0 { return "Resets in \(days)d \(hours)h" }
        return "Resets in \(hours)h \((seconds % 3_600) / 60)m"
    }

    private var resetTime: String {
        guard let resetsAt = window.resetsAt else { return "No active timer" }
        return resetsAt.formatted(date: .omitted, time: .shortened)
    }
}
