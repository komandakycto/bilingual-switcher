import XCTest
import AppKit
import Carbon

/// Runs the whole hotkey flow against a stand-in text field that obeys the
/// synthesized keystrokes the way a macOS text view does.
final class ConvertBeforeCursorTests: XCTestCase {

    private var field: FakeTextField!
    private var switcher: TextSwitcher!
    private var beeps = 0
    private var switchLayoutSetting = false

    override func setUpWithError() throws {
        let layouts = LayoutConverter.workingLayouts()
        guard layouts.contains(where: { $0.languages.contains("en") }),
              layouts.contains(where: { $0.languages.contains("ru") }) else {
            throw XCTSkip("EN+RU layouts required")
        }
        field = FakeTextField()
        switcher = TextSwitcher()
        beeps = 0
        TextSwitcher.postEvent = { [field] in field?.handle($0) }
        TextSwitcher.beep = { [weak self] in self?.beeps += 1 }
        // The setting would switch the real keyboard layout of the test machine.
        switchLayoutSetting = UserDefaults.standard.switchLayoutAfterConversion
        UserDefaults.standard.switchLayoutAfterConversion = false
    }

    override func tearDown() {
        guard let field else { return }
        UserDefaults.standard.switchLayoutAfterConversion = switchLayoutSetting
        TextSwitcher.postEvent = { $0.post(tap: .cghidEventTap) }
        TextSwitcher.beep = { NSSound.beep() }
        field.pasteboard.releaseGlobally()
        self.field = nil
        super.tearDown()
    }

    private func pressHotkey(app: String? = nil, knownEmptySelection: Bool = true) {
        switcher.startConversion(
            frontBundleID: app, pasteboard: field.pasteboard, knownEmptySelection: knownEmptySelection
        )
        let deadline = Date().addingTimeInterval(3)
        while switcher.isConverting, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
        XCTAssertFalse(switcher.isConverting, "conversion never finished")
    }

    func testConvertsAWholeWrongLine() {
        field.type("dctv ghbdtn")
        pressHotkey()
        XCTAssertEqual(field.text, "всем привет")
    }

    func testConvertsRussianLettersToEnglish() {
        field.type("руддщ")
        pressHotkey()
        XCTAssertEqual(field.text, "hello")
    }

    func testLeavesTheCorrectPartOfTheLineAlone() {
        field.type("Добрый день всем ghbdtn")
        pressHotkey()
        XCTAssertEqual(field.text, "Добрый день всем привет")
        XCTAssertEqual(field.replacedText, "ghbdtn", "the correct part must not be retyped")
    }

    func testLeavesOtherLinesAndTextAfterTheCursorAlone() {
        field.type("ghbdtn\nghbdtn")
        field.append("|dctv")
        pressHotkey()
        XCTAssertEqual(field.text, "ghbdtn\nпривет|dctv")
    }

    func testWorksWhenTheAppDoesNotReportItsSelection() {
        field.type("ghbdtn")
        pressHotkey(knownEmptySelection: false)
        XCTAssertEqual(field.text, "привет")
    }

    func testPressingAgainUndoes() {
        field.type("Добрый день всем ghbdtn")
        pressHotkey()
        pressHotkey()
        XCTAssertEqual(field.text, "Добрый день всем ghbdtn")
        pressHotkey()
        XCTAssertEqual(field.text, "Добрый день всем привет")
    }

    func testPressingAgainAfterConvertingASelectionUndoes() {
        field.type("Всем ghbdtn")
        field.selection = 5..<11
        pressHotkey(knownEmptySelection: false)
        XCTAssertEqual(field.text, "Всем привет")
        pressHotkey()
        XCTAssertEqual(field.text, "Всем ghbdtn")
    }

    func testTypingInBetweenStartsOver() {
        field.type("ghbdtn")
        pressHotkey()
        field.type(" dctv")
        pressHotkey()
        XCTAssertEqual(field.text, "привет всем")
    }

