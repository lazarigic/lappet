import AppKit
import SwiftUI

// MARK: - Notes and tasks

struct NotesView: View {
    @ObservedObject var notes: NotesStore

    var body: some View {
        HStack(spacing: 12) {
            NoteEditorCard(notes: notes)
            TodoCard(notes: notes)
                .frame(width: 250)
        }
    }
}

private struct NoteEditorCard: View {
    @ObservedObject var notes: NotesStore

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "note.text")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.yellow)
                    Text(notes.notes.count > 1 ? L("Note %lld of %lld", notes.selectedIndex + 1, notes.notes.count) : L("Note"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer(minLength: 0)
                    if notes.notes.count > 1 {
                        SmallIcon(symbol: "chevron.left", help: L("Previous")) { notes.select(offset: -1) }
                        SmallIcon(symbol: "chevron.right", help: L("Next")) { notes.select(offset: 1) }
                    }
                    SmallIcon(symbol: "plus", help: L("New note")) { notes.newNote() }
                    SmallIcon(symbol: "trash", help: L("Delete note")) { notes.deleteSelected() }
                }
                ZStack(alignment: .topLeading) {
                    TextEditor(text: Binding(get: { notes.selectedText },
                                             set: { notes.updateSelected($0) }))
                        .font(.system(size: 13))
                        .scrollContentBackground(.hidden)
                        .scrollIndicators(.never)
                        .foregroundStyle(.white)
                        .id(notes.selectedID)
                    if notes.selectedText.isEmpty {
                        Text(L("Write something…"))
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.3))
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
    }
}

private struct TodoCard: View {
    @ObservedObject var notes: NotesStore
    @State private var draft = ""

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "checklist")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.blue)
                    Text(L("Tasks"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    let open = notes.todos.filter { !$0.done }.count
                    if open > 0 {
                        Text(verbatim: "\(open)")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 5)
                            .background(Capsule().fill(Color.blue.opacity(0.8)))
                    }
                    RemindersBadge(notes: notes)
                    Spacer(minLength: 0)
                    if notes.todos.contains(where: \.done) {
                        Button(L("Clear completed")) { withAnimation { notes.clearDone() } }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.35))
                    TextField(L("New task…"), text: $draft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .onSubmit {
                            withAnimation { notes.addTodo(draft) }
                            draft = ""
                        }
                }
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.07)))

                if notes.todos.isEmpty {
                    Text(notes.remindersState == .connected
                         ? L("Type a task and press ↩︎\nIt also appears in Reminders on your iPhone")
                         : L("Type a task and press ↩︎"))
                        .font(.system(size: 11))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.35))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(notes.todos) { todo in
                                TodoRow(todo: todo, notes: notes)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Shows whether the to-dos are synced with Reminders (and through iCloud with the iPhone).
private struct RemindersBadge: View {
    @ObservedObject var notes: NotesStore

    var body: some View {
        switch notes.remindersState {
        case .connected:
            Image(systemName: "checkmark.icloud.fill")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))
                .help(L("Synced with the %@ list in Reminders, so it shows on your iPhone too", notes.remindersListName))
        case .denied:
            Button { notes.openRemindersPrivacySettings() } label: {
                Image(systemName: "exclamationmark.icloud")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
            }
            .buttonStyle(.plain)
            .help(L("Reminders access was denied. Click to turn it on in System Settings"))
        case .unknown, .unavailable:
            Button { notes.connectReminders(prompt: true) } label: {
                Image(systemName: "icloud.slash")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .buttonStyle(.plain)
            .help(L("Connect tasks to Reminders to see them on your iPhone too"))
        }
    }
}

private struct TodoRow: View {
    let todo: NotesStore.Todo
    @ObservedObject var notes: NotesStore
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 7) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { notes.toggle(todo) }
                AppSettings.shared.haptic()
            } label: {
                Image(systemName: todo.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13))
                    .foregroundStyle(todo.done ? .green : .white.opacity(0.5))
            }
            .buttonStyle(.plain)
            Text(todo.title)
                .font(.system(size: 12))
                .strikethrough(todo.done)
                .foregroundStyle(.white.opacity(todo.done ? 0.4 : 0.9))
                .lineLimit(1)
            Spacer(minLength: 0)
            if hovering {
                Button { withAnimation { notes.remove(todo) } } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

struct SmallIcon: View {
    let symbol: String
    var help: String = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.white.opacity(hovering ? 0.14 : 0)))
                .foregroundStyle(.white.opacity(0.7))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

// MARK: - Timers and Pomodoro

struct TimerView: View {
    @ObservedObject var timers: TimerStore

    var body: some View {
        if let finished = timers.finished {
            FinishedCard(finished: finished, timers: timers)
        } else {
            HStack(spacing: 12) {
                NewTimerCard(timers: timers)
                    .frame(width: 196)
                RunningTimersCard(timers: timers)
                PomodoroCard(timers: timers)
                    .frame(width: 196)
            }
        }
    }
}

private struct FinishedCard: View {
    let finished: TimerStore.Finished
    @ObservedObject var timers: TimerStore
    @State private var ring = false

