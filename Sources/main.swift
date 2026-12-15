// LaunchKey — a tiny menu bar app that opens any app with its own global hotkey.
//
// Hotkeys are registered directly with macOS (Carbon RegisterEventHotKey), the
// same way Alfred and Raycast do it. That makes them far more dependable than
// Shortcuts-app keyboard shortcuts, and needs no Accessibility permission.

import Cocoa
import SwiftUI
import Carbon.HIToolbox
import ServiceManagement
import UniformTypeIdentifiers

// MARK: - Shortcut model

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32   // Carbon modifier mask (cmdKey, optionKey, ...)
    var label: String       // e.g. "⌃⌥C"

    func sameKeys(as other: Shortcut) -> Bool {
        keyCode == other.keyCode && modifiers == other.modifiers
    }

    static let functionKeys: Set<Int> = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        if flags.contains(.option)  { m |= UInt32(optionKey) }
        if flags.contains(.control) { m |= UInt32(controlKey) }
        if flags.contains(.shift)   { m |= UInt32(shiftKey) }
        return m
    }

    static func symbols(for flags: NSEvent.ModifierFlags) -> String {
        var s = ""
        if flags.contains(.control) { s += "⌃" }
        if flags.contains(.option)  { s += "⌥" }
        if flags.contains(.shift)   { s += "⇧" }
        if flags.contains(.command) { s += "⌘" }
        return s
    }

    static func keyName(for event: NSEvent) -> String {
        let special: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
            kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→",
            kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘",
            kVK_PageUp: "⇞", kVK_PageDown: "⇟",
            kVK_ANSI_KeypadEnter: "⌤", kVK_ANSI_KeypadPlus: "Num+", kVK_ANSI_KeypadMinus: "Num-",
            kVK_ANSI_KeypadMultiply: "Num*", kVK_ANSI_KeypadDivide: "Num/", kVK_ANSI_KeypadEquals: "Num=",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
            kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
            kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
            kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
        ]
        if let name = special[Int(event.keyCode)] { return name }
        if let chars = event.charactersIgnoringModifiers, !chars.isEmpty,
           !chars.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
            return chars.uppercased()
        }
        return "Key \(event.keyCode)"
    }
}

// MARK: - App binding (one app + one hotkey)

struct AppBinding: Codable, Identifiable, Equatable {
    var id = UUID()
    var appPath: String
    var bundleID: String?
    var name: String
    var shortcut: Shortcut?

    init(url: URL, shortcut: Shortcut? = nil) {
        appPath = url.path
        bundleID = Bundle(url: url)?.bundleIdentifier
        var display = FileManager.default.displayName(atPath: url.path)
        if display.hasSuffix(".app") { display = String(display.dropLast(4)) }
        name = display
        self.shortcut = shortcut
    }

    /// Where the app is now (falls back to its bundle ID if it was moved).
    var resolvedURL: URL? {
        if FileManager.default.fileExists(atPath: appPath) { return URL(fileURLWithPath: appPath) }
        if let id = bundleID { return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }
        return nil
    }
}

// MARK: - Store (saved settings)

final class Store: ObservableObject {
    static let shared = Store()
    private let defaults = UserDefaults.standard

    @Published var bindings: [AppBinding] {
        didSet { save(); applyHotkeys() }
    }
    /// IDs of bindings whose shortcut macOS refused (taken by another app).
    @Published private(set) var failed: Set<UUID> = []

    @Published var toggleHides: Bool {
        didSet { defaults.set(toggleHides, forKey: "toggleHides") }
    }

    private init() {
        toggleHides = defaults.object(forKey: "toggleHides") as? Bool ?? true
        if let data = defaults.data(forKey: "bindings"),
           let saved = try? JSONDecoder().decode([AppBinding].self, from: data) {
            bindings = saved
        } else {
            // First launch: start with Calculator on ⌃⌥C.
            let calc = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.calculator")
                ?? URL(fileURLWithPath: "/System/Applications/Calculator.app")
            bindings = [AppBinding(url: calc, shortcut: Shortcut(keyCode: UInt32(kVK_ANSI_C),
                                                                 modifiers: UInt32(controlKey | optionKey),
                                                                 label: "⌃⌥C"))]
        }
    }

    func binding(_ id: UUID) -> AppBinding? { bindings.first { $0.id == id } }

