import AppKit
import Carbon.HIToolbox
import SwiftUI

/// 快捷键录制：点一下，再按下想要的组合键
enum HotkeyRecorder {
    private static let functionKeys: Set<Int> = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                                                 kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19]
    private static let modifierKeys: Set<Int> = [kVK_Command, kVK_RightCommand, kVK_Shift, kVK_RightShift, kVK_Option,
                                                 kVK_RightOption, kVK_Control, kVK_RightControl, kVK_CapsLock, kVK_Function]

    /// 至少要带 ⌘ ⌥ ⌃ 之一（只带 ⇧ 不算），F 键可以单独用
    static func combo(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> KeyCombo? {
        let code = Int(keyCode)
        guard !modifierKeys.contains(code) else { return nil }
        var mods = 0
        if flags.contains(.command) { mods |= cmdKey }
        if flags.contains(.option) { mods |= optionKey }
        if flags.contains(.control) { mods |= controlKey }
        if flags.contains(.shift) { mods |= shiftKey }
        let hasRealModifier = mods & (cmdKey | optionKey | controlKey) != 0
        guard hasRealModifier || functionKeys.contains(code) else { return nil }
        return KeyCombo(keyCode: UInt32(code), modifiers: UInt32(mods))
    }
}

/// 录制按钮
struct HotkeyRecorderField: NSViewRepresentable {
    var combo: KeyCombo?
    var onChange: (KeyCombo) -> Void

    func makeNSView(context: Context) -> RecorderButton {
        let b = RecorderButton()
        b.onChange = onChange
        b.combo = combo
        return b
    }

    func updateNSView(_ b: RecorderButton, context: Context) {
        b.onChange = onChange
        b.combo = combo
    }

    final class RecorderButton: NSButton {
        var onChange: ((KeyCombo) -> Void)?
        var combo: KeyCombo? { didSet { refresh() } }
        private var recording = false { didSet { refresh() } }

        init() {
            super.init(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
            bezelStyle = .rounded
            target = self
            action = #selector(toggle)
            refresh()
        }
        required init?(coder: NSCoder) { fatalError() }

        override var acceptsFirstResponder: Bool { true }
        override var intrinsicContentSize: NSSize { NSSize(width: 120, height: 24) }

        @objc private func toggle() {
            recording.toggle()
            if recording { window?.makeFirstResponder(self) }
        }

        private func refresh() {
            title = recording ? String(localized: "按下快捷键…") : (combo?.display ?? String(localized: "未设置"))
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard recording else { return super.performKeyEquivalent(with: event) }
            keyDown(with: event)
            return true
        }

        override func keyDown(with event: NSEvent) {
            guard recording else { super.keyDown(with: event); return }
            if event.keyCode == UInt16(kVK_Escape) { recording = false; return }
            guard let c = HotkeyRecorder.combo(keyCode: event.keyCode, flags: event.modifierFlags) else { NSSound.beep(); return }
            recording = false
            combo = c
            onChange?(c)
        }

        override func resignFirstResponder() -> Bool {
            recording = false
            return super.resignFirstResponder()
        }
    }
}
