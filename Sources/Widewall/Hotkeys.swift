import Carbon.HIToolbox
import WidewallCore

/// What a shortcut can do. The raw value is its key in the settings.
enum Shortcut: String, CaseIterable, Identifiable {
    case next, previous, favorite, never, normal, spread, perScreen, saver, open
    var id: String { rawValue }
    var label: String {
        switch self {
        case .next: "Next wallpaper"
        case .previous: "Previous wallpaper"
        case .favorite: "Add to favorites"
        case .never: "Never show again"
        case .normal: "Placement: Normal"
        case .spread: "Placement: Spread"
        case .perScreen: "Placement: Per Display"
        case .saver: "Start screen saver"
        case .open: "Open Widewall"
        }
    }
}

/// Shortcuts that work in every app, through RegisterEventHotKey (needs no accessibility permission).
@MainActor
enum Hotkeys {
    private static var refs: [EventHotKeyRef] = []
    private static var actions: [UInt32: () -> Void] = [:]
    private static var handler: EventHandlerRef?

    /// `map`: a shortcut as text ("⌃⌥⌘→") to its action. Replaces earlier ones and returns the ones that did not work.
    @discardableResult
    static func register(_ map: [String: () -> Void]) -> [String] {
        for r in refs { UnregisterEventHotKey(r) }
        refs.removeAll(); actions.removeAll()
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
                var hk = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
                let id = hk.id
                MainActor.assumeIsolated { Hotkeys.actions[id]?() }
                return noErr
            }, 1, &spec, nil, &handler)
        }
        var failed: [String] = []
        for (i, (key, action)) in map.sorted(by: { $0.key < $1.key }).enumerated() {
            guard let spec = HotkeySpec.parse(key) else { failed.append(key); continue }
            let id = UInt32(i + 1)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(spec.keyCode, spec.modifiers, EventHotKeyID(signature: OSType(0x4248_4E47), id: id),
                                             GetEventDispatcherTarget(), 0, &ref)
            if status == noErr, let ref { refs.append(ref); actions[id] = action } else { failed.append(key) }
        }
        return failed
    }
}
