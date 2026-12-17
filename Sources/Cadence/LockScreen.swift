import AppKit
import IOKit.pwr_mgt

/// Puts windows in a private "space" that macOS draws above everything,
/// including the lock screen. Uses undocumented SkyLight calls, looked up at
/// runtime so a missing symbol just disables the feature instead of crashing.
@MainActor
final class LockScreenLayer {
    static let shared = LockScreenLayer()

    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias SpaceSetLevel = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

    private var connection: Int32 = 0
    private var space: Int32 = 0
    private var addWindows: AddWindows?
    private(set) var available = false

    private init() {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW) else {
            Log.write("lock screen: SkyLight not found"); return
        }
        func sym<T>(_ name: String, _: T.Type) -> T? {
            dlsym(lib, name).map { unsafeBitCast($0, to: T.self) }
        }
        guard let main = sym("SLSMainConnectionID", MainConnection.self),
              let create = sym("SLSSpaceCreate", SpaceCreate.self),
              let setLevel = sym("SLSSpaceSetAbsoluteLevel", SpaceSetLevel.self),
              let show = sym("SLSShowSpaces", ShowSpaces.self),
              let add = sym("SLSSpaceAddWindowsAndRemoveFromSpaces", AddWindows.self)
        else { Log.write("lock screen: missing SkyLight functions"); return }

        connection = main()
        space = create(connection, 1, 0)
        let levelErr = setLevel(connection, space, 400)   // above the lock screen shield
        let showErr = show(connection, [space] as CFArray)
        addWindows = add
        available = space != 0
        Log.write("lock screen: space \(space), setLevel=\(levelErr), show=\(showErr)")
    }

    func adopt(_ window: NSWindow) {
        guard available, let addWindows else { return }
        window.canBecomeVisibleWithoutLogin = true
        let err = addWindows(connection, space, [window.windowNumber] as CFArray, 7)
        Log.write("lock screen: window \(window.windowNumber) moved, err=\(err)")
    }
}

/// Stops the display sleeping while music plays, so the lock screen lyrics stay visible.
@MainActor
final class DisplayAwake {
    private var assertion: IOPMAssertionID = 0
    private var held = false

    func set(_ on: Bool) {
        if on == held { return }
        if on {
            held = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                               IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                               "Cadence is showing lyrics" as CFString,
                                               &assertion) == kIOReturnSuccess
        } else {
            IOPMAssertionRelease(assertion)
            held = false
        }
    }
}

/// Tracks whether the Mac is locked, from the system's lock/unlock notifications.
@MainActor
final class ScreenLockState: ObservableObject {
    static let shared = ScreenLockState()
    @Published private(set) var isLocked = false { didSet { lockedAt = Date(); watchInput() } }
    /// Someone is using the keyboard, mouse or trackpad on the lock screen
    /// (most likely to unlock), so Cadence should step aside.
    @Published private(set) var userActive = false

    private var lockedAt = Date()
    private var inputTimer: Timer?
    private static let quietAfter: TimeInterval = 5   // seconds without input before lyrics return

    private func watchInput() {
        inputTimer?.invalidate()
        inputTimer = nil
        userActive = false
        guard isLocked else { return }
        inputTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
            MainActor.assumeIsolated { ScreenLockState.shared.checkInput() }
        }
    }

    private func checkInput() {
        guard let idle = Self.secondsSinceInput() else { return }
        let lastInput = Date().addingTimeInterval(-idle)
        // The key press or click that locked the Mac doesn't count.
        let active = lastInput > lockedAt.addingTimeInterval(1.5) && idle < Self.quietAfter
        if active != userActive {
            userActive = active
            Log.write(active ? "lock screen: input seen, hiding lyrics" : "lock screen: quiet, showing lyrics")
        }
    }

    /// Time since the last keyboard, mouse or trackpad input, system-wide.
    private static func secondsSinceInput() -> Double? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let value = IORegistryEntryCreateCFProperty(service, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue()
        return (value as? NSNumber).map { $0.doubleValue / 1_000_000_000 }
    }

    private init() {
        // Ask once at startup, in case Cadence launches while the Mac is already locked.
        if let info = CGSessionCopyCurrentDictionary() as? [String: Any] {
            isLocked = (info["CGSSessionScreenIsLocked"] as? Bool) ?? false
        }
        watchInput()   // didSet does not run inside init
        let dnc = DistributedNotificationCenter.default()
        for (name, locked) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            dnc.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    ScreenLockState.shared.isLocked = locked
                    Log.write("screen \(locked ? "locked" : "unlocked")")
                }
            }
        }
    }
}
