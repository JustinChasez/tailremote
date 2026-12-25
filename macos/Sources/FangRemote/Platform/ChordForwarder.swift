import AppKit
import ApplicationServices
import CoreGraphics

// Forwards local ⌘Tab / ⌘⇧Tab to the remote machine while a FangRemote viewer window is
// frontmost. A session event tap swallows the chord so the local app switcher never engages,
// then reposts it straight to the browser process: postToPid bypasses both the switcher and
// this tap (verified empirically on Darwin 27), so a repost loop is impossible. Every other
// event passes through untouched.

private var frChordTap: CFMachPort?
private var frChordTapSource: CFRunLoopSource?
private var frChordSwallowedTabDown = false

private let frChordTapCallback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        NSLog("FangRemote chord forwarder: tap disabled by system, re-enabling")
        frChordSwallowedTabDown = false
        if let tap = frChordTap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    if type == .keyDown {
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags
        if code == ChordForwarder.tabKeyCode, flags.contains(.maskCommand),
           let target = ChordForwarder.focusedViewerTarget(),
           ChordForwarder.isViewerChord(keyCode: code, flags: flags,
                                        frontmostBundleID: target.bundleID,
                                        windowTitle: target.title) {
            frChordSwallowedTabDown = true
            // Repost the chord to the browser process; the viewer page forwards keys it
            // receives like any other (web/input.js hardwareKey), on to the remote host.
            for down in [true, false] {
                if let repost = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(clamping: code), keyDown: down) {
                    repost.flags = flags
                    repost.postToPid(target.pid)
                }
            }
            return nil // swallow: the local switcher must never see the chord
        }
        return Unmanaged.passUnretained(event)
    }
    if type == .keyUp {
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        if code == ChordForwarder.tabKeyCode, frChordSwallowedTabDown {
            frChordSwallowedTabDown = false
            return nil // matching key-up belongs to the reposted pair, not the local app
        }
    }
    return Unmanaged.passUnretained(event)
}

enum ChordForwarder {
    static let enabledKey = "FangRemote.forwardCmdTab"
    static let tabKeyCode: Int64 = 48

    // Defaults to on: forwarding is the point of the feature, and the viewer-window gate
    // keeps local ⌘Tab working everywhere else.
    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) == nil || UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    // Pure gate predicate — unit-tested without a live tap.
    static func isViewerChord(keyCode: Int64, flags: CGEventFlags,
                              frontmostBundleID: String?, windowTitle: String?) -> Bool {
        guard keyCode == tabKeyCode, flags.contains(.maskCommand) else { return false }
        guard let bid = frontmostBundleID else { return false }
        guard bid == "com.apple.Safari" || AppDelegate.isRecognizedChromiumAppModeBundleID(bid) else { return false }
        guard let title = windowTitle?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return false }
        return title.contains("fangremote")
    }

    // Frontmost app + its focused window title. Bundle filtering lives in isViewerChord.
    static func focusedViewerTarget() -> (pid: pid_t, bundleID: String, title: String)? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let bid = app.bundleIdentifier else { return nil }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var windowRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &windowRef) == .success,
              let window = windowRef else { return nil }
        var titleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &titleRef) == .success,
              let title = titleRef as? String else { return nil }
        return (app.processIdentifier, bid, title)
    }

    @MainActor
    static func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        if enabled { start(promptForAccess: true) } else { stop() }
    }

    @MainActor
    static func start(promptForAccess: Bool = false) {
        guard isEnabled, frChordTap == nil else { return }
        guard AXIsProcessTrusted() else {
            if promptForAccess { _ = PlatformPermissions.request("control") }
            // Accessibility is usually granted while the app is already running: keep checking.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { start() }
            return
        }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.keyUp.rawValue)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .defaultTap, eventsOfInterest: mask,
                                          callback: frChordTapCallback, userInfo: nil) else {
            NSLog("FangRemote chord forwarder: event tap creation failed")
            return
        }
        NSLog("FangRemote chord forwarder: capturing Cmd+Tab")
        frChordTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        frChordTapSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    @MainActor
    static func stop() {
        if let source = frChordTapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap = frChordTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        frChordTapSource = nil
        frChordTap = nil
        frChordSwallowedTabDown = false
    }
}