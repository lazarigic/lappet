import AppKit
import Combine
import EventKit

private func writeJSON<T: Encodable & Sendable>(_ value: T, to url: URL) {
    DiskStore.write(value, to: url)
}

// MARK: - Notes and tasks

/// Notes are kept in a JSON file in Application Support. Tasks are kept there too until the user
/// connects Reminders; after that they live in one Reminders list (`listTitle`), which iCloud
/// syncs to the user's other devices. No other Reminders list is read or changed.
@MainActor
final class NotesStore: ObservableObject {
    struct Note: Codable, Identifiable, Equatable, Sendable {
        var id = UUID()
        var text: String
        var updated: Date
    }

    struct Todo: Codable, Identifiable, Equatable, Sendable {
        /// A UUID for local to-dos, the reminder's identifier when synced with Reminders.
        var id = UUID().uuidString
        var title: String
        var done: Bool
        var created: Date
    }

    enum RemindersState: Equatable {
        case unknown, connected, denied, unavailable
    }

    private struct Saved: Codable, Sendable {
        var notes: [Note]
        var selected: UUID?
        var todos: [Todo]
    }

    @Published private(set) var notes: [Note] = []
    @Published var selectedID: UUID?
    @Published private(set) var todos: [Todo] = []
    @Published private(set) var remindersState: RemindersState = .unknown
    @Published private(set) var remindersListName = NotesStore.listTitle

    private let url = AppInfo.supportFile("notes.json")
    private let demo: Bool
    private let defaults = AppDefaults.store
    private var saveWork: DispatchWorkItem?

    /// The name of the Reminders list Lappet creates and uses.
    static let listTitle = "Lappet"
    private static let listIDKey = "reminders.listID"
    private static let hiddenKey = "reminders.hiddenDone"
    private let eventStore = EKEventStore()
    private var reminderCache: [String: EKReminder] = [:]
    private var hiddenDone = Set(AppDefaults.store.stringArray(forKey: NotesStore.hiddenKey) ?? [])
    private var reloadWork: DispatchWorkItem?
    private var storeObserver: NSObjectProtocol?

