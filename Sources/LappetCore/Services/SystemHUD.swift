import AppKit
import ApplicationServices
import Carbon.HIToolbox
import AudioToolbox
import CoreAudio
import Combine

// MARK: - Volume / brightness HUD

/// Watches the output volume and the display brightness and publishes a short-lived HUD event.
/// With Accessibility allowed it can also take over the media keys so only our HUD shows.
@MainActor
final class SystemHUD: ObservableObject {
    enum Kind: Equatable { case volume, brightness }

    struct Event: Equatable {
        let id = UUID()
        var kind: Kind
        var level: Double
        var muted: Bool
    }

    @Published private(set) var event: Event?
    @Published private(set) var tapActive = false

    private let settings: AppSettings
    private var hideWork: DispatchWorkItem?
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var volumeListener: AudioObjectPropertyListenerBlock?
    private var defaultListener: AudioObjectPropertyListenerBlock?
    private var brightnessTimer: Timer?
    private var lastBrightness: Float = -1
    private var lastKeyBrightness = Date.distantPast
    private var lastVolumeSet = Date.distantPast
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var bag = Set<AnyCancellable>()

    private typealias GetBrightness = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (UInt32, Float) -> Int32
    private let getBrightness: GetBrightness?
    private let setBrightness: SetBrightness?

    init(settings: AppSettings) {
        self.settings = settings
        let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
        getBrightness = dlsym(handle, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: GetBrightness.self) }
        setBrightness = dlsym(handle, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: SetBrightness.self) }
    }

    var accessibilityTrusted: Bool { AXIsProcessTrusted() }

    func start() {
        installDefaultDeviceListener()
        attachVolumeListener()
        lastBrightness = currentBrightness() ?? -1
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollBrightness() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        brightnessTimer = timer

        settings.$replaceSystemHUD
            .combineLatest(settings.$hudEnabled)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateTap() }
            .store(in: &bag)

        // Accessibility may be granted while we run: check again now and then.
        let retry = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.settings.replaceSystemHUD && self.settings.hudEnabled && !self.tapActive { self.updateTap() }
            }
        }
        RunLoop.main.add(retry, forMode: .common)
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    private func show(_ kind: Kind, level: Double, muted: Bool = false) {
        guard settings.hudEnabled else { return }
        event = Event(kind: kind, level: min(1, max(0, level)), muted: muted)
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.event = nil }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    // MARK: Volume (CoreAudio)

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static let volumeAddress = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                               scope: kAudioDevicePropertyScopeOutput)
    private static let muteAddress = address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput)

    private func defaultOutputDevice() -> AudioObjectID {
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }

    private func installDefaultDeviceListener() {
        var addr = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.attachVolumeListener() } }
        }
        defaultListener = block
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, DispatchQueue.main, block)
    }

    private func attachVolumeListener() {
        if let listener = volumeListener, deviceID != kAudioObjectUnknown {
            var v = Self.volumeAddress
            var m = Self.muteAddress
            AudioObjectRemovePropertyListenerBlock(deviceID, &v, DispatchQueue.main, listener)
            AudioObjectRemovePropertyListenerBlock(deviceID, &m, DispatchQueue.main, listener)
        }
        deviceID = defaultOutputDevice()
        guard deviceID != kAudioObjectUnknown else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.volumeChanged() } }
        }
        volumeListener = block
        var v = Self.volumeAddress
        var m = Self.muteAddress
        AudioObjectAddPropertyListenerBlock(deviceID, &v, DispatchQueue.main, block)
        AudioObjectAddPropertyListenerBlock(deviceID, &m, DispatchQueue.main, block)
    }

    func currentVolume() -> (level: Double, muted: Bool)? {
        guard deviceID != kAudioObjectUnknown else { return nil }
        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        var v = Self.volumeAddress
        guard AudioObjectGetPropertyData(deviceID, &v, 0, nil, &size, &volume) == noErr else { return nil }
        var mute: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        var m = Self.muteAddress
        AudioObjectGetPropertyData(deviceID, &m, 0, nil, &size, &mute)
        return (Double(volume), mute != 0)
    }

    private func volumeChanged() {
        guard let (level, muted) = currentVolume() else { return }
        show(.volume, level: level, muted: muted)
    }

    private func setVolume(_ level: Double) {
        guard deviceID != kAudioObjectUnknown else { return }
        var volume = Float32(min(1, max(0, level)))
        var v = Self.volumeAddress
        AudioObjectSetPropertyData(deviceID, &v, 0, nil, UInt32(MemoryLayout<Float32>.size), &volume)
        if volume > 0 { setMute(false) }
    }

    private func setMute(_ muted: Bool) {
        var value: UInt32 = muted ? 1 : 0
        var m = Self.muteAddress
        AudioObjectSetPropertyData(deviceID, &m, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }

    // MARK: Brightness

    private func currentBrightness() -> Float? {
        guard let getBrightness else { return nil }
        var value: Float = 0
        return getBrightness(CGMainDisplayID(), &value) == 0 ? value : nil
    }

    /// No notification exists for brightness: poll it, and only show the HUD for
    /// jumps like a key press (auto-brightness moves in tiny steps).
    private func pollBrightness() {
        guard settings.hudEnabled, let value = currentBrightness() else { return }
        defer { lastBrightness = value }
        guard lastBrightness >= 0 else { return }
        let delta = abs(value - lastBrightness)
        if delta >= 0.04 && Date().timeIntervalSince(lastKeyBrightness) > 0.3 {
            show(.brightness, level: Double(value))
        }
    }

    private func stepBrightness(up: Bool, fine: Bool) {
        guard let setBrightness, let current = currentBrightness() else { return }
        let step: Float = fine ? 1.0 / 64 : 1.0 / 16
        let next = min(1, max(0, (current / step).rounded() * step + (up ? step : -step)))
        _ = setBrightness(CGMainDisplayID(), next)
        lastBrightness = next
        lastKeyBrightness = Date()
        show(.brightness, level: Double(next))
    }

    private func stepVolume(up: Bool, fine: Bool) {
        guard let (level, muted) = currentVolume() else { return }
        let step = fine ? 1.0 / 64 : 1.0 / 16
        if muted && up {
            setMute(false)
        }
        let next = min(1, max(0, (level / step).rounded() * step + (up ? step : -step)))
        setVolume(next)
        show(.volume, level: next, muted: next == 0)
    }

    private func toggleMute() {
        guard let (level, muted) = currentVolume() else { return }
        setMute(!muted)
        show(.volume, level: level, muted: !muted)
    }

    // MARK: Media key tap (replaces the system pop-up)

    private func updateTap() {
        let want = settings.replaceSystemHUD && settings.hudEnabled
        if want && tap == nil && AXIsProcessTrusted() {
            installTap()
        } else if !want, let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
            self.tap = nil
            tapSource = nil
        }
        tapActive = tap != nil
    }

    private func installTap() {
        let mask = CGEventMask(1) << 14 // NX_SYSDEFINED
        let info = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: mask,
                                           callback: mediaKeyCallback, userInfo: info) else { return }
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        tap = port
        tapSource = source
    }

    fileprivate func reenableTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    /// Returns true when the key was handled and must be swallowed.
    fileprivate func handleMediaKey(code: Int, down: Bool, flags: NSEvent.ModifierFlags) -> Bool {
        guard MediaKey.handled.contains(code) else { return false }
        // ⌥ + key opens the matching System Settings pane: leave that to macOS.
        if flags.contains(.option) && !flags.contains(.shift) { return false }
        // A level Lappet cannot read (an external display, an audio device without a volume
        // control) stays with macOS, so the key never goes dead.
        let isBrightness = code == MediaKey.brightnessUp || code == MediaKey.brightnessDown
        if isBrightness ? (setBrightness == nil || currentBrightness() == nil) : currentVolume() == nil {
            return false
        }
        guard down else { return true }
        let fine = flags.contains(.option) && flags.contains(.shift)
        switch code {
        case MediaKey.soundUp: stepVolume(up: true, fine: fine)
        case MediaKey.soundDown: stepVolume(up: false, fine: fine)
        case MediaKey.mute: toggleMute()
        case MediaKey.brightnessUp: stepBrightness(up: true, fine: fine)
        case MediaKey.brightnessDown: stepBrightness(up: false, fine: fine)
        default: return false
        }
        return true
    }
}

