import SwiftUI

/// The Claude Code sessions on this Mac, the ones that need you first.
struct SessionsView: View {
    @ObservedObject var claude: ClaudeSessions

    private let rows = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        if claude.sessions.isEmpty {
            Card {
                VStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Image(systemName: "terminal")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.35))
                    Text(message)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .multilineTextAlignment(.center)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(rows: rows, spacing: 10) {
                    ForEach(claude.sessions) { session in
                        SessionCard(session: session, unseen: claude.unseen.contains(session.id)) {
                            claude.open(session)
                        }
                    }
                }
            }
        }
    }

    private var message: String {
        switch claude.problem {
        case .notInstalled: return L("Claude Code was not found on this Mac")
        case .failed: return L("Claude Code did not return its list of sessions")
        case nil: return claude.loaded ? L("No Claude Code session is running") : L("Looking for sessions…")
        }
    }
}

private struct SessionCard: View {
    let session: ClaudeSessions.Session
    let unseen: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: sessionSymbol(session.status))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(sessionColor(session.status))
                        .frame(width: 14)
                    Text(session.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(session.status == .idle ? 0.6 : 0.95))
                        .lineLimit(1)
                }
                HStack(spacing: 4) {
                    Text(sessionText(session))
                        .foregroundStyle(sessionColor(session.status))
                        .layoutPriority(1)
                    if let since = session.since {
                        TimelineView(.periodic(from: .now, by: 15)) { context in
                            Text(verbatim: "· " + sessionAge(since, now: context.date))
                                .foregroundStyle(.white.opacity(0.45))
                        }
                        .layoutPriority(1)
                    }
                }
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .padding(.leading, 20)
                if session.folder != session.name {
                    Text(session.folder)
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.4))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.leading, 20)
                }
            }
            .padding(.horizontal, 11)
            .frame(width: 206, alignment: .leading)
            .frame(maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(session.status == .waiting
                          ? Color.orange.opacity(hovering ? 0.24 : 0.16)
                          : Color.white.opacity(hovering ? 0.12 : 0.07))
            )
            .overlay(alignment: .topTrailing) {
                if unseen {
                    Circle().fill(sessionColor(session.status)).frame(width: 6, height: 6).padding(9)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(L("Click to bring its window forward"))
    }
}

func sessionSymbol(_ status: ClaudeSessions.Status) -> String {
    switch status {
    case .waiting: return "hand.raised.fill"
    case .finished: return "checkmark.circle.fill"
    case .working: return "ellipsis.circle.fill"
    case .idle: return "moon.zzz.fill"
    }
}

func sessionColor(_ status: ClaudeSessions.Status) -> Color {
    switch status {
    case .waiting: return .orange
    case .finished: return .green
    case .working: return .blue
    case .idle: return .white.opacity(0.4)
    }
}

func sessionText(_ session: ClaudeSessions.Session) -> String {
    switch session.status {
    case .waiting:
        switch session.waitingFor {
        case "permission prompt", "sandbox request": return L("Needs permission")
        case "input needed": return L("Has a question")
        default: return L("Waiting for you")
        }
    case .finished: return L("Finished")
    case .working: return L("Working")
    case .idle: return L("Idle")
    }
}

/// "now", "4 min", "2 h": short enough for a card.
func sessionAge(_ since: Date, now: Date) -> String {
    let minutes = Int(max(0, now.timeIntervalSince(since)) / 60)
    if minutes < 1 { return L("just now") }
    if minutes < 60 { return L("%lld min", minutes) }
    return L("%lld h", minutes / 60)
}

// MARK: - Beside the closed notch

struct SessionLeading: View {
    @ObservedObject var claude: ClaudeSessions
    var body: some View {
        if let news = claude.announcement() {
            HStack(spacing: 5) {
                Image(systemName: sessionSymbol(news.session.status))
                    .font(.system(size: 13, weight: .semibold))
                if news.others > 0 {
                    Text(verbatim: "\(news.others + 1)")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                }
            }
            .foregroundStyle(sessionColor(news.session.status))
            .padding(.leading, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SessionTrailing: View {
    @ObservedObject var claude: ClaudeSessions
    var body: some View {
        if let news = claude.announcement() {
            Text(news.session.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.trailing, 12)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}
