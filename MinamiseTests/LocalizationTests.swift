import XCTest
@testable import Minamise

/// Guards the hand-maintained .strings tables: same keys everywhere, real
/// translations, and matching printf specifiers.
final class LocalizationTests: XCTestCase {

    private static let locales = ["de", "es-ES", "fr-FR", "id", "it", "ja", "ko", "pt-BR", "ru", "th", "tr", "zh-Hans"]

    private func table(for locale: String) throws -> [String: String] {
        let path = try XCTUnwrap(
            Bundle.main.path(
                forResource: "Localizable",
                ofType: "strings",
                inDirectory: nil,
                forLocalization: locale
            ),
            "Missing Localizable.strings for \(locale)"
        )
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let plist = try PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
        )
        return try XCTUnwrap(plist as? [String: String], "Invalid .strings for \(locale)")
    }

    func testAllLocalesHaveSameKeys() throws {
        let tables = try Dictionary(uniqueKeysWithValues: Self.locales.map { ($0, try table(for: $0)) })
        let reference = try XCTUnwrap(tables[Self.locales[0]])

        for locale in Self.locales.dropFirst() {
            let keys = Set(tables[locale]!.keys)
            let expected = Set(reference.keys)
            XCTAssertEqual(
                expected.subtracting(keys).sorted(),
                [],
                "\(locale) is missing keys"
            )
            XCTAssertEqual(
                keys.subtracting(expected).sorted(),
                [],
                "\(locale) has keys other locales lack"
            )
        }
    }

    func testValuesAreNotEmpty() throws {
        for locale in Self.locales {
            for (key, value) in try table(for: locale) where value.isEmpty {
                XCTFail("\(locale): empty value for \(key)")
            }
        }
    }

    func testFormatSpecifiersMatchKey() throws {
        for locale in Self.locales {
            for (key, value) in try table(for: locale) {
                XCTAssertEqual(
                    specifiers(in: key),
                    specifiers(in: value),
                    "\(locale): format specifiers differ for \(key)"
                )
            }
        }
    }

    /// Ordered printf-style specifiers used by our strings, ignoring literal %%.
    private func specifiers(in string: String) -> [String] {
        let pattern = #"%(?:d+$)?(?:hh|h|ll|l|q|L)?[@dioufFeEgGxXcCsS%]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = string as NSString
        return regex.matches(in: string, range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range) }
            .filter { $0 != "%%" }
    }
}