    var body: some View {
        Card {
            HStack(spacing: 18) {
                Image(systemName: "bell.and.waves.left.and.right.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.orange)
                    .symbolEffect(.bounce, options: .repeat(3), value: ring)
                VStack(alignment: .leading, spacing: 4) {
                    Text(finished.title)
                        .font(.system(size: 17, weight: .bold))
                    Text(finished.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 0)
                PillButton(title: L("Stop"), tint: Color.white.opacity(0.14)) { timers.dismissFinished() }
                PillButton(title: repeatTitle, tint: .orange) { timers.repeatFinished() }
            }
            .frame(maxHeight: .infinity)
            .padding(.horizontal, 10)
        }
        .onAppear { ring.toggle() }
    }

    private var repeatTitle: String {
        if case let .nextPhase(phase) = finished.action { return L("Start %@", phase.title.lowercased()) }
        return L("Repeat")
    }
}

private struct NewTimerCard: View {
    @ObservedObject var timers: TimerStore
    private let presets = [1, 5, 10, 25, 45]

    var body: some View {
        Card {
            VStack(spacing: 6) {
                HStack {
                    Text(L("New timer"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer()
                }
                HStack(spacing: 10) {
                    SmallIcon(symbol: "minus", help: L("Less")) { timers.adjustDraft(by: -1) }
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(verbatim: "\(timers.draftMinutes)")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(timers.draftMinutes)))
                            .animation(.snappy, value: timers.draftMinutes)
                        Text(L("min"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .frame(minWidth: 76)
                    .overlay(ScrollCatcher { step in timers.adjustDraft(by: step) })
                    .help(L("Scroll to change the minutes"))
                    SmallIcon(symbol: "plus", help: L("More")) { timers.adjustDraft(by: 1) }
                }
                HStack(spacing: 4) {
                    ForEach(presets, id: \.self) { minutes in
                        Button {
                            timers.draftMinutes = minutes
                        } label: {
                            Text(verbatim: "\(minutes)")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .frame(width: 26, height: 18)
                                .background(Capsule().fill(Color.white.opacity(timers.draftMinutes == minutes ? 0.22 : 0.08)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Spacer(minLength: 0)
                PillButton(title: L("Start"), tint: .orange, fullWidth: true) { timers.startDraft() }
            }
        }
    }
}

private struct RunningTimersCard: View {
    @ObservedObject var timers: TimerStore

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Running timers"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                if timers.timers.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "timer")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.3))
                        Text(L("Pick the minutes and press Start"))
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.4))
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 6) {
                            ForEach(timers.timers) { timer in
                                RunningTimerRow(timer: timer, timers: timers)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct RunningTimerRow: View {
    let timer: TimerStore.Countdown
    @ObservedObject var timers: TimerStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let remaining = timer.remaining(at: context.date)
            let fraction = timer.duration > 0 ? remaining / timer.duration : 0
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(timer.name)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(formatClock(remaining))
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(timer.isPaused ? .white.opacity(0.5) : .orange)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.12))
                            Capsule().fill(Color.orange.opacity(timer.isPaused ? 0.4 : 1))
                                .frame(width: geo.size.width * min(1, max(0, fraction)))
                        }
                    }
                    .frame(height: 3)
                }
                SmallIcon(symbol: timer.isPaused ? "play.fill" : "pause.fill",
                          help: timer.isPaused ? L("Resume") : L("Pause")) { timers.togglePause(timer) }
                SmallIcon(symbol: "xmark", help: L("Cancel")) { withAnimation { timers.cancel(timer) } }
            }
        }
    }
}

private struct PomodoroCard: View {
    @ObservedObject var timers: TimerStore

    var body: some View {
        Card {
            HStack(spacing: 10) {
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    let p = timers.pomodoro
                    let remaining = p.remaining(at: context.date)
                    let total = p.phase.minutes * 60
                    let fraction = total > 0 ? remaining / total : 0
                    ZStack {
                        Circle().stroke(Color.white.opacity(0.12), lineWidth: 5)
                        Circle()
                            .trim(from: 0, to: min(1, max(0, fraction)))
                            .stroke(tint(p.phase), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 0.5), value: fraction)
                        Text(formatClock(remaining))
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                    .frame(width: 78, height: 78)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("Pomodoro"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    Text(timers.pomodoro.phase.title)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(tint(timers.pomodoro.phase))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    HStack(spacing: 4) {
                        ForEach(1...4, id: \.self) { i in
                            Circle()
                                .fill(i <= timers.pomodoro.round ? tint(.focus) : Color.white.opacity(0.18))
                                .frame(width: 6, height: 6)
                        }
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 2) {
                        SmallIcon(symbol: timers.pomodoro.isRunning ? "pause.fill" : "play.fill",
                                  help: timers.pomodoro.isRunning ? L("Pause") : L("Start")) { timers.togglePomodoro() }
                        SmallIcon(symbol: "forward.end.fill", help: L("Skip phase")) { timers.skipPhase() }
                        SmallIcon(symbol: "arrow.counterclockwise", help: L("Reset")) { timers.resetPomodoro() }
                    }
                }
            }
        }
    }

    private func tint(_ phase: TimerStore.Phase) -> Color {
        phase == .focus ? .red : .green
    }
}

struct PillButton: View {
    let title: String
    let tint: Color
    var fullWidth = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 14)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .frame(height: 26)
                .background(Capsule().fill(tint.opacity(hovering ? 1 : 0.85)))
                .foregroundStyle(.white)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Turns scroll-wheel / trackpad scrolling over a view into +1 / -1 steps.
struct ScrollCatcher: NSViewRepresentable {
    let onStep: (Int) -> Void

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.onStep = onStep
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.onStep = onStep
    }

    final class CatcherView: NSView {
        var onStep: (Int) -> Void = { _ in }
        private var accumulated: CGFloat = 0

        override func scrollWheel(with event: NSEvent) {
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 8
            accumulated += delta
            let threshold: CGFloat = 8
            while abs(accumulated) >= threshold {
                let up = accumulated > 0
                onStep(up ? 1 : -1)
                accumulated += up ? -threshold : threshold
            }
            if event.phase == .ended || event.momentumPhase == .ended { accumulated = 0 }
        }
    }
}