    init(demo: Bool = false) {
        self.demo = demo
        if demo {
            notes = DemoData.notes()
            todos = DemoData.todos()
            selectedID = notes.first?.id
            return
        }
        if let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            notes = saved.notes
            selectedID = saved.selected
            todos = saved.todos
        }
        if notes.isEmpty { notes = [Note(text: "", updated: Date())] }
        if selectedID == nil || !notes.contains(where: { $0.id == selectedID }) { selectedID = notes.first?.id }
    }

    var selectedIndex: Int { notes.firstIndex { $0.id == selectedID } ?? 0 }
    var selectedText: String { notes.indices.contains(selectedIndex) ? notes[selectedIndex].text : "" }

    func updateSelected(_ text: String) {
        let i = selectedIndex
        guard notes.indices.contains(i), notes[i].text != text else { return }
        notes[i].text = text
        notes[i].updated = Date()
        scheduleSave()
    }

    func newNote() {
        let note = Note(text: "", updated: Date())
        notes.append(note)
        selectedID = note.id
        scheduleSave()
    }

    func deleteSelected() {
        let i = selectedIndex
        guard notes.indices.contains(i) else { return }
        notes.remove(at: i)
        if notes.isEmpty { notes = [Note(text: "", updated: Date())] }
        selectedID = notes[min(i, notes.count - 1)].id
        scheduleSave()
    }

    func select(offset: Int) {
        guard !notes.isEmpty else { return }
        let i = (selectedIndex + offset + notes.count) % notes.count
        selectedID = notes[i].id
        scheduleSave()
    }

    // MARK: To-dos

    func addTodo(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if remindersState == .connected, let list = ensureList() {
            let reminder = EKReminder(eventStore: eventStore)
            reminder.title = trimmed
            reminder.calendar = list
            do {
                try eventStore.save(reminder, commit: true)
                reminderCache[reminder.calendarItemIdentifier] = reminder
                todos.insert(Todo(id: reminder.calendarItemIdentifier, title: trimmed, done: false,
                                  created: reminder.creationDate ?? Date()), at: 0)
            } catch {
                NSLog("Lappet: saving reminder failed: \(error.localizedDescription)")
                NSSound.beep()
            }
            return
        }
        todos.insert(Todo(title: trimmed, done: false, created: Date()), at: 0)
        scheduleSave()
    }

    func toggle(_ todo: Todo) {
        guard let i = todos.firstIndex(where: { $0.id == todo.id }) else { return }
        if remindersState == .connected {
            guard let reminder = reminderCache[todo.id] else { return }
            reminder.isCompleted = !todo.done
            do {
                try eventStore.save(reminder, commit: true)
            } catch {
                NSLog("Lappet: updating reminder failed: \(error.localizedDescription)")
                return
            }
            todos[i].done.toggle()
            return
        }
        todos[i].done.toggle()
        scheduleSave()
    }

    func remove(_ todo: Todo) {
        if remindersState == .connected {
            if let reminder = reminderCache[todo.id] {
                do {
                    try eventStore.remove(reminder, commit: true)
                } catch {
                    NSLog("Lappet: deleting reminder failed: \(error.localizedDescription)")
                    return
                }
                reminderCache[todo.id] = nil
            }
            todos.removeAll { $0.id == todo.id }
            return
        }
        todos.removeAll { $0.id == todo.id }
        scheduleSave()
    }

    /// Hides finished to-dos from the notch. In Reminders they simply stay completed.
    func clearDone() {
        if remindersState == .connected {
            hiddenDone.formUnion(todos.filter(\.done).map(\.id))
            defaults.set(Array(hiddenDone), forKey: Self.hiddenKey)
            todos.removeAll { $0.done }
            return
        }
        todos.removeAll { $0.done }
        scheduleSave()
    }

    // MARK: Reminders

    /// Connects to Reminders; with `prompt` macOS asks the user for access the first time.
    func connectReminders(prompt: Bool, completion: (() -> Void)? = nil) {
        // Demo mode keeps its sample tasks in memory and never opens Reminders.
        guard !demo else { completion?(); return }
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess:
            didConnect()
            completion?()
        case .notDetermined:
            guard prompt else { completion?(); return }
            eventStore.requestFullAccessToReminders { [weak self] granted, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        if granted {
                            self.eventStore.reset()
                            self.didConnect()
                        } else {
                            self.remindersState = .denied
                        }
                        self.defaults.set(String(describing: self.remindersState), forKey: "reminders.state")
                        completion?()
                    }
                }
            }
        default:
            remindersState = .denied
            completion?()
        }
        defaults.set(String(describing: remindersState), forKey: "reminders.state")
    }

    func openRemindersPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Re-reads the list (also drops reminders finished on earlier days).
    func refreshReminders() {
        guard remindersState == .connected else { return }
        reloadReminders()
    }

    private func didConnect() {
        guard let list = ensureList() else {
            remindersState = .unavailable
            defaults.set("unavailable", forKey: "reminders.state")
            return
        }
        // Tasks written before the sync must reach Reminders first. If they do not, stay local
        // (nothing is lost) and try again at the next launch or the next click on Connect.
        guard migrateLocalTodos(to: list) else {
            remindersState = .unavailable
            defaults.set("unavailable", forKey: "reminders.state")
            return
        }
        remindersState = .connected
        remindersListName = list.title
        defaults.set("connected", forKey: "reminders.state")
        if storeObserver == nil {
            storeObserver = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: eventStore,
                                                                   queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleReload() }
            }
        }
        reloadReminders()
    }

    /// The "Lappet" list. An existing list with that title is used as it is; otherwise one is
    /// created in the account that Reminders uses for new lists.
    private func ensureList() -> EKCalendar? {
        let lists = eventStore.calendars(for: .reminder)
        if let id = defaults.string(forKey: Self.listIDKey), let found = lists.first(where: { $0.calendarIdentifier == id }) {
            return found
        }
        if let found = lists.first(where: { $0.title == Self.listTitle }) {
            defaults.set(found.calendarIdentifier, forKey: Self.listIDKey)
            return found
        }
        let source = eventStore.defaultCalendarForNewReminders()?.source
            ?? eventStore.sources.first { $0.sourceType == .calDAV && !$0.calendars(for: .reminder).isEmpty }
            ?? eventStore.sources.first { $0.sourceType == .local }
        guard let source else { return nil }
        let list = EKCalendar(for: .reminder, eventStore: eventStore)
        list.title = Self.listTitle
        list.source = source
        list.cgColor = NSColor.systemOrange.cgColor
        do {
            try eventStore.saveCalendar(list, commit: true)
        } catch {
            NSLog("Lappet: creating the Reminders list failed: \(error.localizedDescription)")
            return nil
        }
        defaults.set(list.calendarIdentifier, forKey: Self.listIDKey)
        return list
    }

    /// To-dos written before the sync was on move into Reminders once: all of them or none.
    /// Returns false when any of them could not be saved; the local list is then left untouched.
    private func migrateLocalTodos(to list: EKCalendar) -> Bool {
        let local = todos.filter { reminderCache[$0.id] == nil }
        guard !local.isEmpty else { return true }
        do {
            for todo in local.reversed() {
                let reminder = EKReminder(eventStore: eventStore)
                reminder.title = todo.title
                reminder.isCompleted = todo.done
                reminder.calendar = list
                try eventStore.save(reminder, commit: false)
            }
            try eventStore.commit()
        } catch {
            NSLog("Lappet: moving to-dos to Reminders failed: \(error.localizedDescription)")
            eventStore.reset() // drops the uncommitted reminders
            return false
        }
        todos = []
        scheduleSave()
        return true
    }

    private func scheduleReload() {
        reloadWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.reloadReminders() }
        }
        reloadWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func reloadReminders() {
        guard let list = ensureList() else { return }
        remindersListName = list.title
        let store = eventStore
        let predicate = store.predicateForReminders(in: [list])
        let startOfDay = Calendar.current.startOfDay(for: Date())
        store.fetchReminders(matching: predicate) { [weak self] items in
            // Open reminders, plus the ones finished today.
            let relevant = (items ?? []).filter { !$0.isCompleted || ($0.completionDate ?? .distantPast) >= startOfDay }
            let fetched = relevant.map {
                Todo(id: $0.calendarItemIdentifier, title: $0.title ?? "", done: $0.isCompleted,
                     created: $0.creationDate ?? .distantPast)
            }
            nonisolated(unsafe) let cache = Dictionary(relevant.map { ($0.calendarItemIdentifier, $0) },
                                                       uniquingKeysWith: { first, _ in first })
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.apply(fetched, cache: cache)
                }
            }
        }
    }

    private func apply(_ fetched: [Todo], cache: [String: EKReminder]) {
        reminderCache = cache
        let ids = Set(fetched.map(\.id))
        let pruned = hiddenDone.intersection(ids)
        if pruned != hiddenDone {
            hiddenDone = pruned
            defaults.set(Array(hiddenDone), forKey: Self.hiddenKey)
        }
        let visible = fetched
            .filter { !($0.done && hiddenDone.contains($0.id)) }
            .sorted { a, b in a.done != b.done ? !a.done : a.created > b.created }
        if visible != todos { todos = visible }
    }

    private func scheduleSave() {
        guard !demo else { return }
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.saveNow() }
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func saveNow() {
        saveWork = nil
        let localTodos = remindersState == .connected ? [] : todos
        writeJSON(Saved(notes: notes, selected: selectedID, todos: localTodos), to: url)
    }

    /// Writes a pending change at once. Called when the app quits, so the last edit is not lost.
    func flush() {
        guard !demo, let saveWork else { return }
        saveWork.cancel()
        saveNow()
    }
}

