import XCTest

final class TrailingStretchTests: XCTestCase {

    /// Digits, spaces and punctuation can be typed in both layouts.
    private static let shared = Set<Character>(" ,.;'/?!-0123456789")
    private let characterSets = [
        shared.union("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"),
        shared.union("абвгдеёжзийклмнопрстуфхцчшщъыьэюяАБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ")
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
        assertSplit("ghbdtn rfr ltkf", "", "ghbdtn rfr ltkf")
        assertSplit("руддщ", "", "руддщ")
    }

    func testStopsWhereTheOtherLanguageBegins() {
        assertSplit("Добрый день всем ghbdtn", "Добрый день всем ", "ghbdtn")
        assertSplit("thanks руддщ руддщ", "thanks ", "руддщ руддщ")
    }

    func testTakesOnlyTheLastStretchOfThatLanguage() {
        assertSplit("hello всем ghbdtn", "hello всем ", "ghbdtn")
    }

    func testPunctuationBelongsToTheWordItTouches() {
        assertSplit("Да, ghbdtn", "Да, ", "ghbdtn")
        // The comma key types б in Russian: ",eltn" is "будет".
        assertSplit("Да ,eltn", "Да ", ",eltn")
        assertSplit("Да, ,eltn", "Да, ", ",eltn")
        assertSplit("Да - ghbdtn", "Да - ", "ghbdtn")
    }

    func testKeepsTrailingSpacesAndPunctuation() {
        assertSplit("Да ghbdtn? ", "Да ", "ghbdtn? ")
    }

    func testWordsGluedTogetherSplitAtTheLanguageChange() {
        assertSplit("поghbdtn", "по", "ghbdtn")
    }

    func testNeverCrossesIntoAnEarlierLine() {
        assertSplit("ghbdtn\ndctv", "ghbdtn\n", "dctv")
        assertSplit("ghbdtn\n", "ghbdtn\n", "")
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
