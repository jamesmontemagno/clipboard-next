import AppKit
import ApplicationServices
import Carbon
import SwiftUI

@MainActor
@Observable
final class TypingController {
    private(set) var enabled = false
    private(set) var error: String?
    private(set) var shortcut: Int
    private(set) var speed: Int
    let typer: SnippetTyper

    @ObservationIgnored private var hotKey: EventHotKeyRef?
    @ObservationIgnored private var handler: EventHandlerRef?
    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private let defaults: UserDefaults

    init(queue: DemoQueue, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        shortcut = defaults.integer(forKey: "typingShortcut") == 1 ? 1 : 0
        let savedSpeed = defaults.integer(forKey: "typingSpeed")
        speed = savedSpeed == 0 ? 25 : min(max(savedSpeed, 1), 120)
        typer = SnippetTyper(queue: queue, captureTarget: Self.captureTarget, send: Self.send)
    }

    func enable() {
        #if APP_STORE
        error = "Typing is unavailable in the sandboxed Mac App Store build."
        return
        #else
        guard AXIsProcessTrusted() else {
            // The SDK imports kAXTrustedCheckOptionPrompt as mutable global state.
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
            error = "Allow Accessibility access in System Settings, then enable typing again."
            return
        }
        guard CGPreflightPostEventAccess() || CGRequestPostEventAccess() else {
            error = "Allow keyboard event posting in System Settings, then enable typing again."
            return
        }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            let result = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            guard result == noErr, identifier.signature == 0x434E5459, identifier.id == 1 else {
                return OSStatus(eventNotHandledErr)
            }
            MainActor.assumeIsolated {
                Unmanaged<TypingController>.fromOpaque(context).takeUnretainedValue().trigger()
            }
            return noErr
        }
        guard InstallEventHandler(GetApplicationEventTarget(), callback, 1, &type,
                                  Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr else {
            error = "Could not install the global typing shortcut."
            return
        }
        let key = shortcut == 1 ? kVK_F11 : kVK_F12
        let identifier = EventHotKeyID(signature: 0x434E5459, id: 1)
        guard RegisterEventHotKey(UInt32(key), UInt32(controlKey | shiftKey), identifier,
                                  GetApplicationEventTarget(), 0, &hotKey) == noErr else {
            if let handler { RemoveEventHandler(handler) }
            handler = nil
            error = "The typing shortcut is unavailable. Choose another shortcut and retry."
            return
        }
        enabled = true
        error = nil
        #endif
    }

    func disable() {
        typer.cancel()
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
        enabled = false
        panel?.orderOut(nil)
    }

    func setShortcut(_ value: Int) {
        let wasEnabled = enabled
        if wasEnabled { disable() }
        shortcut = value == 1 ? 1 : 0
        defaults.set(shortcut, forKey: "typingShortcut")
        if wasEnabled { enable() }
    }

    func setSpeed(_ value: Int) {
        speed = min(max(value, 1), 120)
        defaults.set(speed, forKey: "typingSpeed")
    }

    private func trigger() {
        guard enabled, !typer.isTyping else { return }
        typer.start(speed: speed)
        if typer.message != nil { showProgress() }
    }

    private func showProgress() {
        if panel == nil {
            let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 70),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.isFloatingPanel = true
            window.becomesKeyOnlyIfNeeded = true
            window.hidesOnDeactivate = false
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            window.center()
            window.contentView = TypingHostingView(rootView: TypingProgressView(typer: typer) { [weak self] in
                self?.panel?.orderOut(nil)
            })
            panel = window
        }
        panel?.orderFrontRegardless()
    }

    private static func captureTarget() -> (() -> Bool)? {
        guard AXIsProcessTrusted(), CGPreflightPostEventAccess(),
              let application = NSWorkspace.shared.frontmostApplication,
              application.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        let pid = application.processIdentifier
        let app = AXUIElementCreateApplication(pid)
        guard let window = element(app, kAXFocusedWindowAttribute as CFString),
              let focus = element(app, kAXFocusedUIElementAttribute as CFString),
              let role = attribute(focus, kAXRoleAttribute as CFString) as? String,
              role == kAXTextFieldRole as String || role == kAXTextAreaRole as String,
              isNonSecureTextField(focus) else { return nil }
        return {
            guard AXIsProcessTrusted(), CGPreflightPostEventAccess(),
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                  let currentWindow = element(app, kAXFocusedWindowAttribute as CFString),
                  let currentFocus = element(app, kAXFocusedUIElementAttribute as CFString),
                  isNonSecureTextField(currentFocus) else { return false }
            return CFEqual(window, currentWindow) && CFEqual(focus, currentFocus)
        }
    }

    private static func attribute(_ element: AXUIElement, _ name: CFString) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name, &value) == .success else { return nil }
        return value
    }

    private static func isNonSecureTextField(_ element: AXUIElement) -> Bool {
        var subrole: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        if result == .attributeUnsupported || result == .noValue { return true }
        guard result == .success, let subrole = subrole as? String else { return false }
        return subrole != kAXSecureTextFieldSubrole as String
    }

    private static func element(_ parent: AXUIElement, _ name: CFString) -> AXUIElement? {
        guard let value = attribute(parent, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func send(_ text: String) -> Bool {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        guard flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]).isEmpty,
              let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else { return false }
        let characters = Array(text.utf16)
        characters.withUnsafeBufferPointer { buffer in
            down.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: buffer.baseAddress)
            up.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: buffer.baseAddress)
        }
        down.flags = []
        up.flags = []
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }
}

private final class TypingHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct TypingProgressView: View {
    let typer: SnippetTyper
    let close: () -> Void

    var body: some View {
        HStack {
            Text(typer.message ?? "Typing").lineLimit(2)
            Spacer()
            Button(typer.isTyping ? "Cancel" : "Close") {
                if typer.isTyping { typer.cancel() } else { close() }
            }
        }
        .padding()
        .frame(width: 360, height: 70)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}
