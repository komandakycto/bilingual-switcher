import XCTest

final class TrailingStretchTests: XCTestCase {

    /// Digits, spaces, punctuation and capitals can be typed in both layouts,
    /// as with the macOS ABC and Hebrew layouts.
    private static let shared = Set<Character>(" ,.;'/?!-0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    private let characterSets = [
        shared.union("abcdefghijklmnopqrstuvwxyz"),
        shared.union("אבגדהוזחטיכלמנסעפצקרשתךםןףץ")
    ]

    private func assertSplit(
        _ text: String, _ head: String, _ stretch: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let result = TrailingStretch.split(text, characterSets: characterSets)
        XCTAssertEqual(result.head, head, "head", file: file, line: line)
        XCTAssertEqual(result.stretch, stretch, "stretch", file: file, line: line)
    }

    func testOneLanguageTakesTheWholeLine() {
        assertSplit("akuo nv akunl", "", "akuo nv akunl")
        assertSplit("יקךךם", "", "יקךךם")
    }

    func testStopsWhereTheOtherLanguageBegins() {
        assertSplit("היי מורן מה שלומך akuo", "היי מורן מה שלומך ", "akuo")
        assertSplit("thanks יקךךם יקךךם", "thanks ", "יקךךם יקךךם")
    }

    func testTakesOnlyTheLastStretchOfThatLanguage() {
        assertSplit("hello מה שלומך akuo", "hello מה שלומך ", "akuo")
    }

    func testPunctuationBelongsToTheWordItTouches() {
        assertSplit("היי, akuo", "היי, ", "akuo")
        // The comma key types ת in Hebrew: ",usv" is "תודה".
        assertSplit("היי ,usv", "היי ", ",usv")
        assertSplit("היי, ,usv", "היי, ", ",usv")
        assertSplit("היי - akuo", "היי - ", "akuo")
    }

    func testKeepsTrailingSpacesAndPunctuation() {
        assertSplit("היי akuo? ", "היי ", "akuo? ")
    }

    func testWordsGluedTogetherSplitAtTheLanguageChange() {
        assertSplit("הakuo", "ה", "akuo")
    }

    func testNeverCrossesIntoAnEarlierLine() {
        assertSplit("akuo\nnv", "akuo\n", "nv")
        assertSplit("akuo\n", "akuo\n", "")
    }

    func testTextWithoutAnyLanguageIsOneStretch() {
        assertSplit("123", "", "123")
        assertSplit("", "", "")
    }

    func testLayoutsWithTheSameLettersTakeTheWholeLine() {
        let latin = Set<Character>("abcdefghijklmnopqrstuvwxyz ")
        let result = TrailingStretch.split("hello world", characterSets: [latin, latin])
        XCTAssertEqual(result.head, "")
        XCTAssertEqual(result.stretch, "hello world")
    }
}
