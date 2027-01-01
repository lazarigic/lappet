import AppKit

// MARK: - Processor, memory and disk

/// Reads how busy the Mac is. Samples only while the Mac workspace is on screen.
@MainActor
final class SystemMonitor: ObservableObject {
    struct Reading: Equatable, Sendable {
        var cpu = 0.0
        var memoryUsed = 0.0
        var memoryTotal = 1.0
        var diskFree = 0.0
        var diskTotal = 1.0

        var memory: Double { memoryUsed / max(1, memoryTotal) }
        var disk: Double { 1 - diskFree / max(1, diskTotal) }
    }

    @Published private(set) var reading = Reading()

    private let demo: Bool
    private var timer: Timer?
    private var lastTicks: (busy: UInt64, total: UInt64)?

    init(demo: Bool = false) {
        self.demo = demo
        if demo { reading = DemoData.system }
    }

    func start() {
        guard !demo, timer == nil else { return }
        sample()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        lastTicks = nil
    }

    private func sample() {
        var next = reading
        if let ticks = Self.cpuTicks() {
            if let last = lastTicks { next.cpu = Self.load(from: last, to: ticks) }
            lastTicks = ticks
        }
        next.memoryTotal = Double(ProcessInfo.processInfo.physicalMemory)
        next.memoryUsed = Self.usedMemory() ?? next.memoryUsed
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        if let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: keys),
           let total = values.volumeTotalCapacity, let free = values.volumeAvailableCapacityForImportantUsage {
            next.diskTotal = Double(total)
            next.diskFree = Double(free)
        }
        if next != reading { reading = next }
    }

    /// The busy share of the processor between two counters, from 0 to 1.
    nonisolated static func load(from a: (busy: UInt64, total: UInt64), to b: (busy: UInt64, total: UInt64)) -> Double {
        guard b.total > a.total, b.busy >= a.busy else { return 0 }
        return min(1, Double(b.busy - a.busy) / Double(b.total - a.total))
    }

    private static func cpuTicks() -> (busy: UInt64, total: UInt64)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks
        let busy = UInt64(t.0) + UInt64(t.1) + UInt64(t.3)
        return (busy, busy + UInt64(t.2))
    }

    /// App, wired and compressed memory, the way Activity Monitor adds up "Memory Used".
    private static func usedMemory() -> Double? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let app = Int64(info.internal_page_count) - Int64(info.purgeable_count)
        let pages = max(0, app) + Int64(info.wire_count) + Int64(info.compressor_page_count)
        return Double(pages) * Double(sysconf(_SC_PAGESIZE))
    }
}

// MARK: - Time per app

/// How long each app was in front today. Off until you turn it on; only today is kept.
@MainActor
final class AppUsageStore: ObservableObject {
    struct Today: Codable, Equatable, Sendable {
        var start: Date
        var seconds: [String: TimeInterval] = [:]
    }

    struct Row: Identifiable {
        let id: String
        let name: String
        let icon: NSImage?
        let seconds: TimeInterval
    }

    @Published private(set) var rows: [Row] = []
    @Published private(set) var total: TimeInterval = 0

    /// Time stops counting after this long without a key press or pointer movement.
    nonisolated static let idleLimit: TimeInterval = 2 * 60
    private nonisolated static let interval: TimeInterval = 10

    private let demo: Bool
    private var today = Today(start: Date())
    private var timer: Timer?
    private var ticks = 0
    /// While the workspace is on screen the list follows the count.
    var isShown = false { didSet { if isShown { refresh() } } }

    private static var fileURL: URL { AppInfo.supportFile("app-time.json") }

    init(demo: Bool = false) {
        self.demo = demo
    }

    func update(enabled: Bool) {
        if demo {
            rows = enabled ? DemoData.appTime.map { Row(id: $0.0, name: $0.0, icon: nil, seconds: $0.1) } : []
            total = rows.reduce(0) { $0 + $1.seconds }
            return
        }
        timer?.invalidate()
        timer = nil
        guard enabled else {
            // Turning it off also forgets what was counted.
            today = Today(start: Date())
            DiskStore.remove(Self.fileURL)
            refresh()
            return
        }
        DiskStore.finish()
        if let data = try? Data(contentsOf: Self.fileURL), let saved = try? JSONDecoder().decode(Today.self, from: data) {
            today = saved
        }
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }

    private func tick() {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        today = Self.adding(Self.interval, to: front, in: today, idle: UserIdle.seconds(), now: Date())
        ticks += 1
        if ticks % 6 == 0 { DiskStore.write(today, to: Self.fileURL) }
        if isShown { refresh() }
    }

    /// Adds time to the app in front, unless nobody is there. A new day starts from zero.
    nonisolated static func adding(_ seconds: TimeInterval, to app: String?, in today: Today, idle: TimeInterval,
                                   now: Date, calendar: Calendar = .current) -> Today {
        var next = calendar.isDate(today.start, inSameDayAs: now) ? today : Today(start: now)
        guard let app, app != "com.apple.loginwindow", idle < idleLimit else { return next }
        next.seconds[app, default: 0] += seconds
        return next
    }

    /// Looks up names and icons, when the workspace is shown.
    func refresh() {
        guard !demo else { return }
        today = Self.adding(0, to: nil, in: today, idle: 0, now: Date())
        total = today.seconds.values.reduce(0, +)
        rows = today.seconds.sorted { $0.value > $1.value }.prefix(5).map { id, seconds in
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            return Row(id: id, name: url.map(LauncherStore.name) ?? id,
                       icon: url.map { NSWorkspace.shared.icon(forFile: $0.path) }, seconds: seconds)
        }
    }

    func flush() {
        if timer != nil { DiskStore.write(today, to: Self.fileURL) }
    }
}