/// Key codes from IOKit's ev_keymap.h (NX_KEYTYPE_*).
private enum MediaKey {
    static let soundUp = 0
    static let soundDown = 1
    static let brightnessUp = 2
    static let brightnessDown = 3
    static let mute = 7
    static let handled: Set<Int> = [soundUp, soundDown, brightnessUp, brightnessDown, mute]
}

private func mediaKeyCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                              userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let hud = Unmanaged<SystemHUD>.fromOpaque(userInfo).takeUnretainedValue()
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainActor.assumeIsolated { hud.reenableTap() }
        return Unmanaged.passUnretained(event)
    }
    guard type.rawValue == 14, let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else {
        return Unmanaged.passUnretained(event)
    }
    let data = ns.data1
    let code = (data & 0xFFFF0000) >> 16
    let state = (data & 0xFF00) >> 8
    let down = state == 0xA
    let flags = ns.modifierFlags
    let swallow = MainActor.assumeIsolated { hud.handleMediaKey(code: code, down: down, flags: flags) }
    return swallow ? nil : Unmanaged.passUnretained(event)
}

// MARK: - Headphones (AirPods) connect

/// Notices when a Bluetooth audio device becomes available and reads its battery.
@MainActor
final class HeadphonesMonitor: ObservableObject {
    struct Connected: Equatable {
        let id = UUID()
        var name: String
        var battery: Int?
        var symbol: String
    }

    @Published private(set) var connected: Connected?

    private var known: Set<AudioObjectID> = []
    private var listener: AudioObjectPropertyListenerBlock?
    private var hideWork: DispatchWorkItem?

