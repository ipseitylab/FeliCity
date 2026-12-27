import Foundation

/// Imported file names are display hints. Keep grapheme clusters intact while
/// respecting both the text field length and the file format's UTF-8 budget.
/// Authored manifests still go through their original, strict validators.
enum AssetTitle {
    static func fitting(_ value: String, characters: Int, bytes: Int, fallback: String = "") -> String {
        var result = ""
        var remaining = bytes
        for character in value.prefix(characters) {
            let safe: Character = character.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) ? " " : character
            guard safe.utf8.count <= remaining else { break }
            result.append(safe)
            remaining -= safe.utf8.count
        }
        let label = result.trimmingCharacters(in: .whitespacesAndNewlines)
        return label.isEmpty ? fallback : label
    }

    static func map(_ name: String, fallback: String = "") -> String {
        fitting(name, characters: 64, bytes: 320, fallback: fallback)
    }
}