    func setShortcut(_ s: Shortcut?, for id: UUID) {
        guard let i = bindings.firstIndex(where: { $0.id == id }) else { return }
        bindings[i].shortcut = s
    }

    func applyHotkeys() { failed = HotKeyManager.shared.register(bindings) }

    private func save() {
        defaults.set(try? JSONEncoder().encode(bindings), forKey: "bindings")
    }
}

// MARK: - Global hotkeys (Carbon)

final class HotKeyManager {
    static let shared = HotKeyManager()
    var onPress: ((UUID) -> Void)?

    private var refs: [EventHotKeyRef] = []
    private var idMap: [UInt32: UUID] = [:]
    private var handlerInstalled = false
    private let signature = OSType(0x4C4B_4559) // 'LKEY'

    /// Registers every binding that has a shortcut. Returns the IDs that failed.
    func register(_ bindings: [AppBinding]) -> Set<UUID> {
        unregisterAll()
        installHandlerIfNeeded()
        var failed = Set<UUID>()
        var next: UInt32 = 1
        for b in bindings {
            guard let s = b.shortcut else { continue }
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: signature, id: next)
            let status = RegisterEventHotKey(s.keyCode, s.modifiers, hkID,
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let r = ref {
                refs.append(r)
                idMap[next] = b.id
            } else {
                failed.insert(b.id)
            }
            next += 1
        }
        return failed
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        idMap = [:]
    }

    fileprivate func fire(_ hotKeyNumber: UInt32) {
        guard let id = idMap[hotKeyNumber] else { return }
        onPress?(id)
    }

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hk = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hk)
            if status == noErr {
                let number = hk.id
                DispatchQueue.main.async { HotKeyManager.shared.fire(number) }
            }
            return noErr
        }, 1, &spec, nil, nil)
        handlerInstalled = true
    }
}

// MARK: - Launching

enum Launcher {
    static func launch(_ b: AppBinding) {
        guard let url = b.resolvedURL else {
            NSSound.beep()
            Alerts.show("\(b.name) can't be found",
                        "It may have been deleted or renamed. Remove it in LaunchKey Settings and add it again.")
            return
        }

        // Toggle: if the app is already in front, put it away. If Vorssaint's
        // Auto Quit would quit this app on close, quit it; otherwise hide it.
        if Store.shared.toggleHides, let front = NSWorkspace.shared.frontmostApplication {
            let sameID = b.bundleID != nil && front.bundleIdentifier == b.bundleID
            let samePath = front.bundleURL?.standardizedFileURL == url.standardizedFileURL
            if sameID || samePath {
                if VorssaintAutoQuit.wouldQuit(front, settings: VorssaintAutoQuit.currentSettings()) {
                    front.terminate()
                } else {
                    front.hide()
                }
                return
            }
        }

        // macOS 14+ "cooperative activation": a background app must hand focus
        // over explicitly, or the launched app may open behind other windows.
        if #available(macOS 14.0, *) {
            if let id = b.bundleID {
                NSApp.yieldActivation(toApplicationWithBundleIdentifier: id)
            }
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { app, error in
            DispatchQueue.main.async {
                if let app = app {
                    app.unhide()
                    app.activate(options: [.activateAllWindows])
                } else if let error = error {
                    NSLog("LaunchKey: couldn't open \(b.name): \(error)")
                    NSSound.beep()
                }
            }
        }
    }
}

enum Alerts {
    static func show(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}

// MARK: - Shortcut recorder window

enum RecordResult { case cancelled, cleared, recorded(Shortcut) }

final class ShortcutRecorder: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private var monitor: Any?
    private var completion: ((RecordResult) -> Void)?
    private let hint = NSTextField(labelWithString: "")
    private let defaultHint = "Hold ⌘, ⌥ or ⌃ and press a key (F-keys work alone).\n⌫ removes the shortcut · Esc cancels"

    var isRecording: Bool { panel != nil }