    func start() {
        known = Set(bluetoothOutputs().map(\.id))
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.devicesChanged() } }
        }
        listener = block
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, DispatchQueue.main, block)
    }

    private func devicesChanged() {
        let outputs = bluetoothOutputs()
        let ids = Set(outputs.map(\.id))
        let added = outputs.filter { !known.contains($0.id) }
        known = ids
        guard let device = added.first else { return }
        announce(name: device.name)
    }

    /// Shows the card right away and fills in the battery when it is known.
    /// Pass `battery` to skip the lookup (used by the `preview:headphones` command).
    func announce(name: String, battery: Int? = nil) {
        let symbol = Self.symbol(for: name)
        connected = Connected(name: name, battery: battery, symbol: symbol)
        scheduleHide(after: 5)
        guard battery == nil else { return }
        let key = connected?.id
        DispatchQueue.global(qos: .userInitiated).async {
            let battery = Self.readBattery(named: name)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let battery, self.connected?.id == key else { return }
                    self.connected?.battery = battery
                }
            }
        }
    }

    private func scheduleHide(after seconds: Double) {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.connected = nil }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    nonisolated static func symbol(for name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("airpods max") { return "airpodsmax" }
        if lower.contains("airpods pro") { return "airpodspro" }
        if lower.contains("airpods") { return "airpods" }
        if lower.contains("beats") { return "beats.headphones" }
        return "headphones"
    }

    private func bluetoothOutputs() -> [(id: AudioObjectID, name: String)] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var transport: UInt32 = 0
            var tSize = UInt32(MemoryLayout<UInt32>.size)
            var tAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                                   mScope: kAudioObjectPropertyScopeGlobal,
                                                   mElement: kAudioObjectPropertyElementMain)
            AudioObjectGetPropertyData(id, &tAddr, 0, nil, &tSize, &transport)
            guard transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE else { return nil }
            // Output devices only.
            var sAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                   mScope: kAudioDevicePropertyScopeOutput,
                                                   mElement: kAudioObjectPropertyElementMain)
            var sSize: UInt32 = 0
            AudioObjectGetPropertyDataSize(id, &sAddr, 0, nil, &sSize)
            guard sSize > 0 else { return nil }
            var name: Unmanaged<CFString>?
            var nSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var nAddr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                                   mScope: kAudioObjectPropertyScopeGlobal,
                                                   mElement: kAudioObjectPropertyElementMain)
            AudioObjectGetPropertyData(id, &nAddr, 0, nil, &nSize, &name)
            let string = name?.takeRetainedValue() as String? ?? L("Headphones")
            return (id, string)
        }
    }

    /// Battery from System Information (the lower of both earbuds, or the single value).
    nonisolated static func readBattery(named name: String) -> Int? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["SPBluetoothDataType"] as? [[String: Any]] else { return nil }
        for item in items {
            for entry in item["device_connected"] as? [[String: Any]] ?? [] {
                for (deviceName, value) in entry
                where deviceName == name || deviceName.hasSuffix(name) || name.hasSuffix(shortDeviceName(deviceName)) {
                    guard let info = value as? [String: Any] else { continue }
                    let keys = ["device_batteryLevelLeft", "device_batteryLevelRight", "device_batteryLevelMain"]
                    let levels = keys.compactMap { (info[$0] as? String).flatMap { Int($0.replacingOccurrences(of: "%", with: "")) } }
                    if let lowest = levels.min() { return lowest }
                }
            }
        }
        return nil
    }
}

// MARK: - Global keyboard shortcuts (⌃⌘1 … ⌃⌘5)

@MainActor
final class HotKeys {
    private var refs: [EventHotKeyRef?] = []
    private var handler: EventHandlerRef?
    var onPress: (Int) -> Void = { _ in }

    /// Takes ⌃⌘1 and up for `count` workspaces. Call it again when the number changes.
    func register(count: Int) {
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let info = Unmanaged.passUnretained(self).toOpaque()
            InstallEventHandler(GetApplicationEventTarget(), hotKeyCallback, 1, &spec, info, &handler)
        }
        refs.compactMap { $0 }.forEach { UnregisterEventHotKey($0) }
        refs = []
        let keyCodes = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6,
                        kVK_ANSI_7, kVK_ANSI_8]
        for index in 0..<min(count, keyCodes.count) {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x4C505421), id: UInt32(index)) // 'LPT!'
            RegisterEventHotKey(UInt32(keyCodes[index]), UInt32(controlKey | cmdKey), id,
                                GetApplicationEventTarget(), 0, &ref)
            refs.append(ref)
        }
    }

    fileprivate func fire(_ id: UInt32) {
        onPress(Int(id))
    }
}

private func hotKeyCallback(_ next: EventHandlerCallRef?, _ event: EventRef?, _ userInfo: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event, let userInfo else { return OSStatus(eventNotHandledErr) }
    var id = EventHotKeyID()
    GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                      MemoryLayout<EventHotKeyID>.size, nil, &id)
    let keys = Unmanaged<HotKeys>.fromOpaque(userInfo).takeUnretainedValue()
    MainActor.assumeIsolated { keys.fire(id.id) }
    return noErr
}
