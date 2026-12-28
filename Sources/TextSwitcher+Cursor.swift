import Cocoa
import Carbon

/// Converting without a selection: the hotkey takes the text right before the
/// cursor instead.
///
/// The text is reached with the same tools as a selection — select, Cmd+C, type
/// over it — so the app still never observes what the user types.
extension TextSwitcher {

    /// What the last conversion did, so that pressing the hotkey again undoes it.
    struct LastFlip {
        /// The text from the line start to the cursor, as the conversion left
        /// it. Nil after converting a selection, which says nothing about the
        /// text around it.
        let line: String?
        let original: String
        let converted: String
        let direction: ConversionDirection

        /// Whether `text` still ends with the converted text, untouched.
        func isIntact(in text: String) -> Bool {
            guard let line else { return TextSwitcher.comparable(text).hasSuffix(TextSwitcher.comparable(converted)) }
            return TextSwitcher.comparable(text) == TextSwitcher.comparable(line)
        }
    }

    /// Terminals can't select their input line from the keyboard, so there the
    /// text has to be selected by hand.
    static func canConvertBeforeCursor(in bundleID: String?) -> Bool {
        pickStrategy(bundleID: bundleID) == .selectionReplace && KeyboardLayoutMap.installedLayouts().count >= 2
    }

    struct CursorEdit {
        let head: String
        let target: String
        let replacement: String
        let direction: ConversionDirection
    }

    /// Decide what to replace, given the text between the line start and the cursor.
    ///
    /// Undo has to be explicit. Converting again would not reverse a mixed line:
    /// once "Всем ghbdtn" became "Всем привет" the whole line is one Russian stretch.
    static func planCursorEdit(textBeforeCursor text: String, lastFlip: LastFlip?) -> CursorEdit? {
        if let lastFlip, lastFlip.isIntact(in: text) {
            return CursorEdit(
                head: String(text.dropLast(lastFlip.converted.count)),
                target: lastFlip.converted,
                replacement: lastFlip.original,
                direction: lastFlip.direction.reversed
            )
        }
        let (head, stretch) = TrailingStretch.split(text, between: LayoutConverter.workingLayouts())
        let (converted, direction) = LayoutConverter.convert(stretch)
        guard converted != stretch else { return nil }
        return CursorEdit(head: head, target: stretch, replacement: converted, direction: direction)
    }

    /// - Parameter outsideText: what the field copies when nothing is selected in it.
    func convertTextBeforeCursor(
        savedItems: [ItemSnapshot], pasteboard: NSPasteboard, outsideText: String? = nil
    ) {
        // A physically held hotkey modifier would turn the keystrokes below
        // into other shortcuts.
        Self.waitForModifierRelease()

        Self.selectToLineStart()
        Self.copySelection(to: pasteboard) { copied in
            guard case .text(let text) = copied, text != outsideText else {
                Self.diag("bail — nothing before the cursor")
                self.finishCursorEdit(success: false, savedItems: savedItems, pasteboard: pasteboard)
                return
            }
            guard let edit = Self.planCursorEdit(textBeforeCursor: text, lastFlip: self.lastFlip) else {
                Self.diag("bail — conversion changes nothing")
                Self.collapseSelectionToCursor()
                self.finishCursorEdit(success: false, savedItems: savedItems, pasteboard: pasteboard)
                return
            }
            guard !edit.head.isEmpty else {
                self.apply(edit, savedItems: savedItems, pasteboard: pasteboard)
                return
            }
            // Narrow the selection instead of typing the whole line back, which
            // would flatten formatting, links and mentions in the correct part.
            Self.collapseSelectionToCursor()
            Self.selectBackward(characters: edit.target.count)
            Self.copySelection(to: pasteboard) { copied in
                // Typing over anything but the exact stretch would destroy text.
                guard case .text(let selected) = copied, Self.comparable(selected) == Self.comparable(edit.target) else {
                    Self.diag("bail — could not select the stretch")
                    Self.collapseSelectionToCursor()
                    self.finishCursorEdit(success: false, savedItems: savedItems, pasteboard: pasteboard)
                    return
                }
                self.apply(edit, savedItems: savedItems, pasteboard: pasteboard)
            }
        }
    }

    private func apply(_ edit: CursorEdit, savedItems: [ItemSnapshot], pasteboard: NSPasteboard) {
        Self.injectUnicode(edit.replacement)
        lastFlip = LastFlip(
            line: edit.head + edit.replacement,
            original: edit.target,
            converted: edit.replacement,
            direction: edit.direction
        )
        if UserDefaults.standard.switchLayoutAfterConversion {
            InputSourceSwitcher.switchTo(direction: edit.direction)
        }
        finishCursorEdit(success: true, savedItems: savedItems, pasteboard: pasteboard)
    }

    private func finishCursorEdit(success: Bool, savedItems: [ItemSnapshot], pasteboard: NSPasteboard) {
        if !success { Self.beep() }
        Self.restoreClipboard(savedItems, to: pasteboard)
        isConverting = false
    }

