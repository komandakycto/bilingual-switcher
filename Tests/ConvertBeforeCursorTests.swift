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
        let ids = KeyboardLayoutMap.installedLayouts().map(\.id)
        guard ids.count == 2, ids.contains(where: { $0.hasSuffix(".Hebrew") }),
              ids.contains(where: { $0.hasSuffix(".ABC") || $0.hasSuffix(".US") }) else {
            throw XCTSkip("English and Hebrew layouts required")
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
        field.type("akuo nv akunl")
        pressHotkey()
        XCTAssertEqual(field.text, "שלום מה שלומך")
    }

    func testConvertsHebrewLettersToEnglish() {
        field.type("יקךךם")
        pressHotkey()
        XCTAssertEqual(field.text, "hello")
    }

    func testLeavesTheCorrectPartOfTheLineAlone() {
        field.type("היי מורן מה שלומך akuo")
        pressHotkey()
        XCTAssertEqual(field.text, "היי מורן מה שלומך שלום")
        XCTAssertEqual(field.replacedText, "akuo", "the correct part must not be retyped")
    }

    func testLeavesOtherLinesAndTextAfterTheCursorAlone() {
        field.type("akuo\nakuo")
        field.append("|nv")
        pressHotkey()
        XCTAssertEqual(field.text, "akuo\nשלום|nv")
    }

    func testWorksWhenTheAppDoesNotReportItsSelection() {
        field.type("akuo")
        pressHotkey(knownEmptySelection: false)
        XCTAssertEqual(field.text, "שלום")
    }

    func testPressingAgainUndoes() {
        field.type("היי מורן מה שלומך akuo")
        pressHotkey()
        pressHotkey()
        XCTAssertEqual(field.text, "היי מורן מה שלומך akuo")
        pressHotkey()
        XCTAssertEqual(field.text, "היי מורן מה שלומך שלום")
    }

    func testPressingAgainAfterConvertingASelectionUndoes() {
        field.type("היי akuo")
        field.selection = 4..<8
        pressHotkey(knownEmptySelection: false)
        XCTAssertEqual(field.text, "היי שלום")
        pressHotkey()
        XCTAssertEqual(field.text, "היי akuo")
    }

    func testTypingInBetweenStartsOver() {
        field.type("akuo")
        pressHotkey()
        field.type(" nv")
        pressHotkey()
        XCTAssertEqual(field.text, "שלום מה")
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
        field.type("היי akuo")
        field.ignoresBackwardSelection = true
        pressHotkey()
        XCTAssertEqual(field.text, "היי akuo")
        XCTAssertEqual(beeps, 1)
    }

    func testTerminalStillOnlyBeeps() {
        field.type("akuo")
        pressHotkey(app: "com.apple.Terminal")
        XCTAssertEqual(field.text, "akuo")
        XCTAssertEqual(beeps, 1)
    }

    func testEditorThatCopiesTheLineWithoutASelection() {
        field.type("akuo")
        field.copiesLineWithoutSelection = true
        pressHotkey(app: "com.microsoft.VSCode", knownEmptySelection: false)
        XCTAssertEqual(field.text, "שלום")
    }

    /// WebKit announces a copy before it writes the text.
    func testWaitsForTextThatArrivesAfterTheCopyIsAnnounced() {
        field.pasteboard.clearContents()
        field.pasteboard.setString("mine", forType: .string)
        field.type("היי akuo")
        field.textDelay = 0.05
        pressHotkey()
        XCTAssertEqual(field.text, "היי שלום")
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertEqual(field.pasteboard.string(forType: .string), "mine")
    }

    func testAppThatCopiesAnEmptyStringWithoutASelection() {
        field.type("akuo")
        field.copiesEmptyStringWithoutSelection = true
        pressHotkey(knownEmptySelection: false)
        XCTAssertEqual(field.text, "שלום")
    }

    func testSelectionWithoutTextOnlyBeeps() {
        field.type("akuo")
        field.copiesImage = true
        pressHotkey(knownEmptySelection: false)
        XCTAssertEqual(field.text, "akuo")
        XCTAssertEqual(beeps, 1)
    }

    func testRestoresTheClipboard() {
        field.pasteboard.clearContents()
        field.pasteboard.setString("mine", forType: .string)
        field.type("היי akuo")
        pressHotkey()
        XCTAssertEqual(field.pasteboard.string(forType: .string), "mine")
    }
}

private final class FakeTextField {
    let pasteboard = NSPasteboard.withUniqueName()
    var ignoresBackwardSelection = false
    var copiesLineWithoutSelection = false
    var copiesEmptyStringWithoutSelection = false
    var copiesImage = false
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
