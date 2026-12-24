import AppKit
import SwiftUI
import PRReviewKit

/// The review toolbar's Refresh, with GitHub's two cues next to it: the
/// checks of the head commit, and "New changes" once commits land after the
/// review loaded.
struct PullRequestStatusToolbarItem: View {
    @ObservedObject var watch: PullRequestWatch
    let canRefresh: Bool
    let refresh: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            if let checks = watch.checks {
                Button {
                    if let url = watch.checksURL { NSWorkspace.shared.open(url) }
                } label: {
                    Label(checks.summaryText, systemImage: checks.symbolName)
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(color(checks))
                }
                .help("Checks: \(checks.summaryText). Click to open them on github.com.")
                .accessibilityIdentifier("toolbar-checks")
            }
            if watch.hasNewChanges {
                Button(action: refresh) {
                    Label("New changes", systemImage: "arrow.triangle.2.circlepath")
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(.orange)
                }
                .disabled(!canRefresh)
                .help("Commits were pushed since this review loaded. Refresh to see them.")
                .accessibilityIdentifier("toolbar-new-changes")
            }
            Button(action: refresh) {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .disabled(!canRefresh)
            .help("Refresh the review")
            .accessibilityIdentifier("toolbar-refresh")
        }
    }

    private func color(_ checks: PRChecksSummary) -> Color {
        if checks.failed > 0 { return .red }
        if checks.pending > 0 { return .orange }
        return .green
    }
}