// MARK: - Timers and Pomodoro

@MainActor
final class TimerStore: ObservableObject {
    struct Countdown: Identifiable, Equatable {
        let id = UUID()
        var name: String
        var duration: TimeInterval
        var endDate: Date?
        var pausedRemaining: TimeInterval

        var isPaused: Bool { endDate == nil }

        func remaining(at date: Date) -> TimeInterval {
            if let endDate { return max(0, endDate.timeIntervalSince(date)) }
            return pausedRemaining
        }
    }

    enum Phase: String, Equatable {
        case focus, shortBreak, longBreak

        var title: String {
            switch self {
            case .focus: return L("Focus")
            case .shortBreak: return L("Short break")
            case .longBreak: return L("Long break")
            }
        }

        var minutes: Double {
            switch self {
            case .focus: return 25
            case .shortBreak: return 5
            case .longBreak: return 15
            }
        }

        /// What follows `phase` in round `round` (1...4): a long break after the fourth focus.
        static func next(after phase: Phase, round: Int) -> Phase {
            if phase == .focus { return round % 4 == 0 ? .longBreak : .shortBreak }
            return .focus
        }

        /// The round a new focus phase belongs to, coming from `phase` in round `round`.
        static func round(enteringFocusFrom phase: Phase, round: Int) -> Int {
            phase == .longBreak ? 1 : round + 1
        }
    }