    func begin(appName: String, completion: @escaping (RecordResult) -> Void) {
        if let p = panel { NSApp.activate(ignoringOtherApps: true); p.makeKeyAndOrderFront(nil); return }
        self.completion = completion

        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 140),
                        styleMask: [.titled, .closable], backing: .buffered, defer: false)
        p.title = "Set Shortcut"
        p.isReleasedWhenClosed = false
        p.level = .floating
        p.delegate = self

        let title = NSTextField(labelWithString: "Press the shortcut for \(appName)")
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        hint.stringValue = defaultHint
        hint.alignment = .center
        hint.maximumNumberOfLines = 2
        hint.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [title, hint])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = p.contentView!
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: content.centerYAnchor),
        ])

        panel = p
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handle(event)
            return nil // swallow the key so nothing else reacts
        }
        p.center()
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
    }

    private func handle(_ e: NSEvent) {
        let flags = e.modifierFlags.intersection([.command, .option, .control, .shift])
        if flags.isEmpty && e.keyCode == UInt16(kVK_Escape) { finish(.cancelled); return }
        if flags.isEmpty && (e.keyCode == UInt16(kVK_Delete) || e.keyCode == UInt16(kVK_ForwardDelete)) {
            finish(.cleared); return
        }

        let isFKey = Shortcut.functionKeys.contains(Int(e.keyCode))
        if flags.intersection([.command, .option, .control]).isEmpty && !isFKey {
            hint.stringValue = "Include ⌘, ⌥ or ⌃ so normal typing isn't affected.\n⌫ removes the shortcut · Esc cancels"
            NSSound.beep()
            return
        }
        finish(.recorded(Shortcut(keyCode: UInt32(e.keyCode),
                                  modifiers: Shortcut.carbonModifiers(from: flags),
                                  label: Shortcut.symbols(for: flags) + Shortcut.keyName(for: e))))
    }

    private func finish(_ result: RecordResult) {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        let done = completion
        completion = nil
        let p = panel
        panel = nil
        p?.delegate = nil
        p?.orderOut(nil)
        done?(result)
    }

    func windowWillClose(_ notification: Notification) { finish(.cancelled) }
}

// MARK: - Settings window (SwiftUI)

struct SettingsView: View {
    @ObservedObject var store = Store.shared
    @State private var selection: UUID?
    @State private var loginOn = SMAppService.mainApp.status == .enabled

    var onRecord: (UUID) -> Void
    var onAdd: () -> Void

    @State private var vorssaintStatus = ""

    private static func makeVorssaintStatus() -> String {
        guard let s = VorssaintAutoQuit.currentSettings() else {
            return "The app is hidden. If Vorssaint is running with Auto Quit on, apps quit instead, following Vorssaint's exceptions."
        }
        return s.enabled
            ? "Vorssaint Auto Quit is on: apps quit, except those on Vorssaint's exception list, which are hidden."
            : "Vorssaint Auto Quit is off, so the app is hidden. Turn it on in Vorssaint to quit apps instead."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Apps and their shortcuts")
                .font(.headline)

            List(selection: $selection) {
                ForEach(store.bindings) { b in
                    HStack(spacing: 10) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: b.appPath))
                            .resizable()
                            .frame(width: 26, height: 26)
                        Text(b.name)
                        Spacer()
                        if store.failed.contains(b.id) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                                .help("Another app or macOS is already using this shortcut.")
                        }
                        Button(b.shortcut?.label ?? "Set Shortcut…") { onRecord(b.id) }
                            .frame(minWidth: 120)
                    }
                    .padding(.vertical, 3)
                    .tag(b.id)
                }
                .onMove { from, to in store.bindings.move(fromOffsets: from, toOffset: to) }
            }
            .frame(minHeight: 240)

            HStack(spacing: 6) {
                // Fixed width AND height: the "minus" symbol is much shorter
                // than "plus", so without a height the − button shrinks.
                Button(action: onAdd) { Image(systemName: "plus").frame(width: 16, height: 16) }
                    .help("Add apps")
                Button {
                    if let id = selection {
                        store.bindings.removeAll { $0.id == id }
                        selection = nil
                    }
                } label: { Image(systemName: "minus").frame(width: 16, height: 16) }
                    .disabled(selection == nil)
                    .help("Remove the selected app")
                Spacer()
                Text("Drag to reorder the menu")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Divider()

            Toggle("Pressing a shortcut again puts that app away", isOn: $store.toggleHides)
            Text(vorssaintStatus)
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 20)
            Toggle("Open LaunchKey at login", isOn: Binding(
                get: { loginOn },
                set: { on in
                    do {
                        if on { try SMAppService.mainApp.register() }
                        else { try SMAppService.mainApp.unregister() }
                    } catch {
                        Alerts.show("Couldn't change Open at Login",
                                    "Move LaunchKey into your Applications folder and try again.\n\n\(error.localizedDescription)")
                    }
                    loginOn = SMAppService.mainApp.status == .enabled
                }))
        }
        .padding(18)
        .frame(width: 480)
        .onAppear { vorssaintStatus = Self.makeVorssaintStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            vorssaintStatus = Self.makeVorssaintStatus()
        }
    }
}

