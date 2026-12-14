import XCTest

/// Keeps every translation in step with the sources: each string passed to `L("…")` must be in
/// each `Resources/<language>.lproj/Localizable.strings`, with the same placeholders in the same
/// order. English is the key itself, so `en.lproj` is skipped.
final class LocalizationTests: XCTestCase {
    private var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private func sourceKeys() throws -> Set<String> {
        let regex = try NSRegularExpression(pattern: #"\bL\("((?:[^"\\]|\\.)*)""#)
        var keys = Set<String>()
        let sources = root.appendingPathComponent("Sources")
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
        while let url = files?.nextObject() as? URL {
            guard url.pathExtension == "swift" else { continue }
            let text = try String(contentsOf: url, encoding: .utf8)
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range(at: 1), in: text) else { continue }
                keys.insert(Self.unescape(String(text[range])))
            }
        }
        return keys
    }

    private static func unescape(_ literal: String) -> String {
        literal.replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\\"", with: "\"")
    }

    private func table(_ language: String) throws -> [String: String] {
        let url = root.appendingPathComponent("Resources/\(language).lproj/Localizable.strings")
        return try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String])
    }

    private func placeholders(_ text: String) throws -> [String] {
        let regex = try NSRegularExpression(pattern: "%(?:lld|@|d|%)")
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    /// Every translated language: the `.lproj` folders in Resources, except English.
    private func languages() throws -> [String] {
        let resources = root.appendingPathComponent("Resources")
        return try FileManager.default.contentsOfDirectory(atPath: resources.path)
            .filter { $0.hasSuffix(".lproj") && $0 != "en.lproj" }
            .map { String($0.dropLast(".lproj".count)) }
            .sorted()
    }

    func testEveryStringIsTranslatedInEveryLanguage() throws {
        let keys = try sourceKeys()
        XCTAssertGreaterThan(keys.count, 100, "the source scan found too few strings to be right")
        let languages = try languages()
        XCTAssertTrue(languages.contains("sr-Latn"))
        for language in languages {
            let translated = try table(language)
            let missing = keys.subtracting(translated.keys).sorted()
            XCTAssertTrue(missing.isEmpty, "missing from \(language).lproj/Localizable.strings: \(missing)")
            let unused = Set(translated.keys).subtracting(keys).sorted()
            XCTAssertTrue(unused.isEmpty, "in \(language).lproj but no longer used in the sources: \(unused)")
        }
    }

    func testTranslationsKeepThePlaceholders() throws {
        for language in try languages() {
            for (key, value) in try table(language) {
                XCTAssertEqual(try placeholders(key), try placeholders(value),
                               "\(language): placeholders differ for \"\(key)\"")
            }
        }
    }
}