    struct Pomodoro: Equatable {
        var phase: Phase = .focus
        var round = 1
        var endDate: Date?
        var pausedRemaining: TimeInterval = Phase.focus.minutes * 60

        var isRunning: Bool { endDate != nil }

        func remaining(at date: Date) -> TimeInterval {
            if let endDate { return max(0, endDate.timeIntervalSince(date)) }
            return pausedRemaining
        }
    }

    enum FinishedAction: Equatable {
        case repeatTimer(name: String, duration: TimeInterval)
        case nextPhase(Phase)
    }

    struct Finished: Equatable {
        let id = UUID()
        let title: String
        let subtitle: String
        let action: FinishedAction
        let date = Date()
    }

    @Published private(set) var timers: [Countdown] = []
    @Published var pomodoro = Pomodoro()
    @Published private(set) var finished: Finished?
    @Published var draftMinutes: Int = 5

    private var ticker: Timer?
    private let settings: AppSettings

    init(settings: AppSettings, demo: Bool = false) {
        self.settings = settings
        guard demo else { return }
        draftMinutes = DemoData.draftMinutes
        let now = Date()
        timers = DemoData.timers.map { name, duration, left in
            Countdown(name: name, duration: duration, endDate: now.addingTimeInterval(left), pausedRemaining: left)
        }
        pomodoro.pausedRemaining = DemoData.pomodoroRemaining
        pomodoro.endDate = now.addingTimeInterval(DemoData.pomodoroRemaining)
        ensureTicker()
    }

    var hasRunning: Bool { timers.contains { !$0.isPaused } || pomodoro.isRunning }

    /// The timer that ends soonest (for the live activity next to the notch).
    func soonest(at date: Date) -> (title: String, remaining: TimeInterval, isFocus: Bool?)? {
        var best: (String, TimeInterval, Bool?)?
        for timer in timers where !timer.isPaused {
            let r = timer.remaining(at: date)
            if best == nil || r < best!.1 { best = (timer.name, r, nil) }
        }
        if pomodoro.isRunning {
            let r = pomodoro.remaining(at: date)
            if best == nil || r < best!.1 { best = (pomodoro.phase.title, r, pomodoro.phase == .focus) }
        }
        return best.map { (title: $0.0, remaining: $0.1, isFocus: $0.2) }
    }

    // MARK: Countdown timers

    func adjustDraft(by minutes: Int) {
        let next = min(180, max(1, draftMinutes + minutes))
        if next != draftMinutes {
            draftMinutes = next
            settings.haptic()
        }
    }