// MARK: - App delegate (menu bar + wiring)

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = Store.shared
    private var statusItem: NSStatusItem!
    private let recorder = ShortcutRecorder()
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let img = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "LaunchKey")
            img?.isTemplate = true
            button.image = img
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        HotKeyManager.shared.onPress = { [weak self] id in
            guard let self = self, !self.recorder.isRecording, let b = self.store.binding(id) else { return }
            Launcher.launch(b)
        }
        store.applyHotkeys()

        if !store.failed.isEmpty {
            let names = store.bindings.filter { store.failed.contains($0.id) }.map(\.name).joined(separator: ", ")
            Alerts.show("Some shortcuts couldn't be set",
                        "Another app or macOS is already using the shortcut for: \(names). Pick new ones in LaunchKey Settings.")
        }
    }

    // Opening the app again from Finder or Spotlight shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let tabs = NSMutableParagraphStyle()
        tabs.tabStops = [NSTextTab(textAlignment: .right, location: 230)]

        if store.bindings.isEmpty {
            let none = NSMenuItem(title: "No apps yet", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        }
        for b in store.bindings {
            let item = NSMenuItem(title: b.name, action: #selector(launchFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = b.id
            let label = store.failed.contains(b.id) ? "⚠︎ taken" : (b.shortcut?.label ?? "")
            item.attributedTitle = NSAttributedString(
                string: "\(b.name)\t\(label)",
                attributes: [.paragraphStyle: tabs, .font: NSFont.menuFont(ofSize: 0)])
            let icon = NSWorkspace.shared.icon(forFile: b.appPath)
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            menu.addItem(item)
        }

        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let quit = NSMenuItem(title: "Quit LaunchKey", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    @objc private func launchFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let b = store.binding(id) else { return }
        Launcher.launch(b)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: Settings

    @objc func openSettings() {
        if settingsWindow == nil {
            let view = SettingsView(onRecord: { [weak self] id in self?.record(id) },
                                    onAdd: { [weak self] in self?.addApps() })
            let w = NSWindow(contentViewController: NSHostingController(rootView: view))
            w.title = "LaunchKey Settings"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func addApps() {
        let panel = NSOpenPanel()
        panel.title = "Choose apps to add"
        panel.prompt = "Add"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }

        var added: [AppBinding] = []
        for url in panel.urls {
            let path = url.standardizedFileURL.path
            if store.bindings.contains(where: { URL(fileURLWithPath: $0.appPath).standardizedFileURL.path == path }) {
                continue // already in the list
            }
            added.append(AppBinding(url: url))
        }
        store.bindings.append(contentsOf: added)

        // Adding a single app goes straight to choosing its shortcut.
        if added.count == 1, let id = added.first?.id {
            DispatchQueue.main.async { self.record(id) }
        }
    }

    // MARK: Recording

    private func record(_ id: UUID) {
        guard let b = store.binding(id) else { return }
        let previous = b.shortcut

        // Turn hotkeys off while recording so pressing an existing combo
        // reaches the recorder instead of launching an app.
        HotKeyManager.shared.unregisterAll()

        recorder.begin(appName: b.name) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .cancelled:
                self.store.applyHotkeys()

            case .cleared:
                self.store.setShortcut(nil, for: id)

            case .recorded(let s):
                if let other = self.store.bindings.first(where: { $0.id != id && $0.shortcut?.sameKeys(as: s) == true }) {
                    self.store.applyHotkeys()
                    Alerts.show("\(s.label) already opens \(other.name)",
                                "Choose a different shortcut, or change \(other.name)'s first.")
                    return
                }
                self.store.setShortcut(s, for: id)
                if self.store.failed.contains(id) {
                    self.store.setShortcut(previous, for: id)
                    Alerts.show("\(s.label) is already taken",
                                "Another app or macOS is using that shortcut. Try a different one.")
                }
            }
        }
    }
}

// MARK: - Entry point

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory) // menu bar only, no Dock icon
app.run()
