import Foundation

/// Finds the text that was typed in one keyboard layout right before the cursor.
///
/// Used when the hotkey fires with nothing selected. Only the end of the line is
/// taken, because a line often mixes both languages on purpose: in
/// "Всем ghbdtn" the Russian is correct and only "ghbdtn" needs converting.
enum TrailingStretch {

    /// Split the text before the cursor into the part to leave alone and the
    /// part to convert. The stretch runs back from the end of `text` to where
    /// the other layout's characters begin, or to the start of the line.
    static func split(_ text: String, between layouts: [LayoutInfo]) -> (head: String, stretch: String) {
        split(text, characterSets: layouts.map { KeyboardLayoutMap.characterSet(for: $0) })
    }

    static func split(_ text: String, characterSets: [Set<Character>]) -> (head: String, stretch: String) {
        /// The only layout that can type `char`, or nil when several can (digits,
        /// spaces, most punctuation) or none can (emoji).
        func owner(of char: Character) -> Int? {
            let owners = characterSets.indices.filter { characterSets[$0].contains(char) }
            return owners.count == 1 ? owners[0] : nil
        }

        let lineStart = text.lastIndex(where: \.isNewline).map(text.index(after:)) ?? text.startIndex
        let line = text[lineStart...]
        let wholeLine = (head: String(text[..<lineStart]), stretch: String(line))

        guard let last = line.lastIndex(where: { owner(of: $0) != nil }) else { return wholeLine }
        let source = owner(of: line[last])
        let isOther = { (char: Character) in owner(of: char).map { $0 != source } ?? false }
        guard let boundary = line[..<last].lastIndex(where: isOther) else { return wholeLine }

        // Punctuation next to the boundary belongs to the word it touches: in
        // "Да, ,eltn" the first comma ends a correct word, and the second is the
        // letter б of the word to convert.
        var start = line.index(after: boundary)
        if let firstOwned = line[start...].firstIndex(where: { owner(of: $0) == source }),
           let space = line[start..<firstOwned].lastIndex(where: \.isWhitespace) {
            start = line.index(after: space)
        }
        return (String(text[..<start]), String(text[start...]))
    }
}