    func startDraft() {
        start(name: L("%lld min timer", draftMinutes), duration: TimeInterval(draftMinutes * 60))
    }

    func start(name: String, duration: TimeInterval) {
        timers.append(Countdown(name: name, duration: duration, endDate: Date().addingTimeInterval(duration),
                                pausedRemaining: duration))
        ensureTicker()
    }

    func togglePause(_ timer: Countdown) {
        guard let i = timers.firstIndex(where: { $0.id == timer.id }) else { return }
        let now = Date()
        if let end = timers[i].endDate {
            timers[i].pausedRemaining = max(0, end.timeIntervalSince(now))
            timers[i].endDate = nil
        } else {
            timers[i].endDate = now.addingTimeInterval(timers[i].pausedRemaining)
        }
        ensureTicker()
    }

    func cancel(_ timer: Countdown) {
        timers.removeAll { $0.id == timer.id }
    }

    // MARK: Pomodoro

    func togglePomodoro() {
        let now = Date()
        if let end = pomodoro.endDate {
            pomodoro.pausedRemaining = max(0, end.timeIntervalSince(now))
            pomodoro.endDate = nil
        } else {
            pomodoro.endDate = now.addingTimeInterval(pomodoro.pausedRemaining)
        }
        ensureTicker()
    }

    func skipPhase() {
        startPhase(Phase.next(after: pomodoro.phase, round: pomodoro.round), running: pomodoro.isRunning)
    }

    func resetPomodoro() {
        pomodoro = Pomodoro()
    }

    private func startPhase(_ phase: Phase, running: Bool) {
        if phase == .focus && pomodoro.phase != .focus {
            pomodoro.round = Phase.round(enteringFocusFrom: pomodoro.phase, round: pomodoro.round)
        }
        pomodoro.phase = phase
        let duration = phase.minutes * 60
        pomodoro.pausedRemaining = duration
        pomodoro.endDate = running ? Date().addingTimeInterval(duration) : nil
        ensureTicker()
    }

    // MARK: Finished card

    func repeatFinished() {
        guard let finished else { return }
        self.finished = nil
        switch finished.action {
        case let .repeatTimer(name, duration):
            start(name: name, duration: duration)
        case let .nextPhase(phase):
            startPhase(phase, running: true)
        }
    }

    func dismissFinished() {
        finished = nil
    }

    // MARK: Ticking

    private func ensureTicker() {
        guard ticker == nil, hasRunning else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func tick() {
        let now = Date()
        if let done = timers.first(where: { !$0.isPaused && $0.remaining(at: now) <= 0 }) {
            timers.removeAll { $0.id == done.id }
            fire(Finished(title: done.name, subtitle: L("Time is up"),
                          action: .repeatTimer(name: done.name, duration: done.duration)))
        }
        if pomodoro.isRunning && pomodoro.remaining(at: now) <= 0 {
            let ended = pomodoro.phase
            let next = Phase.next(after: ended, round: pomodoro.round)
            pomodoro.endDate = nil
            pomodoro.pausedRemaining = 0
            let subtitle = ended == .focus ? L("Well done! Next: %@.", next.title.lowercased()) : L("Break is over, back to work.")
            fire(Finished(title: L("%@ finished", ended.title), subtitle: subtitle, action: .nextPhase(next)))
            // Prepare the next phase so Pomodoro shows it, paused.
            startPhase(next, running: false)
        }
        if let finished, now.timeIntervalSince(finished.date) > 60 {
            self.finished = nil
        }
        if !hasRunning && finished == nil {
            ticker?.invalidate()
            ticker = nil
        }
    }

    private func fire(_ info: Finished) {
        finished = info
        let sound = NSSound(named: NSSound.Name("Glass"))
        sound?.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { NSSound(named: NSSound.Name("Glass"))?.play() }
        settings.haptic(.levelChange)
    }
}