    func testBeepsAndChangesNothingInAnEmptyField() {
        pressHotkey()
        XCTAssertEqual(field.text, "")
        XCTAssertEqual(beeps, 1)
    }

    func testBeepsAndChangesNothingWhenConversionHasNoEffect() {
        field.type("123")
        pressHotkey()
        XCTAssertEqual(field.text, "123")
        XCTAssertEqual(field.selection, 3..<3)
        XCTAssertEqual(beeps, 1)
    }

    func testChangesNothingWhenTheStretchCannotBeSelected() {
        field.type("Всем ghbdtn")
        field.ignoresBackwardSelection = true
        pressHotkey()
        XCTAssertEqual(field.text, "Всем ghbdtn")
        XCTAssertEqual(beeps, 1)
    }

    func testTerminalStillOnlyBeeps() {
        field.type("ghbdtn")
        pressHotkey(app: "com.apple.Terminal")
        XCTAssertEqual(field.text, "ghbdtn")
        XCTAssertEqual(beeps, 1)
    }

    func testEditorThatCopiesTheLineWithoutASelection() {
        field.type("ghbdtn")
        field.copiesLineWithoutSelection = true
        pressHotkey(app: "com.microsoft.VSCode", knownEmptySelection: false)
        XCTAssertEqual(field.text, "привет")
    }

    /// WebKit announces a copy before it writes the text.
    func testWaitsForTextThatArrivesAfterTheCopyIsAnnounced() {
        field.pasteboard.clearContents()
        field.pasteboard.setString("mine", forType: .string)
        field.type("Всем ghbdtn")
        field.textDelay = 0.05
        pressHotkey()
        XCTAssertEqual(field.text, "Всем привет")
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertEqual(field.pasteboard.string(forType: .string), "mine")
    }

    func testAppThatCopiesAnEmptyStringWithoutASelection() {
        field.type("ghbdtn")
        field.copiesEmptyStringWithoutSelection = true
        pressHotkey(knownEmptySelection: false)
        XCTAssertEqual(field.text, "привет")
    }

    func testSelectionWithoutTextOnlyBeeps() {
        field.type("ghbdtn")
        field.copiesImage = true
        pressHotkey(knownEmptySelection: false)
        XCTAssertEqual(field.text, "ghbdtn")
        XCTAssertEqual(beeps, 1)
    }

    func testRestoresTheClipboard() {
        field.pasteboard.clearContents()
        field.pasteboard.setString("mine", forType: .string)
        field.type("Всем ghbdtn")
        pressHotkey()
        XCTAssertEqual(field.pasteboard.string(forType: .string), "mine")
    }

    // MARK: - Fields that copy text from outside when nothing is selected in them

    func testIgnoresTextFromOutsideTheField() {
        field.outsideText = "Hello everyone"
        field.type("Всем ghbdtn")
        pressHotkey(knownEmptySelection: false)
        XCTAssertEqual(field.text, "Всем привет")
        pressHotkey(knownEmptySelection: false)
        XCTAssertEqual(field.text, "Всем ghbdtn")
    }

    func testIgnoresTextFromOutsideThatSharesALetterWithTheField() {
        field.outsideText = "night"
        field.type("ghbdtn")
        pressHotkey(knownEmptySelection: false)
        XCTAssertEqual(field.text, "привет")
    }

    func testConvertsARealSelectionInAFieldThatCopiesOutsideText() {
        for (selection, expected) in [
            (5..<11, "Всем привет"), (5..<7, "Всем прbdtn"), (5..<6, "Всем пhbdtn")
        ] {
            field.selection = 0..<field.text.count
            field.type("Всем ghbdtn")
            field.outsideText = "Hello everyone"
            field.selection = selection
            pressHotkey(knownEmptySelection: false)
            XCTAssertEqual(field.text, expected)
        }
    }

    func testConvertsAWholeSelectedFieldThatCopiesOutsideText() {
        field.outsideText = "Hello everyone"
        field.type("ghbdtn")
        field.selection = 0..<6
        pressHotkey(knownEmptySelection: false)
        XCTAssertEqual(field.text, "привет")
    }