    /// Web text fields swap regular and non-breaking spaces as they please.
    static func comparable(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    // MARK: - Selecting

    // These are the standard macOS Ctrl+A / Ctrl+F / Ctrl+B text commands. They
    // move by text order, while the arrow keys move by screen direction and so
    // go the wrong way in right-to-left text. AppKit matches them by character,
    // so each event carries its Latin letter: otherwise they stop working, or
    // type garbage, while a non-Latin layout is active.

    private static func selectToLineStart() {
        simulateKeyStroke(keyCode: CGKeyCode(kVK_ANSI_A), flags: [.maskControl, .maskShift], character: "A")
    }

    private static func collapseSelectionToCursor() {
        simulateKeyStroke(keyCode: CGKeyCode(kVK_ANSI_F), flags: .maskControl, character: "f")
    }

    private static func selectBackward(characters count: Int) {
        for _ in 0..<count {
            simulateKeyStroke(keyCode: CGKeyCode(kVK_ANSI_B), flags: [.maskControl, .maskShift], character: "B")
        }
    }

    private static func selectForward() {
        simulateKeyStroke(keyCode: CGKeyCode(kVK_ANSI_F), flags: [.maskControl, .maskShift], character: "F")
    }

    // MARK: - Copying

    enum CopyResult: Equatable {
        /// Nothing was selected.
        case nothing
        case text(String)
        /// Something without text was selected, such as an image.
        case other
    }

    /// Cmd+C, then `completion` with what the focused app copied.
    static func copySelection(to pasteboard: NSPasteboard, completion: @escaping (CopyResult) -> Void) {
        pasteboard.clearContents()
        let baseline = pasteboard.changeCount
        simulateKeyStroke(keyCode: CGKeyCode(kVK_ANSI_C), flags: .maskCommand)
        diag("posted Cmd+C, baselineChangeCount=\(baseline)")
        pollForClipboardChange(
            initialChangeCount: baseline,
            timeout: copyTimeout,
            pollInterval: copyPollInterval,
            pasteboard: pasteboard
        ) { didChange in
            guard didChange else {
                diag("copied nothing")
                completion(.nothing)
                return
            }
            waitForText(on: pasteboard, until: Date().addingTimeInterval(copyTimeout), completion: completion)
        }
    }

    /// Apps claim the clipboard first and fill it a moment later. Reading too
    /// early misses the text, and restoring too early lets the late write
    /// replace the user's clipboard. So wait for the text, then one more
    /// interval for the types that follow it.
    private static func waitForText(
        on pasteboard: NSPasteboard, until deadline: Date, completion: @escaping (CopyResult) -> Void
    ) {
        let hasText = pasteboard.string(forType: .string)?.isEmpty == false
        DispatchQueue.main.asyncAfter(deadline: .now() + copyPollInterval) {
            if hasText {
                let text = pasteboard.string(forType: .string) ?? ""
                diag("copied textLen=\(text.count)")
                completion(isEmptySelectionCopy(pasteboard) ? .nothing : .text(text))
            } else if Date() >= deadline {
                let types = pasteboard.types ?? []
                diag("copied no text, types=\(types.count)")
                // Some apps answer an empty selection with an empty string.
                completion(types.isEmpty || types.contains(.string) ? .nothing : .other)
            } else {
                waitForText(on: pasteboard, until: deadline, completion: completion)
            }
        }
    }

    // MARK: - Detecting text from outside the field

    /// Chromium marks everything a page copies, WebKit what the page's own
    /// script put on the clipboard.
    private static let webCopyTypes: Set<NSPasteboard.PasteboardType> = [
        .init("org.chromium.source-url"),
        .init("com.apple.WebKit.custom-pasteboard-data")
    ]

    /// Calls `completion` with the copied text if it isn't selected in the
    /// focused field, and with nil if it is.
    ///
    /// A web page can answer Cmd+C itself. A comment box, for example, may copy
    /// the text it comments on while nothing is selected in the box. To tell,
    /// step the selection back by one character and copy again: a bare cursor
    /// then has exactly one character selected.
    static func findOutsideText(
        in copied: CopyResult, bundleID: String?, pasteboard: NSPasteboard, completion: @escaping (String?) -> Void
    ) {
        guard case .text(let text) = copied, canConvertBeforeCursor(in: bundleID),
              let types = pasteboard.types, !webCopyTypes.isDisjoint(with: types) else {
            completion(nil)
            return
        }
        waitForModifierRelease()
        selectBackward(characters: 1)
        copySelection(to: pasteboard) { stepped in
            // At the very start of the field there is nothing to step over.
            guard stepped != .text(text) else {
                completion(nil)
                return
            }
            selectForward()
            guard case .text(let character) = stepped, character.count == 1 else {
                completion(nil)
                return
            }
            // A selection of two characters also shrinks to one.
            let isSelected = text.count == 2 && text.contains(character)
            diag("copied text is selected in the field: \(isSelected)")
            completion(isSelected ? nil : text)
        }
    }

    // MARK: - Detecting an empty selection

    /// VS Code and editors built on it copy the whole line when nothing is
    /// selected, and say so in their own clipboard metadata.
    static func isEmptySelectionCopy(_ pasteboard: NSPasteboard) -> Bool {
        let webCustomData = NSPasteboard.PasteboardType("org.chromium.web-custom-data")
        guard let data = pasteboard.data(forType: webCustomData),
              let marker = "\"isFromEmptySelection\":true".data(using: .utf16LittleEndian) else { return false }
        return data.range(of: marker) != nil
    }

    /// True when a native field reports a cursor with no selection. Saves
    /// waiting out `copyTimeout` for a Cmd+C that will copy nothing.
    ///
    /// Always false for web content, Electron apps included: rich web editors
    /// can report an empty range while text is selected, and acting on that
    /// would convert the text before the selection instead of the selection.
    static func focusedFieldHasEmptySelection() -> Bool {
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 0.1)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return false }
        // swiftlint:disable:next force_cast
        let element = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.1)
        var attributeNames: CFArray?
        guard AXUIElementCopyAttributeNames(element, &attributeNames) == .success,
              let names = attributeNames as? [String], !names.contains("AXDOMClassList") else { return false }
        var rangeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeValue) == .success,
              let rangeValue, CFGetTypeID(rangeValue) == AXValueGetTypeID() else { return false }
        var range = CFRange()
        // swiftlint:disable:next force_cast
        guard AXValueGetValue(rangeValue as! AXValue, .cfRange, &range) else { return false }
        return range.length == 0
    }
}