    func testBeepsOnAnEmptyLineOfAFieldThatCopiesOutsideText() {
        field.outsideText = "Hello everyone"
        field.type("Всем\n")
        pressHotkey(knownEmptySelection: false)
        XCTAssertEqual(field.text, "Всем\n")
        XCTAssertEqual(beeps, 1)
    }
}

private final class FakeTextField {
    let pasteboard = NSPasteboard.withUniqueName()
    var ignoresBackwardSelection = false
    var copiesLineWithoutSelection = false
    var copiesEmptyStringWithoutSelection = false
    var copiesImage = false
    /// What a web field copies while nothing is selected in it.
    var outsideText: String?
    var textDelay: TimeInterval = 0
    private(set) var replacedText = ""

    private var characters: [Character] = []
    private var anchor = 0
    private var focus = 0

    var text: String { String(characters) }

    var selection: Range<Int> {
        get { min(anchor, focus)..<max(anchor, focus) }
        set { (anchor, focus) = (newValue.lowerBound, newValue.upperBound) }
    }

    private var lineStart: Int {
        characters[..<selection.lowerBound].lastIndex(of: "\n").map { $0 + 1 } ?? 0
    }

    /// Types at the cursor, replacing the selection.
    func type(_ string: String) {
        replacedText = String(characters[selection])
        characters.replaceSubrange(selection, with: Array(string))
        let end = selection.lowerBound + string.count
        selection = end..<end
    }

    /// Adds text after the cursor.
    func append(_ string: String) {
        characters += Array(string)
    }

    func handle(_ event: CGEvent) {
        guard event.type == .keyDown else { return }
        var length = 0
        var units = [UniChar](repeating: 0, count: 32)
        event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &length, unicodeString: &units)
        let string = String(decoding: units[..<length], as: UTF16.self)
        let flags = event.flags.intersection([.maskCommand, .maskControl, .maskShift, .maskAlternate])
        let isCopyKey = event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_ANSI_C)

        if flags == .maskCommand, isCopyKey {
            copy()
        } else if flags == [.maskControl, .maskShift], string == "A" {
            focus = lineStart
        } else if flags == [.maskControl, .maskShift], string == "B" {
            if !ignoresBackwardSelection { focus = max(0, focus - 1) }
        } else if flags == [.maskControl, .maskShift], string == "F" {
            focus = min(characters.count, focus + 1)
        } else if flags == .maskControl, string == "f" {
            let end = selection.isEmpty ? min(focus + 1, characters.count) : selection.upperBound
            selection = end..<end
        } else if flags.isEmpty {
            type(string)
        } else {
            XCTFail("unexpected keystroke \(string) \(flags)")
        }
    }

    private func copy() {
        if copiesImage {
            pasteboard.clearContents()
            pasteboard.setData(Data([0]), forType: .png)
        } else if textDelay > 0, !selection.isEmpty {
            let copied = String(characters[selection])
            pasteboard.declareTypes([.string], owner: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + textDelay) { [pasteboard] in
                pasteboard.setString(copied, forType: .string)
            }
        } else if let outsideText {
            pasteboard.clearContents()
            pasteboard.setString(selection.isEmpty ? outsideText : String(characters[selection]), forType: .string)
            pasteboard.setString("https://example.com", forType: .init("org.chromium.source-url"))
        } else if selection.isEmpty, copiesEmptyStringWithoutSelection {
            pasteboard.clearContents()
            pasteboard.setString("", forType: .string)
        } else if selection.isEmpty {
            guard copiesLineWithoutSelection else { return }
            pasteboard.clearContents()
            pasteboard.setString(String(characters[lineStart...]) + "\n", forType: .string)
            pasteboard.setData(
                #"{"version":1,"isFromEmptySelection":true}"#.data(using: .utf16LittleEndian)!,
                forType: .init("org.chromium.web-custom-data")
            )
        } else {
            pasteboard.clearContents()
            pasteboard.setString(String(characters[selection]), forType: .string)
        }
    }
}
